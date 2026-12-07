-- Read-back for 20261206233000_delivery_dates_from_invoice_payments.sql.
-- Each check divides by zero, and so fails, when the backfill is absent.

-- Todo trabajo entregado tiene su fecha de entrega.
select 1 / (count(*) = 0)::integer as every_delivered_job_has_its_date
from public.mechanic_jobs job
where job.deleted_at is null
  and job.delivered_at is null
  and public.mechanic_job_resolves_delivery(job.status, job.status_id);

-- Un trabajo con pagos quedó entregado el día de su último pago o después
-- (los entregados con la regla de hoy guardan el momento real de la entrega).
-- Ninguno quedó entregado antes de su último pago.
select 1 / (count(*) = 0)::integer as no_delivery_before_its_last_payment
from public.mechanic_jobs job
join lateral (
  select max(payment.date) as last_paid
    from public.sales_payments payment
   where payment.invoice_id = job.invoice_id
     and payment.tenant_id = job.tenant_id
     and payment.deleted_at is null
     and payment.amount > 0
) paid on paid.last_paid is not null
where job.deleted_at is null
  and job.delivered_at is not null
  and job.delivered_at < timestamptz '2026-02-10 00:00:00-03'
  and job.delivered_at < paid.last_paid;

-- Ninguno quedó entregado antes de llegar o de comenzar en el mismo día: un
-- pago guardado sin hora no adelanta la entrega a las 00:00.
select 1 / (count(*) = 0)::integer as no_same_day_delivery_before_arrival_or_start
from public.mechanic_jobs job
join public.tenants tenant on tenant.id = job.tenant_id
where job.deleted_at is null
  and job.delivered_at < timestamptz '2026-03-17 00:00:00-03'
  and job.delivered_at < greatest(job.arrival_date, coalesce(job.started_at, job.arrival_date))
  and (job.delivered_at at time zone coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago'))::date
    = (greatest(job.arrival_date, coalesce(job.started_at, job.arrival_date))
       at time zone coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago'))::date;

-- Ningún trabajo entregado antes de que el ERP guardara la fecha aparece como
-- comenzado o terminado hoy: el disparador no estampó la hora de la migración.
select 1 / (count(*) = 0)::integer as no_old_delivery_started_or_completed_now
from public.mechanic_jobs job
where job.deleted_at is null
  and job.delivered_at < timestamptz '2026-03-17 00:00:00-03'
  and (job.started_at >= timestamptz '2026-12-06 00:00:00-03'
       or job.completed_at >= timestamptz '2026-12-06 00:00:00-03');

-- Y la prueba positiva de que el relleno está: hay trabajos entregados antes
-- del 2026-02-10 con su fecha igual al último pago de su factura.
select 1 / least(count(*), 1)::integer as backfilled_dates_match_the_payment
from public.mechanic_jobs job
join lateral (
  select max(payment.date) as last_paid
    from public.sales_payments payment
   where payment.invoice_id = job.invoice_id
     and payment.tenant_id = job.tenant_id
     and payment.deleted_at is null
     and payment.amount > 0
) paid on paid.last_paid is not null
where job.deleted_at is null
  and job.delivered_at = paid.last_paid
  and job.delivered_at < timestamptz '2026-02-10 00:00:00-03';
