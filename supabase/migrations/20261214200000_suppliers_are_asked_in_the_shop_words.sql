-- A los proveedores se les pregunta con las palabras del taller (2026-12-14,
-- R-89).
--
-- Probados los cinco proveedores con cuenta con diez repuestos comunes, el
-- asistente decía «no tiene» a lo que sí tienen: «cassette 11v» y «rotor 160»
-- en tres de ellos, que escriben «PIÑÓN CASSETTE 11 VEL.» y «DISCO 160mm»;
-- «cable freno» en el que dice «PIOLA FRENO»; «líquido frenos mineral» en el
-- que vende «ACEITE MINERAL». El buscador de la tienda ya sabía esos nombres
-- (`catalog_search_terms`, medido en los pedidos del taller); el de los
-- proveedores no lo miraba.
--
-- `supplier_query_other_names_v1` devuelve la misma pregunta con los otros
-- nombres de la pieza, los que de verdad se usan en el catálogo del taller y
-- escritos como ahí. Los usan el archivo del proveedor, la conexión pública de
-- su tienda y el lector de la app; este último también cuando lee para otro
-- equipo.

begin;

set local lock_timeout = '5s';

-- La raíz de una palabra: «cassettes» y «cassette», «motores» y «motor».
create function private.supplier_word_stem_v1(p_word text)
returns text
language sql
immutable
parallel safe
set search_path to 'pg_catalog', 'pg_temp'
as $function$
  select case
    when char_length(singular.word) >= 4 and singular.word ~ '[^aeiou0-9]e$'
      then left(singular.word, -1)
    else singular.word
  end
  from (
    select case
      when char_length(p_word) >= 4 and p_word ~ '[^s0-9]s$' then left(p_word, -1)
      else p_word
    end as word
  ) singular;
$function$;

create function private.supplier_query_other_names_v1(
  p_tenant_id uuid,
  p_query text
)
returns text[]
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tokens text[] := public.supplier_stock_query_tokens_internal_v1(p_query);
  v_asked text[];
  v_found record;
  v_before text[];
  v_after text[];
  v_name record;
  v_words text[];
  v_phrase text;
  v_names text[] := '{}'::text[];
