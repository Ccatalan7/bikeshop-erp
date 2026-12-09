-- Read-back de 20261207200000 (B6.1): «lista» sale en Para retirar y no en
-- Probado, y un falso comienzo se rearma.
select 1/(case
  when position('PROBADO' in pg_get_functiondef('public.process_workshop_customer_notices_v1(timestamptz)'::regprocedure)) = 0
   and position('PROBADO' in pg_get_functiondef('public.workshop_notice_stale_reason_internal(text, public.mechanic_jobs)'::regprocedure)) = 0
   and position('workshop_notice_ready_status_internal' in pg_get_functiondef('public.process_workshop_customer_notices_v1(timestamptz)'::regprocedure)) > 0
   and position('workshop_notice_ready_status_internal' in pg_get_functiondef('public.workshop_notice_stale_reason_internal(text, public.mechanic_jobs)'::regprocedure)) > 0
  then 1 else 0 end) as probado_ya_no_es_lista;

-- Con los estados reales del taller: Terminado sí; Probado y Retiro sin
-- servicio no.
select 1/(case
  when (select bool_and(
                 public.workshop_notice_ready_status_internal(status.tenant_id, status.id, status.code, null, status.triggers_completion)
                 = (status.code = 'FINALIZADO'
                    or (status.stage = 'para_retirar' and status.code <> 'RETIRO_SIN_SERVICIO')
                    or status.triggers_completion))
          from public.job_statuses status
         where status.tenant_id = '5443b130-cc28-45af-a420-cd500b288890')
   and not exists (
         select 1 from public.job_statuses status
          where status.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
            and status.code in ('PROBADO', 'RETIRO_SIN_SERVICIO')
            and public.workshop_notice_ready_status_internal(status.tenant_id, status.id, status.code, null, status.triggers_completion))
   and exists (
         select 1 from public.job_statuses status
          where status.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
            and status.code = 'FINALIZADO'
            and public.workshop_notice_ready_status_internal(status.tenant_id, status.id, status.code, null, status.triggers_completion))
  then 1 else 0 end) as lista_es_terminado;

select 1/(case
  when position('workshop_notice_rearms_internal' in pg_get_functiondef(
         'public.workshop_notice_enqueue_internal(uuid, uuid, text, uuid, timestamptz, uuid, boolean, boolean)'::regprocedure)) > 0
   and public.workshop_notice_rearms_internal('ready', 'skipped', 'job_moved_on', now() - interval '1 hour', now())
   and not public.workshop_notice_rearms_internal('ready', 'sent', null, now() - interval '1 hour', now())
  then 1 else 0 end) as el_falso_comienzo_se_rearma;

select 1/(case
  when not has_function_privilege('anon', 'public.workshop_notice_ready_status_internal(uuid, uuid, text, text, boolean)', 'execute')
   and not has_function_privilege('authenticated', 'public.workshop_notice_ready_status_internal(uuid, uuid, text, text, boolean)', 'execute')
   and not has_function_privilege('anon', 'public.workshop_notice_rearms_internal(text, text, text, timestamptz, timestamptz)', 'execute')
   and not has_function_privilege('authenticated', 'public.workshop_notice_rearms_internal(text, text, text, timestamptz, timestamptz)', 'execute')
  then 1 else 0 end) as las_reglas_son_internas;
