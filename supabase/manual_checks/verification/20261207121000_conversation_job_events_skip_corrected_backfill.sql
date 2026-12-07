-- Read-back de 20261207121000_conversation_job_events_skip_corrected_backfill (B2.3).
select 1 / (case when
  position('backfill' in
    pg_get_functiondef('public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)) > 0
  and not (select prosecdef from pg_proc where oid = 'public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure)
  and has_function_privilege('authenticated', 'public.conversation_job_events_v1(uuid,timestamptz)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.conversation_job_events_v1(uuid,timestamptz)', 'EXECUTE')
then 1 else 0 end) as un_relleno_corregido_no_es_un_hecho;
