-- Claude responde fuera de horario (dueño, 2026-12-11).
--
-- «empezar a preparar respuestas automatizadas por claude. cuando se reciban
-- mensajes fuera del horario del taller, que claude responde. por ejemplo,
-- recien llegó un mensaje de una persona preguntando si mañana abrimos, o
-- muchas veces nos preguntan por instagram en horarios fuera del horario del
-- taller» — el dueño.
--
-- Medido el 2026-12-11 sobre los 60 días anteriores: 25 veces un cliente
-- escribió por WhatsApp (18) o Instagram (7) con el taller cerrado; sólo 2
-- tuvieron respuesta antes de abrir, y la mediana de espera fue 18 h en
-- WhatsApp y 6 h en Instagram.
--
-- Cómo trabaja:
-- - Un mensaje de un cliente por WhatsApp o Instagram anota un aviso en
--   `work_wakeups` y la pasada de cada minuto (20261204100000) llama al
--   trabajador `chat_after_hours`. Su reloj es la calma: cuando el cliente
--   lleva `quiet_minutes` sin escribir.
-- - Cerrado lo dice el calendario del taller (R-48): la semana de
--   `business_hours_json` menos los días cerrados. Sólo cuenta lo que llegó
--   con el taller cerrado, dentro de las últimas 23 horas (la ventana de 24 h
--   de Meta).
-- - Una sola respuesta por conversación en cada tramo cerrado: el índice
--   único (conversación, cierre) lo garantiza en la base. Si una persona del
--   taller ya contestó en el tramo, Claude no contesta.
-- - Claude (función `chat-after-hours`, boleto de un solo uso) contesta sólo
--   con lo que el ERP sabe: si abren y a qué hora, la dirección, y si un
--   producto del catálogo tiene stock y su precio. Lo que necesita a una
--   persona se responde con cuándo se le contesta. Al recibir la respuesta,
--   la base revisa que cada hora y cada precio que nombra estén en lo que
--   Claude vio, que no nombre a un proveedor y que sus enlaces sean del
--   taller; si no, no sale y queda anotado por qué.
-- - Riguroso, nunca rígido: parte en sombra (`company_settings`
--   `chat_after_hours_mode`: off, shadow, on). En sombra sólo guarda la
--   respuesta que habría mandado. Prender las respuestas reales es del
--   dueño, con `chat_after_hours_set_mode_v1` desde el ERP o por SQL, sin
--   publicar la app. `chat_after_hours_runtime.enabled` apaga todo.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-11.
do $guard$
begin
  if public.work_workers_internal() is distinct from array[
       'catalog_search', 'mail_states', 'mercadopago', 'problem_reports_cloud',
       'storefront_publication', 'supplier_orders', 'transactional_email',
       'whatsapp_outbox', 'workshop_notices'] then
    raise exception 'chat_after_hours: la pasada de cada minuto cambió desde que se leyó (%)',
      public.work_workers_internal();
  end if;
  if (select md5(prosrc) from pg_proc
       where oid = 'private.ai_claude_spend(uuid,timestamptz)'::regprocedure)
     is distinct from 'a19817fbc6c4706f568b5e17fd3f60cb' then
    raise exception 'chat_after_hours: private.ai_claude_spend cambió desde que se leyó';
  end if;
  if (select md5(prosrc) from pg_proc
       where oid = 'public.chat_review_message_json_internal(public.messages)'::regprocedure)
     is distinct from '590d90622a846d590083fda0c189d736' then
    raise exception 'chat_after_hours: chat_review_message_json_internal cambió desde que se leyó';
  end if;
end
$guard$;

-- ---------------------------------------------------------------------------
-- 1. El interruptor general y los registros
-- ---------------------------------------------------------------------------

create table if not exists public.chat_after_hours_runtime (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default true,
  endpoint text not null,
  quiet_minutes integer not null default 2 check (quiet_minutes between 1 and 30),
  max_per_run integer not null default 5 check (max_per_run between 1 and 20),
  updated_at timestamptz not null default clock_timestamp()
);

alter table public.chat_after_hours_runtime enable row level security;
revoke all on public.chat_after_hours_runtime from public, anon, authenticated;
grant all on public.chat_after_hours_runtime to service_role;

comment on table public.chat_after_hours_runtime is
  'Claude fuera de horario (20261211234457): el interruptor de todo (enabled), a qué función se llama, cuántos minutos de calma espera tras el último mensaje del cliente y cuántas respuestas despacha por pasada.';

