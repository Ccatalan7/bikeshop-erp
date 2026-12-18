-- Tres clases de mensaje saliente, y cada regla pide la suya (R-128, 2026-12-18).
--
-- R-127 separó «lo escribió una persona en el chat» (la llave `temp-…` del
-- compositor) para el cursor de lectura y las mediciones del mesón. Las reglas
-- que preguntan «¿ya le contestó alguien?» seguían con
-- `chat_after_hours_is_automatic_internal`, una lista de automatizaciones: le
-- faltaba el ajuste del presupuesto (`quote-adjust:`, `quote-text:`), contaba
-- como respuesta una factura mandada desde la caja, y lo desconocido era una
-- persona. Diseño revisado con GPT antes de construir:
--
-- * `chat_message_class_internal(metadata)`, por evidencia y en este orden:
--   llave `temp-…` → `chat`; llave o fuente de una automatización conocida →
--   `automatic`; `source = 'flutter_erp'` → `elsewhere` (una persona, desde otra
--   pantalla: factura, comprobante, estado del trabajo, presupuesto); lo demás
--   → `automatic`, por precaución: una automatización nueva sin registrar no
--   contesta ni cierra nada. La clase no cambia entre la primera fila de la
--   bandeja y la terminada: la llave está desde el INSERT.
-- * `chat_after_hours_is_automatic_internal` pasa a ser `= 'automatic'` (misma
--   firma). Quedan con «chat o elsewhere» lo que no exige conversación: revisar
--   el chat de nuevo, la plantilla «bicicleta lista», el presupuesto en PDF y lo
--   que mueve un pendiente.
-- * Exigen `chat` (una respuesta escrita en el chat): no responder encima de una
--   persona (la IA fuera de horario, al detectar, al reintentar y al terminar),
--   cerrar «responder» y la espera de respuesta de «Hoy».
-- * La IA fuera de horario miraba desde el primer mensaje del cliente al
--   detectar y desde el cierre del taller al reintentar y al terminar: una
--   respuesta de una persona anterior a la consulta la callaba. Ahora las tres
--   miran desde el primer mensaje del cliente, y por número de mensaje
--   (`from_sequence` = el primero menos uno), no por hora: Instagram guarda la
--   hora del evento y puede llegar desordenado.
-- * Una tarea no se cierra con un mensaje sólo encolado: el proveedor tiene que
--   haberlo aceptado (`external_message_id`), salvo en el portal, que no tiene
--   proveedor. Vale también para la versión del presupuesto registrada por un
--   aviso que después falló.
-- * El historial que lee la IA fuera de horario rotula las tres clases.
--
-- Medido antes de cambiarlo: de 12 tareas cerradas por un mensaje, las 12 por
-- una respuesta del compositor. Hoy no cierra por error; esto es para que no
-- empiece.
--
-- Prueba: supabase/tests/three_kinds_of_outgoing_message.sql.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. La clase
-- ---------------------------------------------------------------------------

create or replace function public.chat_message_class_internal(p_metadata jsonb)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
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
    -- Lo desconocido no contesta ni cierra nada.
    else 'automatic'
  end;
$$;

revoke all on function public.chat_message_class_internal(jsonb)
  from public, anon, authenticated, service_role;

