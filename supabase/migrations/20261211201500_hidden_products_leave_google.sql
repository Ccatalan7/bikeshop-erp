-- Un producto que se deja de mostrar en la web se va de Google (2026-12-11).
--
-- El dueño, al saber que 150 productos con stock estaban ocultos porque «al
-- parecer son productos con stock mal contado»: «un producto que se queda sin
-- stock o que es ocultado a propósito, debería quitar de google esos
-- productos». Sin stock la ficha se queda, con «Agotado», como recomienda
-- Google (20260923210000). Ocultada a propósito ya respondía 404 con noindex y
-- salía del sitemap, pero Google sólo se entera cuando vuelve a pasar: la
-- horquilla XCT30 la visitó el 9-nov, se ocultó el 21 y el 11-dic seguía en
-- Google, con tres personas que entraron y vieron «Producto no encontrado».
--
-- Lo que faltaba:
-- 1. Cuándo y por qué dejó de mostrarse: `products.web_hidden_at` lo escribe
--    un disparador al apagarse la venta web; `web_hidden_reason` lo pone quien
--    oculta en la misma escritura (el ERP pregunta si el stock está mal).
-- 2. La tienda responde «ya no está» (410) con parecidos que sí se venden:
--    `get_public_retired_product_v1`.
-- 3. El build escribe sitemap-retirados.xml con las fichas ocultas que Google
--    todavía muestra, para que pase pronto y las saque:
--    `get_retired_product_urls_v1`.
--
-- No se reescribe ningún producto ya oculto: tocar sus filas despierta la
-- sincronización de WhatsApp, la publicación de la tienda y los avisos en
-- vivo del ERP. Para ellos la fecha es la de su último cambio.
--
-- El orden importa: el `alter table` toma `products` entera hasta el commit
-- (tienda y caja esperan), así que las funciones se crean antes y después de
-- él sólo quedan los comentarios y el disparador.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- Funciones (no necesitan las columnas nuevas para crearse)
-- ---------------------------------------------------------------------------

-- Visible means the three switches the public read asks for; the rest of the
-- ladder (price, photo, tax…) is not a decision to hide it.
create or replace function private.product_web_hidden_track()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_was boolean := coalesce(old.is_active, true)
    and coalesce(old.is_published, false)
    and coalesce(old.show_on_website, false);
  v_is boolean := coalesce(new.is_active, true)
    and coalesce(new.is_published, false)
    and coalesce(new.show_on_website, false);
begin
  if v_is then
    new.web_hidden_at := null;
    new.web_hidden_reason := null;
  elsif v_was then
    new.web_hidden_at := clock_timestamp();
  end if;
  return new;
end;
$$;

revoke all on function private.product_web_hidden_track() from public, anon, authenticated, service_role;

-- A path segment as the browser sent it, decoded: «RDM37%20SD» is the SKU
-- «RDM37 SD». Null when the bytes are not UTF-8.
create or replace function private.url_path_segment_decode_v1(p_segment text)
returns text
language plpgsql
immutable
strict
set search_path = pg_catalog, pg_temp
as $$
begin
  if strpos(p_segment, '%') = 0 then
    return p_segment;
  end if;
  -- Only a segment with an escape pays for the block that catches bad bytes.
  begin
    return convert_from(
      (select string_agg(
                case
                  when found.parts[1] ~ '^%[0-9A-Fa-f]{2}$'
                    then decode(substr(found.parts[1], 2), 'hex')
                  else convert_to(found.parts[1], 'UTF8')
                end,
                ''::bytea
                order by found.place)
         from regexp_matches(p_segment, '%[0-9A-Fa-f]{2}|%|[^%]+', 'g')
                with ordinality as found(parts, place)),
      'UTF8');
  exception
    when character_not_in_repertoire or untranslatable_character then
      return null;
  end;
end;
$$;

revoke all on function private.url_path_segment_decode_v1(text) from public, anon, authenticated, service_role;

