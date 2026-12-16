-- «Hoy»: lo que le toca al taller ahora, en orden y con su acción lista
-- (2026-12-16).
--
-- El dueño: «una sección activa, que no que se le tenga que estar
-- preguntando… que pueda ir al ritmo diario con lo que hay que hacer… con las
-- acciones listas para simplemente aprobarlas… gastando la menor cantidad de
-- tokens posible».
--
-- * La lista se calcula al leerla, con reglas: no gasta ni una llamada a un
--   modelo y nunca queda vieja. Claude aporta lo que ya leyó en los chats
--   (`chat_review_actions`), que hasta hoy esperaba en una pestaña aparte, y
--   quién quedó de venir y cuándo (`customer_visits`), que no quedaba en
--   ninguna.
-- * Un trabajo aparece una sola vez, con lo que le toca ahora. Su paso es el de
--   `mechanic_job_next_steps_v1`: la misma regla de la tabla y el formulario.
-- * Cada fuente va en su función. Si una falla, las demás salen igual y la
--   lista dice cuál falta.
-- * `agent_today_items` guarda lo que se mostró cada día y en qué terminó: de
--   ahí sale el avance del día y cuánto se demora cada cosa.
-- * `agent_today_marks` guarda lo que una persona hizo con cada cosa (la tomó,
--   la dejó para después, dijo que no corresponde). Es el registro del que se
--   aprende qué sobra y qué se puede hacer solo.
--
-- Nada de aquí cambia un trabajo, una factura ni el stock: cada acción va por
-- el comando de siempre. Fuera del respaldo del taller.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- Quién quedó de venir
-- ---------------------------------------------------------------------------

create table if not exists public.customer_visits (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid,
  customer_id uuid,
  job_id uuid,
  purpose text not null,
  expected_from timestamptz not null,
  expected_to timestamptz not null,
  said text,
  message_id uuid,
  said_at timestamptz not null default clock_timestamp(),
  review_id uuid,
  replaced_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  constraint customer_visits_purpose check (purpose in ('pickup', 'dropoff', 'other')),
  constraint customer_visits_window check (expected_to >= expected_from and expected_to < expected_from + interval '24 hours'),
  constraint customer_visits_said check (said is null or length(said) <= 300)
);

create index if not exists customer_visits_open
  on public.customer_visits (tenant_id, expected_to) where replaced_at is null;
create index if not exists customer_visits_conversation
  on public.customer_visits (tenant_id, conversation_id) where replaced_at is null;

comment on table public.customer_visits is
  'Cuándo dijo un cliente que viene y a qué (20261216150000). Lo anota Claude en la misma lectura del chat; la lectura más nueva reemplaza a la anterior.';

-- ---------------------------------------------------------------------------
-- Lo que se mostró y lo que se hizo con eso
-- ---------------------------------------------------------------------------

create table if not exists public.agent_today_items (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  item_key text not null,
  kind text not null,
  audience text not null default 'shop',
  first_seen_at timestamptz not null default clock_timestamp(),
  gone_at timestamptz,
  outcome text,
  snapshot jsonb not null default '{}'::jsonb,
  primary key (tenant_id, day, item_key),
  constraint agent_today_items_key check (length(item_key) between 3 and 200),
  constraint agent_today_items_audience check (audience in ('shop', 'owner')),
  constraint agent_today_items_outcome check ((gone_at is null) = (outcome is null)
    and (outcome is null or outcome in ('done', 'moved', 'dismissed')))
);

create table if not exists public.agent_today_marks (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  item_key text not null,
  kind text not null,
  decision text not null,
  until timestamptz,
  note text,
  actor uuid,
  created_at timestamptz not null default clock_timestamp(),
  constraint agent_today_marks_key check (length(item_key) between 3 and 200),
  constraint agent_today_marks_decision check (decision in ('acted', 'done', 'later', 'dismissed', 'back')),
  constraint agent_today_marks_until check ((decision = 'later') = (until is not null)),
  constraint agent_today_marks_note check (note is null or length(note) <= 500)
);

create index if not exists agent_today_marks_last
  on public.agent_today_marks (tenant_id, item_key, created_at desc);

comment on table public.agent_today_items is
  'Lo que «Hoy» mostró cada día y en qué terminó (20261216150000): hecho, se movió solo o no correspondía. Da el avance del día y cuánto se demora cada cosa.';
comment on table public.agent_today_marks is
  'Lo que una persona hizo con cada cosa de «Hoy» (20261216150000): la tomó, la dejó para después o dijo que no corresponde. De aquí se aprende.';

alter table public.customer_visits enable row level security;
alter table public.agent_today_items enable row level security;
alter table public.agent_today_marks enable row level security;
revoke all on public.customer_visits from public, anon, authenticated;
revoke all on public.agent_today_items from public, anon, authenticated;
revoke all on public.agent_today_marks from public, anon, authenticated;
grant all on public.customer_visits to service_role;
grant all on public.agent_today_items to service_role;
grant all on public.agent_today_marks to service_role;

