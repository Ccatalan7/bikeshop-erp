-- Read-back de 20261215013000: un trabajo sin estado elegido toma la etapa de
-- su código, y la lectura sigue siendo interna.
select 1/(case
  when position('job_status_default_stage' in pg_get_functiondef(
         'public.mechanic_job_step_facts_internal(uuid,uuid[])'::regprocedure)) > 0
   and not has_function_privilege('authenticated',
         'public.mechanic_job_step_facts_internal(uuid,uuid[])', 'EXECUTE')
  then 1 else 0 end) as la_etapa_sale_del_codigo;

select 1/(case
  when not exists (
    select 1
      from public.mechanic_jobs job
      cross join lateral public.mechanic_job_step_facts_internal(job.tenant_id, array[job.id]) facts
     where job.deleted_at is null
       and job.status_id is null
       and facts.stage is null
       and public.job_status_default_stage(upper(btrim(job.status))) is not null)
  then 1 else 0 end) as ningun_trabajo_queda_sin_etapa;
