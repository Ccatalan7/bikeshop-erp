-- Read-back de 20261207130000 (B3.1): lo que no aceptó como hecho propio,
-- la lectura por línea y sus comandos, con sus permisos.
select 1/(case
  when to_regclass('public.mechanic_job_declined_items') is not null
   and (select relrowsecurity from pg_class
         where oid = 'public.mechanic_job_declined_items'::regclass)
   and not has_table_privilege('authenticated', 'public.mechanic_job_declined_items', 'INSERT')
   and not has_table_privilege('anon', 'public.mechanic_job_declined_items', 'SELECT')
  then 1 else 0 end) as lo_que_no_acepto_es_un_hecho_por_taller;

select 1/(case
  when (select prosecdef from pg_proc
         where oid = 'public.mechanic_job_line_approvals_v1(uuid)'::regprocedure) = false
   and (select prosecdef from pg_proc
         where oid = 'public.decline_mechanic_job_line_v1(uuid,text,text,text)'::regprocedure)
   and (select prosecdef from pg_proc
         where oid = 'public.restore_mechanic_job_declined_line_v1(uuid,text)'::regprocedure)
   and has_function_privilege('authenticated',
         'public.decline_mechanic_job_line_v1(uuid,text,text,text)', 'EXECUTE')
   and has_function_privilege('authenticated',
         'public.restore_mechanic_job_declined_line_v1(uuid,text)', 'EXECUTE')
   and has_function_privilege('authenticated',
         'public.mechanic_job_line_approvals_v1(uuid)', 'EXECUTE')
   and not has_function_privilege('authenticated',
         'public.decline_mechanic_job_line_internal(uuid,text,text,text,uuid,text)', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.mechanic_job_line_approvals_v1(uuid)', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.decline_mechanic_job_line_v1(uuid,text,text,text)', 'EXECUTE')
  then 1 else 0 end) as lectura_y_comandos_con_sus_permisos;

select 1/(case
  when pg_get_constraintdef((
         select oid from pg_constraint
          where conname = 'mechanic_job_timeline_event_type_check'
            and conrelid = 'public.mechanic_job_timeline'::regclass))
       like '%approval_undone%line_declined%line_restored%'
  then 1 else 0 end) as el_historial_anota_no_acepto_y_volvio;

-- Sin sesión la lectura no devuelve nada (lee por el taller de quien llama).
select 1/(case
  when (select count(*) from public.mechanic_job_line_approvals_v1(
          (select id from public.mechanic_jobs order by created_at desc limit 1))) = 0
  then 1 else 0 end) as sin_sesion_no_se_lee;
