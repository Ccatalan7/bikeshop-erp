-- Trabajos activos: una sola regla en la base, la de la tabla del ERP.
--
-- El dueño, 2026-12-06: «donde chucha hay 17 trabajos weon? la tabla que mas
-- usamos nosotros, es la tabla de trabajos activos, es la mas importante… y
-- menos 12 con aprobacion pendiente, que es ese resumen de mierda».
--
-- El asistente contaba con su propia regla (sin fecha de término ni de
-- entrega, y por nombre de estado), no con la de la tabla. Decía 17
-- «abiertos» y 12 «esperando aprobación»; la tabla mostraba 14.
-- - Contaba dos trabajos de prueba.
-- - Dejaba fuera los terminados que esperan retiro y los entregados sin pagar.
-- - Llamaba «esperando aprobación» a casi todo presupuesto, porque el taller
--   no marca esa aprobación en el ERP.
--
-- workshop_active_jobs_internal_v1 es isMechanicJobOperationallyActive
-- (lib/modules/bikeshop/services/mechanic_job_visibility_policy.dart) en SQL.
-- Trae también lo que necesita la franja de la tabla para contar como ella
-- (pegas_table_page.dart: _buildJobTypeCounters y _financialSummaryForJobs).
-- Si una de las dos reglas cambia, la otra cambia en la misma tarea:
-- supabase/tests/ai_assistant_business_snapshot.sql fija cada caso.
--
-- El resumen del negocio pasa a assistant_get_business_snapshot_v2. Su taller
-- trae la franja de la tabla: activos, bicicletas, ítems, garantías,
-- presupuestos, cotizaciones y ventas; total, pagado, por cobrar,
-- presupuestado y cotizado; atrasados, por vencer y urgentes. No trae
-- «esperando aprobación». La plata sólo llega a quien puede ver ventas
-- (ai.read.sales), igual que el resto de las cifras de plata del asistente.
-- La v1 se borra cuando el gateway ya llama a la v2.
--
-- La búsqueda de trabajos (assistant_query_workshop_jobs_v3) gana el estado
-- «active»: exactamente los trabajos de la tabla. Los estados por etapa
-- (open, completed, delivered, cancelled) siguen iguales.

begin;

