-- El precio dice de quién es: de la cuenta del taller o el público
-- (R-81, 2026-12-13).
--
-- El dueño preguntó por un proveedor donde el taller tiene cuenta mayorista
-- y el asistente le mostró los precios de la tienda, leídos sin la sesión,
-- sin decirlo: «esas respuestas no son los precios mayoristas porque no se
-- pudo logear… al agente debió haberme advertido eso». La lectura era
-- correcta y la respuesta engañaba: nada en el camino sabía que ese taller
-- tiene cuenta ahí ni con qué sesión se leyó.
--
-- Qué cambia:
--   * la puerta dice si el taller tiene cuenta con cada proveedor
--     (`hasAccount`: sólo eso; ni usuario, ni origen, ni secreto);
--   * cada lectura del navegador dice con qué sesión leyó
--     (`account_session`: `signed_in`, `signed_out`, `sign_in_failed`);
--   * el proveedor recuerda la última sesión y el último ingreso que falló,
--     para no probar la misma clave en cada pregunta: se reintenta a las 6
--     horas o cuando la clave de la ficha cambió;
--   * lo leído sin la sesión se reutiliza 2 minutos y no 15: quien inicia
--     sesión y vuelve a preguntar quiere los precios de su cuenta.

begin;

alter table public.supplier_store_readings
  add column if not exists account_session text check (
    account_session is null
    or account_session in ('signed_in', 'signed_out', 'sign_in_failed')
  );

-- Con qué sesión se leyó sólo lo dice quien leyó desde la app.
alter table public.supplier_store_readings
  add constraint supplier_store_readings_account_session_reader_check check (
    account_session is null or read_by = 'erp_browser'
  );

alter table public.supplier_store_sources
  add column if not exists account_session text check (
    account_session is null
    or account_session in ('signed_in', 'signed_out', 'sign_in_failed')
  ),
  add column if not exists account_session_at timestamptz,
  add column if not exists account_sign_in_failed_at timestamptz;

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
      -- La cuenta del taller con este proveedor: si existe, con qué sesión se
      -- leyó la última vez y si vale la pena intentar el ingreso otra vez.
      'hasAccount', account.has_account,
      'accountSession', source.account_session,
      'accountSessionAt', source.account_session_at,
      'accountSignInFailedAt', source.account_sign_in_failed_at,
      'accountSignInMayBeTried', account.has_account and not coalesce(
        source.account_sign_in_failed_at > clock_timestamp() - interval '6 hours'
        and account.changed_at <= source.account_sign_in_failed_at,
        false
      ),
      'recentReading', (
        select jsonb_build_object(
          'method', reading.method,
          'browserMethod', reading.browser_method,
          'readBy', reading.read_by,
          'accountSession', reading.account_session,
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
          -- Lo leído sin la sesión de la cuenta también dura 2: son precios
          -- públicos, y quien inicia sesión quiere los de su cuenta.
          and reading.checked_at > clock_timestamp() - case
            when reading.status in ('ok', 'no_matches')
              and coalesce(reading.account_session, 'signed_in') = 'signed_in'
              then interval '15 minutes'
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
    -- Sólo si hay una cuenta y cuándo cambió su clave: ni el usuario, ni el
    -- origen, ni el secreto salen de su frontera.
    cross join lateral (
      select
        count(*) > 0 as has_account,
        max(credential.updated_at) as changed_at
      from public.supplier_credentials credential
      where credential.tenant_id = supplier.tenant_id
        and credential.supplier_id = supplier.id
        and credential.credential_kind = 'portal_password'
    ) account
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

-- La firma gana un parámetro (con qué sesión se leyó), así que se reemplaza
-- entera: dos funciones con el mismo nombre dejarían a PostgREST sin saber
-- cuál llamar. El gateway y la app publicados la llaman por nombre de
-- parámetro, y el nuevo tiene valor por defecto.
drop function if exists public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid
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
  p_request_id uuid default null,
  p_account_session text default null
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
  -- Con qué sesión se leyó sólo lo sabe quien leyó desde la app: el servidor
  -- nunca tiene la sesión de la cuenta del taller.
  if p_account_session is not null and (
    not v_by_browser
    or p_account_session not in ('signed_in', 'signed_out', 'sign_in_failed')
  ) then
    raise exception 'supplier_store_account_session_invalid' using errcode = '22023';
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
      run_id, created_by, read_by, browser_method, request_id, account_session
    ) values (
      v_authority.tenant_id, p_supplier_id, btrim(p_query), v_query_key,
      'erp_browser', p_status, p_offers, p_run_id, v_authority.actor_user_id,
      'erp_browser', p_browser_method, p_request_id, p_account_session
    );

    insert into public.supplier_store_sources as source (
      tenant_id, supplier_id, method, origin, detected_at,
      browser_method, browser_last_ok_at, browser_last_failure_at,
      browser_last_failure_status, browser_consecutive_failures,
      account_session, account_session_at, account_sign_in_failed_at, updated_at
    ) values (
      v_authority.tenant_id, p_supplier_id,
      case when v_good then 'erp_browser' else 'none' end,
      lower(p_origin), clock_timestamp(),
      p_browser_method,
      case when v_good then clock_timestamp() end,
      case when v_good then null else clock_timestamp() end,
      case when v_good then null else p_status end,
      case when v_good then 0 else 1 end,
      p_account_session,
      case when p_account_session is not null then clock_timestamp() end,
      case when p_account_session = 'sign_in_failed' then clock_timestamp() end,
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
      -- Una lectura que no dice con qué sesión leyó (una app anterior) no
      -- borra lo último que se supo.
      account_session = coalesce(excluded.account_session, source.account_session),
      account_session_at = case
        when excluded.account_session is not null then clock_timestamp()
        else source.account_session_at
      end,
      -- Un ingreso que falló se recuerda hasta que uno resulte: es lo que
      -- evita probar la misma clave en cada pregunta.
      account_sign_in_failed_at = case
        when excluded.account_session = 'sign_in_failed' then clock_timestamp()
        when excluded.account_session = 'signed_in' then null
        else source.account_sign_in_failed_at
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

-- Lo que el navegador del ERP anotó para un pedido, ahora con la sesión.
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
      'accountSession', reading.account_session,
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
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid, text
) from public, anon;
grant execute on function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid, text
) to authenticated;

commit;