insert into public.chat_after_hours_runtime (singleton, endpoint)
values (true, 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/chat-after-hours')
on conflict (singleton) do nothing;

create table if not exists public.chat_after_hours_replies (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  channel text not null check (channel in ('whatsapp', 'instagram')),
  mode text not null check (mode in ('shadow', 'on')),
  replay boolean not null default false,
  as_of timestamptz not null,
  closed_from timestamptz not null,
  opens_at timestamptz,
  from_sequence bigint not null,
  to_sequence bigint not null,
  trigger_message_id uuid,
  state text not null check (state in ('dispatched', 'sending', 'drafted', 'sent', 'skipped', 'failed')),
  skip_reason text check (skip_reason is null or skip_reason in (
    'respondio_una_persona', 'nada_que_responder', 'abrio', 'ventana_cerrada', 'sin_horario',
    'nombra_proveedor', 'enlace_no_permitido', 'precio_no_verificado', 'hora_no_verificada',
    'respuesta_invalida', 'sin_canal')),
  token_hash text,
  lease_until timestamptz,
  retry_after timestamptz,
  attempts integer not null default 1 check (attempts between 1 and 5),
  kind text check (kind is null or kind in (
    'horario', 'direccion', 'producto', 'persona', 'saludo', 'no_responder')),
  reply_text text check (reply_text is null or char_length(reply_text) <= 1000),
  reason text check (reason is null or char_length(reason) <= 700),
  facts jsonb not null default '{}'::jsonb,
  model text,
  usage jsonb,
  cost_usd numeric(10, 4),
  error_code text check (error_code is null or char_length(error_code) <= 60),
  message_id uuid references public.messages(id) on delete set null,
  meta_attempt_id uuid,
  created_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  sent_at timestamptz
);

comment on table public.chat_after_hours_replies is
  'Claude fuera de horario (20261211234457): una fila por conversación y tramo cerrado, con lo que Claude contestó o habría contestado (en sombra), por qué, lo que vio del ERP y en qué quedó. Los ensayos con mensajes anteriores llevan replay = true y nunca salen.';
comment on column public.chat_after_hours_replies.closed_from is
  'Cuándo cerró el taller el tramo de esta respuesta (fin del último turno abierto). Una conversación tiene a lo más una respuesta por tramo.';
comment on column public.chat_after_hours_replies.state is
  'dispatched: Claude escribe; sending: va a Meta (Instagram); drafted: en sombra, habría salido; sent: salió; skipped: no salió y skip_reason dice por qué; failed: error_code.';
comment on column public.chat_after_hours_replies.facts is
  'Lo que Claude vio del ERP: horas del horario (horas), productos que consultó (catalogo), y lo que la base revisó al recibir la respuesta.';

create unique index if not exists chat_after_hours_replies_one_per_stretch
  on public.chat_after_hours_replies (conversation_id, closed_from) where not replay;
create index if not exists chat_after_hours_replies_tenant_recent
  on public.chat_after_hours_replies (tenant_id, created_at desc);
create index if not exists chat_after_hours_replies_open
  on public.chat_after_hours_replies (lease_until) where state in ('dispatched', 'sending');
create index if not exists chat_after_hours_replies_retry
  on public.chat_after_hours_replies (retry_after) where retry_after is not null;
create index if not exists chat_after_hours_replies_message_id_fk
  on public.chat_after_hours_replies (message_id) where message_id is not null;

alter table public.chat_after_hours_replies enable row level security;
drop policy if exists chat_after_hours_replies_read on public.chat_after_hours_replies;
create policy chat_after_hours_replies_read
  on public.chat_after_hours_replies
  for select
  to authenticated
  using (tenant_id = (select public.user_tenant_id()));
revoke all on public.chat_after_hours_replies from public, anon, authenticated;
grant select on public.chat_after_hours_replies to authenticated;
grant all on public.chat_after_hours_replies to service_role;

-- ---------------------------------------------------------------------------
-- 2. El modo, el tramo cerrado y lo que es automático
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce((
    select case lower(btrim(coalesce(setting.value, '')))
             when 'shadow' then 'shadow'
             when 'on' then 'on'
             else 'off'
           end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = 'chat_after_hours_mode'
     order by setting.updated_at desc nulls last
     limit 1
  ), 'off');
$$;

create or replace function public.chat_after_hours_stretch_internal(p_tenant_id uuid, p_at timestamptz)
returns table (has_hours boolean, is_open boolean, closed_from timestamptz, opens_at timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- El tramo de [p_at] según el calendario del taller (R-48): si está abierto,
  -- desde cuándo está cerrado (el fin del último turno) y cuándo abre. Sin
  -- turnos en 21 días no se sabe cuándo abre (opens_at nulo).
  with local_day as (
    select (p_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), periods as (
    select period.opens_at, period.closes_at
      from local_day
      cross join lateral public.workshop_open_periods_internal(
        p_tenant_id, local_day.today - 14, local_day.today + 21) period
  )
  select exists (select 1 from public.workshop_week_hours_internal(p_tenant_id)),
         exists (select 1 from periods where p_at >= periods.opens_at and p_at < periods.closes_at),
         coalesce((select max(periods.closes_at) from periods where periods.closes_at <= p_at),
                  p_at - interval '14 days'),
         (select min(periods.opens_at) from periods where periods.opens_at > p_at);
$$;

create or replace function public.chat_after_hours_is_automatic_internal(p_metadata jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Lo que manda el ERP solo: avisos del taller, reseñas, respuestas a los
  -- botones de una tarjeta, la confirmación del presupuesto y Claude fuera
  -- de horario. Todo lo demás saliente lo escribió una persona.
  -- Una respuesta de Claude lleva además su llave (`after-hours:<id>`), que es
  -- lo único que conserva el mensaje que deja un envío por Instagram.
  select coalesce(p_metadata->>'source', '') in (
           'workshop_notice', 'review_request', 'workshop_card_reply',
           'workshop_quote_confirmation', 'claude_after_hours')
      or coalesce(p_metadata ? 'workshop_notice_id', false)
      or coalesce(p_metadata->>'client_message_id', '') like 'after-hours:%';
$$;

create or replace function public.chat_after_hours_actor_internal(p_tenant_id uuid)
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Quién firma la respuesta en el chat: quien prendió las respuestas, si
  -- sigue activo; si no, el primer administrador activo del taller.
  select coalesce(
    public.workshop_notice_actor_internal(
      p_tenant_id,
      (select case when setting.value ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                   then setting.value::uuid end
         from public.company_settings setting
        where setting.tenant_id = p_tenant_id
          and setting.key = 'chat_after_hours_actor'
        limit 1),
      null),
    (select profile.user_id
       from public.user_profiles profile
      where profile.tenant_id = p_tenant_id
        and profile.is_active is true
        and profile.role = 'admin'
      order by profile.created_at, profile.user_id
      limit 1));
$$;

-- Fechas en español, sin depender del idioma de la base.
create or replace function public.chat_after_hours_day_label_internal(p_day date, p_today date)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select case when p_day = p_today then 'hoy '
              when p_day = p_today + 1 then 'mañana '
              else '' end
      || (array['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'])
           [extract(dow from p_day)::integer + 1]
      || ' ' || extract(day from p_day)::integer || ' de '
      || (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
                'septiembre', 'octubre', 'noviembre', 'diciembre'])
           [extract(month from p_day)::integer];
$$;

create or replace function public.chat_after_hours_moment_label_internal(
  p_at timestamptz, p_today date, p_zone text)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $$
  select case when p_at is null then null else
    public.chat_after_hours_day_label_internal((p_at at time zone p_zone)::date, p_today)
      || ' a las ' || to_char(p_at at time zone p_zone, 'HH24:MI') end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Lo pendiente: un solo lugar lo calcula para el reloj y para la pasada
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_pending_internal(p_now timestamptz)
returns table (
  tenant_id uuid,
  mode text,
  conversation_id uuid,
  channel text,
  closed_from timestamptz,
  opens_at timestamptz,
  first_inbound_at timestamptz,
  last_inbound_at timestamptz,
  last_inbound_id uuid,
  from_sequence bigint,
  to_sequence bigint,
  staff_replied boolean,
  due_at timestamptz
)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with runtime as (
    select runtime.quiet_minutes
      from public.chat_after_hours_runtime runtime
     where runtime.singleton and runtime.enabled
  ), workshops as (
    select distinct setting.tenant_id
      from public.company_settings setting
     where setting.key = 'chat_after_hours_mode'
       and lower(btrim(coalesce(setting.value, ''))) in ('shadow', 'on')
  ), stretch as (
    select workshops.tenant_id,
           public.chat_after_hours_mode_internal(workshops.tenant_id) as mode,
           span.closed_from, span.opens_at
      from workshops
      cross join lateral public.chat_after_hours_stretch_internal(workshops.tenant_id, p_now) span
     where span.has_hours and not span.is_open
  ), inbound as (
    select stretch.tenant_id, stretch.mode, stretch.closed_from, stretch.opens_at,
           message.conversation_id, conversation.channel,
           min(message.created_at) as first_at,
           max(message.created_at) as last_at,
           max(message.message_sequence) as last_sequence,
           (array_agg(message.id order by message.message_sequence desc))[1] as last_id
      from stretch
      join public.messages message
        on message.tenant_id = stretch.tenant_id
       and message.created_at >= greatest(stretch.closed_from, p_now - interval '23 hours')
       and message.created_at <= p_now
       and message.message_direction = 'inbound'
      join public.conversations conversation
        on conversation.id = message.conversation_id
       and conversation.tenant_id = stretch.tenant_id
       and conversation.channel in ('whatsapp', 'instagram')
       and conversation.counterparty_type = 'customer'
       and not coalesce(conversation.is_group, false)
       and conversation.status in ('active', 'pending')
     where stretch.mode in ('shadow', 'on')
     group by stretch.tenant_id, stretch.mode, stretch.closed_from, stretch.opens_at,
              message.conversation_id, conversation.channel
  )
  select inbound.tenant_id, inbound.mode, inbound.conversation_id, inbound.channel,
         inbound.closed_from, inbound.opens_at, inbound.first_at, inbound.last_at, inbound.last_id,
         coalesce((
           select max(previous.message_sequence)
             from public.messages previous
            where previous.conversation_id = inbound.conversation_id
              and previous.created_at < inbound.first_at), 0),
         inbound.last_sequence,
         exists (
           select 1
             from public.messages answer
            where answer.conversation_id = inbound.conversation_id
              and answer.message_direction = 'outbound'
              and answer.created_at > inbound.first_at
              and not public.chat_after_hours_is_automatic_internal(answer.metadata)),
         inbound.last_at + make_interval(mins => (select runtime.quiet_minutes from runtime))
    from inbound
   where exists (select 1 from runtime)
     and not exists (
       select 1
         from public.chat_after_hours_replies reply
        where reply.conversation_id = inbound.conversation_id
          and reply.closed_from = inbound.closed_from
          and not reply.replay);
$$;

create or replace function public.chat_after_hours_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select least(
    (select min(case when pending.staff_replied then p_now else pending.due_at end)
       from public.chat_after_hours_pending_internal(p_now) pending),
    (select min(reply.lease_until)
       from public.chat_after_hours_replies reply
      where reply.state in ('dispatched', 'sending')),
    (select min(reply.retry_after)
       from public.chat_after_hours_replies reply
      where reply.retry_after is not null));
$$;

-- ---------------------------------------------------------------------------
-- 4. La pasada: despachar a Claude con un boleto de un solo uso
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_dispatch_internal(p_reply_id uuid)
returns boolean
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, net, pg_temp
as $$
declare
  v_endpoint text;
  v_token text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  select runtime.endpoint into v_endpoint
    from public.chat_after_hours_runtime runtime
   where runtime.singleton;
  if v_endpoint is null then
    return false;
  end if;
  update public.chat_after_hours_replies reply set
    token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
    lease_until = clock_timestamp() + interval '3 minutes'
   where reply.id = p_reply_id
     and reply.state = 'dispatched';
  if not found then
    return false;
  end if;
  perform net.http_post(
    url := v_endpoint,
    headers := '{"Content-Type":"application/json"}'::jsonb,
    body := jsonb_build_object('reply_id', p_reply_id, 'token', v_token),
    timeout_milliseconds := 10000
  );
  return true;
end;
$$;

create or replace function public.chat_after_hours_run_internal(p_now timestamptz)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_runtime public.chat_after_hours_runtime%rowtype;
  v_row record;
  v_reply uuid;
  v_span record;
  v_expired integer := 0;
  v_retried integer := 0;
  v_dispatched integer := 0;
  v_skipped integer := 0;
begin
  -- 1. Lo que no terminó en su plazo. Lo que iba a Meta queda incierto y no
  --    se repite: Meta pudo haberlo recibido.
  update public.chat_after_hours_replies reply set
    state = 'failed',
    error_code = case when reply.state = 'sending' then 'resultado_incierto'
                      else coalesce(reply.error_code, 'sin_respuesta') end,
    token_hash = null,
    lease_until = null,
    finished_at = p_now,
    retry_after = case
      when reply.state = 'dispatched' and reply.attempts < 3 and not reply.replay
        then p_now + interval '5 minutes' end
   where reply.state in ('dispatched', 'sending')
     and reply.lease_until < p_now;
  get diagnostics v_expired = row_count;

  select * into v_runtime
    from public.chat_after_hours_runtime runtime
   where runtime.singleton;
  if v_runtime.singleton is null or not v_runtime.enabled then
    update public.chat_after_hours_replies reply set retry_after = null
     where reply.retry_after is not null;
    return jsonb_build_object('expired', v_expired, 'off', true);
  end if;

  -- 2. Un reintento sólo mientras siga igual: mismo tramo cerrado, nadie del
  --    taller respondió y sigue el modo.
  for v_row in
    select reply.*
      from public.chat_after_hours_replies reply
     where reply.retry_after <= p_now
     order by reply.retry_after
     limit v_runtime.max_per_run
  loop
    select * into v_span
      from public.chat_after_hours_stretch_internal(v_row.tenant_id, p_now) span;
    if v_row.state = 'failed'
       and v_span.has_hours and not v_span.is_open
       and v_span.closed_from = v_row.closed_from
       and public.chat_after_hours_mode_internal(v_row.tenant_id) in ('shadow', 'on')
       and not exists (
         select 1
           from public.messages answer
          where answer.conversation_id = v_row.conversation_id
            and answer.message_direction = 'outbound'
            and answer.created_at > v_row.closed_from
            and not public.chat_after_hours_is_automatic_internal(answer.metadata)) then
      update public.chat_after_hours_replies reply set
        state = 'dispatched',
        attempts = reply.attempts + 1,
        retry_after = null,
        error_code = null,
        finished_at = null,
        mode = case when public.chat_after_hours_mode_internal(v_row.tenant_id) = 'on'
                    then 'on' else 'shadow' end
       where reply.id = v_row.id;
      if public.chat_after_hours_dispatch_internal(v_row.id) then
        v_retried := v_retried + 1;
      end if;
    else
      update public.chat_after_hours_replies reply set retry_after = null
       where reply.id = v_row.id;
    end if;
  end loop;

  -- 3. Lo nuevo: una conversación calmada, en un tramo sin respuesta.
  for v_row in
    select pending.*
      from public.chat_after_hours_pending_internal(p_now) pending
     where pending.staff_replied or pending.due_at <= p_now
     order by pending.last_inbound_at
     limit v_runtime.max_per_run
  loop
    if v_row.staff_replied or v_row.opens_at is null then
      insert into public.chat_after_hours_replies (
        tenant_id, conversation_id, channel, mode, as_of, closed_from, opens_at,
        from_sequence, to_sequence, trigger_message_id, state, skip_reason, finished_at)
      values (
        v_row.tenant_id, v_row.conversation_id, v_row.channel, v_row.mode, p_now,
        v_row.closed_from, v_row.opens_at, v_row.from_sequence, v_row.to_sequence,
        v_row.last_inbound_id, 'skipped',
        case when v_row.staff_replied then 'respondio_una_persona' else 'sin_horario' end,
        p_now)
      on conflict (conversation_id, closed_from) where not replay do nothing;
      if found then
        v_skipped := v_skipped + 1;
      end if;
      continue;
    end if;

    v_reply := null;
    insert into public.chat_after_hours_replies (
      tenant_id, conversation_id, channel, mode, as_of, closed_from, opens_at,
      from_sequence, to_sequence, trigger_message_id, state)
    values (
      v_row.tenant_id, v_row.conversation_id, v_row.channel, v_row.mode, p_now,
      v_row.closed_from, v_row.opens_at, v_row.from_sequence, v_row.to_sequence,
      v_row.last_inbound_id, 'dispatched')
    on conflict (conversation_id, closed_from) where not replay do nothing
    returning id into v_reply;
    if v_reply is not null and public.chat_after_hours_dispatch_internal(v_reply) then
      v_dispatched := v_dispatched + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'dispatched', v_dispatched, 'skipped', v_skipped,
    'retried', v_retried, 'expired', v_expired);
end;
$$;

create or replace function public.chat_after_hours_run_v1()
returns jsonb
language sql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select public.chat_after_hours_run_internal(clock_timestamp());
$$;

comment on function public.chat_after_hours_run_v1() is
  'El trabajador chat_after_hours (20261211234457): con el taller cerrado, despacha a Claude cada conversación de un cliente que lleva unos minutos en calma y no tiene respuesta en el tramo; anota cuando una persona ya contestó; vence plazos y reintenta lo pasajero.';

-- ---------------------------------------------------------------------------
-- 5. Lo que Claude lee: el contexto, al canjear el boleto
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_context_internal(p_reply_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_reply public.chat_after_hours_replies%rowtype;
  v_zone text;
  v_local timestamp;
  v_today date;
  v_hour integer;
  v_days jsonb;
  v_closures jsonb;
  v_messages jsonb;
  v_greeting text;
  v_contact text;
  v_name text;
  v_address text;
  v_map text;
  v_web text;
begin
  select * into v_reply from public.chat_after_hours_replies reply where reply.id = p_reply_id;
  if not found then
    return null;
  end if;
  v_zone := public.workshop_time_zone_internal(v_reply.tenant_id);
  v_local := v_reply.as_of at time zone v_zone;
  v_today := v_local::date;
  v_hour := extract(hour from v_local)::integer;

  -- La semana que viene, día por día, como la dice el calendario del taller.
  with days as (
    select v_today + step as day from generate_series(0, 6) step
  ), periods as (
    select period.open_day, period.opens_at, period.closes_at
      from public.workshop_open_periods_internal(v_reply.tenant_id, v_today, v_today + 6) period
  ), per_day as (
    select days.day,
           jsonb_agg(jsonb_build_object(
               'abre', to_char(periods.opens_at at time zone v_zone, 'HH24:MI'),
               'cierra', to_char(periods.closes_at at time zone v_zone, 'HH24:MI'))
             order by periods.opens_at)
             filter (where periods.open_day is not null) as turnos,
           (select calendar.name
              from public.workshop_calendar_days calendar
             where calendar.tenant_id = v_reply.tenant_id
               and calendar.day = days.day
               and calendar.closed) as cierre
      from days
      left join periods on periods.open_day = days.day
     group by days.day
  )
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'dia', public.chat_after_hours_day_label_internal(per_day.day, v_today),
           'turnos', per_day.turnos,
           'cerrado', case when per_day.turnos is null
                           then coalesce('cerrado: ' || per_day.cierre, 'cerrado') end))
           order by per_day.day)
    into v_days
    from per_day;

  select jsonb_agg(jsonb_build_object(
           'dia', public.chat_after_hours_day_label_internal(calendar.day, v_today),
           'motivo', calendar.name) order by calendar.day)
    into v_closures
    from public.workshop_calendar_days calendar
   where calendar.tenant_id = v_reply.tenant_id
     and calendar.closed
     and calendar.day between v_today + 7 and v_today + 45;

  -- La conversación hasta el último mensaje del cliente que se responde.
  select jsonb_agg(item.message order by item.sequence)
    into v_messages
    from (
      select message.message_sequence as sequence,
             jsonb_strip_nulls(jsonb_build_object(
               'n', message.message_sequence,
               'de', case when message.message_direction = 'inbound' then 'cliente' else 'taller' end,
               'quien', case when message.message_direction <> 'inbound' then
                 case when public.chat_after_hours_is_automatic_internal(message.metadata)
                        then 'el ERP, automático'
                      else coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') end end,
               'cuando', public.chat_after_hours_moment_label_internal(message.created_at, v_today, v_zone),
               'tipo', case
                 when message.metadata->'raw_payload'->'message'->>'type' = 'sticker' then 'sticker'
                 when message.type = 'image' then 'foto'
                 when message.type = 'file' and coalesce(message.metadata->>'content_type', '') like 'audio/%' then 'audio'
                 when message.type = 'file' then 'archivo'
                 when message.type = 'action_request' then 'tarjeta'
                 when message.type = 'video' then 'video'
                 else 'texto' end,
               'texto', case when message.type in ('text', 'action_request')
                             then nullif(left(btrim(coalesce(message.content, '')), 1200), '') end
             )) as message
        from public.messages message
       where message.conversation_id = v_reply.conversation_id
         and message.message_sequence <= v_reply.to_sequence
       order by message.message_sequence desc
       limit 20
    ) item;

  -- Con quién se habla: el saludo que eligió el cliente por WhatsApp; por
  -- Instagram, el primer nombre sólo si parece un nombre.
  if v_reply.channel = 'whatsapp' then
    select public.customer_greeting_internal(customer)
      into v_greeting
      from public.whatsapp_conversation_bindings binding
      join public.customers customer
        on customer.id = binding.customer_id
       and customer.tenant_id = binding.tenant_id
     where binding.conversation_id = v_reply.conversation_id
     order by binding.created_at
     limit 1;
  else
    select split_part(btrim(coalesce(binding.contact_name, '')), ' ', 1)
      into v_contact
      from public.meta_conversation_bindings binding
     where binding.conversation_id = v_reply.conversation_id
     limit 1;
    if v_contact ~ '^[A-ZÁÉÍÓÚÑ][a-záéíóúñü]{1,19}$' then
      v_greeting := v_contact;
    end if;
  end if;

  select coalesce(
           (select nullif(btrim(setting.value), '') from public.website_settings setting
             where setting.tenant_id = v_reply.tenant_id and setting.key = 'business_name'),
           (select tenant.shop_name from public.tenants tenant where tenant.id = v_reply.tenant_id)),
         (select nullif(btrim(setting.value), '') from public.website_settings setting
           where setting.tenant_id = v_reply.tenant_id and setting.key = 'contact_address'),
         coalesce(
           (select nullif(btrim(setting.value), '') from public.website_settings setting
             where setting.tenant_id = v_reply.tenant_id and setting.key = 'business_google_maps_url'),
           (select nullif(btrim(setting.value), '') from public.website_settings setting
             where setting.tenant_id = v_reply.tenant_id and setting.key = 'google_maps_url')),
         (select nullif(btrim(setting.value), '') from public.website_settings setting
           where setting.tenant_id = v_reply.tenant_id and setting.key = 'store_url')
    into v_name, v_address, v_map, v_web;

  return jsonb_strip_nulls(jsonb_build_object(
    'ahora', public.chat_after_hours_day_label_internal(v_today, v_today) || ', '
             || to_char(v_local, 'HH24:MI'),
    'canal', case v_reply.channel when 'whatsapp' then 'WhatsApp' else 'Instagram' end,
    'saludo', jsonb_strip_nulls(jsonb_build_object(
      'nombre', v_greeting,
      'hora', case when v_hour between 5 and 11 then 'buenos días'
                   when v_hour between 12 and 19 then 'buenas tardes'
                   else 'buenas noches' end)),
    'taller', jsonb_strip_nulls(jsonb_build_object(
      'nombre', v_name, 'direccion', v_address, 'mapa', v_map, 'web', v_web)),
    'horario', jsonb_strip_nulls(jsonb_build_object(
      'estado', 'cerrado',
      'cerro', public.chat_after_hours_moment_label_internal(v_reply.closed_from, v_today, v_zone),
      'abre', public.chat_after_hours_moment_label_internal(v_reply.opens_at, v_today, v_zone),
      'proximos_dias', v_days,
      'otros_dias_cerrados', v_closures)),
    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  ));
