-- El stock del proveedor, para el asistente (R-81, 2026-12-13).
--
-- El asistente contestaba «disponibilidad del proveedor: no verificada» en
-- todo, aunque la base lee el catálogo de MKR cada 30 minutos desde el
-- 2026-11-19 (10.856 productos, stock exacto y precio neto). El 2026-12-12 el
-- dueño preguntó dónde comprar un motor sellado de 118 mm y si tenía stock:
-- MKR tenía el VP 68/118 con 1.226 unidades, y el asistente no lo sabía.
--
-- Del más confiable al menos:
--   1. el archivo que entrega el proveedor (`supplier_catalog_feeds`): exacto
--      y al día, sin entrar a ningún portal;
--   2. la conexión oficial de su tienda (WooCommerce, Shopify, VTEX), leída
--      por el servidor: Droppbike publica «25 disponibles» y el precio;
--   3. el navegador del ERP con la clave guardada, para los portales con
--      clave o detrás de Cloudflare (esos se marcan `erp_browser`).
--
-- Esta migración guarda CÓMO se lee la tienda de cada proveedor (como dato,
-- detectado solo, con su salud) y CADA lectura, y le da al asistente una sola
-- puerta: `assistant_supplier_stock_v1`. Nada de esto compra, publica ni
-- cambia un precio.

begin;

create table if not exists public.supplier_store_sources (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null,
  -- Cómo se lee: una conexión pública de la tienda, el navegador del ERP
  -- (portal con clave o protegido) o nada que leer.
  method text not null check (method in (
    'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
    'erp_browser', 'none'
  )),
  origin text not null
    check (origin ~ '^https://[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'),
  detected_at timestamptz not null default clock_timestamp(),
  last_ok_at timestamptz,
  last_failure_at timestamptz,
  last_failure_status text check (last_failure_status is null or last_failure_status in (
    'blocked', 'login_required', 'unreachable', 'unreadable', 'no_public_catalog'
  )),
  consecutive_failures integer not null default 0 check (consecutive_failures >= 0),
  updated_at timestamptz not null default clock_timestamp(),
  unique (tenant_id, supplier_id),
  foreign key (tenant_id, supplier_id)
    references public.suppliers(tenant_id, id) on delete cascade
);

create table if not exists public.supplier_store_readings (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null,
  query text not null check (char_length(query) between 2 and 120),
  query_key text not null check (char_length(query_key) between 2 and 120),
  method text not null check (method in (
    'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
    'erp_browser', 'none'
  )),
  status text not null check (status in (
    'ok', 'no_matches', 'blocked', 'login_required', 'unreachable',
    'unreadable', 'no_public_catalog'
  )),
  offers jsonb not null default '[]'::jsonb
    check (jsonb_typeof(offers) = 'array' and jsonb_array_length(offers) <= 10),
  checked_at timestamptz not null default clock_timestamp(),
  run_id uuid,
  created_by uuid,
  foreign key (tenant_id, supplier_id)
    references public.suppliers(tenant_id, id) on delete cascade
);

create index if not exists supplier_store_readings_recent_idx
  on public.supplier_store_readings (tenant_id, supplier_id, query_key, checked_at desc);

alter table public.supplier_store_sources enable row level security;
alter table public.supplier_store_readings enable row level security;

revoke all on public.supplier_store_sources from public, anon, authenticated;
revoke all on public.supplier_store_readings from public, anon, authenticated;
grant select on public.supplier_store_sources to authenticated;
grant select on public.supplier_store_readings to authenticated;

drop policy if exists supplier_store_sources_tenant_read on public.supplier_store_sources;
create policy supplier_store_sources_tenant_read
  on public.supplier_store_sources for select to authenticated
  using (tenant_id = public.user_tenant_id());

drop policy if exists supplier_store_readings_tenant_read on public.supplier_store_readings;
create policy supplier_store_readings_tenant_read
  on public.supplier_store_readings for select to authenticated
  using (tenant_id = public.user_tenant_id());

-- La frase como clave: sin tildes, en minúsculas y con un espacio entre
-- palabras, para reconocer «Motor sellado 118» y «motor  sellado 118» como la
-- misma búsqueda al reutilizar una lectura reciente.
create or replace function public.supplier_stock_query_key_internal_v1(p_query text)
returns text
language sql
immutable
set search_path = pg_catalog, public, extensions, pg_temp
as $$
  select lower(public.unaccent(btrim(regexp_replace(coalesce(p_query, ''), '\s+', ' ', 'g'))));
