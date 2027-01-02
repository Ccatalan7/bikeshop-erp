begin;
select no_plan();

-- «Hoy» (20261216150000, 20261216220000, 20261216230000 y 20261217040000): qué sale, en qué orden, qué se
-- da por hecho y qué no. El paso que dice el chat va en the_table_follows_the_chat.sql. Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Quién puede qué.
select is((select string_agg(t || ' ' || r || ' ' || p, ', ' order by t, r, p)
     from unnest(array['agent_today_items', 'agent_today_marks', 'customer_visits']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege(r, 'public.' || t, p)), null, 'las tablas no se tocan desde afuera');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['save_chat_review_visits(uuid, jsonb)', 'agent_today_is_question_internal(text)',
       'agent_today_title_internal(text, jsonb)', 'agent_today_owner_internal(uuid)',
       'agent_today_rhythm_internal(uuid, timestamptz)', 'agent_today_chats_internal(uuid, timestamptz)',
       'agent_today_work_internal(uuid, uuid, timestamptz)', 'agent_today_orders_internal(uuid, uuid, timestamptz)',
       'agent_today_tasks_internal(uuid, uuid, timestamptz)', 'agent_today_list_internal(uuid, uuid, timestamptz)',
       'agent_today_v1()', 'agent_today_mark_v1(text, text, text, timestamptz, text)',
       'agent_today_rows_internal(uuid, uuid, timestamptz)', 'agent_today_line_internal(text, jsonb, timestamptz, text)',
       'agent_today_ago_internal(timestamptz, timestamptz, text)', 'agent_today_visit_internal(jsonb, timestamptz, text)',
       'agent_money_internal(numeric)', 'assistant_list_today_v1(integer)', 'assistant_shop_clock_v1()']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'agent_today_mark_v1(text, text, text, timestamptz, text): authenticated, agent_today_v1(): authenticated, assistant_list_today_v1(integer): authenticated, assistant_shop_clock_v1(): authenticated, save_chat_review_visits(uuid, jsonb): service_role',
  'el equipo lee y marca; las visitas las guarda sólo el lector de chats');

-- 2. Qué mensaje espera respuesta.
select is((select string_agg(t, ' | ') from unnest(array['Muchas gracias!!', 'ok', 'Ya, perfecto. Gracias', '👍', '', 'Dale, buenísimo',
    'gracias, ¿a qué hora cierran?', 'Hola', 'Ok, entonces paso el lunes', 'Contenido adjunto recibido']) t
    where public.agent_today_is_question_internal(t)),
  'gracias, ¿a qué hora cierran? | Hola | Ok, entonces paso el lunes | Contenido adjunto recibido',
  'un gracias, un ok y un emoji no esperan a nadie');

-- 3. Un taller.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7d0000-0000-4000-8000-000000000001', 'Taller Hoy', 'hoy@example.invalid', 'America/Santiago', true),
  ('5e7d0000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-hoy@example.invalid', 'America/Santiago', true);
