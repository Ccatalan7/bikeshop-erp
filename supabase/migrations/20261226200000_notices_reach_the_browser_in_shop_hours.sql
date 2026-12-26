-- Los avisos llegan al navegador, y a cada cuenta en su horario (dueño, 2026-12-26: «que solamente le
-- lleguen notificaciones en horario de atención del taller, que no le lleguen fuera de horario»).
--
-- 1. Un iPhone usa el ERP como página agregada a la pantalla de inicio, sin instalar la app. Su
--    dirección para avisos la da el navegador y queda en `web_push_devices`.
-- 2. Quien no lleva la contabilidad recibe avisos sólo con el taller abierto: el horario y los días
--    cerrados son los que administra el ERP, y un aviso que no alcanzó a salir vence al cierre. Quien
--    la lleva los recibe a toda hora, como siempre.
-- 3. Un aviso para todo el equipo suena sólo a quien puede abrir la pantalla a la que lleva, como ya
--    pasa con la campana (20261226180000).
-- 4. Un aparato suena para una sola cuenta: la última que entró en él. Antes, al cambiar de cuenta,
--    seguía sonando también para la anterior.
--
-- `notice_devices_v1` es el único dueño de «a quién le suena ahora»: la función push-notification
-- pregunta aquí. Prueba: supabase/tests/notices_reach_the_browser_in_shop_hours.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261226200000_notices_reach_the_browser_in_shop_hours.sql

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ── A dónde se le avisa a un navegador ─────────────────────────────────────────────────────────────
create table public.web_push_devices (
  endpoint text primary key
    -- El servidor le escribe a esta dirección: sólo las de los servicios de avisos de los navegadores.
    check (char_length(endpoint) <= 1024 and endpoint ~
      '^https://((web|[a-z0-9-]+)\.push\.apple\.com|fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.notify\.windows\.com)/[^[:space:]]+$'),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  p256dh text not null check (p256dh ~ '^B[A-Za-z0-9_-]{86}$'),
  auth text not null check (auth ~ '^[A-Za-z0-9_-]{22}$'),
  -- La página que lo pidió: el aviso abre ahí.
  origin text not null check (origin ~ '^https://[a-z0-9.-]{1,120}$'),
  device_key uuid,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  -- Qué contestó el servicio la última vez: 201 es aceptado.
  told_at timestamptz,
  told_status integer
);
create index web_push_devices_by_person on public.web_push_devices (user_id);
create index web_push_devices_by_shop on public.web_push_devices (tenant_id);
comment on table public.web_push_devices is
  'Los navegadores que reciben avisos con la página cerrada (20261226200000). Se registran solos al abrir el ERP.';
alter table public.web_push_devices enable row level security;
revoke all on public.web_push_devices from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Un navegador se registra solo para los avisos al abrir el ERP.',
       array['web_push_devices']),$more$);
end
$policy$;

-- ── Con qué firma el servidor lo que le manda a un navegador ───────────────────────────────────────
-- El par nace en la función la primera vez y no sale de ahí: la mitad privada queda en la bóveda.
create table public.web_push_identity (
  singleton boolean primary key default true check (singleton),
  public_key text not null check (public_key ~ '^B[A-Za-z0-9_-]{86}$'),
  secret_id uuid not null,
  created_at timestamptz not null default clock_timestamp()
);
comment on table public.web_push_identity is
  'La firma de los avisos a navegadores (20261226200000). Si cambia, cada navegador tiene que volver a registrarse.';
alter table public.web_push_identity enable row level security;
revoke all on public.web_push_identity from public, anon, authenticated, service_role;

create function public.web_push_identity_v1()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('publicKey', mine.public_key, 'privateKey', secret.decrypted_secret)
    from public.web_push_identity mine
    join vault.decrypted_secrets secret on secret.id = mine.secret_id
$$;

create function public.web_push_identity_create_v1(p_public_key text, p_private_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('web_push_identity', 0));
  if not exists (select from public.web_push_identity) then
    insert into public.web_push_identity (public_key, secret_id)
    values (p_public_key, vault.create_secret(p_private_key, 'web_push_identity_' || gen_random_uuid(),
      'Firma de los avisos a navegadores (20261226200000). Nace en push-notification; nadie la lee fuera.'));
  end if;
  return public.web_push_identity_v1();
