-- Trabajos terminados donde la factura no nació (flujo del trabajo, bloque 4,
-- tramo 1, 20261215070000). Sólo lee. Cada fila es un trabajo que sigue en
-- Terminado, con total, sin factura confirmada; sin filas, la puerta anduvo.
-- La corre la inspección nocturna (docs/development/INSPECCION_DEL_ERP.md).
--
-- `puerta` es lo que respondió `mechanic_job_invoice_at_finish_internal` al
-- terminar: `error` y `borrador` traen su motivo; `sin_si` es un trabajo
-- terminado sin la aprobación (lo muestra «Revisar: sin el sí»); `sin puerta`
-- es un cambio que no pasó por el comando o con el modo en sombra.
-- Cada join exige el mismo tenant_id; la salida muestra sólo el comienzo del
-- id del taller.
with ultimo_terminado as (
  select distinct on (transition.tenant_id, transition.job_id)
         transition.tenant_id,
         transition.job_id,
         transition.occurred_at,
         transition.accounting_gate_result,
         transition.accounting_gate_error
    from public.mechanic_job_status_transitions transition
    join public.job_statuses status
      on status.id = transition.to_status_id
     and status.tenant_id = transition.tenant_id
   where upper(btrim(status.code)) = 'FINALIZADO'
     and transition.occurred_at > now() - interval '3 days'
   order by transition.tenant_id, transition.job_id, transition.occurred_at desc
)
select left(finished.tenant_id::text, 8) as taller,
       job.job_number as trabajo,
       (finished.occurred_at at time zone 'America/Santiago')::timestamp(0) as terminado,
       coalesce(finished.accounting_gate_result, 'sin puerta') as puerta,
       left(finished.accounting_gate_error, 160) as motivo,
       coalesce(invoice.invoice_number, '-') as factura,
       coalesce(invoice.status, '-') as estado_factura,
       job.total_cost::bigint as total
  from ultimo_terminado finished
  join public.mechanic_jobs job
    on job.id = finished.job_id
   and job.tenant_id = finished.tenant_id
   and job.deleted_at is null
  join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
 where upper(btrim(status.code)) = 'FINALIZADO'
   and coalesce(job.total_cost, 0) > 0
   and (invoice.id is null or invoice.status in ('draft', 'sent'))
 order by finished.occurred_at desc;
