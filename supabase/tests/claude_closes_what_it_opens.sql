begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Claude cierra lo que abre, y al cliente no le llega un mensaje de más
-- (20261216080000). Una tarea de contestar se cierra cuando una persona escribe
-- en ese chat después; una de mandar el presupuesto, cuando sale; las dos, si la
-- bici se entregó; lo demás espera a una persona. El «lista» que ya mandó una
-- persona cuenta como el aviso, y a quien reclamó no se le pide reseña. Todo es
-- sintético y se deshace al final; el despacho real a Meta queda apagado en la
-- transacción.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c1050000-0000-4000-8000-000000000001', 'Cierra A', 'cierra-a@example.invalid', 'America/Santiago', true),
  ('c1050000-0000-4000-8000-000000000002', 'Cierra B', 'cierra-b@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c1050000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-cierra@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'c1050000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c1050000-0000-4000-8000-000000000091', 'c1050000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('c1050000-0000-4000-8000-000000000131', 'c1050000-0000-4000-8000-000000000001',
   'cierra-test', 'Sintético', true);

-- Nadie fuera del servidor puede llamar a las reglas nuevas.
select is((select count(*)::integer
     from (values
       ('public.chat_review_task_closes_with_internal(jsonb)'),
       ('public.chat_review_other_task_done_internal(public.chat_review_actions)'),
       ('public.customer_message_restraint_mode_internal(uuid)'),
       ('public.customer_complained_internal(uuid, uuid, timestamptz, timestamptz)'),
       ('public.workshop_notice_told_by_person_internal(uuid, timestamptz)')) as f(signature)
    cross join (values ('anon'), ('authenticated')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0,
  'ninguna regla nueva queda al alcance de la app');

-- ---------------------------------------------------------------------------
-- 1. Con qué se cierra cada tarea
-- ---------------------------------------------------------------------------

select is(public.chat_review_task_closes_with_internal(jsonb_build_object('tarea_titulo', title)),
          expected, title)
  from (values
    ('Responder si la rueda 26 sirve para su bici', 'reply'),
    ('Confirmar a Camila si estará lista el viernes', 'reply'),
    ('Contactar a Diego por el retiro', 'reply'),
    ('Aclarar el valor del despacho', 'reply'),
    ('CONTESTAR la consulta de los frenos', 'reply'),
    ('Mandar a Camila el presupuesto de la mantención', 'quote'),
    ('Armar y enviar presupuesto de la transmisión', 'quote'),
    ('Rehacer presupuesto sin la cadena', 'quote'),
    -- Lo que el ERP no puede ver hecho espera a una persona.
    ('Mandar a Camila las fotos de la rueda', 'person'),
    ('Avisar cuando llegue el eje', 'person'),
    ('Corregir el modelo de la bici en el ERP', 'person'),
    ('Cotizar un neumático 29x2.4', 'person'),
    ('Responder a Diego y corregir la talla en el ERP', 'person'),
    -- Contestar un reclamo no es resolverlo.
    ('Contactar a Diego por el reclamo de la cadena', 'person'),
    ('Responder a Diego por la garantía del freno', 'person'),
    ('Confirmar el valor y agregar el caliper al trabajo', 'person'),
    ('', 'person')
  ) as t(title, expected);
select is(public.chat_review_task_closes_with_internal('{}'::jsonb), 'person',
  'una tarea sin título espera a una persona');
select is(public.chat_review_task_closes_with_internal(jsonb_build_object(
    'tarea_titulo', 'Contactar a Diego', 'tarea_detalle', 'Reclamó que la cadena se tranca.')), 'person',
  'un reclamo que sólo se lee en el detalle también');

insert into public.customers (id, tenant_id, name, phone) values
  ('c1050000-0000-4000-8000-000000000011', 'c1050000-0000-4000-8000-000000000001',
   'Camila Prueba', '+56 9 1111 2222');
insert into public.job_statuses (tenant_id, name, code, phase, sort_order) values
  ('c1050000-0000-4000-8000-000000000001', 'En curso', 'EN_CURSO', 'in_progress', 30)
on conflict (tenant_id, code) do nothing;

-- Un caso por conversación: la evidencia hace tres horas, Claude la leyó hace
-- dos y dejó la tarea, y lo que pasó después hace una.
create temporary table casos (
  n integer primary key, titulo text, tipo text, estado text, despues text,
  espera text, motivo text) on commit drop;
insert into casos values
  (1, 'Responder si la rueda sirve', 'otra', 'applied', 'persona', 'completed', 'answered'),
  (2, 'Responder si la rueda sirve', 'otra', 'applied', 'nada', 'pending', null),
  (3, 'Responder si la rueda sirve', 'otra', 'applied', 'automatico', 'pending', null),
  (4, 'Responder si la rueda sirve', 'otra', 'applied', 'claude', 'pending', null),
  (5, 'Responder si la rueda sirve', 'otra', 'applied', 'fallido', 'pending', null),
  -- «Nos vemos», escrito después de la pregunta y antes de que Claude leyera el
  -- chat: ya lo sabía cuando dejó la tarea.
  (6, 'Responder si la rueda sirve', 'otra', 'applied', 'antes', 'pending', null),
  (7, 'Responder si la rueda sirve', 'otra', 'applied', 'entregada', 'completed', 'job_delivered'),
  (17, 'Responder si la rueda sirve', 'otra', 'applied', 'entregada_antes', 'pending', null),
  (8, 'Corregir el modelo de la bici', 'otra', 'applied', 'persona', 'pending', null),
  (9, 'Corregir el modelo de la bici', 'otra', 'applied', 'entregada', 'pending', null),
  (10, 'Mandar el presupuesto de la mantención', 'otra', 'applied', 'persona', 'pending', null),
  (11, 'Mandar el presupuesto de la mantención', 'otra', 'applied', 'presupuesto', 'completed', 'quote_sent'),
  (12, 'Mandar el presupuesto de la mantención', 'otra', 'applied', 'presupuesto_antes', 'pending', null),
  (13, 'Mandar el presupuesto de la mantención', 'otra', 'applied', 'pdf', 'completed', 'quote_sent'),
  (14, 'Responder si la rueda sirve', 'otra', 'proposed', 'persona', 'skipped', 'answered'),
  (15, 'Responder si la rueda sirve', 'otra', 'proposed', 'nada', 'proposed', null),
  -- Un pago no se cierra porque alguien escribió: espera el pago.
  (16, 'Confirmar transferencia de $10.000', 'pago', 'applied', 'persona', 'pending', null),
  -- La factura mandada desde la caja no es una respuesta (R-128).
  (18, 'Responder si la rueda sirve', 'otra', 'applied', 'pantalla', 'pending', null),
  -- Una respuesta sólo encolada todavía no le llegó a nadie (R-128).
  (19, 'Responder si la rueda sirve', 'otra', 'applied', 'encolado', 'pending', null),
  -- La versión quedó registrada, pero el aviso que la llevaba falló (R-128).
  (20, 'Mandar el presupuesto de la mantención', 'otra', 'applied', 'presupuesto_fallido', 'pending', null);

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('c1050000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;

set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind,
  intake_kind, status, quotation_status, created_by)
select pg_temp.id(1, n), 'c1050000-0000-4000-8000-000000000001',
       'c1050000-0000-4000-8000-000000000011', 'PG-C' || n, 'quotation', 'quotation', 'bike',
       'EN_CURSO', 'pending', 'c1050000-0000-4000-8000-000000000091'
  from casos;
set local session_replication_role = origin;
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
select pg_temp.id(2, n), 'c1050000-0000-4000-8000-000000000001', 'support', 'whatsapp',
       'Caso ' || n, 'job', pg_temp.id(1, n), 'active', 'c1050000-0000-4000-8000-000000000091'
  from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
select pg_temp.id(3, n), pg_temp.id(2, n), null, 'c1050000-0000-4000-8000-000000000001',
       '¿y cómo va lo mío?', 'text', 'inbound', now() - interval '3 hours'
  from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, external_status, metadata, created_at)
select pg_temp.id(4, n), pg_temp.id(2, n), 'c1050000-0000-4000-8000-000000000091',
       'c1050000-0000-4000-8000-000000000001', 'nos vemos', 'text', 'outbound', 'delivered',
       '{"source": "flutter_erp"}'::jsonb, now() - interval '150 minutes'
  from casos
 where despues = 'antes';
-- Claude leyó hasta aquí.
insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence,
  to_sequence, dispatched_at, started_at, finished_at)
select pg_temp.id(5, n), 'c1050000-0000-4000-8000-000000000001', pg_temp.id(2, n), 'act', 'done',
       0, (select max(message.message_sequence) from public.messages message
            where message.conversation_id = pg_temp.id(2, n)),
       now() - interval '2 hours', now() - interval '2 hours', now() - interval '118 minutes'
  from casos;
-- Lo que pasó después en ese chat.
-- Como los escribe cada camino (R-128): la respuesta del chat lleva la llave del
-- compositor y el número de WhatsApp; lo automático, su llave; la factura de la
-- caja, sólo `flutter_erp`.
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, external_provider, external_message_id, external_status, metadata, created_at)
select pg_temp.id(4, n), pg_temp.id(2, n), 'c1050000-0000-4000-8000-000000000091',
       'c1050000-0000-4000-8000-000000000001',
       case despues when 'pdf' then 'Presupuesto PG-C13.pdf' when 'pantalla' then 'Factura 1234'
                    when 'presupuesto_fallido' then 'Le dejamos el presupuesto' else 'sí, le sirve' end,
       case despues when 'pdf' then 'file' else 'text' end,
       'outbound',
       'whatsapp',
       case when despues not in ('encolado', 'presupuesto_fallido') then 'wamid.cierra.' || n end,
       case despues when 'fallido' then 'failed' when 'presupuesto_fallido' then 'failed'
                    when 'encolado' then 'queued' else 'delivered' end,
       case despues
         when 'automatico' then jsonb_build_object('source', 'workshop_notice', 'client_message_id', 'workshop-notice:' || n)
         when 'presupuesto_fallido' then jsonb_build_object('client_message_id', 'quote-adjust:' || n)
         when 'claude' then jsonb_build_object('source', 'claude_after_hours', 'client_message_id', 'after-hours:' || n)
         when 'pantalla' then jsonb_build_object('source', 'flutter_erp', 'invoiceId', n)
         when 'pdf' then jsonb_build_object('source', 'flutter_erp')
         else jsonb_build_object('source', 'flutter_erp', 'client_message_id', 'temp-wa-' || n) end,
       now() - interval '1 hour'
  from casos
 where despues in ('persona', 'automatico', 'claude', 'fallido', 'pdf', 'pantalla', 'encolado',
                   'presupuesto_fallido');
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, first_sent_at,
  last_sent_at, last_message_id)