-- Las visitas que Claude leyó en una conversación. Manda la lectura más nueva:
-- trae todas las que siguen en pie, y lo que el cliente dijo antes queda
-- reemplazado. Nunca lanza por un dato malo: se lo salta.
create or replace function public.save_chat_review_visits(p_review_id uuid, p_visits jsonb)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_review public.chat_reviews%rowtype;
  v_customer uuid;
  v_item jsonb;
  v_from timestamptz;
  v_to timestamptz;
  v_said_at timestamptz;
  v_message uuid;
  v_saved integer := 0;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'chat-review requiere service role' using errcode = '42501';
  end if;
  select * into v_review from public.chat_reviews review
   where review.id = p_review_id and review.state = 'done'
     and review.finished_at > clock_timestamp() - interval '10 minutes'
   for update;
  if not found then
    return 0;
  end if;
  select binding.customer_id into v_customer
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  update public.customer_visits visit
     set replaced_at = clock_timestamp()
   where visit.tenant_id = v_review.tenant_id and visit.conversation_id = v_review.conversation_id
     and visit.replaced_at is null and visit.expected_to > clock_timestamp();

  for v_item in
    select value from jsonb_array_elements(
      case when jsonb_typeof(p_visits) = 'array' then p_visits else '[]'::jsonb end) limit 4
  loop
    v_from := public.chat_review_local_time_internal(v_item->>'desde');
    v_to := coalesce(public.chat_review_local_time_internal(v_item->>'hasta'), v_from);
    -- La prueba es un mensaje de esta conversación, de lo leído.
    select m.id, m.created_at into v_message, v_said_at
      from public.messages m
     where m.tenant_id = v_review.tenant_id and m.conversation_id = v_review.conversation_id
       and m.message_sequence <= v_review.to_sequence and m.id::text = v_item->>'mensaje';
    if v_from is null or v_message is null or coalesce(v_item->>'motivo', '') not in ('retirar', 'dejar', 'otro')
       or v_to < v_from or v_to >= v_from + interval '24 hours'
       or v_to < clock_timestamp() - interval '1 hour' or v_from > clock_timestamp() + interval '60 days' then
      continue;
    end if;
    insert into public.customer_visits (tenant_id, conversation_id, customer_id, job_id, purpose,
      expected_from, expected_to, said, message_id, said_at, review_id)
    values (v_review.tenant_id, v_review.conversation_id, v_customer,
      (select job.id from public.mechanic_jobs job
        where job.tenant_id = v_review.tenant_id and job.customer_id = v_customer and job.deleted_at is null
          and job.job_number = btrim(v_item->>'trabajo')),
      case v_item->>'motivo' when 'retirar' then 'pickup' when 'dejar' then 'dropoff' else 'other' end,
      v_from, v_to, left(nullif(btrim(v_item->>'cita'), ''), 300), v_message, v_said_at, v_review.id);
    v_saved := v_saved + 1;
  end loop;
  return v_saved;
end;
$function$;

-- ---------------------------------------------------------------------------
-- Reglas chicas
-- ---------------------------------------------------------------------------

-- Un mensaje que espera respuesta. «Muchas gracias», «ok» o un emoji cierran la
-- conversación: contestarlos no es trabajo de nadie.
create or replace function public.agent_today_is_question_internal(p_text text)
returns boolean
language sql
stable
set search_path = pg_catalog, public
as $function$
  select f.t ~ '[a-z0-9]'
     and f.t !~ '^\W*((muchas|muchisimas|mil|si|ya|bueno|gracias|ok|oka|okey|okay|vale|dale|perfecto|listo|genial+|buenisimo|excelente|super|igualmente|de nada|claro|buenas noches|saludos)\W*)+$'
    from (select public.mail_fold_internal(coalesce(p_text, '')) as t) f
$function$;

-- El nombre corto con que una cosa queda en la lista de lo hecho.
create or replace function public.agent_today_title_internal(p_kind text, p_data jsonb)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}', p_data#>>'{web,number}', p_kind), 160)
$function$;

-- Quién ve lo del dueño (pagar un pedido): la persona que el taller eligió;
-- sin elegir, lo ve todo el equipo.
create or replace function public.agent_today_owner_internal(p_tenant_id uuid)
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select case when btrim(s.value) ~ '^[0-9a-f-]{36}$' then btrim(s.value)::uuid end
    from public.company_settings s
   where s.tenant_id = p_tenant_id and s.key = 'agent_today_owner'
$function$;

