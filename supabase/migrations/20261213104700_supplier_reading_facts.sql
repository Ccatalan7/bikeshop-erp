-- Lo medido de cada proveedor, para leerlo bien (R-81, 2026-12-13).
--
-- El dueño pidió que todos los proveedores de repuestos y accesorios, y todos
-- a los que alguna vez se les compró y tienen portal, queden con la
-- verificación automática. Se probó cada uno desde la app, por dentro y con
-- la clave guardada cuando hay cuenta. Lo que salió y no es código, sino un
-- dato del proveedor, va acá:
--
--   * Andes Industrial (Shimano): sin sesión su sitio no muestra ningún
--     producto; con la del taller, el catálogo con precios NETOS (piñón FW-71
--     y FW-734: $4.990 en el portal y $4.990 netos pagados). Su buscador es
--     una ruta (`/products/buscar/<frase>`) que el lector no descubre solo, y
--     su sesión vive en el almacenamiento local de la página (`token`), sin
--     ningún enlace para salir en la portada: por eso el lector no la
--     reconocía y la intentaba abrir en «Mi cuenta». Va su sonda, apagada
--     para las revisiones por código de agosto y leída por el asistente.
--   * Derman: vende al detalle en derman.cl (el sitio de su ficha) y al
--     taller en dermanalmayor.cl, donde está la cuenta: precios netos (corta
--     cadena 62M1: $27.686 en el portal y en la factura). El asistente leía
--     derman.cl, donde la clave guardada no sirve, y entregaba el precio al
--     detalle.
--   * TeknoBike (Maxxis, Eclipse) y RaceLub no venden en línea: la tienda Wix
--     de TeknoBike tiene doce productos de muestra («Soy un producto») y
--     RaceLub es una página para cotizar, «sólo para negocios y talleres».
--     AliExpress es un mercado de miles de vendedores. Hasta hoy el
--     asistente decía de ellos «no contestó» o «no se pudo leer», que es
--     falso.
--
-- Qué cambia:
--   * `supplier_portal_probes.store_reading`: en qué sitio se midió (`site`),
--     cómo dice ese sitio que hay sesión (`session.local_storage_key`) y cómo
--     viene el precio con la cuenta (`account_price_basis`);
--   * `assistant_supplier_stock_v1` dice el sitio de la cuenta del taller
--     (`accountSite`, sólo el sitio): con la cuenta se lee ahí;
--   * `supplier_store_sources.catalog_note`: `quote_only` o `marketplace`,
--     con su fecha. Sólo una lectura con precios publicados borra «se
--     cotiza»; cualquier otra lectura confirma la nota y renueva su fecha.

begin;

alter table public.supplier_portal_probes
  add column if not exists store_reading jsonb;

alter table public.supplier_portal_probes
  drop constraint if exists supplier_portal_probes_store_reading_check;
