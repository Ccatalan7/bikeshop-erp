-- Un chat se contesta desde «Hoy».
--
-- «Responder» sacaba a la persona de la lista y la dejaba en el chat, sin el trabajo a la vista. Ahora la fila abre su
-- ficha: los últimos mensajes, en qué va la bici y un campo para escribir. Lo manda la persona, por el mismo camino del
-- chat; aquí nada sale solo.
--
--   - `chat_reply_sheet_v1`: lo que se necesita para contestar, en una lectura: los mensajes desde lo último que dijo una
--     persona (y los de antes que le dan sentido), a qué número y hasta cuándo se puede escribir sin plantilla.
--   - `chat_reply_propose_v1`: Claude deja escrita una respuesta con lo que el ERP sabe de ese cliente —sus trabajos con
--     sus líneas y su plazo, el horario, el catálogo—. La persona la lee, la cambia y la manda. Pedirla dos veces por
--     los mismos mensajes devuelve la misma.
--
-- La propuesta usa la función y la tabla de las respuestas fuera de horario (`chat_after_hours_replies`), con
-- `for_team`: es un ensayo (`replay`), así que ninguna regla de lo que Claude contesta solo la cuenta ni la manda. Antes
-- de mostrarla, la base mira que cada precio y cada hora estén en lo que Claude recibió y que no nombre a un proveedor.
--
-- Interruptor: `company_settings.chat_reply_proposal_mode`, `on` u `off`. Sin fila está apagada: la ficha funciona igual,
-- con el campo vacío. Contrato: docs/architecture/hoy-cada-fila.md. Prueba: supabase/tests/a_chat_is_answered_from_today.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231128000_a_chat_is_answered_from_today.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. Una propuesta para el equipo -----------------------------------------------------------------------------

alter table public.chat_after_hours_replies
  add column for_team boolean not null default false,
  add column asked_by uuid references auth.users(id) on delete set null;

alter table public.chat_after_hours_replies
  add constraint chat_after_hours_replies_for_team_never_leaves
  check (not for_team or (replay and mode = 'shadow' and state not in ('sending', 'sent')));

comment on column public.chat_after_hours_replies.for_team is
  'La escribió Claude para que una persona la lea, la cambie y la mande desde «Hoy». Nunca sale sola.';

create index chat_after_hours_replies_for_team on public.chat_after_hours_replies (conversation_id, created_at desc) where for_team;

create function public.chat_reply_proposal_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(setting.value)) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'chat_reply_proposal_mode'), 'off') = 'on'
$$;

-- Lo que escribió desde lo último que le dijo una persona. Lo que Claude contestó de noche no lo cierra: por eso sigue
-- en «Hoy».
create function public.chat_reply_waiting_internal(p_tenant_id uuid, p_conversation_id uuid, p_at timestamptz)
returns table (first_at timestamptz, last_at timestamptz, last_id uuid, from_sequence bigint, to_sequence bigint, messages integer)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with person as (
    select coalesce(max(answer.message_sequence), 0) as sequence
      from public.messages answer
     where answer.tenant_id = p_tenant_id and answer.conversation_id = p_conversation_id
       and answer.message_direction = 'outbound' and answer.created_at <= p_at
       and public.chat_message_class_internal(answer.metadata) in ('chat', 'elsewhere')
       and not public.agent_today_message_failed_internal(answer.external_status, answer.metadata)
  )
  select min(message.created_at), max(message.created_at), (array_agg(message.id order by message.message_sequence desc))[1],
         min(message.message_sequence) - 1, max(message.message_sequence), count(*)::integer
    from person
    join public.messages message
      on message.tenant_id = p_tenant_id and message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound' and message.message_sequence > person.sequence
     and message.created_at > p_at - interval '6 days' and message.created_at <= p_at
     and not public.chat_after_hours_is_tap_internal(message.metadata)
  having count(*) > 0
$$;