select 'c1050000-0000-4000-8000-000000000001', pg_temp.id(1, n), 1, 45000,
       now() - interval '3 hours',
       case when despues in ('presupuesto', 'presupuesto_fallido') then now() - interval '1 hour'
            else now() - interval '3 hours' end,
       case when despues = 'presupuesto_fallido' then pg_temp.id(4, n) end
  from casos
 where despues in ('presupuesto', 'presupuesto_antes', 'presupuesto_fallido');
insert into public.mechanic_job_delivery_events (tenant_id, job_id, event_kind, occurred_at,
  recorded_at, actor_id, source, operation_key)
select 'c1050000-0000-4000-8000-000000000001', pg_temp.id(1, n), 'delivered',
       now() - case despues when 'entregada' then interval '1 hour' else interval '3 hours' end,
       now() - case despues when 'entregada' then interval '1 hour' else interval '3 hours' end,
       'c1050000-0000-4000-8000-000000000091', 'status_transition', 'cierra-' || n
  from casos
 where despues in ('entregada', 'entregada_antes');

insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, linked_job_id,
  created_by)
select pg_temp.id(6, n), 'c1050000-0000-4000-8000-000000000001', titulo, 'pending', 'task', 'team',
       pg_temp.id(1, n), 'c1050000-0000-4000-8000-000000000091'
  from casos
 where estado = 'applied';
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind,
  confidence, quote, reason, evidence_message_ids, payload, state, created_at, result)
