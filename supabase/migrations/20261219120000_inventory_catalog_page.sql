-- Inventario · Productos y Servicios (R-78).
-- Un solo corte para la página, las cantidades reales y las cifras del filtro.
-- La lista de columnas se comprueba contra Product.listPreviewSelect en Dart.
begin;
set local lock_timeout = '5s';

-- No sustituir otra versión de la lectura ni un aviso de otro dueño.
do $guard$
begin
  if exists (select from pg_proc where oid=to_regprocedure('public.inventory_catalog_page_v1(jsonb)')
             and (md5(prosrc)<>'42ed8e2d267eac3a53c739a9312adba9' or prosecdef or provolatile<>'s')) then
    raise exception 'La lectura de catálogo cambió. Revisar la migración antes de continuar.';
  end if;
  if exists (
    select from pg_trigger
     where tgrelid in ('public.product_set_components'::regclass,'public.product_categories'::regclass,
                       'public.product_brands'::regclass,'public.service_product_profile_mappings'::regclass)
       and tgname in ('table_changes_broadcast_insert','table_changes_broadcast_update','table_changes_broadcast_delete')
       and (tgfoid <> 'public.broadcast_table_changes()'::regprocedure or tgnargs<>0 or tgisinternal)
  ) then
    raise exception 'Hay un aviso de catálogo con otra configuración.';
  end if;
end
$guard$;