create or replace function public.chat_message_written_by_a_person_internal(p_metadata jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Escrito por una persona en el chat (R-127): la clase `chat` de R-128.
  select public.chat_message_class_internal(p_metadata) = 'chat';
$$;

create or replace function public.chat_after_hours_is_automatic_internal(p_metadata jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Lo que manda el ERP solo, y lo desconocido (R-128). Una persona en el chat o
  -- desde otra pantalla no es automático.
  select public.chat_message_class_internal(p_metadata) = 'automatic';
$$;

-- ---------------------------------------------------------------------------
-- 2. Cada regla pide su clase
-- ---------------------------------------------------------------------------

do $patch$
declare
  v_patch record;
  v_body text;
  v_count integer;
begin
  for v_patch in
    select * from (values
      -- La IA fuera de horario no responde encima de una respuesta escrita en el chat,
      -- y las tres miradas (detectar, reintentar, terminar) cuentan desde el primer
      -- mensaje del cliente por número, no por hora: Instagram guarda la hora del
      -- evento y puede llegar desordenado (lo vio GPT en la segunda revisión).
      ('public.chat_after_hours_pending_internal(timestamptz)',
       $l$           min(message.created_at) as first_at,$l$,
       $l$           min(message.created_at) as first_at,
           min(message.message_sequence) as first_sequence,$l$),
      ('public.chat_after_hours_pending_internal(timestamptz)',
       $l$         coalesce((
           select max(previous.message_sequence)
             from public.messages previous
            where previous.conversation_id = inbound.conversation_id
              and previous.created_at < inbound.first_at), 0),$l$,
       $l$         inbound.first_sequence - 1,$l$),
      ('public.chat_after_hours_pending_internal(timestamptz)',
       $l$              and answer.created_at > inbound.first_at
              and not public.chat_after_hours_is_automatic_internal(answer.metadata)),$l$,
       $l$              and answer.message_sequence >= inbound.first_sequence
              and public.chat_message_class_internal(answer.metadata) = 'chat'),$l$),
      ('public.chat_after_hours_run_internal(timestamptz)',
       $l$            and answer.created_at > v_row.closed_from
            and not public.chat_after_hours_is_automatic_internal(answer.metadata)) then$l$,
       $l$            and answer.message_sequence > v_row.from_sequence
            and public.chat_message_class_internal(answer.metadata) = 'chat') then$l$),
      ('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)',
       $l$         and answer.created_at > v_reply.closed_from
         and not public.chat_after_hours_is_automatic_internal(answer.metadata))$l$,
       $l$         and answer.message_sequence > v_reply.from_sequence
         and public.chat_message_class_internal(answer.metadata) = 'chat')$l$),
      -- «Responder» se cierra con una respuesta escrita en el chat que el proveedor aceptó.
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
       $l$       and m.message_sequence > v_review.to_sequence
       and not public.chat_after_hours_is_automatic_internal(m.metadata)
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
  ) then
    return 'answered';$l$,
       $l$       and m.message_sequence > v_review.to_sequence
       and public.chat_message_class_internal(m.metadata) = 'chat'
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
       and (m.external_provider is null or m.external_message_id is not null)
  ) then
    return 'answered';$l$),
      -- El presupuesto en PDF: de una persona (en el chat o desde la ficha) y aceptado.
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
       $l$         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
    )
  ) then
    return 'quote_sent';$l$,
       $l$         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
         and (m.external_provider is null or m.external_message_id is not null)
    )
  ) then
    return 'quote_sent';$l$),
      -- «Mandar presupuesto» con la versión registrada: el aviso que la llevó tiene
      -- que haber salido. El presupuesto ajustado marca su aviso enviado estando
      -- encolado, y eso registra la versión (lo vio GPT en la segunda revisión).
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
       $l$        from public.mechanic_job_quote_versions version
       where version.tenant_id = p_action.tenant_id
         and version.job_id = p_action.job_id
         and version.last_sent_at > v_read_at
    ) or exists ($l$,
       $l$        from public.mechanic_job_quote_versions version
       where version.tenant_id = p_action.tenant_id
         and version.job_id = p_action.job_id
         and version.last_sent_at > v_read_at
         and (version.last_message_id is null or exists (
               select 1
                 from public.messages sent
                where sent.id = version.last_message_id
                  and sent.tenant_id = version.tenant_id
                  and coalesce(sent.external_status, '') <> 'failed'
                  and coalesce(sent.metadata->>'whatsapp_status', '') <> 'failed'
                  and (sent.external_provider is null or sent.external_message_id is not null)))
    ) or exists ($l$),
      -- «Hoy»: falta respuesta mientras nadie la escriba en el chat.
      ('public.agent_today_chats_internal(uuid,timestamptz)',
       $l$         and coalesce(m.type, 'text') <> 'system' and not public.chat_after_hours_is_automatic_internal(m.metadata)$l$,
       $l$         and coalesce(m.type, 'text') <> 'system' and public.chat_message_class_internal(m.metadata) = 'chat'$l$),
      -- El historial que lee la IA dice quién habló y desde dónde.
      ('public.chat_after_hours_context_internal(uuid)',
       $l$                 case when public.chat_after_hours_is_automatic_internal(message.metadata)
                        then 'el ERP, automático'
                      else coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') end end,$l$,
       $l$                 case public.chat_message_class_internal(message.metadata)
                      when 'automatic' then 'el ERP, automático'
                      when 'elsewhere' then coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') || ', desde otra pantalla'
                      else coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') end end,$l$)
    ) as p(signature, old_text, new_text)
  loop
    v_body := pg_get_functiondef(v_patch.signature::regprocedure);
    v_count := (length(v_body) - length(replace(v_body, v_patch.old_text, ''))) / length(v_patch.old_text);
    if v_count <> 1 then
      raise exception 'R-128: % no es la que se revisó (% coincidencias)', v_patch.signature, v_count;
    end if;
    execute replace(v_body, v_patch.old_text, v_patch.new_text);
  end loop;
end
$patch$;

notify pgrst, 'reload schema';

commit;
