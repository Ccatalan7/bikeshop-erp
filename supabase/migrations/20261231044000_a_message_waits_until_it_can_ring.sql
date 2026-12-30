-- Un mensaje del equipo que no pudo sonar espera, y suena cuando se puede (dueño, 2026-12-29: «que le
-- lleguen las notificaciones directamente a él»).
--
-- A quien no lleva la contabilidad los avisos le suenan sólo con el taller abierto. Un mensaje directo
-- escrito a otra hora no encontraba ningún aparato y ahí terminaba: no sonaba nunca. El dueño escribe
-- desde otro país, con cinco horas de diferencia, así que le pasaba seguido.
--
-- 1. `team_message_notices`: una fila por mensaje y por quien lo recibe, con cuándo se le avisó (`rang_at`)
--    y cuándo lo vio (`seen_at`, la hora de verdad: `conversation_participants.last_read_at` guarda la del
--    mensaje). `waits`: al escribirlo no había dónde avisarle.
-- 2. Lo que espera suena una sola vez y junto: cuando el taller abre, cuando esa persona marca su entrada si
--    llega antes, o cuando activa los avisos en su teléfono. Lo que ya vio no suena. Va en la pasada única
--    de cada minuto (20261204100000).
-- 3. Un mensaje para una persona le suena también si marcó su entrada y el taller no ha abierto, o si se quedó
--    después de cerrar: está trabajando. Los demás avisos siguen como estaban.
--
-- `notice_devices_internal` es ahora el dueño de «a quién le suena ahora»; `notice_devices_v1` responde igual
-- que antes. La función push-notification tiene que conocer `TEAM_MESSAGES`: con la anterior lo que espera
-- sigue esperando y no suena dos veces.
--
-- Prueba: supabase/tests/a_message_waits_until_it_can_ring.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231044000_a_message_waits_until_it_can_ring.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

create table public.team_message_notices (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  message_sequence bigint,
  created_at timestamptz not null default clock_timestamp(),
  waits boolean not null default false,
  -- Un intento que no llegó a ningún aparato se repite; al tercero se deja.
  asked smallint not null default 0,
  asked_at timestamptz,
  rang_at timestamptz,
  seen_at timestamptz,
  primary key (message_id, user_id)
);
create index team_message_notices_waiting on public.team_message_notices (tenant_id, user_id)
  where waits and rang_at is null and seen_at is null;
create index team_message_notices_by_chat on public.team_message_notices (conversation_id, user_id, message_sequence);
comment on table public.team_message_notices is
  'Cada mensaje del equipo, para cada quien lo recibe: cuándo se le avisó, cuándo lo vio y si espera para sonar (20261231044000).';
alter table public.team_message_notices enable row level security;
revoke all on public.team_message_notices from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('A quién se le avisó de un mensaje del equipo y cuándo lo vio; los mensajes no son de un trabajo.',
       array['team_message_notices']),$more$);
end
$policy$;

-- ── A quién le suena ahora ─────────────────────────────────────────────────────────────────────────
-- [p_direct]: es un mensaje para esa persona y no un aviso para el equipo.
create function public.notice_devices_internal(p_tenant_id uuid, p_user_ids uuid[], p_route text, p_at timestamptz, p_direct boolean)
returns table (user_id uuid, kind text, address text, p256dh text, auth text, origin text,
               device_type text, device_name text, device_key uuid, updated_at timestamptz, rings_until timestamptz)
