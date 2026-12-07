-- Trabajos entregados sin fecha de entrega: se les pone la fecha del pago que
-- saldó su factura.
--
-- El dueño, 2026-12-06: «generémosle a todos esos trabajos fecha de entrega la
-- misma que la fecha de pago de su factura relacionada».
--
-- Por qué faltaba: hasta el 2026-02-10 marcar «Entregado» no guardaba la
-- fecha; la regla que hoy la guarda siempre es
-- normalize_mechanic_job_lifecycle_timestamps. Medido en producción el
-- 2026-12-06: 154 trabajos entregados sin fecha, creados entre noviembre de
-- 2025 y marzo de 2026. 153 tienen su factura pagada y una es una garantía de
-- $0 sin pago. Ninguno está en la tabla de Trabajos activos.
--
-- La fecha:
-- - El último pago vigente de la factura del trabajo, el que la dejó pagada
--   (en el taller se paga al retirar).
-- - 102 de esos pagos se guardaron sólo con el día, a las 00:00. Si ese día
--   es el mismo en que el trabajo llegó o comenzó, la entrega no pudo ser
--   antes: queda ese mismo día, a la última de esas dos horas. Eran 15
--   trabajos que habrían quedado entregados antes de llegar o de empezar.
-- - Sin ningún pago (la garantía de $0), el día en que se marcó entregada
--   (status_updated_at). Es lo que la regla de hoy habría guardado.
--
-- Lo que dispara: trg_mechanic_jobs_lifecycle_timestamp_guard completa los
-- tiempos de un trabajo entregado.
-- - completed_at vacío toma esta misma fecha.
-- - started_at vacío tomaría la hora de AHORA: 108 de estos trabajos, de
--   hace un año, habrían aparecido como comenzados hoy en Inicio. Por eso started_at se escribe
--   aquí con la misma fecha. Así queda como si la entrega se hubiera
--   registrado ese día: un trabajo que pasa directo a entregado comienza y
--   termina en la entrega.
-- No hay aviso al cliente, asiento ni movimiento de inventario: esos
-- disparadores miran el estado, que no cambia.

with paid as (
  select job.id, job.status_updated_at,
    coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago') as timezone,
    greatest(job.arrival_date, coalesce(job.started_at, job.arrival_date))
      as last_known_before_delivery,
    (select max(payment.date)
       from public.sales_payments payment
      where payment.invoice_id = job.invoice_id
        and payment.tenant_id = job.tenant_id
        and payment.deleted_at is null
        and payment.amount > 0) as last_paid
  from public.mechanic_jobs job
  join public.tenants tenant on tenant.id = job.tenant_id
  where job.deleted_at is null
    and job.delivered_at is null
    and public.mechanic_job_resolves_delivery(job.status, job.status_id)
), target as (
  select paid.id,
    case
      when paid.last_paid is null then paid.status_updated_at
      when (paid.last_paid at time zone paid.timezone)::time = time '00:00'
       and (paid.last_paid at time zone paid.timezone)::date
         = (paid.last_known_before_delivery at time zone paid.timezone)::date
       and paid.last_known_before_delivery > paid.last_paid
        then paid.last_known_before_delivery
      else paid.last_paid
    end as delivered_on
  from paid
)
update public.mechanic_jobs job
set delivered_at = target.delivered_on,
    started_at = coalesce(job.started_at, target.delivered_on)
from target
where job.id = target.id
  and target.delivered_on is not null;
