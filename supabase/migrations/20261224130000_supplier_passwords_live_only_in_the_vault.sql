-- Las claves de los portales de proveedores viven sólo en la bóveda.
--
-- Desde agosto cada clave se guardaba en la bóveda y además en `suppliers.portal_password`,
-- para que las versiones de la app de entonces siguieran andando. Ninguna la lee desde esa
-- fecha, pero guardar una clave la volvía a escribir ahí, y un disparador mantenía las dos
-- iguales: vaciar la columna a mano borraba también la de la bóveda.
--
-- Primero se comprueba, clave por clave, que la bóveda tiene la misma. Después se van el
-- disparador, las dos funciones que hicieron el traspaso y la columna. El usuario se queda:
-- con él se sabe qué proveedor tiene portal.
begin;

set local lock_timeout = '4s';

do $ready$
begin
  if exists (select from information_schema.columns
              where table_schema = 'public' and table_name = 'suppliers' and column_name = 'portal_password')
     and not public.supplier_credential_acl_cutover_ready_internal() then
    raise exception 'La bóveda no tiene todas las claves de proveedores: no se borra nada';
  end if;
end
$ready$;

drop trigger if exists trg_supplier_legacy_portal_credential_insert_sync on public.suppliers;
drop trigger if exists trg_supplier_legacy_portal_credential_sync on public.suppliers;
drop function if exists public.sync_legacy_supplier_portal_credential();
drop function if exists public.backfill_supplier_credentials_to_vault();
drop function if exists public.backfill_supplier_username_only_credentials();
drop function if exists public.supplier_credential_acl_cutover_ready_internal();