language sql stable security definer set search_path = '' as $$
  with shop as (
    select (p_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), open_now as (
    select max(period.closes_at) as closes_at
      from shop cross join lateral public.workshop_open_periods_internal(p_tenant_id, shop.today, shop.today) period
     where p_at >= period.opens_at and p_at < period.closes_at
  ), people as (
    select asked.user_id,
           -- Un cliente con cuenta no tiene horario: el suyo es el de su chat.
           case when person.user_id is null
                  or public.account_has_permission_internal(person.role, person.permissions, 'accounting')
                then null else coalesce(open_now.closes_at, p_at + interval '1 hour') end as rings_until
      from (select distinct listed.user_id from unnest(p_user_ids) listed(user_id)) asked
      cross join open_now
      left join public.user_profiles person on person.user_id = asked.user_id and person.tenant_id = p_tenant_id
     where person.user_id is null
        or (person.is_active is not false
            and (public.erp_notice_permission_internal(p_route) is null
                 or public.account_has_permission_internal(person.role, person.permissions, public.erp_notice_permission_internal(p_route)))
            and (open_now.closes_at is not null
                 or public.account_has_permission_internal(person.role, person.permissions, 'accounting')
                 or (p_direct and exists (select from public.shop_people_here_internal(p_tenant_id, p_at) inside
                                           where inside.user_id = asked.user_id))))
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

create or replace function public.notice_devices_v1(p_tenant_id uuid, p_user_ids uuid[], p_route text default null)
returns table (user_id uuid, kind text, address text, p256dh text, auth text, origin text,
               device_type text, device_name text, device_key uuid, updated_at timestamptz, rings_until timestamptz)
language sql stable security definer set search_path = '' as $$
  select * from public.notice_devices_internal(p_tenant_id, p_user_ids, p_route, statement_timestamp(), false)
$$;

create function public.team_message_devices_v1(p_tenant_id uuid, p_user_ids uuid[])
returns table (user_id uuid, kind text, address text, p256dh text, auth text, origin text,
               device_type text, device_name text, device_key uuid, updated_at timestamptz, rings_until timestamptz)
language sql stable security definer set search_path = '' as $$
  select * from public.notice_devices_internal(p_tenant_id, p_user_ids, null, statement_timestamp(), true)
$$;
comment on function public.team_message_devices_v1(uuid, uuid[]) is
  'Los aparatos a los que les suena ahora un mensaje del equipo (20261231044000).';

-- ── Un mensaje, quién lo recibe ────────────────────────────────────────────────────────────────────
create function public.team_message_notices_from_message()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
  insert into public.team_message_notices (message_id, user_id, tenant_id, conversation_id, message_sequence, waits)
  select new.id, member.user_id, new.tenant_id, new.conversation_id, new.message_sequence,
         not exists (select from public.team_message_devices_v1(new.tenant_id, array[member.user_id]))
    from public.conversations chat
    join public.conversation_participants member on member.conversation_id = chat.id and member.tenant_id = chat.tenant_id
    join public.user_profiles person on person.user_id = member.user_id and person.tenant_id = chat.tenant_id and person.is_active is not false
   where chat.id = new.conversation_id and chat.type = 'internal' and member.user_id is distinct from new.sender_id
  on conflict do nothing;
  if exists (select from public.team_message_notices notice where notice.message_id = new.id and notice.waits) then
    insert into public.work_wakeups (worker) values ('team_messages');
  end if;
  return null;
exception when others then
  -- El aviso es aparte: nunca impide guardar el mensaje.
  raise warning 'team message notice: %', sqlstate;
  return null;
end
$$;
create trigger trg_messages_team_notices after insert on public.messages
  for each row when (new.external_provider is null and new.message_direction is null and new.sender_id is not null
                     and coalesce(new.type, 'text') <> 'system'
                     -- Lo que se guarda en silencio (`isSilentMessagingRow`) no suena ni espera.
                     and lower(coalesce(new.metadata ->> 'suppress_notification', new.metadata ->> 'notification_silent', '')) <> 'true')
  execute function public.team_message_notices_from_message();

-- Lo vio, con su hora.
select pg_temp.patch_function('public.mark_conversation_read(uuid, uuid)', jsonb_build_array(
  jsonb_build_array($a$  if v_conversation.type = 'support' and v_is_staff then$a$, $b$  if v_conversation.type = 'internal' then
    update public.team_message_notices notice set seen_at = clock_timestamp()
     where notice.conversation_id = v_conversation.id and notice.user_id = v_user_id and notice.seen_at is null
       and notice.message_sequence <= v_target_message.message_sequence;
  end if;

  if v_conversation.type = 'support' and v_is_staff then$b$)));

-- Lo que contestó la función: a quiénes se les avisó y a quiénes no llegó ninguno.
create function public.team_message_rang_v1(p_message_ids uuid[], p_rang uuid[], p_missed uuid[] default '{}')
returns void language sql security definer set search_path = pg_catalog, public, pg_temp as $$
  update public.team_message_notices notice
     set rang_at = case when notice.user_id = any (p_rang) then coalesce(notice.rang_at, clock_timestamp()) else notice.rang_at end,
         -- El que falló se intenta de nuevo a los cinco minutos. El que ya esperaba sigue igual: si marca su
         -- entrada al minuto siguiente, le suena ahí.
         asked_at = case when notice.user_id = any (p_missed) and not notice.waits then clock_timestamp() else notice.asked_at end,
         waits = notice.waits or notice.user_id = any (p_missed)
   where notice.message_id = any (p_message_ids) and notice.user_id = any (p_rang || p_missed)
$$;

-- ── Lo que espera ──────────────────────────────────────────────────────────────────────────────────
create function public.team_message_plan_internal(p_now timestamptz)
returns table (tenant_id uuid, user_id uuid, messages uuid[], due_at timestamptz)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with waiting as materialized (
    select notice.tenant_id, notice.user_id, array_agg(notice.message_id order by notice.message_sequence, notice.message_id) as messages,
           max(coalesce(notice.asked_at + interval '5 minutes', notice.created_at)) as ready_at
      from public.team_message_notices notice
     where notice.waits and notice.rang_at is null and notice.seen_at is null and notice.asked < 3
       -- Lo de hace una semana ya no es noticia.
       and notice.created_at > p_now - interval '7 days'
     group by notice.tenant_id, notice.user_id
  )
  select waiting.tenant_id, waiting.user_id, waiting.messages,
         case when exists (select from public.notice_devices_internal(waiting.tenant_id, array[waiting.user_id], null, p_now, true)) then waiting.ready_at
              else greatest(waiting.ready_at, opening.at) end
    from waiting
    left join lateral (
      select min(period.opens_at) as at
        from public.workshop_open_periods_internal(waiting.tenant_id,
               (p_now at time zone public.workshop_time_zone_internal(waiting.tenant_id))::date,
               (p_now at time zone public.workshop_time_zone_internal(waiting.tenant_id))::date + 14) period
       where period.opens_at > p_now) opening on true
   -- Sin ningún teléfono no hay hora: lo despierta el que active.
   where exists (select from public.user_fcm_tokens token where token.user_id = waiting.user_id)
      or exists (select from public.web_push_devices device where device.user_id = waiting.user_id and device.tenant_id = waiting.tenant_id)
$$;

create function public.team_message_next_due_internal(p_now timestamptz)
returns timestamptz language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select min(plan.due_at) from public.team_message_plan_internal(p_now) plan
$$;

-- Lo que se lee en el aviso. Uno solo dice lo que dice; varios, los tres primeros.
create function public.team_message_words_internal(p_tenant_id uuid, p_messages uuid[])
returns table (title text, body text, route text, tag text)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with said as (
    select message.conversation_id, message.message_sequence,
           coalesce(nullif(split_part(btrim(coalesce(public.erp_actor_display_name(message.sender_id, p_tenant_id), '')), ' ', 1), ''), 'Equipo') as who,
           regexp_replace(btrim(coalesce(nullif(btrim(message.metadata #>> '{transcript,text}'), ''),
             nullif(btrim(message.metadata ->> 'caption'), ''),
             case when message.type = 'image' then 'Foto'
                  when lower(coalesce(message.metadata ->> 'content_type', message.metadata ->> 'mime_type', '')) like 'audio/%' then 'Nota de voz'
                  when message.type = 'file' then coalesce(nullif(btrim(coalesce(message.metadata ->> 'filename', message.metadata ->> 'file_name')), ''), 'Archivo') end,
             message.content)), '\s+', ' ', 'g') as words
      from public.messages message where message.tenant_id = p_tenant_id and message.id = any (p_messages)
  ), told as (
    select said.*, row_number() over (order by said.message_sequence) as n, count(*) over () as total,
           (select count(distinct one.who) from said one) as people
      from said
  )
  select case when max(told.people) > 1 then 'Mensajes del equipo · ' || max(told.total)
              when max(told.total) > 1 then max(told.who) || ' · ' || max(told.total) || ' mensajes'
              else max(told.who) end,
         string_agg(case when told.people > 1 then told.who || ': ' else '' end
           || case when length(told.words) > 90 then rtrim(left(told.words, 88)) || '…' else told.words end, E'\n' order by told.n) filter (where told.n <= 3)
           || case when max(told.total) > 3 then E'\ny ' || (max(told.total) - 3) || ' más' else '' end,
         '/chat?conversation=' || (array_agg(told.conversation_id order by told.n desc))[1],
         (array_agg(told.conversation_id order by told.n desc))[1]::text
    from told having count(*) > 0
$$;

create function public.team_message_run_internal(p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_plan record;
  v_words record;
  v_asked integer := 0;
  v_host text := public.bike_portrait_host_internal();
  v_secret text;
begin
  for v_plan in select * from public.team_message_plan_internal(p_now) plan where plan.due_at <= p_now loop
    -- Quien lo anota pedido es quien avisa: dos pasadas juntas no avisan dos veces.
    update public.team_message_notices notice set asked = notice.asked + 1, asked_at = p_now
     where notice.user_id = v_plan.user_id and notice.message_id = any (v_plan.messages)
       and notice.rang_at is null and notice.seen_at is null
       and (notice.asked_at is null or notice.asked_at <= p_now - interval '5 minutes');
    if not found then continue; end if;
    select * into v_words from public.team_message_words_internal(v_plan.tenant_id, v_plan.messages);
    if v_words.title is null then continue; end if;
    if v_secret is null then
      select kept.decrypted_secret into v_secret from vault.decrypted_secrets kept
       where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
       order by kept.created_at desc limit 1;
    end if;
    if v_secret is null or v_host is null then continue; end if;
    perform net.http_post(
      url := v_host || '/functions/v1/push-notification',
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
      body := jsonb_build_object('type', 'TEAM_MESSAGES', 'table', 'messages', 'schema', 'public',
        'record', jsonb_build_object('tenant_id', v_plan.tenant_id, 'user_id', v_plan.user_id, 'message_ids', to_jsonb(v_plan.messages),
          'title', v_words.title, 'body', v_words.body, 'route', v_words.route, 'tag', v_words.tag)),
      timeout_milliseconds := 8000);
    v_asked := v_asked + 1;
  end loop;
  return jsonb_build_object('asked', v_asked);
end
$$;

select pg_temp.patch_function('public.work_workers_internal()', jsonb_build_array(
  jsonb_build_array($a$    'today_handoff',$a$, $b$    'team_messages',
    'today_handoff',$b$)));
select pg_temp.patch_function('public.work_next_due_internal(text, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$    when 'today_handoff' then$a$, $b$    when 'team_messages' then
      return public.team_message_next_due_internal(p_now);
    when 'today_handoff' then$b$)));
select pg_temp.patch_function('public.work_run_internal(text)', jsonb_build_array(
  jsonb_build_array($a$    when 'today_handoff' then$a$, $b$    when 'team_messages' then
      return public.team_message_run_internal(clock_timestamp());
    when 'today_handoff' then$b$)));

-- Marcó su entrada, o activó los avisos en un teléfono.
create trigger work_wake_team_messages after insert or update of check_in, check_out, status on public.attendances
  for each row when (new.check_out is null) execute function public.work_wake_from_row('team_messages');
create trigger work_wake_team_messages after insert on public.web_push_devices
  for each row execute function public.work_wake_from_row('team_messages');
create trigger work_wake_team_messages after insert on public.user_fcm_tokens
  for each row execute function public.work_wake_from_row('team_messages');

revoke all on function public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean) from public, anon, authenticated, service_role;
revoke all on function public.notice_devices_v1(uuid, uuid[], text) from public, anon, authenticated, service_role;
revoke all on function public.team_message_devices_v1(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.team_message_notices_from_message() from public, anon, authenticated, service_role;
revoke all on function public.team_message_rang_v1(uuid[], uuid[], uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.team_message_plan_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.team_message_next_due_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.team_message_words_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.team_message_run_internal(timestamptz) from public, anon, authenticated, service_role;
grant execute on function public.notice_devices_v1(uuid, uuid[], text) to service_role;
grant execute on function public.team_message_devices_v1(uuid, uuid[]) to service_role;
grant execute on function public.team_message_rang_v1(uuid[], uuid[], uuid[]) to service_role;

commit;
