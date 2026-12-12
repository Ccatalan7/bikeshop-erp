-- El asistente no muestra a nadie la tarea privada de otro.
--
-- Una tarea privada (`visibility = 'private'`) la ven sólo quien la creó y su
-- asignado: así lo deciden la política de `smart_tasks` y
-- `smart_task_can_view_v1`. Las cuatro lecturas de tareas del asistente son
-- `security definer` y saltaban esa política: el resumen, la lista de
-- atención, la consulta filtrada y la búsqueda contaban y devolvían por título
-- cualquier tarea del taller. Hoy no hay tareas privadas (87 tareas, todas de
-- equipo; inspección del 2026-12-12), así que ninguna cifra cambia.
--
-- La regla queda en una sola función que las cuatro llaman. La política y
-- `smart_task_can_view_v1` dicen lo mismo con sus palabras; juntarlas toca la
-- política de una tabla viva y queda anotado en la inspección.

create or replace function public.smart_task_visible_to_internal_v1(
  p_visibility text,
  p_created_by uuid,
  p_assigned_to uuid,
  p_actor uuid
)
returns boolean
language sql
immutable
set search_path = pg_catalog, public, pg_temp
as $function$
  select p_visibility in ('team', 'company')
    or (p_actor is not null and (p_created_by = p_actor or p_assigned_to = p_actor));
$function$;

revoke all on function public.smart_task_visible_to_internal_v1(text, uuid, uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.assistant_query_tasks_v2(
  p_query text,
  p_horizon text,
  p_status text,
  p_priority text,
  p_assignee text,
  p_limit integer
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_authority record;
  v_query text;
  v_business_date date;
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

  if octet_length(coalesce(p_query, '')) > 240
     or p_horizon is null
     or p_horizon not in ('any', 'today', 'tomorrow', 'week', 'overdue')
     or p_status is null
     or p_status not in ('any', 'pending', 'in_progress', 'completed', 'cancelled')
     or p_priority is null
     or p_priority not in ('any', 'urgent', 'high', 'normal', 'low')
     or p_assignee is null
     or p_assignee not in ('any', 'me', 'unassigned')
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;

  v_query := nullif(public.assistant_normalize_query_internal_v1(p_query), '');
  v_business_date := public.tenant_business_date(v_authority.tenant_id);

  with matched as materialized (
    select task.id entity_id, task.title, lower(task.status) status,
      lower(task.priority) priority, task.due_date, task.updated_at,
      case when task.assigned_to = v_authority.actor_user_id
        then 'Tú' else null end assignee_name,
      job.job_number linked_context
    from public.smart_tasks task
    left join public.mechanic_jobs job
      on job.id = task.linked_job_id and job.tenant_id = task.tenant_id
    where task.tenant_id = v_authority.tenant_id
      and public.smart_task_visible_to_internal_v1(
        task.visibility, task.created_by, task.assigned_to,
        v_authority.actor_user_id)
      and (p_status = 'any' or lower(task.status) = p_status)
      and (p_priority = 'any' or lower(task.priority) = p_priority)
      and case p_assignee
        when 'any' then true
        when 'me' then task.assigned_to = v_authority.actor_user_id
        when 'unassigned' then task.assigned_to is null
        else false
      end
      and case p_horizon
        when 'any' then true
        when 'overdue' then task.due_date is not null and
          public.tenant_business_date(v_authority.tenant_id, task.due_date)
            < v_business_date
        when 'today' then task.due_date is not null and
          public.tenant_business_date(v_authority.tenant_id, task.due_date)
            = v_business_date
        when 'tomorrow' then task.due_date is not null and
          public.tenant_business_date(v_authority.tenant_id, task.due_date)
            = v_business_date + 1
        when 'week' then task.due_date is not null and
          public.tenant_business_date(v_authority.tenant_id, task.due_date)
            between v_business_date and v_business_date + 6
        else false
      end
      and (v_query is null or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', task.title, task.description, task.status,
            task.priority, job.job_number,
            case when task.assigned_to = v_authority.actor_user_id
              then 'tu' end)
        )) = 0
      ))
    order by (task.due_date is null), task.due_date,
      case lower(task.priority)
        when 'urgent' then 0 when 'high' then 1
        when 'normal' then 2 else 3 end,
      task.updated_at desc, task.title, task.id
    limit p_limit + 1
  ), numbered as (
    select entity_id, title, status, priority, due_date, assignee_name,
      linked_context,
      row_number() over (order by (due_date is null), due_date,
        case priority
          when 'urgent' then 0 when 'high' then 1
          when 'normal' then 2 else 3 end,
        updated_at desc, title, entity_id
      ) ordinal
    from matched
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'entityId', entity_id,
      'title', public.assistant_truncate_utf8_internal_v1(title, 160),
      'status', public.assistant_truncate_utf8_internal_v1(status, 40),
      'priority', public.assistant_truncate_utf8_internal_v1(priority, 40),
      'dueDate', due_date,
      'assigneeName', nullif(public.assistant_truncate_utf8_internal_v1(
        coalesce(assignee_name, ''), 160), ''),
      'linkedContext', nullif(public.assistant_truncate_utf8_internal_v1(
        coalesce(linked_context, ''), 180), '')
    ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb),
    count(*)
  into v_items, v_total
  from numbered;

  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > p_limit
  );