select pg_temp.id(7, n), 'c1050000-0000-4000-8000-000000000001', pg_temp.id(5, n),
       pg_temp.id(2, n), pg_temp.id(1, n), 'task', 'media', '¿y cómo va lo mío?',
       'Preguntó y nadie le contestó.', array[pg_temp.id(3, n)],
       jsonb_build_object('tarea_titulo', titulo, 'tarea_tipo', tipo, 'monto', 10000),
       estado, now() - interval '110 minutes',
       case when estado = 'applied'
         then jsonb_build_object('task_id', pg_temp.id(6, n)) else '{}'::jsonb end
  from casos;

-- ---------------------------------------------------------------------------
-- 2. La pasada cierra lo que ya se hizo y nada más
-- ---------------------------------------------------------------------------

select is(public.chat_review_settle_internal('c1050000-0000-4000-8000-000000000002'), 0,
  'el cierre de otra tienda no toca nada de ésta');
select lives_ok(
  $$select public.chat_review_settle_internal('c1050000-0000-4000-8000-000000000001')$$,
  'la pasada corre');

select is(
  coalesce(task.status, action.state) || ':'
    || coalesce(action.result->>'closed_reason', action.result->>'skip_reason', ''),
  casos.espera || ':' || coalesce(casos.motivo, ''),
  format('caso %s, «%s» y después %s', casos.n, casos.titulo, casos.despues))
  from casos
  join public.chat_review_actions action on action.id = pg_temp.id(7, casos.n)
  left join public.smart_tasks task on task.id = pg_temp.id(6, casos.n)
 order by casos.n;

