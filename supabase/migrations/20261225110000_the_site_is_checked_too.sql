-- La página web también se revisa, y lo publicado se vuelve a mirar
-- (20261225090000, el mismo día).
--
-- El sitio lee el horario del ERP en el pie, Contacto y Nosotros, pero una
-- lámina de la portada lo tiene escrito a mano: con un cambio en el ERP habría
-- quedado diciendo el anterior sin que nadie lo supiera. La pasada lee las
-- páginas publicadas, como las ve un cliente.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.business_hours_places drop constraint business_hours_places_place;
alter table public.business_hours_places add constraint business_hours_places_place
  check (place in ('website', 'google', 'facebook', 'instagram', 'whatsapp', 'whatsapp_shop'));
comment on table public.business_hours_places is
  'Qué horario de atención muestra cada lugar y si calza con el del ERP, que es el que manda (2026-12-25).';

alter table public.business_hours_sync add column if not exists next_look_at timestamptz;
comment on column public.business_hours_sync.next_look_at is
  'Cuándo toca mirar otra vez qué muestra cada lugar: seis horas, o una después de publicar.';
update public.business_hours_sync set next_look_at = checked_at + interval '6 hours' where next_look_at is null;

create or replace function public.business_hours_place_name_internal(p_place text)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select case p_place
    when 'website' then 'La página web'
    when 'google' then 'Google Maps'
    when 'facebook' then 'Facebook'
    when 'instagram' then 'Instagram'
    when 'whatsapp' then 'WhatsApp (avisos)'
    when 'whatsapp_shop' then 'WhatsApp (local)'
  end;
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
  -- Toca cuando el ERP cambió su horario o sus días cerrados, y cuando vence
  -- la próxima mirada: si otro lugar cambió por su cuenta.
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
            or sync.next_look_at is null
            or sync.next_look_at <= clock_timestamp())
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
    'site_url', (select nullif(btrim(setting.value), '') from public.website_settings setting
      where setting.tenant_id = p_tenant_id and setting.key = 'store_url'),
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
  if p_place not in ('website', 'google', 'facebook', 'instagram', 'whatsapp')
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
  -- hora: los dos siguen pendientes. Después de publicar se mira de nuevo en
  -- una hora: Google revisa el cambio y la página web demora en armarse.
  update public.business_hours_sync sync
     set checked_at = clock_timestamp(),
         next_look_at = clock_timestamp()
           + case when sync.publish_due_at is null then interval '6 hours' else interval '1 hour' end,
         lease_until = null,
         publish_due_at = nullif(sync.publish_due_at, (p_done ->> 'publish_due_at')::timestamptz),
         days_due_at = nullif(sync.days_due_at, (p_done ->> 'days_due_at')::timestamptz),
         google_days = case when jsonb_typeof(p_done -> 'google_days') = 'array'
           then p_done -> 'google_days' else sync.google_days end
   where sync.tenant_id = p_tenant_id;
end;
$$;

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
             order by array_position(array['website', 'google', 'facebook', 'instagram', 'whatsapp', 'whatsapp_shop'], place.place))
        from public.business_hours_places place
       where place.tenant_id = v_tenant_id), '[]'::jsonb));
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
    on conflict (tenant_id) do update set next_look_at = null;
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

commit;
