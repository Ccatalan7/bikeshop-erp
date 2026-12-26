-- Verifica 20261227000000_who_already_left_a_review.sql. Lo que falte falla con «division by zero».
select 1 / (relation.relrowsecurity
            and has_table_privilege('authenticated', relation.oid, 'select')
            and not has_table_privilege('authenticated', relation.oid, 'insert, update, delete')
            and not has_table_privilege('anon', relation.oid, 'select, insert, update, delete'))::integer as only_the_team_reads
  from pg_class relation where relation.oid = 'public.google_reviews'::regclass;

select 1 / (count(*) = 4 and bool_and(routine.prosecdef)
            and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as what_the_app_calls
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('customer_google_review_v1', 'google_reviews_without_customer_v1',
                           'set_google_review_customer_v1', 'mark_google_review_left_v1');

select 1 / (count(*) = 2
            and bool_and(has_function_privilege('service_role', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as what_the_server_calls
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('google_reviews_due_v1', 'note_google_reviews_v1');

select 1 / (strpos(routine.prosrc, 'already_reviewed') > 0)::integer as nobody_is_asked_twice
  from pg_proc routine where routine.oid = 'public.process_whatsapp_review_requests_v1(timestamptz)'::regprocedure;

select 1 / (strpos(routine.prosrc, 'reviewed_count') > 0)::integer as the_list_knows
  from pg_proc routine where routine.oid = 'public.customer_directory_page_v1(jsonb)'::regprocedure;

select 1 / (count(*) = 1)::integer as outside_the_backup
  from public.workshop_backup_policy_internal() policy where policy.table_name = 'google_reviews' and policy.disposition = 'exclude';

select 1 / (bool_and(strpos(job.command, 'google_reviews_due_v1') > 0) and bool_and(job.schedule = '17 * * * *'))::integer as read_when_due
  from cron.job job where job.jobname = 'google-public-data-refresh-daily';