$$;

-- Las palabras que tienen que estar todas en el nombre. Una unidad suelta
-- («mm», «v») o un artículo no identifican nada y dejarían fuera filas que
-- escriben la medida pegada («68/118mm»).
create or replace function public.supplier_stock_query_tokens_internal_v1(p_query text)
returns text[]
language sql
immutable
set search_path = pg_catalog, public, extensions, pg_temp
as $$
  select coalesce(array_agg(token order by ordinal), '{}'::text[])
  from (
    select token, ordinal
    from unnest(
      regexp_split_to_array(
        regexp_replace(
          public.supplier_stock_query_key_internal_v1(p_query),
          '([0-9]),([0-9])', '\1.\2', 'g'
        ),
        '[^a-z0-9.]+'
      )
    ) with ordinality as parts(token, ordinal)
    where token <> ''
      and token not in (
        'de', 'del', 'la', 'el', 'los', 'las', 'un', 'una', 'unos', 'para',
        'con', 'sin', 'y', 'o', 'en', 'mm', 'cm', 'v', 'x', 'pulgadas'
      )
      and (char_length(token) > 1 or token ~ '^[0-9]$')
    order by ordinal
    limit 8
  ) kept;
$$;

revoke all on function public.supplier_stock_query_key_internal_v1(text) from public, anon, authenticated;
revoke all on function public.supplier_stock_query_tokens_internal_v1(text) from public, anon, authenticated;

