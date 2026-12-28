-- La conexión oficial con AliExpress.
--
-- AliExpress entrega dos llaves cuando una persona autoriza con la cuenta con
-- que se compra: una de uso, por 30 días, y una para renovarla, por 60.
-- Renovar alarga la primera y no la segunda, así que cada 60 días hay que
-- autorizar otra vez. Las dos viven en Vault y sólo las lee el servidor. La
-- pasada de cada hora renueva a mitad de plazo y, diez días antes del final,
-- avisa en la campana.
--
-- La contraseña de la cuenta no se pide ni se guarda en ninguna parte.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.aliexpress_connections (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  access_secret_id uuid,
  refresh_secret_id uuid,
  access_until timestamptz,
  refresh_until timestamptz,
  account text,
  buyer_id text,
  connected_at timestamptz,
  connected_by uuid,
  renewed_at timestamptz,
  last_error text,
  state_hash text,
  state_actor uuid,
  state_until timestamptz,
  ticket_hash text,
  ticket_until timestamptz,
  renewal_id uuid,
  constraint aliexpress_connections_pkey primary key (tenant_id),
  -- Conectada es las dos llaves con sus fechas; antes de volver de AliExpress
  -- la fila sólo tiene el permiso de quince minutos.
  constraint aliexpress_connections_whole check (
    num_nonnulls(access_secret_id, refresh_secret_id, access_until, refresh_until, connected_at, renewed_at) in (0, 6))
);
comment on table public.aliexpress_connections is
  'La cuenta con que el taller compra en AliExpress, autorizada para la vía oficial. Aquí sólo la referencia: las llaves viven en Vault y las lee el servidor.';
comment on column public.aliexpress_connections.refresh_until is
  'Hasta cuándo se renueva sola. No se alarga al renovar: después de esta fecha una persona autoriza otra vez.';
comment on column public.aliexpress_connections.renewal_id is
  'La renovación en curso. Una respuesta que llega después de que alguien autorizó de nuevo no pisa la llave más nueva.';
alter table public.aliexpress_connections enable row level security;
revoke all on public.aliexpress_connections from public, anon, authenticated;
grant all on public.aliexpress_connections to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''google_business_connections''';
begin
  if source like '%aliexpress_connections%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''aliexpress_connections''');
end
$policy$;

-- ---------------------------------------------------------------------------
-- El permiso de quince minutos con que se vuelve de AliExpress
-- ---------------------------------------------------------------------------

create or replace function public.start_aliexpress_connection_v1()
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_state text := 'ae_' || encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'aliexpress_not_allowed' using errcode = '42501';
  end if;
  insert into public.aliexpress_connections as connection (tenant_id, state_hash, state_actor, state_until)
  values (v_tenant_id, encode(extensions.digest(v_state, 'sha256'), 'hex'), auth.uid(),
          clock_timestamp() + interval '15 minutes')
  on conflict (tenant_id) do update
     set state_hash = excluded.state_hash,
         state_actor = excluded.state_actor,
         state_until = excluded.state_until;
  return v_state;
end;
$$;