end
$$;

create function public.web_push_public_key_v1()
returns text language sql stable security definer set search_path = '' as $$
  select mine.public_key from public.web_push_identity mine where (select auth.uid()) is not null
$$;

-- Le pide a la función que la haga nacer. Se corre una vez, con la función ya publicada; si ya existe,
-- no cambia nada.
create function public.web_push_identity_ask_internal()
returns void language plpgsql security definer set search_path = '' as $$
declare
  host text := public.bike_portrait_host_internal();
  secret text;
begin
  select kept.decrypted_secret into secret from vault.decrypted_secrets kept
   where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
   order by kept.created_at desc limit 1;
  if secret is null or host is null then
    raise exception 'web_push_identity_not_asked' using errcode = '55000';
  end if;
  perform net.http_post(
    url := host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', secret),
    body := jsonb_build_object('type', 'WEB_PUSH_IDENTITY', 'table', 'web_push_identity', 'schema', 'public'),
    timeout_milliseconds := 8000);
end
$$;
revoke all on function public.web_push_identity_ask_internal() from public, anon, authenticated, service_role;

revoke all on function public.web_push_identity_v1() from public, anon, authenticated, service_role;
revoke all on function public.web_push_identity_create_v1(text, text) from public, anon, authenticated, service_role;
revoke all on function public.web_push_public_key_v1() from public, anon, authenticated, service_role;
grant execute on function public.web_push_identity_v1() to service_role;
grant execute on function public.web_push_identity_create_v1(text, text) to service_role;
grant execute on function public.web_push_public_key_v1() to authenticated;