-- El ritmo del taller, sacado de su historia: hasta qué hora casi no llega
-- nadie (menos de una de cada diez entregas) y a qué hora se retira más. Se
-- mide contra días del mismo tipo: el sábado es otro día. Sin historia
-- suficiente no dice nada.
create or replace function public.agent_today_rhythm_internal(p_tenant_id uuid, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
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

-- ---------------------------------------------------------------------------
-- Las fuentes
-- ---------------------------------------------------------------------------

-- Cada conversación con un cliente, por cualquier canal, y si espera que una
-- persona le conteste. Un aviso automático no contesta; lo que Claude respondió
-- fuera de horario sí, salvo que haya prometido que el equipo respondería.
create or replace function public.agent_today_chats_internal(p_tenant_id uuid, p_now timestamptz)
returns table (
  conversation_id uuid, channel text, customer_id uuid, contact_name text,
  last_at timestamptz, last_text text, last_from_customer boolean,
  answered_sequence bigint, asked_at timestamptz, asked_text text, waits_answer boolean, promised boolean)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select conv.id, conv.channel, wa.customer_id, coalesce(wa.contact_name, meta.contact_name, meta.username),
         last.created_at, last.content, coalesce(last.message_direction = 'inbound', false),
         coalesce(person.message_sequence, 0), asked.created_at, asked.content,
         asked.message_sequence is not null
           and (conv.resolved_at is null or conv.resolved_at < asked.created_at)
           and (coalesce(night.promised, false)
                or exists (select 1 from public.chat_review_actions action
                            where action.tenant_id = p_tenant_id and action.conversation_id = conv.id
                              and action.state = 'proposed' and action.created_at > p_now - interval '21 days')
                -- Claude ya leyó ese mensaje y no dejó nada pendiente: no hay
                -- qué contestar.
                or not (coalesce(night.answered, false)
                        or exists (select 1 from public.chat_reviews review
                                    where review.tenant_id = p_tenant_id and review.conversation_id = conv.id
                                      and review.state = 'done' and review.to_sequence >= asked.message_sequence))),
         coalesce(night.promised, false)
    from public.conversations conv
    left join lateral (
      select b.customer_id, b.contact_name, b.supplier_contact_id
        from public.whatsapp_conversation_bindings b
       where b.conversation_id = conv.id and b.tenant_id = p_tenant_id
       order by b.last_inbound_at desc nulls last
       limit 1) wa on true
    left join lateral (
      select b.contact_name, b.username
        from public.meta_conversation_bindings b
       where b.conversation_id = conv.id and b.tenant_id = p_tenant_id
       limit 1) meta on true
    join lateral (
      select m.created_at, m.content, m.message_direction
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and coalesce(m.type, 'text') <> 'system'
       order by m.message_sequence desc nulls last
       limit 1) last on true
    left join lateral (
      select m.message_sequence
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and m.message_direction = 'outbound'
         and coalesce(m.type, 'text') <> 'system' and not public.chat_after_hours_is_automatic_internal(m.metadata)
       order by m.message_sequence desc nulls last
       limit 1) person on true
    left join lateral (
      -- Lo último que preguntó desde que le contestó una persona. Un «gracias»
      -- después de la pregunta no la borra.
      select m.message_sequence, m.created_at, m.content
        from public.messages m
       where m.conversation_id = conv.id and m.tenant_id = p_tenant_id and m.message_direction = 'inbound'
         and m.message_sequence > coalesce(person.message_sequence, 0) and m.created_at > p_now - interval '6 days'
         and not public.chat_after_hours_is_tap_internal(m.metadata)
         and public.agent_today_is_question_internal(m.content)
       order by m.message_sequence desc nulls last
       limit 1) asked on true
    left join lateral (
      select bool_or(reply.state = 'sent' and reply.kind = 'persona') as promised,
             bool_or((reply.state = 'sent' and reply.kind is distinct from 'persona')
                     or reply.skip_reason = 'nada_que_responder') as answered
        from public.chat_after_hours_replies reply
       where reply.tenant_id = p_tenant_id and reply.conversation_id = conv.id and not reply.replay
         and reply.to_sequence >= asked.message_sequence) night on true
   where conv.tenant_id = p_tenant_id and conv.type = 'support' and conv.counterparty_type = 'customer'
     and conv.status in ('pending', 'active') and wa.supplier_contact_id is null
     and conv.last_message_at > p_now - interval '60 days'
$function$;

-- Los trabajos, los chats, lo que leyó Claude y quién viene. Cada trabajo sale
-- una sola vez, con la primera línea que le calza.
create or replace function public.agent_today_work_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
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
  ), asks as (
    -- Lo que Claude leyó en un chat y todavía nadie resolvió.
    select action.id, action.job_id, action.conversation_id, action.payload, action.quote, action.created_at,
           coalesce(jsonb_typeof(action.payload->'lineas') = 'array'
                    and jsonb_array_length(action.payload->'lineas') > 0, false) as has_lines,
           row_number() over (
             partition by coalesce(action.job_id, action.conversation_id, action.id)
             order by coalesce(jsonb_typeof(action.payload->'lineas') = 'array', false) desc, action.created_at desc) as n
      from public.chat_review_actions action
     where action.tenant_id = p_tenant_id and action.state = 'proposed'
       and action.created_at > p_now - interval '21 days'
  ), visits as materialized (
    select visit.*, (visit.expected_from at time zone zone.z)::date = (p_now at time zone zone.z)::date as today,
           jsonb_strip_nulls(jsonb_build_object('id', visit.id, 'from', visit.expected_from, 'to', visit.expected_to,
             'purpose', visit.purpose, 'said', visit.said, 'said_at', visit.said_at)) as item
      from public.customer_visits visit cross join zone
     where visit.tenant_id = p_tenant_id and visit.replaced_at is null
       and (visit.expected_to at time zone zone.z)::date >= (p_now at time zone zone.z)::date
       and visit.expected_from < p_now + interval '8 days'
  ), jobs as (
    select active.job_id, active.job_number, active.intake_kind, active.deadline,
           plans.plan->>'stage' as stage, plans.plan->>'status_code' as status_code,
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
           ask.id as ask_id, ask.payload as ask_payload, ask.quote as ask_quote,
           ask.created_at as ask_at, coalesce(ask.has_lines, false) as ask_has_lines,
           visit.id as visit_id, visit.expected_from as visit_from, coalesce(visit.today, false) as visit_today,
           visit.item as visit_item
      from active
      join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
      join plans on plans.job_id = active.job_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join lateral (
        select c.* from chats c where c.customer_id = job.customer_id order by c.last_at desc limit 1) chat on true
      left join asks ask on ask.job_id = active.job_id and ask.n = 1
      left join lateral (
        -- Quien viene a dejar otra bici no viene por este trabajo.
        select v.id, v.expected_from, v.today, v.item from visits v
         where v.job_id = active.job_id
            or (v.job_id is null and v.customer_id = job.customer_id and v.purpose <> 'dropoff')
         order by v.expected_from limit 1) visit on true
  ), picked as (
    select jobs.job_id, pick.kind, pick.grp, pick.rank, pick.sort_at
      from jobs
      cross join lateral (
        select v.kind, v.grp, v.rank, v.sort_at
          from (values
            -- Lo acordado en el chat con líneas que el trabajo no tiene.
            (1, 'job_lines', 'first', 10, jobs.ask_at, jobs.ask_has_lines),
            (2, 'job_reply', 'first', case when jobs.promised then 8 else 20 end, jobs.asked_at, jobs.waits_answer),
            (3, 'job_quote', 'first', 30, jobs.received_at,
                jobs.step in ('send_quote', 'resend_quote')
                or (jobs.step = 'prepare_quote' and jobs.ask_id is not null)),
            -- Terminada, y quedó de venir o se conversó hace poco.
            (4, 'job_pickup', 'pickup', case when jobs.visit_today then 5 when jobs.visit_id is null then 10 else 30 end,
                jobs.visit_from,
                jobs.stage = 'para_retirar'
                and (jobs.visit_id is not null or jobs.chat_at > p_now - interval '72 hours')),
            -- Primero la que vienen a buscar hoy, después la prometida, después
            -- la que ya está en curso.
            (5, 'job_workshop', 'workshop', case when jobs.visit_today then 2
                                                 when jobs.deadline < p_now + interval '1 day' then 5
                                                 when jobs.status_code = 'EN_CURSO' then 10 else 20 end,
                coalesce(case when jobs.visit_today then jobs.visit_from end, jobs.deadline, jobs.queued_at, jobs.received_at),
                jobs.stage = 'taller' and jobs.status_code not in ('EN_PAUSA', 'ESPERANDO_REPUESTOS')),
            (6, 'job_diagnose', 'workshop', 60, jobs.received_at,
                jobs.stage = 'recepcion' and coalesce(jobs.intake_kind, '') in ('bike', 'component')
                and jobs.quote_sent_at is null),
            (7, 'job_unclaimed', 'calm', 20, jobs.finished_at, jobs.stage = 'para_retirar'),
            (8, 'job_paused', 'calm', 30, jobs.status_updated_at,
                jobs.stage = 'taller' and jobs.status_updated_at < p_now - interval '5 days'),
            (9, 'job_no_answer', 'calm', 40, jobs.quote_sent_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at < p_now - interval '4 days'
                and coalesce(jobs.chat_at, jobs.quote_sent_at) < p_now - interval '3 days'),
            (10, 'job_open_quote', 'calm', 50, jobs.received_at,
                jobs.stage in ('recepcion', 'con_cliente') and jobs.quote_sent_at is null
                and jobs.received_at < p_now - interval '10 days')
          ) v(place, kind, grp, rank, sort_at, applies)
         where v.applies
         order by v.place
         limit 1) pick
  )
  select case picked.kind
           -- Desde que contestó una persona: más mensajes del cliente son la
           -- misma cosa por hacer.
           when 'job_reply' then 'job:' || jobs.job_id || ':reply:' || jobs.answered_sequence
           when 'job_lines' then 'ask:' || jobs.ask_id
           else 'job:' || jobs.job_id || ':' || picked.kind end,
         picked.kind, picked.grp, 'shop', picked.rank::numeric, picked.sort_at,
         -- Una marca vale hasta que haya algo nuevo: otro mensaje, otro estado.
         case picked.kind when 'job_reply' then jobs.asked_at when 'job_lines' then null else jobs.status_updated_at end,
         jsonb_strip_nulls(jsonb_build_object(
           'job', jsonb_build_object('id', jobs.job_id, 'number', jobs.job_number, 'bike', jobs.bike,
             'stage', jobs.stage, 'status', jobs.status_code, 'step', jobs.step, 'total', jobs.total,
             'balance', jobs.balance, 'deadline', jobs.deadline, 'since', case picked.kind
               when 'job_pickup' then jobs.finished_at when 'job_unclaimed' then coalesce(jobs.finished_at, jobs.status_updated_at)
               when 'job_paused' then jobs.status_updated_at when 'job_no_answer' then jobs.quote_sent_at
               when 'job_workshop' then coalesce(jobs.queued_at, jobs.status_updated_at) else jobs.received_at end),
           'customer', case when jobs.customer_id is not null
             then jsonb_build_object('id', jobs.customer_id, 'name', jobs.customer_name) end,
           'conversation_id', jobs.conversation_id,
           'visit', jobs.visit_item,
           'chat', case
             when picked.kind = 'job_reply' then jsonb_build_object('text', left(jobs.asked_text, 240), 'at', jobs.asked_at,
               'from_customer', true, 'channel', jobs.channel, 'promised', nullif(jobs.promised, false))
             when jobs.chat_at > p_now - interval '10 days' then jsonb_build_object('text', left(jobs.last_text, 240),
               'at', jobs.chat_at, 'from_customer', jobs.last_from_customer, 'channel', jobs.channel) end,
           'ask', case when jobs.ask_id is not null then jsonb_build_object(
             'id', jobs.ask_id, 'title', jobs.ask_payload->>'tarea_titulo', 'detail', jobs.ask_payload->>'tarea_detalle',
             'type', jobs.ask_payload->>'tarea_tipo', 'due', jobs.ask_payload->>'tarea_vence',
             'lines', case when jobs.ask_has_lines then jobs.ask_payload->'lineas' end,
             'quote', left(jobs.ask_quote, 240), 'at', jobs.ask_at) end))
    from picked join jobs using (job_id)

  union all
  -- Quien escribió sin tener un trabajo activo.
  select 'chat:' || c.conversation_id || ':' || c.answered_sequence, 'chat_reply', 'first', 'shop',
         case when c.promised then 8 else 25 end::numeric, c.asked_at, c.asked_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', c.customer_id,
             'name', coalesce((select customer.name from public.customers customer
                                where customer.id = c.customer_id and customer.tenant_id = p_tenant_id), c.contact_name)),
           'conversation_id', c.conversation_id,
           'chat', jsonb_build_object('text', left(c.asked_text, 240), 'at', c.asked_at, 'from_customer', true,
             'channel', c.channel, 'promised', nullif(c.promised, false))))
    from chats c
   where c.waits_answer
     and not exists (select 1 from jobs where jobs.conversation_id = c.conversation_id)
     and not exists (select 1 from asks where asks.conversation_id = c.conversation_id)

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
     -- Ya vino: su trabajo se abrió o se entregó después de que lo dijo.
     and not exists (
       select 1 from public.mechanic_jobs job
        where job.tenant_id = p_tenant_id and job.customer_id = v.customer_id and job.deleted_at is null
          and greatest(job.created_at, job.delivered_at) > v.said_at)

  union all
  -- Lo que Claude leyó y no cuelga de un trabajo activo.
  select 'ask:' || asks.id, 'ask', 'calm', 'shop', 10::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asks.conversation_id,
           'job', (select jsonb_build_object('id', job.id, 'number', job.job_number,
                     'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''))
                     from public.mechanic_jobs job
                     left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
                    where job.id = asks.job_id and job.tenant_id = p_tenant_id),
           'customer', (select jsonb_build_object('id', c.customer_id, 'name', coalesce(customer.name, c.contact_name))
                          from chats c
                          left join public.customers customer on customer.id = c.customer_id and customer.tenant_id = p_tenant_id
                         where c.conversation_id = asks.conversation_id limit 1),
           'ask', jsonb_build_object('id', asks.id, 'title', asks.payload->>'tarea_titulo',
             'detail', asks.payload->>'tarea_detalle', 'type', asks.payload->>'tarea_tipo',
             'due', asks.payload->>'tarea_vence', 'quote', left(asks.quote, 240), 'at', asks.created_at)))
    from asks
   where asks.n = 1 and not exists (select 1 from jobs where jobs.job_id = asks.job_id)
