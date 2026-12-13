-- El stock del proveedor, leído por el navegador del ERP (R-81, 2026-12-13).
--
-- Con 20261213030000 el asistente lee el archivo del proveedor y la conexión
-- pública de su tienda desde el servidor. Quedaban fuera justo los tres
-- proveedores a los que se les compran los motores: RBX pide clave, la tienda
-- de Derman no contestaba y la de Comercial Ciclo no contesta desde fuera de
-- Chile. Esos se leen desde la app: el navegador del ERP tiene la sesión del
-- taller, es un navegador de verdad y sale por la red del taller.
--
-- Cómo viaja: mientras contesta, el gateway le pide a la app la lectura
-- (evento `client_tool` con un id), la app lee en un navegador sin ventana y
-- anota aquí lo que vio con ese id, y el gateway lo recoge con
-- `assistant_supplier_browser_readings_v1`. La clave del portal nunca pasa
-- por esta base ni por el modelo: se usa en la app, igual que en el
-- navegador visible.
--
-- Qué cambia:
--   * cada lectura dice quién la hizo (`read_by`), cómo leyó el navegador
--     (`browser_method`) y qué pedido contesta (`request_id`);
--   * cada proveedor guarda aparte la salud de su lectura por navegador;
--   * una lectura buena del navegador deja al proveedor como «se lee por el
--     navegador», para no volver a golpear su tienda desde el servidor;
--   * PrestaShop entra como conexión pública (`prestashop_search`);
--   * una falla se reutiliza 2 minutos y no 15: quien inicia sesión en el
--     portal y vuelve a preguntar no recibe la falla vieja.

begin;

alter table public.supplier_store_sources
  drop constraint supplier_store_sources_method_check,
  add constraint supplier_store_sources_method_check check (method in (
    'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
    'prestashop_search', 'erp_browser', 'none'
  )),
  add column if not exists browser_method text check (
    browser_method is null or browser_method in (
      'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
      'prestashop_search', 'portal_table', 'page_data', 'page_table',
      'page_cards'
    )
  ),
  add column if not exists browser_last_ok_at timestamptz,
  add column if not exists browser_last_failure_at timestamptz,
  add column if not exists browser_last_failure_status text check (
    browser_last_failure_status is null or browser_last_failure_status in (
      'blocked', 'login_required', 'unreachable', 'unreadable'
    )
  ),
  add column if not exists browser_consecutive_failures integer not null default 0
    check (browser_consecutive_failures >= 0);

alter table public.supplier_store_readings
  drop constraint supplier_store_readings_method_check,
  add constraint supplier_store_readings_method_check check (method in (
    'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
    'prestashop_search', 'erp_browser', 'none'
  )),
  add column if not exists read_by text not null default 'server'
    check (read_by in ('server', 'erp_browser')),
  add column if not exists browser_method text check (
    browser_method is null or browser_method in (
      'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
      'prestashop_search', 'portal_table', 'page_data', 'page_table',
      'page_cards'
    )
  ),
  add column if not exists request_id uuid;

-- Lo que leyó el navegador siempre dice cómo, y sólo él lo dice.
alter table public.supplier_store_readings
  add constraint supplier_store_readings_browser_shape_check check (
    (read_by = 'erp_browser' and method = 'erp_browser'
      and ((status in ('ok', 'no_matches')) = (browser_method is not null)))
    or (read_by = 'server' and browser_method is null and request_id is null)
  );

create index if not exists supplier_store_readings_request_idx
  on public.supplier_store_readings (request_id)
  where request_id is not null;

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
      'lastFailureAt', source.last_failure_at,
      'consecutiveFailures', coalesce(source.consecutive_failures, 0),
      'browserMethod', source.browser_method,
      'browserLastOkAt', source.browser_last_ok_at,
      'browserLastStatus', source.browser_last_failure_status,
      'browserLastFailureAt', source.browser_last_failure_at,
      'browserConsecutiveFailures', coalesce(source.browser_consecutive_failures, 0),
      'recentReading', (
        select jsonb_build_object(
          'method', reading.method,
          'browserMethod', reading.browser_method,
          'readBy', reading.read_by,
          'status', reading.status,
          'offers', reading.offers,
          'checkedAt', reading.checked_at
        )
        from public.supplier_store_readings reading
        where reading.tenant_id = supplier.tenant_id
          and reading.supplier_id = supplier.id
          and reading.query_key = v_query_key
          -- Lo leído sirve 15 minutos. Lo que falló, 2: quien abre el portal
          -- para iniciar sesión y vuelve a preguntar no recibe la falla vieja.
          and reading.checked_at > clock_timestamp() - case
            when reading.status in ('ok', 'no_matches') then interval '15 minutes'
            else interval '2 minutes'
          end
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
          and known.method in (
            'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
            'prestashop_search'
          )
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

-- La firma cambia (quién leyó, cómo y para qué pedido), así que se reemplaza
-- entera: dos funciones con el mismo nombre dejarían a PostgREST sin saber
-- cuál llamar. El gateway publicado la llama por nombre de parámetro, y los
-- tres nuevos tienen valor por defecto.
drop function if exists public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid
);

