-- «Automático» dice qué se movió solo, y de quién.
--
-- La lista mostraba el título de la tarea que Claude había propuesto; un sí o una fecha no tienen, y salía «Claude
-- registró un chat». Ahora cada fila dice de quién es y qué pasó («Camila · aprobó $24.000, a COMENZAR»), con lo que
-- hace falta para deshacerla (`undo_id`). Entran también los trabajos que movió lo que hizo el cliente (aprobó con el
-- botón) o el taller (avisó que está lista), que hoy no se veían en ninguna parte.
--
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md. Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231120500_today_says_what_moved_alone.sql

begin;

set local lock_timeout = '3s';

create function public.claude_did_internal(p_tenant_id uuid, p_since timestamptz)
returns table(item jsonb, at timestamptz)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select jsonb_strip_nulls(jsonb_build_object(
           'what', 'chat', 'kind', action.kind, 'type', public.claude_act_type_internal(action), 'at', action.applied_at,
           'title', public.claude_act_title_internal(action), 'job_id', action.job_id, 'quote', left(action.quote, 160),
           'action_id', action.id, 'undo_id', 'chat_action:' || action.id, 'conversation_id', action.conversation_id)), action.applied_at
    from public.chat_review_actions action
   where action.tenant_id = p_tenant_id and action.state = 'applied' and action.applied_auto and action.applied_at > p_since
  union all
  -- Lo movió una regla, por lo que hizo el cliente o alguien del taller.
  select jsonb_strip_nulls(jsonb_build_object(
           'what', 'chat', 'kind', 'move', 'type', case moved.step when 'finish' then 'ready_button' else 'approved' end, 'at', moved.occurred_at,
           'title', concat_ws(' · ', coalesce(nullif(split_part(btrim(customer.name), ' ', 1), ''), job.job_number),
                      case moved.step when 'finish' then 'avisada, a ' else 'aprobó, a ' end || status.name),
           'job_id', job.id, 'undo_id', 'status:' || moved.id)), moved.occurred_at
    from public.mechanic_job_standing_moves moved
    join public.mechanic_jobs job on job.id = moved.job_id and job.tenant_id = moved.tenant_id and job.deleted_at is null
    left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
    left join public.job_statuses status on status.id = moved.to_status_id and status.tenant_id = moved.tenant_id
   where moved.tenant_id = p_tenant_id and moved.occurred_at > p_since and moved.step_source = 'accion'
     and (moved.step = 'finish' or (moved.step = 'approve' and moved.actor_user_id is null));
$$;

do $$
declare
  v_source text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
  v_old text := $old$        select jsonb_strip_nulls(jsonb_build_object('what', 'chat', 'kind', action.kind, 'at', action.applied_at,
                 'title', action.payload->>'tarea_titulo', 'action_id', action.id,
                 'conversation_id', action.conversation_id)), action.applied_at
          from public.chat_review_actions action
         where action.tenant_id = v_tenant and action.state = 'applied' and action.applied_auto
           and action.applied_at > v_now - interval '24 hours'
$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'agent_today_v1: la lista de lo automático no calza una vez';
  end if;
  execute replace(v_source, v_old, $new$        select did.item, did.at from public.claude_did_internal(v_tenant, v_now - interval '24 hours') did
$new$);
end;
$$;

revoke all on function public.claude_did_internal(uuid, timestamptz) from public, anon, authenticated, service_role;

commit;
