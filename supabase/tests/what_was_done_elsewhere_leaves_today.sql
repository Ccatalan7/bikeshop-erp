begin;
select no_plan();
-- El aviso de difusión de la base de prueba se intercala con la salida de pgTAP.
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Lo que se hizo por otro lado deja «Hoy» (20261218180000). Una tarea de contestar
-- unos audios se cierra con la respuesta aunque el detalle dude si es un reclamo; lo
-- que era trabajo sobre la bici deja de corresponder cuando se entrega; y lo que Claude
-- vio hecho, con un dato con hora, se cierra también si lo anotó una persona. Siguen:
-- corregir la ficha, cobrar, lo que sólo es viejo, un reclamo (también el que sólo se lee
-- en la cita), lo que alguien tiene en curso o cambió después de que se miró, y lo que una
-- persona reabrió, por más pasadas que haya. Todo es sintético y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c1060000-0000-4000-8000-000000000001', 'Al día A', 'aldia-a@example.invalid', 'America/Santiago', true),
  ('c1060000-0000-4000-8000-000000000002', 'Al día B', 'aldia-b@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c1060000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-aldia@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'c1060000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c1060000-0000-4000-8000-000000000091', 'c1060000-0000-4000-8000-000000000001', 'admin', '{}', true);

-- Nadie fuera del servidor puede llamar a las reglas.
select is((select count(*)::integer
     from (values
       ('public.agent_task_moot_after_delivery_internal(text)'),
       ('public.agent_item_reopened_internal(uuid, uuid, uuid)'),
       ('public.smart_task_settle_moot_internal(uuid, uuid)'),
       ('public.chat_review_is_complaint_internal(jsonb, text)'),
       ('public.chat_review_task_closes_with_internal(jsonb)'),
       ('public.chat_review_other_task_done_internal(public.chat_review_actions)'),
       ('public.agent_open_apply_internal(uuid)')) as f(signature)
    cross join (values ('anon'), ('authenticated')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0,
  'ninguna regla queda al alcance de la app');

-- ---------------------------------------------------------------------------
-- 1. Qué dice cada título
-- ---------------------------------------------------------------------------

select is(public.chat_review_task_closes_with_internal(jsonb_build_object('tarea_titulo', title, 'tarea_detalle', detail)),
          expected, title || coalesce(' / ' || detail, ''))
  from (values
    ('Escuchar los audios de la clienta y responderle', 'Mandó dos audios; ver si es un reclamo.', 'reply'),
    ('Leer lo que mandó y contestarle', null, 'reply'),
    ('Responder si la rueda 26 sirve', null, 'reply'),
    -- Lo de antes sigue igual.
    ('Responder a Diego y corregir la talla en el ERP', null, 'person'),
    ('Contactar a Diego', 'Reclamó que la cadena se tranca.', 'person'),
    ('Responder a Diego por la garantía del freno', null, 'person'),
    ('Avisar cuando llegue el eje', null, 'person'),
    ('Escuchar los audios y responderle', 'Dice que quiere hacer un reclamo.', 'person'),
    ('Ver el video y contestarle si el ruido es normal', null, 'reply'),
    -- Comprar es otra cosa: contestar no la hace.
    ('Comprar el repuesto y responderle', null, 'person'),
    ('Revisar la bici y responderle', null, 'person')
  ) as t(title, detail, expected);

select is(public.chat_review_is_complaint_internal(jsonb_build_object('tarea_titulo', 'Escuchar los audios', 'tarea_detalle', detail), quote),
          expected, coalesce(detail, '') || ' / ' || coalesce(quote, ''))
  from (values
    ('ver si es un reclamo', null, false),
    ('No se sabe si es una devolución o un cambio', null, false),
    ('Revisar si se trata de un posible reclamo', null, false),
    ('Ver si es un reclamo; ya habló del Sernac', null, true),
    (null, 'quiero hacer un reclamo', true),
    -- La duda se quita sólo de lo que escribió Claude; lo del cliente se lee tal cual.
    (null, 'no sé si es un reclamo, pero la cadena se sigue cortando', true),
    ('Pidió el reembolso', null, true)
  ) as t(detail, quote, expected);

select is(public.agent_task_moot_after_delivery_internal(title), expected, title)
  from (values
    ('Mirar el freno de adelante antes de entregar la bici', true),
    ('Sumar los patines de freno al trabajo', true),
    ('Terminar el servicio de la Trek', true),
    ('Hacer el trabajo de la Phoenix', true),
    ('Cambiar el estado del trabajo a Entregado', true),
    -- Un verbo solo no basta: tiene que ser trabajo sobre la bici, sin plata ni reclamos.
    ('Llamarla antes de que la retire', false),
    ('Revisar si quedó pagado', false),
    ('Revisar el pago del trabajo', false),
    ('Hacer la devolución del abono', false),
    ('Preparar la factura', false),
    ('Revisar el reclamo de la cadena', false),
    ('Corregir el modelo de la bici en el ERP', false),
    ('Preguntar si quiere revisar la dirección', false),
    ('Avisar cuando llegue el eje', false),
    ('Cobrar el saldo del trabajo', false),
    ('Pedir el eje al proveedor', false),
    ('', false)
  ) as t(title, expected);

-- ---------------------------------------------------------------------------
-- 2. Las propuestas del chat
-- ---------------------------------------------------------------------------

insert into public.customers (id, tenant_id, name, phone) values
  ('c1060000-0000-4000-8000-000000000011', 'c1060000-0000-4000-8000-000000000001',
   'Camila Prueba', '+56 9 1111 2222');
insert into public.job_statuses (tenant_id, name, code, phase, sort_order) values
  ('c1060000-0000-4000-8000-000000000001', 'En curso', 'EN_CURSO', 'in_progress', 30)
on conflict (tenant_id, code) do nothing;

-- Un caso por conversación. Claude leyó el chat «leido» atrás y dejó la propuesta; la
-- bici se entregó «entrega» atrás (o nunca), y el taller escribió después o no.
create temporary table casos (
  n integer primary key, titulo text, detalle text, estado text, leido interval,
  entrega interval, escribio boolean, espera text, motivo text) on commit drop;
insert into casos values
  (1, 'Escuchar los audios de la clienta y responderle', 'Mandó dos audios; ver si es un reclamo.',
      'proposed', interval '2 hours', null, true, 'skipped', 'answered'),
  (2, 'Escuchar los audios de la clienta y responderle', 'Mandó dos audios; ver si es un reclamo.',
      'proposed', interval '2 hours', null, false, 'proposed', null),
  (3, 'Mirar el freno de adelante antes de entregar la bici', null,
      'proposed', interval '2 hours', interval '1 hour', false, 'skipped', 'moot_delivered'),
  (4, 'Corregir el modelo de la bici en el ERP', null,
      'proposed', interval '2 hours', interval '1 hour', false, 'proposed', null),
  -- Ya se había entregado cuando Claude lo leyó: lo sabía al dejarlo.
  (5, 'Mirar el freno de adelante antes de entregar la bici', null,
      'proposed', interval '2 hours', interval '3 hours', false, 'proposed', null),
  (6, 'Revisar el reclamo de la cadena', null,
      'proposed', interval '2 hours', interval '1 hour', false, 'proposed', null),
  -- Lo viejo no se cierra por viejo, aunque el taller haya escrito de otra cosa.
  (7, 'Preguntar si quiere revisar la dirección', null,
      'proposed', interval '8 days', null, true, 'proposed', null),
  (8, 'Revisar el pago del trabajo', null,
      'proposed', interval '2 hours', interval '1 hour', false, 'proposed', null),
  -- Un reclamo que sólo se lee en lo que escribió el cliente: contestarlo no lo cierra.
  (9, 'Responder si la cadena tiene arreglo', null,
      'proposed', interval '2 hours', null, true, 'proposed', null),
  -- Una persona lo reabrió desde «Hoy»: ninguna regla lo vuelve a cerrar.
  (10, 'Mirar el freno de adelante antes de entregar la bici', null,
      'proposed', interval '2 hours', interval '1 hour', false, 'proposed', null),
  -- La que se tomó como tarea y ya no corresponde se descarta; no se da por hecha.
  (11, 'Sumar los patines de freno al trabajo', null,
      'applied', interval '2 hours', interval '1 hour', false, 'cancelled', 'moot_delivered'),
  (12, 'Corregir el modelo de la bici en el ERP', null,
      'applied', interval '2 hours', interval '1 hour', false, 'pending', null),
  -- La tarea ya se había cerrado una vez y una persona la reabrió.
  (13, 'Sumar los patines de freno al trabajo', null,
      'applied', interval '2 hours', interval '1 hour', false, 'pending', null);

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('c1060000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;

set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind,
  intake_kind, status, quotation_status, created_by)
select pg_temp.id(1, n), 'c1060000-0000-4000-8000-000000000001',
       'c1060000-0000-4000-8000-000000000011', 'PG-D' || n, 'quotation', 'quotation', 'bike',
       'EN_CURSO', 'pending', 'c1060000-0000-4000-8000-000000000091'
  from casos;
set local session_replication_role = origin;
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
select pg_temp.id(2, n), 'c1060000-0000-4000-8000-000000000001', 'support', 'whatsapp',
       'Caso ' || n, 'job', pg_temp.id(1, n), 'active', 'c1060000-0000-4000-8000-000000000091'
  from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
select pg_temp.id(3, n), pg_temp.id(2, n), null, 'c1060000-0000-4000-8000-000000000001',
       '[audio]', 'file', 'inbound', now() - leido - interval '10 minutes'
  from casos;
insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence,
  to_sequence, dispatched_at, started_at, finished_at)
select pg_temp.id(5, n), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(2, n), 'act', 'done',
       0, (select max(message.message_sequence) from public.messages message
            where message.conversation_id = pg_temp.id(2, n)),
       now() - leido, now() - leido, now() - leido + interval '2 minutes'
  from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, external_status, metadata, created_at)
select pg_temp.id(4, n), pg_temp.id(2, n), 'c1060000-0000-4000-8000-000000000091',
       'c1060000-0000-4000-8000-000000000001', 'Hola, sí, se lo revisamos', 'text', 'outbound',
       -- La respuesta escrita en el chat lleva la llave del compositor (R-128).
       'delivered', jsonb_build_object('source', 'flutter_erp', 'client_message_id', 'temp-wa-' || n),
       now() - interval '30 minutes'
  from casos
 where escribio;
insert into public.mechanic_job_delivery_events (tenant_id, job_id, event_kind, occurred_at,
  recorded_at, actor_id, source, operation_key)
select 'c1060000-0000-4000-8000-000000000001', pg_temp.id(1, n), 'delivered', now() - entrega,
       now() - entrega, 'c1060000-0000-4000-8000-000000000091', 'status_transition', 'aldia-' || n
  from casos
 where entrega is not null;

insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, linked_job_id,
  created_by)
