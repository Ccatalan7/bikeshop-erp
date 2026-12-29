-- Los cupones de AliExpress se leen solos (20261229210000).
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.aliexpress_coupon_reads'::regclass)
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r where has_table_privilege(r, 'public.aliexpress_coupon_reads', 'select,insert,update,delete')) then 1 else 0 end) as lecturas_cerradas;
select 1/(case when not exists (select from pg_proc p cross join unnest(array['anon', 'authenticated']) r where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
    and p.proname in ('ask_aliexpress_coupons_internal', 'aliexpress_coupons_clean_internal', 'aliexpress_coupon_for_internal', 'aliexpress_sale_json_internal', 'redeem_aliexpress_coupons', 'store_aliexpress_coupons'))
  and has_function_privilege('service_role', 'public.redeem_aliexpress_coupons(uuid, text)', 'execute') and has_function_privilege('service_role', 'public.store_aliexpress_coupons(text, jsonb, text)', 'execute')
  then 1 else 0 end) as solo_el_servidor;
select 1/(case when (select count(*) from cron.job where jobname = 'vinabike_aliexpress_coupons' and active) = 1 then 1 else 0 end) as con_su_reloj;
select 1/(case when pg_get_functiondef('public.aliexpress_connection_v1()'::regprocedure) like '%aliexpress_sale_json_internal%'
  and pg_get_functiondef('public.stock_supplier_turns_internal(uuid,timestamptz,jsonb)'::regprocedure) like '%aliexpress_coupon_for_internal%' then 1 else 0 end) as el_carro_y_el_aviso_la_leen;
-- El descuento sigue siendo creíble en cada taller con compras leídas.
select 1/(case when not exists (select from (select distinct o.tenant_id from public.aliexpress_orders o) shop
  where public.aliexpress_discount_internal(shop.tenant_id) not between 0.05 and 0.45) then 1 else 0 end) as descuento_creible;