end;
$$;

create or replace function public.chat_after_hours_allowed_times_internal(p_reply_id uuid)
returns text[]
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Las horas que una respuesta puede nombrar: las del horario que Claude vio.
  with reply as (
    select reply.*, public.workshop_time_zone_internal(reply.tenant_id) as zone,
           (reply.as_of at time zone public.workshop_time_zone_internal(reply.tenant_id))::date as today
      from public.chat_after_hours_replies reply
     where reply.id = p_reply_id
  ), times as (
    select to_char(period.opens_at at time zone reply.zone, 'HH24:MI') as at
      from reply
      cross join lateral public.workshop_open_periods_internal(reply.tenant_id, reply.today, reply.today + 6) period
    union
    select to_char(period.closes_at at time zone reply.zone, 'HH24:MI')
      from reply
      cross join lateral public.workshop_open_periods_internal(reply.tenant_id, reply.today, reply.today + 6) period
    union
    select to_char(reply.closed_from at time zone reply.zone, 'HH24:MI') from reply
    union
    select to_char(reply.opens_at at time zone reply.zone, 'HH24:MI') from reply where reply.opens_at is not null
  )
  select coalesce(array_agg(distinct times.at order by times.at), '{}'::text[]) from times;
$$;

create or replace function public.redeem_chat_after_hours(p_reply_id uuid, p_token text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
as $$
declare
  v_reply public.chat_after_hours_replies%rowtype;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'chat_after_hours_service_only' using errcode = '42501';
  end if;
  if p_reply_id is null or coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  select * into v_reply
    from public.chat_after_hours_replies reply
   where reply.id = p_reply_id
   for update;
  if not found
     or v_reply.state <> 'dispatched'
     or v_reply.token_hash is null
     or v_reply.token_hash <> encode(extensions.digest(p_token, 'sha256'), 'hex')
     or v_reply.lease_until < clock_timestamp() then
    return null;
  end if;
  update public.chat_after_hours_replies reply set
    token_hash = null,
    lease_until = clock_timestamp() + interval '3 minutes',
    facts = reply.facts || jsonb_build_object(
      'horas', to_jsonb(public.chat_after_hours_allowed_times_internal(p_reply_id)),
      'catalogo', coalesce(reply.facts->'catalogo', '[]'::jsonb),
      'consultas', coalesce(reply.facts->'consultas', '0'::jsonb))
   where reply.id = p_reply_id;
  return public.chat_after_hours_context_internal(p_reply_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Lo que Claude puede consultar: el catálogo, en sólo lectura
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_lookup(p_reply_id uuid, p_tool text, p_args jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
as $$
declare
  v_reply public.chat_after_hours_replies%rowtype;
  v_text text;
  v_tokens text[];
  v_result jsonb;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'chat_after_hours_service_only' using errcode = '42501';
  end if;
  select * into v_reply
    from public.chat_after_hours_replies reply
   where reply.id = p_reply_id
   for update;
  if not found or v_reply.state <> 'dispatched' then
    return jsonb_build_object('error', 'Esta respuesta ya no está en curso.');
  end if;
  if coalesce(p_tool, '') <> 'buscar_catalogo' then
    return jsonb_build_object('error', 'Esa consulta no existe.');
  end if;
  if coalesce((v_reply.facts->>'consultas')::integer, 0) >= 6 then
    return jsonb_build_object('error', 'No quedan consultas: responde con lo que tienes.');
  end if;

  v_text := public.unaccent(lower(left(coalesce(p_args->>'texto', ''), 80)));
  -- Cada palabra tiene que estar; un plural se busca por su singular.
  select array_agg(distinct case when length(word) > 4 then regexp_replace(word, 's$', '') else word end)
    into v_tokens
    from regexp_split_to_table(regexp_replace(v_text, '[^a-z0-9]+', ' ', 'g'), '\s+') word
   where length(word) >= 2;
  if coalesce(cardinality(v_tokens), 0) = 0 then
    return jsonb_build_object('error', 'Falta qué buscar.');
  end if;

  -- Sólo productos: un servicio se cotiza con la bici a la vista.
  select jsonb_agg(found.item order by found.rank)
    into v_result
    from (
      select row_number() over (
               order by (coalesce(product.inventory_qty, 0) > 0) desc,
                        public.similarity(public.unaccent(lower(product.name)), v_text) desc,
                        product.name) as rank,
             jsonb_strip_nulls(jsonb_build_object(
               'id', product.id,
               'sku', nullif(btrim(coalesce(product.sku, '')), ''),
               'nombre', left(regexp_replace(
                 coalesce(nullif(btrim(coalesce(product.website_name, '')), ''), product.name),
                 '\s+', ' ', 'g'), 140),
               'marca', nullif(btrim(coalesce(product.brand, '')), ''),
               'precio', case when product.price > 0 then round(product.price) end,
               'hay_stock', case when coalesce(product.track_stock, true)
                                 then coalesce(product.inventory_qty, 0) > 0 end,
               'en_la_web', coalesce(product.show_on_website, false)
                 and coalesce(product.is_published, false)
                 and product.web_hidden_at is null
                 and nullif(btrim(coalesce(product.sku, '')), '') is not null,
               'nombre_web', nullif(btrim(coalesce(product.website_name, '')), '')
             )) as item
        from public.products product
       where product.tenant_id = v_reply.tenant_id
         and product.is_active
         and product.product_type is distinct from 'service'
         and not coalesce(product.is_service, false)
         and (
           select bool_and(public.unaccent(lower(concat_ws(' ',
                    product.name, product.website_name, product.sku, product.brand,
                    product.model, product.category_name))) like '%' || token || '%')
             from unnest(v_tokens) token
         )
       order by 1
       limit 6
    ) found;

  -- Lo que Claude vio queda en el registro: la base revisa contra esto cada
  -- precio de la respuesta.
  update public.chat_after_hours_replies reply set
    facts = reply.facts || jsonb_build_object(
      'catalogo', coalesce(reply.facts->'catalogo', '[]'::jsonb) || coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'sku', entry->>'sku', 'nombre', entry->>'nombre',
                 'precio', entry->'precio', 'hay_stock', entry->'hay_stock')))
          from jsonb_array_elements(coalesce(v_result, '[]'::jsonb)) entry), '[]'::jsonb),
      'consultas', coalesce((reply.facts->>'consultas')::integer, 0) + 1)
   where reply.id = p_reply_id;

  return jsonb_strip_nulls(jsonb_build_object(
    'resultados', coalesce(v_result, '[]'::jsonb),
    'nota', case when v_result is null then
      'Nada con todas esas palabras: prueba con menos palabras o con otra forma de decirlo.' end));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Lo que vuelve de Claude: revisar y, si está prendido, mandar
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_check_internal(
  p_reply public.chat_after_hours_replies, p_text text)