-- Cada cierre dice qué mensaje lo cerró y de qué clase (R-128).
select is((select (action.result->>'closing_message_id')::uuid || '|' || (action.result->>'closing_message_class')
             from public.chat_review_actions action where action.id = pg_temp.id(7, 1)),
          pg_temp.id(4, 1)::text || '|chat',
  'la tarea cerrada por una respuesta dice qué respuesta la cerró');
select is((select (action.result->>'closing_message_id')::uuid || '|' || (action.result->>'closing_message_class')
             from public.chat_review_actions action where action.id = pg_temp.id(7, 14)),
          pg_temp.id(4, 14)::text || '|chat',
  'también la propuesta que se descartó porque ya estaba contestada');
select is((select action.result->>'closing_message_class'
             from public.chat_review_actions action where action.id = pg_temp.id(7, 13)),
          'elsewhere', 'el PDF mandado desde la ficha es de una persona desde otra pantalla');
select is((select action.result ? 'closing_message_id'
             from public.chat_review_actions action where action.id = pg_temp.id(7, 7)),
          false, 'un cierre que no fue por un mensaje no nombra ninguno');

-- La persona tiene la última palabra: si reabre la tarea, no se vuelve a cerrar.
update public.smart_tasks set status = 'pending' where id = pg_temp.id(6, 1);
select public.chat_review_settle_internal('c1050000-0000-4000-8000-000000000001');
select is((select status from public.smart_tasks where id = pg_temp.id(6, 1)), 'pending',
  'la tarea que una persona reabrió se queda abierta');

-- ---------------------------------------------------------------------------
-- 3. Un reclamo, con las palabras del cliente
-- ---------------------------------------------------------------------------

select is(public.customer_message_restraint_mode_internal('c1050000-0000-4000-8000-000000000001'),
  'shadow', 'sin fila, la regla parte en sombra');
insert into public.company_settings (tenant_id, key, value) values
  ('c1050000-0000-4000-8000-000000000001', 'customer_message_restraint_mode', 'cualquier cosa');
select is(public.customer_message_restraint_mode_internal('c1050000-0000-4000-8000-000000000001'),
  'shadow', 'un valor que no existe también es sombra');

