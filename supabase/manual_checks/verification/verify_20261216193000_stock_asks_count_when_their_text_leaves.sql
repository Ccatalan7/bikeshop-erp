-- Un pedido por chat cuenta cuando sale su texto (20261216193000).
select 1 / case when pg_get_functiondef('public.stock_need_asks_open_internal(uuid)'::regprocedure) like '%stock_need_ask_sent_internal%'
   and pg_get_functiondef('public.stock_need_ask_v1(uuid,jsonb,uuid)'::regprocedure) like '%stock_need_ask_sent_internal%'
   and pg_get_functiondef('public.stock_needs_v1()'::regprocedure) like '%supplier_order_chat_internal%'
  then 1 else 0 end as counts_its_own_text;
select 1 / case when not exists (
  select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, 'public.stock_need_ask_sent_internal(uuid,uuid,timestamptz)', 'execute')
      or has_function_privilege(r, 'public.stock_need_asks_open_internal(uuid)', 'execute'))
   and has_function_privilege('authenticated', 'public.stock_needs_v1()', 'execute')
   and has_function_privilege('authenticated', 'public.stock_need_ask_v1(uuid,jsonb,uuid)', 'execute')
   and not has_function_privilege('anon', 'public.stock_needs_v1()', 'execute')
   and not has_function_privilege('anon', 'public.stock_need_ask_v1(uuid,jsonb,uuid)', 'execute')
  then 1 else 0 end as same_doors;
select 1 / case when not exists (
  select 1 from public.tenants tenant cross join lateral public.stock_need_asks_open_internal(tenant.id) a
   group by a.ask_id having count(*) > 1) then 1 else 0 end as one_line_per_ask;
