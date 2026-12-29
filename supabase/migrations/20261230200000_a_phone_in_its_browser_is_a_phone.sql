-- Un celular que usa el ERP desde su navegador también es un celular.
--
-- Un iPhone entra al ERP por la página web, sin la app (dueño, 2026-12-26). «Seguir en el celular»
-- sólo conocía la app: al leer el código decía «Código vencido», y aunque se hubiera vinculado no
-- había a dónde mandarle la tarea. El 2026-12-29 dos bicis entraron sin foto por eso.
--
-- · `phone_links.in_browser`: ese celular se vinculó desde su navegador. Quien lo usa es quien lo
--   vinculó, porque ahí no hay una app que diga con qué cuenta está.
-- · `web_push_devices.phone_name`: ese navegador es de un teléfono, y cómo se llama. Nulo en un
--   computador. Un iPhone guarda aparte lo de Safari, que es donde abre un código leído con la cámara,
--   y lo de la página de la pantalla de inicio, que es la que recibe avisos: por eso a un vínculo de
--   navegador se le avisa por la persona y no por el aparato.
-- · `rings`: si a ese celular le llega la notificación. Si no, el computador muestra el código al tiro.
--
-- Recuperación: con `in_browser` y `phone_name` vacíos todo responde como antes.
-- Ver supabase/tests/a_computer_and_a_phone_are_linked.sql y bike-photo-intake-contract.md.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.phone_links add column in_browser boolean not null default false;
comment on column public.phone_links.in_browser is
  'El celular se vinculó desde su navegador, sin la app (20261230200000).';
alter table public.web_push_devices add column phone_name text check (char_length(phone_name) between 1 and 60);
comment on column public.web_push_devices.phone_name is
  'El teléfono de ese navegador; nulo en un computador (20261230200000).';

-- Los teléfonos donde a alguien le suena una tarea que le pasan: con la app, o con la página en la
-- pantalla de inicio.
create function public.staff_phones_internal(p_shop uuid)
returns table (user_id uuid, name text, seen_at timestamptz)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select token.user_id, btrim(token.device_name), token.updated_at
    from public.user_fcm_tokens token
    join public.user_profiles person on person.user_id = token.user_id and person.tenant_id = p_shop and person.is_active
   where token.device_type in ('android', 'ios') and nullif(btrim(token.device_name), '') is not null
     and token.updated_at > clock_timestamp() - interval '45 days'
  union all
  select device.user_id, device.phone_name, device.updated_at
    from public.web_push_devices device
    join public.user_profiles person on person.user_id = device.user_id and person.tenant_id = p_shop and person.is_active
   where device.tenant_id = p_shop and device.phone_name is not null
     and device.updated_at > clock_timestamp() - interval '45 days'
$$;

-- Quién usa hoy el celular de un vínculo, y si le suena. Sin nadie, no se le puede mandar nada.
create function public.phone_link_today_internal(p_link public.phone_links, out person uuid, out rings boolean)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select who.person,
         who.person is not null
           and (not p_link.in_browser or exists (select from public.staff_phones_internal(p_link.tenant_id) phone where phone.user_id = who.person))
    from (select case when p_link.in_browser
                      then (select profile.user_id from public.user_profiles profile
                             where profile.user_id = p_link.linked_by and profile.tenant_id = p_link.tenant_id and profile.is_active)
                      else public.phone_link_person_internal(p_link.tenant_id, p_link.phone_key) end as person) who
$$;

create or replace function public.phone_link_json_internal(p_link public.phone_links)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'id', p_link.id, 'computerKey', p_link.computer_key, 'computerName', p_link.computer_name,
    'phoneKey', p_link.phone_key, 'phoneName', p_link.phone_name, 'opens', p_link.opens,
    'linkedAt', p_link.linked_at, 'person', today.person, 'rings', today.rings,
    'personName', (
      select coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                      nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1))
        from public.user_profiles profile
        left join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = p_link.tenant_id
        left join auth.users account on account.id = profile.user_id
       where profile.user_id = today.person and profile.tenant_id = p_link.tenant_id))
    from public.phone_link_today_internal(p_link) today
$$;

-- `p_browser`: lo leyó el navegador del celular, que nunca se abre solo.
drop function public.phone_link_accept_v1(uuid, uuid, text, boolean);
create function public.phone_link_accept_v1(
  p_id uuid, p_phone uuid, p_name text, p_opens boolean default false, p_browser boolean default false)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.phone_links%rowtype;