returns text
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
declare
  v_words text;
  v_link text;
  v_host text;
  v_store_host text;
  v_price text;
  v_amount numeric;
  v_time text;
  v_hour text;
begin
  -- Nunca un proveedor: las mismas palabras que se limpian del catálogo.
  v_words := private.supplier_words_v1(p_reply.tenant_id, null);
  if v_words is not null and p_text ~* v_words then
    return 'nombra_proveedor';
  end if;

  -- Sólo enlaces del taller: su tienda y su mapa.
  select lower(regexp_replace(setting.value, '^https?://([^/]+).*$', '\1'))
    into v_store_host
    from public.website_settings setting
   where setting.tenant_id = p_reply.tenant_id
     and setting.key = 'store_url';
  -- Con o sin «https://»: un dominio escrito suelto también es un enlace.
  for v_link in
    select match[1] from regexp_matches(p_text, '(https?://[^\s)>\]]+)', 'gi') match
    union all
    select match[1]
      from regexp_matches(p_text,
        '(?:^|[^a-z0-9/.-])([a-z0-9][a-z0-9-]*(?:\.[a-z0-9-]+)*\.(?:com|cl|net|org|io|app|link|ly|me|co|info|store|shop|xyz)\M)',
        'gi') match
  loop
    v_host := lower(regexp_replace(v_link, '^(https?://)?([^/:?#]+).*$', '\2'));
    if not (
         v_host = coalesce(v_store_host, '-')
         or v_host = 'www.' || coalesce(v_store_host, '-')
         or v_host in ('maps.google.com', 'www.google.com', 'google.com', 'maps.app.goo.gl', 'goo.gl')
       ) then
      return 'enlace_no_permitido';
    end if;
  end loop;

  -- Cada precio, uno que Claude vio en el catálogo.
  for v_price in
    select match[1] from regexp_matches(p_text, '\$\s?([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)', 'g') match
  loop
    v_amount := replace(v_price, '.', '')::numeric;
    if not exists (
      select 1
        from jsonb_array_elements(coalesce(p_reply.facts->'catalogo', '[]'::jsonb)) entry
       where case when jsonb_typeof(entry->'precio') = 'number'
                  then (entry->>'precio')::numeric = v_amount else false end
    ) then
      return 'precio_no_verificado';
    end if;
  end loop;

  -- Cada hora, una del horario que Claude vio (se calcula igual que al
  -- canjear el boleto).
  for v_time in
    select match[1] || ':' || match[2]
      from regexp_matches(p_text, '\m([0-9]{1,2})[:.]([0-5][0-9])\M', 'g') match
  loop
    v_hour := lpad(split_part(v_time, ':', 1), 2, '0') || ':' || split_part(v_time, ':', 2);
    if not (v_hour = any (public.chat_after_hours_allowed_times_internal(p_reply.id))) then
      return 'hora_no_verificada';
    end if;
  end loop;

  return null;