-- La única puerta del asistente. Devuelve, en un sobre de herramienta:
--   * `source = feed`: lo que dice el archivo del proveedor, con su hora;
--   * `source = store`: a quién leer por su tienda pública, con cómo se lee
--     y la lectura de los últimos 15 minutos si ya la hay.
-- Con nombres de proveedores se limita a ellos; sin nombres, el archivo se
-- busca entero (el proveedor puede tenerlo aunque nunca se lo hayamos
-- comprado) y las tiendas son las de quienes más nos han vendido eso.
create or replace function public.assistant_supplier_stock_v1(
  p_query text,
  p_supplier_names text[] default null,
  p_limit integer default 8
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_authority record;
  v_query_key text := public.supplier_stock_query_key_internal_v1(p_query);
  v_tokens text[] := public.supplier_stock_query_tokens_internal_v1(p_query);
  v_limit integer := least(greatest(coalesce(p_limit, 8), 1), 10);
  v_named uuid[];
  v_items jsonb := '[]'::jsonb;
  v_feed jsonb;
  v_store jsonb;
  v_ranked jsonb;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if char_length(v_query_key) not between 2 and 120 or cardinality(v_tokens) = 0 then
    raise exception 'supplier_stock_query_invalid' using errcode = '22023';
  end if;
  if p_supplier_names is not null and (
    cardinality(p_supplier_names) not between 1 and 5
    or exists (
      select 1 from unnest(p_supplier_names) name
      where name is null or char_length(btrim(name)) not between 1 and 80
    )
  ) then
    raise exception 'supplier_stock_names_invalid' using errcode = '22023';
  end if;

  -- Cada nombre dicho, al proveedor activo del taller que mejor calza: igual
  -- al nombre, nombre comercial o alias; si no, que lo contenga.
  if p_supplier_names is not null then
    select array_agg(distinct match.id)
    into v_named
    from unnest(p_supplier_names) said(name)
    cross join lateral (
      select supplier.id
      from public.suppliers supplier
      where supplier.tenant_id = v_authority.tenant_id
        and coalesce(supplier.is_active, true)
        and (
          lower(public.unaccent(supplier.name)) = lower(public.unaccent(btrim(said.name)))
          or lower(public.unaccent(coalesce(supplier.trade_name, ''))) = lower(public.unaccent(btrim(said.name)))
          or exists (
            select 1 from unnest(coalesce(supplier.aliases, '{}'::text[])) alias
            where lower(public.unaccent(alias)) = lower(public.unaccent(btrim(said.name)))
          )
          or lower(public.unaccent(supplier.name)) like
            '%' || lower(public.unaccent(btrim(said.name))) || '%'
        )
      order by
        (lower(public.unaccent(supplier.name)) = lower(public.unaccent(btrim(said.name)))) desc,
        char_length(supplier.name)
      limit 1
    ) match;
    v_named := coalesce(v_named, '{}'::uuid[]);
  end if;

  -- 1. Los archivos de proveedor.
  select coalesce(jsonb_agg(feed_item order by feed_item ->> 'supplierName'), '[]'::jsonb)
  into v_feed
  from (
    select jsonb_build_object(
      'entityId', feed.supplier_id,
      'source', 'feed',
      'supplierName', supplier.name,
      'readAt', feed.last_ok_at,
      'feedStatus', coalesce(feed.last_status, 'unknown'),
      'accountDiscountPercent', feed.account_discount_percent,
      'totalMatches', coalesce(matches.total, 0),
      'offers', coalesce(matches.offers, '[]'::jsonb)
    ) as feed_item
    from public.supplier_catalog_feeds feed
    join public.suppliers supplier
      on supplier.tenant_id = feed.tenant_id and supplier.id = feed.supplier_id
    cross join lateral (
      select
        count(*)::integer as total,
        jsonb_agg(
          jsonb_build_object(
            'name', left(found.name, 140),
            'brand', nullif(left(found.brand, 60), ''),
            'sku', found.supplier_sku,
            'stock', found.stock,
            'listNet', found.price_net,
            'offerNet', found.price_offer_net,
            'stockChangedAt', found.stock_changed_at
          )
          order by found.rank_in_stock desc, found.stock desc, char_length(found.name)
        ) filter (where found.position <= v_limit) as offers
      from (
        select
          item.*,
          (item.stock > 0)::integer as rank_in_stock,
          row_number() over (
            order by (item.stock > 0) desc, item.stock desc, char_length(item.name)
          ) as position
        from public.supplier_catalog_feed_items item
        where item.tenant_id = feed.tenant_id
          and item.feed_id = feed.id
          and item.is_listed
          and not exists (
            select 1 from unnest(v_tokens) token
            where position(
              token in lower(public.unaccent(
                item.name || ' ' || item.brand || ' ' || item.supplier_sku || ' ' ||
                coalesce(item.product_code, '')
              ))
            ) = 0
          )
      ) found
    ) matches
    where feed.tenant_id = v_authority.tenant_id
      and feed.enabled
      and (v_named is null or feed.supplier_id = any(v_named))
  ) feeds;

  -- 2. Las tiendas: los proveedores dichos, o quienes más nos han vendido
  -- eso, más los que ya sabemos que tienen una conexión pública. Un proveedor
  -- con archivo no se lee también por su tienda: el archivo manda.
  if v_named is null then
    v_ranked := coalesce(
      public.purchase_supplier_concentration_internal_v1(
        v_authority.tenant_id, p_query, null, null, 4
      ) -> 'items',
      '[]'::jsonb
    );
  end if;

  select coalesce(jsonb_agg(store_item order by store_item ->> 'order'), '[]'::jsonb)
  into v_store
  from (
    select jsonb_build_object(
      'entityId', supplier.id,
      'source', 'store',
      'order', lpad(candidate.ordinal::text, 3, '0'),
      'supplierName', supplier.name,
      'website', nullif(btrim(supplier.website), ''),
      'method', source.method,
      'detectedAt', source.detected_at,
      'lastStatus', source.last_failure_status,
      'consecutiveFailures', coalesce(source.consecutive_failures, 0),
      'recentReading', (
        select jsonb_build_object(
          'method', reading.method,
          'status', reading.status,
          'offers', reading.offers,
          'checkedAt', reading.checked_at
        )
        from public.supplier_store_readings reading
        where reading.tenant_id = supplier.tenant_id
          and reading.supplier_id = supplier.id
          and reading.query_key = v_query_key
          and reading.checked_at > clock_timestamp() - interval '15 minutes'
        order by reading.checked_at desc
        limit 1
      )
    ) as store_item
    from (
      select supplier_id, min(ordinal) as ordinal
      from (
        select named.id as supplier_id, 1 as ordinal
        from unnest(coalesce(v_named, '{}'::uuid[])) named(id)
        union all
        select (ranked.value ->> 'entityId')::uuid, 10 + ranked.ordinality::integer
        from jsonb_array_elements(coalesce(v_ranked, '[]'::jsonb)) with ordinality ranked(value, ordinality)
        where v_named is null
        union all
        select known.supplier_id, 50
        from public.supplier_store_sources known
        where v_named is null
          and known.tenant_id = v_authority.tenant_id
          and known.method in ('woocommerce_store_api', 'shopify_storefront', 'vtex_catalog')
      ) wanted
      group by supplier_id
    ) candidate
    join public.suppliers supplier
      on supplier.tenant_id = v_authority.tenant_id and supplier.id = candidate.supplier_id
    left join public.supplier_store_sources source
      on source.tenant_id = supplier.tenant_id and source.supplier_id = supplier.id
    where coalesce(supplier.is_active, true)
      and not exists (
        select 1 from public.supplier_catalog_feeds feed
        where feed.tenant_id = supplier.tenant_id
          and feed.supplier_id = supplier.id
          and feed.enabled
      )
    order by candidate.ordinal
    limit 5
  ) stores;

  v_items := v_feed || v_store;

  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id,
    v_items,
    false,
    jsonb_array_length(v_items)
  );
