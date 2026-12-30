-- El computador del taller sabe quién lo está usando.
--
-- El dueño, 2026-12-29: «para que no quede conectado siempre la sesión de [quien administra]… que le ofrezca en el
-- momento cerrar el turno y cerrar la sesión para hacer el cambio de turno… que pueda autenticar con huella en su
-- celular, y eso le inicie sesión rápidamente en el desktop».
--
-- - Un equipo se marca una vez como del taller (`shop_computers`) y guarda un secreto que inventa él; aquí queda sólo
--   su huella. Sin el secreto no se puede pedir una entrada, tampoco con una sesión buena desde otro equipo. Con él,
--   la pantalla de entrada funciona aunque no haya quedado ninguna sesión abierta.
-- - Entrar (`shop_sign_ins`): el computador la pide para una persona; ella la confirma en su teléfono, con el número
--   que ve en la pantalla y su huella; el computador la cobra. Una vez, para ese equipo, y vence al minuto de que la
--   pantalla deja de esperar. La firma del teléfono la comprueba la función `shift-session`, nunca la app, y el
--   ingreso se crea recién al cobrar: aquí no queda nada que sirva para entrar.
-- - Quien ya entró hoy (`shop_computer_people`) vuelve con un toque hasta que marca su salida o termina el día. Ahí
--   se cierra esa sesión y no las de su teléfono.
-- - El reloj control de ese equipo (`shop_clock_v1`) marca a cualquiera del taller, con la cuenta que esté o sin
--   ninguna: es el mismo aparato de siempre.
--
-- Todo con `company_settings.shift_session_mode = 'on'`; con cualquier otra cosa nada de esto contesta.
--
-- Contrato: docs/architecture/quien-usa-el-computador.md. Prueba: supabase/tests/the_shop_computer_knows_who_uses_it.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231090000_the_shop_computer_knows_who_uses_it.sql

begin;

set local lock_timeout = '3s';

-- ---------------------------------------------------------------- Tablas

create table public.shop_computers (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  -- El número de esa instalación de la app (`DeviceIdentity.key`). No es un secreto.
  computer_key uuid not null,
  name text not null check (char_length(name) between 1 and 60),
  -- La huella del secreto. Nula en un equipo anotado que todavía no la dice.
  secret_hash bytea check (octet_length(secret_hash) = 32),
  added_by uuid,
  added_at timestamptz not null default clock_timestamp(),
  ended_at timestamptz,
  -- Con qué cuenta está, desde cuándo y cómo entró.
  user_id uuid,
  user_since timestamptz,
  user_how text check (user_how in ('phone', 'touch', 'password', 'kept')),
  -- La última vez que esa persona se confirmó mientras la usaba. Un toque no confirma.
  confirmed_at timestamptz,
  -- Cerrado: la pantalla de entrada tapa todo.
  closed_at timestamptz,
  closed_by uuid
);
create unique index shop_computers_one on public.shop_computers (tenant_id, computer_key) where ended_at is null;
create index shop_computers_by_key on public.shop_computers (computer_key) where ended_at is null;
comment on table public.shop_computers is
  'Los computadores del taller y con qué cuenta está cada uno (20261231090000).';

create table public.person_phone_keys (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null,
  -- `passkey`: la del navegador del teléfono. `android`: la del almacén seguro de la app.
  kind text not null check (kind in ('passkey', 'android')),
  credential_id text not null check (char_length(credential_id) between 16 and 1400),
  -- Pública: con ella se comprueba una firma, no se hace.
  public_key bytea not null check (octet_length(public_key) between 32 and 2048),
  sign_count bigint not null default 0,
  phone_name text check (char_length(phone_name) between 1 and 60),
  added_at timestamptz not null default clock_timestamp(),
  used_at timestamptz,
  removed_at timestamptz,
  removed_by uuid
);
create unique index person_phone_keys_one on public.person_phone_keys (credential_id) where removed_at is null;
create index person_phone_keys_by_person on public.person_phone_keys (tenant_id, user_id);
comment on table public.person_phone_keys is
  'La llave pública del teléfono con que cada persona confirma que es ella (20261231090000). La huella no sale del teléfono.';

create table public.shop_sign_ins (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  computer_id uuid not null references public.shop_computers(id) on delete cascade,
  user_id uuid not null,
  -- La cuenta que estaba abierta cuando se pidió. Nula: ninguna.
  asked_by uuid,
  -- `enter`: abrir su cuenta. `confirm`: ya está abierta y va a ver algo delicado.
  kind text not null default 'enter' check (kind in ('enter', 'confirm')),
  number smallint not null check (number between 10 and 99),
  choices smallint[] not null check (cardinality(choices) = 3 and number = any (choices)),
  challenge bytea not null check (octet_length(challenge) = 32),
  -- La huella de lo que el computador muestra al cobrar.
  claim_hash bytea not null check (octet_length(claim_hash) = 32),
  state text not null default 'asked' check (state in ('asked', 'approved', 'used', 'refused', 'expired')),
  refused_why text check (refused_why in ('person', 'number', 'proof')),
  key_id uuid references public.person_phone_keys(id) on delete set null,
  asked_at timestamptz not null default clock_timestamp(),
  -- Mientras la pantalla espera, avanza. Nunca más de diez minutos en total.
  expires_at timestamptz not null default clock_timestamp() + interval '60 seconds',
  moved_at timestamptz,
  -- Cuántos teléfonos sonaron.
  rang integer check (rang >= 0),
  check ((state = 'refused') = (refused_why is not null)),
  check (expires_at <= asked_at + interval '10 minutes')
);
create index shop_sign_ins_by_person on public.shop_sign_ins (user_id, asked_at desc);
create index shop_sign_ins_by_computer on public.shop_sign_ins (computer_id, asked_at desc);
comment on table public.shop_sign_ins is
  'Una entrada pedida por un computador del taller y confirmada en el teléfono de esa persona (20261231090000). No guarda nada que sirva para entrar.';

create table public.shop_computer_people (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  computer_id uuid not null references public.shop_computers(id) on delete cascade,
  user_id uuid not null,
  -- La sesión que tiene en ese equipo: es la única que se cierra cuando se va.
  session_id uuid not null,
  entered_at timestamptz not null default clock_timestamp(),
  used_at timestamptz not null default clock_timestamp(),
  until timestamptz not null,
  ended_at timestamptz,
  ended_why text check (ended_why in ('left', 'day', 'out', 'again', 'closed')),
  check ((ended_at is null) = (ended_why is null))
);
create unique index shop_computer_people_one on public.shop_computer_people (computer_id, user_id) where ended_at is null;
comment on table public.shop_computer_people is
  'Quién ya entró hoy en cada computador del taller y vuelve con un toque (20261231090000).';

