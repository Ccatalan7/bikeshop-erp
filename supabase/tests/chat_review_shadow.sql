-- Claude's shadow review of WhatsApp chats (20261202230000): the schedule
-- does nothing while off, a conversation is reviewed once at a time with a
-- single-use ticket that only the service role can redeem, the context holds
-- the conversation and only that customer's jobs, and every proposed action
-- is checked against the conversation (the evidence is a message it read)
-- and the customer's jobs. All data is synthetic and rolled back; nothing
-- reaches the function because the request queue is rolled back too.
begin;
select plan(21);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

delete from net.http_request_queue;
-- The disposable copy has production's structure and none of its rows.
insert into public.chat_review_runtime (singleton, endpoint)
values (true, 'https://example.invalid/functions/v1/chat-review')
on conflict (singleton) do update set enabled = false;
insert into public.tenants(id, shop_name) values
  ('9f032700-0000-4000-8000-000000000001', 'Chat Review Test');
insert into auth.users(id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('9f032700-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
  'chat-review-staff@example.invalid', '', now(), '{}',
  '{"tenant_id":"9f032700-0000-4000-8000-000000000001"}', now(), now());
delete from public.user_profiles where user_id = '9f032700-0000-4000-8000-000000000091';
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values ('9f032700-0000-4000-8000-000000000091', '9f032700-0000-4000-8000-000000000001',
  'admin', '{}', true);
insert into public.customers(id, tenant_id, name) values
  ('9f032700-0000-4000-8000-000000000111', '9f032700-0000-4000-8000-000000000001',
   'Cliente Sintético'),
  ('9f032700-0000-4000-8000-000000000112', '9f032700-0000-4000-8000-000000000001',
   'Otro Cliente');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.bikes(id, tenant_id, customer_id, brand, model)
values ('9f032700-0000-4000-8000-000000000141', '9f032700-0000-4000-8000-000000000001',
  '9f032700-0000-4000-8000-000000000111', 'Trek', 'Marlin 7'),
  ('9f032700-0000-4000-8000-000000000142', '9f032700-0000-4000-8000-000000000001',
  '9f032700-0000-4000-8000-000000000112', 'Oxford', 'Merak');
set local session_replication_role = origin;

insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values
  ('9f032700-0000-4000-8000-000000000215', '9f032700-0000-4000-8000-000000000001',
   '9f032700-0000-4000-8000-000000000111', '9f032700-0000-4000-8000-000000000141',
   'CHAT-REVIEW', 'quotation', 'pending', now() + interval '7 days', 'ESPERANDO_APROBACION',
   '9f032700-0000-4000-8000-000000000091'),
  ('9f032700-0000-4000-8000-000000000216', '9f032700-0000-4000-8000-000000000001',
   '9f032700-0000-4000-8000-000000000112', '9f032700-0000-4000-8000-000000000142',
   'OTHER-JOB', 'quotation', 'pending', now() + interval '7 days', 'ESPERANDO_APROBACION',
   '9f032700-0000-4000-8000-000000000091');
insert into public.mechanic_job_items(tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('9f032700-0000-4000-8000-000000000001', '9f032700-0000-4000-8000-000000000215',
  'Mantención Full', 'service', 1, 80000, 80000, 'none');

insert into public.conversations(id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
values
  ('9f032700-0000-4000-8000-000000000312', '9f032700-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Chat review', 'job', '9f032700-0000-4000-8000-000000000215',
   'active', '9f032700-0000-4000-8000-000000000091'),
  ('9f032700-0000-4000-8000-000000000313', '9f032700-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Other chat', 'job', '9f032700-0000-4000-8000-000000000216',
   'active', '9f032700-0000-4000-8000-000000000091');
insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active)
values ('9f032700-0000-4000-8000-000000000611', '9f032700-0000-4000-8000-000000000001',
  'chat-review-phone', 'Synthetic', true);
insert into public.whatsapp_conversation_bindings(id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name)
values
  ('9f032700-0000-4000-8000-000000000621', '9f032700-0000-4000-8000-000000000001',
   '9f032700-0000-4000-8000-000000000312', '9f032700-0000-4000-8000-000000000611',
   '9f032700-0000-4000-8000-000000000111', '56900000011', '56900000011', 'Cliente Sintético'),
  ('9f032700-0000-4000-8000-000000000622', '9f032700-0000-4000-8000-000000000001',
   '9f032700-0000-4000-8000-000000000313', '9f032700-0000-4000-8000-000000000611',
   '9f032700-0000-4000-8000-000000000112', '56900000012', '56900000012', 'Otro Cliente');

insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
values
  ('9f032700-0000-4000-8000-000000000401', '9f032700-0000-4000-8000-000000000312',
   '9f032700-0000-4000-8000-000000000091', '9f032700-0000-4000-8000-000000000001',
   'Son $80.000 la mantención, te la tengo mañana temprano', 'text', 'outbound',
   now() - interval '1 hour'),
  ('9f032700-0000-4000-8000-000000000402', '9f032700-0000-4000-8000-000000000312',
   null, '9f032700-0000-4000-8000-000000000001', 'dale, hágale nomás', 'text', 'inbound',
   now() - interval '50 minutes'),
  ('9f032700-0000-4000-8000-000000000403', '9f032700-0000-4000-8000-000000000313',
   null, '9f032700-0000-4000-8000-000000000001', 'hola', 'text', 'inbound',
   now() - interval '50 minutes');

-- 1. Off by default: the schedule posts nothing.
select is((select enabled from public.chat_review_runtime where singleton), false,
  'the review is born switched off');
select is(public.dispatch_chat_reviews(), 0, 'switched off, the schedule posts nothing');

-- 2. A forced review of one conversation leaves one hashed ticket.
select is(public.dispatch_chat_reviews(
    array['9f032700-0000-4000-8000-000000000312']::uuid[], true), 1,
  'a forced review dispatches the conversation asked for, and only it');
select is((select count(*)::int from public.chat_reviews
            where tenant_id = '9f032700-0000-4000-8000-000000000001'
              and state = 'dispatched' and token_hash ~ '^[0-9a-f]{64}$'
              and to_sequence = (select max(message_sequence) from public.messages
                                  where conversation_id = '9f032700-0000-4000-8000-000000000312')),
  1, 'the review keeps only the hash of its ticket and reads up to the last message');
select is((select count(*)::int from net.http_request_queue request
            where request.url like '%/functions/v1/chat-review'
              and request.body::jsonb->>'review_id'
                = (select id::text from public.chat_reviews
                    where tenant_id = '9f032700-0000-4000-8000-000000000001')
              and request.body::jsonb->>'token' ~ '^[0-9a-f]{64}$'),
  1, 'the ticket travels only in the request to chat-review');
select is(public.dispatch_chat_reviews(
    array['9f032700-0000-4000-8000-000000000312']::uuid[], true), 0,
  'a conversation with a review in flight is not dispatched again');

-- A known ticket for the rest of the checks.
update public.chat_reviews
   set token_hash = encode(extensions.digest('ticket-one', 'sha256'), 'hex')
 where tenant_id = '9f032700-0000-4000-8000-000000000001';

-- 3. Only the service role redeems, once, with the right ticket.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032700-0000-4000-8000-000000000091"}', true);
select throws_ok($$select public.redeem_chat_review(
    (select id from public.chat_reviews
      where tenant_id = '9f032700-0000-4000-8000-000000000001'), 'ticket-one')$$,
  '42501', null, 'staff cannot redeem a review ticket');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.redeem_chat_review(
    (select id from public.chat_reviews
      where tenant_id = '9f032700-0000-4000-8000-000000000001'), 'wrong-ticket'), null,
  'a wrong ticket gets nothing');

create temporary table redeemed on commit drop as
select public.redeem_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032700-0000-4000-8000-000000000001'), 'ticket-one') as context;

select is((select jsonb_array_length(context->'mensajes') from redeemed), 2,
  'the context holds the messages of that conversation only');
select is((select context->'mensajes'->1->>'de' from redeemed), 'cliente',
  'each message says who wrote it');
select is((select jsonb_path_query_array(context, '$.trabajos[*].numero') from redeemed),
  '["CHAT-REVIEW"]'::jsonb, 'the context holds that customer''s jobs and no one else''s');
select is((select context->'trabajos'->0->'lineas'->0->>'nombre' from redeemed),
  'Mantención Full', 'each job carries its lines');
select is((select state || ':' || coalesce(token_hash, 'gone') from public.chat_reviews
            where tenant_id = '9f032700-0000-4000-8000-000000000001'),
  'running:gone', 'redeeming starts the review and burns the ticket');
select is(public.redeem_chat_review(
    (select id from public.chat_reviews
      where tenant_id = '9f032700-0000-4000-8000-000000000001'), 'ticket-one'), null,
  'a ticket works once');

-- 4. Finishing keeps only actions backed by a message read and a job of
--    that customer.
--    The agreed deadline is computed from the clock: a fixed date turns into
--    the past and the database then settles the proposal as expired.
select to_char((now() at time zone 'America/Santiago') + interval '2 days',
               'YYYY-MM-DD') || ' 10:00' as chat_deadline \gset
select is(public.finish_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032700-0000-4000-8000-000000000001'),
  jsonb_build_object('resumen', 'Aprobó la mantención; queda para mañana temprano.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'CHAT-REVIEW',
        'mensajes_evidencia', jsonb_build_array('9f032700-0000-4000-8000-000000000402'),
        'cita', 'dale, hágale nomás', 'seguridad', 'alta', 'motivo', 'Aprueba sin condiciones.',
        'plazo', '', 'plazo_acordado', '', 'tarea_titulo', '', 'tarea_detalle', ''),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'CHAT-REVIEW',
        'mensajes_evidencia', jsonb_build_array('9f032700-0000-4000-8000-000000000401'),
        'cita', 'te la tengo mañana temprano', 'seguridad', 'alta',
        'motivo', 'El taller se comprometió.', 'plazo', :'chat_deadline',
        'plazo_acordado', 'mañana temprano', 'tarea_titulo', '', 'tarea_detalle', ''),
      jsonb_build_object('tipo', 'tarea', 'trabajo', '',
        'mensajes_evidencia', jsonb_build_array('9f032700-0000-4000-8000-000000000402'),
        'cita', 'dale, hágale nomás', 'seguridad', 'media', 'motivo', 'Confirmar repuesto.',
        'plazo', '', 'plazo_acordado', '', 'tarea_titulo', 'Confirmar repuesto con el cliente',
        'tarea_detalle', ''),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'OTHER-JOB',
        'mensajes_evidencia', jsonb_build_array('9f032700-0000-4000-8000-000000000402'),
        'cita', 'dale', 'seguridad', 'alta', 'motivo', 'Otro cliente.',
        'plazo', '', 'plazo_acordado', '', 'tarea_titulo', '', 'tarea_detalle', ''),
      jsonb_build_object('tipo', 'tarea', 'trabajo', '',
        'mensajes_evidencia', jsonb_build_array('9f032700-0000-4000-8000-000000000403'),
        'cita', 'hola', 'seguridad', 'baja', 'motivo', 'Otra conversación.',
        'plazo', '', 'plazo_acordado', '', 'tarea_titulo', 'Saludar', 'tarea_detalle', ''),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'CHAT-REVIEW',
        'mensajes_evidencia', jsonb_build_array('9f032700-0000-4000-8000-000000000401'),
        'cita', 'mañana', 'seguridad', 'alta', 'motivo', 'Sin hora.',
        'plazo', 'mañana temprano', 'plazo_acordado', '', 'tarea_titulo', '',
        'tarea_detalle', '')
    )),
  '{"input_tokens":5000,"output_tokens":900}'::jsonb, 'claude-opus-5-5', 0.0380),
  '{"ok": true, "saved": 3, "state": "done", "applied": 0, "dropped": 3, "already_done": 0}'::jsonb,
  'an action for another customer''s job, with evidence from another chat or with an unreadable date is dropped');