select pg_temp.id(6, n), 'c1060000-0000-4000-8000-000000000001', titulo, 'pending', 'task', 'team',
       pg_temp.id(1, n), 'c1060000-0000-4000-8000-000000000091'
  from casos
 where estado = 'applied';
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind,
  confidence, quote, reason, evidence_message_ids, payload, state, created_at, result)
select pg_temp.id(7, n), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(5, n),
       pg_temp.id(2, n), pg_temp.id(1, n), 'task', 'media',
       case when n = 9 then 'quiero hacer un reclamo, la cadena se cortó otra vez' else '[audio]' end, 'Mandó audios.',
       array[pg_temp.id(3, n)],
       jsonb_strip_nulls(jsonb_build_object('tarea_titulo', titulo, 'tarea_detalle', detalle, 'tarea_tipo', 'otra')),
       estado, now() - leido + interval '2 minutes',
       case when estado = 'applied'
         then jsonb_build_object('task_id', pg_temp.id(6, n)) else '{}'::jsonb end
  from casos;

-- 10: Claude la había dado por hecha y una persona la reabrió desde «Hoy».
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at, finished_at) values
  (pg_temp.id(8, 10), 'c1060000-0000-4000-8000-000000000001', 'job:' || pg_temp.id(1, 10), 'on', 'done', now(), now());
