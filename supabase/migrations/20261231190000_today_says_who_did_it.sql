-- «Hecho hoy» dice quién hizo cada cosa.
--
-- Una fila sale de «Hoy» cuando lo suyo ya se hizo, y la lista del día guardaba qué era y a qué hora, no quién. Se
-- anota una sola vez, cuando la fila se da por hecha (`agent_today_items.done_by`): leerlo en cada pasada de la lista
-- costaría hasta cuarenta historias cada pocos segundos.
--
-- Quién: el primero que se sepa.
--   1. quien la marcó hecha en «Hoy»;
--   2. en una tarea, quien la terminó;
--   3. en lo de un trabajo, quien hizo su último cambio de la última hora (un aviso automático no cuenta);
--   4. en un chat, quien contestó: una persona, o Claude con el taller cerrado;
--   5. en una caja, quien la ingresó.
-- Lo demás queda sin firma: que una fila se vaya no prueba quién la hizo.
--
-- `done_by`: la firma completa (`change_actor_read_internal`, 20261231180000), con `at`, la hora del cambio. A la lista va
-- como la ve quien mira.
--
-- Contrato: docs/architecture/quien-hizo-cada-cambio.md. Prueba: supabase/tests/today_says_who_did_it.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231190000_today_says_who_did_it.sql

begin;

set local lock_timeout = '3s';

alter table public.agent_today_items add column if not exists done_by jsonb;
comment on column public.agent_today_items.done_by is
  'Quién lo hizo y cuándo; lo anota la base al darla por hecha (agent_today_done_by). Vacío: no se sabe.';

create or replace function public.agent_today_done_by_internal(
  p_tenant_id uuid, p_item_key text, p_kind text, p_snapshot jsonb, p_since timestamptz, p_at timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_id uuid;
  v_job uuid;
  v_chat uuid;
  v_since timestamptz := greatest(p_since, p_at - interval '1 hour');
  v_found record;
  v_actor jsonb;
begin
  if exists (select 1 from public.company_settings s
              where s.tenant_id = p_tenant_id and s.key = 'change_sign_mode' and s.value = 'off') then
    return null;
  end if;
  -- Aquí y no arriba: lo que falla en las declaraciones no lo atrapa el `exception` de abajo.
  v_id := substring(p_item_key from '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')::uuid;
  v_job := nullif(p_snapshot->>'job_id', '')::uuid;
  v_chat := nullif(p_snapshot->>'conversation_id', '')::uuid;
  select x.* into v_found from (
    select 1 as pri, null::jsonb as raw_actor, m.actor as user_id, m.created_at as at, false as auto
      from public.agent_today_marks m
     where m.tenant_id = p_tenant_id and m.item_key = p_item_key and m.decision = 'done'
       and m.created_at between p_since and p_at
    union all
    select 2, e.raw_actor, e.user_id, e.at, false
      from public.change_events_task_internal(p_tenant_id, array[v_id]) e
     where p_kind = 'task' and e.what in ('completed', 'cancelled') and e.at <= p_at
    union all
    select 3, e.raw_actor, e.user_id, e.at, coalesce(e.auto or (e.raw_actor->>'auto')::boolean, false)
      from public.change_events_job_internal(p_tenant_id, array[v_job]) e
     where v_job is not null and (p_kind like 'job\_%' or p_kind in ('ask', 'visit'))
       and not e.minor and e.aspect not in ('created', 'notice', 'task') and e.at between v_since and p_at
    union all
    select 3, case when m.metadata->>'source' = 'claude_after_hours' then '{"kind": "claude", "source": "after_hours"}'::jsonb end,
           case when m.metadata->>'source' = 'flutter_erp' then m.sender_id end, m.created_at, false
      from public.messages m
     where v_chat is not null and p_kind in ('job_reply', 'chat_reply', 'ask', 'visit', 'job_no_answer')
       and m.conversation_id = v_chat and m.message_direction = 'outbound' and m.created_at between v_since and p_at
       and m.metadata->>'source' in ('flutter_erp', 'claude_after_hours')
    union all
    select 3, e.raw_actor, e.user_id, e.at, false
      from public.change_events_order_internal(p_tenant_id, array[v_id]) e
     where p_kind = 'order_enter' and e.aspect = 'received' and e.at <= p_at
  ) x
  -- Lo que se movió solo cede su lugar a lo que lo causó.
  order by x.pri, case when x.auto then x.at - interval '3 seconds' else x.at end desc
  limit 1;
  if not found then
    return null;
  end if;
  v_actor := public.change_actor_read_internal(p_tenant_id, v_found.raw_actor, v_found.user_id, v_found.at, v_found.auto);
  return v_actor || jsonb_build_object('at', v_found.at);
exception when others then
  -- Quién fue es un dato al lado: la fila se da por hecha igual.
  return null;
end;
$$;

create or replace function public.agent_today_done_by()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  new.done_by := public.agent_today_done_by_internal(new.tenant_id, new.item_key, new.kind, new.snapshot, new.first_seen_at,
                                                     coalesce(new.gone_at, clock_timestamp()));
  return new;
end;
$$;

drop trigger if exists agent_today_done_by on public.agent_today_items;
create trigger agent_today_done_by before update of outcome on public.agent_today_items
  for each row when (new.outcome = 'done' and old.outcome is distinct from 'done')
  execute function public.agent_today_done_by();

revoke all on function public.agent_today_done_by_internal(uuid, text, text, jsonb, timestamptz, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_done_by() from public, anon, authenticated, service_role;

-- La lista: guarda de qué chat es cada fila, y en lo hecho dice quién.
do $$
declare
  v_source text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
  v_edits jsonb := jsonb_build_array(
    jsonb_build_array(
      '''said'', n.data#>>''{said,step}'', ''thing'', n.data->''thing'',',
      '''said'', n.data#>>''{said,step}'', ''thing'', n.data->''thing'', ''conversation_id'', n.data->>''conversation_id'','),
    jsonb_build_array(
      '''reopen_id'', seen.id)) as item',
      '''reopen_id'', seen.id, ''actor'', ''{"kind": "claude", "source": "review"}''::jsonb)) as item'),
    jsonb_build_array(
      '''job_number'', i.snapshot->>''job_number'', ''at'', i.gone_at)), i.gone_at',
      '''job_number'', i.snapshot->>''job_number'', ''at'', i.gone_at,
                           ''actor'', public.change_actor_shown_internal(i.done_by, (select public.change_viewer_internal(v_tenant))))), i.gone_at'));
  v_edit jsonb;
begin
  if position('i.done_by' in v_source) > 0 then
    return;
  end if;
  for v_edit in select value from jsonb_array_elements(v_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'agent_today_v1 cambió: «%» no está una vez', left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end $$;

commit;
