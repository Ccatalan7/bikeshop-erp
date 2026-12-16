-- La nota del precio de otro taller (20261216235000).
select 1 / case when exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'service_market_prices' and c.column_name = 'note')
    and position('m.note' in pg_get_functiondef('public.service_prices_now_internal(uuid)'::regprocedure)) > 0
    and position('g.note' in pg_get_functiondef('public.service_market_prices_add_v1(text, jsonb, text, text)'::regprocedure)) > 0
    and has_function_privilege('authenticated', 'public.service_market_prices_add_v1(text, jsonb, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.service_market_prices_add_v1(text, jsonb, text, text)', 'execute')
    and not has_function_privilege('authenticated', 'public.service_prices_now_internal(uuid)', 'execute')
  then 1 else 0 end as the_note_is_there;
