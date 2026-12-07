-- Read-back de 20261207110000_conversation_jobs_read (B2.1).
select 1 / (case when
  to_regprocedure('public.conversation_jobs_v1(uuid)') is not null
  and not (select prosecdef from pg_proc where oid = 'public.conversation_jobs_v1(uuid)'::regprocedure)
  and (select provolatile from pg_proc where oid = 'public.conversation_jobs_v1(uuid)'::regprocedure) = 's'
  and has_function_privilege('authenticated', 'public.conversation_jobs_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.conversation_jobs_v1(uuid)', 'EXECUTE')
then 1 else 0 end) as el_chat_lee_sus_trabajos;

select 1 / (case when
  position('user_tenant_id()' in
    pg_get_functiondef('public.conversation_jobs_v1(uuid)'::regprocedure)) > 0
  and position('conversation_contexts' in
    pg_get_functiondef('public.conversation_jobs_v1(uuid)'::regprocedure)) > 0
  and position('mechanic_job_approvals' in
    pg_get_functiondef('public.conversation_jobs_v1(uuid)'::regprocedure)) > 0
then 1 else 0 end) as filtra_el_taller_y_lee_la_aprobacion;
