-- Cuando no queda nada por revisar, se presupuesta (2026-12-23, R-183).
--
-- «Hoy» mandaba a diagnosticar, y al final de la lista, dos bicis que ya no lo necesitan:
--   - la que llegó con un pedido concreto («cambio de cámara trasera», «centrado»). En 180 días, 32 de 73 no
--     tuvieron su presupuesto el mismo día, y desde 20261223190000 lo pedido ya tiene precio;
--   - la que ya pasó por el Diagnóstico rápido y quedó sin cotizar: la otra lista de «Hoy» la daba por
--     revisada y ésta decía «Por diagnosticar».
-- A la hora de recibida sube a «Primero» con «Presupuestar». Si pidió revisar algo, o faltan preguntas, sigue
-- igual. La tabla también: su «Sigue» no cambia.
begin;
set local lock_timeout = '5s';

-- Hay algo que cobrar y nada por mirar: ni una revisión pedida, ni preguntas del Diagnóstico rápido.
create or replace function public.job_is_ready_to_quote_internal(p_tenant_id uuid, p_job_id uuid, p_asks jsonb)
returns boolean language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select coalesce(jsonb_array_length(p_asks), 0) > 0
     and not exists (select from jsonb_array_elements(p_asks) ask where ask->>'reason' in ('Revisión pedida', 'Pedido'))
     and not exists (
       select from public.mechanic_job_bikes link
         join public.mechanic_jobs job on job.id = link.job_id and job.tenant_id = link.tenant_id
        where link.tenant_id = p_tenant_id and link.job_id = p_job_id and public.quick_review_on_internal(p_tenant_id)
          and (public.quick_review_progress_internal(coalesce(nullif(btrim(link.work_requested), ''), job.client_request),
                 link.diagnosis_sheet_data)->>'missing')::integer > 0)
$$;

do $plan$
declare
  plan text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'job_move_plans_internal_v1'));
  today text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'agent_today_work_internal'));
  plan_at constant text := $a$        array[case when not offer and code = 'PENDIENTE' and j.phase ->> 'diagnosed_at' is null
                   then 'diagnose' else 'prepare_quote' end,
              case when not offer then 'to_workshop' end]$a$;
  step_at constant text := $a$           public.job_move_pending_step_internal_v1(plans.plan) as step,$a$;
  join_at constant text := $a$      cross join missing
$a$;
  first_at constant text := $a$                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null))),$a$;
begin
  if strpos(today, 'job_is_ready_to_quote_internal') > 0 then return; end if;
  if cardinality(string_to_array(plan, plan_at)) <> 2 or cardinality(string_to_array(today, step_at)) <> 2
     or cardinality(string_to_array(today, join_at)) <> 2 or cardinality(string_to_array(today, first_at)) <> 2 then
    raise exception 'Revisar la definición actual del plan del trabajo o de «Hoy»';
  end if;
  execute replace(plan, plan_at, $b$        -- Sigue el diagnóstico, y el presupuesto queda a mano: lo que pidió puede tener su precio.
        array[case when not offer and code = 'PENDIENTE' and j.phase ->> 'diagnosed_at' is null then 'diagnose' end,
              'prepare_quote', case when not offer then 'to_workshop' end]$b$);
  execute replace(replace(replace(today, step_at, $b$           case when ready.it then 'prepare_quote' else pending.step end as step, ready.it as ready_to_quote,$b$),
    join_at, join_at || $b$      cross join lateral (select public.job_move_pending_step_internal_v1(plans.plan) as step) pending
      -- No queda nada por mirar: sigue el presupuesto, si el plan lo deja abrir.
      cross join lateral (select case when pending.step = 'diagnose' and plans.plan->'steps' @> '[{"code":"prepare_quote"}]'
        then public.job_is_ready_to_quote_internal(p_tenant_id, active.job_id, missing.by_job->(active.job_id::text)->'asks') else false end as it) ready
$b$),
    first_at, $b$                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null
                      or (jobs.ready_to_quote and jobs.received_at < p_now - interval '1 hour')))),$b$);
end
$plan$;
revoke all on function public.job_is_ready_to_quote_internal(uuid, uuid, jsonb) from public, anon, authenticated, service_role;
commit;