insert into public.agent_open_verdicts (tenant_id, check_id, item_kind, item_id, title, by_claude, verdict,
  proof, proof_at, applied_at, reopened_at) values
  ('c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 10), 'action', pg_temp.id(7, 10),
   'Mirar el freno de adelante antes de entregar la bici', true, 'done', 'Se revisó', now() - interval '90 minutes',
   now() - interval '80 minutes', now() - interval '70 minutes');
-- 13: la tarea se cerró y una persona la volvió a abrir.
update public.smart_tasks set status = 'completed' where id = pg_temp.id(6, 13);
update public.smart_tasks set status = 'pending' where id = pg_temp.id(6, 13);

select is(public.chat_review_settle_internal('c1060000-0000-4000-8000-000000000002'), 0,
  'la pasada de otro taller no toca nada de éste');
select lives_ok(
  $$select public.chat_review_settle_internal('c1060000-0000-4000-8000-000000000001')$$,
  'la pasada corre');
select lives_ok(
  $$select public.chat_review_settle_internal('c1060000-0000-4000-8000-000000000001')$$,
  'y una segunda también');

select is(
  coalesce(task.status, action.state) || ':'
    || coalesce(action.result->>'closed_reason', action.result->>'skip_reason', ''),
  casos.espera || ':' || coalesce(casos.motivo, ''),
  format('caso %s, «%s»', casos.n, casos.titulo))
  from casos
  join public.chat_review_actions action on action.id = pg_temp.id(7, casos.n)
  left join public.smart_tasks task on task.id = pg_temp.id(6, casos.n)
 order by casos.n;

