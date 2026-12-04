-- Se retiran las huellas de búsqueda por parecido de los productos
-- (embeddings), de raíz (2026-12-04).
--
-- Las calculaba Gemini, que el dueño no quiere en ninguna parte («Yo no quiero
-- usar más esa mierda de Gemini en ningún lado»), y una huella sólo sirve
-- contra preguntas convertidas con el mismo modelo: sin Gemini no sirven para
-- nada. Además pesaban: medido ese día, 15,7 MB de los 21,7 MB que baja el ERP
-- cada vez que carga la lista completa de productos (`select *`), sin que
-- ninguna pantalla las muestre. Y ya estaban medio rotas: 154 productos del
-- último mes no tenían huella, porque Gemini no respondía.
--
-- Lo único que las usaba era un enriquecimiento del atajo de búsqueda de
-- productos del asistente, que ya funciona igual con la búsqueda por
-- palabras; el asistente nuevo, con Claude, reformula la búsqueda solo.
--
-- Orden: la función `gemini-proxy` dejó antes de calcular huellas (410
-- `embeddings_retired`), así que ninguna app instalada vuelve a escribir esta
-- columna (la app sólo la manda cuando recibe una huella). Las huellas se
-- guardan aparte por si hubiera que volver; ese respaldo se puede borrar
-- cuando nadie lo haya echado de menos.

set local lock_timeout = '5s';

create table if not exists private.products_embedding_archive_20261204 as
select id as product_id, tenant_id, embedding
from public.products
where embedding is not null;

revoke all on table private.products_embedding_archive_20261204 from public;

drop function if exists public.match_products_semantic(vector, uuid, double precision, integer);

-- La vista lista sus columnas una por una: se vuelve a crear sin la huella,
-- igual en todo lo demás (security_invoker y permisos incluidos). Las
-- funciones del asistente que la leen no usan esa columna.
drop view public.products_with_sets;

create view public.products_with_sets with (security_invoker = true) as
SELECT id,
    name,
    sku,
    description,
    price,
    cost,
    tax_type,
    is_service,
    inventory_qty,
    created_at,
    category_id,
    is_active,
    updated_at,
    additional_images,
    brand,
    model,
    min_stock_level,
    image_url,
    supplier_id,
    supplier_name,
    barcode,
    stock_quantity,
    max_stock_level,
    image_urls,
    category,
    category_name,
    specifications,
    tags,
    unit,
    weight,
    track_stock,
    product_type,
    show_on_website,
    website_description,
    website_featured,
    supplier_reference,
    manufacturer,
    manufacturer_sku,
    gtin,
    hs_code,
    country_of_origin,
    color,
    size,
    material,
    dimensions,
    warranty_months,
    lifecycle_status,
    serialized,
    lot_tracking,
    expiration_tracking,
    expiry_days,
    lead_time_days,
    reorder_quantity,
    warehouse_location,
    price_currency,
    cost_currency,
    tax_rate,
    is_published,
    brand_id,
    tenant_id,
    is_google_merchant,
    supplier_code,
    is_set,
    set_type,
    parent_set_id,
    component_label,
    component_position,
    image_url_optimized,
    purchase_treatment,
    image_fingerprint,
    website_name,
    website_price,
    website_image_url,
    website_image_url_optimized,
    website_image_urls,
    website_seo_title,
    website_seo_description,
    website_search_terms,
    website_merchant_title,
    website_merchant_description,
    website_merchant_brand,
    website_merchant_gtin,
    website_merchant_mpn,
    website_google_product_category,
    is_whatsapp_catalog,
    whatsapp_catalog_title,
    whatsapp_catalog_description,
    whatsapp_catalog_price,
    whatsapp_catalog_sync_status,
    whatsapp_catalog_sync_error,
    whatsapp_catalog_sync_requested_at,
    whatsapp_catalog_synced_at,
    whatsapp_catalog_meta_product_id,
    whatsapp_catalog_synced_url,
    whatsapp_catalog_url_matches,
    whatsapp_catalog_verified_at,
    spec_revision,
    spec_reference_id,
    spec_template_id,
    spec_template_active_guard,
        CASE
            WHEN is_set THEN ( SELECT json_agg(json_build_object('id', psc.id, 'component_product_id', psc.component_product_id, 'component_label', psc.component_label, 'component_position', psc.component_position, 'component_name', cp.name, 'component_sku', cp.sku, 'stock_quantity', COALESCE(cp.stock_quantity, cp.inventory_qty, 0), 'quantity_in_set', psc.quantity_in_set, 'cost_ratio', psc.cost_ratio, 'price_ratio', psc.price_ratio) ORDER BY psc.component_position) AS json_agg
               FROM product_set_components psc
                 JOIN products cp ON cp.id = psc.component_product_id
              WHERE psc.set_product_id = p.id)
            ELSE NULL::json
        END AS set_components,
        CASE
            WHEN is_set THEN get_full_sets_count(id)
            ELSE NULL::integer
        END AS full_sets_available,
        CASE
            WHEN is_set THEN is_set_partial(id)
            ELSE NULL::boolean
        END AS is_partial,
        CASE
            WHEN parent_set_id IS NOT NULL THEN ( SELECT json_build_object('id', parent_product.id, 'name', parent_product.name, 'sku', parent_product.sku) AS json_build_object
               FROM products parent_product
              WHERE parent_product.id = p.parent_set_id)
            ELSE NULL::json
        END AS parent_set_info
   FROM products p;

grant select on public.products_with_sets to authenticated, service_role;

do $grant$
begin
  if exists (select 1 from pg_roles where rolname = 'codex_test_runner') then
    execute 'grant select on public.products_with_sets to codex_test_runner';
  end if;
end
$grant$;

-- Arrastra su índice ivfflat.
alter table public.products drop column if exists embedding;