create table public.shop_computer_events (
  id bigint generated always as identity primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  computer_id uuid not null references public.shop_computers(id) on delete cascade,
  at timestamptz not null default clock_timestamp(),
  what text not null check (what in ('added', 'removed', 'asked', 'refused', 'entered', 'confirmed', 'left', 'closed')),
  -- De quién es la cuenta de la que se habla, y cuál estaba abierta cuando pasó.
  user_id uuid,
  by_user uuid,
  how text check (how in ('phone', 'touch', 'password', 'kept')),
  sign_in_id uuid
);
create index shop_computer_events_entered on public.shop_computer_events (tenant_id, user_id, at desc) where what = 'entered';
create index shop_computer_events_by_computer on public.shop_computer_events (computer_id, at desc);
comment on table public.shop_computer_events is
  'Quién entró en cada computador del taller, cómo y cuándo (20261231090000).';

alter table public.shop_computers enable row level security;
alter table public.person_phone_keys enable row level security;
alter table public.shop_sign_ins enable row level security;
alter table public.shop_computer_people enable row level security;
alter table public.shop_computer_events enable row level security;
revoke all on public.shop_computers, public.person_phone_keys, public.shop_sign_ins, public.shop_computer_people,
  public.shop_computer_events from public, anon, authenticated, service_role;

-- El teléfono de esa persona se entera al tiro de que la están esperando, si tiene el ERP abierto. El aviso lleva el
-- número de la fila y de quién es; nada más.
create trigger table_changes_broadcast_insert after insert on public.shop_sign_ins
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes('user:user_id');
create trigger table_changes_broadcast_update after update on public.shop_sign_ins
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes('user:user_id');

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Entrar en el computador del taller es de ese equipo y de ese día: se rehace con el teléfono.',
       array['shop_computers', 'person_phone_keys', 'shop_sign_ins', 'shop_computer_people', 'shop_computer_events']),$more$);
end
$policy$;

-- ---------------------------------------------------------------- Por dentro