-- Los trabajos de quien escribe, como los lee Claude en los chats: los que siguen en el taller y el último entregado,
-- por si pregunta por ése. Sin la bitácora de estados ni los avisos, que ya están en la conversación. En un ensayo hacia
-- atrás, el estado es el de ese momento.
create function public.chat_reply_jobs_internal(p_reply public.chat_after_hours_replies)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with linked as (
    select link.context_type, link.context_id from public.conversation_contexts link
     where link.tenant_id = p_reply.tenant_id and link.conversation_id = p_reply.conversation_id
  ), who as (
    -- Sólo si el chat es de un único cliente: por el número, o por su vínculo.
    select min(found.customer_id::text)::uuid as customer_id
      from (select binding.customer_id from public.whatsapp_conversation_bindings binding
             where binding.tenant_id = p_reply.tenant_id and binding.conversation_id = p_reply.conversation_id
            union select linked.context_id from linked where linked.context_type = 'customer') found
     where found.customer_id is not null
    having count(distinct found.customer_id) = 1
  ), jobs as (
    select job, status.name as status_name, job.delivered_at is null or job.delivered_at > p_reply.as_of as is_open
      from public.mechanic_jobs job
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
     where job.tenant_id = p_reply.tenant_id and job.deleted_at is null and job.created_at <= p_reply.as_of
       and (job.customer_id = (select who.customer_id from who)
            or job.id in (select linked.context_id from linked where linked.context_type = 'job'))
       and (job.delivered_at is null or job.delivered_at > p_reply.as_of - interval '45 days')
  ), chosen as (
    select jobs.*, row_number() over (partition by jobs.is_open order by (jobs.job).updated_at desc) as turn from jobs
  )
  select jsonb_agg((public.chat_review_job_card_internal(chosen.job) - 'estados' - 'avisos')
           || jsonb_strip_nulls(jsonb_build_object(
                'estado', case when p_reply.as_of < now() - interval '15 minutes' then coalesce(
                    (select step.to_status from public.mechanic_job_status_transitions step
                      where step.tenant_id = p_reply.tenant_id and step.job_id = (chosen.job).id and step.occurred_at <= p_reply.as_of
                      order by step.occurred_at desc limit 1), (chosen.job).status) else (chosen.job).status end,
                'estado_en_el_taller', case when p_reply.as_of >= now() - interval '15 minutes' then chosen.status_name end))
           order by chosen.is_open desc, (chosen.job).updated_at desc)
    from chosen
   where chosen.turn <= case when chosen.is_open then 3 else 1 end
$$;

-- Un precio o una hora que Claude no recibió no se propone: la persona confía en la cifra que ve. Un total de dos líneas
-- («los dos frenos, $16.000») sí se puede decir aunque nadie lo haya sumado.
create function public.chat_reply_check_internal(p_reply public.chat_after_hours_replies, p_text text)
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_problem text := public.chat_after_hours_check_internal(p_reply, p_text);
  v_known text;
  v_totals numeric[];
  v_amount numeric;
  v_hour text;
begin
  -- Aquél mira en orden: proveedor, enlaces, precios, horas y estado de la bici. Los dos primeros valen igual.
  if v_problem in ('nombra_proveedor', 'enlace_no_permitido') then return v_problem; end if;

  v_known := public.chat_after_hours_context_internal(p_reply.id)::text || coalesce((p_reply.facts->'catalogo')::text, '');
  select coalesce(array_agg((line.value->>'total')::numeric), '{}') into v_totals
    from jsonb_array_elements(coalesce(public.chat_reply_jobs_internal(p_reply), '[]'::jsonb)) job
   cross join lateral jsonb_array_elements(coalesce(job.value->'lineas', '[]'::jsonb)) line
   where jsonb_typeof(line.value->'total') = 'number';

  for v_amount in
    select replace(match[1], '.', '')::numeric from regexp_matches(p_text, '\$\s?([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)', 'g') match
  loop
    if v_known !~ ('(^|[^0-9.])' || v_amount::bigint || '(\.0+)?([^0-9.]|$)')
       -- Escrito con puntos, como en un mensaje.
       and strpos(v_known, '$' || replace(to_char(v_amount, 'FM999G999G999'), ',', '.')) = 0
       and not exists (select 1 from unnest(v_totals) with ordinality one(amount, n)
                         join unnest(v_totals) with ordinality other(amount, n) on one.n < other.n
                        where one.amount + other.amount = v_amount) then
      return 'precio_no_verificado';
    end if;
  end loop;

  for v_hour in
    select lpad(match[1], 2, '0') || ':' || match[2] from regexp_matches(p_text, '\m([0-9]{1,2}):([0-5][0-9])\M', 'g') match
  loop
    if not (v_hour = any (public.chat_after_hours_allowed_times_internal(p_reply.id))) and strpos(v_known, v_hour) = 0 then
      return 'hora_no_verificada';
    end if;
  end loop;
  return null;
end;
$$;

