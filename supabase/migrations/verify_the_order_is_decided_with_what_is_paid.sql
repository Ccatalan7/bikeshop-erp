-- Después de 20270101240000.
select 1 / (case when public.aliexpress_found_cost_internal('{"other":{"counts":true,"pack_cost":16000,"shipping_cost":1000,"packs":2,"units":1}}') = 16500 then 1 else 0 end) as costo_de_lo_encontrado;
select 1 / (case when public.aliexpress_found_cost_internal('{"other":{"pack_cost":16000,"shipping_cost":1000,"packs":2,"units":1}}') is null then 1 else 0 end) as solo_si_cuenta;
select 1 / (case when public.stock_need_whole_packs_internal('{"ali":{"other":{"counts":true,"units":2}}}', 3) = 4 then 1 else 0 end) as paquetes_enteros;
select 1 / (case when public.stock_need_order_list_internal('{"ali":{"state":"ok","units":2,"pack_cost":900,"list_cost":1000,"shipping_cost":50}}', 3) = 2050 then 1 else 0 end) as a_su_precio;
select 1 / (case when pg_get_function_result('public.stock_orders_internal(uuid,jsonb,timestamptz)'::regprocedure) like '%listed numeric, coupon jsonb%' then 1 else 0 end) as con_su_cupon_aparte;
select 1 / (case when pg_get_functiondef('public.stock_needs_v1()'::regprocedure) like '%aliexpress_sale_json_internal(shop.day)%' then 1 else 0 end) as la_app_lo_sabe;
select 1 / (case when pg_get_functiondef('public.stock_need_position_internal(uuid)'::regprocedure) like '%aliexpress_found_cost_internal(costs.ali)%' then 1 else 0 end) as decide_con_lo_que_se_paga;
select 1 / (case when pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure) like '%stock_need_pack_internal(p.buy) as pack%' then 1 else 0 end) as de_a_paquetes;
select 1 / (case when not has_function_privilege('authenticated', 'public.stock_orders_internal(uuid,jsonb,timestamptz)', 'execute') then 1 else 0 end) as nadie_la_llama;
