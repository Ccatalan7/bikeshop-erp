-- Read-back for the overview of Claude's after-hours replies.

-- The overview names the customer from the record and leaves replays out.
select 1 / (case when
    pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure)
      like '%join public.customers customer%'
    and pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure)
      like '%and not latest.replay%'
    and has_function_privilege('authenticated', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
  then 1 else 0 end) as overview_names_customers_and_skips_replays;