insert into public.customers (id, tenant_id, name, phone) values
  ('c1050000-0000-4000-8000-000000000012', 'c1050000-0000-4000-8000-000000000001',
   'Diego Prueba', '+56 9 3333 4444');
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by) values
  ('c1050000-0000-4000-8000-000000000301', 'c1050000-0000-4000-8000-000000000001', 'support',
   'whatsapp', 'Frases', 'active', 'c1050000-0000-4000-8000-000000000091');
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number) values
  ('c1050000-0000-4000-8000-000000000001', 'c1050000-0000-4000-8000-000000000301',
   'c1050000-0000-4000-8000-000000000131', 'c1050000-0000-4000-8000-000000000012',
   '56933334444', '56933334444');
create temporary table frases (n integer primary key, frase text, reclamo boolean) on commit drop;
insert into frases values
  (1, 'Iré a SERNAC si no me responden', true),
  (2, 'quiero hacer un reclamo', true),
  (3, 'los frenos quedaron malos', true),
  (4, 'no me funciona el cambio trasero', true),
  (5, 'Sigue sonando igual que antes', true),
  (6, 'se soltó el pedal a las dos cuadras', true),
  (7, 'tengo un problema con la bici que me entregaron', true),
  (8, 'necesito la devolución de mi dinero', true),
  (9, 'no hay problema, muchas gracias', false),
  (10, 'Sin problemas, la paso a buscar', false),
  (11, 'no está con problemas, quedó excelente', false),
  (12, 'quedó muy buena, gracias', false),
  (13, '¿a qué hora cierran?', false),
  (14, 'perfecto 👍', false),
  (15, null, false);
insert into public.messages (conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
select 'c1050000-0000-4000-8000-000000000301', null, 'c1050000-0000-4000-8000-000000000001',
       frase, 'text', 'inbound', '2026-10-01 12:00:00-03'::timestamptz + make_interval(mins => n)
  from frases;
select is(
  public.customer_complained_internal(
    'c1050000-0000-4000-8000-000000000001', 'c1050000-0000-4000-8000-000000000012',
    '2026-10-01 12:00:00-03'::timestamptz + make_interval(mins => n - 1),
    '2026-10-01 12:00:00-03'::timestamptz + make_interval(mins => n)),
  reclamo,
  format('«%s» %s', coalesce(frase, '(sin texto)'),
         case when reclamo then 'es un reclamo' else 'no es un reclamo' end))
  from frases order by n;
select is(public.customer_complained_internal(
    'c1050000-0000-4000-8000-000000000001', 'c1050000-0000-4000-8000-000000000011',
    '2026-10-01 12:00:00-03', '2026-10-01 13:00:00-03'), false,
  'el reclamo de un cliente no es de otro');
select is(public.customer_complained_internal(
    'c1050000-0000-4000-8000-000000000002', 'c1050000-0000-4000-8000-000000000012',
    '2026-10-01 12:00:00-03', '2026-10-01 13:00:00-03'), false,
  'ni de otra tienda');
insert into public.messages (conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
values ('c1050000-0000-4000-8000-000000000301', 'c1050000-0000-4000-8000-000000000091',
  'c1050000-0000-4000-8000-000000000001', 'el freno quedó malo de fábrica', 'text', 'outbound',
  '2026-10-01 14:00:00-03');
select is(public.customer_complained_internal(
    'c1050000-0000-4000-8000-000000000001', 'c1050000-0000-4000-8000-000000000012',
    '2026-10-01 13:30:00-03', '2026-10-01 14:30:00-03'), false,
  'lo que escribe el taller no es un reclamo del cliente');

-- ---------------------------------------------------------------------------
-- 4. La reseña
-- ---------------------------------------------------------------------------

insert into public.company_settings (tenant_id, key, value) values
  ('c1050000-0000-4000-8000-000000000001', 'whatsapp_review_request_enabled', 'true');
insert into public.website_settings (tenant_id, key, value) values
  ('c1050000-0000-4000-8000-000000000001', 'google_maps_place_id', 'ChIJSyntheticPlaceC01');

-- S1 reclamó después de la entrega; S2 sólo antes; S3 no reclamó. Los tres se
-- repiten con la regla en sombra (S) y prendida (P).
create temporary table resenas (n integer primary key, regla text, escribio text, cuando interval,
  espera text) on commit drop;
insert into resenas values
  (1, 'shadow', 'los frenos quedaron malos', interval '1 hour', 'sent:shadow: open_complaint'),
  (2, 'shadow', 'quedó impecable', interval '1 hour', 'sent:'),
  (3, 'on', 'los frenos quedaron malos', interval '1 hour', 'skipped:open_complaint'),
  (4, 'on', 'no frena, por eso la llevo', interval '-2 days', 'sent:'),
  (5, 'on', 'quedó impecable', interval '1 hour', 'sent:'),
  (6, 'off', 'los frenos quedaron malos', interval '1 hour', 'sent:');
insert into public.customers (id, tenant_id, name, phone)
select pg_temp.id(10, n), 'c1050000-0000-4000-8000-000000000001', 'Reseña Prueba ' || n,
       '+56 9 4000 000' || n
  from resenas;
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind,
  intake_kind, status, created_by)
select pg_temp.id(11, n), 'c1050000-0000-4000-8000-000000000001', pg_temp.id(10, n), 'PG-S' || n,
       'service', 'service', 'bike', 'ENTREGADO', 'c1050000-0000-4000-8000-000000000091'
  from resenas;
set local session_replication_role = origin;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by)
select pg_temp.id(12, n), 'c1050000-0000-4000-8000-000000000001', 'support', 'whatsapp',
       'Reseña ' || n, 'active', 'c1050000-0000-4000-8000-000000000091'
  from resenas;
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number)
select 'c1050000-0000-4000-8000-000000000001', pg_temp.id(12, n),
       'c1050000-0000-4000-8000-000000000131', pg_temp.id(10, n), '5694000000' || n, '5694000000' || n
  from resenas;

