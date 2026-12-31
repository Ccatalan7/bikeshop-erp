-- The quote approved in two taps (20261202200000): the v3 notice goes out
-- only where the switch is on, «Revisar y aprobar» sends the summary
-- without touching the job, «Todavía no» answers and leaves the summary
-- open, and only «Sí, apruebo» approves. All data is synthetic, rolled
-- back, and dispatch to Meta is disabled in this transaction.
begin;
select plan(28);
-- Cómo estaba el trabajo antes de cancelarlo.
create temporary table r379_was(status text);
create function pg_temp.r379_status() returns text language sql as $$ select status from r379_was $$;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

update public.whatsapp_outbox_runtime set enabled = false;
insert into public.tenants(id, shop_name) values
  ('9f032600-0000-4000-8000-000000000001', 'Quote Review Test');
insert into auth.users(id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('9f032600-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
  'quote-review-staff@example.invalid', '', now(), '{}',
  '{"tenant_id":"9f032600-0000-4000-8000-000000000001"}', now(), now());
delete from public.user_profiles where user_id = '9f032600-0000-4000-8000-000000000091';
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values ('9f032600-0000-4000-8000-000000000091', '9f032600-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers(id, tenant_id, name, email)
values ('9f032600-0000-4000-8000-000000000111', '9f032600-0000-4000-8000-000000000001',
  'Camila Torres Soto', 'quote-review-customer@example.invalid');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.bikes(id, tenant_id, customer_id, brand, model)
values ('9f032600-0000-4000-8000-000000000141', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000111', 'Trek', 'Marlin 7');
set local session_replication_role = origin;

insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values ('9f032600-0000-4000-8000-000000000215', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000111', '9f032600-0000-4000-8000-000000000141',
  'REVIEW-QUOTE', 'quotation', 'pending', now() + interval '7 days', 'ESPERANDO_APROBACION',
  '9f032600-0000-4000-8000-000000000091');
insert into public.mechanic_job_items(id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key, service_configuration_data)
values
  ('9f032600-0000-4000-8000-000000000291', '9f032600-0000-4000-8000-000000000001',
   '9f032600-0000-4000-8000-000000000215', 'Enrayado + centrado', 'service', 1, 22000, 22000,
   'front', '{"which_wheel":"front","wheel_size":"v_26","hole_count":"32","_notes":"RAYOS CON OXIDO"}'),
  ('9f032600-0000-4000-8000-000000000292', '9f032600-0000-4000-8000-000000000001',
   '9f032600-0000-4000-8000-000000000215', 'Enrayado + centrado', 'service', 1, 22000, 22000,
   'rear', '{"which_wheel":"rear","wheel_size":"v_26","hole_count":"32"}'),
  ('9f032600-0000-4000-8000-000000000293', '9f032600-0000-4000-8000-000000000001',
   '9f032600-0000-4000-8000-000000000215', 'Pastillas   Freno
 Disco', 'product', 2, 12000, 24000, 'none', null);

insert into public.conversations(id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
values ('9f032600-0000-4000-8000-000000000312', '9f032600-0000-4000-8000-000000000001',
  'support', 'whatsapp', 'Quote review', 'job', '9f032600-0000-4000-8000-000000000215',
  'active', '9f032600-0000-4000-8000-000000000091');
insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active)
values ('9f032600-0000-4000-8000-000000000611', '9f032600-0000-4000-8000-000000000001',
  'quote-review-phone', 'Synthetic', true);
insert into public.whatsapp_conversation_bindings(id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name)
values ('9f032600-0000-4000-8000-000000000621', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000312', '9f032600-0000-4000-8000-000000000611',
  '9f032600-0000-4000-8000-000000000111', '56900000003', '56900000003', 'Camila Torres Soto');

insert into public.company_settings(tenant_id, key, value) values
  ('9f032600-0000-4000-8000-000000000001', 'workshop_quote_review_step', '56900000099, +56 9 0000 0003'),
  ('9f032600-0000-4000-8000-000000000001', 'workshop_notice_documents_enabled', 'true');
insert into public.whatsapp_template_reviews(tenant_id, template_name, template_language, status,
  category, checked_at)
values
  ('9f032600-0000-4000-8000-000000000001', 'taller_presupuesto_pdf_v2', 'es_CL', 'APPROVED', 'UTILITY', now()),
  ('9f032600-0000-4000-8000-000000000001', 'taller_presupuesto_pdf_v3', 'es_CL', 'APPROVED', 'UTILITY', now());

-- 1. Where it is on.
select ok(public.workshop_quote_review_step_internal(
    '9f032600-0000-4000-8000-000000000001', '56900000003'),
  'a listed number gets the two-tap quote, whatever way it was written');
select ok(not public.workshop_quote_review_step_internal(
    '9f032600-0000-4000-8000-000000000001', '56900000004'),
  'an unlisted number keeps the one-tap quote');
select ok(not public.workshop_quote_review_step_internal(
    '9f032600-0000-4000-8000-0000000000ff', '56900000003'),
  'a tenant without the setting stays off');

-- 2. The notice picks the v3 for that number, with «Revisar y aprobar».
insert into public.workshop_customer_notices(id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, actor_id, recipient, state, available_at, expires_at)
values ('9f032600-0000-4000-8000-000000000701', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000215', '9f032600-0000-4000-8000-000000000111',
  'quote_ready', 'whatsapp', '9f032600-0000-4000-8000-000000000702', now(),
  '9f032600-0000-4000-8000-000000000091', '56900000003', 'pending', now(), now() + interval '1 day');
select is(public.workshop_notice_dispatch_whatsapp_internal(
    '9f032600-0000-4000-8000-000000000701', now(), true),
  'sent', 'the quote notice goes out');
select is((select concat_ws('|', o.request->>'templateName', o.request->>'actionType',
             (o.request->>'templateDocumentToken' is not null)::text)
             from public.whatsapp_outbox o
             join public.workshop_customer_notices n on n.message_id = o.message_id
            where n.id = '9f032600-0000-4000-8000-000000000701'),
  'taller_presupuesto_pdf_v3|review_quote|true',
  'it is the v3 with its PDF, and its button asks for the summary');
select is((select o.request->>'caption'
             from public.whatsapp_outbox o
             join public.workshop_customer_notices n on n.message_id = o.message_id
            where n.id = '9f032600-0000-4000-8000-000000000701'),
  'Hola Camila, te dejamos el presupuesto para tu Trek Marlin 7: $68.000, con el detalle de cada trabajo en el PDF. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
  'the chat keeps the approved text, with the bike and the total');

-- 2b. The v4 says where the PDF is (owner, 2026-12-02); it wins once Meta
-- approves it, and until then the v3 goes, as above.
insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values ('9f032600-0000-4000-8000-000000000216', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000111', '9f032600-0000-4000-8000-000000000141',
  'REVIEW-QUOTE-2', 'quotation', 'pending', now() + interval '7 days', 'ESPERANDO_APROBACION',
  '9f032600-0000-4000-8000-000000000091');
insert into public.mechanic_job_items(id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price)
values ('9f032600-0000-4000-8000-000000000294', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000216', 'Regulación de cambios', 'service', 1, 4000, 4000);
insert into public.whatsapp_template_reviews(tenant_id, template_name, template_language, status,
  category, checked_at)
values ('9f032600-0000-4000-8000-000000000001', 'taller_presupuesto_pdf_v4', 'es_CL', 'APPROVED',
  'UTILITY', now());
insert into public.workshop_customer_notices(id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, actor_id, recipient, state, available_at, expires_at)
values ('9f032600-0000-4000-8000-000000000703', '9f032600-0000-4000-8000-000000000001',
  '9f032600-0000-4000-8000-000000000216', '9f032600-0000-4000-8000-000000000111',
  'quote_ready', 'whatsapp', '9f032600-0000-4000-8000-000000000704', now(),
  '9f032600-0000-4000-8000-000000000091', '56900000003', 'pending', now(), now() + interval '1 day');
select is(public.workshop_notice_dispatch_whatsapp_internal(
    '9f032600-0000-4000-8000-000000000703', now(), true),
  'sent', 'the second quote notice goes out');
select is((select concat_ws('|', o.request->>'templateName', o.request->>'actionType')
             from public.whatsapp_outbox o
             join public.workshop_customer_notices n on n.message_id = o.message_id
            where n.id = '9f032600-0000-4000-8000-000000000703'),
  'taller_presupuesto_pdf_v4|review_quote',
  'once Meta approves the v4 it goes instead of the v3, with the same buttons');
select is((select o.request->>'caption'
             from public.whatsapp_outbox o
             join public.workshop_customer_notices n on n.message_id = o.message_id
            where n.id = '9f032600-0000-4000-8000-000000000703'),
  'Hola Camila, en la parte de arriba de este mensaje te dejamos el presupuesto para tu Trek Marlin 7: $4.000. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
  'the v4 text says where the PDF is');

-- 3. The v3 card the notice left, and the customer's taps.
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
values ('9f032600-0000-4000-8000-000000000440', '9f032600-0000-4000-8000-000000000312',
  '9f032600-0000-4000-8000-000000000091', '9f032600-0000-4000-8000-000000000001',
  'Presupuesto', 'action_request',
  jsonb_build_object(
    'template_name', 'taller_presupuesto_pdf_v3',
    'action_type', 'review_quote', 'action_kind', 'job',
    'target_id', '9f032600-0000-4000-8000-000000000215',
    'jobId', '9f032600-0000-4000-8000-000000000215',
    'action_revision_ms', 1760000000001,
    'action_token', 'job:9f032600-0000-4000-8000-000000000215:review_quote:1760000000001',
    'action_reject_token', 'job:9f032600-0000-4000-8000-000000000215:defer_quote:1760000000001',
    'action_allowed_actions', jsonb_build_array('review_quote', 'defer_quote'),
    'status', 'pending'),
  'whatsapp', 'wamid.review.card', 'outbound');

create temporary table review_taps(n int primary key, wamid text, card text, payload jsonb);
grant all on review_taps to service_role;
insert into review_taps values
  (1, 'wamid.review.tap.1', 'wamid.review.card', jsonb_build_object('button', jsonb_build_object(
     'payload', 'job:9f032600-0000-4000-8000-000000000215:review_quote:1760000000001',
     'text', 'Revisar y aprobar'))),
  (2, 'wamid.review.tap.2', 'wamid.review.confirm', jsonb_build_object('interactive', jsonb_build_object(
     'type', 'button_reply', 'button_reply', jsonb_build_object(
       'id', 'job:9f032600-0000-4000-8000-000000000215:defer_quote:1760000000002',
       'title', 'Todavía no')))),
  (3, 'wamid.review.tap.3', 'wamid.review.confirm', jsonb_build_object('interactive', jsonb_build_object(
     'type', 'button_reply', 'button_reply', jsonb_build_object(
       'id', 'job:9f032600-0000-4000-8000-000000000215:approve_quote:1760000000002',
       'title', 'Sí, apruebo')))),
  (4, 'wamid.review.tap.4', 'wamid.review.card', jsonb_build_object('button', jsonb_build_object(
     'payload', 'job:9f032600-0000-4000-8000-000000000215:review_quote:1760000000001',
     'text', 'Revisar y aprobar')));
insert into public.whatsapp_webhook_events(id, tenant_id, channel_id, event_key, event_type,
  direction, payload)
select ('9f032600-0000-4000-8000-00000000063' || n)::uuid,
  '9f032600-0000-4000-8000-000000000001', '9f032600-0000-4000-8000-000000000611',
  'message:' || wamid, 'message', 'inbound',
  jsonb_build_object('message', jsonb_build_object('id', wamid, 'from', '56900000003',
    'context', jsonb_build_object('id', card)) || payload)
from review_taps;

-- «Revisar y aprobar»: the summary goes out; the job and the card stay put.
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
select '9f032600-0000-4000-8000-000000000451', '9f032600-0000-4000-8000-000000000312', null,
  '9f032600-0000-4000-8000-000000000001', 'Revisar y aprobar', 'text',
  jsonb_build_object('raw_payload', jsonb_build_object('message',
    jsonb_build_object('id', wamid, 'context', jsonb_build_object('id', card)) || payload)),
  'whatsapp', wamid, 'inbound'
from review_taps where n = 1;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
reset role;
insert into r379_was select status from public.mechanic_jobs where id = '9f032600-0000-4000-8000-000000000215';
update public.mechanic_jobs set status = 'CANCELADO' where id = '9f032600-0000-4000-8000-000000000215';
set local role service_role;
select throws_ok(
  $$select public.apply_whatsapp_job_action('9f032600-0000-4000-8000-000000000215',
      'review_quote', 'wamid.review.tap.1', '{}'::jsonb, 'wamid.review.card', 1760000000001)$$,
  '23514', 'El trabajo está cancelado', 'a cancelled job sends no summary to approve');
reset role;
update public.mechanic_jobs set status = pg_temp.r379_status() where id = '9f032600-0000-4000-8000-000000000215';
set local role service_role;
select lives_ok(
  $$select public.apply_whatsapp_job_action('9f032600-0000-4000-8000-000000000215',
      'review_quote', 'wamid.review.tap.1', '{}'::jsonb, 'wamid.review.card', 1760000000001)$$,
  '«Revisar y aprobar» applies');
reset role;
select set_config('request.jwt.claims', '{}', true);

select is((select quotation_status from public.mechanic_jobs
            where id = '9f032600-0000-4000-8000-000000000215'),
  'pending', '«Revisar y aprobar» does not approve');
select is((select concat_ws('|', o.request->>'type', o.request->>'actionType',
             o.request #>> '{metadata,card_kind}', o.request #>> '{metadata,parent_card_message_id}')
             from public.whatsapp_outbox o
            where o.client_message_id = 'quote-review:wamid.review.tap.1'),
  'interactive|confirm_quote|quote_confirmation|9f032600-0000-4000-8000-000000000440',
  'the summary is a confirmation card, child of the template card');
select is((select o.request->>'text'
             from public.whatsapp_outbox o
            where o.client_message_id = 'quote-review:wamid.review.tap.1'),
  E'Este es el resumen antes de aprobar, Camila:\n\n'
  || E'• Enrayado + centrado, rueda delantera (26", 32H): $22.000\n'
  || E'• Enrayado + centrado, rueda trasera (26", 32H): $22.000\n'
  || E'• Pastillas Freno Disco, adelante y atrás: $24.000\n\n'
  || E'Total: $68.000\n\n'
  || '¿Confirmas que apruebas el presupuesto?',
  'the summary names each wheel, its size and price, and keeps the mechanic''s notes out');
select is((select concat_ws('|', metadata->>'status', (metadata ? 'reviewed_at')::text)
             from public.messages where id = '9f032600-0000-4000-8000-000000000440'),
  'pending|true', 'the template card stays open and records the review');

-- The summary as whatsapp-send leaves it once delivered.
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
values ('9f032600-0000-4000-8000-000000000460', '9f032600-0000-4000-8000-000000000312',
  '9f032600-0000-4000-8000-000000000091', '9f032600-0000-4000-8000-000000000001',
  'Resumen', 'action_request',
  jsonb_build_object(
    'card_kind', 'quote_confirmation',
    'parent_card_message_id', '9f032600-0000-4000-8000-000000000440',
    'action_type', 'confirm_quote', 'action_kind', 'job',
    'target_id', '9f032600-0000-4000-8000-000000000215',
    'jobId', '9f032600-0000-4000-8000-000000000215',
    'action_revision_ms', 1760000000002,
    'action_token', 'job:9f032600-0000-4000-8000-000000000215:approve_quote:1760000000002',
    'action_reject_token', 'job:9f032600-0000-4000-8000-000000000215:defer_quote:1760000000002',
    'action_allowed_actions', jsonb_build_array('approve_quote', 'defer_quote'),
    'status', 'pending'),
  'whatsapp', 'wamid.review.confirm', 'outbound');

-- «Tengo una consulta» on the summary.
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
values ('9f032600-0000-4000-8000-000000000452', '9f032600-0000-4000-8000-000000000312', null,
  '9f032600-0000-4000-8000-000000000001', 'Tengo una consulta', 'text',
  jsonb_build_object('raw_payload', jsonb_build_object('message', jsonb_build_object(
    'id', 'wamid.review.question',
    'context', jsonb_build_object('id', 'wamid.review.confirm'),
    'interactive', jsonb_build_object('type', 'button_reply', 'button_reply',
      jsonb_build_object('id', 'respuesta:1', 'title', 'Tengo una consulta'))))),
  'whatsapp', 'wamid.review.question', 'inbound');
select is((select m.content from public.messages m
            where m.conversation_id = '9f032600-0000-4000-8000-000000000312'
              and m.metadata->>'client_message_id' = 'card-reply:wamid.review.question'),
  'Claro, Camila. Cuéntanos tu consulta por aquí y te respondemos lo antes posible.',
  '«Tengo una consulta» on the summary gets the same invitation');

-- «Todavía no»: an answer, and the summary stays open.
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
select ('9f032600-0000-4000-8000-00000000045' || (n + 1))::uuid,
  '9f032600-0000-4000-8000-000000000312', null,
  '9f032600-0000-4000-8000-000000000001', 'Tap', 'text',
  jsonb_build_object('raw_payload', jsonb_build_object('message',
    jsonb_build_object('id', wamid, 'context', jsonb_build_object('id', card)) || payload)),
  'whatsapp', wamid, 'inbound'
from review_taps where n in (2, 3, 4);

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
select lives_ok(
  $$select public.apply_whatsapp_job_action('9f032600-0000-4000-8000-000000000215',
      'defer_quote', 'wamid.review.tap.2', '{}'::jsonb, 'wamid.review.confirm', 1760000000002)$$,
  '«Todavía no» applies');
reset role;
select set_config('request.jwt.claims', '{}', true);

select is((select m.content from public.messages m
            where m.conversation_id = '9f032600-0000-4000-8000-000000000312'
              and m.metadata->>'client_message_id' = 'card-reply:wamid.review.tap.2'),
  'Sin problema, Camila. El presupuesto queda guardado tal cual; cuando lo tengas claro, lo apruebas desde el mismo mensaje, y si algo no te calza, lo conversamos por aquí.',
  '«Todavía no» gets the approved answer');
select is((select j.quotation_status || '|' || (m.metadata->>'status') || '|' || (m.metadata ? 'deferred_at')::text
             from public.mechanic_jobs j, public.messages m
            where j.id = '9f032600-0000-4000-8000-000000000215'
              and m.id = '9f032600-0000-4000-8000-000000000460'),
  'pending|pending|true', 'the quote is still pending and the summary still open');

-- «Sí, apruebo» on the same summary, later: the only tap that approves.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
reset role;
update public.mechanic_jobs set status = 'CANCELADO' where id = '9f032600-0000-4000-8000-000000000215';
set local role service_role;
select throws_ok(
  $$select public.apply_whatsapp_job_action('9f032600-0000-4000-8000-000000000215',
      'approve_quote', 'wamid.review.tap.3', '{}'::jsonb, 'wamid.review.confirm', 1760000000002)$$,
  '23514', 'El trabajo está cancelado', 'nor is it approved from a summary sent before');
reset role;
select is((select quotation_status from public.mechanic_jobs where id = '9f032600-0000-4000-8000-000000000215'),
  'pending', 'and its quote stays as it was, for when the cancellation is undone');
update public.mechanic_jobs set status = pg_temp.r379_status() where id = '9f032600-0000-4000-8000-000000000215';
set local role service_role;
select lives_ok(
  $$select public.apply_whatsapp_job_action('9f032600-0000-4000-8000-000000000215',
      'approve_quote', 'wamid.review.tap.3', '{}'::jsonb, 'wamid.review.confirm', 1760000000002)$$,
  '«Sí, apruebo» applies');
reset role;
select set_config('request.jwt.claims', '{}', true);

select is((select quotation_status from public.mechanic_jobs
            where id = '9f032600-0000-4000-8000-000000000215'),
  'approved', 'the quote is approved');
select is((select m.content from public.messages m
            where m.conversation_id = '9f032600-0000-4000-8000-000000000312'
              and m.metadata->>'client_message_id' = 'card-reply:wamid.review.tap.3'),
  'Listo, Camila: quedó aprobado el presupuesto de $68.000. Empezamos con tu Trek Marlin 7 y te avisamos por aquí apenas esté lista.',
  'the approval answer names the total and the bike');
select is((select string_agg(metadata->>'status', '|' order by id) from public.messages
            where id in ('9f032600-0000-4000-8000-000000000440', '9f032600-0000-4000-8000-000000000460')),
  'accepted|accepted', 'the summary and the template card both show approved');

-- Tapping «Revisar y aprobar» again after approving is the same decision.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
select is((public.apply_whatsapp_job_action('9f032600-0000-4000-8000-000000000215',
      'review_quote', 'wamid.review.tap.4', '{}'::jsonb, 'wamid.review.card', 1760000000001))
      ->>'repeated_answer',
  'true', 'a review tap on an approved quote is a quiet repeat');
reset role;
select set_config('request.jwt.claims', '{}', true);

select is((select count(*)::integer from public.whatsapp_outbox o
            where o.tenant_id = '9f032600-0000-4000-8000-000000000001'
              and o.request->>'actionType' = 'confirm_quote'),
  1, 'and it sends no second summary');

select ok(not has_function_privilege('authenticated',
    'public.whatsapp_quote_confirmation_internal(uuid,uuid,uuid,text,uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.whatsapp_quote_confirmation_internal(uuid,uuid,uuid,text,uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.workshop_quote_review_step_internal(uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.workshop_quote_review_summary_internal(public.mechanic_jobs,text)', 'EXECUTE'),
  'the new helpers are closed to every caller role');

select * from finish();
rollback;
