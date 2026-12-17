-- Una visita que ya pasó sale de «Hoy» (2026-12-16).
--
-- A las 20:02, con el taller cerrado, lo primero de la lista era «Viene …»: esa
-- persona había retirado su bici a las 19:28. Se daba por cumplida si el trabajo
-- se abría o se entregaba después del mensaje; el suyo se canceló, porque se
-- la llevó sin arreglarla. Y una visita seguía siendo «de hoy» hasta la
-- medianoche, aunque su hora hubiera pasado.
--
-- Además «voy en camino» se leía «viene hoy entre 18:01 y 19:00», con la hora del
-- mensaje como si la hubiera dicho la persona: ahora es «antes de las 19:00».
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217080000_a_visit_that_passed_leaves_today.sql

begin;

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
           public.chat_review_evidence_internal(p_tenant_id, action.evidence_message_ids, action.quote) as messages
      from public.chat_review_actions action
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
  ), jobs as materialized (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
           -- Como se llama en la tabla de este taller.
           (select status.name from public.job_statuses status
             where status.id = job.status_id and status.tenant_id = p_tenant_id) as status_name,
           plans.plan#>>'{steps,0,code}' as step,
           coalesce((plans.plan->>'balance')::numeric, 0) as balance,
           coalesce((plans.plan->>'total')::numeric, 0) as total,
           customer.id as customer_id, customer.name as customer_name,
           nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '') as bike,
           chat.conversation_id, chat.last_at as chat_at, chat.last_text, chat.last_from_customer, chat.channel,
           chat.answered_sequence, chat.asked_at, chat.asked_text, coalesce(chat.waits_answer, false) as waits_answer,
           coalesce(chat.promised, false) as promised, job.status_updated_at,
           (plans.plan#>>'{facts,finished_at}')::timestamptz as finished_at,
           (plans.plan#>>'{facts,received_at}')::timestamptz as received_at,
           (plans.plan#>>'{facts,queued_at}')::timestamptz as queued_at,
           (plans.plan->>'quote_sent_at')::timestamptz as quote_sent_at,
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
           public.agent_today_ask_internal(said.id, said.payload, said.quote, said.created_at, said.messages) as said_ask,
           case when said.id is not null then coalesce(said.told, '{}'::jsonb)
             || jsonb_build_object('step', said.step, 'text', left(said.quote, 240), 'ask_id', said.id) end as said_item,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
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
           and coalesce(job.status_updated_at, job.created_at) <= a.created_at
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
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),
            -- El taller ya lo dijo en el chat y falta en la tabla. Va con el tipo
            -- de siempre para las versiones que no conocen `said`.
            (3, case jobs.stage when 'taller' then 'job_workshop' when 'recepcion' then 'job_diagnose' when 'para_retirar' then 'job_pickup'
                  else case when jobs.visit_today then 'visit' else 'ask' end end,
                case when jobs.visit_today then 'pickup' else 'first' end, case when jobs.visit_today then 4 else 12 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.said_at),
                jobs.said_step in ('finish', 'decline', 'deliver', 'approve')),
            (4, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and (jobs.quoting_item is not null or jobs.reply_item is not null))),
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
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),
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
           when picked.place = 3 then 'ask:' || jobs.said_id
           when picked.place = 8 then 'visit:' || jobs.visit_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case when picked.place = 2 then jobs.asked_at when picked.place in (1, 3) then null
              when picked.place = 8 then (jobs.visit_item->>'said_at')::timestamptz else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
             'stage', jobs.stage, 'status', jobs.status_code, 'status_name', jobs.status_name, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case picked.kind
               when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'said', jobs.said_item,
           'chat', case
             when picked.place = 2 then jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case picked.place when 1 then jobs.lines_item when 2 then jobs.reply_item when 3 then jobs.said_ask
                                    when 4 then coalesce(jobs.quoting_item, jobs.reply_item) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo. Si Claude ya leyó qué pide, va
  -- con ese título.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'ask', (select public.agent_today_ask_internal(a.id, a.payload, a.quote, a.created_at, a.messages) from asks a
                    where a.conversation_id = c.conversation_id and a.kind = 'task' and (a.closes_with = 'reply' or a.complaint)
                    order by a.created_at desc limit 1),
           'chat', jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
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

create or replace function public.agent_today_visit_internal(p_visit jsonb, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path to 'pg_catalog'
as $$
  select concat_ws(' ',
    case when p_now > v.ends + interval '15 minutes' then 'quedó de venir' else 'viene' end,
    case when v.days <= 0 then 'hoy' when v.days = 1 then 'mañana' else 'el ' || to_char(v.starts, 'DD-MM') end,
    case when v.span = interval '0' then 'a las ' || to_char(v.starts, 'HH24:MI')
         when v.span >= interval '6 hours' then null
         -- Parte cuando lo escribió: esa hora la puso el reloj, no la persona.
         when abs(extract(epoch from v.begins - v.said_at)) <= 300 then 'antes de las ' || to_char(v.stops, 'HH24:MI')
         when v.span > interval '90 minutes' and extract(hour from v.stops) <= 13 then 'en la mañana'
         when v.span > interval '90 minutes' and extract(hour from v.starts) >= 14 then 'en la tarde'
         else 'entre ' || to_char(v.starts, 'HH24:MI') || ' y ' || to_char(v.stops, 'HH24:MI') end)
    from (select t.begins, t.ends, t.said_at, t.ends - t.begins as span,
                 t.begins at time zone p_zone as starts, t.ends at time zone p_zone as stops,
                 (t.begins at time zone p_zone)::date - (p_now at time zone p_zone)::date as days
            from (select (p_visit->>'from')::timestamptz as begins, (p_visit->>'to')::timestamptz as ends,
                         (p_visit->>'said_at')::timestamptz as said_at) t
           where t.begins is not null and t.ends is not null) v
$$;

revoke all on function public.agent_today_work_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_visit_internal(jsonb, timestamptz, text) from public, anon, authenticated, service_role;

commit;