end;
$$;

create or replace function public.assistant_search_tasks_v1(
  p_query text,
  p_limit integer default 10
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_authority record;
  v_query text;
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
  if octet_length(coalesce(p_query, '')) not between 1 and 240
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := public.assistant_normalize_query_internal_v1(p_query);
  if v_query = '' then raise exception 'Invalid AI tool arguments' using errcode = '22023'; end if;

  with matched as materialized (
    select task.id entity_id, task.title, task.status, task.priority, task.due_date,
      task.updated_at,
      case when task.assigned_to = v_authority.actor_user_id
        then 'Tú' else null end assignee_name,
      coalesce(job.job_number, customer.name) linked_context
    from public.smart_tasks task
    left join public.mechanic_jobs job on job.id = task.linked_job_id
      and job.tenant_id = task.tenant_id
    left join public.customers customer on customer.id = task.linked_customer_id
      and customer.tenant_id = task.tenant_id
    where task.tenant_id = v_authority.tenant_id
      and public.smart_task_visible_to_internal_v1(
        task.visibility, task.created_by, task.assigned_to,
        v_authority.actor_user_id)
      and not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', task.title, task.description, task.status, task.priority,
            case when task.assigned_to = v_authority.actor_user_id then 'tu' end,
            job.job_number, customer.name)
        )) = 0
      )
    order by task.updated_at desc, task.title
    limit p_limit + 1
  ), numbered as (
    select entity_id, title, status, priority, due_date, assignee_name, linked_context,
      row_number() over (order by updated_at desc, title) ordinal
    from matched
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'entityId', entity_id,
      'title', public.assistant_truncate_utf8_internal_v1(title, 160),
      'status', public.assistant_truncate_utf8_internal_v1(status, 40),
      'priority', public.assistant_truncate_utf8_internal_v1(priority, 40),
      'dueDate', due_date,
      'assigneeName', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(assignee_name, ''), 160), ''),
      'linkedContext', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(linked_context, ''), 180), '')
    ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb),
    count(*) into v_items, v_total from numbered;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > p_limit
  );
end;
$$;