alter table public.supplier_portal_probes
  add constraint supplier_portal_probes_store_reading_check check (
    store_reading is null or (
      jsonb_typeof(store_reading) = 'object'
      and octet_length(store_reading::text) <= 2048
      and (store_reading - array['site', 'session', 'account_price_basis']) = '{}'::jsonb
      and (
        not store_reading ? 'site'
        or coalesce(store_reading ->> 'site', '')
          ~ '^https://[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'
      )
      and (
        not store_reading ? 'account_price_basis'
        or store_reading ->> 'account_price_basis' in ('net', 'gross')
      )
      and (
        not store_reading ? 'session'
        or (
          jsonb_typeof(store_reading -> 'session') = 'object'
          and ((store_reading -> 'session') - 'local_storage_key') = '{}'::jsonb
          and coalesce(store_reading #>> '{session,local_storage_key}', '')
            ~ '^[A-Za-z0-9_.:-]{1,80}$'
        )
      )
    )
  );

alter table public.supplier_store_sources
  add column if not exists catalog_note text,
  add column if not exists catalog_note_at timestamptz;

alter table public.supplier_store_sources
  drop constraint if exists supplier_store_sources_catalog_note_check;
alter table public.supplier_store_sources
  add constraint supplier_store_sources_catalog_note_check check (
    (catalog_note is null and catalog_note_at is null)
    or (catalog_note in ('quote_only', 'marketplace') and catalog_note_at is not null)
  );

create or replace function public.assistant_record_supplier_store_reading_v1(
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
  -- Lo que hace descansar al navegador es el silencio: no contestó, no se
  -- pudo leer o lo frenó una protección. Un portal que contesta pidiendo
  -- iniciar sesión contestó.
  v_browser_silent boolean := p_status in ('unreachable', 'unreadable', 'blocked');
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
$$;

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
      -- Dónde está esa cuenta, sólo el sitio: ahí están los precios del taller.
      'accountSite', account.site,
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
    -- Si hay una cuenta, cuándo cambió su clave y en qué sitio está (sólo el
    -- sitio): ni el usuario ni el secreto salen de su frontera.
    cross join lateral (
      select
        count(*) > 0 as has_account,
        max(credential.updated_at) as changed_at,
        -- La base sólo guarda un origen HTTPS canónico (`https://sitio`).
        (array_agg(credential.origin_url order by credential.updated_at desc)
          filter (where credential.origin_url is not null))[1] as site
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

-- Andes Industrial: su buscador, su ingreso, cómo dice que hay sesión y cómo
-- viene el precio con la cuenta. Se identifica por su sitio y por la cuenta
-- del taller, no por el nombre: lo medido es del sitio.
insert into public.supplier_portal_probes (
  tenant_id, supplier_id, search_url_template, session_login_url,
  store_reading, notes, is_enabled
)
select supplier.tenant_id,
  supplier.id,
  'https://www.andesindustrial.cl/products/buscar/{code}',
  'https://www.andesindustrial.cl/loginpage/login_page',
  jsonb_build_object(
    'site', 'https://www.andesindustrial.cl',
    'session', jsonb_build_object('local_storage_key', 'token'),
    'account_price_basis', 'net'
  ),
  'Medido el 2026-12-13 con la cuenta del taller: sin sesión el sitio no '
    || 'muestra productos; con ella, precios netos (SKU 18768 y 18769 a $4.990, '
    || 'lo mismo pagado). Buscador por ruta /products/buscar/<frase>. La sesión '
    || 'vive en el almacenamiento local de la página (token). Apagada para las '
    || 'revisiones por código: la usa el asistente.',
  false
from public.suppliers supplier
where lower(coalesce(supplier.website, '')) like '%andesindustrial.cl%'
  and exists (
    select 1 from public.supplier_credentials credential
    where credential.tenant_id = supplier.tenant_id
      and credential.supplier_id = supplier.id
      and credential.credential_kind = 'portal_password'
      and credential.origin_url like 'https://www.andesindustrial.cl%'
  )
on conflict (tenant_id, supplier_id) do update
set search_url_template = excluded.search_url_template,
    session_login_url = excluded.session_login_url,
    store_reading = excluded.store_reading,
    notes = excluded.notes,
    updated_at = now();

-- Derman: su sonda es la de derman.cl (al detalle, para las revisiones por
-- código); lo medido con la cuenta es de dermanalmayor.cl, y lo dice.
update public.supplier_portal_probes probe
set store_reading = jsonb_build_object(
      'site', 'https://dermanalmayor.cl',
      'account_price_basis', 'net'
    ),
    updated_at = now()
from public.suppliers supplier
where supplier.id = probe.supplier_id
  and supplier.tenant_id = probe.tenant_id
  and exists (
    select 1 from public.supplier_credentials credential
    where credential.tenant_id = supplier.tenant_id
      and credential.supplier_id = supplier.id
      and credential.credential_kind = 'portal_password'
      and credential.origin_url like 'https://dermanalmayor.cl%'
  );

-- Los que no venden en línea, y el mercado.
insert into public.supplier_store_sources as source (
  tenant_id, supplier_id, method, origin, detected_at,
  catalog_note, catalog_note_at, updated_at
)
select supplier.tenant_id, supplier.id, 'none', noted.origin, clock_timestamp(),
  noted.note, clock_timestamp(), clock_timestamp()
from (values
  ('teknobike.cl', 'https://www.teknobike.cl', 'quote_only'),
  ('racelub.cl', 'https://racelub.cl', 'quote_only'),
  ('aliexpress.com', 'https://www.aliexpress.com', 'marketplace')
) noted(domain, origin, note)
join public.suppliers supplier
  on lower(coalesce(supplier.website, '')) like '%' || noted.domain || '%'
on conflict (tenant_id, supplier_id) do update
set catalog_note = excluded.catalog_note,
    catalog_note_at = excluded.catalog_note_at,
    updated_at = excluded.updated_at;

commit;