$function$;

-- Lo que se vendió por la web y lo que se compró: preparar, retirar, confirmar,
-- ingresar, pagar y lo que viene.
create or replace function public.agent_today_orders_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with orders as materialized (
    select o.value as o, case when o.value->>'state' = 'arrived' then 'enter' else 'coming' end as word
      from jsonb_array_elements(public.supplier_orders_in_transit_internal(p_tenant_id)->'orders') o
     where coalesce(o.value->>'stale', 'false') <> 'true'
  )
  -- Cajas que ya están en el local sin ingresar, y las que vienen.
  select 'order:' || (orders.o->>'id') || ':' || orders.word, 'order_' || orders.word,
         case when orders.word = 'coming' then 'coming'
              when (orders.o->>'delivered_at')::timestamptz > p_now - interval '3 days' then 'first' else 'calm' end,
         'shop', case orders.word when 'enter' then 35 else 10 end::numeric,
         coalesce((orders.o->>'delivered_at')::timestamptz, (orders.o->>'shipped_at')::timestamptz, (orders.o->>'ordered_at')::timestamptz),
         null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object('order', jsonb_build_object(
           'id', orders.o->>'id', 'supplier', orders.o->>'supplier_name', 'ref', orders.o->>'ref', 'state', orders.o->>'state',
           'ordered_at', orders.o->>'ordered_at', 'shipped_at', orders.o->>'shipped_at', 'arrived_at', orders.o->>'delivered_at',
           'total', (orders.o->>'total')::numeric, 'carrier', orders.o#>>'{freight,carrier}',
           'due', (orders.o#>>'{freight,due}')::numeric, 'lines', jsonb_array_length(orders.o->'lines'),
           'purchase_id', orders.o#>>'{purchases,0,id}')))
    from orders

  union all
  -- Del dueño: el proveedor pidió en el chat el total exacto de este pedido y
  -- desde entonces nadie le mandó el comprobante. Sólo con esa prueba: decir
  -- «transferir» por un pedido ya pagado sería pagarlo dos veces.
  select 'order:' || (orders.o->>'id') || ':pay', 'order_pay', 'first', 'owner', 1::numeric, asked.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'conversation_id', asked.conversation_id,
           'chat', jsonb_build_object('text', left(asked.content, 240), 'at', asked.created_at, 'from_customer', true, 'channel', 'whatsapp'),
           'order', jsonb_build_object(
             'id', orders.o->>'id', 'supplier', orders.o->>'supplier_name', 'ref', orders.o->>'ref', 'state', orders.o->>'state',
             'ordered_at', orders.o->>'ordered_at', 'total', (orders.o->>'total')::numeric)))
    from orders
    join lateral (
      select m.conversation_id, m.message_sequence, m.created_at, m.content
        from public.supplier_contacts contact
        join public.whatsapp_conversation_bindings b on b.supplier_contact_id = contact.id and b.tenant_id = p_tenant_id
        join public.messages m on m.conversation_id = b.conversation_id and m.tenant_id = p_tenant_id
       where contact.tenant_id = p_tenant_id and contact.supplier_id = (orders.o->>'supplier_id')::uuid
         and m.message_direction = 'inbound' and m.created_at > (orders.o->>'ordered_at')::timestamptz
         and regexp_replace(coalesce(m.content, ''), '(?<=\d)\.(?=\d{3})', '', 'g')
               ~ ('(^|\D)' || (orders.o->>'total')::numeric::bigint || '(\D|$)')
       order by m.message_sequence desc
       limit 1) asked on true
   where (orders.o->>'total')::numeric > 0 and orders.o->>'registered_at' is null
     and (orders.o->>'ordered_at')::timestamptz > p_now - interval '30 days'
     and not exists (
       select 1 from public.messages proof
        where proof.conversation_id = asked.conversation_id and proof.tenant_id = p_tenant_id
          and proof.message_direction = 'outbound' and proof.type in ('image', 'file')
          and proof.message_sequence > asked.message_sequence)

  union all
  -- Un pedido pagado en la web: prepararlo o entregarlo.
  select 'web:' || web.id || ':' || web.word, 'web_' || web.word,
         case web.word when 'pickup' then 'pickup' else 'first' end, 'shop', 12::numeric,
         coalesce(web.ready_for_pickup_at, web.paid_at, web.created_at), web.updated_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', web.customer_id, 'name', web.customer_name),
           'web', jsonb_build_object('id', web.id, 'number', web.order_number, 'delivery', web.delivery_type,
             'city', web.shipping_city, 'total', web.total, 'paid_at', web.paid_at, 'ready_at', web.ready_for_pickup_at,
             'lines', (select count(*) from public.online_order_items item where item.order_id = web.id))))
    from (select o.*, case when o.status = 'ready_for_pickup' then 'pickup' else 'prepare' end as word
            from public.online_orders o
           where o.tenant_id = p_tenant_id and not coalesce(o.is_test, false) and o.payment_status = 'paid'
             and o.status in ('pending', 'confirmed', 'processing', 'ready_for_pickup') and o.cancelled_at is null
             and o.created_at > p_now - interval '90 days') web

  union all
  -- Alguien pidió en la web el precio de algo a pedido.
  select 'quote:' || quote.id, 'web_quote', case when quote.requested_at > p_now - interval '5 days' then 'first' else 'calm' end,
         'shop', 14::numeric, quote.requested_at, quote.updated_at,
         jsonb_strip_nulls(jsonb_build_object(
           'customer', jsonb_build_object('id', quote.customer_id, 'name', quote.customer_name),
           'conversation_id', quote.conversation_id,
           'web', jsonb_build_object('id', quote.id, 'number', quote.quote_number, 'paid_at', quote.requested_at,
             'lines', (select count(*) from public.customer_quote_lines line where line.quote_id = quote.id))))
    from public.customer_quotes quote
   where quote.tenant_id = p_tenant_id and quote.status = 'confirming'
     and quote.requested_at > p_now - interval '90 days'
