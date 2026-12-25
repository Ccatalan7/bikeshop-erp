-- El horario de atención manda desde el ERP (dueño, 2026-12-25).
--
-- «Ese horario es el que debería mandar y propagarse para todo el resto de los
-- horarios. Donde sea que haya algún horario, este debería mandar… Debería
-- quizás notificarme… si es que hay un cambio de horario en otra de las
-- plataformas, para volver a cambiar el horario por el ERP».
--
-- Medido ese día en producción:
-- - Mandaba Google: `google-public-data-refresh` copiaba cada mañana el
--   horario de Google Maps sobre `business_hours_json` (`business_hours_source`
--   decía `google_places`) y la pantalla lo mostraba como «Ajuste manual».
-- - La pantalla guardaba otra forma (`openDay`/`openTime`) que
--   `workshop_week_hours_internal` y `workshop_notice_hours_internal` no
--   entienden: apretar «Guardar» dejaba al taller cerrado toda la semana (de
--   39 horas abiertas a ninguna, ensayado con rollback).
-- - Instagram decía 10:00 a 18:30 y nadie lo miraba.
--
-- Desde aquí:
-- - `business_hours_json` se guarda siempre en una sola forma (la de Google
--   Places, que es la que lee la base): un disparador la convierte, venga de
--   donde venga, también de una versión anterior de la app.
-- - El dueño del horario es el ERP (`business_hours_source = erp_settings`).
-- - `business_hours_places` anota qué horario muestra cada lugar: Google Maps,
--   Facebook, Instagram, el WhatsApp de los avisos y el del local.
-- - Un cambio en el ERP pide publicar en todos los lugares. Uno que cambia por
--   su cuenta queda «distinto» y avisa una vez, con la diferencia; la persona
--   elige entre volver al del ERP o usar ese horario en todos lados. Nada se
--   deshace solo.
-- - La llave de Google Business Profile vive en Vault y sólo la lee el
--   servidor.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. Un horario, una forma
-- ---------------------------------------------------------------------------