-- ── El navegador se anota y se borra ───────────────────────────────────────────────────────────────
create function public.save_web_push_device_v1(
  p_endpoint text, p_p256dh text, p_auth text, p_origin text, p_device_key uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  shop uuid := public.user_tenant_id();
begin
  if not exists (select from public.user_profiles person
                  where person.user_id = me and person.tenant_id = shop and person.is_active is true) then
    raise exception 'web_push_forbidden' using errcode = '42501';
  end if;
  insert into public.web_push_devices as device (endpoint, tenant_id, user_id, p256dh, auth, origin, device_key)
  values (p_endpoint, shop, me, p_p256dh, p_auth, p_origin, p_device_key)
  on conflict (endpoint) do update
     set tenant_id = excluded.tenant_id, user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth,
         origin = excluded.origin, device_key = excluded.device_key, updated_at = clock_timestamp();
  -- La dirección anterior de este mismo navegador, y las que sobran de diez.
  delete from public.web_push_devices old
   where old.endpoint <> p_endpoint
     and (old.device_key = p_device_key
          or old.endpoint in (select mine.endpoint from public.web_push_devices mine
                               where mine.user_id = me order by mine.updated_at desc offset 10));
end
$$;

create function public.forget_web_push_device_v1(p_endpoint text)
returns void language sql security definer set search_path = '' as $$
  delete from public.web_push_devices mine where mine.endpoint = p_endpoint and mine.user_id = (select auth.uid())
$$;

-- El servicio de avisos ya no conoce esa dirección (404 o 410): la persona quitó la página o el permiso.
create function public.web_push_told_v1(p_endpoint text, p_status integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_status in (404, 410) then
    delete from public.web_push_devices gone where gone.endpoint = p_endpoint;
  else
    update public.web_push_devices device set told_at = clock_timestamp(), told_status = p_status where device.endpoint = p_endpoint;
  end if;
end
$$;

revoke all on function public.save_web_push_device_v1(text, text, text, text, uuid) from public, anon, authenticated, service_role;
revoke all on function public.forget_web_push_device_v1(text) from public, anon, authenticated, service_role;
revoke all on function public.web_push_told_v1(text, integer) from public, anon, authenticated, service_role;
grant execute on function public.save_web_push_device_v1(text, text, text, text, uuid) to authenticated;
grant execute on function public.forget_web_push_device_v1(text) to authenticated;
grant execute on function public.web_push_told_v1(text, integer) to service_role;

-- ── Un aparato, una cuenta ─────────────────────────────────────────────────────────────────────────
create function public.a_device_rings_for_one_account()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.user_fcm_tokens other
   where other.user_id <> new.user_id
     and (other.fcm_token = new.fcm_token or other.device_key = new.device_key);
  return null;
end
$$;
revoke all on function public.a_device_rings_for_one_account() from public, anon, authenticated, service_role;
create trigger a_device_rings_for_one_account
  after insert or update of fcm_token, user_id, device_key, updated_at on public.user_fcm_tokens
  for each row execute function public.a_device_rings_for_one_account();

-- ── A quién le suena ahora ─────────────────────────────────────────────────────────────────────────
-- Las mismas reglas de la campana (`erp_notice_permission_internal`), en un solo lugar.
create function public.account_has_permission_internal(p_role text, p_permissions jsonb, p_permission text)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(p_role in ('owner', 'admin')
    or (p_permission = 'accounting' and (p_role in ('manager', 'accountant') or p_permissions @> '{"access_accounting": true}'))
    or (p_permission = 'users' and (p_role = 'manager' or p_permissions @> '{"manage_users": true}'))
    or (p_permission = 'settings' and p_permissions @> '{"edit_settings": true}')
    or (p_permission = 'mail' and (p_role in ('manager', 'accountant', 'cashier') or p_permissions @> '{"read_mail": true}')), false)
$$;
revoke all on function public.account_has_permission_internal(text, jsonb, text) from public, anon, authenticated, service_role;

create function public.notice_devices_v1(p_tenant_id uuid, p_user_ids uuid[], p_route text default null)
returns table (user_id uuid, kind text, address text, p256dh text, auth text, origin text,
               device_type text, device_name text, device_key uuid, updated_at timestamptz, rings_until timestamptz)
language sql stable security definer set search_path = '' as $$
  with shop as (
    select (statement_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), open_now as (
    select max(period.closes_at) as closes_at
      from shop cross join lateral public.workshop_open_periods_internal(p_tenant_id, shop.today, shop.today) period
     where statement_timestamp() >= period.opens_at and statement_timestamp() < period.closes_at
  ), people as (
    select asked.user_id,
           -- Un cliente con cuenta no tiene horario: el suyo es el de su chat.
           case when person.user_id is null
                  or public.account_has_permission_internal(person.role, person.permissions, 'accounting')
                then null else open_now.closes_at end as rings_until
      from (select distinct listed.user_id from unnest(p_user_ids) listed(user_id)) asked
      cross join open_now
      left join public.user_profiles person on person.user_id = asked.user_id and person.tenant_id = p_tenant_id
     where person.user_id is null
        or (person.is_active is not false
            and (public.erp_notice_permission_internal(p_route) is null
                 or public.account_has_permission_internal(person.role, person.permissions, public.erp_notice_permission_internal(p_route)))
            and (open_now.closes_at is not null
                 or public.account_has_permission_internal(person.role, person.permissions, 'accounting')))
  )
  select people.user_id, 'app', token.fcm_token, null, null, null,
         token.device_type, token.device_name, token.device_key, token.updated_at, people.rings_until
    from people join public.user_fcm_tokens token on token.user_id = people.user_id
  union all
  select people.user_id, 'browser', device.endpoint, device.p256dh, device.auth, device.origin,
         'web', null, device.device_key, device.updated_at, people.rings_until
    from people join public.web_push_devices device on device.user_id = people.user_id and device.tenant_id = p_tenant_id
$$;
comment on function public.notice_devices_v1(uuid, uuid[], text) is
  'Los aparatos a los que les suena un aviso ahora: horario de la cuenta y permiso para la pantalla a la que lleva. `rings_until`: hasta cuándo vale, si la cuenta tiene horario.';
revoke all on function public.notice_devices_v1(uuid, uuid[], text) from public, anon, authenticated, service_role;
grant execute on function public.notice_devices_v1(uuid, uuid[], text) to service_role;

commit;
