-- Vuelta atrás de 20261231330000_today_calculates_each_thing_once.sql: cada función queda como estaba el 30-12-2026 a las 10:15, leída de producción.
-- Sólo cambia cómo se calcula: se puede correr en cualquier momento.
begin;
set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.workshop_open_periods_internal(p_tenant_id uuid, p_from date, p_to date)
 RETURNS TABLE(open_day date, opens_at timestamp with time zone, closes_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Los turnos abiertos del taller, día por día de [p_from] a [p_to] (fechas
  -- del taller): los de su semana, menos sus días cerrados. Un feriado que el
  -- taller trabaja tiene el horario de su semana.
  with tz as (
    select public.workshop_time_zone_internal(p_tenant_id) as zone_name
  ), days as (
    select p_from + step as open_day
      from generate_series(0, greatest(p_to - p_from, -1)) as step
  )
  select days.open_day,
         (days.open_day + shift.opens) at time zone tz.zone_name,
         (days.open_day + shift.closes) at time zone tz.zone_name
    from days
    cross join tz
    join public.workshop_week_hours_internal(p_tenant_id) shift
      on shift.dow = extract(dow from days.open_day)::integer
   where not exists (
     select 1 from public.workshop_calendar_days calendar
      where calendar.tenant_id = p_tenant_id
        and calendar.day = days.open_day
        and calendar.closed)
   order by 2;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_work_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), active as (
    select a.job_id, a.job_number, a.intake_kind, a.deadline
      from public.workshop_active_jobs_internal_v1(p_tenant_id) a
  ), plans as (
    select p.job_id, p.plan
      from public.mechanic_job_step_plans_internal(
             p_tenant_id, coalesce((select array_agg(job_id) from active), '{}'::uuid[])) p
  ), chats as materialized (
    select * from public.agent_today_chats_internal(p_tenant_id, p_now)
  ), asks as materialized (
    -- Lo que Claude leyó en un chat y todavía nadie resolvió.
    select action.id, action.kind, action.job_id, action.conversation_id, action.payload, action.quote, action.created_at,
           jsonb_typeof(coalesce(nullif(action.payload->'lineas', '[]'::jsonb), nullif(action.payload->'cambios', '[]'::jsonb)))
             is not distinct from 'array' as has_lines,
           -- En qué paso está el trabajo según el chat. El sí escrito a un
           -- presupuesto también es un paso.
           case when action.kind = 'quote_approval' then 'approve' else action.payload->>'paso' end as step,
           public.chat_review_task_closes_with_internal(action.payload) as closes_with,
           public.chat_review_is_complaint_internal(action.payload, action.quote) as complaint,
           told.at as told_at, told.item as told,
           -- Y lo que el cliente escribió después de esa lectura: puede cambiarlo.
           nullif(coalesce(public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote), '[]'::jsonb)
                    || coalesce(since.item, '[]'::jsonb), '[]'::jsonb) as messages, since.item as said_after
      from public.chat_review_actions action
      cross join lateral (select public.chat_review_said_after_internal(p_tenant_id, action.review_id) as item) since
      left join lateral (
        select m.created_at as at, jsonb_strip_nulls(jsonb_build_object('at', m.created_at, 'from_customer', m.message_direction = 'inbound',
                 'by', case when m.message_direction = 'outbound'
                   then nullif(split_part(btrim(coalesce(public.erp_actor_display_name(m.sender_id, m.tenant_id), '')), ' ', 1), '') end)) as item
          from public.messages m
         where m.tenant_id = p_tenant_id
           and m.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)) told on true
     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized (
    -- Pasada su hora deja de mandar en la lista: si la bici sigue aquí, vuelve
    -- a su lugar y dice que quedó de venir.
    select visit.*, (visit.expected_from at time zone zone.z)::date = (p_now at time zone zone.z)::date
             and visit.expected_to > p_now - interval '1 hour' as today,
           jsonb_strip_nulls(jsonb_build_object('id', visit.id, 'from', visit.expected_from, 'to', visit.expected_to,
             'purpose', visit.purpose, 'said', visit.said, 'said_at', visit.said_at)) as item
      from public.customer_visits visit cross join zone
     where visit.tenant_id = p_tenant_id and visit.replaced_at is null
       and (visit.expected_to at time zone zone.z)::date >= (p_now at time zone zone.z)::date
       and visit.expected_from < p_now + interval '8 days'
  ), missing as materialized (
    select public.agent_today_missing_internal(p_tenant_id, array(
             select plans.job_id from plans where plans.plan->>'stage' in ('recepcion', 'con_cliente', 'taller'))) as by_job
  ), jobs as materialized (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
           -- Como se llama en la tabla de este taller.
           (select status.name from public.job_statuses status
             where status.id = job.status_id and status.tenant_id = p_tenant_id) as status_name,
           case when ready.it then 'prepare_quote' else pending.step end as step, ready.it as ready_to_quote,
           plans.plan ? 'missing' as move_plan,
           plans.plan->>'presented_at' is not null as presented,
           coalesce((plans.plan->>'balance')::numeric, 0) as balance,
           coalesce((plans.plan->>'total')::numeric, 0) as total,
           customer.id as customer_id, customer.name as customer_name,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike,
           chat.conversation_id, chat.last_at as chat_at, chat.last_text, chat.last_from_customer, chat.channel,
           chat.answered_sequence, chat.asked_at, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(asked.said, chat.asked_text) as waiting_text, coalesce(asked.since, chat.asked_at) as waiting_since,
           coalesce(chat.promised, false) as promised, job.status_updated_at,
           (plans.plan#>>'{facts,finished_at}')::timestamptz as finished_at,
           coalesce((plans.plan#>>'{facts,received_at}')::timestamptz, case when bikeless.it then job.created_at end) as received_at,
           bikeless.it as without_bike,
           (plans.plan#>>'{facts,queued_at}')::timestamptz as queued_at,
           (plans.plan->>'quote_sent_at')::timestamptz as quote_sent_at,
           missing.by_job->(active.job_id::text) as missing,
           lines.id as lines_id, lines.created_at as lines_at,
           public.agent_today_ask_internal(lines.id, lines.payload, lines.quote, lines.created_at, lines.messages)
             || jsonb_strip_nulls(jsonb_build_object('total_after', case when lines.id is not null then (
                  select coalesce((plans.plan->>'total')::numeric, 0) + public.chat_review_lines_delta_internal(lines.payload)
                    from public.mechanic_job_items item
                   where item.tenant_id = p_tenant_id and item.job_id = active.job_id
                  having abs(coalesce(sum(item.quantity * item.unit_price), 0) - coalesce((plans.plan->>'total')::numeric, 0)) < 1) end)) as lines_item,
           public.agent_today_ask_internal(reply.id, reply.payload, reply.quote, reply.created_at, reply.messages) as reply_item,
           public.agent_today_ask_internal(quoting.id, quoting.payload, quoting.quote, quoting.created_at, quoting.messages) as quoting_item,
           said.id as said_id, said.step as said_step, said.told_at as said_at,
           public.agent_today_ask_internal(said.id, said.payload, said.quote, said.created_at, said.messages)
             || case when said.step = 'adjust_quote'
                  then public.chat_review_leaves_internal(p_tenant_id, active.job_id, said.payload) else '{}'::jsonb end as said_ask,
           case when said.id is not null then coalesce(said.told, '{}'::jsonb)
             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id, 'after', said.said_after) end as said_item,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      cross join missing
      cross join lateral (select public.job_move_pending_step_internal_v1(plans.plan) as step) pending
      cross join lateral (select coalesce(active.intake_kind, '') not in ('bike', 'component') as it) bikeless
      -- No queda nada por mirar: sigue el presupuesto, si el plan lo deja abrir.
      cross join lateral (select case when pending.step = 'diagnose' and plans.plan->'steps' @> '[{"code":"prepare_quote"}]'
        then public.job_is_ready_to_quote_internal(p_tenant_id, active.job_id, missing.by_job->(active.job_id::text)->'asks') else false end as it) ready
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join lateral public.agent_today_asked_internal(p_tenant_id, chat.conversation_id, chat.answered_sequence, p_now) asked on chat.waits_answer
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.has_lines order by a.created_at desc limit 1) lines on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and (a.closes_with = 'reply' or a.complaint) order by a.created_at desc limit 1) reply on true
      left join lateral (
        select a.* from asks a where a.job_id = active.job_id and a.kind = 'task' and not a.has_lines and a.step is null
           and a.closes_with = 'quote' order by a.created_at desc limit 1) quoting on true
      left join lateral (
        -- El chat va más adelante que la tabla, y nadie movió el trabajo desde
        -- que Claude lo leyó.
        select a.* from asks a where a.job_id = active.job_id and a.step is not null
           and public.chat_review_step_pending_internal(job, a.step)
           -- Mover el trabajo no contesta lo del precio.
           and (a.step = 'adjust_quote' or coalesce(job.status_updated_at, job.created_at) <= a.created_at)
         order by a.created_at desc limit 1) said on true
      left join lateral (
        -- Quien viene a dejar otra bici no viene por este trabajo.
        select v.id, v.expected_from, v.today, v.item from visits v
         where v.job_id = active.job_id
            or (v.job_id is null and v.customer_id = job.customer_id and v.purpose <> 'dropoff')
         order by v.expected_from limit 1) visit on true
  ), picked as materialized (
    select jobs.job_id, pick.place, pick.kind, pick.grp, pick.rank, pick.sort_at
      from jobs
      cross join lateral (
        select v.place, v.kind, v.grp, v.rank, v.sort_at
          from (values
            -- Lo acordado en el chat con líneas que el trabajo no tiene, o con
            -- otro precio.
            (1, 'job_lines', 'first', 10, jobs.lines_at, jobs.lines_id is not null),
            -- Le pareció caro. Para las versiones que no lo conocen, es contestarle.
            (1.5, 'job_reply', 'first', case when jobs.promised then 8 else 11 end, jobs.said_at, jobs.said_step = 'adjust_quote'),
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.waiting_since, jobs.waits_answer),
            -- El taller ya lo dijo en el chat y falta en la tabla. Va con el tipo
            -- de siempre para las versiones que no conocen `said`.
            (3, case jobs.stage when 'taller' then 'job_workshop' when 'recepcion' then 'job_workshop' when 'para_retirar' then 'job_pickup'
                  else case when jobs.visit_today then 'visit' else 'ask' end end,
                case when jobs.visit_today then 'pickup' else 'first' end, case when jobs.visit_today then 4 else 12 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.said_at),
                jobs.said_step in ('finish', 'decline', 'deliver', 'approve')),
            (4, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null
                      or ((jobs.ready_to_quote or jobs.without_bike) and jobs.received_at < p_now - interval '1 hour')))),
            -- El presupuesto salió sin algo que pide el diagnóstico: antes de que
            -- conteste es cuando sirve.
            (4.5, 'job_quote', 'first', 35, jobs.quote_sent_at,
                jobs.missing is not null and jobs.stage = 'con_cliente' and jobs.quote_sent_at > p_now - interval '4 days'),
            -- Terminada, y quedó de venir o se conversó hace poco.
            (5, 'job_pickup', 'pickup', case when jobs.visit_today then 5 when jobs.visit_id is null then 10 else 30 end,
                jobs.visit_from,
                jobs.stage = 'para_retirar'
                and (jobs.visit_id is not null or jobs.chat_at > p_now - interval '72 hours')),
            -- Primero la que vienen a buscar hoy, después la prometida, después
            -- la que ya está en curso.
            (6, 'job_workshop', 'workshop', case when jobs.visit_today then 2
                                                 when jobs.deadline < p_now + interval '1 day' then 5
                                                 when jobs.status_code = 'EN_CURSO' then 10 else 20 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.deadline, jobs.queued_at, jobs.received_at),
                jobs.stage = 'taller' and jobs.status_code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS')),
            (7, 'job_diagnose', 'workshop', case when jobs.visit_today then 3 else 60 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.received_at),
                jobs.stage = 'recepcion' and coalesce(jobs.intake_kind, '') in ('bike', 'component')
                and jobs.quote_sent_at is null),
            -- Viene hoy por un trabajo que ninguna regla de arriba muestra.
            (8, 'visit', 'pickup', 5, jobs.visit_from, jobs.visit_today),
            (9, 'job_unclaimed', 'calm', 20, jobs.finished_at, jobs.stage = 'para_retirar'),
            (10, 'job_paused', 'calm', 30, jobs.status_updated_at,
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'
                and (jobs.status_code <> 'ESPERANDO_REPUESTOS' or public.job_parts_wait_mode(p_tenant_id) = 'off')),
            (11, 'job_no_answer', 'calm', 40, jobs.quote_sent_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at < p_now - interval '4 days'
                and coalesce(jobs.chat_at, jobs.quote_sent_at) < p_now - interval '3 days'),
            (12, 'job_open_quote', 'calm', 50, jobs.received_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at is null
                and jobs.received_at < p_now - interval '10 days')
          ) v(place, kind, grp, rank, sort_at, applies)
         where v.applies
         order by v.place
         limit 1) pick
  )
  select case
           -- Desde que contestó una persona: más mensajes del cliente son la
           -- misma cosa por hacer.
           when picked.place = 2 then 'job:' || jobs.job_id || ':reply:' || jobs.answered_sequence
           when picked.place = 1 then 'ask:' || jobs.lines_id
           when picked.place in (1.5, 3) then 'ask:' || jobs.said_id
           when picked.place = 8 then 'visit:' || jobs.visit_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         -- Sólo cambia la tarjeta. La llave conserva las postergaciones.
         -- La antigüedad del envío no prueba que siga esperando respuesta.
         case when jobs.move_plan and (
           (picked.place = 10 and jobs.step = 'part_arrived')
           or (picked.place = 12 and jobs.presented and jobs.step = 'approve')) then 'job_workshop'
         when picked.place = 7 or (jobs.stage = 'recepcion' and (
           (picked.place = 11 and coalesce(jobs.step, '') not in ('approve', 'approve_phone'))
           or (picked.place = 12 and jobs.step is not null))) then
           case jobs.step when 'diagnose' then 'job_diagnose'
                          when 'prepare_quote' then 'job_quote'
                          else 'job_workshop' end
           else picked.kind end, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case when picked.place = 2 then jobs.asked_at when picked.place in (1, 1.5, 3) then null
              when picked.place = 8 then (jobs.visit_item->>'said_at')::timestamptz else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike, 'without_bike', nullif(jobs.without_bike, false),
             'stage', jobs.stage, 'status', jobs.status_code, 'status_name', jobs.status_name, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case case when picked.place = 4.5 then 'sent' else picked.kind end
               when 'sent' then jobs.quote_sent_at when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'said', jobs.said_item,
           'missing', jobs.missing || jsonb_strip_nulls(jsonb_build_object('sent', case when picked.place = 4.5 then jobs.quote_sent_at end)),
           'chat', case
             when picked.place = 2 then jsonb_build_object('text', left(jobs.waiting_text, 240), 'at', jobs.waiting_since,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case picked.place when 1 then jobs.lines_item when 1.5 then jobs.said_ask when 2 then jobs.reply_item when 3 then jobs.said_ask
                                    when 4 then coalesce(jobs.quoting_item, jobs.reply_item) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo. Si Claude ya leyó qué pide, va
  -- con ese título.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, coalesce(asked.since, c.asked_at), c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'ask', (select public.agent_today_ask_internal(a.id, a.payload, a.quote, a.created_at, a.messages) from asks a
                    where a.conversation_id = c.conversation_id and a.kind = 'task' and (a.closes_with = 'reply' or a.complaint)
                    order by a.created_at desc limit 1),
           'chat', jsonb_build_object('text', left(coalesce(asked.said, c.asked_text), 240), 'at', coalesce(asked.since, c.asked_at), 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
    left join lateral public.agent_today_asked_internal(p_tenant_id, c.conversation_id, c.answered_sequence, p_now) asked on c.waits_answer
   where c.waits_answer
     and not exists (select 1 from jobs where jobs.conversation_id = c.conversation_id)

  union all
  -- Quien quedó de venir hoy y no es por un trabajo que ya está en la lista.
  select 'visit:' || v.id, 'visit', 'pickup', 'shop', 5::numeric, v.expected_from, v.said_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', v.customer_id, 'name', coalesce(customer.name, c.contact_name)),
           'conversation_id', v.conversation_id, 'visit', v.item))
    from visits v
    left join public.customers customer on customer.id = v.customer_id and customer.tenant_id = p_tenant_id
    left join chats c on c.conversation_id = v.conversation_id
   where v.today
     and not exists (select 1 from jobs where jobs.visit_id = v.id or jobs.job_id = v.job_id
                       or (v.purpose <> 'dropoff' and jobs.customer_id = v.customer_id))
     -- Ya vino: su trabajo se abrió o se cerró después de que lo dijo, también
     -- si se llevó la bici sin arreglarla.
     and not exists (
       select 1 from public.mechanic_jobs job
        where job.tenant_id = p_tenant_id and job.customer_id = v.customer_id and job.deleted_at is null
          and greatest(job.created_at, job.delivered_at,
                case when not exists (select 1 from active where active.job_id = job.id) then job.status_updated_at end) > v.said_at)

  union all
  -- Lo que Claude leyó y no es lo que ya dice la fila de su trabajo o de su chat.
  -- Un reclamo no espera a que haya calma.
  select 'ask:' || asks.id, 'ask', case when asks.complaint then 'first' else 'calm' end, 'shop',
         case when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asks.conversation_id,
           'job', (select jsonb_build_object('id', job.id, 'number', job.job_number,
                     'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''))
                     from public.mechanic_jobs job
                     left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
                    where job.id = asks.job_id and job.tenant_id = p_tenant_id),
           'customer', coalesce(
             case when jobs.customer_id is not null then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
             (select jsonb_build_object('id', c.customer_id, 'name', coalesce(customer.name, c.contact_name))
                from chats c
                left join public.customers customer on customer.id = c.customer_id and customer.tenant_id = p_tenant_id
               where c.conversation_id = asks.conversation_id limit 1)),
           'ask', public.agent_today_ask_internal(asks.id, asks.payload, asks.quote, asks.created_at, asks.messages)))
    from asks
    left join jobs on jobs.job_id = asks.job_id
    left join picked on picked.job_id = asks.job_id
   where asks.kind = 'task'
     and not ((asks.closes_with = 'reply' or asks.complaint)
              and exists (select 1 from chats c where c.conversation_id = asks.conversation_id and c.waits_answer)
              and (jobs.job_id is null or picked.place = 2))
     and (jobs.job_id is null
          or (not asks.has_lines and asks.step is null
              -- El presupuesto ya es la fila del trabajo, o lo será.
              and not (asks.closes_with = 'quote' and jobs.step in ('prepare_quote', 'send_quote', 'resend_quote'))
              and not (picked.place = 4 and asks.closes_with = 'reply')))
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_rhythm_internal(p_tenant_id uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (select public.workshop_time_zone_internal(p_tenant_id) as z
  ), hours as (
    select extract(hour from job.delivered_at at time zone zone.z)::integer as h, count(*) as n
      from public.mechanic_jobs job cross join zone
     where job.tenant_id = p_tenant_id and job.deleted_at is null
       and job.delivered_at between p_now - interval '120 days' and p_now
       and (extract(dow from job.delivered_at at time zone zone.z) = 6) = (extract(dow from p_now at time zone zone.z) = 6)
     group by 1
  ), running as (
    select h, n, sum(n) over (order by h) as upto, sum(n) over () as total from hours
  )
  select jsonb_build_object(
           'quiet_until', (select max(h) + 1 from running where upto <= total * 0.1),
           'busiest', (select h from running order by n desc, h limit 1))
    from running having max(total) >= 30
$function$;

CREATE OR REPLACE FUNCTION public.stock_supplier_rhythm_internal(p_tenant_id uuid)
 RETURNS TABLE(supplier_id uuid, every_days integer, lead_days integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with bought as (
    select i.id, i.supplier_id, (i.date at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day
      from public.purchase_invoices i
     where i.tenant_id = p_tenant_id and i.supplier_id is not null and i.status in ('confirmed', 'received', 'paid')
       and i.date > clock_timestamp() - interval '15 months'
  ), gaps as (
    select d.supplier_id, d.day, d.day - lag(d.day) over (partition by d.supplier_id order by d.day) as days
      from (select distinct bought.supplier_id, bought.day from bought) d
  ), every as (
    select g.supplier_id, percentile_cont(0.5) within group (order by g.days) as days
      from (select gaps.supplier_id, gaps.days, row_number() over (partition by gaps.supplier_id order by gaps.day desc) as turn
              from gaps where gaps.days > 6) g
     where g.turn <= 6 group by g.supplier_id having count(*) >= 3
  ), arrived as (
    select b.supplier_id, (min(r.received_at) at time zone public.workshop_time_zone_internal(p_tenant_id))::date - b.day as days,
           row_number() over (partition by b.supplier_id order by b.day desc) as turn
      from bought b
      join public.purchase_receipts r on r.tenant_id = p_tenant_id and r.purchase_invoice_id = b.id and r.status = 'posted'
     group by b.id, b.supplier_id, b.day
  ), lead as (
    select a.supplier_id, percentile_cont(0.5) within group (order by a.days) as days
      from arrived a where a.turn <= 6 group by a.supplier_id having count(*) >= 3
  )
  select coalesce(every.supplier_id, lead.supplier_id),
         least(greatest(round(every.days), 14), 45)::integer,
         -- La factura es de uno o dos días después del pedido.
         least(greatest(round(lead.days), 7), 45)::integer
    from every full join lead on lead.supplier_id = every.supplier_id
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_offers_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount
  ), read as (
    select v.*, q.packs, q.stock, q.read_at, q.variant, q.photo_url, q.store, q.rating, q.sold, q.days_min, q.days_max, q.free_over,
           case when q.state = 'ok' and (q.price is null or q.shipping is null) then 'unread' else q.state end as state,
           -- Con el IVA, si la vía oficial dice que no viene en el precio.
           q.price * case when q.price_has_tax is false then 1.19 else 1 end as list_cost,
           q.price * case when q.price_has_tax is false then 1.19 else 1 end * (1 - usual.discount) as pack_cost,
           -- Gratis desde un monto por compra completa: con el resto del pedido se pasa.
           case when q.free_over is not null then 0
                else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           (q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on
      from usual
     cross join public.aliexpress_variants_internal(p_tenant_id) v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id
     -- Un precio de hace más de una semana ya no es el de hoy, y en otra moneda no se suma.
     where q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
  ), costed as (
    select read.*, case when read.state = 'ok'
                        then round((round(read.pack_cost) * read.packs + read.shipping_cost) * read.share / (read.packs * read.units), 2) end as cost
      from read
  ), chosen as (
    select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost, c.state, c.packs, c.units,
           jsonb_strip_nulls(jsonb_build_object(
           'state', c.state, 'item_id', c.item_id, 'sku_id', c.sku_id, 'units', c.units, 'pack_in_doubt', nullif(c.pack_in_doubt, false),
           'share', nullif(trim_scale(c.share), 1), 'pack_cost', round(c.pack_cost), 'shipping_cost', c.shipping_cost, 'stock', c.stock,
           -- Lo que se pagaría sin el descuento habitual, y desde cuánto el envío es gratis.
           'list_cost', nullif(round(c.list_cost), round(c.pack_cost)), 'free_over', c.free_over,
           'variant', c.variant, 'photo_url', c.photo_url, 'store', c.store, 'rating', c.rating, 'sold', c.sold,
           'unit_cost', c.cost, 'paid', c.paid_unit, 'bought_on', c.bought_on, 'read_at', c.read_at,
           'arrives_from', c.read_on + c.days_min, 'arrives_to', c.read_on + c.days_max)) as offer
      from costed c
     order by c.need_key, c.product_id, c.cost,
              array_position(array['unread', 'out_of_stock', 'not_shipped', 'sku_gone', 'item_gone'], c.state), c.turn
  ), better as materialized (
    select b.* from (select 1 where public.aliexpress_finds_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.aliexpress_better_internal(p_tenant_id) b
  ), shows as materialized (
    select public.aliexpress_finds_count_internal(p_tenant_id) as counts
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from shows cross join chosen
      join better on better.product_id = chosen.product_id
     -- Las dos por las mismas unidades: pudieron cotizarse para cantidades distintas.
     cross join lateral (select least(chosen.packs * chosen.units, (better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)::numeric as units) same
     cross join lateral (select ceil(same.units / chosen.units) as usual, ceil(same.units / (better.other ->> 'units')::integer) as other) packs
     cross join lateral (
       select case when chosen.state = 'ok' then packs.usual * (chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric end as usual,
              packs.other * (better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other,
              packs.usual * coalesce(chosen.offer ->> 'list_cost', chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric as usual_list,
              packs.other * coalesce(better.other ->> 'list_cost', better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other_list) paid
     where chosen.state not in ('ok', 'unread') and (shows.counts or not better.other ? 'doubt')
        or (not better.other ? 'doubt' and paid.usual - paid.other >= greatest(1500, paid.usual * 0.05) and paid.other_list < paid.usual_list)
  )
  select chosen.need_key, chosen.product_id, chosen.cost,
         chosen.offer || case when beaten.other is null then '{}'::jsonb
                              else jsonb_build_object(case when beaten.other ? 'doubt' then 'maybe' else 'other' end, beaten.other) end
    from chosen left join beaten using (need_key, product_id)
  union all
  -- Lo que se compró sin anotar su variante: su costo no cambia solo, pero se sabe dónde está y qué se pagaría.
  select member.need_key, member.product_id, null::numeric,
         case when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join better on shows.counts or not better.other ? 'doubt'
    join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = better.product_id
   where not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_variants_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, item_id text, sku_id text, units integer, pack_in_doubt boolean, share numeric, product_id uuid, bought_on date, paid_unit numeric, turn integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with ali as materialized (
    select s.id from public.suppliers s
     where s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)
  ), known as (
    select distinct on (r.listing_id, r.variant_key) r.*
      from public.supplier_variant_resolution_revisions r
     where r.tenant_id = p_tenant_id and r.supplier_id in (select id from ali)
     order by r.listing_id, r.variant_key, r.revision_number desc
  ), parts as (
    select member.need_key, public.stock_cart_item_internal(known.listing_id) as item_id,
           substring(known.variant_key from '^sku:(\d+)$') as sku_id, known.listing_id, known.variant_key,
           edge.catalog_units_per_purchase as entered, edge.allocation_ratio as share, edge.product_id,
           case when known.resolution_kind = 'single' and known.option_unit_class in ('pair', 'piece')
                then greatest(edge.catalog_units_per_purchase, coalesce(known.option_pack_count, 1))
                else edge.catalog_units_per_purchase end as units,
           member.bought_on as product_bought_on, member.bought_cost
      from known
      join public.supplier_variant_resolution_edges edge on edge.revision_id = known.id and edge.tenant_id = p_tenant_id
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = edge.product_id
     where known.state = 'active' and known.variant_key ~ '^sku:\d+$'
  ), priced as (
    select parts.need_key, parts.item_id, parts.sku_id, parts.units::integer as units, parts.units > parts.entered as pack_in_doubt, parts.share,
           parts.product_id, line.on_day, parts.product_bought_on,
           -- Lo pagado por unidad de verdad: si «4 pares» entraron como uno, se divide por cuatro.
           -- Con lo que se descontó al pie de esa misma factura.
           round(case when line.on_day is not null then line.unit_cost * parts.entered / parts.units else parts.bought_cost end
                 * coalesce(round(private.purchase_invoice_cost_factor_v1(p_tenant_id, coalesce(line.invoice_id, last.invoice_id)), 4), 1), 2) as paid_unit
      from parts
      left join lateral (
        select invoice.date::date as on_day, l.unit_cost, invoice.id as invoice_id
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where l.tenant_id = p_tenant_id and l.product_id = parts.product_id and invoice.status <> 'cancelled'
           and l.source_item ->> 'supplier_listing_id' = parts.listing_id
           and l.source_item ->> 'supplier_variant_key' = parts.variant_key
         order by invoice.date desc limit 1) line on true
      left join lateral (
        -- De qué compra es `bought_cost`: la misma que tomó la lista.
        select invoice.id as invoice_id
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where line.on_day is null and l.tenant_id = p_tenant_id and l.product_id = parts.product_id and l.quantity > 0 and l.net_amount > 0
           and invoice.status in ('received', 'paid') and invoice.date::date = parts.product_bought_on
         order by (round(l.net_amount / l.quantity) = parts.bought_cost) desc, invoice.date desc limit 1) last on true
  ), boxed as (
    select distinct on (line.source ->> 'item_id', line.source ->> 'sku_id', coalesce(product.merged_into_product_id, product.id))
           member.need_key, line.source ->> 'item_id' as item_id, line.source ->> 'sku_id' as sku_id, (line.source ->> 'units')::integer as units,
           (line.source ->> 'share')::numeric as share, coalesce(product.merged_into_product_id, product.id) as product_id,
           (so.ordered_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as on_day, member.bought_on as product_bought_on,
           round(line.unit_net, 2) as paid_unit
      from public.supplier_order_lines line
      join public.supplier_orders so on so.id = line.order_id and so.tenant_id = line.tenant_id
      join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, product.id)
     where line.tenant_id = p_tenant_id and line.source ->> 'item_id' ~ '^\d+$' and line.source ->> 'sku_id' ~ '^\d+$'
       and so.supplier_id in (select id from ali) and not line.source ? 'guess'
       and not exists (select 1 from priced where priced.item_id = line.source ->> 'item_id' and priced.sku_id = line.source ->> 'sku_id')
       and not exists (select 1 from public.purchase_invoice_lines entered
                        where entered.tenant_id = p_tenant_id and entered.product_id = line.product_id
                          and entered.source_item -> 'source_order_numbers' ? (line.source ->> 'order_id')
                          and entered.source_item ->> 'supplier_variant_key' ~ '^sku:\d+$')
     order by line.source ->> 'item_id', line.source ->> 'sku_id', coalesce(product.merged_into_product_id, product.id), so.ordered_at desc
  ), every as (
    select priced.need_key, priced.item_id, priced.sku_id, priced.units, priced.pack_in_doubt, priced.share, priced.product_id,
           priced.on_day, priced.product_bought_on, priced.paid_unit from priced
    union all
    select boxed.need_key, boxed.item_id, boxed.sku_id, greatest(coalesce(boxed.units, 1), 1), false, coalesce(boxed.share, 1), boxed.product_id,
           boxed.on_day, boxed.product_bought_on, boxed.paid_unit from boxed
  ), known_ones as (
    select every.*, coalesce(every.on_day, every.product_bought_on) as day from every
    union all
    -- Lo que una persona dijo que es la misma. «Antes» sigue siendo la última compra, si la hubo aquí.
    select member.need_key, find.item_id, find.sku_id, find.units, false, 1::numeric, find.product_id,
           (find.confirmed_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date, member.bought_on,
           case when member.supplier_id in (select id from ali)
                then round(member.bought_cost * coalesce(round(private.purchase_invoice_cost_factor_v1(p_tenant_id, last.invoice_id), 4), 1), 2) end,
           member.bought_on
      from public.aliexpress_finds find
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = find.product_id
      left join lateral (
        select invoice.id as invoice_id
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where l.tenant_id = p_tenant_id and l.product_id = find.product_id and l.quantity > 0 and l.net_amount > 0
           and invoice.status in ('received', 'paid') and invoice.date::date = member.bought_on
         order by (round(l.net_amount / l.quantity) = member.bought_cost) desc, invoice.date desc limit 1) last on true
     where find.tenant_id = p_tenant_id and find.confirmed
       and not exists (select 1 from every
                        where every.item_id = find.item_id and every.sku_id = find.sku_id and every.product_id = find.product_id)
  )
  select every.need_key, every.item_id, every.sku_id, every.units, every.pack_in_doubt, every.share, every.product_id,
         every.day, every.paid_unit,
         (row_number() over (partition by every.need_key
                             order by every.on_day desc nulls last, every.product_bought_on desc nulls last, every.item_id, every.sku_id))::integer
    from known_ones every;
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_asks_open_internal(p_tenant_id uuid)
 RETURNS TABLE(ask_id uuid, supplier_id uuid, product_id uuid, need_key text, quantity integer, asked_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select a.id, a.supplier_id, a.product_id, a.need_key, coalesce(a.offered, a.quantity), a.asked_at
    from (select ask.*, (ask.asked_at at time zone public.workshop_time_zone_internal(ask.tenant_id))::date as asked_on
            from public.stock_need_asks ask
           where ask.tenant_id = p_tenant_id and ask.cancelled_at is null and ask.paid_order_ref is null
             and coalesce(ask.offered, 1) > 0
             -- Lo que no se pidió por chat suele venir de afuera: demora más.
             and ask.asked_at > clock_timestamp() - case when ask.conversation_id is null then interval '60 days'
                  -- Sin que salga un comprobante, a la semana ya no se compró.
                  when ask.asked_at > clock_timestamp() - interval '7 days' then interval '7 days'
                  when exists (select 1 from public.messages proof
                                where proof.tenant_id = ask.tenant_id and proof.conversation_id = ask.conversation_id and proof.message_direction = 'outbound'
                                  and proof.type in ('image', 'file') and proof.created_at > ask.asked_at) then interval '21 days'
                  else interval '7 days' end) a
   where (a.conversation_id is null or public.stock_need_ask_sent_internal(a.tenant_id, a.conversation_id, a.asked_at))
     -- El pedido leído después. O el de ese mismo día con lo mismo: se pidió en
     -- el portal y recién después alguien lo anotó.
     and not exists (
           select 1 from public.supplier_orders so
            where so.tenant_id = a.tenant_id and so.supplier_id = a.supplier_id and so.lines_state = 'ok'
              and (so.ordered_at >= a.asked_at
                   or (so.ordered_at >= a.asked_at - interval '1 day' and exists (
                         select 1 from public.supplier_order_lines l
                          where l.order_id = so.id and l.product_id = a.product_id))))
     -- Su factura, si trae lo pedido. Al que se le escribe, también cualquiera de
     -- después: si no viene ahí, no lo mandó.
     and not exists (
           select 1 from public.purchase_invoices i
            where i.tenant_id = a.tenant_id and i.supplier_id = a.supplier_id
              and lower(coalesce(i.status, '')) not in ('draft', 'cancelled', 'canceled', 'void', 'voided')
              and ((a.conversation_id is not null and i.date::date > a.asked_on)
                   or (i.date::date >= a.asked_on and exists (
                         select 1 from public.purchase_invoice_lines l
                           left join public.stock_need_products member on member.tenant_id = a.tenant_id and member.product_id = l.product_id
                          where l.purchase_invoice_id = i.id and (member.need_key = a.need_key or l.product_id = a.product_id)))))
  union all
  -- Una lectura de otro pedido del mismo proveedor no absorbe el de
  -- esta variante. Cuando llega su pedido real o factura, cuentan ellos.
  select a.id,a.supplier_id,a.product_id,a.need_key,a.quantity,a.asked_at
    from public.stock_need_asks a
    join public.stock_cart_lines c on c.tenant_id=a.tenant_id and c.ask_id=a.id
   where a.tenant_id=p_tenant_id and a.paid_order_ref is not null
     and a.cancelled_at is null and a.asked_at>clock_timestamp()-interval '60 days'
     and not exists (
       select from public.supplier_orders so join public.supplier_order_lines l on l.order_id=so.id and l.tenant_id=so.tenant_id
        where so.tenant_id=a.tenant_id and so.supplier_id=a.supplier_id
          and (so.order_ref=a.paid_order_ref or a.paid_order_ref=any(so.other_refs)) and so.lines_state='ok'
          and (l.product_id=a.product_id or (a.product_id is null and public.stock_cart_item_internal(l.supplier_code)=c.listing->>'item_id')))
     and not exists (
       select from public.purchase_invoice_source_resolutions r
         join public.purchase_invoices i on i.id=r.purchase_invoice_id and i.tenant_id=r.tenant_id
        where r.tenant_id=a.tenant_id and i.supplier_id=a.supplier_id and i.status in ('paid','received')
          and a.paid_order_ref=any(r.source_order_numbers) and public.stock_cart_item_internal(r.supplier_listing_id)=c.listing->>'item_id'
          and public.stock_cart_variant_internal(c.listing,r.supplier_variant_key,r.selected_option))
     and not exists (
       select from public.purchase_invoice_lines l join public.purchase_invoices i on i.id=l.purchase_invoice_id and i.tenant_id=l.tenant_id
        where l.tenant_id=a.tenant_id and i.supplier_id=a.supplier_id and i.status in ('paid','received')
          and public.stock_cart_item_internal(l.source_item->>'supplier_listing_id')=c.listing->>'item_id'
          and l.source_item->'source_order_numbers' ? a.paid_order_ref
          and public.stock_cart_variant_internal(c.listing,l.source_item->>'supplier_variant_key',l.source_item->>'selected_option'))
$function$;

CREATE OR REPLACE FUNCTION public.stock_needs_now_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, months numeric, state text, suggest integer, topup integer, buy jsonb, worth numeric, loses numeric, waits boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Qué pedir y cuánto se mira hasta la compra siguiente: las unidades que devuelven al mes al menos la vara de hoy
  -- (`stock_need_bar_internal`). `loses` mira sólo dos semanas más la demora. Con la regla anterior, las que pasan de
  -- 0,05 en P(se necesita) × margen ÷ costo.
  with rule as materialized (
    select public.stock_need_rule_internal(p_tenant_id) = 'return' as returns,
           greatest(coalesce((select run.bar from public.stock_need_runs run where run.tenant_id = p_tenant_id), 0), 0.04)::float8 as bar
  ), position as materialized (
    select p.*, p.have+p.on_site+p.coming as pos, (p.every_days+p.lead_days)/7.0 as horizon, (least(p.every_days,14)+p.lead_days)/7.0 as near,
           greatest(case when p.buy #>> '{ali,state}' = 'ok' then (p.buy #>> '{ali,units}')::integer end, 1) as pack,
           rule.returns, rule.bar,
           -- A pedido no se propone solo. Lo dice una persona; la regla anterior, también las ventas en menos de tres meses.
           case when rule.returns and p.enabled then (choice.rhythm = 'order') is true else p.rhythm = 'order' end as on_request
      from public.stock_need_position_internal(p_tenant_id) p
     cross join rule
      left join public.stock_need_choices choice on choice.tenant_id = p_tenant_id and choice.need_key = p.need_key
  ), due as (
    -- El mismo stock cubre ambos objetivos. Sumar los dos volvería a pedir
    -- la venta normal que ya está incluida en la ventana del evento.
    select p.need_key, max(public.stock_event_gap_internal(t.target, t.starts_on-t.today, p.m, p.pos)) as units
      from public.stock_event_targets_internal(p_tenant_id) t
      join position p using (need_key)
     where p.enabled and t.starts_on - p.lead_days - 7 < t.today + p.every_days
       -- Lo que no alcanza a llegar antes del día no se pide por el evento.
       and t.day - p.lead_days >= t.today
     group by p.need_key
  ), facts as (
    select p.*, greatest(ceil(p.min_units - p.pos), due.units, 0) as floor_units,
           case when p.enabled then coalesce(case when p.returns then today.first else soon.value end, 0) end as worth,
           case when p.enabled then coalesce(soon.value, 0) end as loses,
           coalesce(score.reach, 0) as reach, case when p.returns then today.units else score.units end as units, today.later
      from position p left join due using (need_key)
      cross join lateral (
        select case when p.enabled and not p.by_eye and not p.on_request and p.ratio > 0 then
                 ((public.stock_demand_tails_internal((p.m*p.near)::float8, (p.v*p.near)::float8, floor(p.pos)::int, 1))[1]*p.ratio::float8)::numeric end as value
      ) soon
      cross join lateral (
        select max(unit.pays) filter (where unit.k = 1)::numeric as first, (count(*) filter (where unit.pays >= p.bar))::integer as units,
               (count(*) filter (where unit.pays >= 0.04))::integer as later
          from unnest(case when p.returns and p.enabled and not p.by_eye and not p.on_request and p.ratio > 0 and p.m > 0 then
                 public.stock_need_pays_internal(p.m::float8, p.v::float8, p.horizon::float8, p.ratio::float8, floor(p.pos)::int, p.pack) end) with ordinality unit(pays, k)
      ) today
      cross join lateral (
        select max(value) filter (where k = 1) as reach, count(*) filter (where paid >= 0.05 and filled = p.pack) as units
          -- De a paquetes: el valor de cada uno es el promedio de sus unidades.
          from (select prob.k, prob.tail*p.ratio::float8 as value,
                       avg(prob.tail*p.ratio::float8) over pack as paid, count(*) over pack as filled
                  from unnest(case when p.enabled and not p.returns and not p.by_eye and not p.on_request and p.ratio > 0 then
            public.stock_demand_tails_internal((p.m*p.horizon)::float8, (p.v*p.horizon)::float8,
                                               floor(p.pos)::int, 60) end) with ordinality as prob(tail,k)
                window pack as (partition by (prob.k-1)/p.pack)) unit
      ) score
  ), rows(need_key, label, family, by_eye, rhythm, chosen, min_units, note, per_month, used_year, last_used_on, have, negatives,
          on_site, coming, seen, seen_at, months, state, suggest, topup, buy, worth, loses, returns) as (
  select f.need_key, f.label, f.family, f.by_eye, case when f.rhythm = 'order' and not f.on_request then 'sometimes' else f.rhythm end,
         f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at,
         case when not f.by_eye and f.per_month > 0 then round((f.have + f.on_site + f.coming) / f.per_month, 1) end,
         case
           when f.by_eye then case f.seen when 'none' then 'none' when 'low' then 'low' when 'plenty' then 'ok' else 'unseen' end
           when f.have + f.on_site <= 0 then 'none'
           when f.per_month > 0 and f.have + f.on_site < f.per_month then 'low'
           when f.have >= 6 and f.have > f.per_month * 12 then 'over'
           else 'ok' end,
         public.stock_need_whole_packs_internal(f.buy, case
           when f.by_eye then
             case when f.rhythm = 'always' and f.seen in ('none', 'low') and f.on_site + f.coming <= 0
                  then greatest(ceil(greatest(f.per_month * 3, case when f.enabled then f.min_units end)
                                 / coalesce((f.buy->>'contents')::numeric, 1)), 1) else 0 end
           when f.enabled then
             -- El mínimo que puso una persona se completa aunque sea a pedido.
             case when f.on_request then greatest(ceil(coalesce(f.min_units, 0) - f.pos), 0)
                  when f.returns then greatest(f.floor_units, f.units)
                  when f.reach >= 0.10 or f.floor_units > 0 then greatest(f.floor_units, f.units, 1) else 0 end
           when f.rhythm = 'always' and f.have + f.on_site + f.coming < f.per_month * 1.25
             then greatest(ceil(f.per_month * 2), coalesce(f.min_units, 0)) - (f.have + f.on_site + f.coming)
           when f.have + f.on_site + f.coming < f.min_units then f.min_units - (f.have + f.on_site + f.coming)
           else 0 end::integer),
         public.stock_need_whole_packs_internal(f.buy, case
           when f.enabled then
             case when f.by_eye or f.on_request or f.floor_units > 0 then 0
                  -- Vale la pena y hoy no alcanza: vuelve a «Falta» cuando la vara baja.
                  when f.returns then case when f.units = 0 then f.later else 0 end
                  when f.reach < 0.10 then f.units else 0 end
           when not f.by_eye and f.rhythm = 'always' and f.have + f.on_site + f.coming >= f.per_month * 1.25
             then greatest(ceil(f.per_month * 2) - (f.have + f.on_site + f.coming), 0)
           else 0 end::integer),
         f.buy, f.worth, f.loses, f.returns and f.enabled
    from facts f
  ), sides as (
    -- De un juego delantero y trasero lo pide el lado al que más le falta:
    -- el otro viene adentro.
    select r.*, case when r.buy #>> '{ali,share}' is not null and r.buy #>> '{ali,state}' = 'ok' and greatest(r.suggest, r.topup) > 0
                     then row_number() over (partition by r.buy #>> '{ali,item_id}', r.buy #>> '{ali,sku_id}', r.buy #>> '{ali,share}' is not null
                                             order by (r.suggest > 0) desc, greatest(r.suggest, r.topup) desc, r.worth desc nulls last, r.need_key) end as side
      from rows r
  )
  select s.need_key, s.label, s.family, s.by_eye, s.rhythm, s.chosen, s.min_units, s.note, s.per_month, s.used_year, s.last_used_on, s.have,
         s.negatives, s.on_site, s.coming, s.seen, s.seen_at, s.months, s.state,
         case when s.side > 1 then 0 else s.suggest end, case when s.side > 1 then 0 else s.topup end, s.buy, s.worth, s.loses,
         s.returns and (s.side > 1) is not true and s.suggest = 0 and s.topup > 0
    from sides s
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_position_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, buy jsonb, enabled boolean, m numeric, v numeric, every_days integer, lead_days integer, ratio numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with mode as materialized (select public.stock_forecast_enabled_internal(p_tenant_id) as enabled,
                                      public.stock_need_rule_internal(p_tenant_id) = 'return' as returns), incoming as (
    select line.need_key,
           coalesce(sum(line.units) filter (where not line.here and not line.late), 0) as coming,
           coalesce(sum(line.units) filter (where line.here), 0) as on_site,
           array_agg(line.supplier_id::text) filter (where line.late) as owing
      from public.stock_need_incoming_internal(p_tenant_id) line
     group by 1
  ), held as (
    select c.product_id, sum(c.quantity) as quantity
      from public.active_inventory_commitments_v1 c where c.tenant_id = p_tenant_id group by c.product_id
  ), shelf as (
    select member.need_key,
           sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0) - coalesce(held.quantity, 0), 0))::integer as have,
           (count(*) filter (where coalesce(product.stock_quantity, product.inventory_qty, 0) < 0))::integer as negatives
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join held on held.product_id = member.product_id
     where member.tenant_id = p_tenant_id
     group by member.need_key
  ), jobs as (
    -- Lo que ya es de un trabajo que sigue adelante (20261218034000).
    select member.need_key, sum(line.wanted) as units
      from public.job_parts_lines_internal(p_tenant_id) line
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = line.product_id
     group by member.need_key
  ), rhythm as materialized (
    select r.* from public.stock_supplier_rhythm_internal(p_tenant_id) r
  ), costs as materialized (
    select today.* from public.stock_costs_internal(p_tenant_id) today
  ), buying as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, entre lo que tiene a quién pedirse. Lo que su proveedor no tiene va después.
    select distinct on (member.need_key) member.need_key,
           case when product.price > 0 and costs.cost > 0 then greatest(product.price / 1.19 / costs.cost - 1, 0) end as ratio,
           case when member.bought_on is not null or supplier.id is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'image_url', coalesce(nullif(product.image_url_optimized,''),product.image_url),
             'stock',coalesce(product.stock_quantity,product.inventory_qty,0), 'price', product.price, 'cost', costs.cost, 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name, 'ali', costs.ali, 'out_on', refused.day)) || costs.said end as buy
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
        and (member.supplier_id is not null or supplier.is_active)
      join costs on costs.product_id = member.product_id
      left join lateral (
        select max(said.answered_at)::date as day from public.stock_need_asks said
         where said.tenant_id = p_tenant_id and said.product_id = member.product_id and said.supplier_id = supplier.id
           and said.offered < said.quantity and said.answered_at > clock_timestamp() - interval '21 days'
           and (member.bought_on is null or member.bought_on <= said.answered_at::date)) refused on true
     where member.tenant_id = p_tenant_id
     order by member.need_key, ((member.bought_on > current_date - 540) is true and refused.day is null and not costs.gone) desc, (member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, (refused.day is null and not costs.gone) desc, member.sold_year desc, member.bought_on desc nulls last, member.product_id
  ), looked as (
    select distinct on (c.need_key) c.need_key, c.seen, c.created_at
      from public.stock_need_checks c where c.tenant_id = p_tenant_id
     order by c.need_key, c.created_at desc
  ), facts as materialized (
    select need.need_key, need.label, need.family, need.by_eye or (mode.enabled and need.untracked) as by_eye, coalesce(choice.rhythm, need.rhythm) as rhythm,
           choice.rhythm is not null or choice.min_units is not null as chosen, choice.min_units, choice.note,
           case when mode.enabled then need.weekly_mean * 4.345
                else round(greatest(need.used_year / 12, need.used_quarter / 3), 1) end as per_month, need.used_year, need.last_used_on,
           greatest(coalesce(shelf.have, 0) - coalesce(jobs.units, 0), 0)::integer as have, coalesce(shelf.negatives, 0) as negatives,
           greatest(coalesce(incoming.on_site, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0), 0), 0) as on_site,
           greatest(coalesce(incoming.coming, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0) - coalesce(incoming.on_site, 0), 0), 0) as coming,
           -- Lo que se vio hace más de un mes ya no dice nada.
           case when looked.created_at > clock_timestamp() - interval '30 days' then looked.seen end as seen,
           looked.created_at as seen_at,
           case when box.contents > 1 then buying.buy || jsonb_build_object('contents', box.contents) else buying.buy end
             -- Ya lo debe de un pedido atrasado.
             || case when buying.buy ->> 'supplier_id' = any (incoming.owing) then '{"late": true}'::jsonb else '{}'::jsonb end as buy, mode.enabled, need.weekly_mean * quiet.rate as weekly_mean, need.weekly_variance * quiet.rate as weekly_variance,
           coalesce(c.every_days, rhythm.every_days, 30) as every_days, coalesce(c.lead_days, rhythm.lead_days, 7) as lead_days, buying.ratio
      from public.stock_needs need cross join mode
     cross join lateral (select case when mode.returns and need.quiet_weeks > 30 then 0.5 else 1 end as rate) quiet
      left join public.stock_need_choices choice on choice.tenant_id = need.tenant_id and choice.need_key = need.need_key
      left join shelf on shelf.need_key = need.need_key
      left join incoming on incoming.need_key = need.need_key
      left join jobs on jobs.need_key = need.need_key
      left join buying on buying.need_key = need.need_key
      left join lateral (select public.stock_need_contents_internal(buying.buy->>'name', (buying.buy->>'cost')::numeric) as contents
                          where need.by_eye) box on true
      left join public.stock_supplier_cycles c on c.tenant_id = need.tenant_id and c.supplier_id = (buying.buy->>'supplier_id')::uuid
      left join rhythm on rhythm.supplier_id = (buying.buy->>'supplier_id')::uuid
      left join looked on looked.need_key = need.need_key
     where need.tenant_id = p_tenant_id
  ), medians as (
    select family, percentile_cont(0.5) within group (order by ratio)::numeric as median
      from facts where ratio is not null group by family
  )
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at, f.buy, f.enabled,
         f.weekly_mean, f.weekly_variance, f.every_days, f.lead_days, coalesce(f.ratio, medians.median, 1)
    from facts f left join medians using (family)
$function$;

CREATE OR REPLACE FUNCTION public.workshop_active_jobs_internal_v1(p_tenant_id uuid)
 RETURNS TABLE(job_id uuid, job_number text, workflow_kind text, intake_kind text, bike_count integer, is_open_warranty boolean, billed_total numeric, billed_paid numeric, proposal_total numeric, deadline timestamp with time zone, priority text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with job as (
    select j.id, j.job_number, j.workflow_kind, j.intake_kind, j.deadline,
      j.priority,
      coalesce(j.total_cost, 0) as total_cost,
      (j.invoice_id is not null or coalesce(j.is_invoiced, false)) as is_invoiced,
      coalesce(j.is_paid, false) as job_is_paid,
      coalesce(j.is_warranty_job, false) as is_warranty_job,
      j.quotation_status, j.quotation_valid_until,
      -- JobStatus.fromDbValue: mayúsculas, sin recortar.
      upper(coalesce(j.status, '')) as legacy_status,
      status.id is not null as has_custom_status,
      status.phase as custom_phase,
      coalesce(status.triggers_delivery, false) as status_triggers_delivery,
      lower(btrim(coalesce(status.code, ''))) as status_code,
      invoice.id is not null as has_invoice,
      -- InvoiceStatusX.fromName: recortado y con los alias en castellano.
      lower(btrim(coalesce(invoice.status, ''))) as invoice_status,
      greatest(coalesce(invoice.total, 0) - coalesce(invoice.credited_amount, 0), 0) as invoice_total,
      coalesce(invoice.total > 0 and invoice.credited_amount >= invoice.total, false) as invoice_undone,
      greatest(coalesce(invoice.paid_amount, 0) - coalesce(invoice.refunded_amount, 0), 0) as invoice_paid,
      -- mechanicJobMatchesTestFixture: la regla de la base (R-47).
      public.mechanic_job_is_test_fixture_internal(j.job_number,
        j.client_request, j.diagnosis, j.work_performed, j.notes,
        customer.name, bike.brand, bike.model, bike.year,
        bike.serial_number) as is_test_fixture
    from public.mechanic_jobs j
    left join public.job_statuses status
      on status.id = j.status_id and status.tenant_id = j.tenant_id
    left join public.sales_invoices invoice
      on invoice.id = j.invoice_id and invoice.tenant_id = j.tenant_id
    left join public.customers customer
      on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
    left join public.bikes bike
      on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
    where j.tenant_id = p_tenant_id
      and j.deleted_at is null
  ), judged as (
    select job.id, job.job_number, job.workflow_kind, job.intake_kind,
      job.deadline, job.priority, job.total_cost, job.has_invoice,
      job.invoice_total, job.invoice_paid, job.has_custom_status,
      job.custom_phase, job.legacy_status, job.is_invoiced,
      job.is_warranty_job,
      job.is_test_fixture,
      -- isMechanicJobCurrentlyDelivered
      (job.legacy_status = 'ENTREGADO' or job.status_triggers_delivery
        or job.status_code = 'entregado') as is_delivered,
      case when job.has_invoice
        then job.invoice_status in ('paid', 'pagado', 'pagada')
        else job.job_is_paid
      end as is_paid,
      -- isMechanicJobSaleFullyPaid
      case
        when not job.has_invoice then job.job_is_paid
        when job.invoice_status in ('paid', 'pagado', 'pagada') or job.invoice_undone then true
        when job.invoice_status in ('cancelled', 'canceled', 'cancelado',
          'cancelada', 'anulado', 'anulada') then false
        else (case when job.invoice_total > 0 then job.invoice_total
                else job.total_cost end) > 0.01
          and job.invoice_paid >= (case when job.invoice_total > 0
                then job.invoice_total else job.total_cost end) - 0.01
      end as sale_fully_paid,
      (job.workflow_kind = 'quotation'
        and coalesce(job.intake_kind, '') <> 'bike') as is_standalone_quotation,
      -- effectiveQuotationStatus: sólo una propuesta pendiente vence por fecha.
      case
        when job.quotation_status in ('approved', 'rejected', 'expired')
          then job.quotation_status
        when job.quotation_valid_until is not null
          and job.quotation_valid_until <= now() then 'expired'
        else 'pending'
      end as effective_quotation_status
    from job
  )
  select judged.id, judged.job_number, judged.workflow_kind,
    judged.intake_kind,
    (select count(*)::integer
       from public.mechanic_job_bikes job_bike
      where job_bike.job_id = judged.id
        and job_bike.tenant_id = p_tenant_id),
    -- Garantías de la franja: las que no llegaron a una fase terminada.
    judged.workflow_kind = 'warranty' and not (case
      when judged.has_custom_status
        then coalesce(judged.custom_phase, '') = 'complete'
      else judged.legacy_status in ('FINALIZADO', 'ENTREGADO', 'CANCELADO')
    end),
    -- _financialSummaryForJobs: presupuestos y cotizaciones van aparte; lo
    -- demás suma la factura si la hay, o el total del trabajo.
    case when judged.workflow_kind = 'quotation' then 0
      when judged.has_invoice then judged.invoice_total
      else judged.total_cost end,
    case when judged.workflow_kind = 'quotation' then 0
      when judged.has_invoice then judged.invoice_paid
      else 0 end,
    case when judged.workflow_kind = 'quotation' then judged.total_cost
      else 0 end,
    judged.deadline, judged.priority
  from judged
  where not judged.is_test_fixture
    and case
      when judged.workflow_kind = 'sale'
        then judged.legacy_status <> 'CANCELADO' and not judged.sale_fully_paid
      when judged.is_standalone_quotation
        and judged.effective_quotation_status in ('rejected', 'expired')
        then false
      when judged.legacy_status = 'CANCELADO' then false
      when judged.is_delivered and judged.is_invoiced and judged.is_paid
        then false
      when judged.is_warranty_job and judged.is_delivered
        and (judged.total_cost <= 0
          or (judged.is_invoiced and judged.is_paid)) then false
      else true
    end;
$function$;

CREATE OR REPLACE FUNCTION public.service_prices_now_internal(p_tenant_id uuid)
 RETURNS TABLE(product_id uuid, name text, sku text, price numeric, on_web boolean, per_month numeric, charged numeric, times integer, above integer, below integer, market jsonb, market_price numeric, proposal jsonb, gain numeric, changed jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with today as (
    select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as d
  ), services as (
    select p.id, p.name, p.sku, p.price, coalesce(p.show_on_website and p.is_published, false) as on_web
      from public.products p
     where p.tenant_id = p_tenant_id and p.is_service and p.is_active and p.merged_into_product_id is null
  ), lines as (
    select s.id, s.price, (item.value->>'quantity')::numeric as quantity, (item.value->>'unit_price')::numeric as unit_price
      from today
      join public.sales_invoices i on i.tenant_id = p_tenant_id and i.date >= today.d - 183 and public.sales_invoice_is_sale_internal(i.status, i.voided_at)
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join services s on s.id::text = item.value->>'product_id'
     where coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$' and coalesce(item.value->>'unit_price', '') ~ '^\d+(\.\d+)?$'
  ), used as (
    select l.id, round(sum(l.quantity) / 6.0, 1) as per_month, round(sum(l.quantity * l.unit_price) / nullif(sum(l.quantity), 0)) as charged,
           count(*)::integer as times, (count(*) filter (where l.unit_price > l.price))::integer as above,
           (count(*) filter (where l.unit_price < l.price))::integer as below
      from lines l where l.quantity > 0 and l.unit_price > 0 group by l.id
  ), others as (
    select m.product_id as id, round(percentile_cont(0.5) within group (order by m.price)::numeric) as middle,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', m.id, 'source', m.source, 'place', m.place, 'price', m.price,
             'url', m.url, 'read_on', m.read_on, 'note', m.note)) order by m.price, m.source) as list
      from public.service_market_prices m where m.tenant_id = p_tenant_id group by m.product_id
  )
  select s.id, s.name, s.sku, s.price, s.on_web, coalesce(u.per_month, 0), u.charged, coalesce(u.times, 0), coalesce(u.above, 0),
         coalesce(u.below, 0), coalesce(o.list, '[]'::jsonb), o.middle,
         case when a.id is not null then jsonb_build_object('id', a.id, 'price', a.price, 'reason', a.reason, 'created_at', a.created_at) end,
         case when a.price > s.price then
                greatest(round((a.price - greatest(u.charged, s.price)) * coalesce(u.per_month, 0), -2), 0)
              when a.price < s.price then round((a.price - s.price) * coalesce(u.per_month, 0), -2) end,
         last.changed
    from services s
    left join used u on u.id = s.id
    left join others o on o.id = s.id
    left join public.service_price_proposals a on a.tenant_id = p_tenant_id and a.product_id = s.id and a.state = 'open'
      and a.price is distinct from s.price
    left join lateral (
      select jsonb_build_object('from', c.old_price, 'at', c.changed_at) as changed
        from public.product_price_changes c
       where c.tenant_id = p_tenant_id and c.product_id = s.id and c.new_price = s.price
       order by c.changed_at desc, c.id desc limit 1
    ) last on true
   where a.id is not null or o.id is not null or u.per_month >= 1
$function$;

CREATE OR REPLACE FUNCTION public.bank_questions_internal(t uuid)
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select public.bank_public_question_internal(q) from public.bank_questions q
  join public.bank_statement_rows r on r.id=q.row_id and r.tenant_id=t
  left join public.bank_reconciliation_row_decisions d on d.row_id=q.row_id
  where q.tenant_id=t and coalesce(d.disposition,'pending')='pending'
    and coalesce(q.postponed_until,'-infinity')<=now() and not public.bank_drafted_internal(t,r)
    and not (select is_settled from public.bank_statement_row_repeat_internal(t,r.id))
  union all
  -- Incluso con cero filas abiertas. Se consulta en vivo para que el aviso
  -- desaparezca sólo al corregir el origen o deshacer la asociación.
  select jsonb_build_object('row_id',r.id,'version',md5(d.id::text||coalesce(s.item::text,'')),
      'title',left(r.description,90),'detail',case when s.item is null then 'Operación anulada o de otra cuenta'
      when s.item->>'direction'<>r.direction then 'Cambió el sentido' else 'Cambió el monto' end,
      'reason','target_changed','options','[]'::jsonb)
    from public.bank_reconciliation_row_decisions d
    join public.bank_statement_imports i on i.id=d.import_id and i.tenant_id=t
    join public.bank_statement_rows r on r.id=d.row_id and r.tenant_id=t
      and r.booking_date between public.tenant_business_date(t,now())-119 and public.tenant_business_date(t,now())
    join public.bank_reconciliation_allocations l on l.row_id=d.row_id and l.tenant_id=t
    cross join lateral (select public.bank_reconciliation_target_snapshot(t,i.erp_account_id,
      l.target_kind,l.target_id) as item offset 0) s
    where d.tenant_id=t and d.automatic and d.disposition='reconciled'
      and (s.item is null or (s.item->>'amount')::numeric is distinct from r.amount
          or s.item->>'direction' is distinct from r.direction)
$function$;

CREATE OR REPLACE FUNCTION public.stock_count_items_internal(p_tenant_id uuid)
 RETURNS TABLE(group_key text, label text, always boolean, per_month numeric, product_id uuid, name text, sku text, image text, stock integer, cost numeric, off_web boolean, counted_at timestamp with time zone, idle boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with goods as (
    select p.id, p.sku, coalesce(nullif(btrim(p.website_name), ''), p.name) as name,
           coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')) as image,
           coalesce(p.stock_quantity, p.inventory_qty, 0) as stock, greatest(coalesce(p.cost, 0), 0) as cost, p.category_id,
           not (coalesce(p.is_published, false) and coalesce(p.show_on_website, false))
             and p.web_hidden_reason is distinct from 'not_for_web' as off_web
      from public.products p
     where p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
       and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_service, false) and not coalesce(p.is_set, false)
       and coalesce(p.track_stock, true) and coalesce(p.purchase_treatment, 'inventory') = 'inventory'
  )
  select coalesce('need:' || need.need_key, 'category:' || category.id, 'category:none'),
         coalesce(need.label, regexp_replace(category.full_path, '^.* / ', ''), 'Cosas sin categoría'),
         coalesce(need.rhythm, '') = 'always',
         round(greatest(coalesce(need.used_year, 0) / 12, coalesce(need.used_quarter, 0) / 3), 1),
         g.id, g.name, g.sku, g.image, g.stock, g.cost, g.off_web,
         (select max(c.counted_at) from public.stock_counts c where c.product_id = g.id),
         -- Lo que se movió hace poco y figura en cero puede estar: se vende una
         -- marca y se anota otra. Lo demás en cero, sólo si alguien lo encuentra.
         g.stock = 0 and (need.need_key is null or not exists (
           select 1 from public.stock_movements m
            where m.tenant_id = p_tenant_id and m.product_id = g.id and m.created_at > now() - interval '90 days'
              and m.movement_type <> 'ledger_reconciliation'))
    from goods g
    left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = g.id
    left join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = member.need_key
    left join public.product_categories category on category.id = g.category_id and category.tenant_id = p_tenant_id
   where not coalesce(need.by_eye, false)
     and coalesce(category.full_path, '') !~* '^herramientas( /|$)'
$function$;

CREATE OR REPLACE FUNCTION public.freight_to_record_internal(p_tenant_id uuid)
 RETURNS TABLE(freight_order text, folio text, carrier text, sender text, supplier_id uuid, supplier_name text, order_id uuid, order_ref text, purchase_invoice_id uuid, purchase_number text, amount numeric, delivered_at timestamp with time zone, received_by text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with boxes as materialized (
    select event.details->>'freight_order' as freight_order,
           max(event.details->>'carrier') as carrier,
           max(event.details->>'sender') as sender,
           max((event.details->>'due')::numeric) as amount,
           min(event.occurred_at) filter (where event.kind = 'delivered') as delivered_at,
           max(event.details->>'received_by') as received_by,
           (array_agg(event.supplier_id) filter (where event.supplier_id is not null))[1] as supplier_id,
           (array_agg(event.order_id) filter (where event.order_id is not null))[1] as order_id
      from public.supplier_order_events event
     where event.tenant_id = p_tenant_id and event.details ? 'freight_order'
       and event.occurred_at > now() - interval '90 days'
     group by event.details->>'freight_order'
    having min(event.occurred_at) filter (where event.kind = 'delivered') is not null
       and max((event.details->>'due')::numeric) > 0
  )
  select boxes.freight_order, bill.folio, boxes.carrier, boxes.sender, boxes.supplier_id,
         coalesce(supplier.name, initcap(boxes.sender)), boxes.order_id, orders.order_ref,
         purchase.id, purchase.number, boxes.amount, boxes.delivered_at, boxes.received_by
    from boxes
    -- La factura del flete a nombre del taller es la que prueba que lo pagó
    -- el taller: un envío pagado por quien lo mandó no trae una.
    join lateral (
      select mail.facts->>'folio' as folio
        from public.mail_messages mail
       where mail.tenant_id = p_tenant_id and mail.kind = 'freight_invoice'
         and mail.facts->>'freight_order' = boxes.freight_order and mail.facts ? 'folio'
       order by mail.received_at limit 1) bill on true
    left join public.suppliers supplier
      on supplier.id = boxes.supplier_id and supplier.tenant_id = p_tenant_id
    left join public.supplier_orders orders
      on orders.id = boxes.order_id and orders.tenant_id = p_tenant_id
    left join lateral (
      select invoice.id, coalesce(nullif(invoice.supplier_invoice_number, ''), invoice.invoice_number) as number
        from public.purchase_invoices invoice
       where invoice.tenant_id = p_tenant_id
         and (invoice.id = orders.purchase_invoice_id
              or invoice.id::text in (
                   select event.source_id from public.supplier_order_events event
                    where event.tenant_id = p_tenant_id and event.order_id = boxes.order_id
                      and event.source_type = 'purchase_invoice'))
       order by invoice.created_at limit 1) purchase on true
   where not exists (
           select 1 from public.expenses expense
            where expense.tenant_id = p_tenant_id and expense.posting_status <> 'void'
              and (regexp_replace(coalesce(expense.document_number, ''), '\D', '', 'g') in (bill.folio, boxes.freight_order)
                   or regexp_replace(coalesce(expense.reference, ''), '\D', '', 'g') in (bill.folio, boxes.freight_order)))
     -- «No corresponde» en «Hoy» también vale aquí.
     and coalesce((
           select mark.decision from public.agent_today_marks mark
            where mark.tenant_id = p_tenant_id and mark.item_key = 'freight:' || boxes.freight_order
              and mark.decision in ('done', 'dismissed', 'back')
            order by mark.created_at desc limit 1), 'back') = 'back'
$function$;

CREATE OR REPLACE FUNCTION public.job_line_kind_internal(p_tenant_id uuid, p_product_id uuid, p_item_type text, p_system_key text, p_name text)
 RETURNS TABLE(is_service boolean, path text, part text, whole boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(product.is_service, false) or coalesce(p_item_type, '') = 'service',
         category.full_path,
         public.job_line_part_internal(profile.key, category.full_path, p_system_key, p_name),
         coalesce(category.full_path ~* '/ (mantenciones|packs)', false)
    from (select 1) one
    left join public.products product
      on product.id = p_product_id and product.tenant_id = p_tenant_id
    left join public.product_categories category on category.id = product.category_id
    left join lateral (
      select service_profile.key
        from public.service_product_profile_mappings mapping
        join public.service_profiles service_profile on service_profile.id = mapping.service_profile_id
       where mapping.product_id = product.id
         and mapping.status = 'active'
       limit 1
    ) profile on true
$function$;

CREATE OR REPLACE FUNCTION public.job_sheet_asks_internal(p_sheet jsonb, p_rim boolean)
 RETURNS TABLE(ord integer, key text, part text, side text, service boolean, covers text, said text, name text, search text, reason text, seen boolean)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select p.ord, p.piece || ':' || p.part, p.part, p.side, p.service, p.covers, p.said,
         case when p.piece <> 'pads' then p.name when p_rim then 'Patines de freno'
              when not p_rim then 'Pastillas de freno' else 'Pastillas o patines' end,
         case when p.piece <> 'pads' then p.search when p_rim then 'patin freno'
              when not p_rim then 'pastilla freno' else 'freno' end,
         -- Un repuesto se pide cuando hay que cambiarlo: lo sucio o lo desviado es un servicio.
         case when p.piece = 'pads' and said.reason = 'Contaminadas' then null
              when p.piece = 'rotor' and said.reason !~ '^(Para cambiar|Delgado)' then null
              when p.piece in ('derailleur', 'shifter') and said.reason <> 'Para cambiar' then null
              when p.piece = 'pads' and p_rim then replace(said.reason, 'adas', 'ados')
              else said.reason end,
         said.seen
    from (values
      (1, 'pads', 'brakes', 'front', 'front_brake', false, '/ frenos / (pastillas|calipers|v-brake / (gomas|herraduras)|frenos hidraulicos / frenos)', '(pastilla|\mpatin|zapata)', null, null, array['pad_wear_percent', 'pad_contamination_status']),
      (2, 'pads', 'brakes', 'rear', 'rear_brake', false, '/ frenos / (pastillas|calipers|v-brake / (gomas|herraduras)|frenos hidraulicos / frenos)', '(pastilla|\mpatin|zapata)', null, null, array['pad_wear_percent', 'pad_contamination_status']),
      (3, 'rotor', 'brakes', 'front', 'front_brake', false, '/ frenos / rotor', '(\mdisco|\mrotor)', 'Disco de freno', 'disco freno', array['rotor_thickness_mm', 'rotor_trueness_status', 'rotor_contamination_status']),
      (4, 'rotor', 'brakes', 'rear', 'rear_brake', false, '/ frenos / rotor', '(\mdisco|\mrotor)', 'Disco de freno', 'disco freno', array['rotor_thickness_mm', 'rotor_trueness_status', 'rotor_contamination_status']),
      (5, 'brake', 'brakes', 'front', 'front_brake', true, null, null, 'Freno', 'freno', array['symptom_keys']),
      (6, 'brake', 'brakes', 'rear', 'rear_brake', true, null, null, 'Freno', 'freno', array['symptom_keys']),
      (7, 'chain', 'chain', 'none', 'drivetrain', false, '/ transmision / (cadenas$|kits)', '\mcadena', 'Cadena', 'cadena', array['chain_wear_percent', 'chain_wear_band']),
      (8, 'sprockets', 'sprockets', 'none', 'drivetrain', false, '/ transmision / (pinones(?! / espaciadores)|kits)', '(\mpinon|cassette)', 'Piñón', 'piñon', array['cassette_condition']),
      (9, 'chainrings', 'chainrings', 'none', 'drivetrain', false, '/ transmision / volantes', '(\mvolante|\mcorona|\mplato)', 'Volante', 'volante', array['chainring_condition']),
      (10, 'tire', 'tires', 'front', 'front_wheel', false, '/ ruedas / neumaticos', '(\mneumatico|\mcubierta)', 'Neumático', 'neumatico', array['tire_condition']),
      (11, 'tire', 'tires', 'rear', 'rear_wheel', false, '/ ruedas / neumaticos', '(\mneumatico|\mcubierta)', 'Neumático', 'neumatico', array['tire_condition']),
      (12, 'wheel', 'truing', 'front', 'front_wheel', true, '(/ ruedas / llantas|componentes / ruedas$)', null, 'Rueda', 'centrado', array['rim_condition', 'spoke_condition']),
      (13, 'wheel', 'truing', 'rear', 'rear_wheel', true, '(/ ruedas / llantas|componentes / ruedas$)', null, 'Rueda', 'centrado', array['rim_condition', 'spoke_condition']),
      (14, 'bearing', 'hubs', 'front', 'front_wheel', true, null, null, 'Maza', 'maza', array['hub_bearing_condition']),
      (15, 'bearing', 'hubs', 'rear', 'rear_wheel', true, null, null, 'Maza', 'maza', array['hub_bearing_condition']),
      (16, 'bearing', 'headset', 'none', 'cockpit', true, null, null, 'Dirección', 'direccion', array['headset_bearing_condition', 'headset_noise_status']),
      (17, 'bearing', 'bottom_bracket', 'none', 'bottom_bracket', true, null, null, 'Motor', 'motor', array['bearing_condition', 'noise_status']),
      (18, 'shifter', 'shifting', 'none', 'drivetrain', false, '(/ cambios / shifters|/ frenos / manillas)', '(\mshifter|\mmanilla)', 'Manilla de cambio', 'shifter', array['shifter_condition']),
      (19, 'derailleur', 'shifting', 'none', 'drivetrain', false, '/ desviadores / desviador trasero', '(\mdesviador|cambio trasero)', 'Cambio trasero', 'desviador trasero', array['rear_derailleur_condition']),
      (20, 'cables', 'shifting', 'none', 'drivetrain', true, null, null, 'Cambios', 'cambio', array['cable_condition', 'rear_derailleur_condition', 'shifting_condition']),
      (21, 'fork', 'suspension', 'none', 'suspension', true, '/ direccion / horquillas', null, 'Horquilla', 'horquilla', array['fork_condition']),
      (22, 'dirt', 'cleaning', 'none', 'drivetrain', true, null, null, 'Transmisión', 'limpieza', array['chain_lubrication_status']),
      (23, 'tube', 'tubes', 'front', 'front_wheel', false, '/ ruedas / camaras', '(\mcamara)', 'Cámara', 'camara', array['tube_condition']),
      (24, 'tube', 'tubes', 'rear', 'rear_wheel', false, '/ ruedas / camaras', '(\mcamara)', 'Cámara', 'camara', array['tube_condition'])
    ) p(ord, piece, part, side, seat, service, covers, said, name, search, says)
    cross join lateral (
      -- La mayoría de las piezas está buena o sin mirar: ahí no hay nada que leer.
      select bool_or(field.value not in ('', 'unknown', '[]')) as seen,
             case when bool_or(field.value not in ('', 'unknown', '[]', 'ok'))
               then public.job_sheet_piece_reason_internal(p.piece, p_sheet->p.seat) end as reason
        from (select case key.name
                when 'chain_wear_band' then case p_sheet->p.seat->>key.name when 'below_50' then 'ok' when '50_to_75' then 'worn' when 'over_75' then 'replace' else '' end
                when 'shifting_condition' then case when p_sheet->p.seat->>key.name = 'ok' then 'ok' else '' end
                else coalesce(p_sheet->p.seat->>key.name, '') end as value from unnest(p.says) key(name)) field
    ) said
   where jsonb_typeof(p_sheet) = 'object'
     and jsonb_typeof(p_sheet->p.seat) = 'object'
$function$;

CREATE OR REPLACE FUNCTION public.job_bike_has_rim_brakes_internal(p_tenant_id uuid, p_bike_id uuid, p_lines jsonb, p_sheet jsonb)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with said as (
    select (select string_agg(line.name, ' | ') from jsonb_to_recordset(p_lines) as line(name text, gone boolean) where not line.gone) as lines,
           translate(lower(concat_ws(' ', p_sheet#>>'{front_brake,notes}', p_sheet#>>'{rear_brake,notes}')), 'áéíóúüñ', 'aeiouun') as notes
  ), known as (
    select coalesce(said.lines ~ '\m(patin|patines|herradura|herraduras|v-?brake)\M', false) as rim,
           coalesce(said.lines ~ '(\mpastillas?\M|\mdisco|\mrotor|hidraulic|\mpurgado|\msangrado|\mcaliper)', false) as disc,
           case
             when said.notes ~ 'tipo de freno: (v-?brake|cantilever|herradura|caliper|tiro)' then true
             when said.notes ~ 'tipo de freno: (disco|hidraulic|mecanic)' then false
             else (select case profile.technical_profile->'values'->>'brakeType'
                            when 'rim' then true when 'hydraulic_disc' then false when 'mechanical_disc' then false end
                     from public.bike_profiles profile
                    where profile.tenant_id = p_tenant_id and profile.bike_id = p_bike_id
                    limit 1) end as noted
      from said
  )
  select case
    when known.rim and known.disc then null
    when known.rim or known.disc then case when coalesce(known.noted, known.rim) = known.rim then known.rim end
    else known.noted end
    from known
$function$;

CREATE OR REPLACE FUNCTION public.job_gaps_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean DEFAULT false)
 RETURNS TABLE(job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text, side text, quantity integer, service boolean, search text, part text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select * from public.job_sheet_gaps_saved_internal(p_tenant_id, p_job_ids, p_later)
  union all
  select gap.job_id, gap.job_bike_id, gap.bike_id, gap.ord + 100, gap.key, gap.name, gap.detail, gap.reason, gap.side,
         gap.quantity, gap.service, gap.search, gap.part
    from public.job_request_gaps_saved_internal(p_tenant_id, p_job_ids, p_later) gap
   where public.job_request_gaps_on_internal(p_tenant_id)
     -- Lo que la bici se llevó sin hacer cuenta desde que existe la regla.
     and (not p_later or exists (
           select 1 from public.mechanic_jobs job
            where job.id = gap.job_id and job.tenant_id = p_tenant_id
              and job.created_at >= timestamptz '2026-12-18 00:00:00-03'))
$function$;

CREATE OR REPLACE FUNCTION public.job_storage_internal(p_job mechanic_jobs, p_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'ready_told_at', told.at,
    'free_until', free.until,
    'starts_on', free.until + 1,
    'days', counted.days,
    'daily_amount', terms.daily,
    'cap_amount', terms.cap,
    'amount', case when terms.cap > 0 then least(counted.days * terms.daily, terms.cap) else counted.days * terms.daily end,
    'capped', terms.cap > 0 and counted.days * terms.daily >= terms.cap and counted.days > 0,
    'warned_at', (
      select notice.sent_at from public.workshop_customer_notices notice
       where notice.tenant_id = p_job.tenant_id and notice.job_id = p_job.id
         and notice.kind = 'storage_notice' and notice.state = 'sent'
       order by notice.sent_at desc limit 1))
    from (
      select (document.document #>> '{terms,free_days}')::integer as free_days,
             (document.document #>> '{terms,daily_amount}')::integer as daily,
             (document.document #>> '{terms,cap_amount}')::integer as cap
        from public.mechanic_job_reception_documents document
       where document.tenant_id = p_job.tenant_id and document.job_id = p_job.id
         and exists (select 1 from public.mechanic_job_reception_acceptances acceptance where acceptance.document_id = document.id)
       order by document.version desc
       limit 1) terms
    cross join lateral (
      select min(notice.sent_at) as at
        from public.workshop_customer_notices notice
       where notice.tenant_id = p_job.tenant_id and notice.job_id = p_job.id
         and notice.kind = 'ready' and notice.state = 'sent') told
    cross join lateral (select public.job_pickup_free_until_internal(p_job.tenant_id, told.at, terms.free_days) as until) free
    cross join lateral (
      select greatest((p_at at time zone public.workshop_time_zone_internal(p_job.tenant_id))::date - free.until, 0) as days) counted
   where told.at is not null and terms.daily > 0;
$function$;

CREATE OR REPLACE FUNCTION public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb)
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric, gone integer, jobs integer, loses numeric, needs jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- La misma cuenta de `StockNeedsController.orders`: lo que decidió el equipo manda sobre
  -- lo que se propone, una publicación o una ficha elegida cubre su necesidad, y lo que
  -- espera un trabajo va en el mismo pedido. Quien ya leyó las necesidades las pasa.
  with needs as materialized (
    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.loses, n.per_month,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from (select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x where p_needs is null
            union all
            select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from jsonb_to_recordset(p_needs) as x(need_key text, label text, state text, rhythm text, suggest integer, coming numeric,
                                                    on_site numeric, buy jsonb, worth numeric, loses numeric, per_month numeric)) n
  ), cart as materialized (
    select c.*
      from public.stock_cart_rows_internal(p_tenant_id) r
     cross join lateral jsonb_to_record(r.data) as c(kind text, supplier_id uuid, need_key text, product_id text, job_part_id text,
                                                     quantity integer, listing jsonb, official jsonb, buy jsonb)
  ), decided as (
    select n.need_key, n.label, n.state, n.gone, n.worth, n.loses, n.per_month,
           case when choice.buy is not null then choice.buy
                when choice.supplier_id is not null then jsonb_build_object('supplier_id', choice.supplier_id)
                else n.buy end as buy,
           case when choice.kind is not null then choice.quantity
                -- Su proveedor hoy no lo tiene, o ya lo debe: pedírselo igual lo decide una persona.
                when n.buy ?| array['gone', 'late'] then 0
                else greatest(n.suggest - coalesce(covered.units, 0), 0) end as quantity
      from needs n
      left join cart choice on choice.kind = 'need' and choice.need_key = n.need_key
      left join lateral (
        select sum(other.quantity) as units
          from cart other
         where (other.kind = 'product'
                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1))
           and (other.need_key = n.need_key or other.product_id = n.buy ->> 'product_id')) covered on n.suggest > 0
  ), waiting as (
    -- Los repuestos que espera un trabajo y nadie ha pedido.
    select part.value as part, ceil((part.value ->> 'quantity')::numeric)::integer as quantity
      from (select 1 where public.job_parts_wait_mode(p_tenant_id) <> 'off') shown
     cross join lateral jsonb_array_elements(public.job_parts_display_internal(p_tenant_id, null, clock_timestamp(), false)) job
     cross join lateral jsonb_array_elements(job.value -> 'parts') part
     where part.value ->> 'step' = 'missing' and part.value #>> '{product,id}' is not null and part.value #>> '{buy,supplier_id}' is not null
       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
  ), lines as (
    select 'job' as kind, (w.part #>> '{buy,supplier_id}')::uuid as supplier_id, 'job:' || (w.part ->> 'id') as key, w.part ->> 'name' as label,
           w.quantity, (w.part #>> '{buy,cost}')::numeric * w.quantity as net, null::text as state, false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.loses, d.per_month
      from decided d
     where d.quantity > 0 and d.buy ->> 'supplier_id' is not null
    union all
    select c.kind, c.supplier_id, coalesce(n.need_key, c.kind || ':' || coalesce(c.product_id, c.listing ->> 'item_id')),
           coalesce(n.label, c.buy ->> 'name', c.listing ->> 'title'), c.quantity,
           case when c.kind <> 'listing' then public.stock_need_order_cost_internal(c.buy, c.quantity)
                -- La cotización de hoy; si no hay, lo que decía la página, en pesos.
                else coalesce(nullif(public.stock_need_order_cost_internal(jsonb_build_object('ali', c.official), c.quantity), 0),
                              case when upper(c.listing ->> 'currency') = 'CLP' and page.pack >= 1 and c.quantity % page.pack = 0 and page.price > 0 and page.shipping >= 0
                                   then page.price * (c.quantity / page.pack) + page.shipping end) end,
           n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month
      from cart c
      left join needs n on n.need_key = c.need_key
     cross join lateral (
       select (c.listing ->> 'pack_size')::numeric::integer as pack,
              case when jsonb_typeof(c.listing -> 'price') = 'number' then (c.listing ->> 'price')::numeric end as price,
              case when jsonb_typeof(c.listing -> 'shipping') = 'number' then (c.listing ->> 'shipping')::numeric end as shipping) page
     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  )
  select s.id, s.name, count(*)::integer, sum(l.quantity)::integer, sum(l.net),
         -- Sin el costo de algo no se dice un total a medias.
         case when bool_and(coalesce(l.net, 0) > 0) then round(sum(l.net * paid.times)) end,
         round(coalesce(sum(l.net * paid.times), 0)),
         (count(*) filter (where l.gone))::integer, (count(*) filter (where l.kind = 'job'))::integer,
         -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
         round(coalesce(sum(l.loses * l.net / l.quantity), 0)),
         jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', s.name))
                   order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key)
    from lines l
    join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
   cross join lateral (select s.is_active and public.supplier_no_tax_internal(p_tenant_id, s.id) as no_tax) taxed
   -- El precio de una publicación ya es el final.
   cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
   group by s.id, s.name
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_bills_all_internal(p_tenant_id uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb, waits boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with place as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), bank as (
    -- Sin el ajuste no hay cartola que esperar.
    select max(seen.through) as through, max(seen.read_on) as read_on
      from public.bank_statement_through_internal(p_tenant_id, p_now) seen
     where public.agent_today_statement_mode_internal(p_tenant_id)
  ), bills as (
    select 'bill:' || bill.bill_key as item_key, bill.unclear, bill.kind in ('vat', 'planned') as late_by_habit, true as can_match, bill.due_on,
           jsonb_strip_nulls(jsonb_build_object(
             'key', bill.bill_key, 'kind', bill.kind, 'title', public.bill_title_internal(bill.kind, bill.label, bill.month),
             'amount', bill.amount::bigint, 'on', bill.due_on, 'estimated', case when bill.estimated then true end)) as bill
      from place cross join lateral public.bills_ahead_internal(p_tenant_id, place.today + 5, p_now) bill
     where bill.kind in ('vat', 'monthly', 'planned')
    union all
    -- Los sueldos, desde que la semana está guardada o, si nadie la guardó, desde el lunes.
    select 'bill:wages:' || owed.week, false, false, owed.voucher_id is not null, owed.due_on,
           jsonb_strip_nulls(jsonb_build_object(
             'key', 'wages:' || owed.week, 'kind', 'wages', 'title', 'Sueldos de la semana',
             'amount', round(owed.amount)::bigint, 'on', owed.due_on, 'estimated', case when owed.estimated then true end,
             'ref', owed.voucher_id))
      from place cross join lateral public.wages_owed_internal(p_tenant_id, p_now) owed
     where round(owed.amount) > 0 and owed.due_on <= place.today + 5
  ), judged as (
    select bills.*, place.today, bank.through,
           case when bills.can_match then public.bill_statement_says_internal(place.today, bills.due_on, bills.late_by_habit, bank.through, bank.read_on)
                else 'ask' end as says
      from bills cross join place cross join bank
  )
  -- Lo que la cartola dijo que no está deja de ser una duda: falta pagarlo.
  select judged.item_key,
         case when judged.unclear and judged.says <> 'missing' then 'bill_unclear' else 'bill_due' end,
         case when judged.says = 'missing' or (not judged.unclear and judged.due_on <= judged.today + 1) then 'first' else 'calm' end, 'owner',
         case when judged.unclear and judged.says <> 'missing' then 5 else 3 end::numeric, judged.due_on::timestamp at time zone 'UTC', null::timestamptz,
         jsonb_build_object('bill', judged.bill || case when judged.says = 'missing' then jsonb_build_object('missing', judged.through) else '{}'::jsonb end),
         judged.says = 'waits'
    from judged
$function$;

CREATE OR REPLACE FUNCTION public.job_parts_display_internal(p_tenant_id uuid, p_job_ids uuid[], p_now timestamp with time zone, p_include_waiters boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
begin
  return (
    with zone as (
      select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
    ), jobs as (
      select job.id, job.job_number, job.status_updated_at, upper(btrim(coalesce(status.code, job.status, ''))) as code,
             nullif(split_part(btrim(customer.name), ' ', 1), '') as who,
             -- Sólo a un celular chileno se le escribe.
             case when right(regexp_replace(coalesce(customer.phone, ''), '\D', '', 'g'), 9) ~ '^9\d{8}$' then customer.id end as reach,
             nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '') as bike
        from public.mechanic_jobs job
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind <> 'sale'
         and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
         and (p_job_ids is null or job.id = any (p_job_ids))
    ), parts as (
      select need.id, need.mechanic_job_id as job_id, need.product_id, need.quantity, need.supply_state, need.created_at, need.updated_at,
             need.version, need.created_by, need.original_description, need.job_bike_id,
             link.id as link_id, link.order_id, link.ask_id, link.supplier_id, link.source, link.asked_at, link.expected_on, link.product_id as brings_id,
             case when p_include_waiters and link.order_id is not null
               then public.job_part_key_internal(p_tenant_id, need.product_id) end as part_key
        from jobs
        join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = jobs.id
         and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
        left join public.supply_need_links link on link.supply_need_id = need.id and link.undone_at is null
    ), orders as materialized (
      select so.id, so.supplier_id, public.supplier_order_json_internal(so) as o, public.supplier_order_arrival_internal(so, p_now) as arrival
        from public.supplier_orders so
       where so.tenant_id = p_tenant_id and so.id in (select parts.order_id from parts where parts.order_id is not null)
    ), waiting_links as materialized (
      -- Los demás trabajos de un pedido compartido sólo aparecen en el detalle.
      select other.order_id, need.mechanic_job_id, need.tenant_id,
             public.job_part_key_internal(p_tenant_id, need.product_id) as part_key
        from public.supply_need_links other
        join public.supply_needs need on need.id = other.supply_need_id
         and need.tenant_id = other.tenant_id and need.usage_state = 'pending'
       where p_include_waiters and other.tenant_id = p_tenant_id and other.undone_at is null
         and other.order_id in (select order_id from parts where order_id is not null)
    ), waiters as materialized (
      -- Comprobar cada trabajo a lo sumo una vez aunque espere varias piezas.
      select job.id, customer.name
        from (select distinct tenant_id, mechanic_job_id from waiting_links) waiting
        join public.mechanic_jobs job on job.id = waiting.mechanic_job_id and job.tenant_id = waiting.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where not public.mechanic_job_is_test_fixture_internal(job.job_number, job.client_request, job.diagnosis,
         job.work_performed, job.notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
    ), shown as (
      select parts.job_id, parts.created_at, parts.id,
             case when parts.supply_state = 'covered' then 'here'
                  when parts.supply_state = 'received' then 'here'
                  when parts.link_id is null then 'missing'
                  when orders.o ? 'delivered_at' then 'arrived'
                  when orders.o ? 'shipped_at' then 'coming'
                  else 'ordered' end as step,
             jsonb_strip_nulls(jsonb_build_object(
               'id', parts.id, 'version', parts.version, 'quantity', parts.quantity, 'since', parts.created_at, 'bike_id', parts.job_bike_id,
               'name', coalesce(nullif(btrim(product.website_name), ''), product.name, parts.original_description),
               'short', called.short, 'spoken', public.job_part_spoken_internal(called.short),
               'by_hand', nullif(parts.created_by is not null, false),
               'here_at', case when parts.supply_state in ('received', 'covered') then parts.updated_at end,
               'said', nullif(parts.supply_state = 'covered', false),
               'product', case when product.id is not null then jsonb_strip_nulls(jsonb_build_object('id', product.id, 'sku', product.sku,
                 'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')))) end,
               -- Viene otra marca que sirve para lo mismo.
               'instead', case when brings.id is not null and brings.id <> parts.product_id
                 then coalesce(nullif(btrim(brings.website_name), ''), brings.name) end,
               'order', case when parts.link_id is not null then jsonb_strip_nulls(jsonb_build_object(
                 'id', parts.order_id, 'ref', orders.o->>'ref', 'supplier_id', parts.supplier_id, 'supplier', supplier.name,
                 'asked_at', coalesce((orders.o->>'ordered_at')::timestamptz, parts.asked_at), 'ready_at', orders.o->>'ready_at',
                 'shipped_at', orders.o->>'shipped_at', 'carrier', orders.o#>>'{freight,carrier}', 'freight', orders.o#>>'{freight,freight_order}',
                 'arrived_at', orders.o->>'delivered_at', 'entered_at', orders.o->>'received_at', 'purchase_id', orders.o#>>'{purchases,0,id}',
                 'by_person', nullif(parts.source = 'person', false), 'seen', nullif(parts.order_id is not null, false),
                 'on', coalesce(parts.expected_on::text, orders.arrival->>'on',
                                case when parts.order_id is null and days.typical is not null
                                  then public.workshop_next_open_day_internal(p_tenant_id, (parts.asked_at at time zone zone.z)::date + days.typical)::text end),
                 'latest', coalesce(parts.expected_on::text, orders.arrival->>'latest'),
                 'late_days', coalesce((orders.arrival->>'late_days')::integer, nullif(greatest(zone.today - parts.expected_on, 0), 0)),
                 'units', units.units, 'for', others.who)) end,
               'buy', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then bought.item end)) as item
        from parts
        cross join zone
        left join public.products product on product.id = parts.product_id and product.tenant_id = p_tenant_id
        left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
        cross join lateral (
          select public.job_part_short_internal(category.full_path, coalesce(product.name, parts.original_description)) as short) called
        left join public.products brings on brings.id = parts.brings_id and brings.tenant_id = p_tenant_id
        left join public.suppliers supplier on supplier.id = parts.supplier_id and supplier.tenant_id = p_tenant_id
        left join orders on orders.id = parts.order_id
        left join lateral public.supplier_days_internal(p_tenant_id, parts.supplier_id) days on parts.supplier_id is not null
        left join lateral (
          -- Cuántas vienen de eso, y quién más espera una.
          select sum(brought.units) as units
            from public.supplier_orders so
            cross join lateral public.supplier_order_units_internal(so) brought
           where so.id = parts.order_id and brought.product_id = parts.brings_id) units on parts.order_id is not null
        left join lateral (
          select jsonb_agg(distinct nullif(split_part(btrim(customer.name), ' ', 1), '')) filter (where customer.name is not null) as who
            from waiting_links need
            join waiters customer on customer.id = need.mechanic_job_id
           where need.order_id = parts.order_id and need.mechanic_job_id <> parts.job_id
             and need.part_key = parts.part_key) others on parts.order_id is not null
        left join lateral (
          -- La última vez que se compró: a quién, a cuánto y cuánto demora.
          select jsonb_strip_nulls(jsonb_build_object('supplier_id', last.supplier_id, 'supplier', seller.name, 'cost', coalesce(today.cost, last.cost), 'on', last.bought_on,
                   'fastest', waited.fastest, 'slowest', waited.slowest)) as item
            from (
              select invoice.supplier_id, line.unit_cost as cost, invoice.date::date as bought_on
                from public.purchase_invoice_lines line
                join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
               where line.tenant_id = p_tenant_id and line.product_id = parts.product_id and invoice.supplier_id is not null
                 and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
               order by invoice.date desc, invoice.created_at desc
               limit 1) last
            left join public.suppliers seller on seller.id = last.supplier_id and seller.tenant_id = p_tenant_id
            left join lateral (
              select costs.cost
                from public.stock_costs_internal(p_tenant_id, jsonb_build_array(jsonb_build_object('product_id', parts.product_id, 'supplier_id', last.supplier_id))) costs
               where public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' and costs.source <> 'card') today on true
            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought on parts.product_id is not null and parts.link_id is null
    )
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'job_id', jobs.id, 'number', jobs.job_number, 'who', jobs.who, 'reach', jobs.reach, 'bike', jobs.bike,
             'told', public.job_part_told_internal(p_tenant_id, jobs.id, mine.waiting_since),
             -- En REPUESTOS sin decir cuál.
             'unknown', nullif(jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null, false),
             'lines', case when jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', coalesce(nullif(btrim(product.website_name), ''), product.name),
                        'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')),
                        'quantity', item.quantity, 'stock', product.stock_quantity)) order by item.created_at, item.id)
                 from public.mechanic_job_items item
                 join public.products product on product.id = item.product_id and product.tenant_id = item.tenant_id
                where item.tenant_id = p_tenant_id and item.job_id = jobs.id and item.quantity > 0
                  and public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)) end,
             'paused', nullif(jobs.code = 'ESPERANDO_REPUESTOS', false),
             'since', case when jobs.code = 'ESPERANDO_REPUESTOS' then jobs.status_updated_at end,
             'parts', coalesce(mine.parts, '[]'::jsonb))) order by mine.first_at nulls last, jobs.job_number), '[]'::jsonb)
      from jobs
      left join lateral (
        select jsonb_agg(shown.item || jsonb_build_object('step', shown.step)
                         order by array_position(array['missing', 'ordered', 'coming', 'arrived', 'here'], shown.step), shown.created_at, shown.id) as parts,
               min(shown.created_at) as first_at, min(shown.created_at) filter (where shown.step <> 'here') as waiting_since
          from shown where shown.job_id = jobs.id) mine on true
     where mine.parts is not null or jobs.code = 'ESPERANDO_REPUESTOS'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.bills_ahead_all_internal(p_tenant_id uuid, p_until date, p_now timestamp with time zone DEFAULT now())
 RETURNS TABLE(bill_key text, kind text, label text, month date, amount numeric, due_on date, estimated boolean, unclear boolean, ref_id uuid, account_id uuid, settled_from text, settled_on date, settled_amount numeric, settled_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today,
           date_trunc('month', p_now at time zone zone.name)::date as this_month
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), bills as (
    -- El IVA de los meses ya cerrados. Se miran seis para que un pago viejo
    -- encuentre su mes, y se preguntan los cuatro últimos.
    select 'vat:' || to_char(vat.month, 'YYYY-MM') as bill_key, 'vat' as kind, null::text as label, vat.month, vat.due as amount,
           vat.due_on, true as estimated, null::uuid as ref_id, null::uuid as account_id
      from place
      cross join lateral public.vat_months_internal(p_tenant_id, (place.this_month - interval '6 months')::date,
                                                    (place.this_month - interval '1 month')::date, p_now) vat
     where vat.paid_on is null and vat.due > 0 and vat.month >= place.this_month - interval '4 months'
    union all
    -- El de fin de mes que espera la cartola no se pierde porque empezó otro.
    select 'monthly:' || md5(learned.payee) || ':' || to_char(turn.month, 'YYYY-MM'), 'monthly', learned.label, turn.month::date, learned.amount,
           least(turn.month::date + learned.due_day - 1, (turn.month + interval '1 month')::date - 1), true, null, learned.account_id
      from place
      cross join public.learned_monthly_bills_internal(p_tenant_id, p_now) learned
      cross join lateral generate_series(
        place.this_month::timestamp - make_interval(months => case when public.agent_today_statement_mode_internal(p_tenant_id) then 1 else 0 end),
        date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
     where date_trunc('month', learned.last_on::timestamp) < turn.month
    union all
    select 'planned:' || bill.id || ':' || turn.due_on, 'planned', bill.label, date_trunc('month', turn.due_on::timestamp)::date, bill.amount,
           turn.due_on, false, bill.id, bill.account_id
      from place
      join public.planned_bills bill on bill.tenant_id = p_tenant_id and bill.is_active
      cross join lateral (
        select (bill.first_on + make_interval(months => n * coalesce(bill.every_months, 0)))::date as due_on
          from generate_series(0, case when bill.every_months is null then 0 else 600 / bill.every_months end) n
      ) turn
     where turn.due_on <= p_until and turn.due_on > place.today - 75
       -- Su gasto ya está en el libro.
       and not exists (
         select 1 from public.expense_lines line
           join public.expenses expense on expense.id = line.expense_id and expense.tenant_id = p_tenant_id
          where line.account_id = bill.account_id and expense.posting_status = 'posted' and expense.total_amount >= bill.amount * 0.6
            and (expense.issue_date at time zone place.zone)::date between turn.due_on - 20 and turn.due_on + 20)
    union all
    -- Compras recibidas que se deben, y pedidos que el proveedor espera que se
    -- transfieran.
    select 'purchase:' || invoice.id, 'purchase', invoice.supplier_name, null, invoice.balance,
           coalesce(invoice.due_date, invoice.date)::date, false, invoice.id, null
      from public.purchase_invoices invoice
     where invoice.tenant_id = p_tenant_id and invoice.balance > 0
       and public.purchase_invoice_is_posted_internal(invoice.status)
    union all
    select 'order:' || (pending.data#>>'{order,id}'), 'order', pending.data#>>'{order,supplier}', null,
           (pending.data#>>'{order,total}')::numeric, place.today, false, (pending.data#>>'{order,id}')::uuid, null
      from place cross join lateral public.agent_today_orders_internal(p_tenant_id, null, p_now) pending
     where pending.kind = 'order_pay'
  )
  select bills.bill_key, bills.kind, bills.label, bills.month, round(bills.amount), bills.due_on, bills.estimated,
         -- Venció y no aparece pagado.
         bills.kind in ('vat', 'monthly', 'planned') and bills.due_on < place.today - 3,
         bills.ref_id, bills.account_id, settled.source, settled.paid_on, settled.amount, settled.settled_at
    from bills cross join place
    left join public.bill_settlements settled
      on settled.tenant_id = p_tenant_id and settled.bill_key = bills.bill_key
         -- Si su asiento se revirtió o su gasto se borró, vuelve a deberse.
     and (settled.source in ('bank', 'none')
          or exists (select 1 from public.journal_entries entry
                      where entry.id = settled.journal_entry_id and entry.status = 'posted'
                        and not exists (select 1 from public.journal_entries undone
                                         where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id and undone.status = 'posted'))
          or exists (select 1 from public.expenses expense
                      where expense.id = settled.expense_id and expense.posting_status <> 'void'))
   where bills.due_on <= p_until and bills.amount >= 1
$function$;

CREATE OR REPLACE FUNCTION public.stock_cart_rows_internal(p_tenant uuid)
 RETURNS TABLE(id uuid, line_key text, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select c.id,c.line_key,jsonb_strip_nulls(jsonb_build_object(
    'id',c.id,'revision',c.revision,'kind',c.kind,'supplier_id',c.supplier_id,'supplier',s.name,
    'need_key',c.need_key,'product_id',c.product_id,'job_part_id',c.job_part_id,
    'quantity',c.quantity,'actor_id',c.actor_id,'updated_at',c.updated_at,
    'actor',coalesce(nullif(btrim(e.first_name),''),'Equipo'),
    'pending_chat_id',case when a.cancelled_at is null then a.conversation_id end,
    'listing',c.listing,
    'official',case when c.kind='listing' and public.aliexpress_prices_on_internal(p_tenant) then (
      select public.aliexpress_quote_offer_internal(p_tenant,chosen.item_id,chosen.sku_id,chosen.units)
        from public.stock_cart_listings_internal(p_tenant) chosen where chosen.line_id=c.id) end,
    'buy',case when p.id is not null then jsonb_build_object(
      'product_id',p.id,'name',p.name,'sku',p.sku,'price',p.price,
      'ali',o.ali,'cost',coalesce(o.cost,p.cost),
      'bought_on',case when m.supplier_id=c.supplier_id then m.bought_on end,
      'contents',(select nullif(public.stock_need_contents_internal(p.name,coalesce(case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost)),1)
                    from public.stock_needs eye where eye.tenant_id=c.tenant_id and eye.need_key=c.need_key and eye.by_eye),
      'stock',coalesce(p.stock_quantity,p.inventory_qty,0),
      'image_url',coalesce(nullif(p.image_url_optimized,''),p.image_url),
      'supplier_id',c.supplier_id,'supplier',s.name)||coalesce(o.said,'{}'::jsonb) end))
    from public.stock_cart_open_internal(p_tenant) c
    left join public.stock_need_asks a on a.id=c.ask_id and a.tenant_id=c.tenant_id
    left join public.suppliers s on s.id=c.supplier_id and s.tenant_id=c.tenant_id
    left join public.products p on p.id=c.product_id and p.tenant_id=c.tenant_id
    left join public.stock_need_products m on m.product_id=p.id and m.tenant_id=c.tenant_id
    left join public.stock_costs_internal(p_tenant,(
      select coalesce(jsonb_agg(jsonb_build_object('product_id',x.product_id,'supplier_id',x.supplier_id)),'[]'::jsonb)
        from public.stock_cart_open_internal(p_tenant) x where x.product_id is not null and x.supplier_id is not null)) o
      on o.product_id=c.product_id and o.supplier_id=c.supplier_id
    left join public.user_profiles u on u.user_id=c.actor_id and u.tenant_id=c.tenant_id
    left join public.employees e on e.id=u.employee_id and e.tenant_id=c.tenant_id
$function$;

CREATE OR REPLACE FUNCTION public.job_line_part_internal(p_profile text, p_category text, p_system_key text, p_name text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select case
    when p_profile in ('brake_adjustment', 'brake_cable_replace_adjust', 'brake_service_general', 'caliper_service',
                       'hydraulic_brake_bleed', 'piston_clean_and_reset', 'rotor_truing') then 'brakes'
    when p_profile in ('bottom_bracket_adjustment', 'bottom_bracket_service') then 'bottom_bracket'
    when p_profile = 'headset_service' then 'headset'
    when p_profile = 'derailleur_adjustment' then 'shifting'
    when p_profile = 'chain_lube' then 'cleaning'
    when p_profile = 'hub_service' then 'hubs'
    when p_profile in ('wheel_build_and_true', 'wheel_truing') then 'truing'
    when p_profile in ('tube_replacement', 'tubeless_conversion') then 'tires'
    -- «Fundas y piolas» es de los frenos o de los cambios: lo dice la línea.
    when said.cat ~ '(cables y fundas|fundas y piolas)' then
      case when p_system_key like '%brake%' or said.name ~ 'fren' and said.name !~ 'cambio' then 'brakes' else 'shifting' end
    when said.cat ~ '/ frenos' then 'brakes'
    when said.cat ~ '/ motor' then 'bottom_bracket'
    when said.cat ~ '/ transmision / pinones' then 'sprockets'
    when said.cat ~ '/ transmision / (cadenas|missinglink)' then 'chain'
    when said.cat ~ '/ suspension' then 'suspension'
    when said.cat ~ '/ cambios' then 'shifting'
    when said.cat ~ '/ limpieza' then 'cleaning'
    when said.cat ~ '/ ruedas / mazas' then 'hubs'
    when said.cat ~ '/ ruedas / (neumaticos|camaras|tubeless)' then 'tires'
    when said.cat ~ '/ direccion / (juego|arana|espaciador)' or said.cat = 'servicio / direccion' and said.name !~ 'cinta' then 'headset'
    -- Sin ficha, por cómo se llama.
    when said.name ~ '(manten|ajust|regul|servic|reempl|cambio de).*fren|pastilla|\mpatin' then 'brakes'
    when said.name ~ '(manten|ajust|servic).*direccion' then 'headset'
    when said.name ~ '(manten|ajust|servic).*motor' then 'bottom_bracket'
    when said.name ~ '(manten|ajust|servic).*maza' then 'hubs'
    when said.name ~ '(manten|ajust|regul).*cambio' then 'shifting'
    when said.name ~ 'centrado' then 'truing'
    when said.name ~ 'limpieza|oxido|lavado|lubricacion' then 'cleaning'
    when said.name ~ '\mcadena' then 'chain'
  end
  from (select translate(lower(coalesce(p_category, '')), 'áéíóúüñ', 'aeiouun') as cat,
               translate(lower(coalesce(p_name, '')), 'áéíóúüñ', 'aeiouun') as name) said
$function$;

CREATE OR REPLACE FUNCTION public.job_sheet_piece_reason_internal(p_piece text, p_seen jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  with read as (
    select case when p_seen->>'pad_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'pad_wear_percent')::numeric end as pads,
           case when p_seen->>'rotor_thickness_mm' ~ '^[0-9.]+$' then (p_seen->>'rotor_thickness_mm')::numeric end as rotor,
           case when p_seen->>'chain_wear_percent' ~ '^[0-9.]+$' then (p_seen->>'chain_wear_percent')::numeric end as chain,
           case when jsonb_typeof(p_seen->'symptom_keys') = 'array' then p_seen->'symptom_keys' else '[]'::jsonb end as signs,
           coalesce(p_seen->>'hub_bearing_condition', p_seen->>'headset_bearing_condition', p_seen->>'bearing_condition') as bearing,
           coalesce(p_seen->>'headset_noise_status', p_seen->>'noise_status') as noise
  ), seen as (
    -- El medidor de cadena y la barra de pastillas guardaron un tiempo de 0 a 1.
    select case when read.pads <= 1 then read.pads * 100 else read.pads end as pads,
           read.rotor,
           case when read.chain <= 1 then read.chain * 100 else read.chain end as chain,
           read.signs, read.bearing, read.noise
      from read
  )
  select case p_piece
    when 'pads' then case
      when seen.pads >= 75 then 'Cambio urgente'
      when p_seen->>'pad_contamination_status' = 'replace' then 'Para cambiar'
      when seen.pads >= 60 then 'Gastadas'
      when p_seen->>'pad_contamination_status' = 'contaminated' then 'Contaminadas' end
    when 'rotor' then case
      when p_seen->>'rotor_trueness_status' = 'replace' or p_seen->>'rotor_contamination_status' = 'replace' then 'Para cambiar'
      -- El espesor sí se mide.
      when seen.rotor between 0.5 and 1.55 then 'Delgado, ' || replace(seen.rotor::text, '.', ',') || ' mm'
      when p_seen->>'rotor_trueness_status' in ('attention', 'misaligned') then 'Desviado'
      when p_seen->>'rotor_contamination_status' = 'contaminated' then 'Contaminado' end
    when 'brake' then case
      when seen.signs ? 'low_power' then 'Frena poco'
      when seen.signs ? 'spongy_lever' then 'Manilla esponjosa'
      when seen.signs ? 'intermittent' then 'Frena a ratos'
      when seen.signs ? 'rubbing' then 'Roza'
      when seen.signs ? 'vibration' then 'Vibra'
      when seen.signs ? 'noise' then 'Suena' end
    when 'bearing' then case
      when seen.bearing = 'replace' then 'Para cambiar'
      when seen.bearing = 'play' then 'Con juego'
      when seen.bearing = 'rough' then 'Gira áspero'
      when seen.bearing = 'service' then 'Pide mantención'
      when seen.noise in ('creaking', 'clicking', 'knocking', 'service') then 'Suena' end
    when 'wheel' then case
      when p_seen->>'rim_condition' = 'cracked' then 'Llanta trizada'
      when p_seen->>'rim_condition' = 'replace' then 'Llanta para cambiar'
      when p_seen->>'rim_condition' = 'bent' then 'Llanta doblada'
      when p_seen->>'spoke_condition' = 'broken' then 'Rayo cortado'
      when p_seen->>'spoke_condition' = 'loose' then 'Rayos sueltos'
      when p_seen->>'spoke_condition' = 'uneven' then 'Descentrada' end
    when 'tire' then case p_seen->>'tire_condition'
      when 'replace' then 'Para cambiar' when 'damaged' then 'Dañado' when 'worn' then 'Gastado' end
    when 'tube' then case when p_seen->>'tube_condition' = 'flat' then 'Pinchada' end
    when 'chain' then case when seen.chain >= 75 then 'Muy gastada' when seen.chain >= 50 then 'Gastada' when seen.chain is not null then null
      when p_seen->>'chain_wear_band' = 'over_75' then 'Muy gastada' when p_seen->>'chain_wear_band' = '50_to_75' then 'Gastada' end
    when 'sprockets' then case p_seen->>'cassette_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'chainrings' then case p_seen->>'chainring_condition' when 'replace' then 'Para cambiar' when 'worn' then 'Gastado' end
    when 'derailleur' then case p_seen->>'rear_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end
    when 'front_derailleur' then case p_seen->>'front_derailleur_condition' when 'replace' then 'Para cambiar' when 'bent' then 'Doblado' end
    when 'shifter' then case p_seen->>'shifter_condition' when 'replace' then 'Para cambiar' when 'sticky' then 'Pegado' end
    when 'cables' then case
      when p_seen->>'cable_condition' = 'frayed' then 'Piola deshilachada'
      when p_seen->>'cable_condition' = 'replace' then 'Piolas para cambiar'
      when p_seen->>'cable_condition' = 'housing_damaged' then 'Funda dañada'
      when p_seen->>'cable_condition' = 'corroded' then 'Piola oxidada'
      when p_seen->>'rear_derailleur_condition' = 'bent' then 'Cambio trasero doblado'
      when p_seen->>'cable_condition' = 'high_friction' then 'Piola dura' end
    when 'dirt' then case p_seen->>'chain_lubrication_status'
      when 'contaminated' then 'Transmisión sucia' when 'dirty' then 'Transmisión sucia' when 'dry' then 'Transmisión seca' end
    when 'fork' then case p_seen->>'fork_condition'
      when 'replace' then 'Para cambiar' when 'leaking' then 'Con fuga' when 'play' then 'Con juego'
      when 'sticky' then 'Pegada' when 'rough' then 'Áspera' when 'service' then 'Pide mantención' end
  end
  from seen
$function$;

CREATE OR REPLACE FUNCTION public.chat_message_class_internal(p_metadata jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case
    -- El compositor del chat de la app: texto, WhatsApp, plantilla, archivo, Instagram.
    when coalesce(p_metadata ->> 'client_message_id', '') like 'temp-%' then 'chat'
    -- Lo que manda el ERP solo, por su llave (está desde la primera fila) o por lo
    -- que la bandeja agrega después.
    when coalesce(p_metadata ->> 'client_message_id', '')
           ~ '^(workshop-notice|review-request|card-reply|quote-review|quote-adjust|quote-text|after-hours|supplier-order):'
      or coalesce(p_metadata ? 'workshop_notice_id', false)
      or coalesce(p_metadata ->> 'source', '') in (
           'workshop_notice', 'review_request', 'workshop_card_reply',
           'workshop_quote_confirmation', 'workshop_quote_adjusted', 'claude_after_hours')
      then 'automatic'
    -- Una persona desde otra pantalla: la factura, el comprobante, el estado del trabajo.
    when p_metadata ->> 'source' = 'flutter_erp' then 'elsewhere'
    -- Una persona desde la app de Instagram o de Messenger (R-203).
    when p_metadata ->> 'source' = 'meta_app' then 'chat'
    -- Lo desconocido no contesta ni cierra nada.
    else 'automatic'
  end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_message_failed_internal(p_status text, p_meta jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select array[p_status, p_meta->>'whatsapp_status', p_meta->>'meta_status', p_meta->>'external_status'] && array['failed']
     and not (array[p_status, p_meta->>'whatsapp_status', p_meta->>'meta_status', p_meta->>'external_status']
               && array['delivered', 'read'])
$function$;

CREATE OR REPLACE FUNCTION public.chat_after_hours_is_tap_internal(p_metadata jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select coalesce(p_metadata ? 'whatsapp_job_action', false)
      or coalesce(p_metadata->'raw_payload'->'message'->>'type', '') in ('button', 'interactive');
$function$;

CREATE OR REPLACE FUNCTION public.message_said_internal(p_content text, p_metadata jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select coalesce(nullif(btrim(p_metadata #>> '{transcript,text}'), ''), p_content)
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_step_is_wait_code(p_code text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'pg_catalog'
AS $function$
  select upper(btrim(coalesce(p_code, '')))
    in ('ESPERANDO_REPUESTOS', 'EN_PAUSA', 'CONTACTAR');
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_streak_key_internal(p_key text, p_kind text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case
    when p_kind = 'stock_buy' then 'stock:buy:' || split_part(p_key, ':', 3)
    when p_kind in ('stock_short', 'stock_check', 'stock_count', 'cash_count', 'week_review', 'month_review', 'tasks_old',
                    'price_review', 'questions') then p_kind
    else p_key end
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_whole_packs_internal(p_buy jsonb, p_units integer)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case when p_units > 0 and p_buy #>> '{ali,state}' = 'ok'
              then (ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,units}')::integer)::integer
              else p_units end
$function$;

CREATE OR REPLACE FUNCTION public.stock_cart_ali_internal(p_website text, p_name text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select coalesce(btrim(p_website),'') ~* '^(https?://)?([a-z0-9-]+\.)*aliexpress\.(com|cl|es|us|ru)(/|$)'
      or coalesce(btrim(p_name),'') ~* '^ali ?express( |$)'
$function$;

drop function public.bills_ahead_all_internal(uuid, date, timestamptz, text[]);
drop function public.stock_cart_rows_internal(uuid, jsonb);
commit;