create or replace function public.redeem_aliexpress_state(p_state text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_connection public.aliexpress_connections%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_connections connection
     set state_hash = null, state_until = null
   where connection.state_hash = encode(extensions.digest(coalesce(p_state, ''), 'sha256'), 'hex')
     and connection.state_until > clock_timestamp()
  returning connection.* into v_connection;
  if not found then
    return null;
  end if;
  return jsonb_build_object('tenant_id', v_connection.tenant_id, 'actor', v_connection.state_actor);
end;
$$;

-- ---------------------------------------------------------------------------
-- Las llaves
-- ---------------------------------------------------------------------------

create or replace function public.keep_aliexpress_secret_internal(
  p_secret_id uuid, p_tenant_id uuid, p_kind text, p_value text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
declare
  v_name text := 'aliexpress_' || p_kind || '_token:' || p_tenant_id::text;
begin
  if p_secret_id is null then
    return vault.create_secret(p_value, v_name, 'AliExpress');
  end if;
  perform vault.update_secret(p_secret_id, p_value, v_name, 'AliExpress');
  return p_secret_id;
end;
$$;

create or replace function public.tell_aliexpress_connection_end_internal(p_tenant_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_ends timestamptz;
  v_entity uuid := md5('aliexpress_connection:' || p_tenant_id::text)::uuid;
begin
  select connection.refresh_until into v_ends
    from public.aliexpress_connections connection
   where connection.tenant_id = p_tenant_id;
  if v_ends < clock_timestamp() + interval '10 days' then
    insert into public.erp_notifications as notice (
      tenant_id, type, title, body, route, entity_type, entity_id, severity, data, occurred_at
    ) values (
      p_tenant_id, 'aliexpress_connection_expires',
      'Autorizar de nuevo AliExpress',
      'Vence el ' || to_char(v_ends at time zone public.workshop_time_zone_internal(p_tenant_id), 'DD-MM-YYYY'),
      '/purchases/needs', 'aliexpress_connection', v_entity, 'warning',
      jsonb_build_object('ends', v_ends), clock_timestamp()
    )
    -- Un aviso por vencimiento, no uno por hora.
    on conflict (tenant_id, type, entity_type, entity_id) do update
       set body = excluded.body, data = excluded.data, read_at = null, occurred_at = excluded.occurred_at
     where notice.data ->> 'ends' is distinct from excluded.data ->> 'ends';
  else
    update public.erp_notifications notice
       set read_at = clock_timestamp()
     where notice.tenant_id = p_tenant_id
       and notice.type = 'aliexpress_connection_expires'
       and notice.entity_id = v_entity
       and notice.read_at is null;
  end if;
end;
$$;

-- La vuelta de AliExpress (`p_renewal_id` nulo) y cada renovación. Una
-- renovación sólo se guarda si sigue siendo la que se pidió.
create or replace function public.store_aliexpress_connection(
  p_tenant_id uuid, p_actor uuid, p_renewal_id uuid,
  p_access_token text, p_access_until timestamptz,
  p_refresh_token text, p_refresh_until timestamptz,
  p_account text, p_buyer_id text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_connection public.aliexpress_connections%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  if p_tenant_id is null or nullif(p_access_token, '') is null or nullif(p_refresh_token, '') is null
     or p_access_until is null or p_refresh_until is null then
    raise exception 'aliexpress_tokens_missing' using errcode = '22023';
  end if;
  insert into public.aliexpress_connections (tenant_id) values (p_tenant_id) on conflict (tenant_id) do nothing;
  select connection.* into strict v_connection
    from public.aliexpress_connections connection
   where connection.tenant_id = p_tenant_id
     for update;
  if p_renewal_id is not null and v_connection.renewal_id is distinct from p_renewal_id then
    return false;
  end if;
  update public.aliexpress_connections connection
     set access_secret_id = public.keep_aliexpress_secret_internal(
           v_connection.access_secret_id, p_tenant_id, 'access', p_access_token),
         refresh_secret_id = public.keep_aliexpress_secret_internal(
           v_connection.refresh_secret_id, p_tenant_id, 'refresh', p_refresh_token),
         access_until = p_access_until,
         refresh_until = p_refresh_until,
         renewed_at = clock_timestamp(),
         connected_at = case when p_renewal_id is null then clock_timestamp() else connection.connected_at end,
         connected_by = case when p_renewal_id is null then p_actor else connection.connected_by end,
         account = coalesce(nullif(btrim(p_account), ''), case when p_renewal_id is not null then connection.account end),
         buyer_id = coalesce(nullif(btrim(p_buyer_id), ''), case when p_renewal_id is not null then connection.buyer_id end),
         last_error = null,
         ticket_hash = null,
         ticket_until = null,
         renewal_id = null
   where connection.tenant_id = p_tenant_id;
  perform public.tell_aliexpress_connection_end_internal(p_tenant_id);
  return true;
end;
$$;

-- La llave de una consulta, o nulo si no hay o ya venció.
create or replace function public.get_aliexpress_access_token(p_tenant_id uuid)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  return (
    select secret.decrypted_secret
      from public.aliexpress_connections connection
      join vault.decrypted_secrets secret on secret.id = connection.access_secret_id
     where connection.tenant_id = p_tenant_id
       and connection.access_until > clock_timestamp() + interval '1 minute');
end;
$$;

-- ---------------------------------------------------------------------------
-- La renovación
-- ---------------------------------------------------------------------------

-- A mitad del plazo de la llave de uso, y otra vez cada hora si no se pudo.
create or replace function public.renew_aliexpress_connections()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_connection public.aliexpress_connections%rowtype;
  v_ticket text;
  v_count integer := 0;
begin
  for v_connection in
    select connection.* from public.aliexpress_connections connection
     where connection.refresh_secret_id is not null
  loop
    perform public.tell_aliexpress_connection_end_internal(v_connection.tenant_id);
    continue when v_connection.refresh_until <= clock_timestamp()
      or clock_timestamp() < v_connection.renewed_at + (v_connection.access_until - v_connection.renewed_at) / 2;
    v_ticket := encode(extensions.gen_random_bytes(32), 'hex');
    update public.aliexpress_connections connection
       set ticket_hash = encode(extensions.digest(v_ticket, 'sha256'), 'hex'),
           ticket_until = clock_timestamp() + interval '5 minutes'
     where connection.tenant_id = v_connection.tenant_id;
    perform net.http_post(
      url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/aliexpress-oauth',
      headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
      body := jsonb_build_object('action', 'renew', 'tenant_id', v_connection.tenant_id, 'ticket', v_ticket),
      timeout_milliseconds := 60000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- El boleto de la pasada, una sola vez, por la llave que renueva.
create or replace function public.redeem_aliexpress_renewal(p_tenant_id uuid, p_ticket text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
declare
  v_connection public.aliexpress_connections%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_connections connection
     set ticket_hash = null, ticket_until = null, renewal_id = gen_random_uuid()
   where connection.tenant_id = p_tenant_id
     and connection.ticket_until > clock_timestamp()
     and connection.ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex')
  returning connection.* into v_connection;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'renewal_id', v_connection.renewal_id,
    'refresh_token', (select secret.decrypted_secret from vault.decrypted_secrets secret
      where secret.id = v_connection.refresh_secret_id));
end;
$$;

create or replace function public.note_aliexpress_failure(p_tenant_id uuid, p_renewal_id uuid, p_error text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_connections connection
     set last_error = left(p_error, 120), renewal_id = null
   where connection.tenant_id = p_tenant_id
     and connection.renewal_id = p_renewal_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Lo que ve el equipo
-- ---------------------------------------------------------------------------

create or replace function public.aliexpress_connection_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.stock_team_tenant_internal();
  v_connection public.aliexpress_connections%rowtype;
begin
  select connection.* into v_connection
    from public.aliexpress_connections connection
   where connection.tenant_id = v_tenant_id;
  return jsonb_strip_nulls(jsonb_build_object(
    'state', case
      when v_connection.access_secret_id is null then 'none'
      when v_connection.access_until > clock_timestamp() then 'active'
      else 'ended' end,
    'account', v_connection.account,
    'connected_at', v_connection.connected_at,
    'until', v_connection.refresh_until,
    'error', v_connection.last_error,
    'can_connect', public.can_edit_tenant_settings(v_tenant_id)));
end;
$$;

revoke all on function public.start_aliexpress_connection_v1() from public, anon, service_role;
revoke all on function public.aliexpress_connection_v1() from public, anon, service_role;
revoke all on function public.redeem_aliexpress_state(text) from public, anon, authenticated;
revoke all on function public.keep_aliexpress_secret_internal(uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.tell_aliexpress_connection_end_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.store_aliexpress_connection(uuid, uuid, uuid, text, timestamptz, text, timestamptz, text, text) from public, anon, authenticated;
revoke all on function public.get_aliexpress_access_token(uuid) from public, anon, authenticated;
revoke all on function public.renew_aliexpress_connections() from public, anon, authenticated, service_role;
revoke all on function public.redeem_aliexpress_renewal(uuid, text) from public, anon, authenticated;
revoke all on function public.note_aliexpress_failure(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.start_aliexpress_connection_v1() to authenticated;
grant execute on function public.aliexpress_connection_v1() to authenticated;
grant execute on function public.redeem_aliexpress_state(text) to service_role;
grant execute on function public.store_aliexpress_connection(uuid, uuid, uuid, text, timestamptz, text, timestamptz, text, text) to service_role;
grant execute on function public.get_aliexpress_access_token(uuid) to service_role;
grant execute on function public.redeem_aliexpress_renewal(uuid, text) to service_role;
grant execute on function public.note_aliexpress_failure(uuid, uuid, text) to service_role;

do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('vinabike_aliexpress_renewal', '23 * * * *', 'select public.renew_aliexpress_connections();');
  end if;
end
$cron$;

commit;
