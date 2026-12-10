-- Vuelta atrás de 20261210004300_mechanic_job_milestones_in_shadow.sql (R-47).
--
-- Devuelve workshop_active_jobs_internal_v1 a como se leyó en producción el
-- 2026-12-09 (la regla de prueba escrita adentro) y borra las dos funciones
-- nuevas. Nadie más las usa: los hitos están en sombra.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.workshop_active_jobs_internal_v1(p_tenant_id uuid)
 RETURNS TABLE(job_id uuid, job_number text, workflow_kind text, intake_kind text, bike_count integer, is_open_warranty boolean, billed_total numeric, billed_paid numeric, proposal_total numeric, deadline timestamp with time zone, priority text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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

drop function if exists public.mechanic_job_milestones_internal_v1(uuid, uuid[]);
drop function if exists public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text);

commit;