end;
$$;

create or replace function public.chat_after_hours_finish_internal(
  p_reply_id uuid,
  p_result jsonb,
  p_usage jsonb,
  p_model text,
  p_cost_usd numeric,
  p_error_code text,
  p_now timestamptz
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, extensions, pg_temp
as $$
declare
  v_reply public.chat_after_hours_replies%rowtype;
  v_kind text := nullif(btrim(coalesce(p_result->>'tipo', '')), '');
  v_answer boolean := coalesce((p_result->>'responder')::boolean, false);
  v_text text := btrim(regexp_replace(coalesce(p_result->>'respuesta', ''), '[ \t]+\n', E'\n', 'g'));
  v_reason text := nullif(left(btrim(coalesce(p_result->>'por_que', '')), 700), '');
  v_problem text;
  v_span record;
  v_actor uuid;
  v_binding record;
  v_meta record;
  v_claims text;
  v_sub text;
  v_sent jsonb;
  v_prepared jsonb;
begin
  select * into v_reply
    from public.chat_after_hours_replies reply
   where reply.id = p_reply_id
   for update;
  if not found then
    return jsonb_build_object('state', 'missing');
  end if;
  if v_reply.state <> 'dispatched' then
    return jsonb_build_object('state', v_reply.state);
  end if;

  update public.chat_after_hours_replies reply set
    model = left(p_model, 80),
    usage = p_usage,
    cost_usd = p_cost_usd,
    token_hash = null,
    lease_until = null
   where reply.id = p_reply_id;

  if p_error_code is not null then
    update public.chat_after_hours_replies reply set
      state = 'failed',
      error_code = left(p_error_code, 60),
      finished_at = p_now,
      retry_after = case
        when p_error_code in ('sin_conexion', 'proveedor_caido', 'limite', 'respuesta_cortada')
             and reply.attempts < 3 and not reply.replay
          then p_now + interval '5 minutes' end
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'failed', 'error_code', p_error_code);
  end if;

  if v_kind is null or v_kind not in ('horario', 'direccion', 'producto', 'persona', 'saludo', 'no_responder') then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = 'respuesta_invalida', reason = v_reason, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', 'respuesta_invalida');
  end if;

  if not v_answer or v_kind = 'no_responder' then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = 'nada_que_responder', kind = v_kind,
      reason = v_reason, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', 'nada_que_responder');
  end if;

  if char_length(v_text) not between 2 and 900 then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = 'respuesta_invalida', kind = v_kind,
      reason = v_reason, reply_text = left(v_text, 1000), finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', 'respuesta_invalida');
  end if;

  select * into v_reply from public.chat_after_hours_replies reply where reply.id = p_reply_id;
  v_problem := public.chat_after_hours_check_internal(v_reply, v_text);
  if v_problem is not null then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = v_problem, kind = v_kind,
      reason = v_reason, reply_text = v_text, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', v_problem);
  end if;

  -- En sombra, o un ensayo: se guarda lo que habría salido.
  if v_reply.mode = 'shadow' or v_reply.replay
     or public.chat_after_hours_mode_internal(v_reply.tenant_id) <> 'on' then
    update public.chat_after_hours_replies reply set
      state = 'drafted', kind = v_kind, reason = v_reason, reply_text = v_text, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'drafted');
  end if;

  -- Prendido: se vuelve a mirar todo justo antes de mandar.
  select * into v_span from public.chat_after_hours_stretch_internal(v_reply.tenant_id, p_now) span;
  v_problem := case
    when v_span.is_open or v_span.closed_from is distinct from v_reply.closed_from then 'abrio'
    when exists (
      select 1
        from public.messages answer
       where answer.conversation_id = v_reply.conversation_id
         and answer.message_direction = 'outbound'
         and answer.created_at > v_reply.closed_from
         and not public.chat_after_hours_is_automatic_internal(answer.metadata))
      then 'respondio_una_persona'
  end;
  v_actor := public.chat_after_hours_actor_internal(v_reply.tenant_id);
  if v_problem is null and v_actor is null then
    v_problem := 'sin_canal';
  end if;

  if v_problem is null and v_reply.channel = 'whatsapp' then
    select binding.* into v_binding
      from public.whatsapp_conversation_bindings binding
     where binding.conversation_id = v_reply.conversation_id
       and binding.tenant_id = v_reply.tenant_id
     order by binding.created_at
     limit 1;
    if v_binding.id is null or nullif(btrim(coalesce(v_binding.external_wa_id, '')), '') is null then
      v_problem := 'sin_canal';
    elsif not exists (
      select 1
        from public.messages inbound
       where inbound.conversation_id = v_reply.conversation_id
         and inbound.message_direction = 'inbound'
         and inbound.created_at > p_now - interval '23 hours 50 minutes') then
      v_problem := 'ventana_cerrada';
    end if;
  elsif v_problem is null then
    select binding.reply_window_expires_at into v_meta
      from public.meta_conversation_bindings binding
     where binding.conversation_id = v_reply.conversation_id
       and binding.tenant_id = v_reply.tenant_id
     limit 1;
    if v_meta.reply_window_expires_at is null
       or v_meta.reply_window_expires_at < p_now + interval '2 minutes' then
      v_problem := 'ventana_cerrada';
    end if;
  end if;

  if v_problem is not null then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = v_problem, kind = v_kind,
      reason = v_reason, reply_text = v_text, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', v_problem);
  end if;

  if v_reply.channel = 'whatsapp' then
    -- Por la bandeja de siempre, como quien prendió las respuestas.
    v_claims := current_setting('request.jwt.claims', true);
    v_sub := current_setting('request.jwt.claim.sub', true);
    begin
      perform set_config('request.jwt.claims', jsonb_build_object(
        'sub', v_actor, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_actor::text, true);
      v_sent := public.enqueue_whatsapp_message_v1(jsonb_build_object(
        'conversationId', v_reply.conversation_id,
        'phoneNumber', v_binding.external_wa_id,
        'contactName', v_binding.contact_name,
        'customerId', v_binding.customer_id,
        'type', 'text',
        'text', v_text,
        'metadata', jsonb_build_object(
          'source', 'claude_after_hours',
          'client_message_id', 'after-hours:' || v_reply.id::text,
          'after_hours_reply_id', v_reply.id)));
      perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
      perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    exception when others then
      perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
      perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
      update public.chat_after_hours_replies reply set
        state = 'failed', error_code = 'envio_rechazado', kind = v_kind,
        reason = v_reason, reply_text = v_text, finished_at = p_now
       where reply.id = p_reply_id;
      return jsonb_build_object('state', 'failed', 'error_code', 'envio_rechazado');
    end;
    update public.chat_after_hours_replies reply set
      state = 'sent', kind = v_kind, reason = v_reason, reply_text = v_text,
      message_id = nullif(v_sent->>'message_id', '')::uuid,
      finished_at = p_now, sent_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'sent', 'message_id', v_sent->>'message_id');
  end if;

  -- Instagram: la base prepara el envío de Meta y la función lo entrega.
  begin
    v_prepared := public.begin_meta_outbound_send(
      v_actor,
      v_reply.conversation_id,
      'after-hours:' || v_reply.id::text,
      encode(extensions.digest(convert_to(v_reply.conversation_id::text || E'\n' || v_text, 'UTF8'), 'sha256'), 'hex'),
      v_text);
  exception when others then
    v_problem := case when sqlerrm like '%24-hour reply window%' then 'ventana_cerrada' end;
    update public.chat_after_hours_replies reply set
      state = case when v_problem is not null then 'skipped' else 'failed' end,
      skip_reason = v_problem,
      error_code = case when v_problem is null then 'envio_rechazado' end,
      kind = v_kind, reason = v_reason, reply_text = v_text, finished_at = p_now
     where reply.id = p_reply_id;
    return case when v_problem is not null
      then jsonb_build_object('state', 'skipped', 'skip_reason', v_problem)
      else jsonb_build_object('state', 'failed', 'error_code', 'envio_rechazado') end;
  end;
  update public.chat_after_hours_replies reply set
    state = 'sending', kind = v_kind, reason = v_reason, reply_text = v_text,
    meta_attempt_id = nullif(v_prepared->>'attempt_id', '')::uuid,
    lease_until = p_now + interval '2 minutes'
   where reply.id = p_reply_id;
  return jsonb_build_object('state', 'sending', 'deliver', v_prepared, 'text', v_text);
