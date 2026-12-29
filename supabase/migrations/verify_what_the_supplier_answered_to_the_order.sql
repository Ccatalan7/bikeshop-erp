-- Lo que contestó el proveedor al pedido (20261229150000).
select 1/(case when to_regclass('public.supplier_quotes') is not null
  and (select relrowsecurity from pg_class where oid = 'public.supplier_quotes'::regclass)
  and not has_table_privilege('authenticated', 'public.supplier_quotes', 'select')
  and not has_table_privilege('anon', 'public.supplier_quotes', 'select') then 1 else 0 end) as cotizaciones_cerradas;
select 1/(case when (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'stock_need_asks'
  and column_name in ('offered', 'answered_at', 'answer_message_id')) = 3 then 1 else 0 end) as lo_pedido_sabe_su_respuesta;
select 1/(case when (select count(*) from pg_trigger where tgrelid = 'public.supplier_quotes'::regclass and tgname like 'table_changes_broadcast_%') = 2 then 1 else 0 end) as se_avisa;
select 1/(case when pg_get_functiondef('public.redeem_supplier_chat_read(uuid,text)'::regprocedure) like '%pedido_por_chat%'
  and pg_get_functiondef('public.redeem_supplier_chat_read(uuid,text)'::regprocedure) like '%adjuntos%'
  and pg_get_functiondef('public.finish_supplier_chat_read(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure) like '%supplier_chat_quote_internal%' then 1 else 0 end) as el_lector_ve_las_capturas;
select 1/(case when pg_get_functiondef('public.stock_need_asks_open_internal(uuid)'::regprocedure) like '%coalesce(a.offered, a.quantity)%'
  and pg_get_functiondef('public.stock_need_position_internal(uuid)'::regprocedure) like '%refused.day%' then 1 else 0 end) as viene_lo_que_dijo;
select 1/(case when pg_get_functiondef('public.supplier_dues_v1(uuid)'::regprocedure) like '%supplier_quotes_rows_internal%'
  and pg_get_functiondef('public.agent_today_orders_internal(uuid,uuid,timestamptz)'::regprocedure) like '%supplier_quotes_rows_internal%' then 1 else 0 end) as se_muestra;
select 1/(case when has_function_privilege('authenticated', 'public.supplier_quote_drop_v1(uuid,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.supplier_quote_drop_v1(uuid,boolean)', 'execute')
  and not has_function_privilege('service_role', 'public.supplier_chat_quote_internal(public.supplier_chat_reads,jsonb,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public.supplier_quotes_rows_internal(uuid,uuid)', 'execute') then 1 else 0 end) as nadie_mas_entra;
select 1/(case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%supplier_quotes%' then 1 else 0 end) as con_respaldo;
