-- Un «sí, dale» a un presupuesto, o un «ya está lista», se lee al minuto y no a los trece.
--
-- Claude esperaba diez minutos de silencio más la vuelta de cada cinco: lo típico eran trece desde el último mensaje.
-- El taller mueve el trabajo a mano quince minutos después del sí y tres después de avisar que está lista, así que
-- Claude llegaba tarde y en tres días movió una sola cosa (45 días medidos el 31-12-2026: 62 pasos a Comenzar, 20 con
-- un sí del cliente antes; 81 a Terminado, 23 con el aviso antes).
--
-- Lo que no mueve la tabla sigue esperando su calma: leerlo antes no cambia nada y costaría una lectura de más.
-- Quién puede hacer qué no cambia: la compuerta es la de siempre (`claude_act_hold_internal`), y si alguien escribe
-- mientras Claude lee, se abstiene.
--
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md. Prueba: supabase/tests/a_yes_is_read_right_away.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231810000_a_yes_is_read_right_away.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '1min';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- ¿Lo último que se escribieron puede mover un trabajo? El cliente dice que sí con un presupuesto esperando, o el
-- taller cuenta que ya está lista o que la está reparando. Sólo decide cuándo se lee; qué se hace lo decide Claude.
create function public.chat_moves_a_job_internal(p_tenant_id uuid, p_conversation_id uuid, p_customer_id uuid)
returns boolean
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (
    select 1
      from public.messages said
     where said.tenant_id = p_tenant_id
       and said.conversation_id = p_conversation_id
       and said.created_at > clock_timestamp() - interval '15 minutes'
       and coalesce(said.type, 'text') = 'text'
       and length(said.content) <= 200
       and said.message_sequence > coalesce((
             select max(review.to_sequence) from public.chat_reviews review
              where review.tenant_id = p_tenant_id and review.conversation_id = p_conversation_id and review.state = 'done'), 0)
       and case said.message_direction
             when 'inbound' then
               lower(said.content) ~ '(^|[^a-záéíóúñ])(s[ií]+|dale|oka?y?|okey|vale|ya|listo|perfecto|bueno|aprob[a-zóé]*|acept[a-zóé]*|h[aá]g[a-záé]+|d[eé]mosle|vamos|adelante|conforme|de acuerdo|me parece)([^a-záéíóúñ]|$)|👍|👌'
               and exists (
                 select 1 from public.mechanic_jobs job
                  where job.tenant_id = p_tenant_id and job.customer_id = p_customer_id and job.deleted_at is null
                    and upper(btrim(job.status)) = any (public.chat_review_waiting_statuses_internal(p_tenant_id)))
             when 'outbound' then
               said.sender_id is not null
               and not public.chat_after_hours_is_automatic_internal(said.metadata)
               and lower(said.content) ~ '(^|[^a-záéíóúñ])(list[ao]s?|terminad[ao]s?|terminamos|termin[eé]|reparando|trabajando|comenzamos|empezamos|empezando|partimos)([^a-záéíóúñ]|$)'
               and exists (
                 select 1 from public.mechanic_jobs job
                  where job.tenant_id = p_tenant_id and job.customer_id = p_customer_id and job.deleted_at is null
                    and upper(btrim(job.status)) not in ('FINALIZADO', 'PROBADO', 'ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'))
             else false
           end);
$$;
revoke all on function public.chat_moves_a_job_internal(uuid, uuid, uuid) from public, anon, authenticated, service_role;
comment on function public.chat_moves_a_job_internal(uuid, uuid, uuid) is
  'Si lo último del chat puede mover un trabajo (un sí con un presupuesto esperando, o el taller avisa que está lista): se lee al minuto y no a los diez.';

-- Un minuto de silencio basta para esos; los demás esperan lo de siempre.
select pg_temp.patch_function('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$            or last_message.last_at < clock_timestamp()
                 - make_interval(mins => v_runtime.quiet_minutes))