end;
$$;

create or replace function public.finish_chat_after_hours(
  p_reply_id uuid,
  p_result jsonb,
  p_usage jsonb,
  p_model text,
  p_cost_usd numeric,
  p_error_code text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'chat_after_hours_service_only' using errcode = '42501';
  end if;
  return public.chat_after_hours_finish_internal(
    p_reply_id, coalesce(p_result, '{}'::jsonb), p_usage, p_model, p_cost_usd,
    p_error_code, clock_timestamp());
end;
$$;

create or replace function public.chat_after_hours_delivered(p_reply_id uuid, p_outcome jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_ok boolean := coalesce((p_outcome->>'ok')::boolean, false);
  v_message uuid;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'chat_after_hours_service_only' using errcode = '42501';
  end if;
  if coalesce(p_outcome->>'message_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_message := (p_outcome->>'message_id')::uuid;
  end if;
  update public.chat_after_hours_replies reply set
    state = case when v_ok then 'sent' else 'failed' end,
    error_code = case when v_ok then null
                      when coalesce((p_outcome->>'outcome_unknown')::boolean, false) then 'resultado_incierto'
                      else left(coalesce(nullif(p_outcome->>'error_code', ''), 'envio_rechazado'), 60) end,
    message_id = coalesce(v_message, reply.message_id),
    lease_until = null,
    finished_at = clock_timestamp(),
    sent_at = case when v_ok then clock_timestamp() end
   where reply.id = p_reply_id
     and reply.state = 'sending';
  return jsonb_build_object('state', case when found then
    case when v_ok then 'sent' else 'failed' end else 'unchanged' end);
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Ensayar con un mensaje anterior (sólo agentes: nunca sale)
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_replay_v1(p_conversation_id uuid, p_at timestamptz)
returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_conversation public.conversations%rowtype;
  v_span record;
  v_first timestamptz;
  v_last record;
  v_from bigint;
  v_reply uuid;
begin
  select * into v_conversation from public.conversations conversation where conversation.id = p_conversation_id;
  if not found or v_conversation.channel not in ('whatsapp', 'instagram') then
    raise exception 'chat_after_hours_replay_needs_a_customer_chat' using errcode = '22023';
  end if;
  select * into v_span from public.chat_after_hours_stretch_internal(v_conversation.tenant_id, p_at) span;
  if not v_span.has_hours or v_span.is_open then
    raise exception 'chat_after_hours_replay_needs_a_closed_moment' using errcode = '22023';
  end if;
  select min(message.created_at) into v_first
    from public.messages message
   where message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound'
     and message.created_at >= greatest(v_span.closed_from, p_at - interval '23 hours')
     and message.created_at <= p_at;
  if v_first is null then
    raise exception 'chat_after_hours_replay_needs_a_message' using errcode = '22023';
  end if;
  select message.id, message.message_sequence into v_last
    from public.messages message
   where message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound'
     and message.created_at <= p_at
   order by message.message_sequence desc
   limit 1;
  select coalesce(max(previous.message_sequence), 0) into v_from
    from public.messages previous
   where previous.conversation_id = p_conversation_id
     and previous.created_at < v_first;
  insert into public.chat_after_hours_replies (
    tenant_id, conversation_id, channel, mode, replay, as_of, closed_from, opens_at,
    from_sequence, to_sequence, trigger_message_id, state)
  values (
    v_conversation.tenant_id, p_conversation_id, v_conversation.channel, 'shadow', true, p_at,
    v_span.closed_from, v_span.opens_at, v_from, v_last.message_sequence, v_last.id, 'dispatched')
  returning id into v_reply;
  perform public.chat_after_hours_dispatch_internal(v_reply);
  return v_reply;
end;
$$;

comment on function public.chat_after_hours_replay_v1(uuid, timestamptz) is
  'Ensayo: Claude escribe lo que habría contestado a una conversación en un momento cerrado anterior, con el catálogo de hoy. Siempre en sombra (replay = true); sólo para agentes con la base.';

-- ---------------------------------------------------------------------------
-- 9. Lo que lee el ERP y el interruptor
-- ---------------------------------------------------------------------------

create or replace function public.chat_after_hours_overview_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_runtime public.chat_after_hours_runtime%rowtype;
  v_span record;
  v_month_start timestamptz := date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_after_hours_not_allowed' using errcode = '42501';
  end if;
  select * into v_runtime from public.chat_after_hours_runtime runtime where runtime.singleton;
  select * into v_span from public.chat_after_hours_stretch_internal(p_tenant_id, clock_timestamp()) span;

  return jsonb_strip_nulls(jsonb_build_object(
    'mode', public.chat_after_hours_mode_internal(p_tenant_id),
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'enabled', coalesce(v_runtime.enabled, false),
    'quiet_minutes', coalesce(v_runtime.quiet_minutes, 2),
    'has_hours', coalesce(v_span.has_hours, false),
    'open_now', coalesce(v_span.is_open, false),
    'closed_from', case when not v_span.is_open then v_span.closed_from end,
    'opens_at', case when not v_span.is_open then v_span.opens_at end,
    'month_cost_usd', (
      select round(coalesce(sum(reply.cost_usd), 0), 2)
        from public.chat_after_hours_replies reply
       where reply.tenant_id = p_tenant_id
         and reply.created_at >= v_month_start),
    'items', coalesce((
      select jsonb_agg(item.entry order by item.created_at desc, item.id)
        from (
          select reply.created_at, reply.id,
                 jsonb_strip_nulls(jsonb_build_object(
                   'id', reply.id,
                   'conversation_id', reply.conversation_id,
                   'channel', reply.channel,
                   'contact', coalesce(
                     (select nullif(btrim(binding.contact_name), '')
                        from public.whatsapp_conversation_bindings binding
                       where binding.conversation_id = reply.conversation_id
                       order by binding.created_at limit 1),
                     (select nullif(btrim(binding.contact_name), '')
                        from public.meta_conversation_bindings binding
                       where binding.conversation_id = reply.conversation_id limit 1),
                     (select nullif(btrim(conversation.title), '')
                        from public.conversations conversation
                       where conversation.id = reply.conversation_id)),
                   'state', reply.state,
                   'mode', reply.mode,
                   'replay', reply.replay,
                   'skip_reason', reply.skip_reason,
                   'kind', reply.kind,
                   'reply_text', reply.reply_text,
                   'reason', reply.reason,
                   'error_code', reply.error_code,
                   'cost_usd', reply.cost_usd,
                   'as_of', reply.as_of,
                   'created_at', reply.created_at,
                   'finished_at', reply.finished_at,
                   'sent_at', reply.sent_at,
                   'opens_at', reply.opens_at,
                   'message_id', reply.message_id,
                   'products', (
                     select jsonb_agg(distinct entry->>'nombre')
                       from jsonb_array_elements(coalesce(reply.facts->'catalogo', '[]'::jsonb)) entry
                      where reply.reply_text is not null
                        and position(lower(coalesce(entry->>'nombre', '-')) in lower(reply.reply_text)) > 0),
                   'customer_messages', (
                     select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                              'text', case when message.type = 'text'
                                           then left(btrim(coalesce(message.content, '')), 400) end,
                              'kind', case when message.type = 'image' then 'foto'
                                           when message.type = 'file' then 'archivo'
                                           when message.type = 'text' then 'texto'
                                           else message.type end,
                              'at', message.created_at)) order by message.message_sequence)
                       from (
                         select inbound.*
                           from public.messages inbound
                          where inbound.conversation_id = reply.conversation_id
                            and inbound.message_direction = 'inbound'
                            and inbound.message_sequence > reply.from_sequence
                            and inbound.message_sequence <= reply.to_sequence
                          order by inbound.message_sequence desc
                          limit 4
                       ) message)
                 )) as entry
            from public.chat_after_hours_replies reply
           where reply.tenant_id = p_tenant_id
             and reply.created_at > clock_timestamp() - interval '45 days'
           order by reply.created_at desc
           limit 120
        ) item
    ), '[]'::jsonb)
  ));
