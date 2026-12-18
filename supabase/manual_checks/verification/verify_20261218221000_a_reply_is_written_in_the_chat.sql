-- Verifica 20261218221000_a_reply_is_written_in_the_chat.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- «Responder» escucha una respuesta escrita en el chat.
select 1 / (public.agent_open_watch_internal('Responder si la rueda sirve', null, null, false)
            = array['message_in', 'message_reply'])::integer as responder_escucha_respuestas;

-- Y la evidencia la reconoce sólo si salió del compositor del chat.
select 1 / (position($l$'message_reply' = any (items.kinds)
              and public.chat_message_class_internal(m.metadata) = 'chat'$l$ in
              pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure)) > 0)::integer
       as la_evidencia_distingue;
