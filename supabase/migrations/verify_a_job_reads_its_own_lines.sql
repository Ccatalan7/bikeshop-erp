select 1 / (case when pg_get_functiondef('public.job_sheet_gaps_saved_internal(uuid, uuid[], boolean)'::regprocedure)
                  like '%item.job_id = any (array(select sheets.job_id union all%' then 1 else 0 end) as the_sheet_reads_its_jobs;
select 1 / (case when pg_get_functiondef('public.job_request_gaps_saved_internal(uuid, uuid[], boolean)'::regprocedure)
                  like '%item.job_id = any (array(select asked.job_id union all%' then 1 else 0 end) as what_was_asked_reads_its_jobs;
select 1 / (case when not has_function_privilege('authenticated', 'public.job_sheet_gaps_saved_internal(uuid, uuid[], boolean)', 'execute')
             and not has_function_privilege('anon', 'public.job_request_gaps_saved_internal(uuid, uuid[], boolean)', 'execute')
             and not has_function_privilege('service_role', 'public.job_request_gaps_saved_internal(uuid, uuid[], boolean)', 'execute')
            then 1 else 0 end) as nobody_calls_them_directly;