create function public.shift_session_on_internal(p_tenant uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select exists (select from public.company_settings s
                  where s.tenant_id = p_tenant and s.key = 'shift_session_mode' and lower(btrim(s.value)) = 'on')
$$;

-- El computador que llama, si sabe su secreto. Vale sin sesión: la pantalla de entrada no depende de que haya quedado
-- una abierta. De quién es la sesión lo mira cada función que la usa.
create function public.shop_computer_mine_internal(p_key uuid, p_secret text)
returns public.shop_computers language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers%rowtype;
begin
  select * into mine from public.shop_computers c
   where c.computer_key = p_key and c.ended_at is null and p_secret is not null
     and c.secret_hash = sha256(convert_to(p_secret, 'utf8')) and public.shift_session_on_internal(c.tenant_id);
  if mine.id is null then
    raise exception 'shop_computer_unknown' using errcode = '42501';
  end if;
  return mine;
end
$$;

-- La cuenta sirve hoy: activa, del taller, con su persona activa.
create function public.shop_account_works_internal(p_tenant uuid, p_user uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'public', 'auth', 'pg_temp' as $$
  select exists (
    select from public.user_profiles profile
      join auth.users account on account.id = profile.user_id
      left join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = profile.tenant_id
     where profile.tenant_id = p_tenant and profile.user_id = p_user and profile.is_active is true
       and (worker.id is null or worker.status = 'active')
       and (account.banned_until is null or account.banned_until <= statement_timestamp())
       and account.deleted_at is null and nullif(btrim(account.email), '') is not null
       and coalesce(account.raw_app_meta_data ->> 'account_type', '') in ('erp_owner', 'erp_staff'))
$$;

create function public.shop_first_name_internal(p_tenant uuid, p_user uuid)
returns text language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select split_part(public.erp_actor_display_name(p_user, p_tenant), ' ', 1)
$$;

-- Cuándo se fue esa cuenta, si marcó su salida después de [p_since] y no ha vuelto a entrar.
create function public.shop_person_left_internal(p_tenant uuid, p_user uuid, p_since timestamptz)
returns timestamptz language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select max(gone.check_out)
    from public.user_profiles owner
    join public.attendances gone on gone.tenant_id = p_tenant and gone.employee_id = owner.employee_id and gone.check_out > p_since
   where owner.tenant_id = p_tenant and owner.user_id = p_user
     and not exists (select from public.attendances back
                      where back.tenant_id = p_tenant and back.employee_id = owner.employee_id and back.check_out is null
                        and back.check_in >= gone.check_out)
$$;

-- Hasta cuándo vale haber entrado: el día del taller termina a las cuatro de la mañana.
create function public.shop_day_ends_internal(p_tenant uuid, p_now timestamptz)
returns timestamptz language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select (((p_now at time zone zone.z) - interval '4 hours')::date + 1 + time '04:00') at time zone zone.z
    from (select public.workshop_time_zone_internal(p_tenant) as z) zone
$$;

-- Cerca del horario: desde una hora antes de abrir hasta una después de cerrar.
create function public.shop_open_around_internal(p_tenant uuid, p_at timestamptz)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select exists (
    select from (select (p_at at time zone public.workshop_time_zone_internal(p_tenant))::date as today) day
      cross join lateral public.workshop_open_periods_internal(p_tenant, day.today, day.today) open
     where p_at between open.opens_at - interval '1 hour' and open.closes_at + interval '1 hour')
$$;

-- Se abre como quedó con la cuenta que estaba al cerrar, o con la que había cuando se marcó el equipo y nadie ha
-- entrado. Cerca del horario, y después de haber intentado entrar.
create function public.shop_computer_keeps_internal(p_computer public.shop_computers, p_user uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select (p_computer.user_id = p_user and p_computer.closed_at is not null
          or p_computer.user_id is null and not exists (select from public.shop_computer_events e where e.computer_id = p_computer.id and e.what = 'entered'))
     and exists (select from public.shop_sign_ins s where s.computer_id = p_computer.id and s.kind = 'enter' and s.state <> 'used'
                  and s.asked_at > clock_timestamp() - interval '15 minutes')
     and public.shop_open_around_internal(p_computer.tenant_id, clock_timestamp())
$$;

-- Termina lo de una persona en un computador y cierra ESA sesión en el servidor. La de su teléfono sigue.
create function public.shop_computer_end_person_internal(p_person uuid, p_why text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'auth', 'pg_temp' as $$
declare
  gone public.shop_computer_people%rowtype;
begin
  update public.shop_computer_people p set ended_at = clock_timestamp(), ended_why = p_why
   where p.id = p_person and p.ended_at is null returning * into gone;
  if gone.id is null then
    return;
  end if;
  delete from auth.sessions s where s.id = gone.session_id and s.user_id = gone.user_id;
  if p_why <> 'again' then
    insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user)
    values (gone.tenant_id, gone.computer_id, 'left', gone.user_id, auth.uid());
  end if;
end
$$;

-- La gente del taller, para la pantalla de entrada y el reloj control. Nombre, foto y horas: ni sueldo ni correo.
create function public.shop_crew_json_internal(p_tenant uuid, p_now timestamptz)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with team as materialized (
    select t.value as person from jsonb_array_elements(public.agent_today_team_internal(p_tenant, null, p_now) -> 'people') t
  ), day as materialized (
    select (p_now at time zone zone.z)::date as today, zone.z from (select public.workshop_time_zone_internal(p_tenant) as z) zone
  ), workers as materialized (
    select worker.id, btrim(worker.first_name) as first_name, nullif(btrim(worker.job_title), '') as job_title,
           btrim(concat_ws(' ', nullif(btrim(worker.first_name), ''), nullif(btrim(worker.last_name), ''))) as name,
           nullif(btrim(worker.photo_url), '') as photo,
           (select team.person from team where team.person ->> 'employee_id' = worker.id::text) as person
      from public.employees worker
     where worker.tenant_id = p_tenant and worker.status = 'active'
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'employee_id', workers.id, 'first_name', workers.first_name, 'name', workers.name, 'job_title', workers.job_title, 'photo', workers.photo,
           -- Sin cuenta, marca y no puede entrar.
           'user_id', case when public.shop_account_works_internal(p_tenant, (workers.person ->> 'user_id')::uuid) then workers.person ->> 'user_id' end,
           'key', nullif(exists (select from public.person_phone_keys k
                                  where k.tenant_id = p_tenant and k.user_id = (workers.person ->> 'user_id')::uuid and k.removed_at is null), false),
           'since', inside.check_in, 'left', case when inside.check_in is null then today_marks.went end,
           'comes', workers.person #> '{days,0}', 'remote', workers.person -> 'remote'))
           order by inside.check_in is null, coalesce(workers.person -> 'remote' = 'true'::jsonb, false),
                    workers.person #>> '{days,0,from}' nulls last, workers.name), '[]'::jsonb)
    from workers cross join day
    left join lateral (
      select a.check_in from public.attendances a
       where a.tenant_id = p_tenant and a.employee_id = workers.id and a.status = 'ongoing' and a.check_out is null
       order by a.check_in desc limit 1) inside on true
    left join lateral (
      select max(a.check_out) as went from public.attendances a
       where a.tenant_id = p_tenant and a.employee_id = workers.id and a.check_out is not null
         and (a.check_in at time zone day.z)::date = day.today) today_marks on true
$$;

-- Lo que la app necesita saber de este computador.
create function public.shop_computer_json_internal(p_computer uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select jsonb_build_object('mode', 'on', 'shop', true, 'known', true, 'id', c.id, 'name', c.name,
    'shop_name', (select nullif(btrim(t.shop_name), '') from public.tenants t where t.id = c.tenant_id),
    'opens', hours.opens, 'closes', hours.closes,
    -- Si esta sesión puede abrir como quedó, sin que nadie se confirme.
    'keeps', coalesce(auth.uid() is not null and public.shop_computer_keeps_internal(c, auth.uid()), false),
    'person', case when c.user_id is not null then jsonb_strip_nulls(jsonb_build_object(
        'user_id', c.user_id, 'employee_id', at_desk.who #> '{account,employee_id}', 'name', public.shop_first_name_internal(c.tenant_id, c.user_id),
        'since', c.user_since, 'how', c.user_how, 'confirmed_at', c.confirmed_at,
        -- La cuenta es de alguien que se fue, o que no ha llegado, y hay otra persona.
        'away', nullif((at_desk.who ->> 'away')::boolean, false),
        'left', public.shop_person_left_internal(c.tenant_id, c.user_id, c.user_since))) end,
    -- La sesión que llama es la de esa persona en este equipo.
    'mine', coalesce(c.user_id = auth.uid() and exists (
        select from public.shop_computer_people p where p.computer_id = c.id and p.user_id = c.user_id and p.ended_at is null
           and p.session_id::text = auth.jwt() ->> 'session_id'), false),
    'closed', case when c.closed_at is not null or c.user_id is null then jsonb_strip_nulls(jsonb_build_object(
        'at', c.closed_at, 'by', public.shop_first_name_internal(c.tenant_id, c.closed_by))) end,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('user_id', p.user_id, 'since', p.entered_at,
                                 'name', public.shop_first_name_internal(p.tenant_id, p.user_id)) order by p.entered_at), '[]'::jsonb)
                 from public.shop_computer_people p
                where p.computer_id = c.id and p.ended_at is null and p.until > now()),
    'crew', public.shop_crew_json_internal(c.tenant_id, now()))
    from public.shop_computers c
    -- La hora del reloj y no la de la transacción: quien acaba de entrar en ésta misma ya está.
    cross join lateral (select public.shop_person_at_internal(c.tenant_id, c.user_id, clock_timestamp(), false) as who) at_desk
    cross join lateral (
      select min(open.opens_at) as opens, max(open.closes_at) as closes
        from (select (clock_timestamp() at time zone public.workshop_time_zone_internal(c.tenant_id))::date as today) day
        cross join lateral public.workshop_open_periods_internal(c.tenant_id, day.today, day.today) open) hours
   where c.id = p_computer
$$;

-- Hace sonar el teléfono. Que falle no detiene nada: en la pantalla está el código, y el pedido espera en el ERP.
create function public.shop_sign_in_ring_internal(p_tenant uuid, p_id uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  host text := public.bike_portrait_host_internal();
  secret text;
begin
  select s.decrypted_secret into secret from vault.decrypted_secrets s
   where s.name = 'push_notification_webhook_secret' and nullif(s.decrypted_secret, '') is not null
   order by s.created_at desc limit 1;
  if secret is null or host is null then
    return;
  end if;
  perform net.http_post(
    url := host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', secret),
    body := jsonb_build_object('type', 'SHOP_SIGN_IN', 'table', 'shop_sign_ins', 'schema', 'public',
                               'record', jsonb_build_object('id', p_id, 'tenant_id', p_tenant)),
    timeout_milliseconds := 5000);
exception when others then
  raise warning 'shop sign in ring: %', sqlstate;
end
$$;

-- Un aviso para la dueña de una cuenta. Que falle no detiene nada.
create function public.shop_account_notice_internal(p_tenant uuid, p_user uuid, p_type text, p_title text, p_body text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  notice uuid;
begin
  insert into public.erp_notifications (tenant_id, type, title, body, route, entity_type, entity_id, severity, recipient_user_id, occurred_at)
  values (p_tenant, p_type, p_title, p_body, '/settings/profile', 'shop_computer', gen_random_uuid(), 'info', p_user, clock_timestamp())
  returning id into notice;
  if notice is not null then
    perform public.ring_erp_notice_internal(p_tenant, notice);
  end if;
exception when others then
  raise warning 'shop account notice: %', sqlstate;
end
$$;

-- ---------------------------------------------------------------- El computador

-- Lo primero que pregunta la app al abrir. Sin interruptor, o si no es un equipo del taller, no cambia nada.
create function public.shop_computer_v1(p_key uuid, p_secret text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  mine public.shop_computers%rowtype;
  old uuid;
begin
  if p_secret is not null then
    begin
      mine := public.shop_computer_mine_internal(p_key, p_secret);
    exception when insufficient_privilege then
      mine := null;
    end;
  end if;
  if mine.id is null then
    -- Sin el secreto, sólo a alguien del taller se le dice si este equipo está anotado.
    if shop is null or not public.shift_session_on_internal(shop) then
      return jsonb_build_object('mode', 'off');
    end if;
    return coalesce(
      (select jsonb_build_object('mode', 'on', 'shop', true, 'known', false, 'new', c.secret_hash is null)
         from public.shop_computers c where c.tenant_id = shop and c.computer_key = p_key and c.ended_at is null),
      jsonb_build_object('mode', 'on', 'shop', false));
  end if;
  -- Lo de ayer termina aquí. La sesión de quien quedó en la pantalla sigue tapada: es lo que deja abrir como quedó.
  for old in select p.id from public.shop_computer_people p
              where p.computer_id = mine.id and p.ended_at is null and p.until <= now() and p.user_id is distinct from mine.user_id loop
    perform public.shop_computer_end_person_internal(old, 'day');
  end loop;
  update public.shop_computers c set closed_at = now(), closed_by = null, confirmed_at = null
   where c.id = mine.id and c.closed_at is null and c.user_id is not null
     and not exists (select from public.shop_computer_people p
                      where p.computer_id = c.id and p.user_id = c.user_id and p.ended_at is null and p.until > now());
  return public.shop_computer_json_internal(mine.id);
end
$$;

-- Marcar este equipo como del taller, decir su secreto por primera vez, o rehacerlo si lo perdió.
create function public.shop_computer_add_v1(p_key uuid, p_name text, p_secret_hash text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  mine public.shop_computers%rowtype;
begin
  if shop is null or not public.shift_session_on_internal(shop) or not public.can_manage_tenant_users(shop) then
    raise exception 'shop_computer_forbidden' using errcode = '42501';
  end if;
  if p_key is null or p_secret_hash is null or p_secret_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'shop_computer_secret' using errcode = '22023';
  end if;
  insert into public.shop_computers as c (tenant_id, computer_key, name, secret_hash, added_by)
  values (shop, p_key, left(coalesce(nullif(btrim(p_name), ''), 'Computador del taller'), 60), decode(p_secret_hash, 'hex'), auth.uid())
  on conflict (tenant_id, computer_key) where ended_at is null
    do update set secret_hash = excluded.secret_hash, name = coalesce(left(nullif(btrim(p_name), ''), 60), c.name)
  returning * into mine;
  insert into public.shop_computer_events (tenant_id, computer_id, what, by_user) values (shop, mine.id, 'added', auth.uid());
  return public.shop_computer_json_internal(mine.id);
end
$$;

-- Pide la entrada de una persona. Suena una vez; la pantalla la mantiene viva mientras espera.
create function public.shop_sign_in_ask_v1(p_key uuid, p_secret text, p_user uuid, p_claim_hash text, p_kind text default 'enter')
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'extensions', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  made public.shop_sign_ins%rowtype;
  dice bytea := extensions.gen_random_bytes(9);
  right_one integer;
  picks integer[];
begin
  if p_kind is null or p_kind not in ('enter', 'confirm') or p_claim_hash is null or p_claim_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'shop_sign_in_invalid' using errcode = '22023';
  end if;
  if p_user is null or not public.shop_account_works_internal(mine.tenant_id, p_user) or p_kind = 'confirm' and p_user is distinct from auth.uid() then
    return jsonb_build_object('error', 'no_account');
  end if;
  -- Un pedido a la vez por computador.
  perform pg_advisory_xact_lock(hashtextextended('shop_sign_in:' || mine.id::text, 0));
  -- «No fui yo»: ese computador no le vuelve a pedir en un rato.
  if exists (select from public.shop_sign_ins s where s.computer_id = mine.id and s.user_id = p_user and s.refused_why = 'person'
              and s.moved_at > clock_timestamp() - interval '5 minutes') then
    return jsonb_build_object('error', 'refused');
  end if;
  if (select count(*) from public.shop_sign_ins s
       where s.computer_id = mine.id and s.user_id = p_user and s.asked_at > clock_timestamp() - interval '10 minutes') >= 6 then
    return jsonb_build_object('error', 'too_many');
  end if;
  update public.shop_sign_ins s set state = 'expired', moved_at = clock_timestamp()
   where s.computer_id = mine.id and s.state in ('asked', 'approved');

  -- Tres números de dos cifras, distintos, y en un orden que no dice cuál es.
  right_one := (get_byte(dice, 0) * 256 + get_byte(dice, 1)) % 90;
  picks := array[10 + right_one,
    10 + (right_one + 1 + (get_byte(dice, 2) * 256 + get_byte(dice, 3)) % 44) % 90,
    10 + (right_one + 46 + (get_byte(dice, 4) * 256 + get_byte(dice, 5)) % 44) % 90];
  insert into public.shop_sign_ins (tenant_id, computer_id, user_id, asked_by, kind, number, choices, challenge, claim_hash)
  values (mine.tenant_id, mine.id, p_user, auth.uid(), p_kind, 10 + right_one,
          (select array_agg(pick::smallint order by get_byte(dice, 5 + place::integer), pick) from unnest(picks) with ordinality t(pick, place)),
          extensions.gen_random_bytes(32), decode(p_claim_hash, 'hex'))
  returning * into made;
  insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user, sign_in_id)
  values (mine.tenant_id, mine.id, 'asked', p_user, auth.uid(), made.id);
  perform public.shop_sign_in_ring_internal(mine.tenant_id, made.id);
  return jsonb_build_object('id', made.id, 'number', made.number);
end
$$;

-- En qué va lo que pidió este computador. Preguntar es lo que lo mantiene vivo: si la pantalla deja de esperar, vence.
create function public.shop_sign_in_state_v1(p_key uuid, p_secret text, p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
begin
  update public.shop_sign_ins s set expires_at = least(clock_timestamp() + interval '60 seconds', s.asked_at + interval '10 minutes')
   where s.id = p_id and s.computer_id = mine.id and s.state = 'asked' and s.expires_at > clock_timestamp()
     and s.expires_at < least(clock_timestamp() + interval '30 seconds', s.asked_at + interval '10 minutes');
  return (select jsonb_strip_nulls(jsonb_build_object(
            'state', case when s.state = 'asked' and s.expires_at <= clock_timestamp() then 'expired' else s.state end,
            'why', s.refused_why, 'rang', s.rang))
            from public.shop_sign_ins s where s.id = p_id and s.computer_id = mine.id);
end
$$;

-- Con qué correo entra esa persona cuando pone su clave en este computador: en la pantalla sólo se escribe la clave.
create function public.shop_computer_email_v1(p_key uuid, p_secret text, p_user uuid)
returns text language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'auth', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
begin
  return (select account.email from auth.users account where account.id = p_user and public.shop_account_works_internal(mine.tenant_id, p_user));
end
$$;

-- El computador ya está con esta cuenta. Cómo entró lo comprueba la base, no lo que diga la app:
-- · `phone`: hay una entrada cobrada para ella, en este equipo, hace un momento;
-- · `password`: su sesión se abrió con su clave hace poco;
-- · `touch`: ya había entrado hoy aquí, con esta misma sesión, y no ha marcado su salida;
-- · `kept`: nadie se confirmó y se abre como quedó. Sólo cerca del horario, después de haber intentado, y a su dueña
--   le llega un aviso. Nada puede frenar una venta.
create function public.shop_computer_entered_v1(p_key uuid, p_secret text, p_how text, p_sign_in uuid default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  me uuid := auth.uid();
  session uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid;
  was public.shop_computer_people%rowtype;
  before uuid;
begin
  if me is null or session is null or not public.shop_account_works_internal(mine.tenant_id, me) then
    raise exception 'shop_computer_session' using errcode = '42501';
  end if;
  select * into mine from public.shop_computers c where c.id = mine.id for update;
  select * into was from public.shop_computer_people p where p.computer_id = mine.id and p.user_id = me and p.ended_at is null;

  if not coalesce(case p_how
    when 'phone' then exists (
      select from public.shop_sign_ins s
       where s.id = p_sign_in and s.computer_id = mine.id and s.user_id = me and s.kind = 'enter' and s.state = 'used'
         and s.moved_at > clock_timestamp() - interval '3 minutes')
    when 'password' then exists (
      select from jsonb_array_elements(case jsonb_typeof(auth.jwt() -> 'amr') when 'array' then auth.jwt() -> 'amr' else '[]'::jsonb end) used
       where used ->> 'method' = 'password' and to_timestamp((used ->> 'timestamp')::double precision) > clock_timestamp() - interval '10 minutes')
    when 'touch' then was.id is not null and was.session_id = session and was.until > clock_timestamp()
      and public.shop_person_left_internal(mine.tenant_id, me, was.entered_at) is null
    when 'kept' then public.shop_computer_keeps_internal(mine, me)
    end, false) then
    raise exception 'shop_computer_not_confirmed' using errcode = '42501';
  end if;

  -- Quien estaba y ya marcó su salida, o cuya sesión sólo quedaba para abrir como quedó, termina aquí. Quien sigue en
  -- el taller vuelve con un toque.
  if mine.user_id is distinct from me then
    select p.id into before from public.shop_computer_people p
     where p.computer_id = mine.id and p.user_id = mine.user_id and p.ended_at is null
       and (p.until <= clock_timestamp() or public.shop_person_left_internal(p.tenant_id, p.user_id, p.entered_at) is not null);
    if before is not null then
      perform public.shop_computer_end_person_internal(before, 'left');
    end if;
  end if;
  -- Entró de nuevo: la sesión anterior en este equipo se cierra.
  if was.id is not null and was.session_id <> session then
    perform public.shop_computer_end_person_internal(was.id, 'again');
    was := null;
  end if;
  if was.id is null then
    insert into public.shop_computer_people (tenant_id, computer_id, user_id, session_id, until)
    values (mine.tenant_id, mine.id, me, session, public.shop_day_ends_internal(mine.tenant_id, clock_timestamp()));
  else
    update public.shop_computer_people p
       set used_at = clock_timestamp(), until = public.shop_day_ends_internal(mine.tenant_id, clock_timestamp()) where p.id = was.id;
  end if;
  update public.shop_computers c
     set user_id = me, user_since = clock_timestamp(), user_how = p_how,
         confirmed_at = case when p_how in ('phone', 'password') then clock_timestamp() end, closed_at = null, closed_by = null
   where c.id = mine.id;
  insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user, how, sign_in_id)
  values (mine.tenant_id, mine.id, 'entered', me, me, p_how, p_sign_in);
  if p_how = 'kept' then
    perform public.shop_account_notice_internal(mine.tenant_id, me, 'shop_computer_kept', mine.name || ' abierto con tu cuenta', 'Sin confirmar en el teléfono');
  end if;
  return public.shop_computer_json_internal(mine.id);
end
$$;

-- Ya está en su cuenta y confirmó en el teléfono para ver algo delicado.
create function public.shop_computer_confirmed_v1(p_key uuid, p_secret text, p_sign_in uuid, p_claim text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
begin
  if auth.uid() is null or mine.user_id is distinct from auth.uid() or mine.closed_at is not null then
    raise exception 'shop_computer_not_confirmed' using errcode = '42501';
  end if;
  update public.shop_sign_ins s set state = 'used', moved_at = clock_timestamp()
   where s.id = p_sign_in and s.computer_id = mine.id and s.user_id = auth.uid() and s.kind = 'confirm' and s.state = 'approved'
     and s.moved_at > clock_timestamp() - interval '60 seconds' and s.claim_hash = sha256(convert_to(p_claim, 'utf8'));
  if not found then
    raise exception 'shop_computer_not_confirmed' using errcode = '42501';
  end if;
  update public.shop_computers c set confirmed_at = clock_timestamp() where c.id = mine.id;
  insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user, how, sign_in_id)
  values (mine.tenant_id, mine.id, 'confirmed', auth.uid(), auth.uid(), 'phone', p_sign_in);
  return public.shop_computer_json_internal(mine.id);
end
$$;

-- El reloj control de este computador: marca a cualquiera del taller, como siempre (`staff_clock_mark_internal`).
create function public.shop_clock_v1(p_key uuid, p_secret text, p_employee uuid, p_way text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  mark jsonb;
begin
  if not exists (select from public.employees worker where worker.id = p_employee and worker.tenant_id = mine.tenant_id and worker.status = 'active') then
    raise exception 'staff_clock_forbidden' using errcode = '42501';
  end if;
  mark := public.staff_clock_mark_internal(mine.tenant_id, p_employee, p_way, 'Tienda');
  -- Aparte: en la misma sentencia se leería como estaba antes de marcar.
  return mark || jsonb_build_object('computer', public.shop_computer_json_internal(mine.id));
end
$$;

-- Cerrar: queda la pantalla de entrada. La sesión de quien cierra queda tapada para poder abrir como quedó. Quien ya
-- entró y sigue en el taller vuelve con un toque; el resto termina.
create function public.shop_computer_close_v1(p_key uuid, p_secret text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  other uuid;
begin
  for other in
    select p.id from public.shop_computer_people p
     where p.computer_id = mine.id and p.ended_at is null and p.user_id is distinct from mine.user_id
       and not exists (select from public.user_profiles owner join public.attendances a on a.tenant_id = p.tenant_id and a.employee_id = owner.employee_id
                        where owner.tenant_id = p.tenant_id and owner.user_id = p.user_id and a.check_out is null and a.check_in > now() - interval '16 hours') loop
    perform public.shop_computer_end_person_internal(other, 'closed');
  end loop;
  update public.shop_computers c set closed_at = clock_timestamp(), closed_by = auth.uid(), confirmed_at = null
   where c.id = mine.id and c.closed_at is null;
  if found then
    insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user)
    values (mine.tenant_id, mine.id, 'closed', mine.user_id, auth.uid());
  end if;
  return public.shop_computer_json_internal(mine.id);
end
$$;

-- Sacar a una persona de este computador, o irse. Su sesión aquí se cierra; si era la de la pantalla, queda cerrado.
create function public.shop_computer_out_v1(p_key uuid, p_secret text, p_user uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  person uuid;
begin
  select p.id into person from public.shop_computer_people p where p.computer_id = mine.id and p.user_id = p_user and p.ended_at is null;
  if person is not null then
    perform public.shop_computer_end_person_internal(person, 'out');
  end if;
  if p_user = mine.user_id then
    update public.shop_computers c set user_id = null, user_since = null, user_how = null, confirmed_at = null,
           closed_at = clock_timestamp(), closed_by = auth.uid() where c.id = mine.id;
  end if;
  return public.shop_computer_json_internal(mine.id);
end
$$;

-- Quien marca su salida, desde donde sea, deja de estar a un toque. Si es quien está en la pantalla, el computador
-- termina primero (pasa lo pendiente) y su sesión se cierra cuando entra otro.
create function public.shop_computer_someone_left()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  person uuid;
begin
  for person in
    select p.id from public.shop_computer_people p
      join public.shop_computers c on c.id = p.computer_id
      join public.user_profiles owner on owner.tenant_id = p.tenant_id and owner.user_id = p.user_id
     where p.tenant_id = new.tenant_id and owner.employee_id = new.employee_id and p.ended_at is null
       and c.user_id is distinct from p.user_id loop
    perform public.shop_computer_end_person_internal(person, 'left');
  end loop;
  return null;
exception when others then
  -- La asistencia se guarda igual.
  raise warning 'shop computer someone left: %', sqlstate;
  return null;
end
$$;
create trigger shop_computer_someone_left after update of check_out on public.attendances
  for each row when (new.check_out is not null and old.check_out is null) execute function public.shop_computer_someone_left();

-- ---------------------------------------------------------------- El teléfono

-- Lo que espera en el teléfono de quien pregunta. No dice cuál es el número: hay que mirarlo en el computador.
create function public.shop_sign_in_v1(p_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
begin
  if shop is null or auth.uid() is null or not public.shift_session_on_internal(shop) then
    return null;
  end if;
  return (
    select jsonb_build_object('id', s.id, 'kind', s.kind, 'asked_at', s.asked_at, 'choices', to_jsonb(s.choices),
             'state', case when s.state = 'asked' and s.expires_at <= clock_timestamp() then 'expired' else s.state end,
             'computer', c.name, 'name', public.erp_actor_display_name(s.user_id, s.tenant_id),
             'challenge', translate(encode(s.challenge, 'base64'), '+/=', '-_'),
             'keys', (select coalesce(jsonb_agg(jsonb_build_object('kind', k.kind, 'id', k.credential_id)), '[]'::jsonb)
                        from public.person_phone_keys k where k.tenant_id = shop and k.user_id = s.user_id and k.removed_at is null))
      from public.shop_sign_ins s join public.shop_computers c on c.id = s.computer_id
     where s.tenant_id = shop and s.user_id = auth.uid()
       and (s.state = 'asked' and s.expires_at > clock_timestamp() or s.id = p_id)
     order by s.state = 'asked' and s.expires_at > clock_timestamp() desc, s.asked_at desc limit 1);
end
$$;

-- «No fui yo.»
create function public.shop_sign_in_refuse_v1(p_id uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  asked public.shop_sign_ins%rowtype;
begin
  update public.shop_sign_ins s set state = 'refused', refused_why = 'person', moved_at = clock_timestamp()
   where s.id = p_id and s.user_id = auth.uid() and s.tenant_id = public.erp_member_tenant_id()
     and s.state in ('asked', 'approved', 'expired') and s.asked_at > clock_timestamp() - interval '20 minutes'
  returning * into asked;
  if asked.id is not null then
    insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user, sign_in_id)
    values (asked.tenant_id, asked.computer_id, 'refused', asked.user_id, asked.asked_by, asked.id);
  end if;
end
$$;

-- ---------------------------------------------------------------- Sólo la función `shift-session`

create function public.shop_sign_in_service_only_internal()
returns void language plpgsql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'shop_sign_in_service_only' using errcode = '42501';
  end if;
end
$$;

-- Con qué se comprueba la firma del teléfono.
create function public.shop_sign_in_proof_v1(p_id uuid, p_user uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
begin
  perform public.shop_sign_in_service_only_internal();
  return (select jsonb_build_object('challenge', translate(encode(s.challenge, 'base64'), '+/=', '-_'),
            'live', s.state = 'asked' and s.expires_at > clock_timestamp(),
            'keys', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'kind', k.kind, 'credential_id', k.credential_id,
                                       'public_key', encode(k.public_key, 'base64'), 'sign_count', k.sign_count)), '[]'::jsonb)
                       from public.person_phone_keys k where k.tenant_id = s.tenant_id and k.user_id = s.user_id and k.removed_at is null))
            from public.shop_sign_ins s where s.id = p_id and s.user_id = p_user);
end
$$;

-- Lo que contestó el teléfono, con la firma ya comprobada: por la llave que tiene (`p_key`) o por una que acaba de
-- crear (`p_new_key`). Sin ninguna, la firma no servía y el pedido se bota. Un número que no era, también.
--
-- La primera llave de una persona nace así, mientras el computador del taller la espera. Otra más pide una sesión
-- recién abierta con su clave (`p_fresh`, que lo mira la función) o sacar la anterior.
create function public.shop_sign_in_answer_v1(
  p_id uuid, p_user uuid, p_number integer, p_key uuid, p_sign_count bigint default null, p_new_key jsonb default null, p_fresh boolean default false)
returns text language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  asked public.shop_sign_ins%rowtype;
  used uuid;
  why text;
begin
  perform public.shop_sign_in_service_only_internal();
  select * into asked from public.shop_sign_ins s where s.id = p_id and s.user_id = p_user for update;
  if asked.id is null or asked.state <> 'asked' or asked.expires_at <= clock_timestamp()
     or not public.shift_session_on_internal(asked.tenant_id) or not public.shop_account_works_internal(asked.tenant_id, p_user) then
    return 'expired';
  end if;
  why := case when p_key is null and p_new_key is null then 'proof' when p_number is distinct from asked.number::integer then 'number' end;
  if why is not null then
    update public.shop_sign_ins s set state = 'refused', refused_why = why, moved_at = clock_timestamp() where s.id = asked.id;
    insert into public.shop_computer_events (tenant_id, computer_id, what, user_id, by_user, sign_in_id)
    values (asked.tenant_id, asked.computer_id, 'refused', asked.user_id, asked.asked_by, asked.id);
    return why;
  end if;
  if p_key is not null then
    update public.person_phone_keys k set used_at = clock_timestamp(), sign_count = greatest(k.sign_count, coalesce(p_sign_count, 0))
     where k.id = p_key and k.tenant_id = asked.tenant_id and k.user_id = p_user and k.removed_at is null returning k.id into used;
  else
    perform pg_advisory_xact_lock(hashtextextended('person_phone_key:' || p_user::text, 0));
    if coalesce(p_fresh, false)
       or not exists (select from public.person_phone_keys k where k.tenant_id = asked.tenant_id and k.user_id = p_user and k.removed_at is null) then
      -- Su dueña se entera de cada uno, también del primero: pudo activarlo otra persona con una sesión que quedó abierta.
      perform public.shop_account_notice_internal(asked.tenant_id, p_user, 'shop_phone_key_added',
        case when exists (select from public.person_phone_keys k where k.tenant_id = asked.tenant_id and k.user_id = p_user)
             then 'Otro teléfono puede entrar con tu cuenta' else 'Tu teléfono quedó listo para entrar' end,
        coalesce(left(nullif(btrim(p_new_key ->> 'phone'), ''), 60), 'Teléfono'));
      insert into public.person_phone_keys (tenant_id, user_id, kind, credential_id, public_key, sign_count, phone_name, used_at)
      values (asked.tenant_id, p_user, p_new_key ->> 'kind', p_new_key ->> 'credential_id', decode(p_new_key ->> 'public_key', 'base64'),
              greatest(coalesce((p_new_key ->> 'sign_count')::bigint, 0), 0), left(nullif(btrim(p_new_key ->> 'phone'), ''), 60), clock_timestamp())
      returning id into used;
    end if;
  end if;
  if used is null then
    return 'no_key';
  end if;
  update public.shop_sign_ins s set state = 'approved', key_id = used, moved_at = clock_timestamp() where s.id = asked.id;
  return 'approved';
end
$$;

-- El computador cobra. Una sola vez: dos cobros a la vez se turnan en la fila y el segundo no encuentra nada.
create function public.shop_sign_in_claim_v1(p_key uuid, p_secret text, p_id uuid, p_claim text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'auth', 'pg_temp' as $$
declare
  asked public.shop_sign_ins%rowtype;
begin
  perform public.shop_sign_in_service_only_internal();
  update public.shop_sign_ins s set state = 'used', moved_at = clock_timestamp()
    from public.shop_computers c
   where s.id = p_id and s.kind = 'enter' and s.state = 'approved' and s.moved_at > clock_timestamp() - interval '60 seconds'
     and s.claim_hash = sha256(convert_to(p_claim, 'utf8'))
     and c.id = s.computer_id and c.computer_key = p_key and c.ended_at is null and c.secret_hash = sha256(convert_to(p_secret, 'utf8'))
     and public.shift_session_on_internal(s.tenant_id) and public.shop_account_works_internal(s.tenant_id, s.user_id)
  returning s.* into asked;
  if asked.id is null then
    return null;
  end if;
  return (select jsonb_build_object('user_id', account.id, 'email', account.email) from auth.users account where account.id = asked.user_id);
end
$$;

-- A dónde suena. La pidió ella misma en el computador: suena a cualquier hora, y sólo en teléfonos.
create function public.shop_sign_in_push_v1(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
begin
  perform public.shop_sign_in_service_only_internal();
  return (select jsonb_build_object('id', s.id, 'tenant_id', s.tenant_id, 'user_id', s.user_id, 'kind', s.kind,
            'computer', c.name, 'live', s.state = 'asked' and s.expires_at > clock_timestamp(),
            'clock', to_char(s.asked_at at time zone public.workshop_time_zone_internal(s.tenant_id), 'HH24:MI'),
            'devices', (
              select coalesce(jsonb_agg(phone.item), '[]'::jsonb) from (
                select jsonb_build_object('user_id', t.user_id, 'kind', 'app', 'address', t.fcm_token, 'p256dh', null, 'auth', null, 'origin', null,
                         'device_type', t.device_type, 'device_name', t.device_name, 'device_key', t.device_key, 'updated_at', t.updated_at, 'rings_until', null) as item
                  from public.user_fcm_tokens t
                 where t.user_id = s.user_id and t.device_type in ('android', 'ios') and nullif(btrim(t.device_name), '') is not null
                   and t.updated_at > clock_timestamp() - interval '45 days'
                union all
                select jsonb_build_object('user_id', w.user_id, 'kind', 'browser', 'address', w.endpoint, 'p256dh', w.p256dh, 'auth', w.auth, 'origin', w.origin,
                         'device_type', 'web', 'device_name', w.phone_name, 'device_key', w.device_key, 'updated_at', w.updated_at, 'rings_until', null)
                  from public.web_push_devices w
                 where w.user_id = s.user_id and w.tenant_id = s.tenant_id and w.phone_name is not null
                   and w.updated_at > clock_timestamp() - interval '45 days') phone))
            from public.shop_sign_ins s join public.shop_computers c on c.id = s.computer_id where s.id = p_id);
end
$$;

create function public.shop_sign_in_rang_v1(p_id uuid, p_phones integer)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
begin
  perform public.shop_sign_in_service_only_internal();
  update public.shop_sign_ins s set rang = greatest(coalesce(p_phones, 0), 0) where s.id = p_id and s.state = 'asked';
end
$$;

-- ---------------------------------------------------------------- Configuración

-- Los computadores del taller y los teléfonos con que se entra. Cada uno ve y saca el suyo; quien maneja al equipo, todos.
create function public.shop_computers_v1()
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  boss boolean;
begin
  if shop is null or auth.uid() is null then
    raise exception 'shop_computer_forbidden' using errcode = '42501';
  end if;
  if not public.shift_session_on_internal(shop) then
    return jsonb_build_object('mode', 'off');
  end if;
  boss := public.can_manage_tenant_users(shop);
  return jsonb_build_object('mode', 'on', 'manages', boss,
    'computers', case when boss then (
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'key', c.computer_key, 'name', c.name, 'since', c.user_since,
               'person', case when c.closed_at is null then public.shop_first_name_internal(shop, c.user_id) end)) order by c.added_at), '[]'::jsonb)
        from public.shop_computers c where c.tenant_id = shop and c.ended_at is null) else '[]'::jsonb end,
    'phones', (
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', k.id, 'person', public.shop_first_name_internal(shop, k.user_id), 'mine', k.user_id = auth.uid(),
               'kind', k.kind, 'credential_id', case when k.user_id = auth.uid() then k.credential_id end,
               'phone', k.phone_name, 'added_at', k.added_at, 'used_at', k.used_at)) order by k.user_id <> auth.uid(), k.added_at), '[]'::jsonb)
        from public.person_phone_keys k where k.tenant_id = shop and k.removed_at is null and (boss or k.user_id = auth.uid())));
