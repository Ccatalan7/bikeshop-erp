-- One way to send the workshop quote (20261203180000): `send_job_quote_v1`
-- sends, on a person's request, the very notice the status change sends —
-- same template, PDF and buttons — whatever the job's status or the hour;
-- it reuses the waiting notice, resends a sent one, and says why it cannot.
-- Every line names its wheel or side where the customer reads it. All data
-- is synthetic, rolled back, and dispatch to Meta is disabled here.
begin;
select plan(40);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

update public.whatsapp_outbox_runtime set enabled = false;
insert into public.tenants(id, shop_name) values
  ('9f032a00-0000-4000-8000-000000000001', 'One Way Quote Test'),
  ('9f032a00-0000-4000-8000-000000000002', 'Other Shop');
insert into auth.users(id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('9f032a00-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
  'one-way-staff@example.invalid', '', now(), '{}',
  '{"tenant_id":"9f032a00-0000-4000-8000-000000000001"}', now(), now());
delete from public.user_profiles where user_id = '9f032a00-0000-4000-8000-000000000091';
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values ('9f032a00-0000-4000-8000-000000000091', '9f032a00-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers(id, tenant_id, name, email, phone)
values
  ('9f032a00-0000-4000-8000-000000000111', '9f032a00-0000-4000-8000-000000000001',
   'Camila Torres Soto', 'one-way-customer@example.invalid', '+56 9 0000 0003'),
  ('9f032a00-0000-4000-8000-000000000112', '9f032a00-0000-4000-8000-000000000001',
   'Benjamín Orrego Vera', 'one-way-other@example.invalid', null),
  ('9f032a00-0000-4000-8000-000000000113', '9f032a00-0000-4000-8000-000000000002',
   'Otra Tienda Cliente', 'one-way-foreign@example.invalid', '+56 9 0000 0009');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.bikes(id, tenant_id, customer_id, brand, model)
values ('9f032a00-0000-4000-8000-000000000141', '9f032a00-0000-4000-8000-000000000001',
  '9f032a00-0000-4000-8000-000000000111', 'Trek', 'Marlin 7');
set local session_replication_role = origin;

-- Jobs: the one being diagnosed, one waiting for approval, and the ones that
-- cannot be sent.
insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values
  ('9f032a00-0000-4000-8000-000000000211', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000111', '9f032a00-0000-4000-8000-000000000141',
   'ONE-WAY-1', 'quotation', 'pending', now() + interval '7 days', 'DIAGNOSTICO',
   '9f032a00-0000-4000-8000-000000000091'),
  ('9f032a00-0000-4000-8000-000000000212', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000111', '9f032a00-0000-4000-8000-000000000141',
   'ONE-WAY-2', 'quotation', 'pending', now() + interval '7 days', 'ESPERANDO_APROBACION',
   '9f032a00-0000-4000-8000-000000000091'),
  ('9f032a00-0000-4000-8000-000000000213', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000111', '9f032a00-0000-4000-8000-000000000141',
   'ONE-WAY-NO-LINES', 'quotation', 'pending', now() + interval '7 days', 'DIAGNOSTICO',
   '9f032a00-0000-4000-8000-000000000091'),
  ('9f032a00-0000-4000-8000-000000000214', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000111', '9f032a00-0000-4000-8000-000000000141',
   'ONE-WAY-EXPIRED', 'quotation', 'pending', now() - interval '1 day', 'ESPERANDO_APROBACION',
   '9f032a00-0000-4000-8000-000000000091'),
  ('9f032a00-0000-4000-8000-000000000215', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000112', null,
   'ONE-WAY-NO-MOBILE', 'quotation', 'pending', now() + interval '7 days', 'DIAGNOSTICO',
   '9f032a00-0000-4000-8000-000000000091'),
  ('9f032a00-0000-4000-8000-000000000216', '9f032a00-0000-4000-8000-000000000002',
   '9f032a00-0000-4000-8000-000000000113', null,
   'ONE-WAY-FOREIGN', 'quotation', 'pending', now() + interval '7 days', 'ESPERANDO_APROBACION',
   null),
  ('9f032a00-0000-4000-8000-000000000217', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000111', '9f032a00-0000-4000-8000-000000000141',
   'ONE-WAY-AUTO', 'quotation', 'pending', now() + interval '7 days', 'DIAGNOSTICO',
   '9f032a00-0000-4000-8000-000000000091');
insert into public.mechanic_job_items(id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key, service_configuration_data)
values
  ('9f032a00-0000-4000-8000-000000000291', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Enrayado + centrado', 'service', 1, 22000, 22000,
   'front', '{"which_wheel":"front","wheel_size":"v_26","hole_count":"32","_notes":"RAYOS CON OXIDO"}'),
  ('9f032a00-0000-4000-8000-000000000292', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Enrayado + centrado', 'service', 1, 22000, 22000,
   'rear', '{"which_wheel":"rear","wheel_size":"v_26","hole_count":"32"}'),
  -- Dos líneas iguales sin pregunta de rueda: el lado del chip las distingue.
  ('9f032a00-0000-4000-8000-000000000293', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Regulación de frenos', 'service', 1, 4000, 4000,
   'rear', null),
  ('9f032a00-0000-4000-8000-000000000294', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Regulación  de frenos', 'service', 1, 4000, 4000,
   'front', null),
  ('9f032a00-0000-4000-8000-000000000295', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Disco de freno 160 mm', 'product', 1, 15000, 15000,
   'front', null),
  ('9f032a00-0000-4000-8000-000000000296', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Mantención de maza', 'service', 1, 10000, 10000,
   'none', '{"which_wheel":"both"}'),
  -- Un servicio de toda la bici marcado «delantero» por error: no se dice.
  ('9f032a00-0000-4000-8000-000000000297', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Mantención Full', 'service', 1, 80000, 80000,
   'front', null),
  ('9f032a00-0000-4000-8000-000000000298', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000211', 'Cadena 8 velocidades', 'product', 1, 16000, 16000,
   'none', null),
  ('9f032a00-0000-4000-8000-0000000002a1', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000212', 'Regulación de cambios', 'service', 1, 4000, 4000,
   'none', null),
  ('9f032a00-0000-4000-8000-0000000002a2', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000214', 'Regulación de cambios', 'service', 1, 4000, 4000,
   'none', null),
  ('9f032a00-0000-4000-8000-0000000002a3', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000215', 'Regulación de cambios', 'service', 1, 4000, 4000,
   'none', null),
  ('9f032a00-0000-4000-8000-0000000002a4', '9f032a00-0000-4000-8000-000000000002',
   '9f032a00-0000-4000-8000-000000000216', 'Regulación de cambios', 'service', 1, 4000, 4000,
   'none', null),
  ('9f032a00-0000-4000-8000-0000000002a5', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000217', 'Regulación de cambios', 'service', 1, 4000, 4000,
   'none', null);

insert into public.conversations(id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
values
  ('9f032a00-0000-4000-8000-000000000311', '9f032a00-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'One way', 'job', '9f032a00-0000-4000-8000-000000000211',
   'active', '9f032a00-0000-4000-8000-000000000091'),
  ('9f032a00-0000-4000-8000-000000000312', '9f032a00-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Other customer', null, null,
   'active', '9f032a00-0000-4000-8000-000000000091');
insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active)
values ('9f032a00-0000-4000-8000-000000000611', '9f032a00-0000-4000-8000-000000000001',
  'one-way-phone', 'Synthetic', true);
insert into public.whatsapp_conversation_bindings(id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name)
values
  ('9f032a00-0000-4000-8000-000000000621', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000311', '9f032a00-0000-4000-8000-000000000611',
   '9f032a00-0000-4000-8000-000000000111', '56900000003', '56900000003', 'Camila Torres Soto'),
  ('9f032a00-0000-4000-8000-000000000622', '9f032a00-0000-4000-8000-000000000001',
   '9f032a00-0000-4000-8000-000000000312', '9f032a00-0000-4000-8000-000000000611',
   '9f032a00-0000-4000-8000-000000000112', '56900000004', '56900000004', 'Benjamín Orrego Vera');

insert into public.company_settings(tenant_id, key, value) values
  ('9f032a00-0000-4000-8000-000000000001', 'workshop_quote_review_step', 'on'),
  ('9f032a00-0000-4000-8000-000000000001', 'workshop_notice_documents_enabled', 'true');
insert into public.whatsapp_template_reviews(tenant_id, template_name, template_language, status,
  category, checked_at)
values
  ('9f032a00-0000-4000-8000-000000000001', 'taller_presupuesto_pdf_v2', 'es_CL', 'APPROVED', 'UTILITY', now()),
  ('9f032a00-0000-4000-8000-000000000001', 'taller_presupuesto_pdf_v4', 'es_CL', 'APPROVED', 'UTILITY', now());

create temporary table one_way_results(step text primary key, result jsonb);
grant all on one_way_results to authenticated;

-- 1. The wheel or the side of a line, as the mechanic marked it.
select is(public.job_line_side_internal('service', 'front', '{"which_wheel":"rear"}'),
  'rear_wheel', 'a wheel service says the wheel its wizard asked for');
select is(public.job_line_side_internal('service', 'none', '{"which_wheel":"both"}'),
  'both_wheels', 'both wheels is a side too');
select is(public.job_line_side_internal('service', 'front', null),
  null, 'the side on the chip of a service is not said by itself: it may be a whole-bike service');
select is(public.job_line_side_internal('service', 'rear', null, true),
  'rear', 'it is said when the quote repeats the line');
select is(public.job_line_side_internal('product', 'front', null),
  'front', 'a part always says its side');
select is(public.job_line_side_internal('product', 'none', null, true),
  null, 'a line without a side says nothing');
select is(public.job_line_customer_detail_internal('service', 'rear',
    '{"which_wheel":"rear","wheel_size":"v_27_5","hole_count":"32"}'),
  'Rueda trasera · 27,5" · 32H', 'the customer reads the wheel, its size and its spokes');

-- 2. The PDF names the wheel or the side of every line that has one.
select is(
  (select jsonb_agg(line->'detail' order by ord)
     from jsonb_array_elements(public.job_quote_document_projection_internal(
       '9f032a00-0000-4000-8000-000000000211', '9f032a00-0000-4000-8000-000000000001')->'lines')
       with ordinality as lines(line, ord)),
  '["Rueda delantera · 26\" · 32H", "Rueda trasera · 26\" · 32H", "Trasero", "Delantero", "Delantero", "Ambas ruedas", null, null]'::jsonb,
  'two wheel builds are no longer the same line in the PDF');
select is(
  (select jsonb_agg(line->'detail' order by ord)
     from jsonb_array_elements(public.job_delivery_document_snapshot_internal(
       '9f032a00-0000-4000-8000-000000000001', '9f032a00-0000-4000-8000-000000000211')->'lines')
       with ordinality as lines(line, ord)),
  '["Rueda delantera · 26\" · 32H", "Rueda trasera · 26\" · 32H", "Trasero", "Delantero", "Delantero", "Ambas ruedas", null, null]'::jsonb,
  'the delivery receipt says it too');
select is(
  public.workshop_quote_review_summary_internal(
    (select job from public.mechanic_jobs job where job.id = '9f032a00-0000-4000-8000-000000000211'),
    'Camila'),
  E'Este es el resumen antes de aprobar, Camila:\n\n'
  || E'• Enrayado + centrado, rueda delantera (26", 32H): $22.000\n'
  || E'• Enrayado + centrado, rueda trasera (26", 32H): $22.000\n'
  || E'• Regulación de frenos, trasero: $4.000\n'
  || E'• Regulación de frenos, delantero: $4.000\n'
  || E'• Disco de freno 160 mm (lado delantero): $15.000\n'
  || E'• Mantención de maza, ambas ruedas: $10.000\n'
  || E'• Mantención Full: $80.000\n'
  || E'• Cadena 8 velocidades: $16.000\n\n'
  || E'Total: $173.000\n\n'
  || '¿Confirmas que apruebas el presupuesto?',
  'the summary tells two equal services apart by their side, and invents none');

-- 3. Only the team can send.
select throws_ok(
  $$select public.send_job_quote_v1('9f032a00-0000-4000-8000-000000000211',
      '9f032a00-0000-4000-8000-000000000311')$$,
  '42501', null, 'without a signed-in staff member nothing is sent');

select set_config('request.jwt.claims',
  '{"sub":"9f032a00-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9f032a00-0000-4000-8000-000000000091', true);
set local role authenticated;

-- 4. From the chat, while the job is still being diagnosed.
insert into one_way_results values ('first', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000211', '9f032a00-0000-4000-8000-000000000311'));
insert into one_way_results values ('again', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000211', '9f032a00-0000-4000-8000-000000000311'));
reset role;

select is((select concat_ws('|', result->>'ok', result->>'accepted', result->>'queued',
             result->>'external_status', result->>'template_name', result->>'resent',
             result->>'conversation_id')
             from one_way_results where step = 'first'),
  'true|true|true|queued|taller_presupuesto_pdf_v4|false|9f032a00-0000-4000-8000-000000000311',
  'the quote goes out at once, in that chat, answered like any queued message');
select is((select concat_ws('|', o.request->>'type', o.request->>'templateName',
             o.request->>'actionType', (o.request->>'templateDocumentToken' is not null)::text,
             o.request->>'phoneNumber', o.request->>'conversationId')
             from public.whatsapp_outbox o
            where o.message_id = ((select result->>'message_id' from one_way_results
                                    where step = 'first'))::uuid),
  'template|taller_presupuesto_pdf_v4|review_quote|true|56900000003|9f032a00-0000-4000-8000-000000000311',
  'it is the notice of the status change: the template, its PDF and «Revisar y aprobar»');
select is((select o.request->>'caption'
             from public.whatsapp_outbox o
            where o.message_id = ((select result->>'message_id' from one_way_results
                                    where step = 'first'))::uuid),
  'Hola Camila, en la parte de arriba de este mensaje te dejamos el presupuesto para tu Trek Marlin 7: $173.000. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
  'with the approved text, the bike and the total');
select is((select concat_ws('|', state, template_name, (requested_at is not null)::text,
             requested_by, actor_id, recipient)
             from public.workshop_customer_notices
            where job_id = '9f032a00-0000-4000-8000-000000000211'),
  'sent|taller_presupuesto_pdf_v4|true|9f032a00-0000-4000-8000-000000000091|9f032a00-0000-4000-8000-000000000091|56900000003',
  'the notice records who asked for it');
select is((select concat_ws('|', result->>'ok', result->>'reason', result->>'retry_safe')
             from one_way_results where step = 'again'),
  'false|sent_just_now|false', 'a second tap right away does not send it twice');
select is((select count(*)::integer from public.whatsapp_outbox o
            where o.tenant_id = '9f032a00-0000-4000-8000-000000000001'),
  1, 'one message left for the customer');

-- 5. What the store draws with the notice's code: the button of this
-- message and the wheel of each line.
select is(
  (select concat_ws('|', doc->>'kind', doc #>> '{document,approve_button}',
            doc #>> '{document,lines,1,detail}')
     from (select public.workshop_notice_document_v1(o.request->>'templateDocumentToken') as doc
             from public.whatsapp_outbox o
            where o.message_id = ((select result->>'message_id' from one_way_results
                                    where step = 'first'))::uuid) read),
  'quote|Revisar y aprobar|Rueda trasera · 26" · 32H',
  'the PDF names the button it travels with and the wheel of each line');

-- 6. Later, with the quote changed: it goes again, as another message.
update public.workshop_customer_notices
   set sent_at = sent_at - interval '3 minutes'
 where job_id = '9f032a00-0000-4000-8000-000000000211';
update public.mechanic_job_items set total_price = 20000, unit_price = 20000
 where id = '9f032a00-0000-4000-8000-000000000291';
select set_config('request.jwt.claims',
  '{"sub":"9f032a00-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9f032a00-0000-4000-8000-000000000091', true);
set local role authenticated;
insert into one_way_results values ('resend', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000211', '9f032a00-0000-4000-8000-000000000311'));
select is((select auth.uid()::text), '9f032a00-0000-4000-8000-000000000091',
  'the caller keeps their session after the send');
reset role;

select is((select concat_ws('|', result->>'ok', result->>'resent')
             from one_way_results where step = 'resend'),
  'true|true', 'a sent quote can be sent again');
select is((select count(*)::integer from public.workshop_customer_notices
            where job_id = '9f032a00-0000-4000-8000-000000000211'),
  1, 'still one notice per job and channel');
select is((select array_agg(o.client_message_id order by o.created_at)
             from public.whatsapp_outbox o
            where o.tenant_id = '9f032a00-0000-4000-8000-000000000001'),
  (select array['workshop-notice:' || n.id, 'workshop-notice:' || n.id || ':1']
     from public.workshop_customer_notices n
    where n.job_id = '9f032a00-0000-4000-8000-000000000211'),
  'the resend is a second message with its own key');
select ok((select o.request->>'caption' like '%: $171.000.%'
             from public.whatsapp_outbox o
            where o.message_id = ((select result->>'message_id' from one_way_results
                                    where step = 'resend'))::uuid),
  'and it carries the quote as it is now');

-- 7. The notice of the status change was waiting its five minutes: the
-- request sends that one, not another.
insert into public.workshop_customer_notices(id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, actor_id, recipient, state, available_at, expires_at)
values ('9f032a00-0000-4000-8000-000000000702', '9f032a00-0000-4000-8000-000000000001',
  '9f032a00-0000-4000-8000-000000000212', '9f032a00-0000-4000-8000-000000000111',
  'quote_ready', 'whatsapp', '9f032a00-0000-4000-8000-000000000712', now(),
  '9f032a00-0000-4000-8000-000000000091', '56900000003', 'pending',
  now() + interval '5 minutes', now() + interval '1 day');
select set_config('request.jwt.claims',
  '{"sub":"9f032a00-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9f032a00-0000-4000-8000-000000000091', true);
set local role authenticated;
insert into one_way_results values ('waiting', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000212', null));
-- 8. What cannot be sent says why.
insert into one_way_results values ('no_lines', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000213', '9f032a00-0000-4000-8000-000000000311'));
insert into one_way_results values ('expired', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000214', '9f032a00-0000-4000-8000-000000000311'));
insert into one_way_results values ('no_mobile', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000215', null));
insert into one_way_results values ('other_chat', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000217', '9f032a00-0000-4000-8000-000000000312'));
insert into one_way_results values ('foreign', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000216', null));
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select concat_ws('|', result->>'ok', result->>'resent', result->>'notice_id')
             from one_way_results where step = 'waiting'),
  'true|false|9f032a00-0000-4000-8000-000000000702',
  'the waiting notice is the one that goes, without a chat: to the mobile of the customer');
select is((select concat_ws('|', count(*), max(state), bool_and(requested_by is not null)::text)
             from public.workshop_customer_notices
            where job_id = '9f032a00-0000-4000-8000-000000000212'),
  '1|sent|true', 'and no second notice is left to go out later');
select is((select result->>'reason' from one_way_results where step = 'no_lines'),
  'no_lines', 'a quote without lines is not sent');
select is((select result->>'message' from one_way_results where step = 'no_lines'),
  'El presupuesto todavía no tiene trabajos ni repuestos.',
  'and the reason comes in the workshop''s words');
select is((select result->>'reason' from one_way_results where step = 'expired'),
  'quote_expired', 'an expired quote is not sent');
select is((select result->>'reason' from one_way_results where step = 'no_mobile'),
  'no_mobile', 'without a mobile there is nowhere to send it');
select is((select result->>'reason' from one_way_results where step = 'other_chat'),
  'conversation_mismatch', 'it never goes to the chat of another customer');
select is((select result->>'reason' from one_way_results where step = 'foreign'),
  'job_not_found', 'a job of another shop does not exist for this team');
select is((select count(*)::integer from public.workshop_customer_notices
            where job_id in ('9f032a00-0000-4000-8000-000000000213',
                             '9f032a00-0000-4000-8000-000000000214',
                             '9f032a00-0000-4000-8000-000000000215',
                             '9f032a00-0000-4000-8000-000000000216',
                             '9f032a00-0000-4000-8000-000000000217')),
  0, 'a refusal leaves no notice behind');

update public.mechanic_jobs set quotation_status = 'approved'
 where id = '9f032a00-0000-4000-8000-000000000212';
select set_config('request.jwt.claims',
  '{"sub":"9f032a00-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9f032a00-0000-4000-8000-000000000091', true);
set local role authenticated;
insert into one_way_results values ('approved', public.send_job_quote_v1(
  '9f032a00-0000-4000-8000-000000000212', null));
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select result->>'reason' from one_way_results where step = 'approved'),
  'quote_approved', 'an approved quote is not sent again');

-- 9. The notice of the status change keeps its own rules: it still needs
-- «Esperando aprobación» and the opening hours.
insert into public.workshop_customer_notices(id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, actor_id, recipient, state, available_at, expires_at)
values ('9f032a00-0000-4000-8000-000000000707', '9f032a00-0000-4000-8000-000000000001',
  '9f032a00-0000-4000-8000-000000000217', '9f032a00-0000-4000-8000-000000000111',
  'quote_ready', 'whatsapp', '9f032a00-0000-4000-8000-000000000717', now(),
  '9f032a00-0000-4000-8000-000000000091', '56900000003', 'pending', now(), now() + interval '1 day');
select is(public.workshop_notice_dispatch_whatsapp_internal(
    '9f032a00-0000-4000-8000-000000000707', now(), true),
  'skipped', 'the automatic notice of a job that left «Esperando aprobación» does not go');
select is((select reason from public.workshop_customer_notices
            where id = '9f032a00-0000-4000-8000-000000000707'),
  'job_moved_on', 'for the same reason as before');
update public.mechanic_jobs set status = 'ESPERANDO_APROBACION'
 where id = '9f032a00-0000-4000-8000-000000000217';
update public.workshop_customer_notices
   set state = 'pending', reason = null
 where id = '9f032a00-0000-4000-8000-000000000707';
select is(public.workshop_notice_dispatch_whatsapp_internal(
    '9f032a00-0000-4000-8000-000000000707', now(), false),
  'pending', 'at night the automatic notice waits for the morning');
update public.workshop_customer_notices
   set requested_by = '9f032a00-0000-4000-8000-000000000091', requested_at = now()
 where id = '9f032a00-0000-4000-8000-000000000707';
select is(public.workshop_notice_dispatch_whatsapp_internal(
    '9f032a00-0000-4000-8000-000000000707', now(), false),
  'sent', 'what a person asked for goes at the hour they ask');

-- 10. The grants.
select ok(has_function_privilege('authenticated', 'public.send_job_quote_v1(uuid,uuid)', 'EXECUTE'),
  'the team can send');
select ok(not has_function_privilege('anon', 'public.send_job_quote_v1(uuid,uuid)', 'EXECUTE'),
  'a visitor cannot');
select ok(not has_function_privilege('authenticated',
    'public.job_line_customer_detail_internal(text,text,jsonb,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)', 'EXECUTE'),
  'the internal pieces stay closed');

select * from finish();
rollback;
