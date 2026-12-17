-- De lo vencido, primero la deuda más grande (20261217081000).
select 1 / case when pg_get_functiondef('public.assistant_analyze_cash_and_receivables_v3(text, integer)'::regprocedure)
    like '%when timing = ''overdue'' then balance end desc nulls last%'
  then 1 else 0 end as biggest_first;
select 1 / case when has_function_privilege('authenticated', 'public.assistant_analyze_cash_and_receivables_v3(text, integer)', 'execute')
    and not has_function_privilege('anon', 'public.assistant_analyze_cash_and_receivables_v3(text, integer)', 'execute')
    and not has_function_privilege('service_role', 'public.assistant_analyze_cash_and_receivables_v3(text, integer)', 'execute')
  then 1 else 0 end as same_door;