-- ---------------------------------------------------------------------------
-- 3. Las tareas que Claude escribió directo para un trabajo
-- ---------------------------------------------------------------------------

create temporary table sueltas (
  n integer primary key, titulo text, de_persona boolean, privada boolean, anotada interval,
  entrega interval, espera text) on commit drop;
insert into sueltas values
  (21, 'Mirar el freno de adelante antes de entregar la bici', false, false, interval '2 hours', interval '1 hour', 'cancelled'),
  (22, 'Sumar los patines de freno al trabajo', false, false, interval '2 hours', interval '1 hour', 'cancelled'),
  -- Lo que anotó una persona lo mira Claude, con su prueba (sección 4).
  (23, 'Mirar el freno de adelante antes de entregar la bici', true, false, interval '2 hours', interval '1 hour', 'pending'),
  (24, 'Corregir la ficha de la bici', false, false, interval '2 hours', interval '1 hour', 'pending'),
  (25, 'Revisar el reclamo de la cadena', false, false, interval '2 hours', interval '1 hour', 'pending'),
  -- Se anotó después de entregarla: es para lo que viene.
  (26, 'Mirar el freno de adelante', false, false, interval '2 hours', interval '3 hours', 'pending'),
  (27, 'Mirar el freno de adelante', false, false, interval '2 hours', null, 'pending'),
  (28, 'Revisar el pago del trabajo', false, false, interval '2 hours', interval '1 hour', 'pending');

set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind,
  intake_kind, status, quotation_status, created_by)
select pg_temp.id(1, n), 'c1060000-0000-4000-8000-000000000001',
       'c1060000-0000-4000-8000-000000000011', 'PG-D' || n, 'quotation', 'quotation', 'bike',
       'EN_CURSO', 'pending', 'c1060000-0000-4000-8000-000000000091'
  from sueltas;
set local session_replication_role = origin;
insert into public.mechanic_job_delivery_events (tenant_id, job_id, event_kind, occurred_at,
  recorded_at, actor_id, source, operation_key)
select 'c1060000-0000-4000-8000-000000000001', pg_temp.id(1, n), 'delivered', now() - entrega,
       now() - entrega, 'c1060000-0000-4000-8000-000000000091', 'status_transition', 'aldia-' || n
  from sueltas
 where entrega is not null;
insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, linked_job_id,
  created_by, created_at, updated_at)
select pg_temp.id(6, n), 'c1060000-0000-4000-8000-000000000001', titulo, 'pending', 'task', 'team',
       pg_temp.id(1, n), case when de_persona then 'c1060000-0000-4000-8000-000000000091'::uuid end,
       now() - anotada, now() - anotada
  from sueltas;

select is(public.smart_task_settle_moot_internal('c1060000-0000-4000-8000-000000000002'), 0,
  'otro taller no toca las tareas de éste');
select is(public.smart_task_settle_moot_internal('c1060000-0000-4000-8000-000000000001', pg_temp.id(1, 24)), 0,
  'con un trabajo, mira sólo ese');
select lives_ok(
  $$select public.chat_review_settle_internal('c1060000-0000-4000-8000-000000000001')$$,
  'la pasada de cada cinco minutos también las mira');
select is((select task.status from public.smart_tasks task where task.id = pg_temp.id(6, sueltas.n)),
          sueltas.espera, format('tarea %s, «%s»', sueltas.n, sueltas.titulo))
  from sueltas
 order by sueltas.n;