$old$,
$new$            or last_message.last_at < clock_timestamp()
                 - make_interval(mins => v_runtime.quiet_minutes)
            -- Un sí o un «ya está lista» mueven la tabla: se leen al minuto (20261231810000).
            or (last_message.last_at < clock_timestamp() - interval '1 minute'
                and public.chat_moves_a_job_internal(
                      binding.tenant_id, binding.conversation_id, binding.customer_id)))
$new$)));

-- Las conversaciones que hay que leer al minuto, y desde cuándo.
create function public.chat_moves_pending_internal(p_now timestamptz)
returns table (conversation_id uuid, due_at timestamptz)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with recent as (
    select said.tenant_id, said.conversation_id, max(said.created_at) as last_at, max(said.message_sequence) as last_sequence
      from public.messages said
     where said.created_at > p_now - interval '15 minutes'
       and said.message_direction in ('inbound', 'outbound')
     group by said.tenant_id, said.conversation_id
  )
  select recent.conversation_id, recent.last_at + interval '1 minute'
    from recent
    join lateral (
      select binding.customer_id from public.whatsapp_conversation_bindings binding
       where binding.tenant_id = recent.tenant_id and binding.conversation_id = recent.conversation_id and binding.customer_id is not null
       order by binding.last_inbound_at desc nulls last limit 1) who on true
   where public.chat_review_tenant_mode_internal(recent.tenant_id) = 'act'
     and not exists (
       select 1 from public.chat_reviews review
        where review.tenant_id = recent.tenant_id and review.conversation_id = recent.conversation_id
          and (review.state in ('dispatched', 'running')
               or (review.state = 'done' and review.to_sequence >= recent.last_sequence)
               or (review.state = 'failed' and review.finished_at > p_now - interval '30 minutes')))
     and public.chat_moves_a_job_internal(recent.tenant_id, recent.conversation_id, who.customer_id);
$$;
revoke all on function public.chat_moves_pending_internal(timestamptz) from public, anon, authenticated, service_role;

create function public.chat_moves_run_internal(p_now timestamptz default clock_timestamp())
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_chats uuid[];
begin
  select array_agg(pending.conversation_id) into v_chats
    from public.chat_moves_pending_internal(p_now) pending where pending.due_at <= p_now;
  if v_chats is null then
    return jsonb_build_object('read', 0);
  end if;
  return jsonb_build_object('read', public.dispatch_chat_reviews(v_chats));
end;
$$;
revoke all on function public.chat_moves_run_internal(timestamptz) from public, anon, authenticated, service_role;

-- Con la lectura apagada, o fuera de su horario, no hay nada que esperar.
create function public.chat_moves_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select min(pending.due_at)
    from public.chat_review_runtime runtime
   cross join lateral public.chat_moves_pending_internal(p_now) pending
   where runtime.singleton and runtime.enabled
     and extract(hour from p_now at time zone 'America/Santiago') between 9 and 20;
$$;
revoke all on function public.chat_moves_next_due_internal(timestamptz) from public, anon, authenticated, service_role;

-- Un trabajador más de la pasada única (AGENT_DATABASE_CONTRACT.md, «Las tareas de cada minuto»).
select pg_temp.patch_function('public.work_workers_internal()'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    'chat_after_hours',
$old$,
$new$    'chat_after_hours',
    'chat_moves',
$new$)));
select pg_temp.patch_function('public.work_run_internal(text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    when 'ready_button' then
$old$,
$new$    when 'chat_moves' then
      return public.chat_moves_run_internal(clock_timestamp());
    when 'ready_button' then
$new$)));
select pg_temp.patch_function('public.work_next_due_internal(text,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    when 'ready_button' then
$old$,
$new$    when 'chat_moves' then
      return public.chat_moves_next_due_internal(p_now);
    when 'ready_button' then
$new$)));

create trigger work_wake_chat_moves
  after insert on public.messages
  for each row
  when (new.message_direction in ('inbound', 'outbound') and coalesce(new.type, 'text') = 'text' and length(new.content) <= 200)
  execute function public.work_wake_from_row('chat_moves');

commit;