create function pg_temp.resena(p_regla text, p_now timestamptz) returns void language plpgsql as $$
begin
  update public.company_settings set value = p_regla
   where tenant_id = 'c1050000-0000-4000-8000-000000000001'
     and key = 'customer_message_restraint_mode';
  insert into public.mechanic_job_delivery_events (tenant_id, job_id, event_kind, occurred_at,
    recorded_at, actor_id, source, operation_key)
  select 'c1050000-0000-4000-8000-000000000001', pg_temp.id(11, n), 'delivered',
         p_now - interval '4 hours', p_now - interval '4 hours',
         'c1050000-0000-4000-8000-000000000091', 'status_transition', 'resena-' || n
    from resenas where regla = p_regla;
  insert into public.messages (conversation_id, sender_id, tenant_id, content, type,
    message_direction, created_at)
  select pg_temp.id(12, n), null, 'c1050000-0000-4000-8000-000000000001', escribio, 'text',
         'inbound', p_now - interval '4 hours' + cuando
    from resenas where regla = p_regla;
  perform public.process_whatsapp_review_requests_v1(p_now);
end;
$$;
select pg_temp.resena('shadow', '2026-10-06 15:00:00-03');
select pg_temp.resena('on', '2026-10-13 15:00:00-03');
select pg_temp.resena('off', '2026-10-20 15:00:00-03');

select is(
  (select request.status || ':' || coalesce(request.reason, '')
     from public.whatsapp_review_requests request where request.job_id = pg_temp.id(11, resenas.n)),
  resenas.espera,
  format('reseña con la regla en %s: «%s» %s la entrega', resenas.regla, resenas.escribio,
         case when resenas.cuando < interval '0' then 'antes de' else 'después de' end))
  from resenas order by n;
select is((select count(*)::integer from public.whatsapp_outbox outbox
     join public.messages message on message.id = outbox.message_id
    where message.tenant_id = 'c1050000-0000-4000-8000-000000000001'
      and outbox.request #>> '{metadata,source}' = 'review_request'
      and outbox.request->>'contextId' = pg_temp.id(11, 3)::text), 0,
  'a quien reclamó no se le encola nada');