-- El reloj es el de hoy y hoy puede ser feriado: el 25 de diciembre dejó esta prueba en rojo.
delete from public.workshop_calendar_days where tenant_id::text like '5e7d0000-%';
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e7d0000-0000-4000-8000-000000000091', 'equipo-hoy@example.invalid'),
               ('5e7d0000-0000-4000-8000-000000000092', 'duena-hoy@example.invalid'),
               ('5e7d0000-0000-4000-8000-000000000093', 'vecino-hoy@example.invalid'),
               ('5e7d0000-0000-4000-8000-000000000094', 'cliente-hoy@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e7d0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7d0000-0000-4000-8000-000000000091', '5e7d0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7d0000-0000-4000-8000-000000000092', '5e7d0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7d0000-0000-4000-8000-000000000093', '5e7d0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('5e7d0000-0000-4000-8000-000000000021', '5e7d0000-0000-4000-8000-000000000001', 'hoy-telefono', 'Taller', true);
insert into public.website_settings (tenant_id, key, value)
select '5e7d0000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d
on conflict do nothing;
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select '5e7d0000-0000-4000-8000-000000000001', v.name, v.code, 'in_progress', v.sort_order, false, true
from (values ('COMENZAR', 'COMENZAR', 9), ('Contactar', 'CONTACTAR', 10), ('En Pausa', 'EN_PAUSA', 11))
  as v(name, code, sort_order);

insert into public.customers (id, tenant_id, name, phone, is_active)
select ('5e7d0000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, '5e7d0000-0000-4000-8000-000000000001',
       'Persona ' || n, '+56 9 1000 00' || lpad(n::text, 2, '0'), true
  from generate_series(1, 22) n;
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select ('5e7d0000-0000-4000-8000-0000000003' || lpad(n::text, 2, '0'))::uuid, '5e7d0000-0000-4000-8000-000000000001',
       ('5e7d0000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'Marca', 'Modelo ' || n
  from generate_series(1, 9) n;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
select ('5e7d0000-0000-4000-8000-0000000002' || lpad(v.n::text, 2, '0'))::uuid, '5e7d0000-0000-4000-8000-000000000001',
       'PG-H-' || v.n, ('5e7d0000-0000-4000-8000-0000000001' || lpad(v.n::text, 2, '0'))::uuid,
       ('5e7d0000-0000-4000-8000-0000000003' || lpad(v.n::text, 2, '0'))::uuid, v.kind,
       case when v.kind = 'quotation' then 'pending' end,
       case when v.kind = 'quotation' then now() + interval '10 days' end, v.code,
       (select id from public.job_statuses s where s.tenant_id = '5e7d0000-0000-4000-8000-000000000001' and upper(s.code) = v.code limit 1),
       'NORMAL', 'Mantención', v.total, '5e7d0000-0000-4000-8000-000000000091'
  from (values (1, 'service', 'FINALIZADO', 73000::numeric), (2, 'service', 'EN_CURSO', 12000),
               (3, 'quotation', 'DIAGNOSTICO', 55000), (4, 'service', 'EN_CURSO', 20000),
               (5, 'service', 'COMENZAR', 18000), (6, 'service', 'FINALIZADO', 30000),
               (7, 'service', 'EN_PAUSA', 9000), (8, 'quotation', 'PENDIENTE', 0),
               (9, 'service', 'COMENZAR', 15000)) v(n, kind, code, total);
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select j.tenant_id, j.id, 'Servicio', 'service', 1, v.total, v.total, 'none'
  from (values (1, 73000::numeric), (2, 12000), (3, 55000), (4, 20000), (5, 18000), (6, 30000), (7, 9000), (9, 15000)) v(n, total)
  join public.mechanic_jobs j on j.tenant_id = '5e7d0000-0000-4000-8000-000000000001' and j.job_number = 'PG-H-' || v.n;

set local session_replication_role = replica;
update public.mechanic_jobs set status_updated_at = now() - interval '2 hours', deadline = null,
       created_at = now() - interval '3 days' where tenant_id = '5e7d0000-0000-4000-8000-000000000001';
update public.mechanic_jobs set status_updated_at = now() - interval '9 days', completed_at = now() - interval '9 days',
       created_at = now() - interval '12 days' where job_number in ('PG-H-6', 'PG-H-7') and tenant_id = '5e7d0000-0000-4000-8000-000000000001';
-- La 9 se prometió para dentro de un rato; la 2 está en curso.
update public.mechanic_jobs set deadline = now() + interval '3 hours'
 where job_number = 'PG-H-9' and tenant_id = '5e7d0000-0000-4000-8000-000000000001';

-- Conversaciones: 'n' es la persona; 10 en adelante no tienen trabajo.
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
select ('5e7d0000-0000-4000-8000-0000000004' || lpad(n::text, 2, '0'))::uuid, '5e7d0000-0000-4000-8000-000000000001',
       'support', case when n = 13 then 'instagram' else 'whatsapp' end, 'Chat ' || n, 'active',
       '5e7d0000-0000-4000-8000-000000000091', case when n in (17, 21) then 'supplier' else 'customer' end, now()
  from unnest(array[1, 3, 4, 5, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22]) n;
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, supplier_contact_id,
  external_wa_id, external_phone_number, contact_name, last_inbound_at)
select '5e7d0000-0000-4000-8000-000000000001', c.id, '5e7d0000-0000-4000-8000-000000000021',
       case when c.counterparty_type = 'customer' then ('5e7d0000-0000-4000-8000-0000000001' || right(c.id::text, 2))::uuid end,
       case when right(c.id::text, 2) = '21' then '5e7d0000-0000-4000-8000-000000000521'::uuid
            when right(c.id::text, 2) = '17' then '5e7d0000-0000-4000-8000-000000000517'::uuid end,
       '5691000' || right(c.id::text, 2), '5691000' || right(c.id::text, 2), 'Chat ' || right(c.id::text, 2), now()
  from public.conversations c where c.tenant_id = '5e7d0000-0000-4000-8000-000000000001' and c.channel = 'whatsapp';
insert into public.meta_conversation_bindings (tenant_id, channel_id, conversation_id, external_user_id, contact_name)
values ('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000022',
  '5e7d0000-0000-4000-8000-000000000413', 'ig-13', 'Persona de Instagram');
create temp table dicho (orden serial, chat integer, dir text, texto text, hace interval, meta jsonb, tipo text) on commit drop;
insert into dicho (chat, dir, texto, hace, meta, tipo) values
  (1, 'inbound', 'Perfecto, paso más tarde', '5 hours', '{}', 'text'),
  (1, 'outbound', 'Lo esperamos', '4 hours', '{"client_message_id": "temp-wa-1"}', 'text'),
  (3, 'outbound', 'Le mando el presupuesto', '5 hours', '{"client_message_id": "temp-wa-3"}', 'text'),
  (4, 'inbound', 'Agréguele el caliper por 10 mil', '6 hours', '{}', 'text'),
  (5, 'inbound', '¿Cómo va mi bici?', '7 hours', '{}', 'text'),
  (5, 'inbound', '¿Y el cambio trasero?', '6 hours', '{}', 'text'),
  (10, 'inbound', '¿Tienen cámaras 29?', '30 hours', '{}', 'text'),
  (11, 'inbound', '¿Tienen cascos?', '29 hours', '{}', 'text'),
  (11, 'outbound', 'Sí, desde 20 mil', '28 hours', '{"client_message_id": "temp-wa-11"}', 'text'),
  (12, 'inbound', '¿Puedo llevar otra bici?', '27 hours', '{}', 'text'),
  (12, 'outbound', 'Su bici está lista', '26 hours', '{"source": "workshop_notice"}', 'text'),
  (13, 'inbound', 'Hola, ¿hacen mantención de horquilla?', '25 hours', '{}', 'text'),
  (14, 'inbound', '¿Cuánto sale el cambio de cadena?', '12 hours', '{}', 'text'),
  (14, 'outbound', 'El equipo le responde mañana', '12 hours', '{"source": "claude_after_hours"}', 'text'),
  (15, 'inbound', '¿A qué hora abren?', '12 hours', '{}', 'text'),
  (15, 'outbound', 'Abrimos a las 10:30', '12 hours', '{"source": "claude_after_hours"}', 'text'),
  (16, 'inbound', 'Mi vecino también quiere llevar la suya', '20 hours', '{}', 'text'),
  (17, 'inbound', 'Le mando la lista nueva', '20 hours', '{}', 'text'),
  (18, 'inbound', '¿Venden usadas?', '20 hours', '{}', 'text'),
  (19, 'inbound', '¿Arreglan sillas de ruedas?', '10 hours', '{}', 'text'),
  (19, 'inbound', 'Muchas gracias!', '9 hours', '{}', 'text'),
  (20, 'inbound', 'Muchas gracias!', '9 hours', '{}', 'text'),
  (22, 'inbound', '¿Siguen ahí?', '7 days', '{}', 'text'),
  (21, 'inbound', 'Queda en $84.500, puede transferir', '20 hours', '{}', 'text');
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
select ('5e7d0000-0000-4000-8000-0000000004' || lpad(d.chat::text, 2, '0'))::uuid,
       case when d.dir = 'outbound' then '5e7d0000-0000-4000-8000-000000000091'::uuid end,
       '5e7d0000-0000-4000-8000-000000000001', d.texto, d.tipo, d.dir, d.meta, now() - d.hace
  from dicho d order by d.orden;
update public.conversations set resolved_at = now() - interval '1 hour' where id = '5e7d0000-0000-4000-8000-000000000418';
-- Claude leyó la 16 y no dejó nada; en la 4 leyó unas líneas que faltan; la 9
-- no conversa.
insert into public.chat_reviews (id, tenant_id, conversation_id, state, to_sequence, finished_at)
select ('5e7d0000-0000-4000-8000-0000000006' || lpad(n::text, 2, '0'))::uuid, '5e7d0000-0000-4000-8000-000000000001',
       ('5e7d0000-0000-4000-8000-0000000004' || lpad(n::text, 2, '0'))::uuid, 'done',
       (select max(m.message_sequence) from public.messages m
         where m.conversation_id = ('5e7d0000-0000-4000-8000-0000000004' || lpad(n::text, 2, '0'))::uuid), now()
  from unnest(array[1, 4, 16, 19]) n;
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason,
  evidence_message_ids, payload) values
  ('5e7d0000-0000-4000-8000-000000000704', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000604',
   '5e7d0000-0000-4000-8000-000000000404', '5e7d0000-0000-4000-8000-000000000204', 'task', 'media', 'por 10 mil', 'Falta en las líneas',
   array[gen_random_uuid()], '{"tarea_titulo": "Agregar el caliper", "tarea_tipo": "adicional", "lineas": [{"nombre": "Caliper", "precio": 10000}]}'),
  ('5e7d0000-0000-4000-8000-000000000719', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000619',
   '5e7d0000-0000-4000-8000-000000000419', null, 'task', 'alta', 'sillas de ruedas', 'Quedó sin respuesta',
   array[gen_random_uuid()], '{"tarea_titulo": "Responder si se arreglan sillas", "tarea_tipo": "otra", "lineas": []}');
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence,
  to_sequence, state, kind, reply_text, sent_at)