-- Para la tienda (llave pública): si el código es de un producto de este
-- taller que la página no muestra, si está oculto a propósito (la tienda
-- responde 410; si no, es otro escalón de la regla y responde 404), su
-- categoría y hasta 8 parecidos que sí se venden con stock: los de
-- get_public_related_v2 sin «complementos», como los relacionados de la ficha
-- (fila, campos del sitio, modelo y marcas). Del producto oculto no devuelve
-- nada más: ni nombre, ni precio, ni stock. El código se compara como lo
-- compara la lectura pública: sin mayúsculas ni espacios en los extremos.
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

  return (
    with picked as (
      select pick.product_id, pick.place
        from public.get_public_related_v2(p_tenant_id, v_product.id, 12) pick
       where pick.kind is distinct from 'complemento'
    ),
    offered as (
      select to_jsonb(item) - 'cost' - 'total_count' as row,
             item.id,
             item.brand_id,
             picked.place
        from picked
        join public.get_public_products(
               p_tenant_id := p_tenant_id,
               -- With the product's own id the list is never empty (an empty
               -- list would read the whole catalog); hidden, it never comes
               -- back.
               p_product_ids := array(select picked.product_id from picked)
                                || array[v_product.id],
               p_only_in_stock := true,
               p_limit := 13
             ) item on item.id = picked.product_id
       order by picked.place
       limit 8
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
      'categoryId', v_product.category_id,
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
                 order by offered.place)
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
  'La ficha de un producto que la tienda no muestra: si está oculto a propósito (la tienda responde 410), su categoría, hasta 8 parecidos con stock y sus marcas (20261211201500).';

-- Para el build de la tienda (llave secreta): las direcciones de ficha que
-- Google mostró en los últimos 21 días (Search Console, web_presence) y cuyo
-- producto está oculto a propósito, con la fecha en que se ocultó. Cuando
-- Google deja de mostrarlas, salen solas de la lista. Las de categoría
-- (/productos/categoria/…) no son fichas; un producto que sólo falla otro
-- escalón de la regla (foto, precio) responde 404 y no va.
create or replace function public.get_retired_product_urls_v1(p_tenant_id uuid)
returns table (url text, lastmod date)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
#variable_conflict use_column
begin
  return query
    with shown as (
      select term.term as page,
             private.url_path_segment_decode_v1(
               substring(term.term from '^https://[^/]+/productos/[^/?#]+/([^/?#]+)$')
             ) as sku
        from public.web_presence_search_terms term
       where term.tenant_id = p_tenant_id
         and term.kind = 'page'
         and term.day > current_date - 21
         and term.impressions > 0
         and term.term ~ '^https://[^/]+/productos/[^/?#]+/[^/?#]+$'
         and term.term !~ '^https://[^/]+/productos/categoria/'
       group by term.term
    )
    select shown.page, coalesce(product.web_hidden_at, product.updated_at)::date
      from shown
      join lateral (
        select p.web_hidden_at, p.updated_at, p.is_active, p.is_published, p.show_on_website
          from public.products p
         where p.tenant_id = p_tenant_id
           and lower(p.sku) = lower(btrim(shown.sku))
           and coalesce(p.product_type, 'product') = 'product'
           and not coalesce(p.is_service, false)
         order by coalesce(p.is_active, true) desc, p.updated_at desc nulls last
         limit 1
      ) product on true
     where not (coalesce(product.is_active, true)
                and coalesce(product.is_published, false)
                and coalesce(product.show_on_website, false))
     order by shown.page;
end;
$$;

revoke all on function public.get_retired_product_urls_v1(uuid) from public, anon, authenticated;
grant execute on function public.get_retired_product_urls_v1(uuid) to service_role;

comment on function public.get_retired_product_urls_v1(uuid) is
  'Las fichas ocultas a propósito que Google mostró en los últimos 21 días, con la fecha en que se ocultaron: el build las escribe en sitemap-retirados.xml para que Google pase y las saque (20261211201500).';

-- ---------------------------------------------------------------------------
-- Las columnas y el disparador (desde aquí `products` queda tomada)
-- ---------------------------------------------------------------------------

alter table public.products
  add column if not exists web_hidden_at timestamptz,
  add column if not exists web_hidden_reason text,
  drop constraint if exists products_web_hidden_reason_check,
  add constraint products_web_hidden_reason_check
    check (web_hidden_reason is null or web_hidden_reason in ('stock_wrong', 'not_for_web'));

comment on column public.products.web_hidden_at is
  'Cuándo dejó de venderse en la web (activo, publicado y en la web pasó a falso). Lo escribe product_web_hidden_track; vuelve a null al mostrarse (20261211201500).';
comment on column public.products.web_hidden_reason is
  'Por qué se ocultó, si quien lo hizo lo dijo: stock_wrong (el stock estaba mal contado y quedó por revisar) o not_for_web (no se vende en la web). Se borra al mostrarse (20261211201500).';

-- Last of the BEFORE triggers, by name: zz_guard_consumable_off_web turns the
-- web off when a product becomes a workshop consumable, so this one has to
-- see the row after it. It also listens to the columns that guard reacts to
-- and to its own two, so a visible product never keeps a date or a reason.
drop trigger if exists zzz_products_web_hidden_track on public.products;
create trigger zzz_products_web_hidden_track
  before update of is_active, is_published, show_on_website, product_type,
    purchase_treatment, web_hidden_at, web_hidden_reason
  on public.products
  for each row execute function private.product_web_hidden_track();

commit;
