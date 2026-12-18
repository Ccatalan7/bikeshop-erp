-- Vuelta atrás de 20261218220000_three_kinds_of_outgoing_message.sql.
-- Devuelve las seis reglas a como estaban (deshace cada reemplazo), la pregunta
-- «¿es automático?» a su lista de 20261211234457 y «escrito por una persona» a la
-- llave del compositor de 20261218201000, y borra la clase.

begin;

set local lock_timeout = '3s';

do $undo$
declare
  v_patch record;
  v_body text;
begin
  for v_patch in
    select * from (values
      ('public.chat_after_hours_context_internal(uuid)',
       $l$                 case public.chat_message_class_internal(message.metadata)
                      when 'automatic' then 'el ERP, automático'
                      when 'elsewhere' then coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') || ', desde otra pantalla'
                      else coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') end end,$l$,
       $l$                 case when public.chat_after_hours_is_automatic_internal(message.metadata)
                        then 'el ERP, automático'
                      else coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') end end,$l$),
      ('public.agent_today_chats_internal(uuid,timestamptz)',
       $l$         and coalesce(m.type, 'text') <> 'system' and public.chat_message_class_internal(m.metadata) = 'chat'$l$,
       $l$         and coalesce(m.type, 'text') <> 'system' and not public.chat_after_hours_is_automatic_internal(m.metadata)$l$),
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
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
    ) or exists ($l$,
       $l$        from public.mechanic_job_quote_versions version
       where version.tenant_id = p_action.tenant_id
         and version.job_id = p_action.job_id
         and version.last_sent_at > v_read_at
    ) or exists ($l$),
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
       $l$         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
         and (m.external_provider is null or m.external_message_id is not null)
    )
  ) then
    return 'quote_sent';$l$,
       $l$         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
    )
  ) then
    return 'quote_sent';$l$),
      ('public.chat_review_other_task_done_internal(public.chat_review_actions)',
       $l$       and m.message_sequence > v_review.to_sequence
       and public.chat_message_class_internal(m.metadata) = 'chat'
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
       and (m.external_provider is null or m.external_message_id is not null)
  ) then
    return 'answered';$l$,
       $l$       and m.message_sequence > v_review.to_sequence
       and not public.chat_after_hours_is_automatic_internal(m.metadata)
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
  ) then
    return 'answered';$l$),
      ('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)',
       $l$         and answer.message_sequence > v_reply.from_sequence
         and public.chat_message_class_internal(answer.metadata) = 'chat')$l$,
       $l$         and answer.created_at > v_reply.closed_from
         and not public.chat_after_hours_is_automatic_internal(answer.metadata))$l$),
      ('public.chat_after_hours_run_internal(timestamptz)',
       $l$            and answer.message_sequence > v_row.from_sequence
            and public.chat_message_class_internal(answer.metadata) = 'chat') then$l$,
       $l$            and answer.created_at > v_row.closed_from
            and not public.chat_after_hours_is_automatic_internal(answer.metadata)) then$l$),
      ('public.chat_after_hours_pending_internal(timestamptz)',
       $l$              and answer.message_sequence >= inbound.first_sequence
              and public.chat_message_class_internal(answer.metadata) = 'chat'),$l$,
       $l$              and answer.created_at > inbound.first_at
              and not public.chat_after_hours_is_automatic_internal(answer.metadata)),$l$),
      ('public.chat_after_hours_pending_internal(timestamptz)',
       $l$         inbound.first_sequence - 1,$l$,
       $l$         coalesce((
           select max(previous.message_sequence)
             from public.messages previous
            where previous.conversation_id = inbound.conversation_id
              and previous.created_at < inbound.first_at), 0),$l$),
      ('public.chat_after_hours_pending_internal(timestamptz)',
       $l$           min(message.created_at) as first_at,
           min(message.message_sequence) as first_sequence,$l$,
       $l$           min(message.created_at) as first_at,$l$)
    ) as p(signature, new_text, old_text)
  loop
    v_body := pg_get_functiondef(v_patch.signature::regprocedure);
    if position(v_patch.new_text in v_body) > 0 then
      execute replace(v_body, v_patch.new_text, v_patch.old_text);
    end if;
  end loop;
end
$undo$;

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

create or replace function public.chat_message_written_by_a_person_internal(p_metadata jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- La llave que arma el compositor del chat de la app: `temp-…` (texto,
  -- `temp-wa-…`, `temp-wa-template-…`, `temp-file-…`, `temp-meta-…`). Todo lo
  -- demás saliente lo mandó el ERP solo o salió de otra pantalla.
  select coalesce(p_metadata ->> 'client_message_id', '') like 'temp-%';
$$;

drop function if exists public.chat_message_class_internal(jsonb);

notify pgrst, 'reload schema';

commit;
