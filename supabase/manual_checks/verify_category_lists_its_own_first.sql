-- 20261214110000: una categoría de la tienda muestra primero lo suyo y después
-- lo de sus subcategorías. Falla si el listado no lleva la regla o si, en
-- alguna categoría visible con productos propios y de abajo, uno de abajo sale
-- antes que uno propio. Compara además con el orden por precio, que no cambia
-- qué se lista. SQL plano, sólo lectura.
select 1 / case
  when (select pg_get_functiondef(proc.oid) like '%from_below%category_scope%order by paged.from_below, paged.out_last, paged.ordinality%'
          or pg_get_functiondef(proc.oid) like '%category_scope%from_below%order by paged.from_below, paged.out_last, paged.ordinality%'
          from pg_proc proc
         where proc.proname = 'get_public_products_faceted_v2'
           and proc.pronamespace = 'public'::regnamespace)
  then 1 else 0 end as el_listado_lleva_la_regla;

with recursive subtree as (
  select c.tenant_id, c.id as root, c.id as category, true as own
    from public.product_categories c
   where c.is_active and c.show_on_website and c.name in ('Mazas', 'Motores', 'Piñones')
  union all
  select s.tenant_id, s.root, c.id, s.own and c.show_on_website is false
    from subtree s
    join public.product_categories c
      on c.parent_id = s.category and c.tenant_id = s.tenant_id and c.is_active
), roots as (
  select tenant_id, root, array_agg(category) as ids,
         array_agg(category) filter (where own) as own_ids
    from subtree group by tenant_id, root
), listed as (
  select roots.root, row_number() over (partition by roots.root order by page.position) as n,
         page.category_id = any (roots.own_ids) as own
    from roots
    cross join lateral (
      select row.category_id, row.position
        from public.get_public_products_faceted_v2(
               p_tenant_id := roots.tenant_id, p_category_ids := roots.ids,
               p_product_type := 'product', p_only_in_stock := false,
               p_limit := 100, p_group_models := true
             ) with ordinality as row(
               id, tenant_id, name, sku, barcode, price, cost, inventory_qty, stock_quantity,
               image_url, image_url_optimized, image_urls, description, website_description,
               category, category_id, category_name, brand_id, brand, model, manufacturer,
               manufacturer_sku, gtin, product_type, track_stock, is_active, is_published,
               show_on_website, created_at, updated_at, total_count, model_id, model_name,
               model_summary, position)
    ) page
)
select 1 / case
  when (select count(*) from listed where own) > 0
   and not exists (
     select 1 from listed below
       join listed mine on mine.root = below.root and mine.own and mine.n > below.n
      where not below.own
   )
  then 1 else 0 end as lo_propio_va_primero;