create function public.assistant_record_supplier_store_reading_v1(
  p_supplier_id uuid,
  p_query text,
  p_method text,
  p_status text,
  p_offers jsonb,
  p_origin text,
  p_run_id uuid default null,
  p_read_by text default 'server',
  p_browser_method text default null,
  p_request_id uuid default null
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
    'woocommerce_store_api', 'shopify_storefront', 'vtex_catalog',
    'prestashop_search'
  );
  v_by_browser boolean := coalesce(p_read_by, 'server') = 'erp_browser';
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
  if coalesce(p_read_by, 'server') not in ('server', 'erp_browser') then
    raise exception 'supplier_store_reader_invalid' using errcode = '22023';
  end if;

  if v_by_browser then
    -- El navegador del ERP lee o dice por qué no pudo. «No tiene conexión
    -- pública» es una conclusión del servidor, no suya.
    if p_method <> 'erp_browser'
      or p_status = 'no_public_catalog'
      or (v_good and p_browser_method is null)
      or (not v_good and p_browser_method is not null)
    then
      raise exception 'supplier_store_browser_reading_invalid' using errcode = '22023';
    end if;

    insert into public.supplier_store_readings (
      tenant_id, supplier_id, query, query_key, method, status, offers,
      run_id, created_by, read_by, browser_method, request_id
    ) values (
      v_authority.tenant_id, p_supplier_id, btrim(p_query), v_query_key,
      'erp_browser', p_status, p_offers, p_run_id, v_authority.actor_user_id,
      'erp_browser', p_browser_method, p_request_id
    );

    insert into public.supplier_store_sources as source (
      tenant_id, supplier_id, method, origin, detected_at,
      browser_method, browser_last_ok_at, browser_last_failure_at,
      browser_last_failure_status, browser_consecutive_failures, updated_at
    ) values (
      v_authority.tenant_id, p_supplier_id,
      case when v_good then 'erp_browser' else 'none' end,
      lower(p_origin), clock_timestamp(),
      p_browser_method,
      case when v_good then clock_timestamp() end,
      case when v_good then null else clock_timestamp() end,
      case when v_good then null else p_status end,
      case when v_good then 0 else 1 end,
      clock_timestamp()
    )
    on conflict (tenant_id, supplier_id) do update set
      -- Si el navegador lo leyó, así se lee este proveedor: el servidor no
      -- vuelve a golpear su tienda mientras esa lectura se siga confirmando.
      -- Una falla del navegador no cambia cómo se lee: sólo se anota.
      method = case when v_good then 'erp_browser' else source.method end,
      detected_at = case when v_good then clock_timestamp() else source.detected_at end,
      browser_method = case when v_good then excluded.browser_method else source.browser_method end,
      browser_last_ok_at = case
        when v_good then clock_timestamp() else source.browser_last_ok_at
      end,
      browser_last_failure_at = case
        when v_good then source.browser_last_failure_at else clock_timestamp()
      end,
      browser_last_failure_status = case
        when v_good then source.browser_last_failure_status else p_status
      end,
      browser_consecutive_failures = case
        when v_good then 0 else source.browser_consecutive_failures + 1
      end,
      updated_at = clock_timestamp();

    return jsonb_build_object('recorded', true);
  end if;

  if p_browser_method is not null or p_request_id is not null then
    raise exception 'supplier_store_reader_invalid' using errcode = '22023';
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
    -- Cada confirmación de lo detectado renueva su fecha: es la que deja al
    -- portal una semana sin que lo vuelvan a golpear.
    detected_at = case
      when v_good or v_detected then clock_timestamp()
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

-- Lo que el navegador del ERP anotó para un pedido del gateway. Sólo ve lo
-- suyo quien hizo la pregunta: el pedido, su taller y su usuario.
create or replace function public.assistant_supplier_browser_readings_v1(
  p_request_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, extensions, pg_temp
set statement_timeout = '2000ms'
as $$
declare
  v_authority record;
  v_items jsonb;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if p_request_id is null then
    raise exception 'supplier_browser_request_invalid' using errcode = '22023';
  end if;

  select coalesce(jsonb_agg(item order by item ->> 'checkedAt'), '[]'::jsonb)
  into v_items
  from (
    select distinct on (reading.supplier_id) jsonb_build_object(
      'entityId', reading.supplier_id,
      'method', reading.method,
      'browserMethod', reading.browser_method,
      'status', reading.status,
      'offers', reading.offers,
      'checkedAt', reading.checked_at
    ) as item
    from public.supplier_store_readings reading
    where reading.request_id = p_request_id
      and reading.tenant_id = v_authority.tenant_id
      and reading.created_by = v_authority.actor_user_id
      and reading.read_by = 'erp_browser'
    order by reading.supplier_id, reading.checked_at desc
  ) latest;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id,
    'items', v_items
  );
end;
$$;

revoke all on function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid
) from public, anon;
grant execute on function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid
) to authenticated;
revoke all on function public.assistant_supplier_browser_readings_v1(uuid) from public, anon;
grant execute on function public.assistant_supplier_browser_readings_v1(uuid) to authenticated;

commit;
