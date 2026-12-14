-- Un proveedor con el sitio caído no descansa seis horas (2026-12-14, R-81).
--
-- Tres lecturas seguidas que el navegador no pudo hacer descansan seis horas:
-- abrir la misma página para no entenderla otra vez gasta el tiempo de la
-- respuesta. La cuenta sumaba también «no contestó». Ese día un proveedor tuvo
-- el sitio caído a mediodía: tres «no contestó» y un «no se pudo leer» lo
-- dejaron descansando hasta la noche, y el asistente habría seguido diciendo
-- «no se pudo leer» con el sitio ya de vuelta. Ahora cuenta sólo lo que no
-- cambia solo (una página que no se entiende, una protección); un sitio caído
-- se vuelve a mirar en la pregunta siguiente, y cuesta dos segundos.

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.assistant_record_supplier_store_reading_v1(p_supplier_id uuid, p_query text, p_method text, p_status text, p_offers jsonb, p_origin text, p_run_id uuid DEFAULT NULL::uuid, p_read_by text DEFAULT 'server'::text, p_browser_method text DEFAULT NULL::text, p_request_id uuid DEFAULT NULL::uuid, p_account_session text DEFAULT NULL::text, p_reader_version text DEFAULT NULL::text)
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
  -- Lo que hace descansar al navegador es lo que no cambia solo: una página
  -- que no se entiende o una protección. Un sitio caído o que no abre desde un
  -- equipo vuelve en cualquier momento, y saberlo cuesta segundos.
  v_browser_stuck boolean := p_status in ('unreadable', 'blocked');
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
      case when v_browser_stuck then 1 else 0 end,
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
      -- Seguidas quiere decir seguidas: cualquier otra cosa en el medio corta
      -- la cuenta.
      browser_consecutive_failures = case
        when v_browser_stuck then source.browser_consecutive_failures + 1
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

-- Las cuentas ya sumadas con la regla anterior, contadas de nuevo.
update public.supplier_store_sources source
set browser_consecutive_failures = (
  select count(*)::integer
  from public.supplier_store_readings reading
  where reading.tenant_id = source.tenant_id
    and reading.supplier_id = source.supplier_id
    and reading.read_by = 'erp_browser'
    and reading.status in ('unreadable', 'blocked')
    and reading.checked_at > coalesce((
      select max(other.checked_at)
      from public.supplier_store_readings other
      where other.tenant_id = source.tenant_id
        and other.supplier_id = source.supplier_id
        and other.read_by = 'erp_browser'
        and other.status not in ('unreadable', 'blocked')
    ), '-infinity'::timestamptz)
)
where source.browser_consecutive_failures > 0;

notify pgrst, 'reload schema';

commit;
