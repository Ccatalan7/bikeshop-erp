-- Arreglo del relleno de B1.1 (20261207080000), encontrado en B3.1.
--
-- B1.1 anotó en mechanic_job_approvals los sí que ya existían en el
-- historial, pero no abrió la puerta de facturar, que desde B1.3
-- (20261207100000) abre el comando al registrar el sí. Dos presupuestos con
-- bici quedaron con el sí anotado y quotation_status = 'pending', porque el
-- taller los había reabierto antes de B1.3 para editarlos (reabrir borraba
-- el sí): PG-00731 (botón de WhatsApp) y PG-00743 (un «aceptado» escrito).
-- La app los muestra «Aprobado · WhatsApp» y no ofrece registrar otro sí,
-- pero al cobrarlos convert_mechanic_job_to_billable_service_internal pide
-- la cotización aprobada: el taller habría quedado frenado sin un toque que
-- lo destrabe.
--
-- Se abre la puerta como al registrar: mechanic_job_approval_open_gate_internal
-- lleva la cotización a 'approved' por su comando de siempre, sin anotar otro
-- sí («En el ERP»). Alcanza a todo presupuesto vigente con un sí anotado y
-- la cotización pendiente, no sólo a esos dos.

do $fix$
declare
  r record;
begin
  for r in
    select distinct on (approval.job_id)
      approval.job_id,
      approval.channel
    from public.mechanic_job_approvals approval
    join public.mechanic_jobs job
      on job.id = approval.job_id
     and job.tenant_id = approval.tenant_id
    where approval.undone_at is null
      and job.deleted_at is null
      and job.workflow_kind = 'quotation'
      and job.job_type = 'quotation'
      and coalesce(job.quotation_status, 'pending') = 'pending'
    order by approval.job_id, approval.approved_at desc, approval.created_at desc
  loop
    perform public.mechanic_job_approval_open_gate_internal(
      r.job_id,
      'Aprobación registrada · '
        || public.mechanic_job_approval_channel_label(r.channel)
    );
  end loop;
end;
$fix$;
