-- Read-back for 20261130230000_storefront_showcase_products.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as items_table_is_closed_to_the_public
from pg_class c
where c.oid = 'public.web_presence_items_daily'::regclass
  and c.relrowsecurity
  and not has_table_privilege('anon', c.oid, 'select')
  and has_table_privilege('authenticated', c.oid, 'select')
  and not has_table_privilege('authenticated', c.oid, 'insert')
  and exists (
    select 1 from pg_policies p
     where p.schemaname = 'public'
       and p.tablename = 'web_presence_items_daily'
       and p.policyname = 'web_presence_items_daily_tenant_read'
       and p.cmd = 'SELECT');

select 1 / count(*)::integer as showcase_is_a_public_definer_read
from pg_proc
where oid = 'public.get_public_showcase_products_v1(uuid,text,uuid[],integer)'::regprocedure
  and prosecdef
  and provolatile = 's'
  and has_function_privilege('anon', oid, 'execute')
  and has_function_privilege('service_role', oid, 'execute')
  and pg_get_functiondef(oid) like '%item.scope = ''chile''%'
  and pg_get_functiondef(oid) like '%p_only_in_stock := false%'
  and pg_get_functiondef(oid) like '%catalog_product_web_block_v1(p, web.policy) is null%';

select 1 / count(*)::integer as stamp_watches_the_items
from (select private.public_storefront_watched_tables_v1() as watched) w
where 'web_presence_items_daily' = any(w.watched)
  and cardinality(w.watched) = 43;

-- The shop's own showcase answers, at most what it asks for, all of it
-- buyable today and with a photo.
select 1 / count(*)::integer as showcase_answers_for_the_shop
from (
  select count(*) as shown,
         count(*) filter (
           where t.is_active and t.is_published and t.show_on_website
             and t.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
             and (nullif(btrim(coalesce(t.image_url, '')), '') is not null
                  or coalesce(cardinality(t.image_urls), 0) > 0)
         ) as good
    from public.get_public_showcase_products_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'trending', null, 16) t
) s
where s.shown between 1 and 16
  and s.good = s.shown;

-- «Recién llegados» answers newest first.
select 1 / count(*)::integer as newest_comes_newest_first
from (
  select array_agg(t.created_at order by n) as dates
    from public.get_public_showcase_products_v1(
      '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'newest', null, 8)
      with ordinality as t(id, tenant_id, name, sku, barcode, price, cost,
        inventory_qty, stock_quantity, image_url, image_url_optimized,
        image_urls, description, website_description, category, category_id,
        category_name, brand_id, brand, model, manufacturer, manufacturer_sku,
        gtin, product_type, track_stock, is_active, is_published,
        show_on_website, created_at, updated_at, n)
) s
where cardinality(s.dates) between 1 and 8
  and s.dates[1] >= s.dates[cardinality(s.dates)];
