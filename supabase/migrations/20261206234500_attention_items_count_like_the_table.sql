-- Lo que pide atención hoy o mañana cuenta los trabajos como la tabla
-- «Trabajos activos», igual que el resumen del negocio (20261206234000).
--
-- assistant_list_attention_items_v1 elegía los trabajos atrasados o por
-- entregar con la misma regla propia que tenía el resumen viejo: incluía
-- trabajos de prueba y dejaba fuera los terminados que esperan retiro y los
-- entregados sin pagar. Ahora son los trabajos de la tabla con su plazo
-- vencido o del día: lo que el dueño ve atrasado en su tabla. Las tareas no
-- cambian.

begin;

create or replace function public.assistant_list_attention_items_v1(p_horizon text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_target_date date;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.operational'
  ) authority;
  if p_horizon is null or p_horizon not in ('today', 'tomorrow') then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_target_date := public.tenant_business_date(v_authority.tenant_id)
    + case when p_horizon = 'tomorrow' then 1 else 0 end;

  with candidates as materialized (
    select
      'workshop'::text source,
      case when public.tenant_business_date(job.tenant_id, job.deadline) < v_target_date
        then 'overdue' else 'due' end reason,
      public.assistant_truncate_utf8_internal_v1(
        concat(job.job_number, ' · ', customer.name), 160
      ) title,
      nullif(public.assistant_truncate_utf8_internal_v1(coalesce(job.client_request, ''), 500), '') detail,
      case upper(coalesce(job.priority, 'NORMAL'))
        when 'URGENTE' then 0 when 'ALTA' then 1 when 'NORMAL' then 2 else 3 end priority_rank,
      job.deadline due_at
    from public.workshop_active_jobs_internal_v1(v_authority.tenant_id) active
    join public.mechanic_jobs job
      on job.id = active.job_id and job.tenant_id = v_authority.tenant_id
    join public.customers customer
      on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
    where job.deadline is not null
      and public.tenant_business_date(job.tenant_id, job.deadline) <= v_target_date
    union all
    select
      'task'::text source,
      case when public.tenant_business_date(task.tenant_id, task.due_date) < v_target_date
        then 'overdue' else 'due' end reason,
      public.assistant_truncate_utf8_internal_v1(task.title, 160) title,
      nullif(public.assistant_truncate_utf8_internal_v1(coalesce(task.description, ''), 500), '') detail,
      case lower(coalesce(task.priority, 'normal'))
        when 'urgent' then 0 when 'high' then 1 when 'normal' then 2 else 3 end priority_rank,
      task.due_date due_at
    from public.smart_tasks task
    where task.tenant_id = v_authority.tenant_id
      and task.status not in ('completed', 'cancelled')
      and task.due_date is not null
      and public.tenant_business_date(task.tenant_id, task.due_date) <= v_target_date
    order by priority_rank, due_at, title
    limit 7
  ), numbered as (
    select source, reason, title, detail, priority_rank, due_at,
      row_number() over (
      order by priority_rank, due_at, title
    ) ordinal from candidates
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'source', source,
      'reason', reason,
      'title', title,
      'detail', detail,
      'priorityRank', priority_rank,
      'dueAt', due_at
    ) order by ordinal) filter (where ordinal <= 6), '[]'::jsonb),
    count(*)
  into v_items, v_total from numbered;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > 6
  );
end;
$function$;

revoke all on function public.assistant_list_attention_items_v1(text)
from public, anon, authenticated, service_role;
grant execute on function public.assistant_list_attention_items_v1(text)
to authenticated;

commit;
