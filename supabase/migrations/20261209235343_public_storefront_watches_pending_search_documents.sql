-- La estampa de las páginas vigila también catalog_search_documents_pending
-- (2026-12-09, a raíz de R-46).
--
-- Desde 20261209203700 la tienda lee las facetas guardadas con el documento
-- del buscador, y spec_public_facet_values_stored_internal_v1 mira
-- catalog_search_documents_pending para calcular en vivo las de un producto
-- que una escritura anotó como viejo. La tabla no entró en la lista de la
-- estampa de las páginas (private.public_storefront_watched_tables_v1), y su
-- comprobación, supabase/manual_checks/verify_public_storefront_change_stamp.sql,
-- falla en producción desde las 19:56 con «tablas que una página lee y la
-- huella no vigila: catalog_search_documents_pending». La anotación y su
-- limpieza viajan con escrituras que ya mueven la estampa (el producto, su
-- documento), pero la regla de la lista es no depender de eso: cada tabla que
-- lee una página guardada está en ella.
--
-- Volver atrás:
-- supabase/manual_checks/recovery/rollback_20261209235343_public_storefront_watches_pending_search_documents.sql.

begin;

-- The list as it is today, to compare at the end.
create temporary table watched_before on commit drop as
select private.public_storefront_watched_tables_v1() as tables;

create or replace function private.public_storefront_watched_tables_v1()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array[
    -- Catalog: products, their groups, prices and stock.
    'products',
    'product_brands',
    'product_categories',
    'categories',
    'product_models',
    'product_model_members',
    'product_set_components',
    'product_url_aliases',
    'featured_products',
    'public_image_thumbnails',
    -- Technical sheets and the filters built from them.
    'spec_facts',
    'spec_fact_values',
    'spec_definitions',
    'spec_definition_values',
    'spec_templates',
    'spec_template_fields',
    'product_spec_references',
    'category_tech_mappings',
    -- What goes with a product and how the catalog is searched.
    'catalog_part_affinity',
    'catalog_product_popularity',
    'catalog_search_documents',
    -- Products whose kept facets a write made old (20261209203700): read
    -- live until the minute's pass refreshes their document.
    'catalog_search_documents_pending',
    'catalog_search_terms',
    'catalog_search_words',
    -- What people look at: the order of «Lo más visto».
    'web_presence_items_daily',
    -- Sold out: on order, with the supplier's own availability.
    'product_on_order_terms',
    'supplier_catalog_feeds',
    'supplier_catalog_feed_items',
    'customer_quote_sold_out_brands',
    'customer_quote_purchase_orders',
    'purchase_invoices',
    -- Stock an online order holds.
    'online_orders',
    'online_order_items',
    'online_order_inventory_reservations',
    'orders',
    'bikes',
    -- Shipping tiers named on every page.
    'online_shipping_zones',
    'online_shipping_rate_tiers',
    'online_shipping_bike_categories',
    -- The shop and its site.
    'tenants',
    'website_blocks',
    'website_pages',
    'website_settings',
    'website_navigation'
  ]::text[];
$$;

comment on function private.public_storefront_watched_tables_v1() is
  'Every public table a kept page of the HTML storefront reads. get_public_storefront_change_stamp_v1 counts their writes; verify_public_storefront_change_stamp.sql fails when a public page read reaches a table missing here.';

revoke all on function private.public_storefront_watched_tables_v1()
  from public, anon, authenticated, service_role;

-- The same list plus the pending documents, each table once.
do $verify$
begin
  if array(
       select name
         from unnest(private.public_storefront_watched_tables_v1()) as w(name)
        order by name)
     is distinct from array(
       select name
         from (select unnest(tables) as name from watched_before
               union
               select 'catalog_search_documents_pending') as expected
        order by name) then
    raise exception 'watched tables: the list is not the one before plus the pending documents, once each';
  end if;
end
$verify$;

commit;
