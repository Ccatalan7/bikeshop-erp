-- El asistente contesta con la lista del día, el pedido y la forma de las
-- ventas (20261216220000).
select 1 / case when position('agent_today_rows_internal(v_tenant, v_actor, v_now)' in pg_get_functiondef('public.agent_today_v1()'::regprocedure)) > 0
    and position('agent_today_list_internal(' in pg_get_functiondef('public.agent_today_v1()'::regprocedure)) = 0
  then 1 else 0 end as one_reading_of_the_day;
select 1 / case when (select string_agg(f || ': ' || r, ', ' order by f, r)
      from unnest(array['agent_today_rows_internal(uuid,uuid,timestamptz)', 'agent_today_line_internal(text,jsonb,timestamptz,text)',
        'agent_today_ago_internal(timestamptz,timestamptz,text)', 'agent_money_internal(numeric)', 'assistant_list_today_v1(integer)',
        'assistant_list_stock_needs_v1(text,text,integer)', 'assistant_analyze_sales_period_v3(text,text,text,text,text,text)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
    = 'assistant_analyze_sales_period_v3(text,text,text,text,text,text): authenticated, assistant_list_stock_needs_v1(text,text,integer): authenticated, assistant_list_today_v1(integer): authenticated'
  then 1 else 0 end as only_the_three_doors;
select 1 / case when (select string_agg(t || ' ' || c.risk || ' ' || c.policy_decision || ' ' || c.max_result_count, ', ' order by t)
      from unnest(array['list_today', 'list_stock_needs', 'search_shop_manual', 'analyze_sales_period']) t
     cross join lateral assistant_runtime.assistant_tool_receipt_contract_internal_v1(t) c)
    = 'analyze_sales_period read allowed 1, list_stock_needs read allowed 20, list_today read allowed 20, search_shop_manual read allowed 10'
  then 1 else 0 end as receipts_known;
select 1 / case when public.agent_money_internal(1234567) = '$1.234.567'
    and public.agent_today_ago_internal(now() - interval '9 days', now(), 'America/Santiago') = 'hace 9 días'
    and public.agent_today_line_internal('order_pay', '{"order": {"supplier": "Proveedor", "total": 1000}}', now(), 'America/Santiago') = 'Transferir a Proveedor · $1.000'
  then 1 else 0 end as lines_read_well;