create or replace function public.workshop_active_jobs_internal_v1(p_tenant_id uuid)
returns table (
  job_id uuid,
  job_number text,
  workflow_kind text,
  intake_kind text,
  bike_count integer,
  is_open_warranty boolean,
  billed_total numeric,
  billed_paid numeric,
  proposal_total numeric,
  deadline timestamptz,
  priority text
)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $function$
  with job as (
    select j.id, j.job_number, j.workflow_kind, j.intake_kind, j.deadline,
      j.priority,
      coalesce(j.total_cost, 0) as total_cost,
      (j.invoice_id is not null or coalesce(j.is_invoiced, false)) as is_invoiced,
      coalesce(j.is_paid, false) as job_is_paid,
      coalesce(j.is_warranty_job, false) as is_warranty_job,
      j.quotation_status, j.quotation_valid_until,
      -- JobStatus.fromDbValue: mayúsculas, sin recortar.
      upper(coalesce(j.status, '')) as legacy_status,
      status.id is not null as has_custom_status,
      status.phase as custom_phase,
      coalesce(status.triggers_delivery, false) as status_triggers_delivery,
      lower(btrim(coalesce(status.code, ''))) as status_code,
      invoice.id is not null as has_invoice,
      -- InvoiceStatusX.fromName: recortado y con los alias en castellano.
      lower(btrim(coalesce(invoice.status, ''))) as invoice_status,
      coalesce(invoice.total, 0) as invoice_total,
      coalesce(invoice.paid_amount, 0) as invoice_paid,
      lower(btrim(coalesce(customer.name, ''))) as customer_key,
      -- Bike.displayName: marca, modelo y año; sin ninguno, «Bicicleta sin
      -- nombre».
      lower(btrim(case
        when bike.id is null then ''
        when coalesce(bike.brand, '') = '' and coalesce(bike.model, '') = ''
          and bike.year is null then 'Bicicleta sin nombre'
        else concat_ws(' ', nullif(bike.brand, ''), nullif(bike.model, ''),
          bike.year::text)
      end)) as bike_key,
      lower(concat_ws(' ', j.job_number, j.client_request, j.diagnosis,
        j.work_performed, j.notes, bike.brand, bike.model,
        bike.serial_number)) as audit_text
    from public.mechanic_jobs j
    left join public.job_statuses status
      on status.id = j.status_id and status.tenant_id = j.tenant_id
    left join public.sales_invoices invoice
      on invoice.id = j.invoice_id and invoice.tenant_id = j.tenant_id
    left join public.customers customer
      on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
    left join public.bikes bike
      on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
    where j.tenant_id = p_tenant_id
      and j.deleted_at is null
  ), judged as (
    select job.id, job.job_number, job.workflow_kind, job.intake_kind,
      job.deadline, job.priority, job.total_cost, job.has_invoice,
      job.invoice_total, job.invoice_paid, job.has_custom_status,
      job.custom_phase, job.legacy_status, job.is_invoiced,
      job.is_warranty_job,
      -- mechanicJobMatchesTestFixture
      (job.customer_key = 'test' or starts_with(job.customer_key, 'test ')
        or job.bike_key = 'test' or starts_with(job.bike_key, 'test ')
        or strpos(job.audit_text, '[test') > 0
        or strpos(job.audit_text, 'test perfil') > 0
        or strpos(job.audit_text, 'test data') > 0
        or strpos(job.audit_text, 'sandbox') > 0
        or strpos(job.audit_text, 'dummy') > 0) as is_test_fixture,
      -- isMechanicJobCurrentlyDelivered
      (job.legacy_status = 'ENTREGADO' or job.status_triggers_delivery
        or job.status_code = 'entregado') as is_delivered,
      case when job.has_invoice
        then job.invoice_status in ('paid', 'pagado', 'pagada')
        else job.job_is_paid
      end as is_paid,
      -- isMechanicJobSaleFullyPaid
      case
        when not job.has_invoice then job.job_is_paid
        when job.invoice_status in ('paid', 'pagado', 'pagada') then true
        when job.invoice_status in ('cancelled', 'canceled', 'cancelado',
          'cancelada', 'anulado', 'anulada') then false
        else (case when job.invoice_total > 0 then job.invoice_total
                else job.total_cost end) > 0.01
          and job.invoice_paid >= (case when job.invoice_total > 0
                then job.invoice_total else job.total_cost end) - 0.01
      end as sale_fully_paid,
      (job.workflow_kind = 'quotation'
        and coalesce(job.intake_kind, '') <> 'bike') as is_standalone_quotation,
      -- effectiveQuotationStatus: sólo una propuesta pendiente vence por fecha.
      case
        when job.quotation_status in ('approved', 'rejected', 'expired')
          then job.quotation_status
        when job.quotation_valid_until is not null
          and job.quotation_valid_until <= now() then 'expired'
        else 'pending'
      end as effective_quotation_status
    from job
  )
  select judged.id, judged.job_number, judged.workflow_kind,
    judged.intake_kind,
    (select count(*)::integer
       from public.mechanic_job_bikes job_bike
      where job_bike.job_id = judged.id
        and job_bike.tenant_id = p_tenant_id),
    -- Garantías de la franja: las que no llegaron a una fase terminada.
    judged.workflow_kind = 'warranty' and not (case
      when judged.has_custom_status
        then coalesce(judged.custom_phase, '') = 'complete'
      else judged.legacy_status in ('FINALIZADO', 'ENTREGADO', 'CANCELADO')
    end),
    -- _financialSummaryForJobs: presupuestos y cotizaciones van aparte; lo
    -- demás suma la factura si la hay, o el total del trabajo.
    case when judged.workflow_kind = 'quotation' then 0
      when judged.has_invoice then judged.invoice_total
      else judged.total_cost end,
    case when judged.workflow_kind = 'quotation' then 0
      when judged.has_invoice then judged.invoice_paid
      else 0 end,
    case when judged.workflow_kind = 'quotation' then judged.total_cost
      else 0 end,
    judged.deadline, judged.priority
  from judged
  where not judged.is_test_fixture
    and case
      when judged.workflow_kind = 'sale'
        then judged.legacy_status <> 'CANCELADO' and not judged.sale_fully_paid
      when judged.is_standalone_quotation
        and judged.effective_quotation_status in ('rejected', 'expired')
        then false
      when judged.legacy_status = 'CANCELADO' then false
      when judged.is_delivered and judged.is_invoiced and judged.is_paid
        then false
      when judged.is_warranty_job and judged.is_delivered
        and (judged.total_cost <= 0
          or (judged.is_invoiced and judged.is_paid)) then false
      else true
    end;