select is((select array_agg(kind || ':' || confidence order by kind)::text
             from public.chat_review_actions
            where tenant_id = '9f032700-0000-4000-8000-000000000001'),
  '{deadline:alta,quote_approval:alta,task:media}',
  'the valid ones are kept as proposals');
select is((select payload->>'plazo' from public.chat_review_actions
            where tenant_id = '9f032700-0000-4000-8000-000000000001' and kind = 'deadline'),
  :'chat_deadline', 'the deadline keeps the agreed date and time');
select is((select state || ':' || (usage->>'acciones_guardadas') || ':' || cost_usd::text
             from public.chat_reviews
            where tenant_id = '9f032700-0000-4000-8000-000000000001'),
  'done:3:0.0380', 'the review ends done with its usage and cost');
select is((select count(*)::int from public.chat_review_actions
            where tenant_id = '9f032700-0000-4000-8000-000000000001'
              and state <> 'proposed'), 0,
  'in shadow nothing is applied');

-- 5. No balance is kept as a failed review with its code.
select set_config('request.jwt.claims', '{}', true);
select is(public.dispatch_chat_reviews(
    array['9f032700-0000-4000-8000-000000000313']::uuid[], true), 1,
  'another conversation is dispatched');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where conversation_id = '9f032700-0000-4000-8000-000000000313';
select is(public.finish_chat_review(
    (select id from public.chat_reviews
      where conversation_id = '9f032700-0000-4000-8000-000000000313'),
    '{}'::jsonb, '{}'::jsonb, 'claude-opus-5-5', null, 'sin_saldo')->>'state',
  'failed', 'a review Claude could not answer ends failed, with its code');

select * from finish();
rollback;
