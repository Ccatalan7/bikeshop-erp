-- La ficha retirada no enlaza a una categoría vacía (2026-12-11).
--
-- 20261211201500 devolvía la categoría del producto oculto y la tienda
-- enlazaba a ella. Con los datos de ese día muchas fichas ocultas son de
-- categorías donde nada se vende (Caramayolas, Reflectantes, Bicicletas para
-- niños): el enlace llevaba a un listado vacío. Ahora la lectura sube desde
-- la categoría del producto hasta la primera que el listado muestra con algo
-- que comprar (la misma lectura que /productos/categoria/<slug>, con lo que
-- se compra a pedido), y sin ninguna la tienda enlaza a /productos.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Para la tienda (llave pública): si el código es de un producto de este
-- taller que la página no muestra, si está oculto a propósito (la tienda
-- responde 410; si no, es otro escalón de la regla y responde 404), la
-- categoría a la que enlaza (la suya o la más cercana hacia arriba que tenga
-- algo a la venta) y hasta 12 parecidos que se pueden comprar hoy, primero
-- los con stock: los de get_public_related_v2 sin «complementos», como los
-- relacionados de la ficha (fila, campos del sitio, modelo y marcas). Del
-- producto oculto no devuelve nada más: ni nombre, ni precio, ni stock. El
-- código se compara como lo compara la lectura pública: sin mayúsculas ni
-- espacios en los extremos.
create or replace function public.get_public_retired_product_v1(
  p_tenant_id uuid,
  p_sku text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_sku text := btrim(coalesce(p_sku, ''));
  v_product record;
  v_category uuid;
  v_parent uuid;
  v_listed boolean;
  v_steps integer := 0;
begin
  if p_tenant_id is null or octet_length(v_sku) not between 1 and 80 then
    return null;
  end if;

  select p.id,
         p.category_id,
         not (coalesce(p.is_active, true)
              and coalesce(p.is_published, false)
              and coalesce(p.show_on_website, false)) as hidden
    into v_product
    from public.products p
   where p.tenant_id = p_tenant_id
     and lower(p.sku) = lower(v_sku)
     and coalesce(p.product_type, 'product') = 'product'
     and not coalesce(p.is_service, false)
   order by coalesce(p.is_active, true) desc, p.updated_at desc nulls last
   limit 1;
  if not found then
    return null;
  end if;

  -- The nearest of its categories, its own first, that the store lists with
  -- something to buy today: what /productos/categoria/<slug> shows by
  -- default (get_public_products_faceted_v2 over the category and all below
  -- it, on-order goods included). A link to an empty listing helps no one;
  -- with none, the page links to the whole catalog (null).
  v_category := v_product.category_id;
  while v_category is not null and v_steps < 8 loop
    select c.parent_id, coalesce(c.show_on_website, false) and coalesce(c.is_active, true)
      into v_parent, v_listed
      from public.product_categories c
     where c.tenant_id = p_tenant_id
       and c.id = v_category;
    if not found then
      v_category := null;
      exit;
    end if;
    exit when v_listed and exists (
      select 1
        from public.get_public_products_faceted_v2(
               p_tenant_id := p_tenant_id,
               p_category_ids := array(
                 with recursive below as (
                   select v_category as id
                   union
                   select child.id
                     from below
                     join public.product_categories child
                       on child.tenant_id = p_tenant_id
                      and child.parent_id = below.id
                 )
                 select below.id from below),
               p_product_type := 'product',
               p_only_in_stock := false,
               p_limit := 1,
               p_group_models := true));
    v_category := v_parent;
    v_steps := v_steps + 1;
  end loop;
  if v_steps >= 8 then
    v_category := null;
  end if;

  return (
    with picked as (
      select pick.product_id, pick.place
        from public.get_public_related_v2(p_tenant_id, v_product.id, 12) pick
       where pick.kind is distinct from 'complemento'
    ),
    offered as (
      -- What can be bought today, as get_public_related_v2 offers it: on the
      -- shelf first, then what is bought to order with its dispatch time.
      -- The page keeps those the sold-out offers read sells on order
      -- (get_public_sold_out_offers_v1) and shows eight.
      select to_jsonb(item) - 'cost' - 'total_count' as row,
             item.id,
             item.brand_id,
             picked.place,
             (coalesce(item.stock_quantity, 0) > 0
              or not coalesce(item.track_stock, true)) as in_stock
        from picked
        join public.get_public_products(
               p_tenant_id := p_tenant_id,
               -- With the product's own id the list is never empty (an empty
               -- list would read the whole catalog); hidden, it never comes
               -- back.
               p_product_ids := array(select picked.product_id from picked)
                                || array[v_product.id],
               p_only_in_stock := false,
               p_limit := 13
             ) item on item.id = picked.product_id
       order by 5 desc, picked.place
       limit 12
    ),
    models as (
      -- Each card's model, as the product page reads it with p_group_models
      -- («2 colores · 3 tallas», «Desde $X»).
      select found.product_id, found.model_id, found.model_name,
             found.variant_count, found.axes, found.price_min, found.price_max
        from public.get_public_product_models_v1(
               p_tenant_id,
               array(select offered.id from offered) || array[v_product.id]
             ) found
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
         and p.id in (select offered.id from offered)
    )
    select jsonb_build_object(
      'hidden', v_product.hidden,
      'categoryId', v_category,
      'related', coalesce((
        select jsonb_agg(
                 offered.row
                   || coalesce(website.fields, '{}'::jsonb)
                   || coalesce((
                        select jsonb_build_object(
                                 'model_id', model.model_id,
                                 'model_name', model.model_name,
                                 'model_summary', jsonb_build_object(
                                   'variants', model.variant_count,
                                   'axes', model.axes,
                                   'priceMin', model.price_min,
                                   'priceMax', model.price_max))
                          from models model
                         where model.product_id = offered.id), '{}'::jsonb)
                 order by offered.in_stock desc, offered.place)
          from offered
          left join website on website.id = offered.id
      ), '[]'::jsonb),
      -- Raw rows of this store's or global brands: the page decides with
      -- canonicalPublicProductBrandNames, as on the product page.
      'brand_rows', coalesce((
        select jsonb_agg(to_jsonb(brand))
          from (
            select b.id, b.name, b.tenant_id, b.is_active
              from public.product_brands b
             where b.is_active
               and (b.tenant_id = p_tenant_id or b.tenant_id is null)
               and b.id in (select offered.brand_id from offered)
          ) brand
      ), '[]'::jsonb)
    )
  );
end;
$$;

revoke all on function public.get_public_retired_product_v1(uuid, text) from public;
grant execute on function public.get_public_retired_product_v1(uuid, text) to anon, authenticated, service_role;

comment on function public.get_public_retired_product_v1(uuid, text) is
  'La ficha de un producto que la tienda no muestra: si está oculto a propósito (la tienda responde 410), la categoría más cercana con algo a la venta, hasta 12 parecidos que se compran hoy (primero los con stock, después a pedido) y sus marcas (20261211201500, 20261211214500, 20261211223000).';

commit;