begin
  select * into mine from public.phone_links l where l.id = p_id and l.tenant_id = shop and l.ended_at is null for update;
  -- Leerlo otra vez con el mismo celular no es un error.
  if mine.linked_at is not null and mine.phone_key = p_phone then
    return public.phone_link_json_internal(mine);
  end if;
  if mine.id is null or mine.linked_at is not null or mine.created_at < clock_timestamp() - interval '10 minutes' then
    return jsonb_build_object('error', 'code_expired');
  end if;
  if p_phone is null or p_phone = mine.computer_key then
    return jsonb_build_object('error', 'same_device');
  end if;
  update public.phone_links l set ended_at = clock_timestamp()
   where l.tenant_id = shop and l.computer_key = mine.computer_key and l.phone_key = p_phone
     and l.linked_at is not null and l.ended_at is null;
  update public.phone_links l
     set phone_key = p_phone, phone_name = left(coalesce(nullif(btrim(p_name), ''), 'Celular'), 60),
         linked_by = auth.uid(), linked_at = clock_timestamp(),
         in_browser = coalesce(p_browser, false), opens = coalesce(p_opens, false) and not coalesce(p_browser, false)
   where l.id = mine.id returning * into mine;
  return public.phone_link_json_internal(mine);
end
$$;

create or replace function public.phone_handoff_targets_v2()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  far uuid := public.agent_today_owner_internal(shop);
begin
  return (
    select coalesce(jsonb_agg(jsonb_build_object('userId', phone.user_id, 'name', phone.name, 'device', phone.device,
                                                 'mine', phone.mine, 'away', phone.away)
                              order by not phone.mine, phone.away, phone.name), '[]'::jsonb)
      from (
        select distinct on (person.user_id) person.user_id,
               coalesce(nullif(btrim(concat_ws(' ', worker.first_name, worker.last_name)), ''),
                        nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''), split_part(account.email, '@', 1), 'Equipo') as name,
               rung.name as device,
               person.user_id = auth.uid() as mine,
               person.user_id is distinct from auth.uid() and person.user_id is not distinct from far as away
          from public.staff_phones_internal(shop) rung
          join public.user_profiles person on person.user_id = rung.user_id and person.tenant_id = shop
          left join public.employees worker on worker.id = person.employee_id and worker.tenant_id = shop
          left join auth.users account on account.id = person.user_id
         order by person.user_id, rung.seen_at desc) phone);
end
$$;

