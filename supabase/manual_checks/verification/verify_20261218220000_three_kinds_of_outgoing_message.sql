-- Verifica 20261218220000_three_kinds_of_outgoing_message.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La clase, por evidencia; lo desconocido es automático; fuera del alcance de la app.
select 1 / (public.chat_message_class_internal('{"client_message_id": "temp-wa-1"}') = 'chat'
            and public.chat_message_class_internal('{"client_message_id": "workshop-notice:1"}') = 'automatic'
            and public.chat_message_class_internal('{"client_message_id": "quote-adjust:1"}') = 'automatic'
            and public.chat_message_class_internal('{"source": "flutter_erp", "invoiceId": "1"}') = 'elsewhere'
            and public.chat_message_class_internal('{"client_message_id": "algo-nuevo"}') = 'automatic'
            and public.chat_message_class_internal(null) = 'automatic'
            and not has_function_privilege('authenticated', 'public.chat_message_class_internal(jsonb)', 'execute')
            and not has_function_privilege('anon', 'public.chat_message_class_internal(jsonb)', 'execute'))::integer
       as la_clase;

-- Las dos preguntas viejas responden desde la clase.
select 1 / (position('chat_message_class_internal' in pg_get_functiondef('public.chat_after_hours_is_automatic_internal(jsonb)'::regprocedure)) > 0
            and position('chat_message_class_internal' in pg_get_functiondef('public.chat_message_written_by_a_person_internal(jsonb)'::regprocedure)) > 0)::integer
       as preguntas_viejas;

-- Cada regla que pide una respuesta escrita en el chat la pide.
select 1 / (count(*) = 6)::integer as reglas_que_piden_chat
  from (values
    ('public.chat_after_hours_pending_internal(timestamptz)', $l$public.chat_message_class_internal(answer.metadata) = 'chat'$l$),
    ('public.chat_after_hours_run_internal(timestamptz)', $l$answer.message_sequence > v_row.from_sequence$l$),
    ('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)', $l$answer.message_sequence > v_reply.from_sequence$l$),
    ('public.chat_review_other_task_done_internal(public.chat_review_actions)', $l$public.chat_message_class_internal(m.metadata) = 'chat'$l$),
    ('public.agent_today_chats_internal(uuid,timestamptz)', $l$public.chat_message_class_internal(m.metadata) = 'chat'$l$),
    ('public.chat_after_hours_context_internal(uuid)', $l$', desde otra pantalla'$l$)
  ) as rule(signature, needle)
 where position(rule.needle in pg_get_functiondef(rule.signature::regprocedure)) > 0;
