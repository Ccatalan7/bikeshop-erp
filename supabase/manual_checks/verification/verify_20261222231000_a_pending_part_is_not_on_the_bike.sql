-- Sólo lectura, después de 20261222231000.
select 1 / (case when
    (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
       and p.proname in ('apply_job_bike_memory_v1', 'apply_job_installed_bike_facts_internal')
       and strpos(p.prosrc, 'job_part_left_pending_v1') > 0) = 2
    and has_function_privilege('authenticated', 'public.job_part_left_pending_v1(uuid,uuid,uuid,uuid)', 'execute')
    and not has_function_privilege('anon', 'public.job_part_left_pending_v1(uuid,uuid,uuid,uuid)', 'execute')
    and (select not prosecdef from pg_proc where oid = 'public.job_part_left_pending_v1(uuid,uuid,uuid,uuid)'::regprocedure)
  then 1 else 0 end) as una_sola_pregunta;