end;
$$;

create or replace function public.chat_after_hours_set_mode_v1(p_tenant_id uuid, p_mode text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if not public.can_edit_tenant_settings(p_tenant_id) then
    raise exception 'chat_after_hours_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'on') then
    raise exception 'chat_after_hours_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (p_tenant_id, 'chat_after_hours_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value, updated_at = excluded.updated_at;
  -- Quien la prende firma las respuestas en el chat.
  if p_mode = 'on' and auth.uid() is not null then
    insert into public.company_settings (tenant_id, key, value, updated_at)
    values (p_tenant_id, 'chat_after_hours_actor', auth.uid()::text, clock_timestamp())
    on conflict (tenant_id, key) do update
       set value = excluded.value, updated_at = excluded.updated_at;
  end if;
  return public.chat_after_hours_overview_v1(p_tenant_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 10. Claude en los chats lo ve como automático, y el medidor lo cuenta
-- ---------------------------------------------------------------------------

create or replace function public.chat_review_message_json_internal(p_message public.messages)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_message.id,
    'n', p_message.message_sequence,
    'cuando', public.chat_review_stamp_internal(p_message.created_at),
    'de', case p_message.message_direction
      when 'inbound' then 'cliente' else 'taller' end,
    'quien', case when p_message.message_direction <> 'inbound' then
      case
        when p_message.metadata->>'source' = 'claude_after_hours'
             or coalesce(p_message.metadata->>'client_message_id', '') like 'after-hours:%'
          then 'Claude, automático fuera de horario'
        when p_message.metadata->>'source' in (
               'workshop_notice', 'review_request', 'workshop_card_reply')
             or p_message.metadata ? 'workshop_notice_id'
          then 'el ERP, automático'
        else public.erp_actor_display_name(
               p_message.sender_id, p_message.tenant_id)
      end
    end,
    'aviso', nullif(p_message.metadata->>'template_purpose', ''),
    'tipo', case
      when p_message.metadata->'raw_payload'->'message'->>'type' = 'sticker'
        then 'sticker'
      else p_message.type end,
    'texto', nullif(left(coalesce(p_message.content, ''), 1500), ''),
    'boton', nullif(p_message.metadata->'whatsapp_job_action'->>'action', ''),
    'archivo', case when p_message.type in ('file', 'image', 'audio', 'video')
      then nullif(p_message.metadata->>'filename', '') end,
    'adjunto', case
      when p_message.metadata ? 'storage_path'
       and coalesce(p_message.metadata->'raw_payload'->'message'->>'type', '')
             <> 'sticker'
      then jsonb_strip_nulls(jsonb_build_object(
        'formato', p_message.metadata->>'content_type',
        'kb', case
          when coalesce(p_message.metadata->>'size_bytes', '') ~ '^\d{1,12}$'
          then ceil((p_message.metadata->>'size_bytes')::numeric / 1024) end,
        'se_puede_abrir', coalesce(p_message.metadata->>'content_type', '') in (
          'image/jpeg', 'image/png', 'image/webp', 'image/gif',
          'application/pdf')
      )) end,
    'tarjeta', case when p_message.type = 'action_request' then
      jsonb_strip_nulls(jsonb_build_object(
        'accion', p_message.metadata->>'action_type',
        'estado', p_message.metadata->>'status',
        'monto', p_message.metadata->>'amount',
        'trabajo', (
          select card_job.job_number
            from public.mechanic_jobs card_job
           where card_job.tenant_id = p_message.tenant_id
             and (p_message.metadata->>'jobId') ~*
               '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
             and card_job.id = (p_message.metadata->>'jobId')::uuid
        )
      )) end
  ));
