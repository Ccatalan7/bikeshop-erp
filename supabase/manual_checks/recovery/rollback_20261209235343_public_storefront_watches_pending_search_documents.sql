-- Reverso de 20261209235343_public_storefront_watches_pending_search_documents.sql:
-- la lista de la estampa de las páginas vuelve a las 43 tablas que tenía el
-- 2026-12-09 (la de 20261130230000), sin catalog_search_documents_pending.
-- Las páginas guardadas se rehacen una vez, porque la estampa cambia.
begin;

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

commit;
