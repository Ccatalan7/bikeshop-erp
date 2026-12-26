-- Verifica 20261227020000_a_review_is_asked_when_the_message_goes_out.sql. Lo que falte falla con «division by zero».
select 1 / (routine.prosecdef and not has_function_privilege('authenticated', routine.oid, 'execute')
            and not has_function_privilege('anon', routine.oid, 'execute'))::integer as only_from_inside
  from pg_proc routine where routine.oid = 'public.google_review_asks_internal(uuid, uuid, text)'::regprocedure;

select 1 / (count(*) = 4 and bool_and(strpos(routine.prosrc, 'google_review_asks_internal') > 0)
            and bool_and(strpos(routine.prosrc, 'whatsapp_review_requests request') = 0))::integer as one_answer_for_all
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('google_review_customer_internal', 'customer_google_review_v1',
                           'google_reviews_without_customer_v1', 'process_whatsapp_review_requests_v1');

select 1 / (count(*) = 2 and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as the_app_still_reads
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('customer_google_review_v1', 'google_reviews_without_customer_v1');

select 1 / (to_regprocedure('public.note_google_review_asked_v1(uuid)') is null)::integer as nothing_to_note;
select 1 / (bool_and(attnotnull))::integer as each_request_has_its_delivery
  from pg_attribute where attrelid = 'public.whatsapp_review_requests'::regclass and attname in ('job_id', 'delivery_event_id');