create or replace function public.assistant_get_business_snapshot_v2(p_horizon text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $function$
declare
  v_authority record;
  v_business_date date;
  v_end_date date;
  v_sees_money boolean;
  v_workshop jsonb;
  v_tasks jsonb;
  v_inventory jsonb;
  v_active_count bigint;
  v_bicycle_count bigint;
  v_item_count bigint;
  v_warranty_count bigint;
  v_budget_count bigint;
  v_quotation_count bigint;
  v_sale_count bigint;
  v_total numeric;
  v_paid numeric;
  v_budget_amount numeric;
  v_quotation_amount numeric;
  v_open_count bigint;
  v_overdue_count bigint;
  v_due_count bigint;
  v_urgent_count bigint;
  v_assigned_to_me_count bigint;
  v_tracked_item_count bigint;
  v_low_stock_count bigint;
  v_out_of_stock_count bigint;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.operational'
  ) authority;

  if p_horizon is null
     or p_horizon not in ('today', 'tomorrow', 'next_7_days') then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;

  v_business_date := public.tenant_business_date(v_authority.tenant_id);
  v_end_date := v_business_date + case p_horizon
    when 'today' then 0
    when 'tomorrow' then 1
    else 6
  end;
  v_sees_money := coalesce(v_authority.capabilities ? 'ai.read.sales', false);

  begin
    with active_jobs as materialized (
      select active.workflow_kind, active.intake_kind, active.bike_count,
        active.is_open_warranty, active.billed_total, active.billed_paid,
        active.proposal_total, active.deadline, active.priority
      from public.workshop_active_jobs_internal_v1(v_authority.tenant_id) active
    )
    select count(*),
      coalesce(sum(bike_count) filter (where intake_kind = 'bike'), 0),
      count(*) filter (
        where workflow_kind <> 'quotation' and intake_kind = 'component'
      ),
      count(*) filter (where is_open_warranty),
      count(*) filter (
        where workflow_kind = 'quotation' and intake_kind = 'bike'
      ),
      count(*) filter (
        where workflow_kind = 'quotation'
          and coalesce(intake_kind, '') <> 'bike'
      ),
      count(*) filter (where workflow_kind = 'sale'),
      coalesce(sum(billed_total), 0),
      coalesce(sum(billed_paid), 0),
      coalesce(sum(proposal_total) filter (where intake_kind = 'bike'), 0),
      coalesce(sum(proposal_total)
        filter (where coalesce(intake_kind, '') <> 'bike'), 0),
      count(*) filter (
        where deadline is not null
          and public.tenant_business_date(v_authority.tenant_id, deadline)
            < v_business_date
      ),
      count(*) filter (
        where deadline is not null
          and public.tenant_business_date(v_authority.tenant_id, deadline)
            between v_business_date and v_end_date
      ),
      count(*) filter (where upper(coalesce(priority, '')) = 'URGENTE')
    into v_active_count, v_bicycle_count, v_item_count, v_warranty_count,
      v_budget_count, v_quotation_count, v_sale_count, v_total, v_paid,
      v_budget_amount, v_quotation_amount, v_overdue_count, v_due_count,
      v_urgent_count
    from active_jobs;

    v_workshop := jsonb_build_object(
      'source', 'workshop_jobs',
      'sourceStatus', case when v_active_count = 0
        then 'verifiedEmpty' else 'success' end,
      'horizon', p_horizon,
      'activeCount', v_active_count,
      'bicycleCount', v_bicycle_count,
      'itemCount', v_item_count,
      'warrantyCount', v_warranty_count,
      'budgetCount', v_budget_count,
      'quotationCount', v_quotation_count,
      'saleCount', v_sale_count,
      'totalAmount', case when v_sees_money then round(v_total)::bigint end,
      'paidAmount', case when v_sees_money then round(v_paid)::bigint end,
      'outstandingAmount', case when v_sees_money
        then round(greatest(v_total - v_paid, 0))::bigint end,
      'budgetAmount', case when v_sees_money
        then round(v_budget_amount)::bigint end,
      'quotationAmount', case when v_sees_money
        then round(v_quotation_amount)::bigint end,
      'overdueCount', v_overdue_count,
      'dueInHorizonCount', v_due_count,
      'urgentCount', v_urgent_count
    );
  exception when others then
    v_workshop := jsonb_build_object(
      'source', 'workshop_jobs', 'sourceStatus', 'unavailable',
      'horizon', p_horizon, 'activeCount', null, 'bicycleCount', null,
      'itemCount', null, 'warrantyCount', null, 'budgetCount', null,
      'quotationCount', null, 'saleCount', null, 'totalAmount', null,
      'paidAmount', null, 'outstandingAmount', null, 'budgetAmount', null,
      'quotationAmount', null, 'overdueCount', null,
      'dueInHorizonCount', null, 'urgentCount', null
    );
  end;

  begin
    with active_tasks as materialized (
      select task.due_date, task.priority, task.assigned_to
      from public.smart_tasks task
      where task.tenant_id = v_authority.tenant_id
        and public.smart_task_visible_to_internal_v1(
          task.visibility, task.created_by, task.assigned_to,
          v_authority.actor_user_id)
        and lower(coalesce(task.status, '')) not in ('completed', 'cancelled')
    )
    select count(*),
      count(*) filter (
        where due_date is not null
          and public.tenant_business_date(v_authority.tenant_id, due_date)
            < v_business_date
      ),
      count(*) filter (
        where due_date is not null
          and public.tenant_business_date(v_authority.tenant_id, due_date)
            between v_business_date and v_end_date
      ),
      count(*) filter (where lower(coalesce(priority, '')) = 'urgent'),
      count(*) filter (where assigned_to = v_authority.actor_user_id)
    into v_open_count, v_overdue_count, v_due_count, v_urgent_count,
      v_assigned_to_me_count
    from active_tasks;

    v_tasks := jsonb_build_object(
      'source', 'tasks',
      'sourceStatus', case when v_open_count = 0
        then 'verifiedEmpty' else 'success' end,
      'horizon', p_horizon,
      'openCount', v_open_count,
      'overdueCount', v_overdue_count,
      'dueInHorizonCount', v_due_count,
      'urgentCount', v_urgent_count,
      'assignedToMeCount', v_assigned_to_me_count
    );
  exception when others then
    v_tasks := jsonb_build_object(
      'source', 'tasks', 'sourceStatus', 'unavailable',
      'horizon', p_horizon, 'openCount', null, 'overdueCount', null,
      'dueInHorizonCount', null, 'urgentCount', null,
      'assignedToMeCount', null
    );
  end;

  begin
    with tracked_inventory as materialized (
      select case when coalesce(product.is_set, false)
          then public.get_full_sets_count(product.id)
          else coalesce(product.stock_quantity, product.inventory_qty, 0)
        end as available_stock,
        greatest(coalesce(product.min_stock_level, 0), 0) as minimum_stock
      from public.products product
      where product.tenant_id = v_authority.tenant_id
        and product.is_active is true
        and coalesce(product.track_stock, true) is true
        and coalesce(product.is_service, false) is false
        and coalesce(product.purchase_treatment, 'inventory') = 'inventory'
    )
    select count(*),
      count(*) filter (where available_stock > 0 and available_stock <= minimum_stock),
      count(*) filter (where available_stock <= 0)
    into v_tracked_item_count, v_low_stock_count, v_out_of_stock_count
    from tracked_inventory;

    v_inventory := jsonb_build_object(
      'source', 'inventory',
      'sourceStatus', case when v_tracked_item_count = 0
        then 'verifiedEmpty' else 'success' end,
      'horizon', p_horizon,
      'trackedItemCount', v_tracked_item_count,
      'lowStockCount', v_low_stock_count,
      'outOfStockCount', v_out_of_stock_count
    );
  exception when others then
    v_inventory := jsonb_build_object(
      'source', 'inventory', 'sourceStatus', 'unavailable',
      'horizon', p_horizon, 'trackedItemCount', null,
      'lowStockCount', null, 'outOfStockCount', null
    );
  end;

  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id,
    jsonb_build_array(v_workshop, v_tasks, v_inventory),
    false
  );
end;
$function$;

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
      and public.smart_task_visible_to_internal_v1(
        task.visibility, task.created_by, task.assigned_to,
        v_authority.actor_user_id)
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

