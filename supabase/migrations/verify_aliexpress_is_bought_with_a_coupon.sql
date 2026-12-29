-- AliExpress se compra cuando hay cupón (20261229200000).
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.aliexpress_sales'::regclass)
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r where has_table_privilege(r, 'public.aliexpress_sales', 'select,insert,update,delete')) then 1 else 0 end) as campanas_cerradas;
select 1/(case when not exists (select from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
    and p.proname in ('aliexpress_sale_internal', 'aliexpress_sale_words_internal', 'stock_supplier_turns_internal', 'stock_order_notice_internal', 'present_stock_orders_internal')) then 1 else 0 end) as nadie_las_llama;
select 1/(case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('stock_supplier_turns_internal', 'stock_order_notice_internal')) = 2 then 1 else 0 end) as una_sola_de_cada_una;
select 1/(case when (select count(*) from public.aliexpress_sales s where s.country = 'CL' and s.ends_on >= current_date) >= 3
  and not exists (select from public.aliexpress_sales a join public.aliexpress_sales b on a.country = b.country and a.starts_on < b.starts_on and a.ends_on >= b.starts_on) then 1 else 0 end) as campanas_por_delante_sin_encimarse;
select 1/(case when pg_get_functiondef('public.present_stock_orders_internal(timestamptz)'::regprocedure) like '%v_turn.sale%'
  and pg_get_functiondef('public.agent_today_stock_internal(uuid,uuid,timestamptz)'::regprocedure) like '%t.sale%'
  and pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure) like '%Conviene esperar para pedirle a%' then 1 else 0 end) as aviso_hoy_y_asistente;
-- Un AliExpress al que le toca y espera no sale también como que le toca.
select 1/(case when not exists (select from public.tenants t cross join lateral public.stock_supplier_turns_internal(t.id) turn
  where t.is_active and (turn.due and turn.waits or turn.waits and not coalesce((turn.sale ->> 'open')::boolean = false, false))) then 1 else 0 end) as espera_o_toca;