$$;

create or replace function private.ai_claude_spend(p_tenant_id uuid, p_since timestamptz)
returns table (assistant bigint, chats bigint, erp_tasks bigint)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select
    (select coalesce(sum(attempt.estimated_cost_microusd), 0)::bigint
       from public.assistant_provider_attempts attempt
      where attempt.tenant_id = p_tenant_id
        and attempt.provider = 'anthropic'
        and attempt.created_at >= p_since)
    + (select coalesce(sum(receipt.external_cost_microusd), 0)::bigint
       from public.assistant_tool_receipts receipt
      where receipt.tenant_id = p_tenant_id
        and receipt.external_provider = 'anthropic'
        and receipt.created_at >= p_since),
    -- Claude en los chats: la revisión y las respuestas fuera de horario.
    (select coalesce(sum(round(review.cost_usd * 1000000)), 0)::bigint
       from public.chat_reviews review
      where review.tenant_id = p_tenant_id
        and review.dispatched_at >= p_since
        and review.cost_usd is not null)
    + (select coalesce(sum(round(reply.cost_usd * 1000000)), 0)::bigint
       from public.chat_after_hours_replies reply
      where reply.tenant_id = p_tenant_id
        and reply.created_at >= p_since
        and reply.cost_usd is not null),
    (select coalesce(sum(event.cost_microusd), 0)::bigint
       from public.ai_usage_events event
      where event.tenant_id = p_tenant_id
        and event.created_at >= p_since)
$$;

-- ---------------------------------------------------------------------------
-- 11. Se suma a la pasada de cada minuto: su nombre, su rama y su reloj. El
--     resto de las tres funciones queda como en 20261211192000.
-- ---------------------------------------------------------------------------

create or replace function public.work_workers_internal()
returns text[]
language sql
immutable
set search_path = pg_catalog
as $$
  select array[
    'catalog_search',
    'chat_after_hours',
    'mail_states',
    'mercadopago',
    'problem_reports_cloud',
    'storefront_publication',
    'supplier_orders',
    'transactional_email',
    'whatsapp_outbox',
    'workshop_notices'
  ];
$$;

create or replace function public.work_run_internal(p_worker text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return jsonb_build_object('rebuilt', public.catalog_search_documents_refresh_v1());
    when 'chat_after_hours' then
      return public.chat_after_hours_run_v1();
    when 'mail_states' then
      return public.mail_states_settle_v1();
    when 'mercadopago' then
      return jsonb_build_object('request_id', public.invoke_mercadopago_preference_worker());
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_run_v1();
    when 'storefront_publication' then
      return jsonb_build_object('request_id', private.invoke_storefront_publication_dispatcher());
    when 'supplier_orders' then
      return public.process_supplier_order_dispatches_v1();
    when 'transactional_email' then
      return jsonb_build_object('request_id', public.invoke_transactional_email_worker());
    when 'whatsapp_outbox' then
      -- Recovery first, as in the job this replaces: what it puts back in
      -- the queue leaves in the same call.
      perform public.recover_whatsapp_outbox_v1();
      return jsonb_build_object('dispatched', public.dispatch_whatsapp_outbox_v1());
    when 'workshop_notices' then
      return public.process_workshop_customer_notices_v1();
    else
      return jsonb_build_object('unknown_worker', p_worker);
  end case;
end;
$$;

create or replace function public.work_next_due_internal(p_worker text, p_now timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  case p_worker
    when 'catalog_search' then
      return public.catalog_search_next_due_internal(p_now);
    when 'chat_after_hours' then
      return public.chat_after_hours_next_due_internal(p_now);
    when 'mail_states' then
      return public.mail_states_next_due_internal(p_now);
    when 'mercadopago' then
      return public.mercadopago_next_due_internal(p_now);
    when 'problem_reports_cloud' then
      return public.problem_reports_cloud_next_due_internal(p_now);
    when 'storefront_publication' then
      return public.storefront_publication_next_due_internal(p_now);
    when 'supplier_orders' then
      return public.supplier_orders_next_due_internal(p_now);
    when 'transactional_email' then
      return public.transactional_email_next_due_internal(p_now);
    when 'whatsapp_outbox' then
      return public.whatsapp_outbox_next_due_internal(p_now);
    when 'workshop_notices' then
      return public.workshop_notices_next_due_internal(p_now);
    else
      return null;
  end case;
end;
$$;

-- ---------------------------------------------------------------------------
-- 12. Permisos: lo interno queda cerrado; la función usa la llave de
--     servicio; el ERP lee y cambia el modo.
-- ---------------------------------------------------------------------------

do $$
declare
  v_function text;
begin
  foreach v_function in array array[
    'public.chat_after_hours_mode_internal(uuid)',
    'public.chat_after_hours_stretch_internal(uuid, timestamptz)',
    'public.chat_after_hours_is_automatic_internal(jsonb)',
    'public.chat_after_hours_actor_internal(uuid)',
    'public.chat_after_hours_day_label_internal(date, date)',
    'public.chat_after_hours_moment_label_internal(timestamptz, date, text)',
    'public.chat_after_hours_pending_internal(timestamptz)',
    'public.chat_after_hours_next_due_internal(timestamptz)',
    'public.chat_after_hours_dispatch_internal(uuid)',
    'public.chat_after_hours_run_internal(timestamptz)',
    'public.chat_after_hours_run_v1()',
    'public.chat_after_hours_context_internal(uuid)',
    'public.chat_after_hours_allowed_times_internal(uuid)',
    'public.chat_after_hours_check_internal(public.chat_after_hours_replies, text)',
    'public.chat_after_hours_finish_internal(uuid, jsonb, jsonb, text, numeric, text, timestamptz)',
    'public.chat_after_hours_replay_v1(uuid, timestamptz)',
    'public.redeem_chat_after_hours(uuid, text)',
    'public.chat_after_hours_lookup(uuid, text, jsonb)',
    'public.finish_chat_after_hours(uuid, jsonb, jsonb, text, numeric, text)',
    'public.chat_after_hours_delivered(uuid, jsonb)',
    'public.chat_after_hours_overview_v1(uuid)',
    'public.chat_after_hours_set_mode_v1(uuid, text)',
    'public.chat_review_message_json_internal(public.messages)',
    'private.ai_claude_spend(uuid, timestamptz)',
    'public.work_workers_internal()',
    'public.work_run_internal(text)',
    'public.work_next_due_internal(text, timestamptz)'
  ]
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_function);
  end loop;
end;
$$;

grant execute on function public.redeem_chat_after_hours(uuid, text) to service_role;
grant execute on function public.chat_after_hours_lookup(uuid, text, jsonb) to service_role;
grant execute on function public.finish_chat_after_hours(uuid, jsonb, jsonb, text, numeric, text) to service_role;
grant execute on function public.chat_after_hours_delivered(uuid, jsonb) to service_role;
grant execute on function public.chat_after_hours_overview_v1(uuid) to authenticated;
grant execute on function public.chat_after_hours_set_mode_v1(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 13. Quién avisa: el mensaje de un cliente y el taller que cambia el modo
-- ---------------------------------------------------------------------------

drop trigger if exists work_wake_after_hours on public.messages;
create trigger work_wake_after_hours after insert on public.messages
  for each row when (new.message_direction = 'inbound'
                     and new.external_provider in ('whatsapp', 'instagram'))
  execute function public.work_wake_from_row('chat_after_hours');

drop trigger if exists work_wake_after_hours_mode on public.company_settings;
create trigger work_wake_after_hours_mode after insert or update of value on public.company_settings
  for each row when (new.key = 'chat_after_hours_mode')
  execute function public.work_wake_from_row('chat_after_hours');

-- Parte en sombra donde hay un canal de WhatsApp o Instagram conectado. Lo
-- que el taller ya decidió no se pisa.
insert into public.company_settings (tenant_id, key, value, updated_at)
select distinct channel.tenant_id, 'chat_after_hours_mode', 'shadow', clock_timestamp()
  from (
    select whatsapp.tenant_id from public.whatsapp_channels whatsapp where whatsapp.is_active
    union
    select meta.tenant_id from public.meta_channels meta where meta.is_active and meta.provider = 'instagram'
  ) channel
on conflict (tenant_id, key) do nothing;

insert into public.work_wakeups (worker, source) values ('chat_after_hours', 'install');

commit;