create or replace function public.inventory_catalog_page_v1(p_query jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security invoker
set search_path = pg_catalog, public
as $function$
declare
  shop uuid := public.user_tenant_id();
  services boolean := coalesce((p_query->>'services')::boolean,false);
  root_id uuid := (p_query->>'category_id')::uuid;
  supplier uuid := (p_query->>'supplier_id')::uuid;
  brand_key uuid := (p_query->>'brand_id')::uuid;
  selected_brand text;
  stock_filter text := coalesce(p_query->>'stock','all');
  missing boolean := coalesce((p_query->>'missing_profile')::boolean,false);
  published boolean := coalesce((p_query->>'published')::boolean,false);
  merchant boolean := coalesce((p_query->>'merchant')::boolean,false);
  inactive boolean := coalesce((p_query->>'include_inactive')::boolean,false);
  sort_key text := coalesce(p_query->>'sort','nameAsc');
  requested integer := greatest(1,(p_query->>'page')::int);
  page_size integer := greatest(1,least(100,(p_query->>'page_size')::int));
  ids_only boolean := coalesce((p_query->>'ids_only')::boolean,false);
  scanner text := lower(nullif(p_query->>'barcode',''));
  exact_ids uuid[];
  patterns text[];
  answer jsonb;
begin
  -- También hay políticas de lectura pública. Acotar cada fuente al taller,
  -- incluso una búsqueda exacta por código o una selección del asistente.
  if shop is null or auth.uid() is null then
    raise insufficient_privilege using message = 'Se requiere un taller activo';
  end if;
  if brand_key is not null and not services then
    select lower(b.name) into selected_brand from public.product_brands b
    where b.id = brand_key and (b.tenant_id = shop or b.tenant_id is null)
      and coalesce(b.is_active,true);
  end if;
  if p_query->>'ids' is not null then
    exact_ids := array(select value::uuid from jsonb_array_elements_text(p_query->'ids'));
  elsif p_query->>'terms' is not null then
    -- Los términos de productSearchTerms llegan plegados y en singular.
    -- El prefijo ***= de PostgreSQL compara literalmente hasta los signos.
    -- Sólo un entero puro necesita límites (16 y 160 son medidas distintas).
    patterns := array(
      select case when word ~ '^[0-9]+$' then '(^|[^0-9])'||word||'([^0-9]|$)'
                  else '***='||word end
      from jsonb_array_elements_text(p_query->'terms') w(word) where word <> ''
    );
  end if;

  with recursive
  categories(id) as (
    select root_id where root_id is not null
    union
    select c.id from public.product_categories c join categories a on c.parent_id = a.id
      where c.tenant_id = shop and coalesce(c.is_active,true)
  ),
  pieces as materialized (
    select p.id, p.parent_set_id, coalesce(p.stock_quantity,p.inventory_qty,0) as qty,
           greatest(1,c.quantity_in_set) as per_set, p.cost,
           coalesce(p.min_stock_level,1) as minimum,
           coalesce(p.product_type,'product') <> 'service'
           and coalesce(trim(p.purchase_treatment) not in ('workshop_consumable','workshopConsumable'),
                        not (coalesce(p.product_type,'product')='product' and p.track_stock is false)) as tracked
    from public.products p
    left join public.product_set_components c
      on c.tenant_id = shop and c.component_product_id = p.id and c.set_product_id = p.parent_set_id
    where p.tenant_id = shop and p.parent_set_id is not null
  ),
  sets as (
    select parent_set_id, min(greatest(qty,0) / per_set) as available
    from pieces group by parent_set_id
  ),
  -- El chip «sin perfil» abarca servicios inactivos y no depende del filtro.
  service_counts as (
    select count(*) as n, count(*) filter (where m.product_id is null) as missing_count
    from public.products p left join public.service_product_profile_mappings m
      on m.tenant_id = shop and m.product_id = p.id and m.status = 'active'
    where services and p.tenant_id = shop and p.product_type = 'service' and p.parent_set_id is null
  ),
  candidates as (
    select p.id,p.name,p.sku,p.price,p.cost,p.created_at,
           coalesce(p.is_published,true) as on_web,
           coalesce(p.is_set,false) as is_set,
           p.product_type = 'service' and m.product_id is null as needs_profile,
           coalesce(p.product_type,'product') <> 'service'
           and coalesce(trim(p.purchase_treatment) not in ('workshop_consumable','workshopConsumable'),
                        not (coalesce(p.product_type,'product')='product' and p.track_stock is false)) as tracked,
           coalesce(p.min_stock_level,1) as minimum,
           case when p.is_set then coalesce(s.available,0)
                else coalesce(p.stock_quantity,p.inventory_qty,0) end as qty
    from public.products p
    left join sets s on p.is_set and s.parent_set_id = p.id
    left join public.service_product_profile_mappings m on services and m.tenant_id = shop
      and m.product_id = p.id and m.status = 'active'
    left join public.product_categories cat on cardinality(patterns)>0 and cat.tenant_id = shop
      and cat.id = p.category_id and coalesce(cat.is_active,true)
    where p.tenant_id = shop and case when scanner is not null then
      lower(p.sku) = scanner or lower(p.barcode) = scanner
    else
      p.parent_set_id is null and (coalesce(p.product_type,'product')='service') = services
      and (inactive or coalesce(p.is_active,true))
      and (root_id is null or p.category_id in (select id from categories))
      and (supplier is null or p.supplier_id = supplier)
      and (not missing or (services and m.product_id is null))
      and (not published or coalesce(p.is_published,true))
      and (services or not merchant or p.is_google_merchant)
      and (services or brand_key is null or p.brand_id = brand_key or lower(p.brand) = selected_brand)
      and case when exact_ids is not null then p.id = any(exact_ids)
        when cardinality(patterns)>0 then
          public.search_text_fold(concat_ws(E'\n', p.name,p.sku,p.supplier_code,p.brand,p.model,
            coalesce(nullif(p.category_name,''),cat.name),p.barcode,
            array_to_string(p.alternate_codes,E'\n'))) ~ all(patterns)
        else true end
    end
  ),
  matched as materialized (
    select * from candidates
    where scanner is not null or services or stock_filter='all' or
      (tracked and case stock_filter
        when 'inStock' then qty>0 when 'outOfStock' then qty<=0
        when 'lowStock' then qty>0 and qty<=minimum else false end)
  ),
  -- El filtro cuenta juegos completos. La barra valora las piezas, una vez
  -- cada una, incluidas las que sobran al armar el último juego.
  physical as (
    select cost,qty,minimum from matched where tracked and not is_set
    union all
    select c.cost,c.qty,c.minimum from pieces c join matched m on m.id = c.parent_set_id
    where m.tracked and m.is_set and c.tracked
  ),
  stats as (
    select coalesce(sum(cost * qty) filter (where cost>0),0) as inventory_cost,
      count(*) filter (where qty>0 and qty<=minimum) as low_stock,
      count(*) filter (where qty<=0) as out_of_stock from physical
  ),
  totals as (
    select count(*) as n, count(*) filter (where on_web) as n_published,
           count(*) filter (where needs_profile) as n_missing,
           least(requested,greatest(1,(count(*)+page_size-1)/page_size)) as page
    from matched
  ),
  ranked as (
    select id, qty, row_number() over (order by
      case sort_key when 'createdAtAsc' then created_at end asc,
      case sort_key when 'createdAtDesc' then created_at end desc,
      case sort_key when 'nameAsc' then name when 'skuAsc' then sku end collate "C" asc,
      case sort_key when 'nameDesc' then name when 'skuDesc' then sku end collate "C" desc,
      case sort_key when 'priceAsc' then price when 'stockAsc' then qty end asc,
      case sort_key when 'priceDesc' then price when 'stockDesc' then qty end desc,
      id asc) as pos
    from matched
  ),
  visible as materialized (
    select r.* from ranked r, totals t
    where r.pos > (t.page-1)*page_size and r.pos <= t.page*page_size
  ),
  wanted as (
    select id, pos, qty as effective_qty, null::int as quantity_in_set from visible
    union all
    select c.id, v.pos, c.qty, c.per_set from pieces c join visible v on v.id = c.parent_set_id
  ),
  -- Leer las columnas anchas sólo para los identificadores de esta página.
  details as (
    select w.pos, w.quantity_in_set, w.effective_qty,
      p.id, p.tenant_id, p.name, p.sku, p.category_id, p.category_name, p.supplier_id, p.supplier_name,
      p.supplier_code, p.brand_id, p.brand, p.model, p.barcode, p.price, p.cost, p.gtin, p.description,
      p.website_description, p.inventory_qty, p.stock_quantity, p.min_stock_level, p.max_stock_level,
      p.image_url, p.image_url_optimized, p.image_fingerprint, p.image_urls, p.image_source_url,
      p.website_name, p.website_price, p.website_image_url, p.website_image_url_optimized,
      p.website_image_urls, p.website_seo_title, p.website_seo_description, p.website_search_terms,
      p.website_merchant_title, p.website_merchant_description, p.website_merchant_brand,
      p.website_merchant_gtin, p.website_merchant_mpn, p.website_google_product_category,
      p.is_whatsapp_catalog, p.whatsapp_catalog_title, p.whatsapp_catalog_description,
      p.whatsapp_catalog_price, p.whatsapp_catalog_sync_status, p.whatsapp_catalog_sync_error,
      p.whatsapp_catalog_meta_product_id, p.whatsapp_catalog_synced_at, p.whatsapp_catalog_synced_url,
      p.whatsapp_catalog_url_matches, p.whatsapp_catalog_verified_at, p.warehouse_location, p.tax_rate,
      p.is_active, p.is_published, p.is_google_merchant, p.purchase_treatment, p.product_type,
      p.track_stock, p.is_set, p.set_type, p.parent_set_id, p.component_label, p.component_position,
      p.merged_into_product_id, p.alternate_codes, p.created_at, p.updated_at
    from wanted w join public.products p on p.id = w.id and p.tenant_id = shop
  ),
  payload as (
    select coalesce(jsonb_agg(to_jsonb(d)-'pos'-'quantity_in_set' order by d.pos)
                    filter (where d.quantity_in_set is null),'[]'::jsonb) as rows,
           coalesce(jsonb_agg(to_jsonb(d)-'pos' order by d.pos,d.component_position,d.id)
                    filter (where d.quantity_in_set is not null),'[]'::jsonb) as components
    from details d
  )
  select case when ids_only then jsonb_build_object('tenant_id',shop,'ids',
    coalesce((select jsonb_agg(id order by id) from matched),'[]'::jsonb))
  else (select jsonb_build_object('tenant_id',shop,'page',t.page,'total',t.n,
      'rows',p.rows,'components',p.components,'published',t.n_published,
      'missing_profile',t.n_missing,'services_total',sc.n,'services_missing',sc.missing_count,
      'inventory_cost',s.inventory_cost,'low_stock',s.low_stock,'out_of_stock',s.out_of_stock)
    from totals t cross join payload p cross join stats s cross join service_counts sc)
  end into answer;
  return answer;
end
$function$;

revoke all on function public.inventory_catalog_page_v1(jsonb) from public, anon, service_role;
grant execute on function public.inventory_catalog_page_v1(jsonb) to authenticated;
comment on function public.inventory_catalog_page_v1(jsonb) is
  'Página de Productos y Servicios con totales del filtro, stock de juegos y componentes de las filas visibles.';

-- products ya avisa. Estas escrituras también cambian la lista aunque nadie
-- edite el producto. El canal existente envía sólo identificadores del taller.
drop trigger if exists table_changes_broadcast_insert on public.product_set_components;
create trigger table_changes_broadcast_insert after insert on public.product_set_components
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.product_set_components;
create trigger table_changes_broadcast_update after update on public.product_set_components
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_delete on public.product_set_components;
create trigger table_changes_broadcast_delete after delete on public.product_set_components
  referencing old table as changed_rows for each statement execute function public.broadcast_table_changes();

drop trigger if exists table_changes_broadcast_insert on public.product_categories;
create trigger table_changes_broadcast_insert after insert on public.product_categories
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.product_categories;
create trigger table_changes_broadcast_update after update on public.product_categories
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_delete on public.product_categories;
create trigger table_changes_broadcast_delete after delete on public.product_categories
  referencing old table as changed_rows for each statement execute function public.broadcast_table_changes();

drop trigger if exists table_changes_broadcast_insert on public.product_brands;
create trigger table_changes_broadcast_insert after insert on public.product_brands
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.product_brands;
create trigger table_changes_broadcast_update after update on public.product_brands
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_delete on public.product_brands;
create trigger table_changes_broadcast_delete after delete on public.product_brands
  referencing old table as changed_rows for each statement execute function public.broadcast_table_changes();

drop trigger if exists table_changes_broadcast_insert on public.service_product_profile_mappings;
create trigger table_changes_broadcast_insert after insert on public.service_product_profile_mappings
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.service_product_profile_mappings;
create trigger table_changes_broadcast_update after update on public.service_product_profile_mappings
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_delete on public.service_product_profile_mappings;
create trigger table_changes_broadcast_delete after delete on public.service_product_profile_mappings
  referencing old table as changed_rows for each statement execute function public.broadcast_table_changes();

commit;
