-- Read-back for 20261209093000_archived_job_forgets_bike_memory.sql.
-- Each check divides by zero when the change is absent.

-- Borrar un trabajo olvida su memoria con la regla del guardado, sigue siendo
-- sólo del dueño de la base (lo llama `set_mechanic_job_archived`) y corre
-- con privilegios, como antes.
select 1 / count(*)::integer as archive_forgets_the_job_bike_memory
from pg_proc p
where p.oid = to_regprocedure('public.set_mechanic_job_archived_internal(uuid,boolean,text,text)')
  and p.prosecdef
  and not has_function_privilege('authenticated', p.oid, 'execute')
  and not has_function_privilege('anon', p.oid, 'execute')
  and pg_get_functiondef(p.oid) like
    '%perform public.apply_job_bike_memory_v1(%v_job.id,%''bikes'', ''[]''::jsonb)%false%exception when others then%raise warning%'
  and position('perform public.apply_job_bike_memory_v1(' in pg_get_functiondef(p.oid))
    < position('set deleted_at = clock_timestamp()' in pg_get_functiondef(p.oid));

-- Ningún trabajo borrado sigue escrito en la memoria de una bici.
select 1 / (case when not exists (
  select 1
  from public.mechanic_jobs job
  where job.deleted_at is not null
    and (exists (
           select 1 from public.bike_observations o
            where o.tenant_id = job.tenant_id and o.job_id = job.id
              and o.source = 'job_diagnosis_sync')
      or exists (
           select 1 from public.bike_system_states s
            where s.tenant_id = job.tenant_id and s.job_id = job.id
              and s.payload ->> 'source' in (
                'diagnosis_sheet', 'job_diagnosis_sync', 'job_item_sync', 'job_general_item_sync'))
      or exists (
           select 1 from public.bike_interventions i
            where i.tenant_id = job.tenant_id and i.job_id = job.id
              and i.source in ('job_item_sync', 'job_general_item_sync'))
      or exists (
           select 1 from public.bike_component_lifecycles l
            where l.tenant_id = job.tenant_id and l.job_id = job.id
              and l.source in ('job_item_sync', 'job_general_item_sync')))
) then 1 else 0 end) as no_archived_job_in_bike_memory;

-- La función temporal de la limpieza no quedó.
select 1 / (case when not exists (
  select 1 from pg_proc p where p.proname = 'forget_archived_job_bike_memory'
) then 1 else 0 end) as cleanup_helper_is_gone;
