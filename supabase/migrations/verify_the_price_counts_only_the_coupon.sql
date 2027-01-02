-- Lectura después de aplicar 20270101230000_the_price_counts_only_the_coupon.sql.
select 1/(case when position('aliexpress_orders' in pg_get_functiondef('public.aliexpress_discount_internal(uuid)'::regprocedure)) = 0
  and not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.aliexpress_discount_internal(uuid)', 'execute'))
  then 1 else 0 end) as solo_el_cupon;
select 1/(case when not exists (
    select 1 from public.aliexpress_connections connection
     where public.aliexpress_discount_internal(connection.tenant_id) is distinct from
           least(round(coalesce((select sale.off from public.aliexpress_sale_counted_internal((clock_timestamp() at time zone public.workshop_time_zone_internal(connection.tenant_id))::date) sale), 0), 3), 0.5))
  then 1 else 0 end) as es_el_de_la_campana;
