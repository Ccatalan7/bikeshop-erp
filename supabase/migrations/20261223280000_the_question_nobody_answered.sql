-- La pregunta que nadie contestó (2026-12-23, R-185).
--
-- Medido en 60 días: en horario de atención, 10 de las 18 preguntas por Instagram no las contestó nadie, y pasada
-- la primera media hora casi nunca llega respuesta. De noche contesta Claude, pero a lo que más le preguntan
-- («¿cómo va mi bicicleta?») respondía «eso se lo dice el equipo», con el dato en el ERP. Y si contestaba una parte
-- y dejaba otra al equipo, la pregunta salía de «Hoy»: a un cliente se le dijo «ahí le respondemos» y nadie le
-- escribió nunca más.
--
--   1. En qué va su bici, con la frase que autoriza la base según lo que se registró.
--   2. Los servicios de la tienda web, con su precio.
--   3. Lo que queda para el equipo queda en «Hoy», aunque Claude haya contestado otra parte.
--   4. Con el taller abierto, lo que nadie contesta: Instagram a los 15 minutos y WhatsApp a los 45. Interruptor
--      aparte (`company_settings.chat_cover_mode`) y parte en sombra: guarda lo que habría dicho.
begin;
set local lock_timeout = '5s';

alter table public.chat_after_hours_replies
  add column if not exists while_open boolean not null default false,
  add column if not exists owes boolean not null default false;
comment on column public.chat_after_hours_replies.while_open is
  'El taller estaba abierto y nadie había contestado. En estas, closed_from es desde cuándo espera el cliente.';
comment on column public.chat_after_hours_replies.owes is
  'Quedó algo que contesta o hace una persona: sigue en «Hoy» aunque Claude haya respondido una parte.';

alter table public.chat_after_hours_replies drop constraint chat_after_hours_replies_kind_check;
alter table public.chat_after_hours_replies add constraint chat_after_hours_replies_kind_check check (
  kind is null or kind in ('horario', 'direccion', 'producto', 'servicio', 'bicicleta', 'persona', 'saludo', 'no_responder'));
alter table public.chat_after_hours_replies drop constraint chat_after_hours_replies_skip_reason_check;
alter table public.chat_after_hours_replies add constraint chat_after_hours_replies_skip_reason_check check (
  skip_reason is null or skip_reason in ('respondio_una_persona', 'nada_que_responder', 'para_el_equipo', 'abrio', 'cerro',
    'ventana_cerrada', 'sin_horario', 'nombra_proveedor', 'enlace_no_permitido', 'precio_no_verificado',
    'hora_no_verificada', 'estado_no_verificado', 'respuesta_invalida', 'sin_canal'));

alter table public.chat_after_hours_runtime
  add column if not exists wait_whatsapp_minutes integer not null default 45 check (wait_whatsapp_minutes between 5 and 480),
  add column if not exists wait_instagram_minutes integer not null default 15 check (wait_instagram_minutes between 5 and 480);