begin
  if cardinality(v_tokens) = 0 then
    return v_names;
  end if;
  select array_agg(private.supplier_word_stem_v1(token) order by ordinal)
  into v_asked
  from unnest(v_tokens) with ordinality as asked(token, ordinal);

  -- La pieza que nombra la pregunta: el nombre más largo del vocabulario que
  -- esté entero en ella, y entre iguales el primero («freno» va después de
  -- «pastilla» en «pastilla freno»).
  select name.concept, name.words, place.at
  into v_found
  from (
    select distinct term.concept, parts.words
    from public.catalog_search_terms term
    cross join lateral unnest(term.terms || term.phrases) as said(name)
    cross join lateral (
      select array_agg(private.supplier_word_stem_v1(token) order by ordinal) as words
      from unnest(public.supplier_stock_query_tokens_internal_v1(said.name))
        with ordinality as part(token, ordinal)
    ) parts
    where (term.tenant_id is null or term.tenant_id = p_tenant_id)
      and term.kind = 'part'
      and parts.words is not null
  ) name
  cross join lateral generate_series(
    1, cardinality(v_asked) - cardinality(name.words) + 1
  ) as place(at)
  where v_asked[place.at : place.at + cardinality(name.words) - 1] = name.words
  order by cardinality(name.words) desc, place.at, name.concept
  limit 1;
  if not found then
    return v_names;
  end if;
  v_before := v_tokens[1 : v_found.at - 1];
  v_after := v_tokens[v_found.at + cardinality(v_found.words) : cardinality(v_tokens)];

  -- Los otros nombres de esa pieza, del más al menos usado en el catálogo del
  -- taller, escritos como se escriben ahí (con su eñe). Uno que casi no se usa
  -- al lado del que se preguntó sólo gasta tiempo.
  for v_name in
    with named as (
      select distinct parts.words
      from public.catalog_search_terms term
      cross join lateral unnest(term.terms || term.phrases) as said(name)
      cross join lateral (
        select array_agg(private.supplier_word_stem_v1(token) order by ordinal) as words
        from unnest(public.supplier_stock_query_tokens_internal_v1(said.name))
          with ordinality as part(token, ordinal)
      ) parts
      where (term.tenant_id is null or term.tenant_id = p_tenant_id)
        and term.concept = v_found.concept
        and parts.words is not null
    ),
    pattern as (
      select
        named.words,
        '\m' || replace(
          array_to_string(named.words, '(?:e|es|s)?(?: de| del)? '), 'n', '[nñ]'
        ) || '(?:e|es|s)?\M' as regex
      from named
    ),
    catalog as (
      select translate(lower(product.name), 'áéíóúü', 'aeiouu') as name
      from public.products product
      where product.tenant_id = p_tenant_id
        and coalesce(product.product_type, 'product') <> 'service'
    ),
    used as (
      select spelled.words, spelled.written, count(*) as times
      from (
        select pattern.words, substring(catalog.name from pattern.regex) as written
        from pattern
        join catalog on catalog.name ~ pattern.regex
      ) spelled
      group by spelled.words, spelled.written
    ),
    ranked as (
      select
        used.words,
        sum(used.times) as times,
        -- La forma más corta: en un buscador, «puño» también trae «PUÑOS».
        (array_agg(
          used.written order by char_length(used.written), used.times desc, used.written
        ))[1] as written
      from used
      group by used.words
    )
    select ranked.words, ranked.written, ranked.times
    from ranked
    where ranked.words <> v_found.words
      and ranked.times >= greatest(3, coalesce((
        select asked.times from ranked asked where asked.words = v_found.words
      ), 0) / 8.0)
    order by ranked.times desc, ranked.written
    limit 2
  loop
    -- Lo demás de la pregunta queda igual; una palabra que ya está en el
    -- nombre nuevo no se repite («líquido frenos mineral» → «aceite mineral»).
    v_words := regexp_split_to_array(v_name.written, ' +');
    select string_agg(word, ' ' order by ordinal)
    into v_phrase
    from (
      select word, row_number() over () as ordinal
      from unnest(v_before || v_words || v_after) as phrase(word)
    ) phrase
    where not (
      ordinal > cardinality(v_before) + cardinality(v_words)
      and private.supplier_word_stem_v1(public.unaccent(word)) = any(v_name.words)
    );
    if char_length(v_phrase) between 2 and 120 and not v_phrase = any(v_names) then
      v_names := v_names || v_phrase;
    end if;
  end loop;
  return v_names;
end;
$function$;

create function private.supplier_query_words_v1(p_query text)
returns text[]
language sql
immutable
parallel safe
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- «pastillas» y «pastilla» son la misma palabra; «11v» queda como está.
  select coalesce(
    array_agg(private.supplier_word_stem_v1(token) order by ordinal), '{}'::text[]
  )
  from unnest(public.supplier_stock_query_tokens_internal_v1(p_query))
    with ordinality as asked(token, ordinal);
$function$;

create function private.supplier_feed_stock_v1(
  p_tenant_id uuid,
  p_tokens text[],
  p_supplier_ids uuid[],
  p_limit integer
)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce(jsonb_agg(feed_item order by feed_item ->> 'supplierName'), '[]'::jsonb)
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
        ) filter (where found.position <= p_limit) as offers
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
            select 1 from unnest(p_tokens) token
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
    where feed.tenant_id = p_tenant_id
      and feed.enabled
      and (p_supplier_ids is null or feed.supplier_id = any(p_supplier_ids))
  ) feeds;
$function$;

revoke all on function private.supplier_word_stem_v1(text)
  from public, anon, authenticated;
revoke all on function private.supplier_query_other_names_v1(uuid, text)
  from public, anon, authenticated;
revoke all on function private.supplier_query_words_v1(text)
  from public, anon, authenticated;
