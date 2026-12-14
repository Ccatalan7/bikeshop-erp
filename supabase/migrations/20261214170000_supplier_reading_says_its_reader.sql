-- Una lectura dice qué versión del lector la hizo, y si el sitio está caído
-- (2026-12-14, R-81).
--
-- Preguntado por cámaras 29 en todos los proveedores, el asistente contestó
-- que el proveedor al que más cámaras le compra el taller «no tiene». Sí
-- tiene: su buscador sólo calza la frase tal cual, la app nueva lo sabe y
-- mira la lista completa, pero la lectura la hizo el computador del taller,
-- que todavía corría la versión anterior. Un «no tiene» vale según quién lo
-- leyó, y la lectura no lo decía. Ahora viaja `reader_version`; sin ella, o
-- con una que no sabe comprobarlo, el servidor dice que falta comprobarlo y
-- la lectura no se reutiliza 15 minutos.
--
-- Y otro proveedor tenía su tienda caída (error 503 para todos). Se anotaba
-- `unreachable`, igual que un sitio que no abre desde fuera de Chile, y se
-- gastaba el turno del otro computador en llegar a lo mismo. `site_down` es lo
-- que el sitio mismo contestó: un error suyo o una mantención.

begin;

set local lock_timeout = '5s';

alter table public.supplier_store_readings
  add column reader_version text,
  add constraint supplier_store_readings_reader_version_check check (
    reader_version is null
    or (
      read_by = 'erp_browser'
      and reader_version ~ '^[0-9]{1,3}(\.[0-9]{1,3}){2}$'
    )
  ),
  drop constraint supplier_store_readings_status_check,
  add constraint supplier_store_readings_status_check check (status = any (array[
    'ok', 'no_matches', 'blocked', 'login_required', 'unreachable',
    'unreadable', 'no_public_catalog', 'site_down'
  ]));

comment on column public.supplier_store_readings.reader_version is
  'Versión del lector de tiendas de la app que leyó; null si la app es '
  'anterior al 2026-12-14 o si leyó el servidor.';

alter table public.supplier_store_sources
  drop constraint supplier_store_sources_browser_last_failure_status_check,
  add constraint supplier_store_sources_browser_last_failure_status_check check (
    browser_last_failure_status is null
    or browser_last_failure_status = any (array[
      'blocked', 'login_required', 'unreachable', 'unreadable', 'site_down'
    ])
  );

-- Con un parámetro más es otra función: la anterior se va en la misma
-- transacción para que la llamada de una app instalada calce con una sola.
drop function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid, text
);

CREATE FUNCTION public.assistant_record_supplier_store_reading_v1(p_supplier_id uuid, p_query text, p_method text, p_status text, p_offers jsonb, p_origin text, p_run_id uuid DEFAULT NULL::uuid, p_read_by text DEFAULT 'server'::text, p_browser_method text DEFAULT NULL::text, p_request_id uuid DEFAULT NULL::uuid, p_account_session text DEFAULT NULL::text, p_reader_version text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
 SET statement_timeout TO '4000ms'
AS $function$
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
  -- Lo que hace descansar al navegador es el silencio: no contestó, no se
  -- pudo leer o lo frenó una protección. Un portal que contesta pidiendo
  -- iniciar sesión contestó.
  v_browser_silent boolean := p_status in (
    'unreachable', 'unreadable', 'blocked', 'site_down'
  );
  -- Precios publicados: lo único que contradice «se cotiza».
  v_priced boolean;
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
  v_priced := p_status = 'ok' and exists (
    select 1 from jsonb_array_elements(p_offers) offer
    where jsonb_typeof(offer -> 'price') = 'number'
  );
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
  -- Qué versión del lector leyó también lo sabe sólo la app.
  if p_reader_version is not null and (
    not v_by_browser
    or p_reader_version !~ '^[0-9]{1,3}(\.[0-9]{1,3}){2}$'
  ) then
    raise exception 'supplier_store_reader_version_invalid' using errcode = '22023';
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
      run_id, created_by, read_by, browser_method, request_id, account_session,
      reader_version
    ) values (
      v_authority.tenant_id, p_supplier_id, btrim(p_query), v_query_key,
      'erp_browser', p_status, p_offers, p_run_id, v_authority.actor_user_id,
      'erp_browser', p_browser_method, p_request_id, p_account_session,
      p_reader_version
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
      case when v_browser_silent then 1 else 0 end,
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
      -- Seguidas quiere decir seguidas: una lectura buena o un «pide iniciar
      -- sesión» en el medio corta la cuenta.
      browser_consecutive_failures = case
        when v_browser_silent then source.browser_consecutive_failures + 1
        else 0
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
      -- Lo medido del proveedor: sólo precios publicados contradicen «se
      -- cotiza», y un mercado sigue siéndolo aunque se deje leer. Cualquier
      -- otra lectura confirma la nota y la renueva.
      catalog_note = case
        when source.catalog_note = 'quote_only' and v_priced then null
        else source.catalog_note
      end,
      catalog_note_at = case
        when source.catalog_note is null then null
        when source.catalog_note = 'quote_only' and v_priced then null
        else clock_timestamp()
      end,
      updated_at = clock_timestamp();

    return jsonb_build_object('recorded', true);
  end if;

  -- «Su sitio contestó con un error» lo dice el navegador, que abrió la
  -- portada; al servidor un sitio así sólo no le contestó.
  if p_browser_method is not null or p_request_id is not null or p_status = 'site_down' then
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
    catalog_note = case
      when source.catalog_note = 'quote_only' and v_priced then null
      else source.catalog_note
    end,
    catalog_note_at = case
      when source.catalog_note is null then null
      when source.catalog_note = 'quote_only' and v_priced then null
      else clock_timestamp()
    end,
    updated_at = clock_timestamp();

  return jsonb_build_object('recorded', true);
end;
$function$;

comment on function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid, text, text
) is
  'Anota lo que se leyó de la tienda de un proveedor: quién leyó, con qué '
  'sesión, con qué versión del lector y qué vio.';