select '5e7d0000-0000-4000-8000-000000000001', c.id, 'whatsapp', 'on', now(), now(), 0,
       (select max(m.message_sequence) from public.messages m where m.conversation_id = c.id and m.message_direction = 'inbound'),
       'sent', case when right(c.id::text, 2) = '14' then 'persona' else 'horario' end, 'Respuesta', now() - interval '12 hours'
  from public.conversations c where c.id in ('5e7d0000-0000-4000-8000-000000000414', '5e7d0000-0000-4000-8000-000000000415');

-- Pedidos a proveedores: uno llegó ayer, otro pide que le transfieran y ya
-- viene, y otro ya tiene su comprobante.
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('5e7d0000-0000-4000-8000-000000000501', '5e7d0000-0000-4000-8000-000000000001', 'Proveedor Norte', true),
  ('5e7d0000-0000-4000-8000-000000000502', '5e7d0000-0000-4000-8000-000000000001', 'Proveedor Sur', true);
insert into public.supplier_contacts (id, tenant_id, supplier_id, name) values
  ('5e7d0000-0000-4000-8000-000000000521', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000501', 'Ventas Norte'),
  ('5e7d0000-0000-4000-8000-000000000517', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000502', 'Ventas Sur');
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  ('5e7d0000-0000-4000-8000-000000000531', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000501', 'portal', 'N-1', now() - interval '2 days', 84500, 'none'),
  ('5e7d0000-0000-4000-8000-000000000532', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000502', 'mail', 'S-1', now() - interval '4 days', 31000, 'none');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  ('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000501', '5e7d0000-0000-4000-8000-000000000531', 'shipped', now() - interval '3 hours', 'mail', 'h1', '{"freight_order": "1", "carrier": "Transporte", "due": 7000}'),
  ('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000502', '5e7d0000-0000-4000-8000-000000000532', 'delivered', now() - interval '1 day', 'mail', 'h2', '{"freight_order": "2", "carrier": "Transporte"}');

-- La web: un pedido pagado, uno sin pagar, uno de prueba, y un precio por
-- confirmar.
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, total, status, payment_status,
  delivery_type, paid_at, is_test) values
  ('5e7d0000-0000-4000-8000-000000000801', '5e7d0000-0000-4000-8000-000000000001', 'WEB-1', 'w1@example.invalid', 'Persona Web', 22000, 'confirmed', 'paid', 'pickup', now() - interval '5 hours', false),
  ('5e7d0000-0000-4000-8000-000000000802', '5e7d0000-0000-4000-8000-000000000001', 'WEB-2', 'w2@example.invalid', 'Persona Web', 22000, 'pending', 'pending', 'pickup', null, false),
  ('5e7d0000-0000-4000-8000-000000000803', '5e7d0000-0000-4000-8000-000000000001', 'WEB-3', 'w3@example.invalid', 'Persona Web', 22000, 'confirmed', 'paid', 'pickup', now(), true);
insert into public.customer_quotes (id, tenant_id, quote_number, status, source, customer_name, customer_email, requested_at, notify_email, notify_whatsapp) values
  ('5e7d0000-0000-4000-8000-000000000811', '5e7d0000-0000-4000-8000-000000000001', 'COT-H-1', 'confirming', 'web', 'Persona Web', 'w4@example.invalid', now() - interval '1 day', true, false);

insert into public.smart_tasks (id, tenant_id, title, status, priority, due_date, created_by, assigned_to, visibility, created_at) values
  ('5e7d0000-0000-4000-8000-000000000901', '5e7d0000-0000-4000-8000-000000000001', 'Vence hoy', 'pending', 'normal', now() + interval '1 hour', '5e7d0000-0000-4000-8000-000000000091', null, 'team', now()),
  ('5e7d0000-0000-4000-8000-000000000902', '5e7d0000-0000-4000-8000-000000000001', 'Venció hace dos semanas', 'pending', 'normal', now() - interval '14 days', '5e7d0000-0000-4000-8000-000000000091', null, 'team', now() - interval '20 days'),
  ('5e7d0000-0000-4000-8000-000000000903', '5e7d0000-0000-4000-8000-000000000001', 'De hace meses', 'pending', 'normal', null, '5e7d0000-0000-4000-8000-000000000091', null, 'team', now() - interval '90 days'),
  ('5e7d0000-0000-4000-8000-000000000904', '5e7d0000-0000-4000-8000-000000000001', 'Privada de la dueña', 'pending', 'normal', now(), '5e7d0000-0000-4000-8000-000000000092', null, 'private', now()),
  ('5e7d0000-0000-4000-8000-000000000905', '5e7d0000-0000-4000-8000-000000000001', 'Terminada', 'completed', 'normal', now(), '5e7d0000-0000-4000-8000-000000000091', null, 'team', now());
insert into public.shop_manual_questions (tenant_id, area, question, priority)
select '5e7d0000-0000-4000-8000-000000000001', 'taller', '¿Pregunta número ' || n || ' del manual?', n from generate_series(1, 5) n;
set local session_replication_role = origin;

-- 4. Quién quedó de venir: lo guarda el lector de chats.
select throws_ok($$select public.save_chat_review_visits('5e7d0000-0000-4000-8000-000000000601', '[]')$$, '42501',
  null, 'sin el rol del servidor no se guarda');
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
create temp table visita on commit drop as
select to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') as hoy,
       to_char((now() + interval '2 days') at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') as pasado,
       to_char((now() - interval '3 days') at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') as antes,
       (select m.id from public.messages m where m.conversation_id = '5e7d0000-0000-4000-8000-000000000401' and m.message_direction = 'inbound') as mensaje;
select is(public.save_chat_review_visits('5e7d0000-0000-4000-8000-000000000601',
  (select jsonb_build_array(jsonb_build_object('trabajo', 'PG-H-1', 'motivo', 'retirar', 'desde', pasado, 'hasta', pasado,
     'cita', 'paso más tarde', 'mensaje', mensaje)) from visita)), 1, 'una visita para otro día');
select is(public.save_chat_review_visits('5e7d0000-0000-4000-8000-000000000601',
  (select jsonb_build_array(
     jsonb_build_object('trabajo', 'PG-H-1', 'motivo', 'retirar', 'desde', hoy, 'hasta', hoy, 'cita', 'paso más tarde', 'mensaje', mensaje),
     jsonb_build_object('trabajo', '', 'motivo', 'retirar', 'desde', antes, 'hasta', antes, 'cita', 'ya pasó', 'mensaje', mensaje),
     jsonb_build_object('trabajo', '', 'motivo', 'retirar', 'desde', 'mañana', 'hasta', '', 'cita', 'sin fecha', 'mensaje', mensaje),
     jsonb_build_object('trabajo', '', 'motivo', 'retirar', 'desde', hoy, 'hasta', hoy, 'cita', 'otro chat', 'mensaje', gen_random_uuid())) from visita)), 1,
  'la lectura más nueva trae la buena y se salta lo que no prueba');
select is((select string_agg(v.purpose || ' ' || (v.replaced_at is null) || ' ' || (v.job_id is not null), ', ' order by v.created_at)
             from public.customer_visits v where v.tenant_id = '5e7d0000-0000-4000-8000-000000000001'),
  'pickup false true, pickup true true', 'y reemplaza a la anterior');
select is(public.save_chat_review_visits('5e7d0000-0000-4000-8000-000000000601', '{"no": "es lista"}'), 0, 'un dato malo no lanza');
insert into public.customer_visits (tenant_id, conversation_id, customer_id, job_id, purpose, expected_from, expected_to, said, said_at) values
  ('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000401', '5e7d0000-0000-4000-8000-000000000101', '5e7d0000-0000-4000-8000-000000000201', 'pickup', now(), now(), 'paso más tarde', now() - interval '5 hours'),
  ('5e7d0000-0000-4000-8000-000000000001', null, '5e7d0000-0000-4000-8000-000000000122', null, 'dropoff', now(), now(), 'se la dejo hoy', now() - interval '5 hours');
select set_config('request.jwt.claims', '{}', true);

-- 5. Lo que ve el equipo.
select throws_ok($$select public.agent_today_v1()$$, '42501', 'agent_today_forbidden', 'sin sesión, nada');
select set_config('request.jwt.claims', '{"sub": "5e7d0000-0000-4000-8000-000000000094", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7d0000-0000-4000-8000-000000000094', true);
select throws_ok($$select public.agent_today_v1()$$, '42501', 'agent_today_forbidden', 'quien no es del equipo, nada');
select throws_ok($$select public.assistant_list_today_v1(20)$$, '42501', null, 'tampoco por el asistente');
select set_config('request.jwt.claims', '{"sub": "5e7d0000-0000-4000-8000-000000000093", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7d0000-0000-4000-8000-000000000093', true);
select is(public.agent_today_v1()->'items', '[]'::jsonb, 'el taller vecino no ve nada de este');
select is(public.assistant_list_today_v1(20)->>'status', 'verifiedEmpty', 'ni se lo cuenta el asistente');

select set_config('request.jwt.claims', '{"sub": "5e7d0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7d0000-0000-4000-8000-000000000091', true);
-- La caja ya se contó: cerca del cierre saldría otra fila, y esta prueba se corre
-- a cualquier hora (lo suyo está en the_cash_is_counted.sql).
insert into public.cash_counts (tenant_id, cash_account_id, counted, expected, operation_key)
select '5e7d0000-0000-4000-8000-000000000001', public.tenant_cash_account_internal('5e7d0000-0000-4000-8000-000000000001'), 0, 0, 'hoy:contada';

create temp view vista as
select i, i->>'key' as k, i->>'kind' as kind, i->>'group' as grp,
       coalesce(i#>>'{job,number}', i#>>'{web,number}', i#>>'{order,ref}', i#>>'{task,title}', i#>>'{customer,name}', i->>'count') as what
  from jsonb_array_elements(public.agent_today_v1()->'items') i;
create temp table dia on commit drop as select row_number() over () as n, vista.* from vista;

select is((select string_agg(kind || ' ' || what, ' | ' order by n) from dia where grp = 'first'),
  'order_pay N-1 | web_prepare WEB-1 | chat_reply Persona 14 | job_lines PG-H-4 | web_quote COT-H-1 | job_reply PG-H-5 | '
  || 'chat_reply Persona 10 | chat_reply Persona 12 | chat_reply Persona de Instagram | chat_reply Persona 19 | job_quote PG-H-3 | order_enter S-1 | task Vence hoy',
  'primero: pagar lo que pidieron, el pedido web pagado, lo que Claude prometió, lo acordado, la cotización, quien espera, el presupuesto, la caja, la tarea');
select is((select string_agg(kind || ' ' || what, ' | ' order by kind, what) from dia where grp = 'pickup'),
  'job_pickup PG-H-1 | visit Persona 22', 'quién viene hoy: por su trabajo, y quien trae una bici');
select is((select string_agg(kind || ' ' || what, ' | ' order by n) from dia where grp = 'workshop'),
  'job_workshop PG-H-9 | job_workshop PG-H-2 | job_diagnose PG-H-8', 'en el taller: la prometida, la que está en curso y la por diagnosticar');
select is((select string_agg(kind || ' ' || what, ' | ' order by n) from dia where grp = 'calm'),
  'job_unclaimed PG-H-6 | job_paused PG-H-7 | task Venció hace dos semanas | questions 3 | tasks_old 1',
  'con calma: lo abandonado, lo viejo, y tres preguntas');
select is((select string_agg(kind || ' ' || what, ' | ' order by n) from dia where grp = 'coming'), 'order_coming N-1', 'y lo que viene');
select is((select count(*)::integer - count(distinct i#>>'{job,id}')::integer from dia where i ? 'job'), 0, 'un trabajo sale una sola vez');
select is((select (i#>>'{chat,text}') || ' · ' || (i->>'key') from dia where kind = 'job_reply'),
  '¿Y el cambio trasero? · job:5e7d0000-0000-4000-8000-000000000205:reply:0',
  'dos preguntas seguidas son una sola cosa, con la última a la vista');
select is((select i#>>'{visit,said}' from dia where kind = 'job_pickup'), 'paso más tarde', 'con lo que dijo el cliente');
select is((select i#>>'{order,due}' from dia where kind = 'order_coming'), '7000', 'y el flete por pagar al recibir');
select is((select jsonb_array_length(i#>'{ask,lines}') from dia where kind = 'job_lines'), 1, 'las líneas vienen listas para confirmar');
select ok((select public.agent_today_v1()#>>'{hours,opens_at}') is not null, 'con el horario de hoy');

-- El asistente lee la misma lista (20261216220000), en renglones cortos.
create temp view leido as
select t.n, t.i->>'part' as part, t.i->>'what' as what
  from jsonb_array_elements(public.assistant_list_today_v1(20)->'items') with ordinality t(i, n);
select is((select string_agg(part, ', ' order by n) from leido),
  (select string_agg(case grp when 'first' then 'no espera' when 'pickup' then 'vienen hoy' when 'workshop' then 'en el taller'
                              when 'calm' then 'con calma' else 'en camino' end, ', ' order by n) from dia where n <= 20),
  'el asistente lee las mismas cosas y en el mismo orden que la pantalla');
select is((select (r->>'resultCount') || ' de ' || (r->>'totalMatches') || ' ' || (r->>'hasMore') from public.assistant_list_today_v1(20) r),
  '20 de 24 true', 'y sabe que hay más');
select is((select string_agg(regexp_replace(regexp_replace(what, '(viene|quedó de venir) hoy[^·]*[^· ]|(viene|quedó de venir) hoy', 'VISITA'),
                                            '(hoy|ayer) [0-9:]{5}|hace 2 días', 'RECIÉN', 'g'), E'\n' order by n) from leido where n <= 18),
$renglones$Transferir a Proveedor Norte · $84.500
Preparar el pedido web de Persona
Responderle a Persona · escribió RECIÉN
Agregar el caliper · Marca Modelo 4 · PG-H-4 · suma $10.000
Confirmarle el precio a Persona
Responderle a Persona · Marca Modelo 5 · PG-H-5 · escribió RECIÉN · $18.000
Responderle a Persona · escribió RECIÉN
Responderle a Persona · escribió RECIÉN
Responderle a Persona · escribió RECIÉN
Responder si se arreglan sillas · escribió RECIÉN
Enviar el presupuesto a Persona · Marca Modelo 3 · PG-H-3 · $55.000
Ingresar la caja de Proveedor Sur · $31.000
Tarea: Vence hoy
Persona retira su bicicleta · Marca Modelo 1 · PG-H-1 · VISITA · debe $73.000
Persona trae su bicicleta · VISITA
Empezar la de Persona · Marca Modelo 9 · PG-H-9 · RECIÉN · $15.000
Terminar la de Persona · Marca Modelo 2 · PG-H-2 · RECIÉN · $12.000
Diagnosticar la de Persona · Marca Modelo 8 · PG-H-8 · RECIÉN$renglones$, 'cada cosa en un renglón: qué hacer, con quién y lo que apura');
select throws_ok($$select public.assistant_list_today_v1(21)$$, '22023', null, 'con un tope');
-- El reloj del taller: qué día es, la hora a la media hora y cuándo abre.
select matches(public.assistant_shop_clock_v1()->>'today', '^(domingo|lunes|martes|miércoles|jueves|viernes|sábado) [0-9]{2}-[0-9]{2}-[0-9]{4}$', 'sabe qué día es');
select matches(public.assistant_shop_clock_v1()->>'time', '^[0-2][0-9]:(00|30)$', 'y la hora, sin cambiar a cada minuto');
select is((select count(*)::integer from jsonb_array_elements_text(public.assistant_shop_clock_v1()->'open') d
            where d !~ '^(domingo|lunes|martes|miércoles|jueves|viernes|sábado) [0-9]{2}-[0-9]{2} de [0-9]{2}:[0-9]{2} a [0-9]{2}:[0-9]{2}$'), 0, 'y cuándo abre, en palabras');
-- Cuándo viene alguien, con la hora leída: «mañana» dicho ayer ya es hoy.
reset role;
select is((select string_agg(public.agent_today_visit_internal(jsonb_build_object('from', f, 'to', t), n, 'America/Santiago'), ' | ' order by o)
    from (values
      (1, '2026-12-16T20:00:00Z'::timestamptz, '2026-12-16T20:00:00Z'::timestamptz, '2026-12-16T13:00:00Z'::timestamptz),
      (2, '2026-12-16T13:30:00Z', '2026-12-16T16:00:00Z', '2026-12-16T13:00:00Z'),
      (3, '2026-12-16T18:00:00Z', '2026-12-16T21:00:00Z', '2026-12-16T13:00:00Z'),
      (4, '2026-12-16T13:30:00Z', '2026-12-16T22:00:00Z', '2026-12-16T13:00:00Z'),
      (5, '2026-12-16T14:00:00Z', '2026-12-16T15:00:00Z', '2026-12-16T16:00:00Z'),
      (6, '2026-12-17T13:30:00Z', '2026-12-17T16:00:00Z', '2026-12-16T13:00:00Z')) v(o, f, t, n)),
  'viene hoy a las 17:00 | viene hoy en la mañana | viene hoy en la tarde | viene hoy | quedó de venir hoy entre 11:00 y 12:00 | viene mañana en la mañana',
  'dice cuándo, no las palabras de ese día');
set local role authenticated;

-- El comprobante en el chat del proveedor cierra el pago.
reset role;
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values ('5e7d0000-0000-4000-8000-000000000421', '5e7d0000-0000-4000-8000-000000000091', '5e7d0000-0000-4000-8000-000000000001',
  'Imagen enviada', 'image', 'outbound', now());
select is((select count(*)::integer from vista where kind = 'order_pay'), 0, 'con el comprobante enviado, ya no se pide pagar');
delete from public.messages where conversation_id = '5e7d0000-0000-4000-8000-000000000421' and type = 'image';

-- 6. Lo del dueño lo ve sólo el dueño.
insert into public.company_settings (tenant_id, key, value)
values ('5e7d0000-0000-4000-8000-000000000001', 'agent_today_owner', '5e7d0000-0000-4000-8000-000000000092');
select is((select count(*)::integer from vista where kind = 'order_pay'), 0, 'el equipo no ve lo que paga la dueña');
select is((public.agent_today_v1()->>'is_owner')::boolean, false, 'y sabe que no es la dueña');
select is((select count(*)::integer from leido where what like 'Transferir%'), 0, 'al equipo el asistente tampoco le nombra lo que paga la dueña');
select set_config('request.jwt.claims', '{"sub": "5e7d0000-0000-4000-8000-000000000092", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7d0000-0000-4000-8000-000000000092', true);
select is((select string_agg(what, ' | ' order by what) from vista where kind in ('order_pay', 'task') and grp = 'first'),
  'N-1 | Privada de la dueña | Vence hoy', 'ella sí, con su tarea privada');
select set_config('request.jwt.claims', '{"sub": "5e7d0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7d0000-0000-4000-8000-000000000091', true);
select is((select count(*)::integer from public.agent_today_v1() r, jsonb_array_elements(r->'done') d), 0,
  'que otra persona no vea una tarea no la da por hecha');

-- 7. Después, no corresponde, ya está.
select is(public.agent_today_mark_v1('job:5e7d0000-0000-4000-8000-000000000203:job_quote', 'job_quote', 'acted')->>'decision', 'acted', 'tomarla queda anotado');
select is((select count(*)::integer from vista where kind = 'job_quote'), 1, 'y no la saca de la lista');
select ok((public.agent_today_mark_v1('job:5e7d0000-0000-4000-8000-000000000203:job_quote', 'job_quote', 'later')->>'until')::timestamptz
  > now() + interval '1 hour', '«Después» es hasta que abra el próximo día');
select is((select count(*)::integer from vista where kind = 'job_quote'), 0, 'y mientras tanto no sale');
select is((public.agent_today_v1()->>'later')::integer, 1, 'pero se sabe que hay una');
select is((select count(*)::integer from leido where what like '%PG-H-3%'), 0, 'ni el asistente la ofrece');
select public.agent_today_mark_v1('job:5e7d0000-0000-4000-8000-000000000203:job_quote', 'job_quote', 'back');
select is((select count(*)::integer from vista where kind = 'job_quote'), 1, 'y se puede devolver');
select throws_ok($$select public.agent_today_mark_v1('x:1', 'x', 'borrar')$$, '22023', 'agent_today_bad_mark', 'nada fuera de lo conocido');

select public.agent_today_mark_v1('chat:5e7d0000-0000-4000-8000-000000000410:0', 'chat_reply', 'dismissed');
select is((select count(*)::integer from vista where what = 'Persona 10'), 0, 'lo que no corresponde no vuelve');
insert into public.messages (conversation_id, tenant_id, content, type, message_direction, created_at)
values ('5e7d0000-0000-4000-8000-000000000410', '5e7d0000-0000-4000-8000-000000000001', '¿Hay alguien?', 'text', 'inbound', clock_timestamp());
select is((select count(*)::integer from vista where what = 'Persona 10'), 1, 'hasta que el cliente escribe de nuevo');
select is((select string_agg(outcome, ',') from public.agent_today_items where item_key = 'chat:5e7d0000-0000-4000-8000-000000000410:0'),
  null, 'y vuelve a estar pendiente');

-- 8. Lo hecho, y lo que sólo se movió.
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
values ('5e7d0000-0000-4000-8000-000000000412', '5e7d0000-0000-4000-8000-000000000091', '5e7d0000-0000-4000-8000-000000000001',
  'Claro, tráigala', 'text', 'outbound', '{"client_message_id": "temp-wa-412"}', now());
set local session_replication_role = replica;
update public.mechanic_jobs set status = 'EN_PAUSA', status_updated_at = now() - interval '6 days',
       status_id = (select id from public.job_statuses where tenant_id = '5e7d0000-0000-4000-8000-000000000001' and upper(code) = 'EN_PAUSA' limit 1)
 where id = '5e7d0000-0000-4000-8000-000000000202';
set local session_replication_role = origin;
select is((select string_agg((d->>'kind') || ' ' || coalesce(d->>'title', ''), ', ' order by d->>'title') from jsonb_array_elements(public.agent_today_v1()->'done') d),
  'chat_reply Persona', 'contestar cuenta como hecho');
select is((select string_agg(i.outcome, ',') from public.agent_today_items i
            where i.item_key = 'job:5e7d0000-0000-4000-8000-000000000202:job_workshop'), 'moved',
  'una bici que quedó en pausa no cuenta como hecha');

-- 9. Si una fuente falla, las demás salen y nada se da por hecho.
savepoint antes;
create or replace function public.agent_today_orders_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql stable security definer set search_path = pg_catalog, public
as $$ select 'x', 'x', 'first', 'shop', (1 / (select 0))::numeric, null::timestamptz, null::timestamptz, '{}'::jsonb $$;
select is((select string_agg(distinct kind, ', ' order by kind) from vista
            where kind in ('source_down', 'order_enter', 'web_prepare', 'job_quote', 'task')), 'job_quote, source_down, task',
  'sin los pedidos, el resto sigue');
select is((select i.gone_at from public.agent_today_items i where i.kind = 'web_prepare'
            and i.tenant_id = '5e7d0000-0000-4000-8000-000000000001'), null, 'y lo que no se pudo leer no se da por hecho');
rollback to antes;

-- 10. El ritmo sale de las entregas del mismo tipo de día.
select is(public.agent_today_rhythm_internal('5e7d0000-0000-4000-8000-000000000001', '2026-11-18 12:00-03'), null, 'sin historia no dice nada');
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, priority, total_cost, delivered_at)
select gen_random_uuid(), '5e7d0000-0000-4000-8000-000000000001', 'PG-R-' || row_number() over (), '5e7d0000-0000-4000-8000-000000000101',
       'service', 'ENTREGADO', 'NORMAL', 0, (date '2026-11-02' + (n % 5) + make_interval(hours => v.h, mins => 5)) at time zone 'America/Santiago'
  from (values (10, 1), (11, 2), (12, 9), (15, 10), (18, 20)) v(h, veces) cross join lateral generate_series(1, v.veces) n;
set local session_replication_role = origin;
select is(public.agent_today_rhythm_internal('5e7d0000-0000-4000-8000-000000000001', '2026-11-18 12:00-03'),
  '{"busiest": 18, "quiet_until": 12}'::jsonb, 'antes de las 12 casi no llega nadie y a las 18 se retira más');
select is(public.agent_today_rhythm_internal('5e7d0000-0000-4000-8000-000000000001', '2026-11-21 12:00-03'), null, 'el sábado es otro día');

-- 11. Una visita que ya pasó sale sola (20261217080000). Todo mirado a una hora fija.
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active)
select ('5e7d0000-0000-4000-8000-0000000001' || n)::uuid, '5e7d0000-0000-4000-8000-000000000001', 'Visita ' || n, true
  from generate_series(30, 35) n;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, status_id, priority, total_cost, created_at, status_updated_at, completed_at)
select ('5e7d0000-0000-4000-8000-0000000002' || v.n)::uuid, '5e7d0000-0000-4000-8000-000000000001', 'PG-V-' || v.n,
       ('5e7d0000-0000-4000-8000-0000000001' || v.n)::uuid, 'service', v.code,
       (select id from public.job_statuses s where s.tenant_id = '5e7d0000-0000-4000-8000-000000000001' and upper(s.code) = v.code limit 1),
       'NORMAL', 1000, '2026-10-10 12:00-03', v.moved::timestamptz, case when v.code = 'FINALIZADO' then v.moved::timestamptz end
  from (values (31, 'CANCELADO', '2026-10-16 18:20-03'), (32, 'CANCELADO', '2026-10-16 15:00-03'),
               (35, 'FINALIZADO', '2026-10-15 12:00-03')) v(n, code, moved);
insert into public.customer_visits (tenant_id, customer_id, job_id, purpose, expected_from, expected_to, said, said_at)
select '5e7d0000-0000-4000-8000-000000000001', ('5e7d0000-0000-4000-8000-0000000001' || v.n)::uuid,
       case when v.n in (31, 32, 35) then ('5e7d0000-0000-4000-8000-0000000002' || v.n)::uuid end, 'pickup',
       v.desde::timestamptz, v.hasta::timestamptz, 'voy en camino', v.dicho::timestamptz
  from (values (30, '2026-10-16 18:01-03', '2026-10-16 19:00-03', '2026-10-16 18:01-03'),
               (31, '2026-10-16 18:01-03', '2026-10-16 19:00-03', '2026-10-16 18:01-03'),
               (32, '2026-10-16 18:01-03', '2026-10-16 19:00-03', '2026-10-16 18:01-03'),
               (33, '2026-10-16 10:00-03', '2026-10-16 13:00-03', '2026-10-15 18:01-03'),
               (34, '2026-10-16 10:00-03', '2026-10-16 17:45-03', '2026-10-15 18:01-03'),
               (35, '2026-10-16 18:01-03', '2026-10-16 19:00-03', '2026-10-16 18:01-03')) v(n, desde, hasta, dicho);
set local session_replication_role = origin;
reset role;
create function pg_temp.visitas(p_now timestamptz) returns text language sql as $$
  select string_agg(w.kind || ' ' || split_part(w.data#>>'{customer,name}', ' ', 2) || case when w.kind = 'visit' then '' else ' ' || w.rank end,
                    ', ' order by w.data#>>'{customer,name}')
    from public.agent_today_work_internal('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000091', p_now) w
   where w.data#>>'{customer,name}' like 'Visita %' $$;
select is(pg_temp.visitas('2026-10-16 18:30-03'), 'visit 30, visit 32, visit 34, job_pickup 35 5',
  'quien se llevó la bici sin arreglar ya vino; un trabajo cerrado antes no lo esconde; y la de la mañana ya pasó');
select is(pg_temp.visitas('2026-10-16 20:02-03'), 'job_pickup 35 30',
  'pasada la hora no queda nadie por llegar, y la bici lista vuelve a su lugar');
select is((select w.data#>>'{visit,said}' from public.agent_today_work_internal('5e7d0000-0000-4000-8000-000000000001',
    '5e7d0000-0000-4000-8000-000000000091', '2026-10-16 20:02-03') w where w.data#>>'{customer,name}' = 'Visita 35'), 'voy en camino',
  'con lo que había dicho');
select is((select string_agg(public.agent_today_visit_internal(jsonb_build_object('from', f, 'to', t, 'said_at', s), n, 'America/Santiago'), ' | ' order by o)
    from (values
      (1, '2026-10-16 18:01-03'::timestamptz, '2026-10-16 19:00-03'::timestamptz, '2026-10-16 18:01:16-03'::timestamptz, '2026-10-16 18:05-03'::timestamptz),
      (2, '2026-10-16 14:32-03', '2026-10-16 19:00-03', '2026-10-16 14:31-03', '2026-10-16 14:40-03'),
      (3, '2026-10-16 18:01-03', '2026-10-16 19:00-03', '2026-10-16 18:01-03', '2026-10-16 19:30-03'),
      (4, '2026-10-16 18:00-03', '2026-10-16 19:00-03', '2026-10-16 14:31-03', '2026-10-16 14:40-03'),
      (5, '2026-10-16 10:35-03', '2026-10-16 19:00-03', '2026-10-16 10:35-03', '2026-10-16 10:40-03')) v(o, f, t, s, n)),
  'viene hoy antes de las 19:00 | viene hoy antes de las 19:00 | quedó de venir hoy antes de las 19:00 | viene hoy entre 18:00 y 19:00 | viene hoy',
  'la hora en que escribió no es la hora en que dijo que venía');

-- Lo que Claude prometió contestar no queda en «Con calma» porque su trabajo ya tenga otra fila (20261231890000).
insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction, created_at) values
  ('5e7d0000-0000-4000-8000-000000000991', '5e7d0000-0000-4000-8000-000000000404', '5e7d0000-0000-4000-8000-000000000001',
   '¿Cuánto era la diferencia que me quedaba?', 'text', 'inbound', now() - interval '20 hours');
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason,
  evidence_message_ids, payload) values
  ('5e7d0000-0000-4000-8000-000000000791', '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000604',
   '5e7d0000-0000-4000-8000-000000000404', '5e7d0000-0000-4000-8000-000000000204', 'task', 'alta', '¿Cuánto era la diferencia?', 'Preguntó y falta contestarle',
   array['5e7d0000-0000-4000-8000-000000000991'::uuid], '{"tarea_titulo": "Responder cuánto le falta", "tarea_tipo": "otra", "lineas": []}');
create function pg_temp.owed() returns text language sql as $$
  select string_agg(w.grp || ' ' || w.rank || case when w.data ? 'owed' then ' debe' else '' end, ', ')
    from public.agent_today_work_internal('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000091', now()) w
   where w.item_key = 'ask:5e7d0000-0000-4000-8000-000000000791' $$;
select is(pg_temp.owed(), 'calm 10', 'una pregunta que sale aparte de su trabajo va en «Con calma»');
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence,
  to_sequence, state, kind, reply_text, sent_at)
select '5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000404', 'whatsapp', 'on', now(), now(), 0,
       (select message_sequence from public.messages where id = '5e7d0000-0000-4000-8000-000000000991'), 'sent', 'persona',
       'Mañana a las 10:30 le responden', now() - interval '19 hours';
select is(pg_temp.owed(), 'first 8 debe', 'si se le prometió, va en «Primero»');
select is((select public.agent_today_points_internal(w.item_key, w.kind, w.grp, w.rank, w.data, now(),
                    '{"zone": "America/Santiago", "day": "2026-10-16"}') #>> '{why,0,c}'
             from public.agent_today_work_internal('5e7d0000-0000-4000-8000-000000000001', '5e7d0000-0000-4000-8000-000000000091', now()) w
            where w.item_key = 'ask:5e7d0000-0000-4000-8000-000000000791'), 'waits', 'y pesa como alguien que espera, no como un reclamo');
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, external_status, metadata) values
  ('5e7d0000-0000-4000-8000-000000000404', '5e7d0000-0000-4000-8000-000000000091', '5e7d0000-0000-4000-8000-000000000001',
   'Son 20 mil', 'text', 'outbound', 'delivered', '{"client_message_id": "temp-90001"}');
select is(coalesce(pg_temp.owed(), 'calm') like 'first%', false, 'contestado por una persona, no sigue arriba');

select * from finish();
rollback;