end;
$$;

-- Anota una lectura de tienda y la salud de cómo se lee ese proveedor. La
-- llama el servidor del asistente después de leer; una lectura fallida nunca
-- borra el método que funcionaba: suma una falla, y tres seguidas hacen que
-- la próxima vez se vuelva a detectar.
create or replace function public.assistant_record_supplier_store_reading_v1(
  p_supplier_id uuid,
  p_query text,
  p_method text,
  p_status text,
  p_offers jsonb,
  p_origin text,
  p_run_id uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '4000ms'
as $$
declare
  v_authority record;
  v_query_key text := public.supplier_stock_query_key_internal_v1(p_query);
  v_public_method boolean := p_method in (
    'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog'
  );
  v_good boolean := p_status in ('ok', 'no_matches');
  v_detected boolean := p_status in ('blocked', 'login_required', 'no_public_catalog');
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if not exists (
    select 1 from public.suppliers supplier
    where supplier.tenant_id = v_authority.tenant_id and supplier.id = p_supplier_id
  ) then
    raise exception 'supplier_not_found' using errcode = '42501';
  end if;
  if p_offers is null or jsonb_typeof(p_offers) <> 'array'
    or jsonb_array_length(p_offers) > 10
    or octet_length(p_offers::text) > 16384
  then
    raise exception 'supplier_store_offers_invalid' using errcode = '22023';
  end if;
  if v_good and not v_public_method then
    raise exception 'supplier_store_method_invalid' using errcode = '22023';
  end if;

  insert into public.supplier_store_readings (
    tenant_id, supplier_id, query, query_key, method, status, offers,
    run_id, created_by
  ) values (
    v_authority.tenant_id, p_supplier_id, btrim(p_query), v_query_key,
    p_method, p_status, p_offers, p_run_id, v_authority.actor_user_id
  );

  insert into public.supplier_store_sources as source (
    tenant_id, supplier_id, method, origin, detected_at, last_ok_at,
    last_failure_at, last_failure_status, consecutive_failures, updated_at
  ) values (
    v_authority.tenant_id, p_supplier_id, p_method, lower(p_origin),
    clock_timestamp(),
    case when v_good then clock_timestamp() end,
    case when v_good then null else clock_timestamp() end,
    case when v_good then null else p_status end,
    case when v_good or v_detected then 0 else 1 end,
    clock_timestamp()
  )
  on conflict (tenant_id, supplier_id) do update set
    -- Lo que se detectó (una conexión pública que contestó, o un portal con
    -- clave / protegido / sin catálogo) reemplaza el método; una falla de red
    -- o de lectura sólo suma.
    method = case
      when v_good or v_detected then excluded.method
      else source.method
    end,
    origin = excluded.origin,
    detected_at = case
      when (v_good or v_detected) and source.method is distinct from excluded.method
        then clock_timestamp()
      else source.detected_at
    end,
    last_ok_at = case when v_good then clock_timestamp() else source.last_ok_at end,
    last_failure_at = case when v_good then source.last_failure_at else clock_timestamp() end,
    last_failure_status = case when v_good then source.last_failure_status else p_status end,
    consecutive_failures = case
      when v_good or v_detected then 0
      else source.consecutive_failures + 1
    end,
    updated_at = clock_timestamp();

  return jsonb_build_object('recorded', true);
end;
$$;

revoke all on function public.assistant_supplier_stock_v1(text, text[], integer) from public, anon;
revoke all on function public.assistant_record_supplier_store_reading_v1(uuid, text, text, text, jsonb, text, uuid) from public, anon;
grant execute on function public.assistant_supplier_stock_v1(text, text[], integer) to authenticated;
grant execute on function public.assistant_record_supplier_store_reading_v1(uuid, text, text, text, jsonb, text, uuid) to authenticated;

commit;