$function$;

-- Las tareas de quien mira, y lo que sólo sabe quien atiende.
create or replace function public.agent_today_tasks_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with tasks as (
    select task.*, coalesce(task.due_date, task.created_at) as moment
      from public.smart_tasks task
     where task.tenant_id = p_tenant_id and task.status not in ('completed', 'cancelled')
       and public.smart_task_visible_to_internal_v1(task.visibility, task.created_by, task.assigned_to, p_actor)
  )
  -- Con fecha, o sin fecha y de este mes. Arriba sólo la que vence hoy o venció
  -- hace poco; una que lleva semanas vencida no es lo primero de la mañana.
  select 'task:' || task.id, 'task',
         case when task.due_date between p_now - interval '3 days' and p_now + interval '12 hours' then 'first' else 'calm' end,
         'shop', case lower(coalesce(task.priority, 'normal')) when 'urgent' then 5 when 'high' then 15 else 40 end::numeric,
         task.moment, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           'task', jsonb_build_object('id', task.id, 'title', task.title,
             'detail', left(nullif(btrim(coalesce(task.description, '')), ''), 240),
             'due', task.due_date, 'version', task.version, 'status', task.status,
             'mine', nullif(coalesce(task.assigned_to = p_actor, false), false)),
           'job', case when job.id is not null then jsonb_build_object('id', job.id, 'number', job.job_number) end))
    from tasks task
    left join public.mechanic_jobs job on job.id = task.linked_job_id and job.tenant_id = p_tenant_id and job.deleted_at is null
   where task.moment between p_now - interval '30 days' and p_now + interval '36 hours'

  union all
  select 'tasks:old:' || to_char(p_now, 'YYYY-MM'), 'tasks_old', 'calm', 'shop', 80::numeric, min(task.moment), null::timestamptz,
         jsonb_build_object('count', count(*), 'since', min(task.moment))
    from tasks task
   where task.moment < p_now - interval '30 days'
  having count(*) > 0

  union all
  -- Hasta tres preguntas por día.
  select 'questions:' || today.d, 'questions', 'calm', 'shop', 60::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', least(3 - (
           select count(*) from public.shop_manual_questions seen
            where seen.tenant_id = p_tenant_id and seen.asked_on = today.d
              and (seen.answered_at is not null or seen.dropped_at is not null)), count(*)))
    from public.shop_manual_questions question
   cross join (select public.tenant_business_date(p_tenant_id, p_now) as d) today
   where question.tenant_id = p_tenant_id and question.answered_at is null and question.dropped_at is null
   group by today.d
  having (select count(*) from public.shop_manual_questions seen
           where seen.tenant_id = p_tenant_id and seen.asked_on = today.d
             and (seen.answered_at is not null or seen.dropped_at is not null)) < 3
