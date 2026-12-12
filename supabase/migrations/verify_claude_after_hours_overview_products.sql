-- Read-back for the products in the overview of Claude's after-hours replies.

-- Each product named in a reply comes with the price and stock Claude read.
select 1 / (case when
    pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure)
      like '%''hay_stock'', catalog.entry->''hay_stock''%'
    and pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure)
      like '%join public.customers customer%'
    and pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure)
      like '%and not latest.replay%'
    and has_function_privilege('authenticated', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
  then 1 else 0 end) as overview_products_carry_price_and_stock;