-- Lo que Claude recibe para escribirla: lo de siempre, y además los trabajos enteros.
select pg_temp.patch_function('public.chat_after_hours_context_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  ));$old$,
$new$    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  )) || case when v_reply.for_team then jsonb_strip_nulls(jsonb_build_object(
    'para', 'equipo',
    'quien_responde', public.erp_actor_display_name(v_reply.asked_by, v_reply.tenant_id),
    'trabajos', public.chat_reply_jobs_internal(v_reply))) else '{}'::jsonb end;$new$)));

-- Y cómo se cierra: queda escrita para la persona, o no hay nada que proponerle. No pasa por lo que decide un envío.
select pg_temp.patch_function('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$  -- Con el taller abierto no se avisa que alguien va a responder: eso no contesta nada.
  if v_kind = 'persona' and (v_reply.while_open or not v_answer) then$old$,
$new$  if v_reply.for_team then
    v_problem := case
      when v_kind = 'no_responder' then 'nada_que_responder'
      when not v_answer or v_text = '' then 'para_el_equipo'
      when char_length(v_text) not between 2 and 900 then 'respuesta_invalida'
      else public.chat_reply_check_internal(v_reply, v_text) end;
    update public.chat_after_hours_replies reply set
      state = case when v_problem is null then 'drafted' else 'skipped' end, skip_reason = v_problem, kind = v_kind,
      reason = v_reason, reply_text = nullif(left(v_text, 1000), ''), finished_at = p_now
     where reply.id = p_reply_id;
    return jsonb_strip_nulls(jsonb_build_object('state', case when v_problem is null then 'drafted' else 'skipped' end, 'skip_reason', v_problem));
  end if;

  -- Con el taller abierto no se avisa que alguien va a responder: eso no contesta nada.
  if v_kind = 'persona' and (v_reply.while_open or not v_answer) then$new$)));

-- Los exámenes de modelos repiten respuestas de verdad y cuentan lo que cuestan: éstas llevan otra instrucción.
select pg_temp.patch_function('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$                and reply.kind is not null and reply.facts ? 'bicicletas'$old$,
$new$                and reply.kind is not null and reply.facts ? 'bicicletas' and not reply.for_team$new$)));
select pg_temp.patch_function('public.claude_exam_spent_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$old$and reply.created_at >= p_since and reply.replay), 0);$old$,
$new$and reply.created_at >= p_since and reply.replay and not reply.for_team), 0);$new$)));

-- 2. Lo que ve la persona --------------------------------------------------------------------------------------

-- `writing`, `ready` o `none`. Con los productos que Claude miró, y cuántos quedan ahora: primero los que nombra.
create function public.chat_reply_proposal_json_internal(p_reply public.chat_after_hours_replies)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'state', case when p_reply.state = 'dispatched' and p_reply.lease_until > now() then 'writing'
                  when p_reply.state = 'drafted' then 'ready' else 'none' end,
    'text', case when p_reply.state = 'drafted' then p_reply.reply_text end,
    'products', case when p_reply.state in ('drafted', 'skipped') and p_reply.skip_reason is distinct from 'nada_que_responder' then (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', shown.name, 'price', shown.price, 'left', shown.quantity)) order by shown.mentioned desc, shown.n)
        from (select found.*, coalesce(strpos(p_reply.reply_text, '$' || replace(to_char(found.price, 'FM999G999G999'), ',', '.')) > 0, false) as mentioned
                from (select distinct on (seen.value->>'sku') seen.n, seen.value->>'nombre' as name, (seen.value->>'precio')::numeric::bigint as price,
                             case when not coalesce(product.is_service, false) and coalesce(product.track_stock, true)
                                  then greatest(coalesce(product.inventory_qty, 0), 0)::integer end as quantity
                        from jsonb_array_elements(case when jsonb_typeof(p_reply.facts->'catalogo') = 'array' then p_reply.facts->'catalogo' else '[]'::jsonb end)
                               with ordinality seen(value, n)
                        join public.products product on product.tenant_id = p_reply.tenant_id and product.sku = seen.value->>'sku' and product.is_active
                       order by seen.value->>'sku', seen.n) found
               order by 5 desc, 1
               limit 3) shown) end))
$$;

