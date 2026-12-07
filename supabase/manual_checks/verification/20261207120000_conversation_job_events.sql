-- Read-back de 20261207120000_conversation_job_events (B2.3).
select 1 / (case when
  to_regprocedure('public.conversation_job_events_v1(uuid,timestamptz)') is not null
  and not (select prosecdef from pg_proc where oid = 'public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)
  and has_function_privilege('authenticated', 'public.conversation_job_events_v1(uuid,timestamptz)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.conversation_job_events_v1(uuid,timestamptz)', 'EXECUTE')
then 1 else 0 end) as el_chat_lee_los_hechos;

select 1 / (case when
  position('conversation_jobs_v1' in
    pg_get_functiondef('public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)) > 0
  and position('user_tenant_id()' in
    pg_get_functiondef('public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)) > 0
  and position('workshop_customer_notices' in
    pg_get_functiondef('public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)) > 0
then 1 else 0 end) as los_mismos_trabajos_del_chat;
