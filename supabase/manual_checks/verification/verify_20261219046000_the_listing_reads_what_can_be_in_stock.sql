-- Verifica 20261219046000_the_listing_reads_what_can_be_in_stock.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / ((select position('select policy.stock_policy = ''available_only'' from policy' in prosrc) > 0
                and 'plan_cache_mode=force_generic_plan' = any (proconfig)
               from pg_proc where oid = 'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure)
            and (select (length(prosrc) - length(replace(prosrc, 'public.catalog_may_be_in_stock_internal_v1(', ''))) / length('public.catalog_may_be_in_stock_internal_v1(') = 4
                    and 'plan_cache_mode=auto' = any (proconfig)
               from pg_proc where oid = 'public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure)
            and (select p.provolatile = 'i' and p.proconfig is null and not p.prosecdef and l.lanname = 'sql'
                    and not has_function_privilege('anon', p.oid, 'EXECUTE')
                    and not has_function_privilege('authenticated', p.oid, 'EXECUTE')
               from pg_proc p join pg_language l on l.oid = p.prolang
              where p.oid = 'public.catalog_may_be_in_stock_internal_v1(text,boolean,boolean,integer,integer)'::regprocedure))::integer
       as lee_lo_que_puede_haber;

-- Lo disponible de un taller es lo mismo pedido de las dos formas: «sólo con stock», y todo lo
-- que se puede mostrar, filtrado aquí.
with shop as materialized (
  select p.tenant_id from public.products p
   where p.is_active and p.is_published and p.show_on_website
   group by 1 order by count(*) desc limit 1
), listed as materialized (
  select l.id from shop cross join lateral public.get_public_products(
           p_tenant_id := shop.tenant_id, p_only_in_stock := true, p_limit := 5000) l
), everything as materialized (
  select e.id from shop cross join lateral public.get_public_products(
           p_tenant_id := shop.tenant_id,
           p_product_ids := array(select p.id from public.products p where p.tenant_id = shop.tenant_id),
           p_only_in_stock := false, p_limit := 5000) e
   where e.product_type = 'service' or not coalesce(e.track_stock, true) or e.stock_quantity > 0
), policy as (
  select lower(coalesce(nullif(btrim((select s.value from public.website_settings s
           where s.tenant_id = shop.tenant_id and s.key = 'product_visibility_stock_policy' limit 1)), ''), 'available_only')) as name from shop
)
select 1 / (policy.name <> 'available_only'
            or (not exists (select id from listed except select id from everything)
                and not exists (select id from everything except select id from listed)))::integer as lo_mismo_de_las_dos_formas
  from policy;