select ok((select task.cancelled_at is not null and task.cancelled_by is null
             from public.smart_tasks task where task.id = pg_temp.id(6, 21)),
  'queda descartada, con la hora y sin una persona que la descartara');
select is((select count(*)::integer from public.smart_task_events event
            where event.task_id = pg_temp.id(6, 21) and event.event_type = 'cancelled'), 1,
  'y en la historia de la tarea');
select is(public.smart_task_settle_moot_internal('c1060000-0000-4000-8000-000000000001'), 0,
  'una segunda pasada no encuentra nada más');

-- Una persona la vuelve a abrir: se queda abierta, por más pasadas que haya.
update public.smart_tasks set status = 'pending' where id = pg_temp.id(6, 21);
select is(public.smart_task_settle_moot_internal('c1060000-0000-4000-8000-000000000001'), 0,
  'la tarea que una persona reabrió no vuelve a caer');
select lives_ok(
  $$select public.chat_review_settle_internal('c1060000-0000-4000-8000-000000000001')$$,
  'ni con la pasada de cada cinco minutos');
select is((select status from public.smart_tasks where id = pg_temp.id(6, 21)), 'pending', 'y sigue abierta');

-- ---------------------------------------------------------------------------
-- 4. Lo que Claude vio hecho, también si lo anotó una persona
-- ---------------------------------------------------------------------------

insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, created_by,
  created_at, updated_at) values
  (pg_temp.id(6, 31), 'c1060000-0000-4000-8000-000000000001', 'Conseguir cámaras 20 para BMX',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 32), 'c1060000-0000-4000-8000-000000000001', 'Traer pastillas de freno',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 33), 'c1060000-0000-4000-8000-000000000001', 'Resolver la garantía del freno',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 34), 'c1060000-0000-4000-8000-000000000001', 'Hacer el trabajo de la Phoenix',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 35), 'c1060000-0000-4000-8000-000000000001', 'Prueba de comentarios',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 36), 'c1060000-0000-4000-8000-000000000001', 'Ordenar la repisa de cámaras',
   'in_progress', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 37), 'c1060000-0000-4000-8000-000000000001', 'Traer bielas izquierdas',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days'),
  (pg_temp.id(6, 38), 'c1060000-0000-4000-8000-000000000001', 'Comprar llave allen',
   'pending', 'task', 'team', 'c1060000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days');
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at, started_at, finished_at)
select pg_temp.id(8, n), 'c1060000-0000-4000-8000-000000000001', 'task:' || pg_temp.id(6, 30 + n), 'on', 'done',
       now() - interval '1 hour', now() - interval '1 hour', now() - interval '1 hour'
  from generate_series(1, 9) n;
-- La de las pastillas ya se había dado por hecha una vez y una persona la reabrió.
insert into public.agent_open_verdicts (id, tenant_id, check_id, item_kind, item_id, title, by_claude,
  verdict, proof, proof_at, applied_at, reopened_at, created_at) values
  (pg_temp.id(9, 2), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 9), 'task', pg_temp.id(6, 32),
   'Traer pastillas de freno', false, 'done', 'Se compraron', now() - interval '2 days',
   now() - interval '2 days', now() - interval '1 day', now() - interval '2 days');
insert into public.agent_open_verdicts (id, tenant_id, check_id, item_kind, item_id, title, by_claude,
  verdict, proof, proof_at) values
  (pg_temp.id(9, 1), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 1), 'task', pg_temp.id(6, 31),
   'Conseguir cámaras 20 para BMX', false, 'done', 'Se compraron 4 cámaras 20"', now() - interval '3 days'),
  (pg_temp.id(9, 3), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 2), 'task', pg_temp.id(6, 32),
   'Traer pastillas de freno', false, 'done', 'Se compraron', now() - interval '1 hour'),
  (pg_temp.id(9, 4), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 3), 'task', pg_temp.id(6, 33),
   'Resolver la garantía del freno', false, 'done', 'Se cambió el caliper', now() - interval '1 hour'),
  (pg_temp.id(9, 5), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 4), 'task', pg_temp.id(6, 34),
   'Hacer el trabajo de la Phoenix', false, 'gone', 'El trabajo ya estaba finalizado', now() - interval '5 days'),
  -- Sin un dato con hora, lo que anotó una persona no se cierra: queda «visto».
  (pg_temp.id(9, 6), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 5), 'task', pg_temp.id(6, 35),
   'Prueba de comentarios', false, 'gone', 'Es una prueba', null),
  -- Alguien la tiene en curso: sigue siendo suya.
  (pg_temp.id(9, 7), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 6), 'task', pg_temp.id(6, 36),
   'Ordenar la repisa de cámaras', false, 'done', 'Se ve ordenada', now() - interval '2 hours'),
  -- Se juzgó con otro título.
  (pg_temp.id(9, 8), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 7), 'task', pg_temp.id(6, 37),
   'Traer bielas', false, 'done', 'Se compraron bielas', now() - interval '2 hours'),
  (pg_temp.id(9, 9), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 8), 'task', pg_temp.id(6, 38),
   'Comprar llave allen', false, 'done', 'Se compró una llave', now() - interval '2 hours');
