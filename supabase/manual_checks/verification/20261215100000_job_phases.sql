-- Read-back de 20261215100000 (las fases del trabajo). Lo que falta de una
-- fase anterior va primero, cobrar y entregar son dos pasos, la lectura trae
-- los hechos de cada paso y a qué estado lleva cada acción, y la pieza nueva
-- no se llama desde afuera.
select 1/(case
  when public.mechanic_job_next_step_codes(
         'COMENZAR', 'taller', null, 'quotation', 'bike', 'pending',
         47000, false, null, 47000, true, 47000, true, false)
       = array['approve', 'start', 'finish']
   and public.mechanic_job_next_step_codes(
         'FINALIZADO', 'para_retirar', null, 'quotation', 'bike', 'pending',
         14000, false, null, 14000, false, null, true, false)
       = array['approve', 'collect', 'deliver', 'back_to_workshop']
  then 1 else 0 end) as la_aprobacion_que_falta_va_primero;

select 1/(case
  when public.mechanic_job_next_step_codes(
         'FINALIZADO', 'para_retirar', null, 'service', 'bike', null,
         73000, false, null, 73000, false, null, true, false)
       = array['collect', 'deliver', 'back_to_workshop']
   and public.mechanic_job_next_step_codes(
         'FINALIZADO', 'para_retirar', null, 'service', 'bike', null,
         5000, false, null, 0, false, null, true, false)
       = array['deliver', 'back_to_workshop']
  then 1 else 0 end) as cobrar_y_entregar_son_dos_pasos;

select 1/(case
  when public.mechanic_job_step_target_code('to_workshop') = 'COMENZAR'
   and public.mechanic_job_step_target_code('deliver') = 'ENTREGADO'
   and public.mechanic_job_step_target_code('collect') is null
  then 1 else 0 end) as pasar_al_taller_deja_en_la_cola;

select 1/(case
  when to_regprocedure('public.mechanic_job_phase_facts_internal(uuid,uuid[])') is not null
   and not has_function_privilege('authenticated',
         'public.mechanic_job_phase_facts_internal(uuid,uuid[])', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.mechanic_job_phase_facts_internal(uuid,uuid[])', 'EXECUTE')
   and not has_function_privilege('authenticated',
         'public.mechanic_job_step_plans_internal(uuid,uuid[])', 'EXECUTE')
   and has_function_privilege('authenticated',
         'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE')
  then 1 else 0 end) as la_lectura_es_del_taller_y_las_piezas_no;

-- Cada trabajo abierto del taller con el botón encendido trae sus hechos.
select 1/(case when not exists (
  select 1
  from public.company_settings setting
  cross join lateral (
    select array_agg(job.id) as ids
    from public.mechanic_jobs job
    join public.job_statuses status
      on status.id = job.status_id and status.tenant_id = job.tenant_id
    where job.tenant_id = setting.tenant_id
      and job.deleted_at is null
      and coalesce(status.stage, '') <> 'cerrado') open_jobs
  cross join lateral public.mechanic_job_step_plans_internal(
    setting.tenant_id, coalesce(open_jobs.ids, '{}'::uuid[])) plans
  where setting.key = 'job_next_step_mode'
    and setting.value = 'on'
    and not (plans.plan ? 'facts' and plans.plan -> 'facts' ? 'received_at'
             and plans.plan -> 'facts' ? 'workflow_kind')
) then 1 else 0 end) as los_abiertos_traen_sus_hechos;
