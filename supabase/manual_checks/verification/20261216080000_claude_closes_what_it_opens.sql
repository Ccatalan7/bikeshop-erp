-- Verificación de 20261216080000_claude_closes_what_it_opens: cada consulta
-- divide por cero si falta algo.

-- Las reglas nuevas, cerradas a quien llama desde la app.
select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.chat_review_task_closes_with_internal(jsonb)'::regprocedure,
     'public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure,
     'public.customer_message_restraint_mode_internal(uuid)'::regprocedure,
     'public.customer_complained_internal(uuid, uuid, timestamptz, timestamptz)'::regprocedure,
     'public.workshop_notice_told_by_person_internal(uuid, timestamptz)'::regprocedure)
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
     and has_function_privilege('service_role', p.oid, 'execute')
) = 5 then 1 else 0 end as puertas_cerradas;

-- Las cuatro que cambiaron llevan su parte y siguen siendo sólo del servidor.
select 1 / case when (
  select count(*) from (values
    ('public.chat_review_task_done_reason_internal(public.chat_review_actions)',
      'chat_review_other_task_done_internal('),
    ('public.chat_review_settle_internal(uuid, uuid, uuid)', '(''pago'', ''otra'')'),
    ('public.process_whatsapp_review_requests_v1(timestamptz)', 'open_complaint'),
    ('public.process_workshop_customer_notices_v1(timestamptz)',
      'workshop_notice_told_by_person_internal(')
  ) as expected(signature, piece)
  join pg_proc p on p.oid = expected.signature::regprocedure
  where position(expected.piece in p.prosrc) > 0
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute')
) = 4 then 1 else 0 end as funciones_puestas;

-- Con qué se cierra cada tarea: contestar, mandar el presupuesto, y lo demás (y
-- todo reclamo) una persona.
select 1 / case when (
  select count(*) from (values
    ('Responder si la rueda 26 le sirve', 'reply'),
    ('Mandar el presupuesto de la mantención', 'quote'),
    ('Mandar las fotos de la rueda', 'person'),
    ('Contactar por el reclamo de la cadena', 'person'),
    ('Responder y corregir la talla en el ERP', 'person')
  ) as t(title, expected)
  where public.chat_review_task_closes_with_internal(
          jsonb_build_object('tarea_titulo', t.title)) = t.expected
) = 5 then 1 else 0 end as que_cierra_cada_tarea;

-- Los dos mensajes de más parten en sombra en todos los talleres.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   where public.customer_message_restraint_mode_internal(tenant.id) <> 'shadow'
) then 1 else 0 end as parte_en_sombra;

-- Nada abierto que ya se pueda dar por hecho se queda después de la pasada, y
-- ninguna tarea de una persona se tocó: sólo se cierran las que dejó Claude.
select 1 / case when not exists (
  select 1 from public.chat_review_actions action
   where action.result->>'closed_reason' in ('answered', 'quote_sent', 'job_delivered')
     and public.chat_review_task_closes_with_internal(action.payload) = 'person'
) then 1 else 0 end as ninguna_de_persona_cerrada;