-- La de la llave se cambió después de que Claude la mirara.
update public.smart_tasks set description = 'La de 4 mm, la otra sirve' where id = pg_temp.id(6, 38);

select is(public.agent_open_apply_internal(pg_temp.id(9, 1)), true, 'lo que anotó una persona y se vio hecho se cierra');
select is((select status from public.smart_tasks where id = pg_temp.id(6, 31)), 'completed', 'como hecho');
select is(public.agent_open_apply_internal(pg_temp.id(9, 5)), true, 'lo que ya no corresponde también, con su dato');
select is((select status from public.smart_tasks where id = pg_temp.id(6, 34)), 'cancelled', 'como descartado');
select is(public.agent_open_apply_internal(pg_temp.id(9, 3)), false, 'lo que una persona ya reabrió no se vuelve a cerrar');
select is(public.agent_open_apply_internal(pg_temp.id(9, 4)), false, 'una garantía la cierra una persona');
select is(public.agent_open_apply_internal(pg_temp.id(9, 6)), false, 'sin un dato con hora no se cierra lo de una persona');
select is(public.agent_open_apply_internal(pg_temp.id(9, 7)), false, 'lo que alguien tiene en curso tampoco');
select is(public.agent_open_apply_internal(pg_temp.id(9, 8)), false, 'ni lo que se juzgó con otro título');
select is(public.agent_open_apply_internal(pg_temp.id(9, 9)), false, 'ni lo que alguien cambió después de que se miró');
select is((select array_agg(status order by id) from public.smart_tasks
            where id in (pg_temp.id(6, 32), pg_temp.id(6, 33), pg_temp.id(6, 35), pg_temp.id(6, 36), pg_temp.id(6, 37), pg_temp.id(6, 38))),
  array['pending', 'pending', 'pending', 'in_progress', 'pending', 'pending'], 'y todas esas siguen en la lista');
select is(public.agent_open_apply_internal(pg_temp.id(9, 1)), false, 'un veredicto se aplica una sola vez');

-- Se vuelve a abrir desde «Hoy», como lo demás, y ahí se queda.
create function pg_temp.as_staff(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user::text, true) $$;
select pg_temp.as_staff('c1060000-0000-4000-8000-000000000091');
select lives_ok($$ select public.agent_open_reopen_v1('c1060000-0000-4000-8009-000000000001') $$, 'una persona dice que no estaba hecho');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select is((select status from public.smart_tasks where id = pg_temp.id(6, 31)), 'pending', 'y la tarea vuelve');
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at, started_at, finished_at) values
  (pg_temp.id(8, 20), 'c1060000-0000-4000-8000-000000000001', 'task:' || pg_temp.id(6, 31), 'on', 'done',
   now(), clock_timestamp(), clock_timestamp());
insert into public.agent_open_verdicts (id, tenant_id, check_id, item_kind, item_id, title, by_claude,
  verdict, proof, proof_at) values
  (pg_temp.id(9, 20), 'c1060000-0000-4000-8000-000000000001', pg_temp.id(8, 20), 'task', pg_temp.id(6, 31),
   'Conseguir cámaras 20 para BMX', false, 'done', 'Se compraron 4 cámaras 20"', now() - interval '3 days');
select is(public.agent_open_apply_internal(pg_temp.id(9, 20)), false, 'y otra revisión no la vuelve a cerrar');

select * from finish();
rollback;
