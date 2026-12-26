-- Verifica 20261226190000_each_worker_sees_their_own_weeks.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 1 and bool_and(routine.prosecdef)
            and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as only_with_a_session
  from pg_proc routine
 where routine.pronamespace = 'public'::regnamespace and routine.proname = 'my_work_weeks_v1';

-- Sin una sesión, nada.
select 1 / (public.my_work_weeks_v1(4) is null)::integer as nobody_sees_nothing;
