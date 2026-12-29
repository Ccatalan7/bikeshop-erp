-- El pedido se presenta solo cuando le toca a su proveedor (20261229170000).
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.stock_order_presentations'::regclass)
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r where has_table_privilege(r, 'public.stock_order_presentations', 'select,insert,update,delete')) then 1 else 0 end) as lo_presentado_cerrado;
select 1/(case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname in ('stock_orders_internal', 'stock_supplier_turns_internal', 'stock_order_placed_internal', 'stock_order_notice_internal', 'present_stock_orders_internal')) = 5
  and not exists (select from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
    and p.proname in ('stock_orders_internal', 'stock_supplier_turns_internal', 'stock_order_placed_internal', 'stock_order_notice_internal', 'present_stock_orders_internal')) then 1 else 0 end) as nadie_las_llama;
select 1/(case when pg_get_functiondef('public.agent_today_stock_internal(uuid,uuid,timestamptz)'::regprocedure) like '%stock_supplier_turns_internal%'
  and pg_get_functiondef('public.agent_today_v1()'::regprocedure) like '%stock_order_placed_internal%'
  and pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure) like '%Le toca pedido a%' then 1 else 0 end) as hoy_y_el_asistente;
select 1/(case when position('''cancelled''' in pg_get_functiondef('public.aliexpress_purchase_v1(text)'::regprocedure)) < position('''unpaid''' in pg_get_functiondef('public.aliexpress_purchase_v1(text)'::regprocedure)) then 1 else 0 end) as cerrado_no_es_por_pagar;
select 1/(case when (select count(*) from cron.job where jobname = 'vinabike_stock_orders' and active) = 1 then 1 else 0 end) as con_su_reloj;
select 1/(case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%stock_order_presentations%' then 1 else 0 end) as con_respaldo;
