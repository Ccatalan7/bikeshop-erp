-- Trabajos donde la factura no siguió al trabajo (flujo del trabajo, bloque 4,
-- 20261215070000 y 20261215220000). Sólo lee. Cada fila es un trabajo que se
-- terminó, se entregó o se canceló en los últimos tres días y cuya factura no
-- calza con eso; sin filas, la puerta anduvo. La corre la inspección nocturna
-- (docs/development/INSPECCION_DEL_ERP.md).
--
-- * Terminado o Entregado, con total y sin factura confirmada. `sin_si` es un
--   trabajo sin la aprobación (lo muestra «Revisar: sin el sí»); uno que se
--   entregó desde «Retiro sin servicio» no sale: no hay servicio que cobrar.
-- * Cancelado con la factura todavía confirmada o pagada: `con_pagos` pide
--   devolver el dinero o una nota de crédito en Ventas; `error` trae su motivo.
--
-- `puerta` es lo que respondió `mechanic_job_invoice_follow_status_internal`;
-- `sin puerta` es un cambio que no pasó por el comando o con el modo en sombra.
-- Cada join exige el mismo tenant_id; la salida muestra sólo el comienzo del
-- id del taller.
with ultimo_cambio as (
  select distinct on (transition.tenant_id, transition.job_id)
         transition.tenant_id,
         transition.job_id,
         transition.to_status_id,
         transition.occurred_at,
         transition.accounting_gate_result,
         transition.accounting_gate_error,
         upper(btrim(came_from.code)) as desde
    from public.mechanic_job_status_transitions transition
    left join public.job_statuses came_from
      on came_from.id = transition.from_status_id
     and came_from.tenant_id = transition.tenant_id
   where transition.occurred_at > now() - interval '3 days'
   order by transition.tenant_id, transition.job_id, transition.occurred_at desc
)
select left(moved.tenant_id::text, 8) as taller,
       job.job_number as trabajo,
       status.name as estado,
       (moved.occurred_at at time zone 'America/Santiago')::timestamp(0) as desde_cuando,
       coalesce(moved.accounting_gate_result, 'sin puerta') as puerta,
       left(moved.accounting_gate_error, 160) as motivo,
       coalesce(invoice.invoice_number, '-') as factura,
       coalesce(invoice.status, '-') as estado_factura,
       job.total_cost::bigint as total
  from ultimo_cambio moved
  join public.mechanic_jobs job
    on job.id = moved.job_id
   and job.tenant_id = moved.tenant_id
   and job.status_id = moved.to_status_id
   and job.deleted_at is null
  join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
 where (
     upper(btrim(status.code)) in ('FINALIZADO', 'ENTREGADO')
     and coalesce(moved.desde, '') <> 'RETIRO_SIN_SERVICIO'
     and coalesce(job.total_cost, 0) > 0
     and (invoice.id is null or invoice.status in ('draft', 'sent', 'cancelled'))
   ) or (
     upper(btrim(status.code)) = 'CANCELADO'
     and invoice.status in ('confirmed', 'overdue', 'paid')
   )
 order by moved.occurred_at desc;
