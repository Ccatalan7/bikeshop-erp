-- El archivo de un proveedor no es todo su catálogo (2026-12-13).
--
-- El dueño, con la tienda de MKR abierta en el ERP: «sí tiene cámaras 29,
-- weón, no sé qué mierda la respuesta que me dio el chat». El asistente dijo
-- que en MKR sólo había cámaras de aire de amortiguador. Dos causas, medidas:
--
--   * El archivo que entrega MKR (10.856 productos) no trae ninguna cámara de
--     rueda; su tienda, con la cuenta del taller, sí (Vuelta y Veloce 29). Y
--     un proveedor con archivo nunca se leía por su tienda: «el archivo
--     manda».
--   * La búsqueda en el archivo contaba «29» dentro de cualquier texto: el
--     código SRM00290 de un pistón RockShox calzaba con «cámara 29».
--
-- Ahora un número de la búsqueda calza sólo como número entero en el texto
-- (`supplier_stock_token_in_internal_v1`: «29» no está en «SRM00290» ni en
-- «290»; «2.1» sí está en «2.10»), y si el archivo no trae lo buscado, la
-- tienda del proveedor entra con los demás.

begin;

create or replace function public.supplier_stock_token_in_internal_v1(
  p_token text,
  p_text text
)
returns boolean
language sql
immutable
parallel safe
as $$
  select case
    when p_token ~ '[0-9]' then p_text ~ (
      case when p_token ~ '^[0-9]' then '(^|[^0-9])' else '' end
      || regexp_replace(p_token, '([^a-z0-9])', '\\\1', 'g')
      || case
        when p_token ~ '[0-9]$' then
          case when position('.' in p_token) > 0 then '0*' else '' end
          || '([^0-9]|$)'
        else ''
      end
    )
    else position(p_token in p_text) > 0
  end
$$;

revoke all on function public.supplier_stock_token_in_internal_v1(text, text)
  from public, anon, authenticated;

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
  -- El recibo admite 10 respuestas: las tiendas usan lo que dejan los
  -- archivos.
  v_store_limit integer;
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
            where not public.supplier_stock_token_in_internal_v1(
              token,
              lower(public.unaccent(
                item.name || ' ' || item.brand || ' ' || item.supplier_sku || ' ' ||
                coalesce(item.product_code, '')
              ))
            )
          )
      ) found
    ) matches
    where feed.tenant_id = v_authority.tenant_id
      and feed.enabled
      and (v_named is null or feed.supplier_id = any(v_named))
  ) feeds;

  v_store_limit := greatest(10 - jsonb_array_length(v_feed), 0);

  -- 2. Las tiendas: los proveedores dichos; o, sin nombres, todos los
  -- proveedores donde el taller tiene cuenta y que nos venden productos (ahí
  -- están sus precios), quienes más nos han vendido eso y los que ya sabemos
  -- que tienen una conexión pública. Un proveedor con archivo no se lee
  -- también por su tienda: el archivo manda.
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
      -- Lo medido del proveedor: no publica precios en línea (se cotiza) o
      -- es un mercado de muchos vendedores.
      'catalogNote', source.catalog_note,
      'catalogNoteAt', source.catalog_note_at,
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
        -- Con cuenta y con productos comprados: CGE, el agua o el SII tienen
        -- cuenta guardada y no venden repuestos.
        select credential.supplier_id, 5
        from public.supplier_credentials credential
        where v_named is null
          and credential.tenant_id = v_authority.tenant_id
          and credential.credential_kind = 'portal_password'
          and exists (
            select 1
            from public.purchase_invoices invoice
            join public.purchase_invoice_lines line
              on line.tenant_id = invoice.tenant_id
             and line.purchase_invoice_id = invoice.id
            where invoice.tenant_id = credential.tenant_id
              and invoice.supplier_id = credential.supplier_id
              and line.product_id is not null
          )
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
    -- origen, ni el secreto salen de su frontera. El sitio de la cuenta lo
    -- busca la app, que es la que entra.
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
      -- El archivo manda cuando trae lo buscado. Si no lo trae, su tienda
      -- también se lee: el archivo de MKR no tiene sus cámaras 29 y su
      -- tienda, con la cuenta, sí (2026-12-13).
      and not exists (
        select 1
        from public.supplier_catalog_feeds feed
        where feed.tenant_id = supplier.tenant_id
          and feed.supplier_id = supplier.id
          and feed.enabled
          and exists (
            select 1 from jsonb_array_elements(v_feed) feed_item
            where feed_item ->> 'entityId' = feed.supplier_id::text
              and coalesce((feed_item ->> 'totalMatches')::integer, 0) > 0
          )
      )
    order by candidate.ordinal
    limit v_store_limit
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

commit;