create or replace function public.phone_handoff_start_v1(
  p_id uuid, p_to_user uuid, p_bike_id uuid default null, p_customer_id uuid default null,
  p_can_review boolean default false, p_job_bike_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  mine public.phone_handoffs%rowtype;
  bike uuid := p_bike_id;
  customer uuid := p_customer_id;
begin
  select * into mine from public.phone_handoffs h where h.id = p_id;
  if found then
    if mine.tenant_id <> shop then
      raise exception 'bike_photo_forbidden' using errcode = '42501';
    end if;
    return public.phone_handoff_json_internal(mine);
  end if;
  if not exists (
       select from jsonb_array_elements(public.phone_handoff_targets_v2()) phone
        where phone ->> 'userId' = p_to_user::text)
     -- El que se vinculó desde su navegador la abre con el código, aunque no le suene.
     and not exists (
       select from public.phone_links l cross join lateral public.phone_link_today_internal(l) today
        where l.tenant_id = shop and l.in_browser and l.linked_at is not null and l.ended_at is null
          and today.person = p_to_user) then
    return jsonb_build_object('error', 'no_phone');
  end if;
  if p_job_bike_id is not null then
    select b.bike_id, j.customer_id into bike, customer
      from public.mechanic_job_bikes b join public.mechanic_jobs j on j.id = b.job_id and j.tenant_id = b.tenant_id
     where b.id = p_job_bike_id and b.tenant_id = shop and b.bike_id = coalesce(p_bike_id, b.bike_id);
    if not found then
      return jsonb_build_object('error', 'job_not_found');
    end if;
  end if;
  if p_id is null or bike is null then
    return jsonb_build_object('error', 'bike_not_found');
  end if;
  if customer is not null and not exists (
       select from public.customers c where c.id = customer and c.tenant_id = shop) then
    return jsonb_build_object('error', 'customer_not_found');
  end if;
  if (select count(*) from public.phone_handoffs h
       where h.created_by = auth.uid() and h.created_at > clock_timestamp() - interval '1 hour') >= 40 then
    return jsonb_build_object('error', 'too_many');
  end if;
  update public.phone_handoffs h set state = 'back', moved_at = clock_timestamp()
   where h.tenant_id = shop and h.bike_id = bike and h.state not in ('done', 'back');
  insert into public.phone_handoffs (id, tenant_id, created_by, to_user, kind, bike_id, customer_id, can_review, job_bike_id)
  values (p_id, shop, auth.uid(), p_to_user, case when p_job_bike_id is null then 'bike_photo' else 'quick_review' end,
          bike, customer, p_can_review, p_job_bike_id)
  returning * into mine;
  perform public.phone_handoff_ring_internal(shop, mine.id);
  return public.phone_handoff_json_internal(mine);
end
$$;

create or replace function public.phone_handoff_start_v2(
  p_id uuid, p_to_user uuid default null, p_bike_id uuid default null, p_customer_id uuid default null,
  p_can_review boolean default false, p_job_bike_id uuid default null, p_link_id uuid default null)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
  person uuid := p_to_user;
  answer jsonb;
begin
  if p_link_id is not null then
    select today.person into person
      from public.phone_links l cross join lateral public.phone_link_today_internal(l) today
     where l.id = p_link_id and l.tenant_id = shop and l.linked_at is not null and l.ended_at is null;
    if person is null then
      return jsonb_build_object('error', 'no_phone');
    end if;
  end if;
  answer := public.phone_handoff_start_v1(p_id, person, p_bike_id, p_customer_id, p_can_review, p_job_bike_id);
  -- El aviso sale cuando esto termina: ya va a leer a qué aparato es.
  if p_link_id is not null and answer ->> 'error' is null then
    update public.phone_handoffs h set link_id = p_link_id where h.id = p_id and h.tenant_id = shop and h.link_id is null;
  end if;
  return answer;
end
$$;

create or replace function public.phone_handoff_waiting_v1(p_device_key uuid default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  shop uuid := public.bike_photo_shop_internal();
begin
  return (
    select public.phone_handoff_json_internal(h)
      from public.phone_handoffs h
      left join public.phone_links l on l.id = h.link_id and l.tenant_id = h.tenant_id
     where h.tenant_id = shop and h.to_user = auth.uid() and h.state = 'sent'
       and h.created_at > clock_timestamp() - interval '10 minutes'
       and case when h.link_id is null then h.created_by = h.to_user
                -- El navegador no dice cuál es: Safari y la pantalla de inicio son dos.
                when l.in_browser then l.ended_at is null
                else l.phone_key = p_device_key and l.opens and l.ended_at is null end
     order by h.created_at desc
     limit 1);
end
$$;

-- El navegador cuenta si es de un teléfono.
drop function public.save_web_push_device_v1(text, text, text, text, uuid);
create function public.save_web_push_device_v1(
  p_endpoint text, p_p256dh text, p_auth text, p_origin text, p_device_key uuid default null, p_phone_name text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  shop uuid := public.user_tenant_id();
begin
  if not exists (select from public.user_profiles person
                  where person.user_id = me and person.tenant_id = shop and person.is_active is true) then
    raise exception 'web_push_forbidden' using errcode = '42501';
  end if;
  insert into public.web_push_devices as device (endpoint, tenant_id, user_id, p256dh, auth, origin, device_key, phone_name)
  values (p_endpoint, shop, me, p_p256dh, p_auth, p_origin, p_device_key, left(nullif(btrim(p_phone_name), ''), 60))
  on conflict (endpoint) do update
     set tenant_id = excluded.tenant_id, user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth,
         origin = excluded.origin, device_key = excluded.device_key, phone_name = excluded.phone_name,
         updated_at = clock_timestamp();
  -- La dirección anterior de este mismo navegador, y las que sobran de diez.
  delete from public.web_push_devices old
   where old.endpoint <> p_endpoint
     and (old.device_key = p_device_key
          or old.endpoint in (select mine.endpoint from public.web_push_devices mine
                               where mine.user_id = me order by mine.updated_at desc offset 10));
end
$$;

create or replace function public.notice_devices_v1(p_tenant_id uuid, p_user_ids uuid[], p_route text default null)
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
  -- El nombre lo trae sólo un teléfono.
  select people.user_id, 'browser', device.endpoint, device.p256dh, device.auth, device.origin,
         'web', device.phone_name, device.device_key, device.updated_at, people.rings_until
    from people join public.web_push_devices device on device.user_id = people.user_id and device.tenant_id = p_tenant_id
$$;

revoke all on function public.staff_phones_internal(uuid), public.phone_link_today_internal(public.phone_links),
  public.phone_link_accept_v1(uuid, uuid, text, boolean, boolean),
  public.save_web_push_device_v1(text, text, text, text, uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.phone_link_accept_v1(uuid, uuid, text, boolean, boolean),
  public.save_web_push_device_v1(text, text, text, text, uuid, text) to authenticated;

notify pgrst, 'reload schema';
commit;