$function$;

-- Todo junto. Una fuente que falla no bota a las demás: queda una línea que
-- dice cuál falta.
create or replace function public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;
  return v_all;
end;
$function$;

-- ---------------------------------------------------------------------------
-- Para la app
-- ---------------------------------------------------------------------------

-- El día de quien lo mira. Lo que una persona dejó para después, terminó o dijo
-- que no corresponde no vuelve a salir hasta que haya algo nuevo. Lo que estaba
-- y ya no está, cuenta como hecho, salvo que sólo se haya movido.
create or replace function public.agent_today_v1()
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_day date;
  v_owner uuid;
  v_rows jsonb;
  v_result jsonb;
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  v_day := public.tenant_business_date(v_tenant, v_now);
  v_owner := public.agent_today_owner_internal(v_tenant);

  select coalesce(jsonb_agg(l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)), '[]'::jsonb)
    into v_rows
    from jsonb_array_elements(public.agent_today_list_internal(v_tenant, v_actor, v_now)) l(item)
    left join lateral (
      select m.decision, m.until from public.agent_today_marks m
       where m.tenant_id = v_tenant and m.item_key = l.item->>'item_key' and m.decision <> 'acted'
         and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
       order by m.created_at desc limit 1) mark on true
   where coalesce(mark.decision, '') not in ('done', 'dismissed');

  -- Lo que se vio hoy. Dos pantallas que leen a la vez no se esperan: la
  -- segunda sólo lee. Si una fuente falló, nada se da por hecho.
  if pg_try_advisory_xact_lock(hashtextextended('agent_today:' || v_tenant::text, 0)) then
    insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot)
    select v_tenant, v_day, n.item_key, n.kind, n.audience,
           jsonb_strip_nulls(jsonb_build_object('group', n.grp, 'title', public.agent_today_title_internal(n.kind, n.data),
             'job_id', n.data#>>'{job,id}', 'job_number', n.data#>>'{job,number}',
             'asked_at', case when n.kind in ('chat_reply', 'job_reply') then n.data#>>'{chat,at}' end))
      from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, data jsonb)
     where n.grp <> 'coming' and n.kind <> 'source_down'
       and not exists (select 1 from public.agent_today_items i
                        where i.tenant_id = v_tenant and i.day = v_day and i.item_key = n.item_key and i.gone_at is null)
    on conflict (tenant_id, day, item_key) do update set gone_at = null, outcome = null;

    if not exists (select 1 from jsonb_to_recordset(v_rows) n(kind text) where n.kind = 'source_down') then
      update public.agent_today_items i
         set gone_at = v_now,
             outcome = case
               when exists (select 1 from public.agent_today_marks m
                             where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision = 'dismissed'
                               and m.created_at >= i.first_seen_at) then 'dismissed'
               -- Dejó de ser de hoy sin que nadie lo hiciera.
               when i.kind = 'visit' then 'moved'
               when (i.snapshot->>'asked_at')::timestamptz < v_now - interval '6 days' then 'moved'
               when i.kind in ('job_pickup', 'job_workshop', 'job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')
                    and exists (select 1 from jsonb_to_recordset(v_rows) n(kind text, data jsonb)
                                 where n.data#>>'{job,id}' = i.snapshot->>'job_id'
                                   and n.kind in ('job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')) then 'moved'
               else 'done' end
       where i.tenant_id = v_tenant and i.day = v_day and i.gone_at is null
         and not exists (select 1 from jsonb_to_recordset(v_rows) n(item_key text) where n.item_key = i.item_key)
         -- Una tarea depende de quién mira: no se da por hecha porque otra
         -- persona no la vea.
         and (i.kind not in ('task', 'tasks_old')
              or exists (select 1 from public.agent_today_marks m
                          where m.tenant_id = v_tenant and m.item_key = i.item_key and m.decision in ('done', 'dismissed'))
              or (i.kind = 'task' and not exists (
                    select 1 from public.smart_tasks t
                     where t.tenant_id = v_tenant and 'task:' || t.id = i.item_key and t.status not in ('completed', 'cancelled'))));
    end if;
  end if;

  select jsonb_build_object(
    'day', v_day,
    'now', v_now,
    'is_owner', v_owner is not null and v_owner = v_actor,
    'hours', (select jsonb_build_object('opens_at', p.opens_at, 'closes_at', p.closes_at)
                from public.workshop_open_periods_internal(v_tenant, v_day, v_day) p order by p.opens_at limit 1),
    'rhythm', public.agent_today_rhythm_internal(v_tenant, v_now),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('key', n.item_key, 'kind', n.kind, 'group', n.grp, 'audience', n.audience)
                       || n.data order by
               case n.grp when 'first' then 1 when 'pickup' then 2 when 'workshop' then 3 when 'calm' then 4 else 5 end,
               n.rank, n.sort_at nulls last, (n.data#>>'{chat,at}')::timestamptz desc nulls last, n.item_key)
        from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, rank numeric,
                                          sort_at timestamptz, data jsonb, later_until timestamptz)
       where (n.later_until is null or n.later_until <= v_now)
         and (n.audience = 'shop' or v_owner is null or v_owner = v_actor)), '[]'::jsonb),
    'later', (select count(*) from jsonb_to_recordset(v_rows) n(audience text, later_until timestamptz)
               where n.later_until > v_now and n.audience = 'shop'),
    'done', coalesce((
      select jsonb_agg(d.item order by d.gone_at desc)
        from (select jsonb_strip_nulls(jsonb_build_object('key', i.item_key, 'kind', i.kind, 'title', i.snapshot->>'title',
                       'group', i.snapshot->>'group', 'job_id', i.snapshot->>'job_id',
                       'job_number', i.snapshot->>'job_number', 'at', i.gone_at)) as item, i.gone_at
                from public.agent_today_items i
               where i.tenant_id = v_tenant and i.day = v_day and i.outcome = 'done' and i.audience = 'shop'
               order by i.gone_at desc limit 40) d), '[]'::jsonb),
    'claude', coalesce((
      select jsonb_agg(c.item order by c.at desc) from (
        -- Lo que el ERP y Claude hicieron solos desde que cerró el taller ayer.
        select jsonb_strip_nulls(jsonb_build_object('what', 'notice', 'kind', notice.kind, 'at', notice.sent_at,
                 'customer', customer.name, 'job_number', job.job_number, 'job_id', job.id)) as item, notice.sent_at as at
          from public.workshop_customer_notices notice
          join public.mechanic_jobs job on job.id = notice.job_id and job.tenant_id = notice.tenant_id
          left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
         where notice.tenant_id = v_tenant and notice.state = 'sent' and notice.requested_by is null
           and notice.sent_at > v_now - interval '24 hours'
        union all
        select jsonb_strip_nulls(jsonb_build_object('what', 'reply', 'kind', reply.kind, 'at', reply.sent_at,
                 'text', left(reply.reply_text, 240), 'conversation_id', reply.conversation_id,
                 'customer', coalesce((select customer.name from public.whatsapp_conversation_bindings b
                                         join public.customers customer on customer.id = b.customer_id and customer.tenant_id = v_tenant
                                        where b.conversation_id = reply.conversation_id and b.tenant_id = v_tenant limit 1),
                                      (select coalesce(b.contact_name, b.username) from public.meta_conversation_bindings b
                                        where b.conversation_id = reply.conversation_id and b.tenant_id = v_tenant limit 1)))), reply.sent_at
          from public.chat_after_hours_replies reply
         where reply.tenant_id = v_tenant and reply.state = 'sent' and not reply.replay
           and reply.sent_at > v_now - interval '24 hours'
        union all
        select jsonb_strip_nulls(jsonb_build_object('what', 'chat', 'kind', action.kind, 'at', action.applied_at,
                 'title', action.payload->>'tarea_titulo', 'action_id', action.id,
                 'conversation_id', action.conversation_id)), action.applied_at
          from public.chat_review_actions action
         where action.tenant_id = v_tenant and action.state = 'applied' and action.applied_auto
           and action.applied_at > v_now - interval '24 hours'
         limit 40) c), '[]'::jsonb))
    into v_result;
  return v_result;
