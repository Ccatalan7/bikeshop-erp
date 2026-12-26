-- Verifica 20261226233000_a_saved_payroll_is_what_will_be_paid.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 1 and bool_and(position('voucher.period_start < v_monday' in routine.prosrc) > 0)
            and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as a_draft_counts
  from pg_proc routine where routine.pronamespace = 'public'::regnamespace and routine.proname = 'my_work_weeks_v1';
