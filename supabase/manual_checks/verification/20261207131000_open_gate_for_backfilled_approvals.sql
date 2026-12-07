-- Read-back de 20261207131000: ningún presupuesto vigente queda con un sí
-- anotado y la cotización pendiente (antes del arreglo: PG-00731 y PG-00743).
select 1/(case when (
  select count(*)
  from public.mechanic_job_approvals approval
  join public.mechanic_jobs job
    on job.id = approval.job_id
   and job.tenant_id = approval.tenant_id
  where approval.undone_at is null
    and job.deleted_at is null
    and job.workflow_kind = 'quotation'
    and job.job_type = 'quotation'
    and coalesce(job.quotation_status, 'pending') = 'pending'
) = 0 then 1 else 0 end) as ningun_si_anotado_con_la_cotizacion_pendiente;

-- Y abrir la puerta no anotó otro sí: cada trabajo sigue con uno.
select 1/(case when not exists (
  select 1
  from public.mechanic_job_approvals approval
  where approval.undone_at is null
  group by approval.tenant_id, approval.job_id
  having count(*) > 1
) then 1 else 0 end) as un_solo_si_vigente_por_trabajo;