-- ---------------------------------------------------------------------------
-- 5. El aviso de «lista»
-- ---------------------------------------------------------------------------

insert into public.company_settings (tenant_id, key, value) values
  ('c1050000-0000-4000-8000-000000000001', 'workshop_notices_started_at', '2026-11-01T09:00:00Z');
select public.record_whatsapp_template_reviews_v1('c1050000-0000-4000-8000-000000000001', jsonb_build_array(
  jsonb_build_object('name', 'bicicleta_lista_retiro', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY')));

-- Terminadas a las 12:00. «minutos» es cuándo mandó una persona el «lista» con
-- el botón del chat, respecto de las 12:00.
create temporary table listas (n integer primary key, regla text, minutos integer, fuente text,
  estado_envio text, otra_bici boolean, espera text, que text) on commit drop;
insert into listas values
  (1, 'shadow', 1, 'flutter_erp', 'delivered', false, 'sent::erp:anotado', 'en sombra sale igual y queda anotado'),
  (2, 'on', 1, 'flutter_erp', 'delivered', false, 'sent:told_by_person:persona:', 'prendida, el de la persona es el aviso'),
  (3, 'on', -600, 'flutter_erp', 'read', false, 'sent:told_by_person:persona:', 'aunque lo haya mandado horas antes de marcarla'),
  (4, 'on', null, null, null, false, 'sent::erp:', 'si nadie avisó, avisa el ERP'),
  (5, 'on', 1, 'flutter_erp', 'failed', false, 'sent::erp:', 'un mensaje que no llegó no cuenta'),
  (6, 'on', 1, 'workshop_notice', 'delivered', false, 'sent::erp:', 'el aviso de otro trabajo no lo mandó una persona'),
  (7, 'on', 1, 'flutter_erp', 'delivered', true, 'sent::erp:', 'con otra bici en el taller no se sabe de cuál hablaba'),
  (8, 'on', -1500, 'flutter_erp', 'delivered', false, 'sent::erp:', 'uno de hace más de un día es de otra vez'),
  (9, 'off', 1, 'flutter_erp', 'delivered', false, 'sent::erp:', 'apagada, todo sigue como antes');
insert into public.customers (id, tenant_id, name, phone)
select pg_temp.id(20, n), 'c1050000-0000-4000-8000-000000000001', 'Lista Prueba ' || n,
       '+56 9 5000 000' || n
  from listas;
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind,
  intake_kind, status, quotation_status, created_by)
select pg_temp.id(21, n), 'c1050000-0000-4000-8000-000000000001', pg_temp.id(20, n), 'PG-L' || n,
       'service', 'service', 'bike', 'FINALIZADO', 'approved', 'c1050000-0000-4000-8000-000000000091'
  from listas;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind,
  intake_kind, status, quotation_status, created_by)
select pg_temp.id(22, n), 'c1050000-0000-4000-8000-000000000001', pg_temp.id(20, n), 'PG-M' || n,
       'service', 'service', 'bike', 'EN_CURSO', 'approved', 'c1050000-0000-4000-8000-000000000091'
  from listas where otra_bici;
set local session_replication_role = origin;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by)
select pg_temp.id(23, n), 'c1050000-0000-4000-8000-000000000001', 'support', 'whatsapp',
       'Lista ' || n, 'active', 'c1050000-0000-4000-8000-000000000091'
  from listas;
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number)
select 'c1050000-0000-4000-8000-000000000001', pg_temp.id(23, n),
       'c1050000-0000-4000-8000-000000000131', pg_temp.id(20, n), '5695000000' || n, '5695000000' || n
  from listas;

