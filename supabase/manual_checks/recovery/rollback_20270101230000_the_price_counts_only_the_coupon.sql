-- Deshace 20270101230000_the_price_counts_only_the_coupon.sql: vuelve a restar lo que bajaron las tiendas.
begin;
CREATE OR REPLACE FUNCTION public.aliexpress_discount_internal(p_tenant_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with bought as (
    select left(known.created_text, 16) as at, sum(line.sale) as sale, sum(line.sale - line.discount) as net,
           min(line.discount / line.sale) as coupon, count(distinct known.order_id) as orders
      from public.aliexpress_orders known
     cross join lateral jsonb_to_recordset(known.lines) as line(sale numeric, discount numeric, paid numeric)
     where known.tenant_id = p_tenant_id and left(known.created_text, 10) >= to_char(current_date - 365, 'YYYY-MM-DD')
       and line.sale > 0 and line.paid > 0 and line.discount >= 0 and line.discount < line.sale
     group by 1
  ), stores as (
    -- En campaña las tiendas también bajan más: si hay compras con cupón, valen ésas.
    select 1 - sum(b.net / (1 - b.coupon)) / sum(b.sale) as off
      from bought b
     where b.orders >= 3 and (b.coupon >= 0.02 or not exists (select from bought other where other.orders >= 3 and other.coupon >= 0.02))
  )
  select least(greatest(round(1 - (1 - coalesce((select stores.off from stores), 0))
                                * (1 - coalesce((select sale.off from public.aliexpress_sale_counted_internal(shop.today) sale), 0)), 2), 0), 0.5)
    from (select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today) shop
$function$;
commit;