revoke all on function private.supplier_feed_stock_v1(uuid, text[], uuid[], integer)
  from public, anon, authenticated;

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
  -- Cómo más se llama lo buscado, y los archivos que no lo trajeron.
  v_other_names text[];
  v_name text;
  v_silent uuid[];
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

  -- 1. Los archivos de proveedor. El que no trae lo buscado con ese nombre se
  -- mira con los otros que tiene la pieza: el archivo de un proveedor escribe
  -- «Piñón» y nunca «cassette».
  v_other_names := private.supplier_query_other_names_v1(v_authority.tenant_id, p_query);
  v_feed := private.supplier_feed_stock_v1(
    v_authority.tenant_id, private.supplier_query_words_v1(p_query), v_named, v_limit
  );
  foreach v_name in array v_other_names loop
    select array_agg((feed_item ->> 'entityId')::uuid)
    into v_silent
    from jsonb_array_elements(v_feed) feed_item
    where (feed_item ->> 'totalMatches')::integer = 0;
    exit when v_silent is null;
    v_feed := (
      select jsonb_agg(
        coalesce(
          found.item || jsonb_build_object('searchedAs', v_name),
          kept.item
        )
        order by kept.ordinal
      )
      from jsonb_array_elements(v_feed) with ordinality as kept(item, ordinal)
      left join jsonb_array_elements(
        private.supplier_feed_stock_v1(
          v_authority.tenant_id, private.supplier_query_words_v1(v_name), v_silent, v_limit
        )
      ) as found(item)
        on found.item ->> 'entityId' = kept.item ->> 'entityId'
        and (found.item ->> 'totalMatches')::integer > 0
    );
  end loop;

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
  ) || jsonb_build_object('otherNames', to_jsonb(v_other_names));
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_supplier_read_request_v1(p_request_id uuid DEFAULT NULL::uuid, p_claim boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
 SET statement_timeout TO '3000ms'
AS $function$
declare
  v_authority record;
  v_id uuid := p_request_id;
  v_request jsonb;
begin
  select authority.tenant_id, authority.actor_user_id
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;

  if v_id is null then
    if coalesce(p_claim, false) then
      raise exception 'supplier_read_request_invalid' using errcode = '22023';
    end if;
    select request.id into v_id
    from public.supplier_store_read_requests request
    where request.tenant_id = v_authority.tenant_id
      and request.claimed_at is null
      and request.claim_until > clock_timestamp()
    order by request.created_at
    limit 1;
  end if;

  if coalesce(p_claim, false) then
    update public.supplier_store_read_requests request
    set claimed_by = v_authority.actor_user_id, claimed_at = clock_timestamp()
    where request.id = v_id
      and request.tenant_id = v_authority.tenant_id
      and request.claimed_at is null
      and request.claim_until > clock_timestamp();
    if not found then
      return jsonb_build_object(
        'authorityTenantId', v_authority.tenant_id, 'request', null
      );
    end if;
  end if;

  select jsonb_build_object(
    'requestId', request.id,
    'supplierId', supplier.id,
    'supplierName', supplier.name,
    'website', nullif(btrim(supplier.website), ''),
    'browserMethod', source.browser_method,
    'query', request.query,
    'otherNames', to_jsonb(private.supplier_query_other_names_v1(
      request.tenant_id, request.query
    )),
    'hasAccount', account.has_account,
    'accountSignInMayBeTried', account.sign_in_may_be_tried
  )
  into v_request
  from public.supplier_store_read_requests request
  join public.suppliers supplier
    on supplier.tenant_id = request.tenant_id and supplier.id = request.supplier_id
  left join public.supplier_store_sources source
    on source.tenant_id = supplier.tenant_id and source.supplier_id = supplier.id
  cross join lateral public.supplier_account_state_internal_v1(
    supplier.tenant_id, supplier.id
  ) account
  where request.id = v_id
    and request.tenant_id = v_authority.tenant_id
    and (
      coalesce(p_claim, false)
      or (request.claimed_at is null and request.claim_until > clock_timestamp())
    );

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id, 'request', v_request
  );
end;
$function$;

commit;
