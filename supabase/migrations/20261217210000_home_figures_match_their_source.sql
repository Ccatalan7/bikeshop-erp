-- Inicio contra los datos (inspección del 2026-12-17). Mismas etiquetas y
-- mismo formato de respuesta; cambian las cifras que no calzaban con su fuente.
--
-- get_strategic_dashboard_metrics:
-- 1. «Carga actual» tenía otra regla de «activo» (18 contra 15 de la tabla
--    «Trabajos activos») y medía la antigüedad al fin del período elegido.
-- 2. Los trabajos de prueba contaban como entregas.
-- 3. Las facturas en borrador contaban como venta.
-- 4. «Entregas por semana» recortaba las ocho semanas al período: con «Este
--    mes» las de antes salían en cero. Y la semana partía en UTC.
-- 5. «Negocio abierto» contaba los feriados como abiertos (R-48).
-- get_income_period_details: el detalle devengado sumaba las ventas con IVA y
-- la barra, sin IVA. Ahora los dos leen las cuentas de ingreso del libro.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217210000_home_figures_match_their_source.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.get_strategic_dashboard_metrics(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_start timestamp with time zone := least(p_start_date, p_end_date);
  v_end timestamp with time zone := greatest(p_start_date, p_end_date);
  v_zone text;
  v_week date;
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required'
      using errcode = '42501';
  end if;

  if v_end = v_start then
    v_end := v_start + interval '1 day';
  end if;

  -- La última semana del gráfico: la del último momento del período, en la
  -- zona del taller.
  v_zone := public.workshop_time_zone_internal(v_tenant_id);
  v_week := date_trunc('week', (v_end - interval '1 microsecond') at time zone v_zone)::date;

  return (
    with
    physical_jobs as (
      select job.*
      from public.mechanic_jobs job
      left join public.customers customer
        on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
      left join public.bikes bike
        on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
      where job.tenant_id = v_tenant_id
        and job.deleted_at is null
        -- Los trabajos de prueba no son del taller (R-47).
        and not public.mechanic_job_is_test_fixture_internal(job.job_number,
          job.client_request, job.diagnosis, job.work_performed, job.notes,
          customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
        and coalesce(job.workflow_kind, 'service') in ('service', 'warranty', 'quotation')
        and coalesce(job.intake_kind, case when job.bike_id is null then 'unspecified' else 'bike' end)
          not in ('none')
    ),
    approval_decisions as (
      select
        event.job_id,
        event.to_quotation_status,
        event.occurred_at,
        extract(epoch from (event.occurred_at - job.arrival_date)) / 3600.0 as elapsed_hours
      from public.mechanic_job_mode_events event
      join physical_jobs job on job.id = event.job_id
      where event.tenant_id = v_tenant_id
        and event.event_type = 'quotation_status_changed'
        and event.to_quotation_status in ('approved', 'rejected')
        and event.occurred_at >= v_start
        and event.occurred_at < v_end
        and event.occurred_at >= job.arrival_date
    ),
    started_cycles as (
      select
        job.id,
        extract(epoch from (
          job.started_at - coalesce(job.approved_at, job.arrival_date)
        )) / 3600.0 as elapsed_hours
      from physical_jobs job
      where job.started_at >= v_start
        and job.started_at < v_end
        and job.started_at >= coalesce(job.approved_at, job.arrival_date)
    ),
    execution_cycles as (
      select
        job.id,
        extract(epoch from (job.completed_at - job.started_at)) / 3600.0 as elapsed_hours
      from physical_jobs job
      where job.completed_at >= v_start
        and job.completed_at < v_end
        and job.started_at is not null
        and job.completed_at >= job.started_at
    ),
    first_deliveries as (
      select
        event.job_id,
        min(event.occurred_at) as delivered_at
      from public.mechanic_job_delivery_events event
      where event.tenant_id = v_tenant_id
        and event.event_kind = 'delivered'
      group by event.job_id
    ),
    delivered_cycles as (
      select
        job.id,
        delivery.delivered_at,
        job.deadline,
        extract(epoch from (delivery.delivered_at - job.arrival_date)) / 3600.0 as elapsed_hours
      from physical_jobs job
      join first_deliveries delivery on delivery.job_id = job.id
      where delivery.delivered_at >= v_start
        and delivery.delivered_at < v_end
        and delivery.delivered_at >= job.arrival_date
    ),
    active_jobs as (
      select
        active.job_id,
        active.deadline,
        greatest(extract(epoch from (now() - job.arrival_date)) / 86400.0, 0) as age_days
      -- «Carga actual» es la tabla «Trabajos activos»: la misma regla y a esta
      -- hora, sin importar el período elegido (R-24).
      from public.workshop_active_jobs_internal_v1(v_tenant_id) active
      join public.mechanic_jobs job
        on job.id = active.job_id and job.tenant_id = v_tenant_id
    ),
    workshop_invoices as (
      select
        job.id as job_id,
        job.actual_labor_hours,
        job.estimated_duration_hours,
        job.labor_cost,
        invoice.id as invoice_id,
        invoice.date,
        coalesce(invoice.net_amount, invoice.subtotal, 0)::numeric as net_amount
      from physical_jobs job
      join public.sales_invoices invoice
        on invoice.id = job.invoice_id
       and invoice.tenant_id = v_tenant_id
      where invoice.date >= v_start
        and invoice.date < v_end
        and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
        and invoice.voided_at is null
        and coalesce(job.workflow_kind, 'service') in ('service', 'warranty')
    ),
    sales_invoice_scope as (
      select
        invoice.id,
        invoice.date,
        coalesce(invoice.net_amount, invoice.subtotal, 0)::numeric as net_amount,
        invoice.items
      from public.sales_invoices invoice
      where invoice.tenant_id = v_tenant_id
        and invoice.date >= v_start
        and invoice.date < v_end
        and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
        and invoice.voided_at is null
    ),
    invoice_items as (
      select
        invoice.id as invoice_id,
        invoice.date,
        item.value as item,
        case when line_totals.line_total > 0
          then invoice.net_amount / line_totals.line_total
          else 1 end as net_factor
      from sales_invoice_scope invoice
      cross join lateral (
        select coalesce(sum(
          case when coalesce(raw.value ->> 'line_total', '') ~ '^-?[0-9]+([.][0-9]+)?$'
            then (raw.value ->> 'line_total')::numeric else 0 end
        ), 0) as line_total
        from jsonb_array_elements(
          case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
        ) raw(value)
      ) line_totals
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
      ) item(value)
    ),
    classified_sales as (
      select
        invoice_id,
        date,
        nullif(item ->> 'product_id', '') as product_id,
        coalesce(nullif(item ->> 'product_name', ''), 'Producto') as product_name,
        case
          when (
            item ? 'is_service'
            and lower(coalesce(item ->> 'is_service', '')) in ('true', 't', '1')
          ) or lower(coalesce(item ->> 'item_type', '')) = 'service'
            then 'service'
          when (
            item ? 'is_service'
            and lower(coalesce(item ->> 'is_service', '')) in ('false', 'f', '0')
          ) or lower(coalesce(item ->> 'item_type', '')) in (
            'product', 'part', 'accessory'
          )
            then 'product'
          else 'unknown'
        end as sale_kind,
        case when coalesce(item ->> 'quantity', '') ~ '^-?[0-9]+([.][0-9]+)?$'
          then (item ->> 'quantity')::numeric else 0 end as quantity,
        (
          case when coalesce(item ->> 'line_total', '') ~ '^-?[0-9]+([.][0-9]+)?$'
            then (item ->> 'line_total')::numeric else 0 end
        ) * net_factor as net_sales,
        case when item ? 'cost'
          and coalesce(item ->> 'cost', '') ~ '^-?[0-9]+([.][0-9]+)?$'
          then (item ->> 'cost')::numeric
          else null end as unit_cost
      from invoice_items
    ),
    sales_mix as (
      select
        coalesce(sum(net_sales) filter (where sale_kind = 'product'), 0) as product_sales,
        coalesce(sum(net_sales) filter (where sale_kind = 'service'), 0) as service_sales,
        coalesce(sum(net_sales) filter (where sale_kind = 'unknown'), 0) as unknown_sales,
        coalesce(sum(net_sales) filter (where sale_kind = 'product' and unit_cost is not null), 0) as product_sales_with_cost,
        coalesce(sum(unit_cost * quantity) filter (where sale_kind = 'product' and unit_cost is not null), 0) as product_cogs
      from classified_sales
    ),
    workshop_sales_mix as (
      select
        coalesce(sum(line.net_sales) filter (where line.sale_kind = 'product'), 0) as product_sales,
        coalesce(sum(line.net_sales) filter (where line.sale_kind = 'service'), 0) as service_sales,
        coalesce(sum(line.net_sales) filter (where line.sale_kind = 'unknown'), 0) as unknown_sales
      from classified_sales line
      join workshop_invoices invoice on invoice.invoice_id = line.invoice_id
    ),
    product_sales as (
      select
        product_id,
        max(product_name) as product_name,
        sum(quantity) as units,
        sum(net_sales) as sales
      from classified_sales
      where product_id is not null and sale_kind = 'product'
      group by product_id
    ),
    business_capacity as (
      -- Las horas de verdad abiertas: turnos, feriados y días cerrados (R-48).
      select public.workshop_open_hours_internal(v_tenant_id, v_start, v_end) as open_hours
    ),
    mechanics as (
      select employee.id, coalesce(employee.hourly_rate, 0)::numeric as hourly_rate
      from public.employees employee
      where employee.tenant_id = v_tenant_id
        and lower(coalesce(employee.status, 'active')) = 'active'
        and lower(coalesce(employee.job_title, '')) ~ '^mec[aá]nico'
    ),
    mechanic_attendance as (
      select
        attendance.employee_id,
        greatest(
          extract(epoch from (
            least(coalesce(attendance.check_out, v_end), v_end)
              - greatest(attendance.check_in, v_start)
          )) / 3600.0 - coalesce(attendance.break_minutes, 0)::numeric / 60.0,
          0
        ) as attended_hours,
        mechanic.hourly_rate
      from public.attendances attendance
      join mechanics mechanic on mechanic.id = attendance.employee_id
      where attendance.tenant_id = v_tenant_id
        and attendance.check_in < v_end
        and coalesce(attendance.check_out, v_end) > v_start
        and lower(coalesce(attendance.status, '')) not in ('rejected', 'cancelled', 'canceled')
    ),
    payroll_cost as (
      select
        coalesce(sum(
          case when lower(coalesce(voucher.status, '')) = 'paid'
            then line.total_amount * greatest(
              0,
              least(voucher.period_end, (v_end at time zone 'America/Santiago')::date - 1)
                - greatest(voucher.period_start, (v_start at time zone 'America/Santiago')::date)
                + 1
            )::numeric / greatest(1, voucher.period_end - voucher.period_start + 1)
            else 0 end
        ), 0) as paid_cost,
        coalesce(sum(
          case when lower(coalesce(voucher.status, '')) <> 'paid'
            then line.total_amount * greatest(
              0,
              least(voucher.period_end, (v_end at time zone 'America/Santiago')::date - 1)
                - greatest(voucher.period_start, (v_start at time zone 'America/Santiago')::date)
                + 1
            )::numeric / greatest(1, voucher.period_end - voucher.period_start + 1)
            else 0 end
        ), 0) as pending_cost,
        count(*) as line_count
      from public.payroll_voucher_lines line
      join public.payroll_vouchers voucher
        on voucher.id = line.voucher_id
       and voucher.tenant_id = v_tenant_id
      join mechanics mechanic on mechanic.id = line.employee_id
      where line.tenant_id = v_tenant_id
        and line.is_included = true
        and voucher.period_start < (v_end at time zone 'America/Santiago')::date
        and voucher.period_end >= (v_start at time zone 'America/Santiago')::date
    ),
    weekly_axis as (
      select (v_week - 7 * back)::timestamp at time zone v_zone as week_start,
             least((v_week - 7 * back + 7)::timestamp at time zone v_zone, v_end) as week_end
      from generate_series(0, 7) as back
    ),
    weekly_flow as (
      -- Ocho semanas enteras hasta el fin del período. Recortarlas al período
      -- mostraba en cero las semanas de antes de un mes.
      select
        axis.week_start,
        (
          select count(*)::integer
          from physical_jobs job
          join first_deliveries delivery on delivery.job_id = job.id
          where delivery.delivered_at >= axis.week_start
            and delivery.delivered_at < axis.week_end
            and delivery.delivered_at >= job.arrival_date
        ) as deliveries,
        (
          select coalesce(sum(coalesce(invoice.net_amount, invoice.subtotal, 0)), 0)::numeric
          from physical_jobs job
          join public.sales_invoices invoice
            on invoice.id = job.invoice_id
           and invoice.tenant_id = v_tenant_id
          where invoice.date >= axis.week_start
            and invoice.date < axis.week_end
            and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
        and invoice.voided_at is null
            and coalesce(job.workflow_kind, 'service') in ('service', 'warranty')
        ) as net_sales
      from weekly_axis axis
      order by axis.week_start
    )
    select jsonb_build_object(
      'period', jsonb_build_object(
        'start', v_start,
        'end', v_end,
        'days', greatest(1, ceil(extract(epoch from (v_end - v_start)) / 86400.0)::integer)
      ),
      'flow', jsonb_build_object(
        'approvalMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours)
          from approval_decisions where to_quotation_status = 'approved'
        ),
        'approvalSamples', (
          select count(*) from approval_decisions where to_quotation_status = 'approved'
        ),
        'startMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours) from started_cycles
        ),
        'startSamples', (select count(*) from started_cycles),
        'executionMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours) from execution_cycles
        ),
        'executionSamples', (select count(*) from execution_cycles),
        'totalMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours) from delivered_cycles
        ),
        'totalSamples', (select count(*) from delivered_cycles),
        'deliveredCount', (select count(*) from delivered_cycles),
        'onTimeRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where delivered_at <= deadline)::numeric / count(*) end
          from delivered_cycles where deadline is not null
        ),
        'onTimeSamples', (select count(*) from delivered_cycles where deadline is not null),
        'approvalRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where to_quotation_status = 'approved')::numeric / count(*) end
          from approval_decisions
        ),
        'decisionSamples', (select count(*) from approval_decisions)
      ),
      'load', jsonb_build_object(
        'activeCount', (select count(*) from active_jobs),
        'overdueCount', (
          select count(*) from active_jobs
          where (deadline at time zone v_zone)::date < (now() at time zone v_zone)::date
        ),
        'ageBuckets', jsonb_build_array(
          jsonb_build_object('label', '0–2 días', 'count', (select count(*) from active_jobs where age_days < 3)),
          jsonb_build_object('label', '3–5 días', 'count', (select count(*) from active_jobs where age_days >= 3 and age_days < 6)),
          jsonb_build_object('label', '6–10 días', 'count', (select count(*) from active_jobs where age_days >= 6 and age_days < 11)),
          jsonb_build_object('label', '11+ días', 'count', (select count(*) from active_jobs where age_days >= 11))
        )
      ),
      'value', jsonb_build_object(
        'netSales', coalesce((select sum(net_amount) from workshop_invoices), 0),
        'averageTicket', coalesce((select avg(net_amount) from workshop_invoices), 0),
        'invoiceCount', (select count(*) from workshop_invoices),
        'serviceSales', (select service_sales from sales_mix),
        'productSales', (select product_sales from sales_mix),
        'unclassifiedSales', (select unknown_sales from sales_mix),
        'serviceSalesShare', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else service_sales / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'productSalesShare', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else product_sales / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'unclassifiedSalesShare', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else unknown_sales / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'classificationCoverageRate', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else (service_sales + product_sales)
              / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'workshopServiceSales', (select service_sales from workshop_sales_mix),
        'workshopProductSales', (select product_sales from workshop_sales_mix),
        'workshopUnclassifiedSales', (select unknown_sales from workshop_sales_mix),
        'productCostCoverageRate', (
          select case when product_sales <= 0 then null
            else product_sales_with_cost / product_sales end from sales_mix
        ),
        'productCogs', (select product_cogs from sales_mix),
        'productGrossContribution', (
          select product_sales_with_cost - product_cogs from sales_mix
        ),
        'productGrossMarginRate', (
          select case when product_sales_with_cost <= 0 then null
            else (product_sales_with_cost - product_cogs) / product_sales_with_cost end
          from sales_mix
        ),
        'actualHours', coalesce((select sum(actual_labor_hours) from workshop_invoices where actual_labor_hours > 0), 0),
        'actualHoursJobs', (select count(*) from workshop_invoices where actual_labor_hours > 0),
        'laborHourCoverageRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where actual_labor_hours > 0)::numeric / count(*) end
          from workshop_invoices
        ),
        'netSalesPerLaborHour', (
          select case when coalesce(sum(actual_labor_hours) filter (where actual_labor_hours > 0), 0) = 0 then null
            else sum(net_amount) filter (where actual_labor_hours > 0)
              / sum(actual_labor_hours) filter (where actual_labor_hours > 0) end
          from workshop_invoices
        ),
        'estimateAccuracyRate', (
          select case when count(*) = 0 then null
            else count(*) filter (
              where abs(actual_labor_hours - estimated_duration_hours)
                <= estimated_duration_hours * 0.20
            )::numeric / count(*) end
          from workshop_invoices
          where actual_labor_hours > 0 and estimated_duration_hours > 0
        ),
        'estimateSamples', (
          select count(*) from workshop_invoices
          where actual_labor_hours > 0 and estimated_duration_hours > 0
        ),
        'businessOpenHours', (select open_hours from business_capacity),
        'mechanicAttendanceHours', coalesce((select sum(attended_hours) from mechanic_attendance), 0),
        'mechanicCount', (select count(*) from mechanics),
        'mechanicEquivalentCoverage', (
          select case when capacity.open_hours <= 0 then null
            else coalesce(sum(attendance.attended_hours), 0) / capacity.open_hours end
          from business_capacity capacity
          left join mechanic_attendance attendance on true
          group by capacity.open_hours
        ),
        'productiveUtilizationRate', (
          select case when coalesce(sum(attendance.attended_hours), 0) <= 0 then null
            else coalesce((
              select sum(actual_labor_hours)
              from workshop_invoices where actual_labor_hours > 0
            ), 0) / sum(attendance.attended_hours) end
          from mechanic_attendance attendance
        ),
        'netSalesPerAttendanceHour', (
          select case when coalesce(sum(attendance.attended_hours), 0) <= 0 then null
            else coalesce((select sum(net_amount) from workshop_invoices), 0)
              / sum(attendance.attended_hours) end
          from mechanic_attendance attendance
        ),
        'serviceSalesPerAttendanceHour', (
          select case when coalesce(sum(attendance.attended_hours), 0) <= 0 then null
            else coalesce((select service_sales from workshop_sales_mix), 0)
              / sum(attendance.attended_hours) end
          from mechanic_attendance attendance
        ),
        'paidMechanicCost', (select paid_cost from payroll_cost),
        'pendingMechanicCost', (select pending_cost from payroll_cost),
        'attendanceEstimatedMechanicCost', (
          select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance
        ),
        'mechanicCostSource', (
          select case
            when line_count > 0 and pending_cost > 0 and paid_cost > 0 then 'paid_and_pending_payroll'
            when line_count > 0 and pending_cost > 0 then 'pending_payroll'
            when line_count > 0 then 'paid_payroll'
            else 'attendance_estimate'
          end from payroll_cost
        ),
        'mechanicCostUsed', (
          select case when line_count > 0 then paid_cost + pending_cost
            else (select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance)
          end from payroll_cost
        ),
        'laborContribution', (
          select coalesce((select service_sales from workshop_sales_mix), 0)
            - case when line_count > 0 then paid_cost + pending_cost
              else (select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance) end
          from payroll_cost
        ),
        'laborContributionRate', (
          select case when coalesce((select service_sales from workshop_sales_mix), 0) <= 0 then null
            else (
              coalesce((select service_sales from workshop_sales_mix), 0)
                - case when line_count > 0 then paid_cost + pending_cost
                  else (select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance) end
            ) / (select service_sales from workshop_sales_mix) end
          from payroll_cost
        ),
        'jobAssignmentCoverageRate', (
          select case when count(*) = 0 then null
            else count(*) filter (
              where job.assigned_to is not null
                and exists (select 1 from mechanics mechanic where mechanic.id = job.assigned_to)
            )::numeric / count(*) end
          from physical_jobs job
          where job.arrival_date >= v_start and job.arrival_date < v_end
        )
      ),
      'inventory', jsonb_build_object(
        'soldProducts', (select count(*) from product_sales where units > 0),
        'unitsSold', coalesce((select sum(units) from product_sales where units > 0), 0),
        'stockCoverDays', (
          select case when coalesce(sum(sales.units), 0) <= 0 then null
            else sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0))::numeric
              / (sum(sales.units) / greatest(1, ceil(extract(epoch from (v_end - v_start)) / 86400.0))) end
          from product_sales sales
          join public.products product
            on product.id::text = sales.product_id
           and product.tenant_id = v_tenant_id
          where sales.units > 0
        ),
        'stagnantProductCount', (
          select count(*)
          from public.products product
          left join product_sales sales on sales.product_id = product.id::text and sales.units > 0
          where product.tenant_id = v_tenant_id
            and product.is_active = true
            and coalesce(product.is_service, false) = false
            and greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0) > 0
            and sales.product_id is null
        ),
        'stagnantStockValue', (
          select coalesce(sum(
            greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0)
              * coalesce(product.cost, 0)
          ), 0)
          from public.products product
          left join product_sales sales on sales.product_id = product.id::text and sales.units > 0
          where product.tenant_id = v_tenant_id
            and product.is_active = true
            and coalesce(product.is_service, false) = false
            and greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0) > 0
            and sales.product_id is null
        ),
        'topProducts', coalesce((
          select jsonb_agg(jsonb_build_object(
            'productId', ranked.product_id,
            'name', ranked.product_name,
            'units', ranked.units,
            'sales', ranked.sales
          ) order by ranked.units desc, ranked.sales desc)
          from (
            select * from product_sales where units > 0 order by units desc, sales desc limit 5
          ) ranked
        ), '[]'::jsonb)
      ),
      'weekly', coalesce((
        select jsonb_agg(jsonb_build_object(
          'start', week_start,
          'deliveries', deliveries,
          'netSales', net_sales
        ) order by week_start)
        from weekly_flow
      ), '[]'::jsonb)
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_income_period_details(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_is_cash_flow boolean DEFAULT false)
 RETURNS TABLE(id uuid, document_number text, description text, customer_name text, amount numeric, transaction_date date, source_type text, payment_method_id uuid, payment_method_code text, payment_instrument text, settlement_provider text, occurred_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.erp_member_tenant_id();
  v_timezone text;
begin
  if p_start_date is null
     or p_end_date is null
     or p_start_date > p_end_date
     or p_end_date - p_start_date > interval '3660 days' then
    raise exception 'Invalid accounting date range'
      using errcode = '22023';
  end if;

  if v_tenant_id is null
     or not public.can_manage_tenant_payroll(v_tenant_id) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  -- Una sola lectura de la zona del taller; `tenant_business_date` por fila
  -- repetiría la comprobación de membresía en cada cobro.
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
    into v_timezone
    from public.tenants tenant
   where tenant.id = v_tenant_id;

  if p_is_cash_flow then
    -- Caja: cada cobro recibido en el período, con su método.
    return query
    select
      sp.id,
      coalesce(si.invoice_number, 'Pago')::text,
      coalesce(pm.name, 'Pago recibido')::text,
      coalesce(c.name, 'Cliente')::text,
      sp.amount::numeric(14,2),
      (sp.date at time zone v_timezone)::date,
      'sales_payment'::text,
      pm.id,
      pm.code::text,
      pm.payment_instrument::text,
      pm.settlement_provider::text,
      sp.date
    from public.sales_payments sp
    left join public.sales_invoices si
      on si.id = sp.invoice_id
     and si.tenant_id = sp.tenant_id
    left join public.customers c
      on c.id = si.customer_id
     and c.tenant_id = sp.tenant_id
    left join public.payment_methods pm
      on pm.id = sp.payment_method_id
     and pm.tenant_id = sp.tenant_id
    where sp.tenant_id = v_tenant_id
      and sp.deleted_at is null
      and sp.date >= p_start_date
      and sp.date < p_end_date
    order by sp.date desc, sp.amount desc, sp.id;
  else
    -- Devengado: lo mismo que suma la barra, las cuentas de ingreso del libro.
    -- Cada venta va con su factura; lo que no es una venta (una nota de
    -- crédito, un ajuste de bodega), con su asiento. Los límites son el día
    -- del taller más cercano: el asiento lleva fecha, no hora.
    return query
    with entry_income as (
      select entry.id, entry.source_module, entry.source_reference,
             entry.description, entry.entry_date::date as entry_date,
             sum(coalesce(line.credit_amount, 0) - coalesce(line.debit_amount, 0)) as net
        from public.journal_entries entry
        join public.journal_lines line
          on line.entry_id = entry.id and line.tenant_id = entry.tenant_id
        join public.accounts account
          on account.id = line.account_id
         and account.tenant_id = entry.tenant_id
         and account.type = 'income'
       where entry.tenant_id = v_tenant_id
         and entry.status = 'posted'
         and entry.entry_date >= ((p_start_date at time zone v_timezone) + interval '12 hours')::date
         and entry.entry_date < ((p_end_date at time zone v_timezone) + interval '12 hours')::date
       group by entry.id
    ), sale_ref as materialized (
      -- El asiento nombra la factura por su número; los más viejos, por su id.
      select si.id, si.invoice_number as reference
        from public.sales_invoices si where si.tenant_id = v_tenant_id
      union
      select si.id, si.id::text
        from public.sales_invoices si where si.tenant_id = v_tenant_id
    ), sales as (
      select si.id, si.invoice_number, si.customer_id, si.date,
             entry_income.entry_date, sum(entry_income.net) as net
        from entry_income
        join sale_ref on sale_ref.reference = entry_income.source_reference
        join public.sales_invoices si
          on si.id = sale_ref.id and si.tenant_id = v_tenant_id
       where entry_income.source_module = 'sales_invoices'
       group by si.id, entry_income.entry_date
    )
    select sales.id,
           sales.invoice_number::text,
           'Venta'::text,
           coalesce(c.name, 'Cliente')::text,
           sales.net::numeric(14,2),
           sales.entry_date,
           'sales_invoice'::text,
           null::uuid, null::text, null::text, null::text,
           sales.date
      from sales
      left join public.customers c
        on c.id = sales.customer_id and c.tenant_id = v_tenant_id
     where sales.net <> 0
    union all
    select entry_income.id,
           ''::text,
           coalesce(nullif(btrim(entry_income.description), ''), 'Asiento')::text,
           coalesce(nullif(btrim(entry_income.description), ''), 'Asiento')::text,
           entry_income.net::numeric(14,2),
           entry_income.entry_date,
           'journal_entry'::text,
           null::uuid, null::text, null::text, null::text,
           null::timestamptz
      from entry_income
     where entry_income.net <> 0
       and not (coalesce(entry_income.source_module, '') = 'sales_invoices'
                and exists (select 1 from sale_ref
                             where sale_ref.reference = entry_income.source_reference))
     order by 6 desc, 12 desc nulls last, 5 desc, 1;
  end if;
end;
$function$;

commit;
