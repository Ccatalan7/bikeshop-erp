select 1 / (case when pg_get_functiondef('public.agent_today_stock_internal(uuid, uuid, timestamptz)'::regprocedure) like '%''payable''%'
            then 1 else 0 end) as today_brings_what_is_paid;
select 1 / (case when pg_get_functiondef('public.agent_today_line_internal(text, jsonb, timestamptz, text)'::regprocedure) like '%con IVA%'
            then 1 else 0 end) as the_line_says_it;
select 1 / (case when not has_function_privilege('authenticated', 'public.agent_today_stock_internal(uuid, uuid, timestamptz)', 'execute')
             and not has_function_privilege('anon', 'public.agent_today_stock_internal(uuid, uuid, timestamptz)', 'execute')
            then 1 else 0 end) as nobody_calls_it_directly;