$function$;

revoke all on function public.workshop_active_jobs_internal_v1(uuid)
from public, anon, authenticated, service_role;

comment on function public.workshop_active_jobs_internal_v1(uuid) is
  'Los trabajos de la tabla Trabajos activos del ERP (isMechanicJobOperationallyActive), con lo que su franja cuenta. Interna: la llaman funciones del asistente que ya resolvieron el taller de quien pregunta.';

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

revoke all on function public.assistant_get_business_snapshot_v2(text)
from public, anon, authenticated, service_role;
grant execute on function public.assistant_get_business_snapshot_v2(text)
to authenticated;

comment on function public.assistant_get_business_snapshot_v2(text) is
  'Resumen del negocio para el asistente, atado a quien pregunta. El taller cuenta como la tabla Trabajos activos y trae su franja; la plata sólo con ai.read.sales. Sin nombres, identificadores ni texto libre.';

create or replace function public.assistant_query_workshop_jobs_v3(
  p_query text,
  p_horizon text,
  p_status text,
  p_priority text,
  p_limit integer
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $function$
declare
  v_authority record;
  v_query text;
  v_timezone text;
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
     or p_horizon not in ('any', 'today', 'tomorrow', 'week', 'overdue')
     or p_status not in ('any', 'active', 'open', 'completed', 'delivered', 'cancelled')
     or p_priority not in ('any', 'urgent', 'high', 'normal', 'low')
     or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
  into strict v_timezone
  from public.tenants tenant
  where tenant.id = v_authority.tenant_id and tenant.is_active is true;
  if not exists (select 1 from pg_timezone_names zone where zone.name = v_timezone) then
    raise exception 'Tenant timezone is invalid' using errcode = '42501';
  end if;
  v_query := nullif(public.assistant_normalize_query_internal_v1(p_query), '');
  v_business_date := (statement_timestamp() at time zone v_timezone)::date;

  with active_jobs as materialized (
    select active.job_id
    from public.workshop_active_jobs_internal_v1(v_authority.tenant_id) active
    where p_status = 'active'
  ), bike_context as materialized (
    select job_bike.job_id,
      count(*)::integer bike_count,
      string_agg(
        nullif(btrim(concat_ws(' ', bike.brand, bike.model,
          case when bike.year is null then null else bike.year::text end)), ''),
        ' | ' order by job_bike.order_index, job_bike.id
      ) bike_summary
    from public.mechanic_job_bikes job_bike
    join public.bikes bike
      on bike.id = job_bike.bike_id and bike.tenant_id = job_bike.tenant_id
    where job_bike.tenant_id = v_authority.tenant_id
    group by job_bike.job_id
  ), candidates as materialized (
    select job.id entity_id, job.job_number, customer.name customer_name,
      coalesce(status.name, job.status) status_name,
      case
        when upper(coalesce(status.code, job.status, '')) in (
          'CANCELADO','CANCELADA','ANULADO','ANULADA','CANCELLED','CANCELED'
        ) then 'cancelled'
        when job.delivered_at is not null or coalesce(status.triggers_delivery, false)
          or upper(coalesce(status.code, job.status, '')) in ('ENTREGADO','ENTREGADA','DELIVERED')
          then 'delivered'
        when job.completed_at is not null or coalesce(status.phase, 'in_progress') = 'complete'
          or upper(coalesce(status.code, job.status, '')) in (
            'COMPLETADO','COMPLETADA','FINALIZADO','FINALIZADA','COMPLETED','COMPLETE'
          ) then 'completed'
        else 'open'
      end lifecycle_status,
      active_jobs.job_id is not null is_active,
      case upper(coalesce(job.priority, 'NORMAL'))
        when 'URGENTE' then 'urgent' when 'ALTA' then 'high'
        when 'BAJA' then 'low' else 'normal' end normalized_priority,
      job.priority, job.arrival_date, job.deadline, job.client_request,
      job.updated_at, invoice.invoice_number,
      coalesce(bike_context.bike_summary,
        nullif(btrim(concat_ws(' ', primary_bike.brand, primary_bike.model,
          case when primary_bike.year is null then null else primary_bike.year::text end)), '')
      ) bike_summary,
      coalesce(bike_context.bike_count, case when primary_bike.id is null then 0 else 1 end)
        bike_count
    from public.mechanic_jobs job
    join public.customers customer
      on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
    left join public.bikes primary_bike
      on primary_bike.id = job.bike_id and primary_bike.tenant_id = job.tenant_id
    left join bike_context on bike_context.job_id = job.id
    left join active_jobs on active_jobs.job_id = job.id
    left join public.sales_invoices invoice
      on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
    left join public.job_statuses status
      on status.id = job.status_id and status.tenant_id = job.tenant_id
    where job.tenant_id = v_authority.tenant_id and job.deleted_at is null
  ), matched as materialized (
    select candidates.entity_id, candidates.job_number,
      candidates.customer_name, candidates.status_name,
      candidates.lifecycle_status, candidates.normalized_priority,
      candidates.priority, candidates.arrival_date, candidates.deadline,
      candidates.client_request, candidates.updated_at,
      candidates.invoice_number, candidates.bike_summary,
      candidates.bike_count
    from candidates
    where (p_status = 'any'
        or (p_status = 'active' and is_active)
        or lifecycle_status = p_status)
      and (p_priority = 'any' or normalized_priority = p_priority)
      and case p_horizon
        when 'any' then true
        when 'overdue' then deadline is not null
          and (deadline at time zone v_timezone)::date < v_business_date
        when 'today' then deadline is not null
          and (deadline at time zone v_timezone)::date = v_business_date
        when 'tomorrow' then deadline is not null
          and (deadline at time zone v_timezone)::date = v_business_date + 1
        when 'week' then deadline is not null
          and (deadline at time zone v_timezone)::date
            between v_business_date and v_business_date + 6
        else false end
      and (v_query is null or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', job_number, customer_name, status_name, priority,
            client_request, invoice_number, bike_summary)
        )) = 0
      ))
    order by (deadline is null), deadline,
      case normalized_priority when 'urgent' then 0 when 'high' then 1
        when 'normal' then 2 else 3 end,
      updated_at desc, job_number, entity_id
    limit p_limit + 1
  ), numbered as (
    select matched.entity_id, matched.job_number, matched.customer_name,
      matched.status_name, matched.lifecycle_status,
      matched.normalized_priority, matched.priority, matched.arrival_date,
      matched.deadline, matched.client_request, matched.updated_at,
      matched.invoice_number, matched.bike_summary, matched.bike_count,
      row_number() over (order by (deadline is null), deadline,
      case normalized_priority when 'urgent' then 0 when 'high' then 1
        when 'normal' then 2 else 3 end,
      updated_at desc, job_number, entity_id) ordinal
    from matched
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'entityId', entity_id,
      'jobNumber', public.assistant_truncate_utf8_internal_v1(job_number, 80),
      'customerName', public.assistant_truncate_utf8_internal_v1(customer_name, 160),
      'status', public.assistant_truncate_utf8_internal_v1(status_name, 100),
      'priority', public.assistant_truncate_utf8_internal_v1(priority, 40),
      'arrivalDate', arrival_date,
      'deliveryDeadline', deadline,
      'clientRequest', nullif(public.assistant_truncate_utf8_internal_v1(
        coalesce(client_request, ''), 500), ''),
      'assignedTechnicianName', null,
      'invoiceNumber', nullif(public.assistant_truncate_utf8_internal_v1(
        coalesce(invoice_number, ''), 100), ''),
      'bikeSummary', nullif(public.assistant_truncate_utf8_internal_v1(
        coalesce(bike_summary, ''), 240), ''),
      'bikeCount', bike_count
    ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb), count(*)
  into v_items, v_total from numbered;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > p_limit
  );
end;
$function$;

revoke all on function public.assistant_query_workshop_jobs_v3(
  text, text, text, text, integer
) from public, anon, authenticated, service_role;
grant execute on function public.assistant_query_workshop_jobs_v3(
  text, text, text, text, integer
) to authenticated;

commit;