create function public.chat_reply_sheet_v1(p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_chat public.conversations%rowtype;
  v_staff uuid[];
  v_phone text;
  v_name text;
  v_until timestamptz;
  v_inbound timestamptz;
  v_wait record;
  v_messages jsonb;
  v_reply public.chat_after_hours_replies%rowtype;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'chat_reply_forbidden';
  end if;
  select chat.* into v_chat from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = v_tenant;
  if not found or not public.messaging_can_read_conversation_messages(v_chat.id) then
    raise exception using errcode = 'P0002', message = 'chat_reply_not_found';
  end if;

  -- El chat de «Mi cuenta» no dice de quién es cada mensaje: lo dice quién lo escribió.
  select coalesce(array_agg(profile.user_id), '{}') into v_staff from public.user_profiles profile where profile.tenant_id = v_tenant;
  select waiting.* into v_wait from public.chat_reply_waiting_internal(v_tenant, v_chat.id, now()) waiting;

  select jsonb_agg(shown.item order by shown.message_sequence) into v_messages
    from (select message.message_sequence, jsonb_strip_nulls(jsonb_build_object(
                   'id', message.id, 'conversation_id', message.conversation_id, 'sender_id', message.sender_id,
                   'content', left(message.content, 4000), 'type', message.type, 'created_at', message.created_at,
                   'message_sequence', message.message_sequence, 'external_status', message.external_status,
                   -- Lo que hace falta para mostrar su foto o su audio; lo demás es del canal.
                   'metadata', (select jsonb_object_agg(detail.key, detail.value) from jsonb_each(message.metadata) detail
                                 where detail.key in ('storage_path', 'storage_bucket', 'attachment_id', 'attachment_access', 'filename', 'extension',
                                                      'content_type', 'size_bytes', 'whatsapp_media_id', 'media_id', 'playback_storage_path',
                                                      'transcript', 'message_type')),
                   'from_customer', side.is_customer,
                   'by', case when not side.is_customer and side.class <> 'automatic' then public.erp_actor_display_name(message.sender_id, v_tenant) end,
                   'automatic', case when not side.is_customer and side.class = 'automatic' then true end,
                   'sticker', case when message.metadata #>> '{raw_payload,message,type}' = 'sticker' then true end)) as item
            from public.messages message
           cross join lateral (
             select coalesce(message.message_direction = 'inbound', not (message.sender_id = any (v_staff)), false) as is_customer,
                    case when v_chat.channel = 'website_portal' then 'chat' else public.chat_message_class_internal(message.metadata) end as class) side
           where message.tenant_id = v_tenant and message.conversation_id = v_chat.id and coalesce(message.type, 'text') <> 'system'
           order by message.message_sequence desc nulls last
           -- Lo que espera respuesta, y tres de antes para saber de qué se hablaba.
           limit least(greatest(coalesce(v_wait.messages, 0) + 3, 6), 16)) shown;

  if v_chat.channel = 'whatsapp' then
    select binding.external_wa_id, binding.contact_name into v_phone, v_name
      from public.whatsapp_conversation_bindings binding
     where binding.tenant_id = v_tenant and binding.conversation_id = v_chat.id
     order by binding.last_inbound_at desc nulls last, binding.created_at limit 1;
    select max(message.created_at) into v_inbound from public.messages message
     where message.tenant_id = v_tenant and message.conversation_id = v_chat.id and message.message_direction = 'inbound';
    v_until := v_inbound + interval '24 hours';
  elsif v_chat.channel in ('instagram', 'facebook_messenger') then
    select binding.reply_window_expires_at, coalesce(binding.contact_name, binding.username) into v_until, v_name
      from public.meta_conversation_bindings binding
     where binding.tenant_id = v_tenant and binding.conversation_id = v_chat.id limit 1;
  end if;

  if v_wait.last_id is not null then
    select reply.* into v_reply from public.chat_after_hours_replies reply
     where reply.tenant_id = v_tenant and reply.conversation_id = v_chat.id and reply.for_team
       and reply.to_sequence = v_wait.to_sequence and reply.created_at > now() - interval '12 hours'
     order by reply.created_at desc limit 1;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'id', v_chat.id, 'channel', v_chat.channel, 'phone', v_phone, 'name', v_name,
    'inbound_at', v_inbound, 'until', v_until,
    'can_write', public.messaging_can_write_conversation(v_chat.id),
    'messages', coalesce(v_messages, '[]'::jsonb),
    'proposes', v_wait.last_id is not null and v_chat.channel in ('whatsapp', 'instagram') and public.chat_reply_proposal_on_internal(v_tenant),
    'proposal', case when v_reply.id is not null and public.chat_reply_proposal_on_internal(v_tenant)
                     then public.chat_reply_proposal_json_internal(v_reply) end));
end;
$$;

comment on function public.chat_reply_sheet_v1(uuid) is
  'Lo que se necesita para contestar un chat sin salir de «Hoy»: los últimos mensajes, a dónde y hasta cuándo se puede escribir.';

create function public.chat_reply_propose_v1(p_conversation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_chat public.conversations%rowtype;
  v_wait record;
  v_span record;
  v_reply public.chat_after_hours_replies%rowtype;
  v_none constant jsonb := '{"state": "none"}'::jsonb;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'chat_reply_forbidden';
  end if;
  select chat.* into v_chat from public.conversations chat where chat.id = p_conversation_id and chat.tenant_id = v_tenant;
  if not found or not public.messaging_can_read_conversation_messages(v_chat.id) then
    raise exception using errcode = 'P0002', message = 'chat_reply_not_found';
  end if;
  if v_chat.channel not in ('whatsapp', 'instagram') or v_chat.counterparty_type is distinct from 'customer'
     or not public.chat_reply_proposal_on_internal(v_tenant)
     or not exists (select 1 from public.chat_after_hours_runtime runtime where runtime.singleton and runtime.enabled and runtime.endpoint is not null) then
    return v_none;
  end if;
  select waiting.* into v_wait from public.chat_reply_waiting_internal(v_tenant, v_chat.id, now()) waiting;
  if v_wait.last_id is null then return v_none; end if;

  -- Dos personas que la abren a la vez piden la misma.
  perform pg_advisory_xact_lock(hashtextextended('chat-reply:' || v_chat.id::text, 0));
  select reply.* into v_reply from public.chat_after_hours_replies reply
   where reply.tenant_id = v_tenant and reply.conversation_id = v_chat.id and reply.for_team
     and reply.to_sequence = v_wait.to_sequence and reply.created_at > now() - interval '12 hours'
   order by reply.created_at desc limit 1;
  if found then return public.chat_reply_proposal_json_internal(v_reply); end if;
  -- Unas ocho al día es lo normal: esto corta un error que las pida sin parar.
  if (select count(*) from public.chat_after_hours_replies reply
       where reply.tenant_id = v_tenant and reply.for_team and reply.created_at > now() - interval '24 hours') >= 60 then
    return v_none;
  end if;

  select span.* into v_span from public.chat_after_hours_stretch_internal(v_tenant, now()) span;
  insert into public.chat_after_hours_replies (
    tenant_id, conversation_id, channel, mode, replay, for_team, asked_by, as_of, closed_from, opens_at,
    from_sequence, to_sequence, trigger_message_id, state, while_open)
  values (
    v_tenant, v_chat.id, v_chat.channel, 'shadow', true, true, auth.uid(), now(),
    case when coalesce(v_span.is_open, true) then v_wait.first_at else v_span.closed_from end, v_span.opens_at,
    v_wait.from_sequence, v_wait.to_sequence, v_wait.last_id, 'dispatched', coalesce(v_span.is_open, true))
  returning * into v_reply;
  if not public.chat_after_hours_dispatch_internal(v_reply.id) then
    update public.chat_after_hours_replies reply set state = 'failed', error_code = 'sin_configuracion', finished_at = now() where reply.id = v_reply.id;
  end if;
  select reply.* into v_reply from public.chat_after_hours_replies reply where reply.id = v_reply.id;
  return public.chat_reply_proposal_json_internal(v_reply);
end;
$$;

comment on function public.chat_reply_propose_v1(uuid) is
  'Le pide a Claude una respuesta para que la persona la lea, la cambie y la mande. La misma mientras no llegue otro mensaje.';

-- 3. Permisos ----------------------------------------------------------------------------------------------------

revoke all on function
  public.chat_reply_proposal_on_internal(uuid), public.chat_reply_waiting_internal(uuid, uuid, timestamptz),
  public.chat_reply_jobs_internal(public.chat_after_hours_replies), public.chat_reply_check_internal(public.chat_after_hours_replies, text),
  public.chat_reply_proposal_json_internal(public.chat_after_hours_replies),
  public.chat_reply_sheet_v1(uuid), public.chat_reply_propose_v1(uuid)
from public, anon, authenticated, service_role;
grant execute on function public.chat_reply_sheet_v1(uuid), public.chat_reply_propose_v1(uuid) to authenticated;

commit;