end;
$function$;

-- Lo que hizo una persona con algo de la lista. «Tomada» no la saca: sale sola
-- cuando el trabajo, el chat o el pedido cambian.
create or replace function public.agent_today_mark_v1(
  p_key text, p_kind text, p_decision text, p_until timestamptz default null, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_today date;
  v_until timestamptz := p_until;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  if p_key is null or p_kind is null or p_decision is null
     or p_decision not in ('acted', 'done', 'later', 'dismissed', 'back') then
    raise exception 'agent_today_bad_mark' using errcode = '22023';
  end if;
  if p_decision = 'later' then
    -- Sin hora: hasta que abra el próximo día.
    v_today := public.tenant_business_date(v_tenant);
    v_until := coalesce(p_until,
      (select min(p.opens_at) from public.workshop_open_periods_internal(v_tenant, v_today + 1, v_today + 14) p),
      clock_timestamp() + interval '1 day');
  else
    v_until := null;
  end if;
  insert into public.agent_today_marks (tenant_id, item_key, kind, decision, until, note, actor)
  values (v_tenant, p_key, p_kind, p_decision, v_until, nullif(btrim(p_note), ''), auth.uid());
  return jsonb_strip_nulls(jsonb_build_object('key', p_key, 'decision', p_decision, 'until', v_until));
end;
$function$;

revoke all on function public.save_chat_review_visits(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_is_question_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_title_internal(text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_owner_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_rhythm_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_chats_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_work_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_orders_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_tasks_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_list_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_v1() from public, anon, authenticated, service_role;
revoke all on function public.agent_today_mark_v1(text, text, text, timestamptz, text) from public, anon, authenticated, service_role;
grant execute on function public.save_chat_review_visits(uuid, jsonb) to service_role;
grant execute on function public.agent_today_v1() to authenticated;
grant execute on function public.agent_today_mark_v1(text, text, text, timestamptz, text) to authenticated;

commit;