end
$$;

create function public.person_phone_key_remove_v1(p_id uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
begin
  update public.person_phone_keys k set removed_at = clock_timestamp(), removed_by = auth.uid()
   where k.id = p_id and k.tenant_id = shop and k.removed_at is null and (k.user_id = auth.uid() or public.can_manage_tenant_users(shop));
  if not found then
    raise exception 'phone_key_not_found' using errcode = 'P0002';
  end if;
end
$$;

-- Cómo se llama el equipo: es lo que dice el teléfono al pedir la huella.
create function public.shop_computer_name_v1(p_id uuid, p_name text)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  title text := left(nullif(btrim(regexp_replace(p_name, '\s+', ' ', 'g')), ''), 60);
begin
  if shop is null or not public.can_manage_tenant_users(shop) then
    raise exception 'shop_computer_forbidden' using errcode = '42501';
  end if;
  if title is null then
    raise exception 'shop_computer_name' using errcode = '22023';
  end if;
  update public.shop_computers c set name = title where c.id = p_id and c.tenant_id = shop and c.ended_at is null;
  if not found then
    raise exception 'shop_computer_unknown' using errcode = 'P0002';
  end if;
end
$$;

-- Que un equipo deje de ser del taller: quienes estaban a un toque terminan, y vuelve a funcionar como siempre.
create function public.shop_computer_remove_v1(p_id uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  shop uuid := public.erp_member_tenant_id();
  gone public.shop_computers%rowtype;
  person uuid;
begin
  if shop is null or not public.can_manage_tenant_users(shop) then
    raise exception 'shop_computer_forbidden' using errcode = '42501';
  end if;
  update public.shop_computers c set ended_at = clock_timestamp() where c.id = p_id and c.tenant_id = shop and c.ended_at is null returning * into gone;
  if gone.id is null then
    raise exception 'shop_computer_unknown' using errcode = 'P0002';
  end if;
  for person in select p.id from public.shop_computer_people p where p.computer_id = gone.id and p.ended_at is null and p.user_id is distinct from gone.user_id loop
    perform public.shop_computer_end_person_internal(person, 'out');
  end loop;
  insert into public.shop_computer_events (tenant_id, computer_id, what, by_user) values (shop, gone.id, 'removed', auth.uid());
end
$$;

-- ---------------------------------------------------------------- Quién está frente al computador

-- Cómo entró esa persona al computador del taller donde seguía a esa hora: nadie entró después, no se cerró, y ella ni
-- se fue ni marcó su salida. Nulo: no hay cómo saberlo por aquí. Vale también para leer la historia.
create function public.shop_account_entered_internal(p_tenant uuid, p_user uuid, p_employee uuid, p_at timestamptz)
returns text language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select mine.how from (
      select e.computer_id, e.at, e.how from public.shop_computer_events e
       where e.tenant_id = p_tenant and e.user_id = p_user and e.what = 'entered' and e.at <= p_at and e.at > p_at - interval '16 hours'
       order by e.at desc limit 1) mine
   where mine.how <> 'kept'
     and not exists (select from public.shop_computer_events later
                      where later.computer_id = mine.computer_id and later.at > mine.at and later.at <= p_at
                        and (later.what in ('entered', 'closed') or later.what = 'left' and later.user_id = p_user))
     and not exists (select from public.attendances a
                      where a.tenant_id = p_tenant and a.employee_id = p_employee and a.check_out > mine.at and a.check_out <= p_at)
$$;

do $patch$
declare
  source text := pg_get_functiondef('public.shop_person_at_internal(uuid, uuid, timestamptz, boolean)'::regprocedure);
  old text := '  if p_phone or v_in or not v_clocks or v_count = 0 then';
begin
  if cardinality(string_to_array(source, old)) <> 2 then
    raise exception 'Revisar shop_person_at_internal';
  end if;
  execute replace(source, old, $new$  -- Entró en el computador del taller con su teléfono, su clave o un toque (20261231090000): es ella, aunque se le haya
  -- olvidado marcar su entrada. Con un toque, y con otra persona adentro, sin seguridad.
  if not p_phone then
    declare
      v_how text := public.shop_account_entered_internal(p_tenant_id, p_user_id, v_employee, p_at);
    begin
      if v_how is not null then
        return jsonb_build_object('account', v_account, 'away', false, 'here', v_here, 'person', v_account,
                                  'sure', v_how in ('phone', 'password') or v_count <= 1);
      end if;
    end;
  end if;
$new$ || old);
end
$patch$;

-- ---------------------------------------------------------------- Permisos

revoke all on function
  public.shift_session_on_internal(uuid), public.shop_computer_mine_internal(uuid, text), public.shop_account_works_internal(uuid, uuid),
  public.shop_first_name_internal(uuid, uuid), public.shop_person_left_internal(uuid, uuid, timestamptz), public.shop_day_ends_internal(uuid, timestamptz),
  public.shop_open_around_internal(uuid, timestamptz), public.shop_computer_keeps_internal(public.shop_computers, uuid),
  public.shop_computer_end_person_internal(uuid, text), public.shop_crew_json_internal(uuid, timestamptz), public.shop_computer_json_internal(uuid),
  public.shop_sign_in_ring_internal(uuid, uuid), public.shop_account_notice_internal(uuid, uuid, text, text, text),
  public.shop_computer_someone_left(), public.shop_sign_in_service_only_internal(), public.shop_account_entered_internal(uuid, uuid, uuid, timestamptz),
  public.shop_computer_v1(uuid, text), public.shop_computer_add_v1(uuid, text, text),
  public.shop_sign_in_ask_v1(uuid, text, uuid, text, text), public.shop_sign_in_state_v1(uuid, text, uuid), public.shop_computer_email_v1(uuid, text, uuid),
  public.shop_computer_entered_v1(uuid, text, text, uuid), public.shop_computer_confirmed_v1(uuid, text, uuid, text),
  public.shop_clock_v1(uuid, text, uuid, text), public.shop_computer_close_v1(uuid, text), public.shop_computer_out_v1(uuid, text, uuid),
  public.shop_sign_in_v1(uuid), public.shop_sign_in_refuse_v1(uuid), public.shop_computers_v1(), public.person_phone_key_remove_v1(uuid),
  public.shop_computer_remove_v1(uuid), public.shop_computer_name_v1(uuid, text),
  public.shop_sign_in_proof_v1(uuid, uuid), public.shop_sign_in_answer_v1(uuid, uuid, integer, uuid, bigint, jsonb, boolean),
  public.shop_sign_in_claim_v1(uuid, text, uuid, text), public.shop_sign_in_push_v1(uuid), public.shop_sign_in_rang_v1(uuid, integer)
  from public, anon, authenticated, service_role;

-- Sin sesión sólo valen con el secreto del equipo.
grant execute on function
  public.shop_computer_v1(uuid, text), public.shop_sign_in_ask_v1(uuid, text, uuid, text, text), public.shop_sign_in_state_v1(uuid, text, uuid),
  public.shop_computer_email_v1(uuid, text, uuid), public.shop_clock_v1(uuid, text, uuid, text), public.shop_computer_close_v1(uuid, text), public.shop_computer_out_v1(uuid, text, uuid)
  to anon, authenticated;

grant execute on function
  public.shop_computer_add_v1(uuid, text, text), public.shop_computer_entered_v1(uuid, text, text, uuid),
  public.shop_computer_confirmed_v1(uuid, text, uuid, text),
  public.shop_sign_in_v1(uuid), public.shop_sign_in_refuse_v1(uuid), public.shop_computers_v1(), public.person_phone_key_remove_v1(uuid),
  public.shop_computer_remove_v1(uuid), public.shop_computer_name_v1(uuid, text)
  to authenticated;

grant execute on function
  public.shop_sign_in_proof_v1(uuid, uuid), public.shop_sign_in_answer_v1(uuid, uuid, integer, uuid, bigint, jsonb, boolean),
  public.shop_sign_in_claim_v1(uuid, text, uuid, text), public.shop_sign_in_push_v1(uuid), public.shop_sign_in_rang_v1(uuid, integer)
  to service_role;

notify pgrst, 'reload schema';
commit;