-- ---------------------------------------------------------------- 1. En qué va su bici.
-- Cada bici que un cliente tiene en el taller en el momento [p_at], con la frase que se le puede decir. Sólo lo que
-- alguien registró: nunca un plazo (5 de 125 bicis lo tienen anotado) ni un monto. Sin frase, lo dice una persona.
create or replace function public.job_progress_for_customer_internal(p_tenant_id uuid, p_customer_id uuid, p_at timestamptz)
returns table(job_id uuid, bike text, received_at timestamptz, progress text, ready boolean, settled boolean)
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with job as (
    select job.id, job.bike_id, job.quotation_status, coalesce(job.arrival_date, job.created_at) as received_at,
           case when p_at > clock_timestamp() - interval '10 minutes' then job.status
                else coalesce(past.status, job.status) end as status,
           case when p_at > clock_timestamp() - interval '10 minutes' then null else past.at end as past_at
      from public.mechanic_jobs job
      -- El estado que tenía entonces: el último cambio hasta ese momento o, si no había, de donde partió el primero.
      left join lateral (
        select case when move.occurred_at <= p_at then move.to_status else move.from_status end as status,
               case when move.occurred_at <= p_at then move.occurred_at end as at
          from public.mechanic_job_status_transitions move
         where move.tenant_id = job.tenant_id and move.job_id = job.id
         order by (move.occurred_at <= p_at) desc,
                  case when move.occurred_at <= p_at then move.occurred_at end desc nulls last, move.occurred_at
         limit 1) past on true
     where job.tenant_id = p_tenant_id and job.customer_id = p_customer_id and job.deleted_at is null
       and job.intake_kind = 'bike' and coalesce(job.arrival_date, job.created_at) <= p_at
  ), placed as (
    select job.*, coalesce(status.stage, public.job_status_default_stage(job.status)) as stage,
           -- Presupuesto enviado de verdad y sin respuesta registrada.
           case when coalesce(job.quotation_status, 'pending') = 'pending' then (
             select max(version.last_sent_at) from public.mechanic_job_quote_versions version
              where version.tenant_id = p_tenant_id and version.job_id = job.id and version.last_sent_at <= p_at) end as quote_at,
           (select max(move.occurred_at) from public.mechanic_job_status_transitions move
             where move.tenant_id = p_tenant_id and move.job_id = job.id and move.to_status = job.status
               and move.occurred_at <= p_at) as status_at,
           (p_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today,
           public.workshop_time_zone_internal(p_tenant_id) as zone
      from job
      left join public.job_statuses status on status.tenant_id = p_tenant_id and status.code = job.status
  ), told as (
    select placed.*,
           case
             when placed.status = 'FINALIZADO' then 'está lista para retiro'
             when placed.status = 'RETIRO_SIN_SERVICIO' then 'está lista para retiro, sin el servicio'
             -- Lo que lleva dos semanas quieto no se le cuenta a nadie sin mirarlo.
             when coalesce(placed.status_at, placed.received_at) < p_at - interval '14 days' then null
             when placed.stage in ('recepcion', 'con_cliente') and placed.quote_at is not null then
               'tiene su presupuesto enviado (' || public.chat_after_hours_day_label_internal(
                 (placed.quote_at at time zone placed.zone)::date, placed.today) || ') y falta su respuesta'
             when placed.status in ('PENDIENTE', 'DIAGNOSTICO') and placed.quotation_status is distinct from 'approved' then
               'está en revisión y todavía no se le envía el presupuesto'
             when placed.status in ('PENDIENTE', 'DIAGNOSTICO', 'COMENZAR') then 'está en turno para reparación'
             when placed.status = 'EN_CURSO' then 'está en reparación'
             when placed.status = 'ESPERANDO_REPUESTOS' then 'está en el taller, a la espera de un repuesto'
             when placed.status = 'PROBADO' then 'está en las últimas pruebas' end as progress
      from placed
     where placed.stage is distinct from 'cerrado'
  )
  select told.id, public.bike_name_for_customer_internal(bike.brand, bike.model), told.received_at, told.progress,
         told.stage = 'para_retirar',
         -- Con esto la pregunta queda contestada; en lo demás falta decir para cuándo, y eso lo dice el equipo.
         told.stage = 'para_retirar' or told.progress like 'tiene su presupuesto%'
    from told
    left join public.bikes bike on bike.id = told.bike_id and bike.tenant_id = p_tenant_id
   order by told.received_at desc
$$;
revoke all on function public.job_progress_for_customer_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------- 2. Qué espera respuesta.
create or replace function public.chat_cover_mode_internal(p_tenant_id uuid)
returns text language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select coalesce((
    select case lower(btrim(coalesce(setting.value, ''))) when 'shadow' then 'shadow' when 'on' then 'on' else 'off' end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id and setting.key = 'chat_cover_mode'
     order by setting.updated_at desc nulls last limit 1), 'off')
$$;

-- El turno abierto de [p_at].
create or replace function public.chat_open_turn_internal(p_tenant_id uuid, p_at timestamptz)
returns table(opened_at timestamptz, closes_at timestamptz)
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select period.opens_at, period.closes_at
    from (select (p_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today) clock
    cross join lateral public.workshop_open_periods_internal(p_tenant_id, clock.today - 1, clock.today) period
   where p_at >= period.opens_at and p_at < period.closes_at
   order by period.opens_at desc limit 1
$$;

-- Lo que escribió el cliente desde lo último que le contestó una persona y lo último que ya vio Claude. Mandarle el
-- presupuesto o un comprobante desde otra pantalla también es contestarle.
create or replace function public.chat_waiting_internal(p_tenant_id uuid, p_conversation_id uuid, p_at timestamptz)
returns table(first_at timestamptz, last_at timestamptz, last_id uuid, from_sequence bigint, to_sequence bigint, asks boolean)
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with handled as (
    select greatest(
      coalesce((select max(answer.message_sequence) from public.messages answer
                 where answer.tenant_id = p_tenant_id and answer.conversation_id = p_conversation_id
                   and answer.message_direction = 'outbound' and answer.created_at <= p_at
                   and public.chat_message_class_internal(answer.metadata) in ('chat', 'elsewhere')
                   and not public.agent_today_message_failed_internal(answer.external_status, answer.metadata)), 0),
      coalesce((select max(seen.to_sequence) from public.chat_after_hours_replies seen
                 where seen.tenant_id = p_tenant_id and seen.conversation_id = p_conversation_id
                   and not seen.replay and seen.as_of <= p_at and seen.skip_reason is distinct from 'cerro'), 0)) as sequence
  )
  -- «Gracias» y «ok» no esperan nada: el tiempo corre desde lo primero que sí.
  select min(message.created_at) filter (where public.agent_today_is_question_internal(message.content)), max(message.created_at),
         (array_agg(message.id order by message.message_sequence desc))[1],
         min(message.message_sequence) - 1, max(message.message_sequence),
         bool_or(public.agent_today_is_question_internal(message.content))
    from handled
    join public.messages message
      on message.tenant_id = p_tenant_id and message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound' and message.message_sequence > handled.sequence
     and message.created_at > p_at - interval '23 hours' and message.created_at <= p_at
     and not public.chat_after_hours_is_tap_internal(message.metadata)
  having count(*) > 0
$$;

drop function public.chat_after_hours_pending_internal(timestamptz);
create function public.chat_after_hours_pending_internal(p_now timestamptz)
returns table(tenant_id uuid, mode text, conversation_id uuid, channel text, closed_from timestamptz, opens_at timestamptz,
  first_inbound_at timestamptz, last_inbound_at timestamptz, last_inbound_id uuid, from_sequence bigint, to_sequence bigint,
  staff_replied boolean, due_at timestamptz, while_open boolean)
language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with runtime as (
    select runtime.* from public.chat_after_hours_runtime runtime where runtime.singleton and runtime.enabled
  ), workshops as (
    select distinct setting.tenant_id
      from public.company_settings setting
     where setting.key in ('chat_after_hours_mode', 'chat_cover_mode')
       and lower(btrim(coalesce(setting.value, ''))) in ('shadow', 'on')
  ), stretch as (
    select workshops.tenant_id,
           public.chat_after_hours_mode_internal(workshops.tenant_id) as mode,
           public.chat_cover_mode_internal(workshops.tenant_id) as cover,
           span.is_open, span.closed_from, span.opens_at
      from workshops
      cross join lateral public.chat_after_hours_stretch_internal(workshops.tenant_id, p_now) span
     where span.has_hours
  ), inbound as (
    select stretch.tenant_id, stretch.mode, stretch.closed_from, stretch.opens_at,
           message.conversation_id, conversation.channel,
           min(message.created_at) as first_at,
           min(message.message_sequence) as first_sequence,
           max(message.created_at) as last_at,
           max(message.message_sequence) as last_sequence,
           (array_agg(message.id order by message.message_sequence desc))[1] as last_id
      from stretch
      cross join runtime
      join public.messages message
        on message.tenant_id = stretch.tenant_id
       and message.created_at >= greatest(
             stretch.closed_from - make_interval(mins => greatest(runtime.wait_whatsapp_minutes, runtime.wait_instagram_minutes)),
             p_now - interval '23 hours')
       and message.created_at <= p_now
       and message.message_direction = 'inbound'
       -- Un toque en un botón de una tarjeta o de una plantilla lo contesta el
       -- ERP solo (la respuesta de la tarjeta): no es un mensaje que responder.
       and not public.chat_after_hours_is_tap_internal(message.metadata)
      join public.conversations conversation
        on conversation.id = message.conversation_id
       and conversation.tenant_id = stretch.tenant_id
       and conversation.channel in ('whatsapp', 'instagram')
       and conversation.counterparty_type = 'customer'
       and not coalesce(conversation.is_group, false)
       and conversation.status in ('active', 'pending')
     where stretch.mode in ('shadow', 'on') and not stretch.is_open
       and (message.created_at >= stretch.closed_from
            -- Lo que quedó sin contestar en los últimos minutos del turno no se pierde al cerrar.
            or (stretch.cover = 'on' and exists (
                  select 1 from public.chat_waiting_internal(stretch.tenant_id, message.conversation_id, p_now) waiting
                   where waiting.asks and message.message_sequence > waiting.from_sequence)))
     group by stretch.tenant_id, stretch.mode, stretch.closed_from, stretch.opens_at,
              message.conversation_id, conversation.channel
  )
  select inbound.tenant_id, inbound.mode, inbound.conversation_id, inbound.channel,
         inbound.closed_from, inbound.opens_at, inbound.first_at, inbound.last_at, inbound.last_id,
         inbound.first_sequence - 1,
         inbound.last_sequence,
         exists (
           select 1
             from public.messages answer
            where answer.conversation_id = inbound.conversation_id
              and answer.message_direction = 'outbound'
              and answer.message_sequence >= inbound.first_sequence
              and public.chat_message_class_internal(answer.metadata) = 'chat'),
         inbound.last_at + make_interval(mins => (select runtime.quiet_minutes from runtime)),
         false
    from inbound
   where not exists (
       select 1
         from public.chat_after_hours_replies reply
        where reply.conversation_id = inbound.conversation_id
          and reply.closed_from = inbound.closed_from
          and not reply.replay)
  union all
  -- Con el taller abierto: desde la primera pregunta sin contestar (o desde que abrió), y dos minutos de silencio.
  select stretch.tenant_id, stretch.cover, conversation.id, conversation.channel, waiting.first_at, stretch.opens_at,
         waiting.first_at, waiting.last_at, waiting.last_id, waiting.from_sequence, waiting.to_sequence, false,
         greatest(
           greatest(waiting.first_at, turn.opened_at) + make_interval(mins =>
             case conversation.channel when 'instagram' then runtime.wait_instagram_minutes else runtime.wait_whatsapp_minutes end),
           waiting.last_at + make_interval(mins => runtime.quiet_minutes)),
         true
    from stretch
    cross join runtime
    cross join lateral public.chat_open_turn_internal(stretch.tenant_id, p_now) turn
    join public.conversations conversation
      on conversation.tenant_id = stretch.tenant_id
     and conversation.channel in ('whatsapp', 'instagram')
     and conversation.counterparty_type = 'customer'
     and not coalesce(conversation.is_group, false)
     and conversation.status in ('active', 'pending')
     and conversation.last_message_at > p_now - interval '23 hours'
    cross join lateral public.chat_waiting_internal(stretch.tenant_id, conversation.id, p_now) waiting
   where stretch.is_open and stretch.cover in ('shadow', 'on') and waiting.asks
     and not exists (
       select 1 from public.chat_after_hours_replies reply
        where reply.conversation_id = conversation.id and reply.closed_from = waiting.first_at and not reply.replay)
$$;

-- ---------------------------------------------------------------- 3. Las funciones del motor.
create or replace function public.chat_after_hours_run_internal(p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_runtime public.chat_after_hours_runtime%rowtype;
  v_row record;
  v_reply uuid;
  v_span record;
  v_mode text;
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
    v_mode := case when v_row.while_open then public.chat_cover_mode_internal(v_row.tenant_id)
                   else public.chat_after_hours_mode_internal(v_row.tenant_id) end;
    if v_row.state = 'failed'
       and v_span.has_hours and v_span.is_open = v_row.while_open
       and (v_row.while_open or v_span.closed_from = v_row.closed_from)
       and v_mode in ('shadow', 'on')
       and not exists (
         select 1
           from public.messages answer
          where answer.conversation_id = v_row.conversation_id
            and answer.message_direction = 'outbound'
            and answer.message_sequence > v_row.from_sequence
            and (public.chat_message_class_internal(answer.metadata) = 'chat'
                 or (v_row.while_open and public.chat_message_class_internal(answer.metadata) = 'elsewhere'))) then
      update public.chat_after_hours_replies reply set
        state = 'dispatched',
        attempts = reply.attempts + 1,
        retry_after = null,
        error_code = null,
        finished_at = null,
        mode = v_mode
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
    if v_row.staff_replied or (v_row.opens_at is null and not v_row.while_open) then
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
      from_sequence, to_sequence, trigger_message_id, state, while_open)
    values (
      v_row.tenant_id, v_row.conversation_id, v_row.channel, v_row.mode, p_now,
      v_row.closed_from, v_row.opens_at, v_row.from_sequence, v_row.to_sequence,
      v_row.last_inbound_id, 'dispatched', v_row.while_open)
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
$function$;

create or replace function public.chat_after_hours_allowed_times_internal(p_reply_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    -- Con el taller abierto, closed_from es cuándo escribió el cliente: no es una hora del taller.
    select to_char(reply.closed_from at time zone reply.zone, 'HH24:MI') from reply where not reply.while_open
    union
    select to_char(reply.opens_at at time zone reply.zone, 'HH24:MI') from reply where reply.opens_at is not null
  )
  select coalesce(array_agg(distinct times.at order by times.at), '{}'::text[]) from times;
$function$;

create or replace function public.chat_after_hours_check_internal(p_reply chat_after_hours_replies, p_text text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'pg_temp'
AS $function$
declare
  v_words text;
  v_link text;
  v_host text;
  v_store_host text;
  v_price text;
  v_amount numeric;
  v_time text;
  v_hour text;
  v_said text;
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
    -- «10:30», o «10.30 hrs»; una medida como «1.75-2.40» no es una hora.
    select match[1] || ':' || match[2]
      from regexp_matches(p_text, '\m([0-9]{1,2}):([0-5][0-9])\M', 'g') match
    union all
    select match[1] || ':' || match[2]
      from regexp_matches(p_text, '\m([0-9]{1,2})\.([0-5][0-9])\s*(?:hrs?|h)\M', 'gi') match
  loop
    v_hour := lpad(split_part(v_time, ':', 1), 2, '0') || ':' || split_part(v_time, ':', 2);
    if not (v_hour = any (public.chat_after_hours_allowed_times_internal(p_reply.id))) then
      return 'hora_no_verificada';
    end if;
  end loop;

  -- Lo que dice de su bici, sólo si es lo que está registrado. «Cuándo estará lista» y «todavía no está lista» no
  -- afirman que lo esté.
  v_said := regexp_replace(public.mail_fold_internal(p_text),
    '\m(cuando|si|que|aun no|todavia no|no) (ya )?(esta|este|estara|estaria|quede|quedara|va a estar|va a quedar|se encuentra)( ya)? list[ao]s?\M', ' ', 'g');
  if (v_said ~ '\m(esta|estan|quedo|quedaron|se encuentra|estara|estaran) (ya )?list[ao]s?\M' or v_said ~ '\mlist[ao]s? para (retir|que l[ao])')
     and not exists (select 1 from jsonb_array_elements(coalesce(p_reply.facts->'bicicletas', '[]'::jsonb)) bike
                      where bike->>'en_que_va' ~ 'lista para retiro') then
    return 'estado_no_verificado';
  end if;
  if exists (
    select 1 from unnest(array['en reparacion', 'en turno', 'en revision', 'espera de un repuesto', 'ultimas pruebas', 'presupuesto enviado']) claim
     where strpos(v_said, claim) > 0
       and not exists (select 1 from jsonb_array_elements(coalesce(p_reply.facts->'bicicletas', '[]'::jsonb)) bike
                        where strpos(public.mail_fold_internal(bike->>'en_que_va'), claim) > 0)) then
    return 'estado_no_verificado';
  end if;

  return null;
end;
$function$;

create or replace function public.chat_after_hours_bikes_internal(p_reply chat_after_hours_replies)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Las bicis en el taller de quien escribe, con la frase autorizada. Sólo por WhatsApp, donde el número dice quién
  -- es, y sólo si el chat es de un único cliente. Con más de tres, lo ve una persona.
  with who as (
    select min(binding.customer_id::text)::uuid as customer_id
      from public.whatsapp_conversation_bindings binding
     where p_reply.channel = 'whatsapp' and binding.tenant_id = p_reply.tenant_id
       and binding.conversation_id = p_reply.conversation_id and binding.customer_id is not null
    having count(distinct binding.customer_id) = 1
  )
  select case when count(*) between 1 and 3 then jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'bicicleta', bike.bike,
           'recibida', public.chat_after_hours_day_label_internal(
             (bike.received_at at time zone public.workshop_time_zone_internal(p_reply.tenant_id))::date,
             (p_reply.as_of at time zone public.workshop_time_zone_internal(p_reply.tenant_id))::date),
           'en_que_va', bike.progress,
           'lo_dice_el_equipo', case when bike.progress is null then 'en qué va'
                                     when not bike.settled then 'para cuándo estará lista' end)) order by bike.received_at desc) end
    from who
    cross join lateral public.job_progress_for_customer_internal(p_reply.tenant_id, who.customer_id, p_reply.as_of) bike