revoke all on function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid, text, text
) from public, anon;
grant execute on function public.assistant_record_supplier_store_reading_v1(
  uuid, text, text, text, jsonb, text, uuid, text, text, uuid, text, text
) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.assistant_supplier_browser_readings_v1(p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
 SET statement_timeout TO '2000ms'
AS $function$
declare
  v_authority record;
  v_request public.supplier_store_read_requests%rowtype;
  v_elsewhere boolean;
  v_items jsonb;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if p_request_id is null then
    raise exception 'supplier_browser_request_invalid' using errcode = '22023';
  end if;

  select * into v_request
  from public.supplier_store_read_requests request
  where request.id = p_request_id
    and request.tenant_id = v_authority.tenant_id
    and request.requested_by = v_authority.actor_user_id;
  v_elsewhere := found;

  select coalesce(jsonb_agg(item order by item ->> 'checkedAt'), '[]'::jsonb)
  into v_items
  from (
    select distinct on (reading.supplier_id) jsonb_build_object(
      'entityId', reading.supplier_id,
      'method', reading.method,
      'browserMethod', reading.browser_method,
      'status', reading.status,
      'accountSession', reading.account_session,
      'readerVersion', reading.reader_version,
      'offers', reading.offers,
      'checkedAt', reading.checked_at
    ) as item
    from public.supplier_store_readings reading
    where reading.request_id = p_request_id
      and reading.tenant_id = v_authority.tenant_id
      and reading.read_by = 'erp_browser'
      and case
        when v_elsewhere then reading.created_by = v_request.claimed_by
          and reading.supplier_id = v_request.supplier_id
        else reading.created_by = v_authority.actor_user_id
      end
    order by reading.supplier_id, reading.checked_at desc
  ) latest;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id,
    'items', v_items
  ) || case
    when v_elsewhere then jsonb_build_object('claimed', v_request.claimed_at is not null)
    else '{}'::jsonb
  end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_supplier_stock_v1(p_query text, p_supplier_names text[] DEFAULT NULL::text[], p_limit integer DEFAULT 8)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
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
          'readerVersion', reading.reader_version,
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
          -- públicos, y quien inicia sesión quiere los de su cuenta. Y un «no
          -- tiene» de una app que no dice su versión no está comprobado.
          and reading.checked_at > clock_timestamp() - case
            when reading.status in ('ok', 'no_matches')
              and coalesce(reading.account_session, 'signed_in') = 'signed_in'
              and not (
                reading.status = 'no_matches'
                and reading.read_by = 'erp_browser'
                and reading.reader_version is null
              )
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
      -- también se lee: un archivo puede no tener las cámaras 29 que la
      -- tienda, con la cuenta, sí muestra (2026-12-13).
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
$function$;

notify pgrst, 'reload schema';

commit;