create function pg_temp.lista(p_regla text, p_at timestamptz) returns void language plpgsql as $$
begin
  update public.company_settings set value = p_regla
   where tenant_id = 'c1050000-0000-4000-8000-000000000001'
     and key = 'customer_message_restraint_mode';
  set local session_replication_role = replica;
  insert into public.mechanic_job_status_transitions (tenant_id, job_id, occurred_at, from_status,
    to_status, to_phase, to_triggers_completion, to_triggers_delivery, actor_user_id)
  select 'c1050000-0000-4000-8000-000000000001', pg_temp.id(21, n), p_at, 'EN_CURSO',
         'FINALIZADO', 'complete', true, false, 'c1050000-0000-4000-8000-000000000091'
    from listas where regla = p_regla;
  set local session_replication_role = origin;
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
    message_direction, external_status, metadata, created_at)
  select pg_temp.id(24, n), pg_temp.id(23, n), 'c1050000-0000-4000-8000-000000000091',
         'c1050000-0000-4000-8000-000000000001', 'tu bicicleta está lista para retiro', 'text',
         'outbound', estado_envio,
         jsonb_build_object('source', fuente, 'template_name', 'bicicleta_lista_retiro'),
         p_at + make_interval(mins => minutos)
    from listas where regla = p_regla and minutos is not null;
  perform public.process_workshop_customer_notices_v1(p_at + interval '10 minutes');
end;
$$;
select pg_temp.lista('shadow', '2026-11-03 12:00:00-03');
select pg_temp.lista('off', '2026-11-04 12:00:00-03');
select pg_temp.lista('on', '2026-11-05 12:00:00-03');

select is(
  (select notice.state || ':' || coalesce(notice.reason, '') || ':'
          || case when notice.message_id = pg_temp.id(24, listas.n) then 'persona' else 'erp' end
          || ':' || case when notice.details ? 'told_by_person' then 'anotado' else '' end
     from public.workshop_customer_notices notice
    where notice.job_id = pg_temp.id(21, listas.n) and notice.kind = 'ready'
      and notice.channel = 'whatsapp'),
  listas.espera, format('lista %s: %s', listas.n, listas.que))
  from listas order by n;
select is((select count(*)::integer from public.whatsapp_outbox outbox
    where outbox.request->>'contextId' in (pg_temp.id(21, 2)::text, pg_temp.id(21, 3)::text)), 0,
  'al que ya le avisó una persona no se le encola otro');
select is((select sent_at from public.workshop_customer_notices
    where job_id = pg_temp.id(21, 2) and kind = 'ready' and channel = 'whatsapp'),
  '2026-11-05 12:01:00-03'::timestamptz, 'el aviso queda con la hora del mensaje de la persona');
select lives_ok(
  $$select public.process_workshop_customer_notices_v1('2026-11-05 12:20:00-03')$$,
  'la pasada siguiente corre');
select is((select count(*)::integer from public.workshop_customer_notices
    where job_id = pg_temp.id(21, 2) and kind = 'ready' and channel = 'whatsapp'), 1,
  'y no arma otro aviso');

-- Los recordatorios de retiro se cuentan desde el aviso de la persona.
select public.process_workshop_customer_notices_v1('2026-11-08 12:30:00-03');
select ok(exists (select 1 from public.workshop_customer_notices
    where job_id = pg_temp.id(21, 2) and kind = 'pickup_reminder' and channel = 'whatsapp'),
  'sin retirar, el recordatorio se arma igual');

-- Volver a mandar el aviso a mano sigue siendo de la persona: lo que pidió alguien
-- con «Reenviar» no pasa por esta regla.
update public.workshop_customer_notices
   set state = 'pending', sent_at = null, reason = null, message_id = null,
       requested_by = 'c1050000-0000-4000-8000-000000000091', requested_at = '2026-11-05 12:30:00-03',
       available_at = '2026-11-05 12:30:00-03', expires_at = '2026-11-06 12:30:00-03'
 where job_id = pg_temp.id(21, 2) and kind = 'ready' and channel = 'whatsapp';
select is(public.workshop_notice_told_by_person_internal(
    (select id from public.workshop_customer_notices
      where job_id = pg_temp.id(21, 2) and kind = 'ready' and channel = 'whatsapp'),
    '2026-11-05 12:31:00-03'), false,
  'lo que pidió una persona sale aunque ya se haya dicho');

select * from finish();
rollback;
