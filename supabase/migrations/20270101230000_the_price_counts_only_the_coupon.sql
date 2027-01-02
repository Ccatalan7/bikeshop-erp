-- El precio de AliExpress cuenta sólo el cupón (2027-01-01).
--
-- Hasta hoy se restaba además lo que las tiendas habían bajado en las compras con
-- cupón de septiembre y noviembre (17 %). Era suponer que lo repiten en cada
-- campaña, y no: el 1 de enero, abierta la campaña, 50 variantes costaban lo mismo
-- que los cuatro días anteriores (mediana −0,3 %), y en el carro de la página catorce
-- renglones salieron al precio de la vía oficial. El ERP mostraba 17 % menos de lo que
-- se paga. Lo que una tienda baje de verdad ya viene en el precio que se lee.

create or replace function public.aliexpress_discount_internal(p_tenant_id uuid)
returns numeric
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select least(greatest(round(coalesce((select sale.off from public.aliexpress_sale_counted_internal(shop.today) sale), 0), 3), 0), 0.5)
    from (select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today) shop
$function$;

revoke all on function public.aliexpress_discount_internal(uuid) from public, anon, authenticated, service_role;
