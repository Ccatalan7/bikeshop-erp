-- El navegador del ERP descansa sólo por silencio (R-81, 2026-12-13).
--
-- La regla era «tres lecturas seguidas sin contestar y el navegador descansa
-- seis horas con ese proveedor». La cuenta sumaba cualquier lectura que no
-- fuera buena, también «pide iniciar sesión», y el descanso miraba sólo el
-- último estado. Con datos reales: el portal mayorista de un proveedor pidió
-- la sesión cuatro veces (contestó las cuatro), a la quinta la app ya entró
-- sola pero no supo leer la tabla, y esa única lectura ilegible lo dejó
-- descansando seis horas: la cuenta decía 5. El asistente contestó «no se
-- hizo una lectura nueva» justo cuando había algo nuevo que leer.
--
-- Qué cambia:
--   * sólo cuentan las lecturas en que el navegador no obtuvo respuesta
--     (`unreachable`, `unreadable`, `blocked`); una lectura buena o un
--     `login_required` vuelven la cuenta a cero;
--   * la cuenta guardada se rehace desde el historial de lecturas con la
--     misma regla.

begin;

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

-- La cuenta que ya estaba inflada se rehace con la regla nueva: las lecturas
-- del navegador sin respuesta posteriores a la última que sí contestó.
update public.supplier_store_sources source
set browser_consecutive_failures = (
  select count(*)::integer
  from public.supplier_store_readings reading
  where reading.tenant_id = source.tenant_id
    and reading.supplier_id = source.supplier_id
    and reading.read_by = 'erp_browser'
    and reading.status in ('unreachable', 'unreadable', 'blocked')
    and reading.checked_at > coalesce((
      select max(answered.checked_at)
      from public.supplier_store_readings answered
      where answered.tenant_id = source.tenant_id
        and answered.supplier_id = source.supplier_id
        and answered.read_by = 'erp_browser'
        and answered.status not in ('unreachable', 'unreadable', 'blocked')
    ), '-infinity'::timestamptz)
)
where source.browser_consecutive_failures > 0;

commit;
