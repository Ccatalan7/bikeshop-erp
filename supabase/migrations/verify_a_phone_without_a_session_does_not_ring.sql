-- Verifica 20261226210000_a_phone_without_a_session_does_not_ring.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 1 and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as only_with_a_session
  from pg_proc routine where routine.pronamespace = 'public'::regnamespace and routine.proname = 'forget_phone_v1';
