-- La conexión de Instagram y Messenger se renueva sola (R-204).
--
-- Meta entrega una llave del negocio que dura 60 días y deja renovarla
-- mientras siga viva. `meta-oauth` guardaba sólo la de la página, que nace de
-- ella: al vencer, los dos canales dejaban de entrar al ERP y había que
-- conectar otra vez, cada dos meses y sin aviso previo.
--
-- Ahora la llave del negocio queda en Vault al conectar. Una pasada diaria la
-- renueva cuando le quedan menos de 45 días y saca de ella la de la página. Si
-- no se puede, quince días antes avisa en la campana.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.meta_business_connections (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  vault_secret_id uuid not null,
  expires_at timestamptz,
  renewed_at timestamptz not null default clock_timestamp(),
  last_error text,
  ticket_hash text,
  ticket_until timestamptz,
  constraint meta_business_connections_pkey primary key (tenant_id)
);
comment on table public.meta_business_connections is
  'La llave del negocio en Meta, de la que nacen las de cada canal, y cuándo se renovó. Aquí sólo la referencia: la llave vive en Vault y la lee el servidor.';
alter table public.meta_business_connections enable row level security;
revoke all on public.meta_business_connections from public, anon, authenticated;
grant all on public.meta_business_connections to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''google_business_connections'']';
begin
  if source like '%meta_business_connections%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, '''google_business_connections'', ''meta_business_connections'']');
end
$policy$;

create or replace function public.tell_meta_connection_end_internal(p_tenant_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_ends timestamptz;
  v_entity uuid := md5('meta_connection:' || p_tenant_id::text)::uuid;
begin
  select min(channel.token_expires_at) into v_ends
    from public.meta_channels channel
   where channel.tenant_id = p_tenant_id and channel.is_active;
  if v_ends < clock_timestamp() + interval '15 days' then
    insert into public.erp_notifications as notice (
      tenant_id, type, title, body, route, entity_type, entity_id, severity, data, occurred_at
    ) values (
      p_tenant_id, 'meta_connection_expires',
      'Conectar de nuevo Instagram y Messenger',
      'Vence el ' || to_char(v_ends at time zone public.workshop_time_zone_internal(p_tenant_id), 'DD-MM-YYYY'),
      '/settings/meta', 'meta_connection', v_entity, 'warning',
      jsonb_build_object('ends', v_ends), clock_timestamp()
    )
    -- Un aviso por vencimiento, no uno por día.
    on conflict (tenant_id, type, entity_type, entity_id) do update
       set body = excluded.body, data = excluded.data, read_at = null, occurred_at = excluded.occurred_at
     where notice.data ->> 'ends' is distinct from excluded.data ->> 'ends';
  else
    update public.erp_notifications notice
       set read_at = clock_timestamp()
     where notice.tenant_id = p_tenant_id
       and notice.type = 'meta_connection_expires'
       and notice.entity_id = v_entity
       and notice.read_at is null;
  end if;
end;
$$;

-- La guarda `meta-oauth`, después de los canales: al conectar y al renovar.
create or replace function public.store_meta_business_credential(
  p_tenant_id uuid, p_access_token text, p_expires_at timestamptz)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
declare
  v_secret_id uuid;
  v_name text := 'meta_business_access_token_' || p_tenant_id::text;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'meta_business_requires_service_role' using errcode = '42501';
  end if;
  if p_tenant_id is null or nullif(p_access_token, '') is null then
    raise exception 'meta_business_token_missing' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_name, 0));
  select connection.vault_secret_id into v_secret_id
    from public.meta_business_connections connection
   where connection.tenant_id = p_tenant_id;
  if v_secret_id is null then
    v_secret_id := vault.create_secret(p_access_token, v_name, 'Meta business access token');
  else
    perform vault.update_secret(v_secret_id, p_access_token, v_name, 'Meta business access token');
  end if;
  insert into public.meta_business_connections as connection (tenant_id, vault_secret_id, expires_at)
  values (p_tenant_id, v_secret_id, p_expires_at)
  on conflict (tenant_id) do update
     set expires_at = excluded.expires_at, renewed_at = clock_timestamp(), last_error = null, ticket_until = null;
  perform public.tell_meta_connection_end_internal(p_tenant_id);
end;
$$;

-- La pasada diaria. Meta no renueva una llave ya vencida: ahí sólo queda
-- conectar de nuevo, y eso es lo que dice el aviso.
create or replace function public.renew_meta_connections()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid;
  v_ticket text;
  v_count integer := 0;
begin
  for v_tenant_id in
    select distinct channel.tenant_id from public.meta_channels channel where channel.is_active
  loop
    perform public.tell_meta_connection_end_internal(v_tenant_id);
    v_ticket := encode(extensions.gen_random_bytes(32), 'hex');
    update public.meta_business_connections connection
       set ticket_hash = encode(extensions.digest(v_ticket, 'sha256'), 'hex'),
           ticket_until = clock_timestamp() + interval '5 minutes'
     where connection.tenant_id = v_tenant_id
       and connection.expires_at between clock_timestamp() and clock_timestamp() + interval '45 days';
    if not found then
      continue;
    end if;
    perform net.http_post(
      url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/meta-oauth?action=renew',
      headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
      body := jsonb_build_object('tenant_id', v_tenant_id, 'ticket', v_ticket),
      timeout_milliseconds := 60000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.redeem_meta_renewal(p_tenant_id uuid, p_ticket text)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
declare
  v_secret_id uuid;
begin
  -- El boleto de la pasada, una sola vez, por la llave que hay que renovar.
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'meta_business_requires_service_role' using errcode = '42501';
  end if;
  update public.meta_business_connections connection
     set ticket_hash = null
   where connection.tenant_id = p_tenant_id
     and connection.ticket_until > clock_timestamp()
     and connection.ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex')
  returning connection.vault_secret_id into v_secret_id;
  return (select secret.decrypted_secret from vault.decrypted_secrets secret where secret.id = v_secret_id);
end;
$$;

create or replace function public.note_meta_renewal_failure(p_tenant_id uuid, p_error text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'meta_business_requires_service_role' using errcode = '42501';
  end if;
  update public.meta_business_connections connection
     set last_error = left(p_error, 120)
   where connection.tenant_id = p_tenant_id;
end;
$$;

revoke all on function public.tell_meta_connection_end_internal(uuid) from public, anon, authenticated;
revoke all on function public.store_meta_business_credential(uuid, text, timestamptz) from public, anon, authenticated;
revoke all on function public.renew_meta_connections() from public, anon, authenticated;
revoke all on function public.redeem_meta_renewal(uuid, text) from public, anon, authenticated;
revoke all on function public.note_meta_renewal_failure(uuid, text) from public, anon, authenticated;
grant execute on function public.store_meta_business_credential(uuid, text, timestamptz) to service_role;
grant execute on function public.redeem_meta_renewal(uuid, text) to service_role;
grant execute on function public.note_meta_renewal_failure(uuid, text) to service_role;

do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    -- 09:40 UTC: de madrugada en Chile.
    perform cron.schedule('vinabike_meta_renewal', '40 9 * * *', 'select public.renew_meta_connections();');
  end if;
end
$cron$;

commit;
