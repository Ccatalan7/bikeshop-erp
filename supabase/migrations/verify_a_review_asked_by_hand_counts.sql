-- Verifica 20261227010000_a_review_asked_by_hand_counts.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 1 and bool_and(routine.prosecdef)
            and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as only_with_a_session
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace and routine.proname = 'note_google_review_asked_v1';
select 1 / (bool_and(not attnotnull))::integer as without_a_delivery
  from pg_attribute where attrelid = 'public.whatsapp_review_requests'::regclass and attname in ('job_id', 'delivery_event_id');