$function$;

create or replace function public.chat_after_hours_context_internal(p_reply_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
  v_name text;
  v_address text;
  v_map text;
  v_web text;
  v_closes timestamptz;
begin
  select * into v_reply from public.chat_after_hours_replies reply where reply.id = p_reply_id;
  if not found then
    return null;
  end if;
  v_zone := public.workshop_time_zone_internal(v_reply.tenant_id);
  v_local := v_reply.as_of at time zone v_zone;
  v_today := v_local::date;
  v_hour := extract(hour from v_local)::integer;
  if v_reply.while_open then
    select turn.closes_at into v_closes from public.chat_open_turn_internal(v_reply.tenant_id, v_reply.as_of) turn;
  end if;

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

  -- La conversación hasta ahora: lo que el ERP mandó después de la pregunta puede haberla contestado.
  select jsonb_agg(item.message order by item.sequence)
    into v_messages
    from (
      select message.message_sequence as sequence,
             jsonb_strip_nulls(jsonb_build_object(
               'n', message.message_sequence,
               'de', case when message.message_direction = 'inbound' then 'cliente' else 'taller' end,
               'quien', case when message.message_direction <> 'inbound' then
                 case public.chat_message_class_internal(message.metadata)
                      when 'automatic' then 'el ERP, automático'
                      when 'elsewhere' then coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') || ', desde otra pantalla'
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
               'boton', case when public.chat_after_hours_is_tap_internal(message.metadata)
                             then true end,
               'texto', case when message.type in ('text', 'action_request')
                             then nullif(left(btrim(coalesce(message.content, '')), 1200), '') end
             )) as message
        from public.messages message
       where message.conversation_id = v_reply.conversation_id
         and (message.message_sequence <= v_reply.to_sequence or message.created_at <= v_reply.as_of)
       order by message.message_sequence desc
       limit 20
    ) item;

  -- Con quién se habla: el saludo que eligió el cliente por WhatsApp.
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
  end if;
  -- Por Instagram el nombre visible suele ser un apodo, una marca o un
  -- usuario («Bici…»): se saluda sin nombre (2026-12-11, ensayo con 25 casos).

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
      'estado', case when v_reply.while_open then 'abierto' else 'cerrado' end,
      'cerro', case when not v_reply.while_open then
        public.chat_after_hours_moment_label_internal(v_reply.closed_from, v_today, v_zone) end,
      'cierra', public.chat_after_hours_moment_label_internal(v_closes, v_today, v_zone),
      'abre', case when not v_reply.while_open then
        public.chat_after_hours_moment_label_internal(v_reply.opens_at, v_today, v_zone) end,
      'proximos_dias', v_days,
      'otros_dias_cerrados', v_closures)),
    'minutos_esperando', case when v_reply.while_open then
      floor(extract(epoch from v_reply.as_of - v_reply.closed_from) / 60)::integer end,
    'bicicletas', public.chat_after_hours_bikes_internal(v_reply),
    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  ));
