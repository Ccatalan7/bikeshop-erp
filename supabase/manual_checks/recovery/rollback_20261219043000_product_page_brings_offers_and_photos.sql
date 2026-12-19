-- Vuelta atrás de 20261219043000_product_page_brings_offers_and_photos.sql: la ficha deja de traer las ofertas y las copias, y el
-- servidor de páginas las pide aparte, como antes.
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.get_public_image_thumbnails_v1(p_tenant_id uuid, p_urls text[])
 RETURNS TABLE(source_url text, source_width integer, source_height integer, variants jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- Only the photos asked about, at most a page of cards' worth: the copies
  -- are public files, but the record is not a list to walk.
  select t.source_url, t.source_width, t.source_height, t.variants
    from public.public_image_thumbnails t
   where t.tenant_id = p_tenant_id
     and t.source_url = any (p_urls[1:200]);
$function$;

CREATE OR REPLACE FUNCTION public.get_public_product_page_v2(p_tenant_id uuid, p_sku text DEFAULT NULL::text, p_product_id uuid DEFAULT NULL::uuid, p_group_models boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return (
  with base as (
    select to_jsonb(product) - 'cost' - 'total_count' as row,
           product.id,
           product.category_id,
           product.brand_id
      from public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := case
               when p_product_id is not null then array[p_product_id]
             end,
             p_sku := case when p_product_id is null then p_sku end,
             p_only_in_stock := false,
             p_limit := 1
           ) product
     -- Without a SKU or an id the listing would return any product.
     where p_product_id is not null or nullif(btrim(p_sku), '') is not null
     limit 1
  ),
  picked as (
    -- 20261121020000: what replaces it, then what goes with it
    -- (get_public_related_v2), instead of the category's first 48 in stock.
    select pick.product_id, pick.place
      from base
      cross join lateral public.get_public_related_v2(p_tenant_id, base.id, 9) pick
  ),
  related as (
    select to_jsonb(item) - 'cost' - 'total_count' as row,
           item.id,
           item.brand_id,
           picked.place as position
      from picked
      join public.get_public_products(
             p_tenant_id := p_tenant_id,
             -- With the page's own id the list is never empty (an empty
             -- list would read the whole catalog).
             p_product_ids := array(select picked.product_id from picked)
                              || array(select base.id from base),
             p_only_in_stock := false,
             p_limit := 25
           ) item on item.id = picked.product_id
  ),
  pool_models as (
    -- 20261120230000: con p_group_models, el modelo de cada relacionado para
    -- su tarjeta. Sin el parámetro no se lee nada y no hay modelos.
    select found.product_id, found.model_id, found.model_name,
           found.variant_count, found.axes, found.price_min, found.price_max
      from public.get_public_product_models_v1(
             p_tenant_id,
             case when coalesce(p_group_models, false) then
               array(select related.id from related) || array(select base.id from base)
             else '{}'::uuid[] end
           ) found
  ),
  fit_picks as materialized (
    select fit.kind, fit.product_id, fit.fit_position
      from base
      cross join lateral public.get_public_product_fits_v1(
             p_tenant_id, base.id, 6) fit
  ),
  fits as (
    -- What goes with the product: the tubes that fit a tyre, the tyres a
    -- tube fits (20261024020000), cheapest first. Read together, and only
    -- when there are some (R-132): it asked the listing once for each.
    select to_jsonb(item) - 'cost' - 'total_count' as row,
           item.id,
           item.brand_id,
           fit_picks.kind,
           fit_picks.fit_position as position
      from (
        select array_agg(fit_picks.product_id) as ids
          from fit_picks
        having count(*) > 0
      ) asked
      cross join lateral public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := asked.ids,
             p_only_in_stock := true,
             p_limit := 24
           ) item
      join fit_picks on fit_picks.product_id = item.id
  ),
  website as (
    select p.id, to_jsonb(fields) as fields
      from public.products p
      cross join lateral (
        select p.is_set, p.set_type, p.parent_set_id, p.component_label,
               p.component_position, p.website_name, p.website_price,
               p.website_price_mode, p.website_description, p.website_seo_title,
               p.website_seo_description, p.website_search_terms,
               p.website_merchant_title, p.website_merchant_description,
               p.website_merchant_brand, p.website_merchant_gtin,
               p.website_merchant_mpn, p.website_google_product_category,
               p.website_image_url, p.website_image_url_optimized,
               p.website_image_urls, p.price_currency
      ) fields
     where p.tenant_id = p_tenant_id
       and p.id in (
         select id from base
         union all select id from related
         union all select id from fits
       )
  )
  select jsonb_build_object(
    'product', base.row || coalesce(
      (select website.fields from website where website.id = base.id),
      '{}'::jsonb),
    -- Raw rows of this store's or global brands: the client decides with
    -- canonicalPublicProductBrandNames, the rule the Flutter store applies.
    'brand_rows', coalesce((
      select jsonb_agg(to_jsonb(brand) order by brand.id)
        from (
          select b.id, b.name, b.tenant_id, b.is_active
            from public.product_brands b
           where b.is_active
             and (b.tenant_id = p_tenant_id or b.tenant_id is null)
             and b.id in (
               select base.brand_id
               union
               select related.brand_id from related
               union
               select fits.brand_id from fits
             )
        ) brand
    ), '[]'::jsonb),
    'specs', coalesce((
      select jsonb_agg(to_jsonb(spec))
        from public.get_public_product_technical_specs(p_tenant_id, base.id) spec
    ), '[]'::jsonb),
    'related', coalesce((
      select jsonb_agg(
               related.row
                 || coalesce(website.fields, '{}'::jsonb)
                 -- Con p_group_models, el modelo del relacionado para su
                 -- tarjeta («2 colores · 3 tallas», «Desde $X»).
                 || coalesce((
                      select jsonb_build_object(
                               'model_id', model.model_id,
                               'model_name', model.model_name,
                               'model_summary', jsonb_build_object(
                                 'variants', model.variant_count,
                                 'axes', model.axes,
                                 'priceMin', model.price_min,
                                 'priceMax', model.price_max))
                        from pool_models model
                       where model.product_id = related.id), '{}'::jsonb)
               order by related.position)
        from related
        left join website on website.id = related.id
    ), '[]'::jsonb),
    'fits', coalesce((
      select jsonb_build_object(
               'kind', min(fits.kind),
               'items', jsonb_agg(
                 fits.row || coalesce(website.fields, '{}'::jsonb)
                 order by fits.position))
        from fits
        left join website on website.id = fits.id
    ), '{}'::jsonb)
  )
  -- El modelo de la ficha con sus variantes, sólo si la tienda lo pide.
  || case
       when coalesce(p_group_models, false) then jsonb_build_object(
         'model', public.get_public_product_model_v1(p_tenant_id, base.id))
       else '{}'::jsonb
     end
    from base
  );
end;
$function$;

commit;
