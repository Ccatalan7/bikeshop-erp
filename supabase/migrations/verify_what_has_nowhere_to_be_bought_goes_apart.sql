-- Después de 20270101260000.
select 1 / (case when public.aliexpress_instead_internal('{"state":"out_of_stock","other":{"item_id":"1","units":2,"stock":3}}', 6) is not null then 1 else 0 end) as donde_si_hay;
select 1 / (case when public.aliexpress_instead_internal('{"state":"out_of_stock","other":{"item_id":"1","units":2,"stock":3}}', 7) is null then 1 else 0 end) as si_alcanza;
select 1 / (case when public.aliexpress_instead_internal('{"state":"unread","other":{"item_id":"1","units":2,"stock":3}}', 1) is null then 1 else 0 end) as sin_leer_no_se_cambia;
select 1 / (case when public.aliexpress_instead_internal('{"other":{"item_id":"1","units":2,"stock":3}}', 1) is null then 1 else 0 end) as lo_dudoso_no_cuenta;
select 1 / (case when public.aliexpress_buyable_internal('{"ali":{"state":"ok"}}', 1) and not public.aliexpress_buyable_internal('{"cost":900}', 1) then 1 else 0 end) as que_se_puede_comprar;
select 1 / (case when pg_get_function_result('public.stock_orders_internal(uuid,jsonb,timestamptz)'::regprocedure) like '%apart jsonb%' then 1 else 0 end) as lo_que_queda_aparte;
select 1 / (case when pg_get_functiondef('public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)'::regprocedure) like '%''ali'', today.ali%' then 1 else 0 end) as el_trabajo_sabe_donde;
select 1 / (case when pg_get_functiondef('public.assistant_supplier_carts_internal(uuid)'::regprocedure) like '%c.apart%' then 1 else 0 end) as el_asistente_lo_dice;
select 1 / (case when not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.aliexpress_instead_internal(jsonb,numeric)',
  'public.aliexpress_buyable_internal(jsonb,numeric)', 'public.stock_orders_internal(uuid,jsonb,timestamptz)']) f where has_function_privilege(r, f, 'execute')) then 1 else 0 end) as nadie_las_llama;