end;
$function$;

create or replace function public.redeem_chat_after_hours(p_reply_id uuid, p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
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
      'bicicletas', coalesce(public.chat_after_hours_bikes_internal(reply), '[]'::jsonb),
      'consultas', coalesce(reply.facts->'consultas', '0'::jsonb))
   where reply.id = p_reply_id;
  return public.chat_after_hours_context_internal(p_reply_id)
    || case when v_reply.asked_model is null then '{}'::jsonb else jsonb_build_object('modelo', v_reply.asked_model) end;
end;
$function$;

create or replace function public.chat_after_hours_lookup(p_reply_id uuid, p_tool text, p_args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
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
  select array_agg(distinct public.search_word_pattern_internal(word))
    into v_tokens
    from regexp_split_to_table(regexp_replace(v_text, '[^a-z0-9]+', ' ', 'g'), '\s+') word
   where length(word) >= 2;
  if coalesce(cardinality(v_tokens), 0) = 0 then
    return jsonb_build_object('error', 'Falta qué buscar.');
  end if;

  -- Los productos y, si la función los pide, los servicios que la tienda web publica con su precio.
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
               'tipo', case when product.is_service then 'servicio' end,
               'marca', nullif(btrim(coalesce(product.brand, '')), ''),
               'precio', case when product.price > 0 then round(product.price) end,
               'hay_stock', case when not coalesce(product.is_service, false) and coalesce(product.track_stock, true)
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
         and case when coalesce(product.is_service, false) or product.product_type = 'service' then
               coalesce((p_args->>'servicios')::boolean, false) and product.is_service and product.price > 0
               and coalesce(product.show_on_website, false) and coalesce(product.is_published, false)
               and product.web_hidden_at is null
             else true end
         and (
           select bool_and(public.unaccent(lower(concat_ws(' ',
                    product.name, product.website_name, product.sku, product.brand,
                    product.model, product.category_name))) ~ token)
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
$function$;

create or replace function public.chat_after_hours_finish_internal(p_reply_id uuid, p_result jsonb, p_usage jsonb, p_model text, p_cost_usd numeric, p_error_code text, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_reply public.chat_after_hours_replies%rowtype;
  v_kind text := nullif(btrim(coalesce(p_result->>'tipo', '')), '');
  v_answer boolean := coalesce((p_result->>'responder')::boolean, false);
  v_text text := btrim(regexp_replace(coalesce(p_result->>'respuesta', ''), '[ \t]+\n', E'\n', 'g'));
  v_reason text := nullif(left(btrim(coalesce(p_result->>'por_que', '')), 700), '');
  v_problem text;
  v_mode text;
  v_owes boolean;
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

  if v_kind is null or v_kind not in ('horario', 'direccion', 'producto', 'servicio', 'bicicleta', 'persona', 'saludo', 'no_responder') then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = 'respuesta_invalida', reason = v_reason, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', 'respuesta_invalida');
  end if;

  -- Lo que queda para una persona sigue en «Hoy», aunque se haya contestado otra parte.
  v_owes := v_kind = 'persona' or (v_kind <> 'no_responder' and coalesce((p_result->>'queda_para_el_equipo')::boolean, false));
  update public.chat_after_hours_replies reply set owes = v_owes where reply.id = p_reply_id;

  -- Con el taller abierto no se avisa que alguien va a responder: eso no contesta nada.
  if v_kind = 'persona' and (v_reply.while_open or not v_answer) then
    update public.chat_after_hours_replies reply set
      state = 'skipped', skip_reason = 'para_el_equipo', kind = v_kind,
      reason = v_reason, reply_text = nullif(left(v_text, 1000), ''), finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'skipped', 'skip_reason', 'para_el_equipo');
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

  -- El trabajo cambió mientras escribía: se vuelve a preguntar con lo de ahora.
  if not v_reply.replay and v_reply.facts ? 'bicicletas' and v_kind = 'bicicleta' then
    v_reply.as_of := p_now;
    if (select jsonb_agg(bike->'en_que_va') from jsonb_array_elements(public.chat_after_hours_bikes_internal(v_reply)) bike)
       is distinct from (select jsonb_agg(bike->'en_que_va') from jsonb_array_elements(v_reply.facts->'bicicletas') bike) then
      update public.chat_after_hours_replies reply set
        state = 'failed', error_code = 'cambio_el_trabajo', kind = v_kind, reason = v_reason, finished_at = p_now,
        as_of = p_now, retry_after = case when reply.attempts < 3 then p_now end
       where reply.id = p_reply_id;
      return jsonb_build_object('state', 'failed', 'error_code', 'cambio_el_trabajo');
    end if;
  end if;

  -- En sombra, o un ensayo: se guarda lo que habría salido.
  v_mode := case when v_reply.while_open then public.chat_cover_mode_internal(v_reply.tenant_id)
                 else public.chat_after_hours_mode_internal(v_reply.tenant_id) end;
  if v_reply.mode = 'shadow' or v_reply.replay or v_mode <> 'on' then
    update public.chat_after_hours_replies reply set
      state = 'drafted', kind = v_kind, reason = v_reason, reply_text = v_text, finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_build_object('state', 'drafted');
  end if;

  -- Prendido: se vuelve a mirar todo justo antes de mandar.
  select * into v_span from public.chat_after_hours_stretch_internal(v_reply.tenant_id, p_now) span;
  v_problem := case
    when v_reply.while_open and not v_span.is_open then 'cerro'
    when not v_reply.while_open and (v_span.is_open or v_span.closed_from is distinct from v_reply.closed_from) then 'abrio'
    when exists (
      select 1
        from public.messages answer
       where answer.conversation_id = v_reply.conversation_id
         and answer.message_direction = 'outbound'
         and answer.message_sequence > v_reply.from_sequence
         and (public.chat_message_class_internal(answer.metadata) = 'chat'
              or (v_reply.while_open and public.chat_message_class_internal(answer.metadata) = 'elsewhere')))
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
$function$;

create or replace function public.chat_after_hours_replay_v1(p_conversation_id uuid, p_at timestamp with time zone, p_model text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_conversation public.conversations%rowtype;
  v_span record;
  v_first timestamptz;
  v_last record;
  v_from bigint;
  v_reply uuid;
  v_wait record;
begin
  select * into v_conversation from public.conversations conversation where conversation.id = p_conversation_id;
  if not found or v_conversation.channel not in ('whatsapp', 'instagram') then
    raise exception 'chat_after_hours_replay_needs_a_customer_chat' using errcode = '22023';
  end if;
  select * into v_span from public.chat_after_hours_stretch_internal(v_conversation.tenant_id, p_at) span;
  if not v_span.has_hours then
    raise exception 'chat_after_hours_replay_needs_hours' using errcode = '22023';
  end if;
  -- Con el taller abierto: lo que esperaba respuesta en ese momento.
  if v_span.is_open then
    select * into v_wait from public.chat_waiting_internal(v_conversation.tenant_id, p_conversation_id, p_at) waiting;
    if v_wait.last_id is null then
      raise exception 'chat_after_hours_replay_needs_a_message' using errcode = '22023';
    end if;
    insert into public.chat_after_hours_replies (
      tenant_id, conversation_id, channel, mode, replay, as_of, closed_from, opens_at,
      from_sequence, to_sequence, trigger_message_id, state, asked_model, while_open)
    values (
      v_conversation.tenant_id, p_conversation_id, v_conversation.channel, 'shadow', true, p_at,
      coalesce(v_wait.first_at, v_wait.last_at), v_span.opens_at, v_wait.from_sequence, v_wait.to_sequence, v_wait.last_id, 'dispatched', p_model, true)
    returning id into v_reply;
    perform public.chat_after_hours_dispatch_internal(v_reply);
    return v_reply;
  end if;
  select min(message.created_at) into v_first
    from public.messages message
   where message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound'
     and not public.chat_after_hours_is_tap_internal(message.metadata)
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
    from_sequence, to_sequence, trigger_message_id, state, asked_model)
  values (
    v_conversation.tenant_id, p_conversation_id, v_conversation.channel, 'shadow', true, p_at,
    v_span.closed_from, v_span.opens_at, v_from, v_last.message_sequence, v_last.id, 'dispatched', p_model)
  returning id into v_reply;
  perform public.chat_after_hours_dispatch_internal(v_reply);
  return v_reply;
end;
$function$;

-- ---------------------------------------------------------------- 4. Quien lee estas respuestas.
do $patch$
declare
  overview text := pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure);
  chats text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'agent_today_chats_internal'));
  exam text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'claude_exam_queue_internal'));
  head_at constant text := 'FUNCTION public.chat_after_hours_overview_v1(p_tenant_id uuid)';
  mode_at constant text := $a$    'mode', public.chat_after_hours_mode_internal(p_tenant_id),$a$;
  item_at constant text := $a$                   'mode', reply.mode,$a$;
  replay_at constant text := $a$                 and not latest.replay$a$;
  promised_at constant text := $a$bool_or(reply.state = 'sent' and reply.kind = 'persona' and not delivery.failed) as promised,$a$;
  answered_at constant text := $a$bool_or((reply.state = 'sent' and reply.kind is distinct from 'persona' and not delivery.failed)$a$;
  exam_at constant text := $a$                and reply.kind is not null$a$;
begin
  if to_regprocedure('public.chat_after_hours_overview_internal(uuid,boolean)') is null then
    if cardinality(string_to_array(overview, head_at)) <> 2 or cardinality(string_to_array(overview, mode_at)) <> 2
       or cardinality(string_to_array(overview, item_at)) <> 2 or cardinality(string_to_array(overview, replay_at)) <> 2 then
      raise exception 'Revisar la definición actual de chat_after_hours_overview_v1';
    end if;
    execute replace(replace(replace(replace(overview,
      head_at, 'FUNCTION public.chat_after_hours_overview_internal(p_tenant_id uuid, p_day boolean)'),
      mode_at, mode_at || $b$
    'cover_mode', case when p_day then public.chat_cover_mode_internal(p_tenant_id) end,
    'wait_whatsapp_minutes', case when p_day then v_runtime.wait_whatsapp_minutes end,
    'wait_instagram_minutes', case when p_day then v_runtime.wait_instagram_minutes end,$b$),
      item_at, item_at || $b$
                   'while_open', case when reply.while_open then true end,
                   'owes', case when reply.owes then true end,$b$),
      replay_at, replay_at || $b$
                 and (p_day or not latest.while_open)$b$);
  end if;
  if strpos(chats, 'reply.owes') = 0 then
    if cardinality(string_to_array(chats, promised_at)) <> 2 or cardinality(string_to_array(chats, answered_at)) <> 2 then
      raise exception 'Revisar la definición actual de agent_today_chats_internal';
    end if;
    execute replace(replace(chats,
      promised_at, $b$bool_or(reply.state = 'sent' and (reply.kind = 'persona' or reply.owes) and not delivery.failed) as promised,$b$),
      answered_at, $b$bool_or((reply.state = 'sent' and reply.kind is distinct from 'persona' and not reply.owes and not delivery.failed)$b$);
  end if;
  -- El examen de un modelo nuevo compara con respuestas hechas con lo que Claude ve hoy.
  if strpos(exam, $a$reply.facts ? 'bicicletas'$a$) = 0 then
    if cardinality(string_to_array(exam, exam_at)) <> 2 then
      raise exception 'Revisar la definición actual de claude_exam_queue_internal';
    end if;
    execute replace(exam, exam_at, exam_at || $b$ and reply.facts ? 'bicicletas'$b$);
  end if;
end
$patch$;

-- La app publicada muestra sólo lo de fuera de horario; la que trae el interruptor pide también lo de día.
create or replace function public.chat_after_hours_overview_v1(p_tenant_id uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select public.chat_after_hours_overview_internal(p_tenant_id, false)
$$;
create or replace function public.chat_after_hours_overview_v2(p_tenant_id uuid)
returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select public.chat_after_hours_overview_internal(p_tenant_id, true)
$$;

create or replace function public.chat_cover_set_mode_v1(p_tenant_id uuid, p_mode text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
begin
  if not public.can_edit_tenant_settings(p_tenant_id) then
    raise exception 'chat_after_hours_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'on') then
    raise exception 'chat_after_hours_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (p_tenant_id, 'chat_cover_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update set value = excluded.value, updated_at = excluded.updated_at;
  -- Quien la prende firma las respuestas en el chat, salvo que ya haya alguien.
  if p_mode = 'on' and auth.uid() is not null then
    insert into public.company_settings (tenant_id, key, value, updated_at)
    values (p_tenant_id, 'chat_after_hours_actor', auth.uid()::text, clock_timestamp())
    on conflict (tenant_id, key) do nothing;
  end if;
  return public.chat_after_hours_overview_v2(p_tenant_id);
end
$$;

-- Donde Claude ya contesta de noche, de día parte en sombra.
insert into public.company_settings (tenant_id, key, value, updated_at)
select setting.tenant_id, 'chat_cover_mode', 'shadow', clock_timestamp()
  from public.company_settings setting
 where setting.key = 'chat_after_hours_mode' and lower(btrim(coalesce(setting.value, ''))) in ('shadow', 'on')
on conflict (tenant_id, key) do nothing;

revoke all on function public.chat_cover_mode_internal(uuid), public.chat_open_turn_internal(uuid, timestamptz),
  public.chat_waiting_internal(uuid, uuid, timestamptz), public.chat_after_hours_pending_internal(timestamptz),
  public.chat_after_hours_bikes_internal(public.chat_after_hours_replies),
  public.chat_after_hours_overview_internal(uuid, boolean) from public, anon, authenticated, service_role;
revoke all on function public.chat_after_hours_overview_v2(uuid), public.chat_cover_set_mode_v1(uuid, text) from public, anon, service_role;
grant execute on function public.chat_after_hours_overview_v2(uuid), public.chat_cover_set_mode_v1(uuid, text) to authenticated;

commit;
