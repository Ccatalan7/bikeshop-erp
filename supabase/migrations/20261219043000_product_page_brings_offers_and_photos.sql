-- R-132 · La ficha trae en una respuesta lo que su página pedía en dos viajes (2026-12-19).
--
-- El servidor de páginas leía la ficha y, con ella en la mano, volvía a la base por dos cosas:
-- cómo se ofrece cada producto sin stock (`get_public_sold_out_offers_v1`) y las copias chicas
-- de sus fotos (`get_public_image_thumbnails_v1`). Ese segundo viaje cuesta ~27 ms de red y
-- puerta de entrada, más que lo que la base demora en responderlo. Ahora van en la misma
-- respuesta: `sold_out_offers`, con el producto, sus relacionados y las variantes de su modelo, y
-- `photo_copies`, con las fotos de todo lo que la ficha muestra. Las responden las mismas dos
-- funciones, con sus mismas reglas. Un servidor que no las conoce las ignora y sigue pidiendo
-- aparte; uno que no las recibe, también.
--
-- `get_public_image_thumbnails_v1` guarda su plan, como las demás de `20261219042000`.
-- Pruebas: `product_page_brings_offers_and_photos.sql` y, en el servidor,
-- `services/storefront_html/test/public_reads_test.dart`.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219043000_product_page_brings_offers_and_photos.sql

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.get_public_product_page_v2(uuid,text,uuid,boolean)', 'f80268ea9a69e6f196dfd9589c666987'),
      ('public.get_public_image_thumbnails_v1(uuid,text[])', 'af0c0f650f117eb559dc832594a135ec')
    ) expected(fn, body)
   where (select md5(p.prosrc) from pg_proc p where p.oid = expected.fn::regprocedure)
         is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Lo que responde hoy, para comparar al final con los datos reales.
create temp table page_before on commit drop as
  select sample.tenant_id, sample.id,
         public.get_public_product_page_v2(p_tenant_id := sample.tenant_id, p_product_id := sample.id, p_group_models := true) as page
    from (select p.tenant_id, p.id from public.products p
           where p.is_active and p.is_published and p.show_on_website
           order by p.id limit 60) sample;

CREATE OR REPLACE FUNCTION public.get_public_image_thumbnails_v1(p_tenant_id uuid, p_urls text[])
 RETURNS TABLE(source_url text, source_width integer, source_height integer, variants jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  -- Only the photos asked about, at most a page of cards' worth: the copies
  -- are public files, but the record is not a list to walk.
  select t.source_url, t.source_width, t.source_height, t.variants
    from public.public_image_thumbnails t
   where t.tenant_id = p_tenant_id
     and t.source_url = any (p_urls[1:200]);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_product_page_v2(p_tenant_id uuid, p_sku text DEFAULT NULL::text, p_product_id uuid DEFAULT NULL::uuid, p_group_models boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_page jsonb;
  v_shown jsonb;
begin
  v_page := (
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
  if v_page is null then
    return null;
  end if;

  -- What the page server asked for in a second trip, after reading this
  -- answer (R-132, 20261219043000): how each good is offered without stock,
  -- and the smaller copies of the photos of every product on the page.
  v_shown := jsonb_build_array(v_page -> 'product')
    || coalesce(v_page -> 'related', '[]'::jsonb)
    || case when jsonb_typeof(v_page #> '{model,variants}') = 'array'
         then v_page #> '{model,variants}' else '[]'::jsonb end;
  return v_page || jsonb_build_object(
    'sold_out_offers', public.get_public_sold_out_offers_v1(
      p_tenant_id,
      array(select distinct (shown.item ->> 'id')::uuid
              from jsonb_array_elements(v_shown) shown(item))),
    'photo_copies', coalesce((
      with photos as materialized (
        select array_agg(distinct btrim(photo.url)) as urls
          from jsonb_array_elements(
                 v_shown
                 || case when jsonb_typeof(v_page #> '{fits,items}') = 'array'
                      then v_page #> '{fits,items}' else '[]'::jsonb end
               ) shown(item)
          cross join lateral (
            select shown.item ->> field.name as url
              from unnest(array['website_image_url', 'website_image_url_optimized',
                                'image_url', 'image_url_optimized']) field(name)
            union all
            select jsonb_array_elements_text(shown.item -> gallery.name)
              from unnest(array['website_image_urls', 'image_urls']) gallery(name)
             where jsonb_typeof(shown.item -> gallery.name) = 'array'
          ) photo
         where btrim(photo.url) ~ '^https?://'
      )
      -- The read of copies takes 200 photos at a time.
      select jsonb_agg(to_jsonb(copy) order by copy.source_url)
        from photos
        cross join lateral generate_series(1, cardinality(photos.urls), 200) first_one
        cross join lateral public.get_public_image_thumbnails_v1(
               p_tenant_id, photos.urls[first_one:first_one + 199]) copy
    ), '[]'::jsonb));
end;
$function$;

-- Lo de antes no cambia, y lo nuevo es lo que se pedía aparte.
do $check$
declare
  v_different integer;
begin
  select count(*) into v_different
    from page_before b
    cross join lateral (
      select public.get_public_product_page_v2(p_tenant_id := b.tenant_id, p_product_id := b.id, p_group_models := true) as page
    ) now_
   where (now_.page - 'sold_out_offers' - 'photo_copies') is distinct from b.page
      or (b.page is not null and now_.page -> 'sold_out_offers' is distinct from
            public.get_public_sold_out_offers_v1(b.tenant_id, array(
              select (shown.item ->> 'id')::uuid
                from jsonb_array_elements(jsonb_build_array(b.page -> 'product') || (b.page -> 'related')
                       || case when jsonb_typeof(b.page #> '{model,variants}') = 'array' then b.page #> '{model,variants}' else '[]'::jsonb end) shown(item))));
  if v_different > 0 then
    raise exception 'R-132: % product pages changed', v_different;
  end if;
end;
$check$;

commit;