create or replace function public.business_hours_time_internal(p_time jsonb)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  -- "1030", "10:30" o {"hours": 10, "minutes": 30} → "HH:MM". Google omite lo
  -- que vale cero ({"hours": 10} son las 10:00). Null si no es una hora.
  select case jsonb_typeof(p_time)
    when 'string' then
      case when replace(p_time #>> '{}', ':', '') ~ '^([01]?[0-9]|2[0-3])[0-5][0-9]$'
        then substr(lpad(replace(p_time #>> '{}', ':', ''), 4, '0'), 1, 2) || ':'
          || substr(lpad(replace(p_time #>> '{}', ':', ''), 4, '0'), 3, 2)
      end
    when 'object' then
      case when coalesce(p_time ->> 'hours', '0') ~ '^([0-9]|1[0-9]|2[0-3])$'
            and coalesce(p_time ->> 'minutes', '0') ~ '^([0-9]|[1-5][0-9])$'
        then lpad(coalesce(p_time ->> 'hours', '0'), 2, '0') || ':'
          || lpad(coalesce(p_time ->> 'minutes', '0'), 2, '0')
      end
  end;
$$;

create or replace function public.business_hours_day_internal(p_day jsonb)
returns integer
language sql
immutable
set search_path = pg_catalog
as $$
  -- El día de Google: 0 es domingo; Business Profile lo escribe en palabras.
  select case
    when p_day #>> '{}' ~ '^[0-6]$' then (p_day #>> '{}')::integer
    else array_position(
      array['SUNDAY', 'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY'],
      upper(p_day #>> '{}')) - 1
  end;
$$;

create or replace function public.business_hours_periods_internal(p_hours jsonb)
returns jsonb
language plpgsql
immutable
set search_path = pg_catalog, public
as $$
declare
  v_root jsonb := case when jsonb_typeof(p_hours -> 'opening_hours') = 'object'
    then p_hours -> 'opening_hours' else p_hours end;
  v_period jsonb;
  v_open_day integer;
  v_close_day integer;
  v_opens text;
  v_closes text;
  v_periods jsonb := '[]'::jsonb;
begin
  -- Los tramos de un horario guardado en cualquiera de las dos formas de
  -- Google, en una sola: {"open":{"day":1,"time":"1030"},"close":{…}}, en
  -- orden de lunes a domingo. Null si algo no se entiende: un horario a medias
  -- es peor que ninguno.
  if jsonb_typeof(v_root) is distinct from 'object'
     or jsonb_typeof(v_root -> 'periods') is distinct from 'array' then
    return null;
  end if;
  for v_period in select value from jsonb_array_elements(v_root -> 'periods')
  loop
    if v_period ? 'openDay' or v_period ? 'openTime' then
      v_open_day := public.business_hours_day_internal(v_period -> 'openDay');
      v_close_day := public.business_hours_day_internal(
        coalesce(v_period -> 'closeDay', v_period -> 'openDay'));
      v_opens := public.business_hours_time_internal(coalesce(v_period -> 'openTime', '{}'::jsonb));
      v_closes := public.business_hours_time_internal(coalesce(v_period -> 'closeTime', '{}'::jsonb));
    else
      v_open_day := public.business_hours_day_internal(v_period #> '{open,day}');
      v_close_day := public.business_hours_day_internal(v_period #> '{close,day}');
      v_opens := public.business_hours_time_internal(v_period #> '{open,time}');
      v_closes := public.business_hours_time_internal(v_period #> '{close,time}');
    end if;
    if v_open_day is null or v_close_day is null or v_opens is null or v_closes is null
       or (v_open_day = v_close_day and v_closes <= v_opens) then
      return null;
    end if;
    v_periods := v_periods || jsonb_build_array(jsonb_build_object(
      'open', jsonb_build_object('day', v_open_day, 'time', replace(v_opens, ':', '')),
      'close', jsonb_build_object('day', v_close_day, 'time', replace(v_closes, ':', ''))));
  end loop;
  return coalesce(
    (select jsonb_agg(period.value
              order by ((period.value #>> '{open,day}')::integer + 6) % 7, period.value #>> '{open,time}')
       from jsonb_array_elements(v_periods) as period(value)),
    '[]'::jsonb);
end;
$$;

create or replace function public.business_hours_week_internal(p_hours jsonb)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $$
  -- La semana de un horario, para comparar: día ISO ("1" lunes … "7" domingo)
  -- → tramos ["10:30","19:00"]; un día sin tramos está cerrado. Null si el
  -- horario no se entiende.
  with periods as (
    select public.business_hours_periods_internal(p_hours) as list
  )
  select case when periods.list is null then null else (
    select jsonb_object_agg(iso.day::text, coalesce((
             select jsonb_agg(jsonb_build_array(
                      substr(span.value #>> '{open,time}', 1, 2) || ':' || substr(span.value #>> '{open,time}', 3, 2),
                      substr(span.value #>> '{close,time}', 1, 2) || ':' || substr(span.value #>> '{close,time}', 3, 2))
                      order by span.value #>> '{open,time}')
               from jsonb_array_elements(periods.list) as span(value)
              where (span.value #>> '{open,day}')::integer = iso.day % 7), '[]'::jsonb))
      from generate_series(1, 7) as iso(day)) end
    from periods;
$$;

create or replace function public.business_hours_words_internal(p_week jsonb)
returns text
language plpgsql
immutable
set search_path = pg_catalog, public
as $$
declare
  v_names text[] := array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
  v_lines text[] := array[]::text[];
  v_first integer := 1;
  v_last integer;
  v_hours text;
begin
  -- «Lunes a viernes 10:30 a 19:00 · Sábado 10:30 a 15:30». Sólo los días que
  -- la semana trae: la de Instagram puede decir dos.
  if jsonb_typeof(p_week) is distinct from 'object' then
    return null;
  end if;
  while v_first <= 7 loop
    if not p_week ? v_first::text then
      v_first := v_first + 1;
      continue;
    end if;
    v_last := v_first;
    while v_last < 7 and p_week ? (v_last + 1)::text
          and p_week -> (v_last + 1)::text = p_week -> v_first::text loop
      v_last := v_last + 1;
    end loop;
    select string_agg((span.value ->> 0) || ' a ' || (span.value ->> 1), ' y ' order by span.value ->> 0)
      into v_hours
      from jsonb_array_elements(p_week -> v_first::text) as span(value);
    if v_hours is not null then
      v_lines := v_lines || (
        upper(left(v_names[v_first], 1)) || substr(v_names[v_first], 2)
        || case when v_last = v_first then ''
                when v_last = v_first + 1 then ' y ' || v_names[v_last]
                else ' a ' || v_names[v_last] end
        || ' ' || v_hours);
    end if;
    v_first := v_last + 1;
  end loop;
  return nullif(array_to_string(v_lines, ' · '), '');
end;
$$;

create or replace function public.business_hours_one_shape()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_hours jsonb;
  v_periods jsonb;
begin
  -- Un horario que no se entiende no reemplaza al que hay: se dice al guardar.
  if nullif(btrim(coalesce(new.value, '')), '') is null then
    return new;
  end if;
  if not pg_input_is_valid(new.value, 'jsonb') then
    raise exception 'business_hours_unreadable' using errcode = '22023';
  end if;
  v_hours := new.value::jsonb;
  v_periods := public.business_hours_periods_internal(v_hours);
  if v_periods is null then
    raise exception 'business_hours_unreadable' using errcode = '22023';
  end if;
  new.value := (((case when jsonb_typeof(v_hours -> 'opening_hours') = 'object'
                    then v_hours - 'opening_hours' else v_hours end)
                 - 'open_now' - 'weekday_text')
                || jsonb_build_object('periods', v_periods))::text;
  return new;
end;
$$;

drop trigger if exists business_hours_one_shape on public.website_settings;
create trigger business_hours_one_shape
  before insert or update of value on public.website_settings
  for each row
  when (new.key = 'business_hours_json')
  execute function public.business_hours_one_shape();

-- ---------------------------------------------------------------------------
-- 2. Qué muestra cada lugar
-- ---------------------------------------------------------------------------

create table if not exists public.business_hours_places (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  place text not null,
  state text not null default 'unread',
  shown_week jsonb,
  shown_text text,
  suggested_text text,
  checked_at timestamptz,
  published_at timestamptz,
  error_code text,
  told_about text,
  confirmed_by uuid,
  updated_at timestamptz not null default clock_timestamp(),
  constraint business_hours_places_pkey primary key (tenant_id, place),
  constraint business_hours_places_place check (place in ('google', 'facebook', 'instagram', 'whatsapp', 'whatsapp_shop')),
  constraint business_hours_places_state check (state in ('unread', 'same', 'different', 'silent', 'to_confirm', 'unconnected', 'failed'))
);

comment on table public.business_hours_places is
  'Qué horario de atención muestra cada lugar fuera del ERP y si calza con el del ERP, que es el que manda (2026-12-25). La página web no está: lee el del ERP.';
comment on column public.business_hours_places.state is
  'same: calza. different: muestra otro. silent: no muestra horario. to_confirm: se cambia a mano y falta confirmarlo. unconnected: falta conectar la cuenta. failed: no se pudo leer. unread: todavía no se ha leído.';
comment on column public.business_hours_places.shown_week is
  'La semana que muestra ese lugar (día ISO → tramos). En un texto, sólo los días que dice.';
comment on column public.business_hours_places.shown_text is
  'Lo que dice tal cual ese lugar, si es un texto: la biografía de Instagram, la descripción de WhatsApp.';
comment on column public.business_hours_places.suggested_text is
  'El mismo texto con las horas del ERP, listo para pegar.';
comment on column public.business_hours_places.told_about is
  'La diferencia que ya se avisó (huella), para no repetir el aviso.';

alter table public.business_hours_places enable row level security;
drop policy if exists business_hours_places_read on public.business_hours_places;
create policy business_hours_places_read
  on public.business_hours_places
  for select
  to authenticated
  using (tenant_id = (select public.user_tenant_id()));
revoke all on public.business_hours_places from public, anon, authenticated;
grant select on public.business_hours_places to authenticated;
grant all on public.business_hours_places to service_role;

-- La pasada que lee y publica: una por taller, con su boleto de un solo uso.
create table if not exists public.business_hours_sync (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  publish_due_at timestamptz,
  days_due_at timestamptz,
  google_days jsonb not null default '[]'::jsonb,
  checked_at timestamptz,
  token_hash text,
  lease_until timestamptz,
  constraint business_hours_sync_pkey primary key (tenant_id)
);
comment on table public.business_hours_sync is
  'Cuándo toca publicar o leer el horario de un taller fuera del ERP, y el boleto de un solo uso con que la base llama a business-hours-sync.';
comment on column public.business_hours_sync.days_due_at is
  'Un día cerrado cambió: se publica en Google Maps sin tocar el horario de la semana.';
comment on column public.business_hours_sync.google_days is
  'Las fechas que el ERP escribió en Google Maps: un cierre que se quita del ERP se quita allá, y lo que otra persona escribió se respeta.';
alter table public.business_hours_sync enable row level security;
revoke all on public.business_hours_sync from public, anon, authenticated;
grant all on public.business_hours_sync to service_role;

create table if not exists public.business_hours_sync_runtime (
  singleton boolean not null default true,
  enabled boolean not null default false,
  endpoint text,
  constraint business_hours_sync_runtime_pkey primary key (singleton),
  constraint business_hours_sync_runtime_one check (singleton)
);
comment on table public.business_hours_sync_runtime is
  'El interruptor de la pasada del horario (2026-12-25): apagado, nada se lee ni se publica fuera del ERP.';
alter table public.business_hours_sync_runtime enable row level security;
revoke all on public.business_hours_sync_runtime from public, anon, authenticated;
grant all on public.business_hours_sync_runtime to service_role;
insert into public.business_hours_sync_runtime (singleton, enabled, endpoint) values (true, false, null)
on conflict (singleton) do nothing;

-- La cuenta de Google que administra la ficha. La llave está en Vault.
create table if not exists public.google_business_connections (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  vault_secret_id uuid,
  account_email text,
  location_name text,
  connected_at timestamptz,
  connected_by uuid,
  state_hash text,
  state_actor uuid,
  state_expires_at timestamptz,
  constraint google_business_connections_pkey primary key (tenant_id)
);
comment on table public.google_business_connections is
  'La cuenta de Google con que el ERP escribe en la ficha de Google Maps (Business Profile). Aquí sólo la referencia: la llave vive en Vault y la lee el servidor.';
alter table public.google_business_connections enable row level security;
revoke all on public.google_business_connections from public, anon, authenticated;
grant all on public.google_business_connections to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if source like '%business_hours_places%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || E'\n    (''Lo leído fuera del ERP y la cuenta conectada. El horario está en los ajustes y lo demás se lee de nuevo.'',\n'
    || '      array[''business_hours_places'', ''business_hours_sync'', ''google_business_connections'']),');
end
$policy$;

-- ---------------------------------------------------------------------------
-- 3. La llamada de la base al servidor
-- ---------------------------------------------------------------------------

create or replace function public.business_hours_erp_week_internal(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- La semana que manda: la del ERP.
  select public.business_hours_week_internal(setting.value::jsonb)
    from public.website_settings setting
   where setting.tenant_id = p_tenant_id
     and setting.key = 'business_hours_json'
     and pg_input_is_valid(setting.value, 'jsonb');
$$;

create or replace function public.dispatch_business_hours_sync(p_tenant_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_endpoint text;
  v_tenant record;
  v_token text;
  v_count integer := 0;
begin
  -- Toca cuando el ERP cambió su horario o sus días cerrados, y cada seis
  -- horas para mirar si otro lugar cambió por su cuenta.
  select runtime.endpoint into v_endpoint
    from public.business_hours_sync_runtime runtime
   where runtime.singleton and runtime.enabled;
  if v_endpoint is null then
    return 0;
  end if;

  for v_tenant in
    select tenant.id
      from public.tenants tenant
      left join public.business_hours_sync sync on sync.tenant_id = tenant.id
     where tenant.is_active
       and (p_tenant_id is null or tenant.id = p_tenant_id)
       and public.business_hours_erp_week_internal(tenant.id) is not null
       and (sync.lease_until is null or sync.lease_until < clock_timestamp())
       and (sync.publish_due_at <= clock_timestamp()
            or sync.days_due_at <= clock_timestamp()
            or sync.checked_at is null
            or sync.checked_at < clock_timestamp() - interval '6 hours')
     order by tenant.id
     limit 20
  loop
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.business_hours_sync as sync (tenant_id, token_hash, lease_until)
    values (v_tenant.id, encode(extensions.digest(v_token, 'sha256'), 'hex'),
            clock_timestamp() + interval '2 minutes')
    on conflict (tenant_id) do update
       set token_hash = excluded.token_hash,
           lease_until = excluded.lease_until;
    perform net.http_post(
      url := v_endpoint,
      headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
      body := jsonb_build_object('action', 'sync', 'tenant_id', v_tenant.id, 'token', v_token),
      timeout_milliseconds := 60000);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.business_hours_publish_soon_internal(p_tenant_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  insert into public.business_hours_sync as sync (tenant_id, publish_due_at)
  values (p_tenant_id, clock_timestamp())
  on conflict (tenant_id) do update set publish_due_at = excluded.publish_due_at;
  perform public.dispatch_business_hours_sync(p_tenant_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. El aviso
-- ---------------------------------------------------------------------------

create or replace function public.business_hours_place_name_internal(p_place text)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select case p_place
    when 'google' then 'Google Maps'
    when 'facebook' then 'Facebook'
    when 'instagram' then 'Instagram'
    when 'whatsapp' then 'WhatsApp (avisos)'
    when 'whatsapp_shop' then 'WhatsApp (local)'
  end;
$$;

create or replace function public.business_hours_tell_internal(p_tenant_id uuid, p_place text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_place public.business_hours_places%rowtype;
  v_erp jsonb := public.business_hours_erp_week_internal(p_tenant_id);
  v_print text;
  v_entity uuid := md5('business_hours:' || p_tenant_id::text || ':' || p_place)::uuid;
begin
  -- Un aviso por diferencia. Si vuelve a calzar, el aviso se da por visto.
  select * into v_place
    from public.business_hours_places place
   where place.tenant_id = p_tenant_id and place.place = p_place
   for update;
  if not found then
    return;
  end if;

  if v_place.state in ('different', 'to_confirm') then
    v_print := md5(v_place.state || coalesce(v_place.shown_week::text, '') || coalesce(v_erp::text, ''));
    if v_place.told_about is not distinct from v_print then
      return;
    end if;
    insert into public.erp_notifications as notice (
      tenant_id, type, title, body, route, entity_type, entity_id, severity, data, occurred_at
    ) values (
      p_tenant_id,
      'business_hours_differs',
      case when v_place.state = 'to_confirm'
        then 'Revisar el horario en ' || public.business_hours_place_name_internal(p_place)
        else public.business_hours_place_name_internal(p_place) || ' muestra otro horario' end,
      case when v_place.state = 'to_confirm'
        then 'ERP: ' || coalesce(public.business_hours_words_internal(v_erp), 'sin horario')
        else coalesce(public.business_hours_words_internal(v_place.shown_week), 'Sin horario')
          || E'\nERP: ' || coalesce(public.business_hours_words_internal(v_erp), 'sin horario') end,
      '/settings/business-hours',
      'business_hours_place',
      v_entity,
      'warning',
      jsonb_build_object('place', p_place),
      clock_timestamp()
    )
    on conflict (tenant_id, type, entity_type, entity_id) do update
       set title = excluded.title,
           body = excluded.body,
           severity = excluded.severity,
           read_at = null,
           occurred_at = excluded.occurred_at;
    update public.business_hours_places place
       set told_about = v_print
     where place.tenant_id = p_tenant_id and place.place = p_place;
  elsif v_place.state in ('same', 'silent') and v_place.told_about is not null then
    update public.erp_notifications notice
       set read_at = clock_timestamp()
     where notice.tenant_id = p_tenant_id
       and notice.type = 'business_hours_differs'
       and notice.entity_type = 'business_hours_place'
       and notice.entity_id = v_entity
       and notice.read_at is null;
    update public.business_hours_places place
       set told_about = null
     where place.tenant_id = p_tenant_id and place.place = p_place;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Lo que anota el servidor
-- ---------------------------------------------------------------------------

create or replace function public.redeem_business_hours_sync(p_tenant_id uuid, p_token text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt() ->> 'role', auth.role(), '');
  v_sync public.business_hours_sync%rowtype;
  v_today date;
begin
  if v_role <> 'service_role' then
    raise exception 'business_hours_requires_service_role' using errcode = '42501';
  end if;
  update public.business_hours_sync sync
     set token_hash = null
   where sync.tenant_id = p_tenant_id
     and sync.lease_until > clock_timestamp()
     and sync.token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning sync.* into v_sync;
  if not found then
    return null;
  end if;
  v_today := (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
  return jsonb_build_object(
    'tenant_id', p_tenant_id,
    'publish', v_sync.publish_due_at is not null,
    'publish_due_at', v_sync.publish_due_at,
    'publish_days', coalesce(v_sync.publish_due_at, v_sync.days_due_at) is not null,
    'days_due_at', v_sync.days_due_at,
    'google_days', v_sync.google_days,
    'today', v_today,
    'week', public.business_hours_erp_week_internal(p_tenant_id),
    -- Los próximos días que el taller cierra, o abre siendo feriado: lo que
    -- Google llama horario especial.
    'days', coalesce((
      select jsonb_agg(jsonb_build_object('day', calendar.day, 'closed', calendar.closed) order by calendar.day)
        from public.workshop_calendar_days calendar
       where calendar.tenant_id = p_tenant_id
         and calendar.day between v_today and v_today + 180), '[]'::jsonb),
    'google_place_id', (select setting.value from public.website_settings setting
      where setting.tenant_id = p_tenant_id and setting.key = 'google_maps_place_id'),
    'google_places_api_key', (select setting.value from public.website_settings setting
      where setting.tenant_id = p_tenant_id and setting.key = 'google_places_api_key'),
    'google_location', (select coalesce(connection.location_name, setting.value)
      from (select 1) as one
      left join public.google_business_connections connection on connection.tenant_id = p_tenant_id
      left join public.website_settings setting
        on setting.tenant_id = p_tenant_id and setting.key = 'business_google_location_id'),
    'whatsapp_number', (select channel.phone_number_id
      from public.whatsapp_channels channel
     where channel.tenant_id = p_tenant_id and channel.is_active
     order by channel.created_at desc limit 1),
    'channels', coalesce((
      select jsonb_object_agg(channel.provider,
               jsonb_build_object('id', channel.id, 'account', channel.external_account_id))
        from public.meta_channels channel
       where channel.tenant_id = p_tenant_id and channel.is_active), '{}'::jsonb));
end;
$$;

create or replace function public.business_hours_note_place(p_tenant_id uuid, p_place text, p_seen jsonb)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt() ->> 'role', auth.role(), '');
  v_erp jsonb;
  v_week jsonb := p_seen -> 'week';
  v_outcome text := coalesce(p_seen ->> 'outcome', '');
  v_state text;
begin
  -- Lo que el servidor vio en un lugar: {outcome: read|failed|unconnected,
  -- week, text, suggested, published, error}. Si calza o no, lo decide la
  -- base: compara los días que el lugar dice con los del ERP.
  if v_role <> 'service_role' then
    raise exception 'business_hours_requires_service_role' using errcode = '42501';
  end if;
  if p_place not in ('google', 'facebook', 'instagram', 'whatsapp')
     or v_outcome not in ('read', 'failed', 'unconnected') then
    raise exception 'business_hours_invalid_note' using errcode = '22023';
  end if;
  v_erp := public.business_hours_erp_week_internal(p_tenant_id);
  v_state := case
    when v_outcome <> 'read' then v_outcome
    when jsonb_typeof(v_week) is distinct from 'object' or v_week = '{}'::jsonb then 'silent'
    when not exists (
      select 1 from jsonb_each(v_week) as said(day, spans)
       where v_erp -> said.day is distinct from said.spans) then 'same'
    else 'different'
  end;

  insert into public.business_hours_places as place (
    tenant_id, place, state, shown_week, shown_text, suggested_text,
    checked_at, published_at, error_code, updated_at
  ) values (
    p_tenant_id, p_place, v_state,
    case when v_outcome = 'read' and jsonb_typeof(v_week) = 'object' then v_week end,
    left(p_seen ->> 'text', 1000), left(p_seen ->> 'suggested', 1000),
    clock_timestamp(),
    case when (p_seen ->> 'published')::boolean then clock_timestamp() end,
    left(p_seen ->> 'error', 120), clock_timestamp()
  )
  on conflict (tenant_id, place) do update
     set state = excluded.state,
         -- Lo que no se pudo leer conserva la última lectura.
         shown_week = case when v_outcome = 'read' then excluded.shown_week else place.shown_week end,
         shown_text = case when v_outcome = 'read' then excluded.shown_text else place.shown_text end,
         suggested_text = case when v_outcome = 'read' then excluded.suggested_text else place.suggested_text end,
         checked_at = excluded.checked_at,
         published_at = coalesce(excluded.published_at, place.published_at),
         error_code = excluded.error_code,
         updated_at = excluded.updated_at;
  perform public.business_hours_tell_internal(p_tenant_id, p_place);
  return v_state;
end;
$$;

create or replace function public.finish_business_hours_sync(p_tenant_id uuid, p_done jsonb)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'business_hours_requires_service_role' using errcode = '42501';
  end if;
  -- {publish_due_at, days_due_at, google_days}: lo que quedó hecho. Lo que
  -- falló no viene, y un cambio que llegó mientras se publicaba trae otra
  -- hora: los dos siguen pendientes.
  update public.business_hours_sync sync
     set checked_at = clock_timestamp(),
         lease_until = null,
         publish_due_at = nullif(sync.publish_due_at, (p_done ->> 'publish_due_at')::timestamptz),
         days_due_at = nullif(sync.days_due_at, (p_done ->> 'days_due_at')::timestamptz),
         google_days = case when jsonb_typeof(p_done -> 'google_days') = 'array'
           then p_done -> 'google_days' else sync.google_days end
   where sync.tenant_id = p_tenant_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Lo que cambia el ERP
-- ---------------------------------------------------------------------------

create or replace function public.business_hours_changed()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if tg_op = 'UPDATE'
     and pg_input_is_valid(coalesce(old.value, ''), 'jsonb')
     and pg_input_is_valid(coalesce(new.value, ''), 'jsonb')
     and public.business_hours_week_internal(old.value::jsonb)
         is not distinct from public.business_hours_week_internal(new.value::jsonb) then
    return null;
  end if;
  if new.tenant_id is null or not pg_input_is_valid(coalesce(new.value, ''), 'jsonb') then
    return null;
  end if;
  -- El WhatsApp del local se cambia en ese teléfono: Meta no deja leerlo ni
  -- escribirlo desde afuera. Queda por confirmar y avisa.
  insert into public.business_hours_places as place (tenant_id, place, state, updated_at)
  values (new.tenant_id, 'whatsapp_shop', 'to_confirm', clock_timestamp())
  on conflict (tenant_id, place) do update
     set state = 'to_confirm', updated_at = excluded.updated_at;
  perform public.business_hours_tell_internal(new.tenant_id, 'whatsapp_shop');
  perform public.business_hours_publish_soon_internal(new.tenant_id);
  return null;
end;
$$;

drop trigger if exists business_hours_changed on public.website_settings;
create trigger business_hours_changed
  after insert or update of value on public.website_settings
  for each row
  when (new.key = 'business_hours_json')
  execute function public.business_hours_changed();

create or replace function public.business_hours_day_changed()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  -- Un día cerrado se publica en Google como horario especial. La pasada de
  -- cada hora lo recoge: una siembra de feriados no llama una vez por día.
  update public.business_hours_sync sync
     set days_due_at = clock_timestamp()
   where sync.tenant_id = coalesce(new.tenant_id, old.tenant_id);
  return null;
end;
$$;

drop trigger if exists business_hours_day_changed on public.workshop_calendar_days;
create trigger business_hours_day_changed
  after insert or delete or update of closed on public.workshop_calendar_days
  for each row
  execute function public.business_hours_day_changed();

-- ---------------------------------------------------------------------------
-- 7. La pantalla
-- ---------------------------------------------------------------------------

create or replace function public.business_hours_board_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null then
    raise exception 'business_hours_not_allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'week', public.business_hours_erp_week_internal(v_tenant_id),
    'words', public.business_hours_words_internal(public.business_hours_erp_week_internal(v_tenant_id)),
    'updated_at', (select setting.updated_at from public.website_settings setting
      where setting.tenant_id = v_tenant_id and setting.key = 'business_hours_json'),
    'can_edit', public.can_edit_tenant_settings(v_tenant_id),
    'enabled', coalesce((select runtime.enabled from public.business_hours_sync_runtime runtime where runtime.singleton), false),
    -- Lo que falló al publicar se reintenta cada hora, sin decir que trabaja.
    'working', coalesce((select sync.lease_until > clock_timestamp()
        or coalesce(sync.publish_due_at > sync.checked_at, sync.publish_due_at is not null)
      from public.business_hours_sync sync where sync.tenant_id = v_tenant_id), false),
    'google_account', (select connection.account_email from public.google_business_connections connection
      where connection.tenant_id = v_tenant_id and connection.vault_secret_id is not null),
    'places', coalesce((
      select jsonb_agg(jsonb_build_object(
               'place', place.place,
               'state', place.state,
               'shown', public.business_hours_words_internal(place.shown_week),
               -- Sólo un lugar que dice la semana entera sirve para copiarlo.
               'whole_week', (select count(*) = 7 from jsonb_object_keys(coalesce(place.shown_week, '{}'::jsonb))),
               'text', place.shown_text,
               'suggested', place.suggested_text,
               'checked_at', place.checked_at,
               'published_at', place.published_at,
               'error', place.error_code)
             order by array_position(array['google', 'facebook', 'instagram', 'whatsapp', 'whatsapp_shop'], place.place))
        from public.business_hours_places place
       where place.tenant_id = v_tenant_id), '[]'::jsonb));
end;
$$;

create or replace function public.save_business_hours_v1(p_hours jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_periods jsonb := public.business_hours_periods_internal(p_hours);
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'business_hours_not_allowed' using errcode = '42501';
  end if;
  if v_periods is null then
    raise exception 'business_hours_unreadable' using errcode = '22023';
  end if;
  insert into public.website_settings as setting (tenant_id, key, value, updated_at)
  values
    (v_tenant_id, 'business_hours_source', 'erp_settings', clock_timestamp()),
    (v_tenant_id, 'business_hours_updated_at', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), clock_timestamp()),
    (v_tenant_id, 'business_hours_json', jsonb_build_object('source', 'erp_settings', 'periods', v_periods)::text, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value, updated_at = excluded.updated_at;
  return public.business_hours_board_v1();
end;
$$;

create or replace function public.business_hours_place_command_v1(p_place text, p_command text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_place public.business_hours_places%rowtype;
begin
  -- use_erp: volver a poner el horario del ERP en ese lugar.
  -- use_place: el horario de ese lugar pasa a ser el del ERP, y el ERP lo
  --   lleva a los demás.
  -- confirm: el WhatsApp del local ya muestra el del ERP.
  -- check: leer ahora qué muestra cada lugar.
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'business_hours_not_allowed' using errcode = '42501';
  end if;
  if p_command = 'check' then
    insert into public.business_hours_sync as sync (tenant_id) values (v_tenant_id)
    on conflict (tenant_id) do update set checked_at = null;
    perform public.dispatch_business_hours_sync(v_tenant_id);
    return public.business_hours_board_v1();
  end if;
  select * into v_place
    from public.business_hours_places place
   where place.tenant_id = v_tenant_id and place.place = p_place
   for update;
  if not found then
    raise exception 'business_hours_unknown_place' using errcode = '22023';
  end if;

  if p_command = 'use_erp' and p_place in ('google', 'facebook', 'whatsapp') then
    perform public.business_hours_publish_soon_internal(v_tenant_id);
  elsif p_command = 'use_place' and p_place in ('google', 'facebook')
        and (select count(*) = 7 from jsonb_object_keys(coalesce(v_place.shown_week, '{}'::jsonb))) then
    perform public.save_business_hours_v1(jsonb_build_object('periods', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'open', jsonb_build_object('day', said.day::integer % 7, 'time', span.value ->> 0),
               'close', jsonb_build_object('day', said.day::integer % 7, 'time', span.value ->> 1))), '[]'::jsonb)
        from jsonb_each(v_place.shown_week) as said(day, spans)
        cross join lateral jsonb_array_elements(said.spans) as span(value))));
  elsif p_command = 'confirm' and p_place = 'whatsapp_shop' then
    update public.business_hours_places place
       set state = 'same',
           shown_week = public.business_hours_erp_week_internal(v_tenant_id),
           checked_at = clock_timestamp(),
           confirmed_by = auth.uid(),
           updated_at = clock_timestamp()
     where place.tenant_id = v_tenant_id and place.place = p_place;
    perform public.business_hours_tell_internal(v_tenant_id, p_place);
  else
    raise exception 'business_hours_invalid_command' using errcode = '22023';
  end if;
  return public.business_hours_board_v1();
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. La cuenta de Google
-- ---------------------------------------------------------------------------

create or replace function public.start_google_business_connection_v1()
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_state text := 'gbp_' || encode(extensions.gen_random_bytes(32), 'hex');
begin
  -- Un permiso de quince minutos y un solo uso para volver desde Google.
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'business_hours_not_allowed' using errcode = '42501';
  end if;
  insert into public.google_business_connections as connection (tenant_id, state_hash, state_actor, state_expires_at)
  values (v_tenant_id, encode(extensions.digest(v_state, 'sha256'), 'hex'), auth.uid(),
          clock_timestamp() + interval '15 minutes')
  on conflict (tenant_id) do update
     set state_hash = excluded.state_hash,
         state_actor = excluded.state_actor,
         state_expires_at = excluded.state_expires_at;
  return v_state;
end;
$$;

create or replace function public.redeem_google_business_state(p_state text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_connection public.google_business_connections%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'business_hours_requires_service_role' using errcode = '42501';
  end if;
  update public.google_business_connections connection
     set state_hash = null, state_expires_at = null
   where connection.state_hash = encode(extensions.digest(coalesce(p_state, ''), 'sha256'), 'hex')
     and connection.state_expires_at > clock_timestamp()
  returning connection.* into v_connection;
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'tenant_id', v_connection.tenant_id,
    'actor', v_connection.state_actor,
    'google_location', (select setting.value from public.website_settings setting
      where setting.tenant_id = v_connection.tenant_id and setting.key = 'business_google_location_id'));
end;
$$;

create or replace function public.store_google_business_connection(
  p_tenant_id uuid, p_actor uuid, p_refresh_token text, p_account_email text, p_location_name text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
declare
  v_secret_id uuid;
  v_name text := 'google_business_refresh_token:' || p_tenant_id::text;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'business_hours_requires_service_role' using errcode = '42501';
  end if;
  if nullif(p_refresh_token, '') is null then
    raise exception 'google_business_refresh_token_missing' using errcode = '22023';
  end if;
  select connection.vault_secret_id into v_secret_id
    from public.google_business_connections connection
   where connection.tenant_id = p_tenant_id
   for update;
  if v_secret_id is null then
    v_secret_id := vault.create_secret(p_refresh_token, v_name, 'Google Business Profile');
  else
    perform vault.update_secret(v_secret_id, p_refresh_token, v_name, 'Google Business Profile');
  end if;
  insert into public.google_business_connections as connection (
    tenant_id, vault_secret_id, account_email, location_name, connected_at, connected_by)
  values (p_tenant_id, v_secret_id, nullif(btrim(p_account_email), ''), nullif(btrim(p_location_name), ''),
          clock_timestamp(), p_actor)
  on conflict (tenant_id) do update
     set vault_secret_id = excluded.vault_secret_id,
         account_email = excluded.account_email,
         location_name = excluded.location_name,
         connected_at = excluded.connected_at,
         connected_by = excluded.connected_by;
  perform public.business_hours_publish_soon_internal(p_tenant_id);
end;
$$;

create or replace function public.get_google_business_refresh_token(p_tenant_id uuid)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, vault, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'business_hours_requires_service_role' using errcode = '42501';
  end if;
  return (
    select secret.decrypted_secret
      from public.google_business_connections connection
      join vault.decrypted_secrets secret on secret.id = connection.vault_secret_id
     where connection.tenant_id = p_tenant_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Quién puede llamar qué
-- ---------------------------------------------------------------------------

revoke all on function public.business_hours_changed() from public, anon, authenticated;
revoke all on function public.business_hours_day_changed() from public, anon, authenticated;
revoke all on function public.business_hours_time_internal(jsonb) from public, anon, authenticated;
revoke all on function public.business_hours_day_internal(jsonb) from public, anon, authenticated;
revoke all on function public.business_hours_periods_internal(jsonb) from public, anon, authenticated;
revoke all on function public.business_hours_week_internal(jsonb) from public, anon, authenticated;
revoke all on function public.business_hours_words_internal(jsonb) from public, anon, authenticated;
revoke all on function public.business_hours_erp_week_internal(uuid) from public, anon, authenticated;
revoke all on function public.business_hours_place_name_internal(text) from public, anon, authenticated;
revoke all on function public.business_hours_tell_internal(uuid, text) from public, anon, authenticated;
revoke all on function public.business_hours_publish_soon_internal(uuid) from public, anon, authenticated;
revoke all on function public.dispatch_business_hours_sync(uuid) from public, anon, authenticated;
revoke all on function public.redeem_business_hours_sync(uuid, text) from public, anon, authenticated;
revoke all on function public.business_hours_note_place(uuid, text, jsonb) from public, anon, authenticated;
revoke all on function public.finish_business_hours_sync(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.redeem_google_business_state(text) from public, anon, authenticated;
revoke all on function public.store_google_business_connection(uuid, uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.get_google_business_refresh_token(uuid) from public, anon, authenticated;
revoke all on function public.business_hours_board_v1() from public, anon;
revoke all on function public.save_business_hours_v1(jsonb) from public, anon;
revoke all on function public.business_hours_place_command_v1(text, text) from public, anon;
revoke all on function public.start_google_business_connection_v1() from public, anon;

-- El disparador que deja una sola forma corre como quien guarda.
grant execute on function public.business_hours_time_internal(jsonb) to authenticated, service_role;
grant execute on function public.business_hours_day_internal(jsonb) to authenticated, service_role;
grant execute on function public.business_hours_periods_internal(jsonb) to authenticated, service_role;
grant execute on function public.business_hours_week_internal(jsonb) to service_role;
grant execute on function public.business_hours_words_internal(jsonb) to service_role;
grant execute on function public.business_hours_erp_week_internal(uuid) to service_role;
grant execute on function public.dispatch_business_hours_sync(uuid) to service_role;
grant execute on function public.redeem_business_hours_sync(uuid, text) to service_role;
grant execute on function public.business_hours_note_place(uuid, text, jsonb) to service_role;
grant execute on function public.finish_business_hours_sync(uuid, jsonb) to service_role;
grant execute on function public.redeem_google_business_state(text) to service_role;
grant execute on function public.store_google_business_connection(uuid, uuid, text, text, text) to service_role;
grant execute on function public.get_google_business_refresh_token(uuid) to service_role;
grant execute on function public.business_hours_board_v1() to authenticated;
grant execute on function public.save_business_hours_v1(jsonb) to authenticated;
grant execute on function public.business_hours_place_command_v1(text, text) to authenticated;
grant execute on function public.start_google_business_connection_v1() to authenticated;

-- ---------------------------------------------------------------------------
-- 10. El ERP pasa a ser el dueño del horario que ya tiene
-- ---------------------------------------------------------------------------

-- Las mismas horas de hoy, en su única forma: cambia quién manda, no el
-- horario, así que no hay nada que avisar ni publicar.
update public.website_settings setting
   set value = setting.value
 where setting.key = 'business_hours_json'
   and pg_input_is_valid(coalesce(setting.value, ''), 'jsonb')
   and public.business_hours_periods_internal(setting.value::jsonb) is not null;

insert into public.website_settings as setting (tenant_id, key, value, updated_at)
select hours.tenant_id, 'business_hours_source', 'erp_settings', clock_timestamp()
  from public.website_settings hours
 where hours.key = 'business_hours_json'
   and hours.tenant_id is not null
   and nullif(btrim(coalesce(hours.value, '')), '') is not null
on conflict (tenant_id, key) do update
   set value = excluded.value, updated_at = excluded.updated_at
 where setting.value is distinct from excluded.value;

do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('vinabike_business_hours_sync', '12 * * * *',
      'select public.dispatch_business_hours_sync();');
  end if;
end
$cron$;

commit;
