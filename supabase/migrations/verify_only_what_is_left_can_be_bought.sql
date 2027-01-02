-- Después de 20270101270000.
select 1 / (case when public.aliexpress_sells_internal('{"state":"ok","units":2,"stock":4}', 8) and not public.aliexpress_sells_internal('{"state":"ok","units":2,"stock":4}', 9) then 1 else 0 end) as hasta_lo_que_queda;
select 1 / (case when public.aliexpress_sells_internal('{"state":"ok","units":2}', 900) and not public.aliexpress_sells_internal('{"state":"unread","units":2,"stock":4}', 1) then 1 else 0 end) as sin_saber_no_se_descarta;
select 1 / (case when public.aliexpress_instead_internal('{"state":"ok","units":2,"stock":4,"other":{"item_id":"1","units":2,"stock":90}}', 10) is not null
  and public.aliexpress_instead_internal('{"state":"ok","units":2,"stock":4,"other":{"item_id":"1","units":2,"stock":90}}', 8) is null then 1 else 0 end) as entonces_la_otra;
select 1 / (case when public.stock_need_order_cost_internal('{"ali":{"state":"ok","units":2,"stock":1,"pack_cost":900,"shipping_cost":0,"other":{"units":2,"stock":90,"pack_cost":1000,"shipping_cost":50}}}', 4) = 2050 then 1 else 0 end) as a_su_precio;
select 1 / (case when pg_get_functiondef('public.stock_orders_internal(uuid,jsonb,timestamptz)'::regprocedure) like '%aliexpress_sells_internal(other.official, other.quantity)%' then 1 else 0 end) as la_agotada_no_cubre;
select 1 / (case when not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.aliexpress_sells_internal(jsonb,numeric)',
  'public.aliexpress_instead_internal(jsonb,numeric)', 'public.stock_orders_internal(uuid,jsonb,timestamptz)']) f where has_function_privilege(r, f, 'execute')) then 1 else 0 end) as nadie_las_llama;
