-- Vuelta atrás de 20261231002000: «Hoy» vuelve a su orden de siempre, también para quien lo tenía por peso.
-- Para apagarlo sin volver atrás basta company_settings.agent_today_weight_mode = 'shadow'.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($b$  elsif p_kind in ('job_pickup', 'job_unclaimed') and p_data#>>'{doubt,what}' = 'delivered' then
    -- Pagó hace rato y sigue en «Terminado»: casi siempre se la llevó. Es un toque.
    v_why := v_why || jsonb_build_object('c', 'maybe_done', 'p', 32, 'at', p_data#>>'{doubt,at}');
  elsif p_kind in ('job_pickup', 'job_unclaimed') then
    v_why := v_why || jsonb_build_object('c', 'ready', 'p', 8, 'at', v_since);$b$, $a$  elsif p_kind in ('job_pickup', 'job_unclaimed') then
    v_why := v_why || jsonb_build_object('c', 'ready', 'p', 8, 'at', v_since);$a$),
  jsonb_build_array($b$    -- En su hora no se gasta con los días: al cerrar es ahora o es mañana.
    v_why := v_why || jsonb_build_object('c', case when p_group = 'first' then 'closing' else 'routine' end,
      'p', case when p_group = 'first' then 46 else 12 end, 'n', (p_data#>>'{cash,days}')::integer);
    v_owed := p_group = 'first';$b$, $a$    v_why := v_why || jsonb_build_object('c', 'routine', 'p', case when p_group = 'first' then 30 else 12 end, 'n', (p_data#>>'{cash,days}')::integer);
    v_owed := false;$a$),
  jsonb_build_array($b$    v_why := v_why || jsonb_build_object('c', 'due', 'on', p_data#>>'{bill,on}', 'p', case when p_data#>>'{bill,kind}' = 'vat' then 36 else 22 end);$b$, $a$    v_why := v_why || jsonb_build_object('c', 'due', 'on', p_data#>>'{bill,on}', 'p', 16);$a$),
  jsonb_build_array($b$  -- Repartida: a quien la tiene le va primero.
  if p_data#>>'{assignee,user_id}' = p_ctx->>'actor' then
    v_why := v_why || jsonb_build_object('c', 'assigned', 'p', 20);
  end if;
  if v_blocks > 0 then$b$, $a$  if v_blocks > 0 then$a$)));

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($b$  v_weight_of jsonb := '{}'::jsonb;
  v_arranged jsonb;
  v_result jsonb;$b$, $a$  v_weight_of jsonb := '{}'::jsonb;
  v_result jsonb;$a$),
  jsonb_build_array($b$      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
      -- Ordenada por lo que pesa (20261231002000), para quien ya la ve así.
      if public.agent_today_weight_rules_internal(v_tenant, v_actor) then
        v_arranged := public.agent_today_arranged_internal(v_rows, v_weights);
      end if;
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;
      v_arranged := null;$b$, $a$      perform public.agent_today_photo_internal(v_tenant, v_actor, v_now, v_weights);
    exception when others then
      raise warning 'agent_today_weights: % %', sqlstate, sqlerrm;
      v_weight_of := '{}'::jsonb;$a$),
  jsonb_build_array($b$    -- La app respeta el orden y el grupo que le llegan, sin reglas suyas encima.
    'by_weight', v_arranged is not null,
    'items', coalesce(v_arranged, ($b$, $a$    'items', coalesce(($a$)));

select pg_temp.patch_function('public.assistant_list_today_v1(integer)', jsonb_build_array(
  jsonb_build_array($b$  v_items jsonb;
  v_total integer;
  v_rows jsonb;
  v_arranged jsonb;
begin$b$, $a$  v_items jsonb;
  v_total integer;
begin$a$),
  jsonb_build_array($b$  v_rows := public.agent_today_rows_internal(v_tenant, v_actor, v_now);
  if public.agent_today_weight_rules_internal(v_tenant, v_actor) then
    v_arranged := public.agent_today_arranged_internal(v_rows, public.agent_today_weights_internal(v_tenant, v_actor, v_now, v_rows));
  end if;
  with listed as (
    select a.value->>'kind' as kind, a.value->>'group' as grp, a.value as data, a.n as ordinal
      from jsonb_array_elements(v_arranged) with ordinality a(value, n) where a.value->>'kind' <> 'source_down'
    union all
    select n.kind, n.grp, n.data, row_number() over ($b$, $a$  with listed as (
    select n.kind, n.grp, n.data, row_number() over ($a$),
  jsonb_build_array($b$      from jsonb_to_recordset(case when v_arranged is null then v_rows else '[]'::jsonb end)$b$, $a$      from jsonb_to_recordset(public.agent_today_rows_internal(v_tenant, v_actor, v_now))$a$)));

create or replace function public.agent_today_weights_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz, p_rows jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_owner uuid := public.agent_today_owner_internal(p_tenant_id);
  v_day date := public.tenant_business_date(p_tenant_id, p_now);
  v_ctx jsonb;
  v_people uuid[];
  v_rows jsonb;
begin
  v_ctx := jsonb_build_object('day', v_day, 'zone', public.workshop_time_zone_internal(p_tenant_id),
    'shown', public.agent_today_shown_internal(p_tenant_id, v_day, p_now),
    -- Lo que deja una visita típica: con eso se compara lo que todavía no tiene precio.
    'typical', (select round(percentile_cont(0.5) within group (order by job.total_cost)::numeric)
                  from public.mechanic_jobs job
                 where job.tenant_id = p_tenant_id and job.deleted_at is null and job.total_cost > 0
                   and job.delivered_at between p_now - interval '120 days' and p_now));
  v_people := array(
    select distinct profile.user_id
      from public.attendances shift
      join public.user_profiles profile on profile.employee_id = shift.employee_id and profile.tenant_id = p_tenant_id and profile.is_active
     where shift.tenant_id = p_tenant_id and shift.check_out is null and shift.check_in between p_now - interval '14 hours' and p_now);

  with listed as (
    select n.*, row_number() over (
             order by case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
                      n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key) as old_place
      from jsonb_to_recordset(p_rows) n(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
                                        data jsonb, later_until timestamptz)
     where (n.later_until is null or n.later_until <= p_now)
       and (n.audience = 'shop' or v_owner = p_actor or (v_owner is null and (select public.can_manage_tenant_accounting(p_tenant_id))))
       and public.agent_today_kind_reaches_me_internal(p_tenant_id, n.kind)
  ), weighed as materialized (
    select listed.*, public.agent_today_points_internal(listed.item_key, listed.kind, listed.grp, listed.rank, listed.data, p_now, v_ctx) as w
      from listed
  ), mine as (
    -- Lo que sólo decide quien manda va primero en su lista; lo del taller le llega cuando de verdad apura.
    select weighed.*, case when v_owner is distinct from p_actor then (weighed.w->>'score')::numeric
                           when weighed.audience = 'owner' then least(100, (weighed.w->>'score')::numeric + 8)
                           else (weighed.w->>'score')::numeric * 0.8 end as score
      from weighed
  ), placed as (
    select mine.*, row_number() over (order by mine.score desc, mine.old_place) as new_place from mine
  )
  select jsonb_agg(jsonb_build_object('key', placed.item_key, 'kind', placed.kind, 'group', placed.grp, 'old', placed.old_place, 'new', placed.new_place,
           'weight', jsonb_build_object('score', round(placed.score)::integer, 'why', placed.w->'why')) order by placed.old_place)
    into v_rows
    from placed;
  return jsonb_build_object('people', to_jsonb(v_people), 'rows', coalesce(v_rows, '[]'::jsonb));
end;
$$;

create or replace function public.agent_today_weight_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(s.value)) from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'agent_today_weight_mode'
      and lower(btrim(s.value)) in ('off', 'shadow', 'on')), 'shadow')
$$;

drop function public.agent_today_arranged_internal(jsonb, jsonb);
drop function public.agent_today_paid_internal(uuid, jsonb);
drop function public.agent_today_join_repeated_internal(jsonb);
drop function public.agent_today_weight_rules_internal(uuid, uuid);

commit;