CREATE OR REPLACE FUNCTION public.upsert_supplier_credential_v2_secret_required_internal(p_tenant_id uuid, p_supplier_id uuid, p_credential_kind text, p_credential_key text, p_operation_id uuid, p_expected_updated_at timestamp with time zone, p_engagement_id uuid, p_origin_url text, p_label text, p_username text, p_secret text, p_clear_engagement boolean, p_clear_origin boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'vault', 'pg_temp'
AS $function$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_kind text := lower(btrim(coalesce(p_credential_kind, '')));
  v_key text := lower(btrim(coalesce(p_credential_key, 'default')));
  v_origin_input text := nullif(btrim(p_origin_url), '');
  v_origin_url text := public.canonical_https_origin(v_origin_input);
  v_credential public.supplier_credentials%rowtype;
  v_receipt public.supplier_credential_command_receipts%rowtype;
  v_secret_id uuid;
  v_secret_name text;
  v_action text;
  v_request_fingerprint text;
  v_applied jsonb;
  v_current jsonb;
  v_result jsonb;
begin
  if v_role <> 'service_role'
     and not public.can_manage_supplier_credentials(p_tenant_id) then
    raise exception 'Supplier credential authority required'
      using errcode = '42501';
  end if;

  if v_kind not in ('portal_password', 'api_token', 'other')
     or v_key !~ '^[a-z][a-z0-9_.-]*$'
     or p_operation_id is null
     or nullif(p_secret, '') is null
     or (v_origin_input is not null and v_origin_url is null)
     or (coalesce(p_clear_engagement, false)
       and p_engagement_id is not null)
     or (coalesce(p_clear_origin, false) and v_origin_input is not null) then
    raise exception 'Valid credential kind, key, operation id, HTTPS origin, and secret are required'
      using errcode = '22023';
  end if;

  v_request_fingerprint := encode(extensions.digest(
    jsonb_build_object(
      'supplier_id', p_supplier_id,
      'credential_kind', v_kind,
      'credential_key', v_key,
      'expected_updated_at', p_expected_updated_at,
      'engagement_id', p_engagement_id,
      'origin_url', v_origin_url,
      'label', nullif(btrim(p_label), ''),
      'username', nullif(btrim(p_username), ''),
      'secret_digest', encode(extensions.digest(p_secret, 'sha256'), 'hex'),
      'clear_engagement', coalesce(p_clear_engagement, false),
      'clear_origin', coalesce(p_clear_origin, false)
    )::text,
    'sha256'
  ), 'hex');

  -- Every credential writer, including receipt replay repair, owns the
  -- supplier shell before it can lock or read credential state.
  perform 1
    from public.suppliers supplier
    where supplier.tenant_id = p_tenant_id
      and supplier.id = p_supplier_id
    for update;

  if not found then
    raise exception 'Supplier not found in tenant' using errcode = 'P0002';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(
      'supplier_credential_operation:' || p_tenant_id::text || ':' ||
      p_operation_id::text,
      0
    )
  );

  select receipt.*
  into v_receipt
  from public.supplier_credential_command_receipts receipt
  where receipt.tenant_id = p_tenant_id
    and receipt.operation_id = p_operation_id;

  if found then
    if v_receipt.command_kind <> 'upsert'
       or v_receipt.request_fingerprint <> v_request_fingerprint then
      raise exception 'Supplier credential operation id was reused with different content'
        using errcode = '23505';
    end if;

    perform pg_advisory_xact_lock(hashtextextended(
      'supplier_credential:' || p_tenant_id::text || ':' ||
      p_supplier_id::text || ':' || v_kind || ':' || v_key,
      0
    ));

    select credential.*
    into v_credential
    from public.supplier_credentials credential
    where credential.tenant_id = p_tenant_id
      and credential.supplier_id = p_supplier_id
      and credential.credential_kind = v_kind
      and credential.credential_key = v_key
    for update;

    if found then
      v_current := jsonb_build_object(
        'tenant_id', v_credential.tenant_id,
        'supplier_id', v_credential.supplier_id,
        'credential_kind', v_credential.credential_kind,
        'credential_key', v_credential.credential_key,
        'engagement_id', v_credential.engagement_id,
        'origin_url', v_credential.origin_url,
        'label', v_credential.label,
        'username', v_credential.username,
        'updated_at', v_credential.updated_at
      );
    else
      v_current := null;
    end if;

    if v_kind = 'portal_password'
       and v_key = 'default'
       and v_credential.id is not null then
      if v_credential.vault_secret_id is not null then
        update public.suppliers supplier
        set portal_username = v_current->>'username',
            updated_at = clock_timestamp()
        where supplier.tenant_id = p_tenant_id
          and supplier.id = p_supplier_id
          and supplier.portal_username is distinct from v_current->>'username';
      end if;

      perform public.refresh_supplier_portal_origin_issue(
        p_tenant_id,
        p_supplier_id
      );
    end if;

    return v_receipt.result || jsonb_build_object(
      'idempotent_replay', true,
      'current_credential', to_jsonb(v_current)
    );
  end if;

  if p_engagement_id is not null and not exists (
    select 1 from public.supplier_engagements engagement
    where engagement.tenant_id = p_tenant_id
      and engagement.id = p_engagement_id
      and engagement.supplier_id = p_supplier_id
  ) then
    raise exception 'Credential engagement does not belong to supplier'
      using errcode = '23514';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(
      'supplier_credential:' || p_tenant_id::text || ':' ||
      p_supplier_id::text || ':' || v_kind || ':' || v_key,
      0
    )
  );

  select credential.*
  into v_credential
  from public.supplier_credentials credential
  where credential.tenant_id = p_tenant_id
    and credential.supplier_id = p_supplier_id
    and credential.credential_kind = v_kind
    and credential.credential_key = v_key
  for update;

  v_secret_name := 'supplier_' || v_kind || '_' ||
    p_supplier_id::text || case when v_key = 'default'
      then '' else '_' || v_key end;

  if found then
    if p_expected_updated_at is null then
      raise exception 'Expected credential updated_at is required for rotation'
        using errcode = '22023';
    end if;
    if v_credential.updated_at is distinct from p_expected_updated_at then
      raise exception 'Supplier credential changed concurrently'
        using errcode = '40001';
    end if;

    v_action := 'rotate';
    v_secret_id := v_credential.vault_secret_id;
    perform vault.update_secret(
      v_secret_id,
      p_secret,
      v_secret_name,
      'Supplier credential ' || v_kind || '/' || v_key || ' for ' ||
        p_supplier_id::text
    );

    update public.supplier_credentials credential
    set engagement_id = case
          when coalesce(p_clear_engagement, false) then null
          when p_engagement_id is not null then p_engagement_id
          else credential.engagement_id
        end,
        origin_url = case
          when coalesce(p_clear_origin, false) then null
          when v_origin_input is not null then v_origin_url
          else credential.origin_url
        end,
        label = nullif(btrim(p_label), ''),
        username = nullif(btrim(p_username), ''),
        updated_at = greatest(
          clock_timestamp(),
          credential.updated_at + interval '1 microsecond'
        )
    where credential.id = v_credential.id
    returning * into v_credential;
  else
    if p_expected_updated_at is not null then
      raise exception 'Supplier credential changed concurrently'
        using errcode = '40001';
    end if;

    v_action := 'create';
    select secret.id
    into v_secret_id
    from vault.secrets secret
    where secret.name = v_secret_name
    limit 1;

    if v_secret_id is null then
      v_secret_id := vault.create_secret(
        p_secret,
        v_secret_name,
        'Supplier credential ' || v_kind || '/' || v_key || ' for ' ||
          p_supplier_id::text
      );
    else
      perform vault.update_secret(
        v_secret_id,
        p_secret,
        v_secret_name,
        'Supplier credential ' || v_kind || '/' || v_key || ' for ' ||
          p_supplier_id::text
      );
    end if;

    insert into public.supplier_credentials (
      tenant_id,
      supplier_id,
      credential_kind,
      credential_key,
      engagement_id,
      origin_url,
      label,
      username,
      vault_secret_id
    ) values (
      p_tenant_id,
      p_supplier_id,
      v_kind,
      v_key,
      p_engagement_id,
      v_origin_url,
      nullif(btrim(p_label), ''),
      nullif(btrim(p_username), ''),
      v_secret_id
    ) returning * into v_credential;
  end if;

  insert into public.supplier_credential_access_events (
    tenant_id,
    supplier_id,
    credential_id,
    credential_kind,
    credential_key,
    action,
    actor_id,
    metadata
  ) values (
    p_tenant_id,
    p_supplier_id,
    v_credential.id,
    v_kind,
    v_key,
    v_action,
    case when v_role = 'service_role' then null else auth.uid() end,
    jsonb_build_object(
      'source', case when v_role = 'service_role'
        then 'service_role' else 'authorized_user' end
    )
  );

  if v_kind = 'portal_password' and v_key = 'default' then
    update public.suppliers supplier
    set portal_username = nullif(btrim(p_username), ''),
        updated_at = clock_timestamp()
    where supplier.tenant_id = p_tenant_id
      and supplier.id = p_supplier_id;
    perform public.refresh_supplier_portal_origin_issue(
      p_tenant_id,
      p_supplier_id
    );
  end if;

  v_applied := jsonb_build_object(
    'tenant_id', v_credential.tenant_id,
    'supplier_id', v_credential.supplier_id,
    'credential_kind', v_credential.credential_kind,
    'credential_key', v_credential.credential_key,
    'engagement_id', v_credential.engagement_id,
    'origin_url', v_credential.origin_url,
    'label', v_credential.label,
    'username', v_credential.username,
    'updated_at', v_credential.updated_at
  );

  v_result := jsonb_build_object(
    'operation_id', p_operation_id,
    'idempotent_replay', false,
    'action', v_action,
    'credential_stored', true,
    'tenant_id', v_credential.tenant_id,
    'supplier_id', v_credential.supplier_id,
    'credential_kind', v_credential.credential_kind,
    'credential_key', v_credential.credential_key,
    'engagement_id', v_credential.engagement_id,
    'origin_url', v_credential.origin_url,
    'label', v_credential.label,
    'username', v_credential.username,
    'updated_at', v_credential.updated_at,
    'applied_credential', v_applied,
    'current_credential', v_applied
  );

  insert into public.supplier_credential_command_receipts (
    tenant_id,
    operation_id,
    supplier_id,
    credential_kind,
    credential_key,
    command_kind,
    request_fingerprint,
    expected_updated_at,
    credential_id,
    result,
    actor_id
  ) values (
    p_tenant_id,
    p_operation_id,
    p_supplier_id,
    v_kind,
    v_key,
    'upsert',
    v_request_fingerprint,
    p_expected_updated_at,
    v_credential.id,
    v_result,
    case when v_role = 'service_role' then null else auth.uid() end
  );

  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.delete_supplier_credential_v2_without_secret_status_internal(p_tenant_id uuid, p_supplier_id uuid, p_credential_kind text, p_credential_key text, p_operation_id uuid, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'vault', 'pg_temp'
AS $function$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_kind text := lower(btrim(coalesce(p_credential_kind, '')));
  v_key text := lower(btrim(coalesce(p_credential_key, 'default')));
  v_credential public.supplier_credentials%rowtype;
  v_receipt public.supplier_credential_command_receipts%rowtype;
  v_request_fingerprint text;
  v_deleted_at timestamptz;
  v_tombstone jsonb;
  v_result jsonb;
  v_current jsonb;
begin
  if v_role <> 'service_role'
     and not public.can_manage_supplier_credentials(p_tenant_id) then
    raise exception 'Supplier credential authority required'
      using errcode = '42501';
  end if;

  if v_kind not in ('portal_password', 'api_token', 'other')
     or v_key !~ '^[a-z][a-z0-9_.-]*$'
     or p_operation_id is null then
    raise exception 'Valid credential kind, key, and operation id are required'
      using errcode = '22023';
  end if;

  v_request_fingerprint := encode(extensions.digest(
    jsonb_build_object(
      'supplier_id', p_supplier_id,
      'credential_kind', v_kind,
      'credential_key', v_key,
      'expected_updated_at', p_expected_updated_at
    )::text,
    'sha256'
  ), 'hex');

  -- Match legacy and upsert lock order even on durable receipt replay.
  perform 1
    from public.suppliers supplier
    where supplier.tenant_id = p_tenant_id
      and supplier.id = p_supplier_id
    for update;

  if not found then
    raise exception 'Supplier not found in tenant' using errcode = 'P0002';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(
      'supplier_credential_operation:' || p_tenant_id::text || ':' ||
      p_operation_id::text,
      0
    )
  );

  select receipt.*
  into v_receipt
  from public.supplier_credential_command_receipts receipt
  where receipt.tenant_id = p_tenant_id
    and receipt.operation_id = p_operation_id;

  if found then
    if v_receipt.command_kind <> 'delete'
       or v_receipt.request_fingerprint <> v_request_fingerprint then
      raise exception 'Supplier credential operation id was reused with different content'
        using errcode = '23505';
    end if;

    perform pg_advisory_xact_lock(hashtextextended(
      'supplier_credential:' || p_tenant_id::text || ':' ||
      p_supplier_id::text || ':' || v_kind || ':' || v_key,
      0
    ));

    select credential.*
    into v_credential
    from public.supplier_credentials credential
    where credential.tenant_id = p_tenant_id
      and credential.supplier_id = p_supplier_id
      and credential.credential_kind = v_kind
      and credential.credential_key = v_key
    for update;

    if found then
      v_current := jsonb_build_object(
        'tenant_id', v_credential.tenant_id,
        'supplier_id', v_credential.supplier_id,
        'credential_kind', v_credential.credential_kind,
        'credential_key', v_credential.credential_key,
        'engagement_id', v_credential.engagement_id,
        'origin_url', v_credential.origin_url,
        'label', v_credential.label,
        'username', v_credential.username,
        'updated_at', v_credential.updated_at
      );
    else
      v_current := null;
    end if;

    if v_kind = 'portal_password'
       and v_key = 'default'
       and v_credential.vault_secret_id is not null then
      update public.suppliers supplier
      set portal_username = v_current->>'username',
          updated_at = clock_timestamp()
      where supplier.tenant_id = p_tenant_id
        and supplier.id = p_supplier_id
        and supplier.portal_username is distinct from v_current->>'username';
    end if;

    if v_kind = 'portal_password' and v_key = 'default' then
      perform public.refresh_supplier_portal_origin_issue(
        p_tenant_id,
        p_supplier_id
      );
    end if;

    return v_receipt.result || jsonb_build_object(
      'idempotent_replay', true,
      'current_credential', to_jsonb(v_current)
    );
  end if;

  if p_expected_updated_at is null then
    raise exception 'Expected credential updated_at is required for delete'
      using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(
      'supplier_credential:' || p_tenant_id::text || ':' ||
      p_supplier_id::text || ':' || v_kind || ':' || v_key,
      0
    )
  );

  select credential.*
  into v_credential
  from public.supplier_credentials credential
  where credential.tenant_id = p_tenant_id
    and credential.supplier_id = p_supplier_id
    and credential.credential_kind = v_kind
    and credential.credential_key = v_key
  for update;

  if not found
     or v_credential.updated_at is distinct from p_expected_updated_at then
    raise exception 'Supplier credential changed concurrently or was deleted'
      using errcode = '40001';
  end if;

  delete from public.supplier_credentials credential
  where credential.id = v_credential.id;

  delete from vault.secrets secret
  where secret.id = v_credential.vault_secret_id;

  v_deleted_at := clock_timestamp();

  insert into public.supplier_credential_access_events (
    tenant_id, supplier_id, credential_id, credential_kind,
    credential_key, action, actor_id, metadata
  ) values (
    p_tenant_id, p_supplier_id, v_credential.id, v_kind,
    v_key, 'delete',
    case when v_role = 'service_role' then null else auth.uid() end,
    jsonb_build_object(
      'source', case when v_role = 'service_role'
        then 'service_role' else 'authorized_user' end
    )
  );

  if v_kind = 'portal_password' and v_key = 'default' then
    update public.suppliers supplier
    set portal_username = null,
        updated_at = clock_timestamp()
    where supplier.tenant_id = p_tenant_id
      and supplier.id = p_supplier_id;
    perform public.refresh_supplier_portal_origin_issue(
      p_tenant_id,
      p_supplier_id
    );
  end if;

  v_tombstone := jsonb_build_object(
    'credential_id', v_credential.id,
    'tenant_id', v_credential.tenant_id,
    'supplier_id', v_credential.supplier_id,
    'credential_kind', v_credential.credential_kind,
    'credential_key', v_credential.credential_key,
    'engagement_id', v_credential.engagement_id,
    'origin_url', v_credential.origin_url,
    'label', v_credential.label,
    'username', v_credential.username,
    'previous_updated_at', v_credential.updated_at,
    'deleted_at', v_deleted_at
  );

  v_result := jsonb_build_object(
    'operation_id', p_operation_id,
    'idempotent_replay', false,
    'action', 'delete',
    'deleted', true,
    'tenant_id', p_tenant_id,
    'supplier_id', p_supplier_id,
    'credential_kind', v_kind,
    'credential_key', v_key,
    'tombstone', v_tombstone,
    'current_credential', null
  );

  insert into public.supplier_credential_command_receipts (
    tenant_id,
    operation_id,
    supplier_id,
    credential_kind,
    credential_key,
    command_kind,
    request_fingerprint,
    expected_updated_at,
    credential_id,
    result,
    actor_id
  ) values (
    p_tenant_id,
    p_operation_id,
    p_supplier_id,
    v_kind,
    v_key,
    'delete',
    v_request_fingerprint,
    p_expected_updated_at,
    v_credential.id,
    v_result,
    case when v_role = 'service_role' then null else auth.uid() end
  );

  return v_result;
end;
$function$;

alter table public.suppliers drop column if exists portal_password;

commit;
