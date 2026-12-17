begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- El aviso de mantención que pide el cliente (20261218015000). Todo es
-- sintético y se deshace al final; el despacho real a Meta queda apagado.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('dba00000-0000-4000-8000-000000000001', 'Taller Aviso', 'aviso@example.invalid', 'America/Santiago', true),
  ('dba00000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-aviso@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('dba00000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-aviso@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('dba00000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'otro-equipo@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in ('dba00000-0000-4000-8000-000000000091', 'dba00000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('dba00000-0000-4000-8000-000000000091', 'dba00000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('dba00000-0000-4000-8000-000000000092', 'dba00000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('dba00000-0000-4000-8000-000000000131', 'dba00000-0000-4000-8000-000000000001', 'aviso-test-a', 'Sintético aviso', true);
insert into public.company_settings (tenant_id, key, value) values
  ('dba00000-0000-4000-8000-000000000001', 'workshop_notice_documents_enabled', 'true');
insert into public.website_settings (tenant_id, key, value) values
  ('dba00000-0000-4000-8000-000000000001', 'store_url', 'https://tienda-aviso.example.invalid'),
  ('dba00000-0000-4000-8000-000000000001', 'store_name', 'Taller Aviso'),
  ('dba00000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods', jsonb_build_array(
    jsonb_build_object('open', jsonb_build_object('day', 1, 'time', '1030'), 'close', jsonb_build_object('day', 1, 'time', '1900')),
    jsonb_build_object('open', jsonb_build_object('day', 2, 'time', '1030'), 'close', jsonb_build_object('day', 2, 'time', '1900'))))::text);

insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('dba00000-0000-4000-8000-000000000011', 'dba00000-0000-4000-8000-000000000001', 'Camila Ejemplo Uno', '+56 9 2323 4545', true),
  ('dba00000-0000-4000-8000-000000000012', 'dba00000-0000-4000-8000-000000000001', 'Diego Ejemplo Dos', '+56 9 2323 4646', true),
  ('dba00000-0000-4000-8000-000000000013', 'dba00000-0000-4000-8000-000000000001', 'Elisa Ejemplo Tres', null, true);

set local session_replication_role = replica;
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('dba00000-0000-4000-8000-000000000041', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011', 'Trek', 'Marlin 7'),
  ('dba00000-0000-4000-8000-000000000042', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000012', 'Oxford', 'Merak'),
  ('dba00000-0000-4000-8000-000000000043', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000013', 'Giant', 'Talon');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind,
  status, approved_by_customer, total_cost, discount_amount, created_by, created_at) values
  ('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011',
   'dba00000-0000-4000-8000-000000000041', 'PG-A1', 'service', 'service', 'bike', 'ENTREGADO', true, 18000, 0, 'dba00000-0000-4000-8000-000000000091', '2026-11-05 11:00-03'),
  ('dba00000-0000-4000-8000-000000000022', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000012',
   'dba00000-0000-4000-8000-000000000042', 'PG-A2', 'service', 'service', 'bike', 'ENTREGADO', true, 22000, 0, 'dba00000-0000-4000-8000-000000000091', '2026-11-05 12:00-03'),
  -- Una rueda suelta de Camila.
  ('dba00000-0000-4000-8000-000000000023', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011',
   null, 'PG-A3', 'service', 'service', 'component', 'ENTREGADO', true, 22000, 0, 'dba00000-0000-4000-8000-000000000091', '2026-11-05 13:00-03'),
  ('dba00000-0000-4000-8000-000000000024', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000013',
   'dba00000-0000-4000-8000-000000000043', 'PG-A4', 'service', 'service', 'bike', 'ENTREGADO', true, 9000, 0, 'dba00000-0000-4000-8000-000000000091', '2026-11-05 14:00-03');
insert into public.mechanic_job_delivery_events (id, tenant_id, job_id, event_kind, occurred_at, recorded_at, actor_id, source, operation_key)
select ('dba00000-0000-4000-8000-00000000040' || n)::uuid, 'dba00000-0000-4000-8000-000000000001',
       ('dba00000-0000-4000-8000-00000000002' || n)::uuid, 'delivered', '2026-11-07 08:00-03', '2026-11-07 08:00-03',
       'dba00000-0000-4000-8000-000000000091', 'status_transition', 'aviso-' || n
  from generate_series(1, 4) n;
insert into public.mechanic_job_delivery_documents (tenant_id, job_id, delivery_event_id, job_number, delivered_at,
  service_warranty_days, service_warranty_expires_at, parts_warranty_months, parts_warranty_expires_at, snapshot)
select 'dba00000-0000-4000-8000-000000000001', ('dba00000-0000-4000-8000-00000000002' || n)::uuid,
       ('dba00000-0000-4000-8000-00000000040' || n)::uuid, 'PG-A' || n, '2026-11-07 08:00-03', 14, '2026-11-21 08:00-03', 2, '2027-01-07 08:00-03',
       jsonb_build_object('work_performed', 'Mantención', 'lines', '[]'::jsonb)
  from generate_series(1, 4) n;
set local session_replication_role = origin;

create function pg_temp.review(p_status text) returns void language sql as $$
  select public.record_whatsapp_template_reviews_v1('dba00000-0000-4000-8000-000000000001', jsonb_build_array(
    jsonb_build_object('name', 'taller_entregada_pdf_v2', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_entregada_pdf_v3', 'language', 'es_CL', 'status', p_status, 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_mantencion_v1', 'language', 'es_CL', 'status', p_status, 'category', 'UTILITY')));
$$;
create function pg_temp.turn(p_value text) returns void language sql as $$
  delete from public.company_settings where tenant_id = 'dba00000-0000-4000-8000-000000000001' and key = 'maintenance_reminder';
  insert into public.company_settings (tenant_id, key, value)
  select 'dba00000-0000-4000-8000-000000000001', 'maintenance_reminder', p_value where p_value is not null;
$$;
-- El aviso de entrega de un trabajo, recién anotado, y con qué plantilla sale.
create function pg_temp.deliver(p_job uuid, p_event uuid, p_at timestamptz) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  delete from public.workshop_customer_notices where job_id = p_job and kind = 'delivered';
  perform public.workshop_notice_enqueue_internal('dba00000-0000-4000-8000-000000000001', p_job, 'delivered', p_event, p_at,
    'dba00000-0000-4000-8000-000000000091', false, true);
  select id into v_id from public.workshop_customer_notices where job_id = p_job and kind = 'delivered' and channel = 'whatsapp';
  perform public.workshop_notice_dispatch_whatsapp_internal(v_id, p_at + interval '4 hours', true);
  return v_id;
end $$;
-- Lo que escribe o toca el cliente en ese chat.
create function pg_temp.says(p_phone text, p_text text, p_notice uuid, p_key text) returns void language plpgsql as $$
declare v_conversation uuid; v_message uuid;
begin
  select conversation_id into v_conversation from public.whatsapp_conversation_bindings
   where tenant_id = 'dba00000-0000-4000-8000-000000000001' and external_wa_id = p_phone limit 1;
  if p_notice is not null then
    select message_id into v_message from public.workshop_customer_notices where id = p_notice;
    set local session_replication_role = replica;
    update public.messages set external_message_id = 'wamid.aviso.' || p_notice where id = v_message;
    set local session_replication_role = origin;
  end if;
  insert into public.messages (conversation_id, sender_id, tenant_id, content, type, metadata, external_provider, external_message_id, message_direction)
  values (v_conversation, null, 'dba00000-0000-4000-8000-000000000001', p_text, 'text',
    jsonb_build_object('raw_payload', jsonb_build_object('message', jsonb_strip_nulls(jsonb_build_object(
      'id', 'wamid.' || p_key,
      'context', case when p_notice is not null then jsonb_build_object('id', 'wamid.aviso.' || p_notice) end,
      'button', case when p_notice is not null then jsonb_build_object('payload', 'respuesta:0', 'text', p_text) end)))),
    'whatsapp', 'wamid.' || p_key, 'inbound');
end $$;
create function pg_temp.reply(p_key text) returns text language sql as $$
  select content from public.messages where tenant_id = 'dba00000-0000-4000-8000-000000000001'
     and metadata->>'client_message_id' = 'maintenance-reply:' || (
       select id from public.messages where tenant_id = 'dba00000-0000-4000-8000-000000000001' and external_message_id = 'wamid.' || p_key);
$$;

-- ---------------------------------------------------------------------------
-- Apagado no cambia nada
-- ---------------------------------------------------------------------------

select pg_temp.review('APPROVED');
select is(public.maintenance_reminder_on_internal('dba00000-0000-4000-8000-000000000001', '56923234545'), false, 'nothing written means off');
create temporary table avisos on commit drop as
  select 'off'::text as name, pg_temp.deliver('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000401', '2026-11-07 08:00-03') as id;
select is((select template_name || ' ' || state from public.workshop_customer_notices join avisos using (id) where name = 'off'),
  'taller_entregada_pdf_v2 sent', 'switched off, the receipt goes out as always');

select pg_temp.turn('56 9 9999 0000, +56923234545');
select is(public.maintenance_reminder_on_internal('dba00000-0000-4000-8000-000000000001', '+56 9 2323 4545'), true, 'a listed number tries it first');
select is(public.maintenance_reminder_on_internal('dba00000-0000-4000-8000-000000000001', '56923234646'), false, 'and nobody else');
select is(public.maintenance_reminder_on_internal('dba00000-0000-4000-8000-000000000001', null), false, 'without a phone there is nothing to switch on');
select pg_temp.turn('on');
select is(public.maintenance_reminder_on_internal('dba00000-0000-4000-8000-000000000001', '56923234646'), true, '«on» is everyone');

select pg_temp.review('PENDING');
insert into avisos select 'pending', pg_temp.deliver('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000401', '2026-11-07 08:00-03');
select is((select template_name from public.workshop_customer_notices join avisos using (id) where name = 'pending'),
  'taller_entregada_pdf_v2', 'until Meta approves the new text, the receipt does not ask');
select pg_temp.review('APPROVED');

-- ---------------------------------------------------------------------------
-- La pregunta va al final del mismo comprobante
-- ---------------------------------------------------------------------------

select ok(public.maintenance_on_internal('dba00000-0000-4000-8000-000000000021', '2026-11-07') in ('2027-04-07', '2027-06-07'),
  'half are offered five months and half seven');
select is((select count(distinct public.maintenance_on_internal(gen_random_uuid(), '2026-11-07')) from generate_series(1, 60)), 2::bigint,
  'both groups get people');

insert into avisos select 'asks', pg_temp.deliver('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000401', '2026-11-07 08:00-03');
create temporary table salio on commit drop as
  select notice.*, outbox.request, message.content from avisos
    join public.workshop_customer_notices notice on notice.id = avisos.id
    join public.whatsapp_outbox outbox on outbox.message_id = notice.message_id
    join public.messages message on message.id = notice.message_id
   where avisos.name = 'asks';
select is((select template_name from salio), 'taller_entregada_pdf_v3', 'switched on, the receipt asks');
select is((select content from salio),
  E'Hola Camila, gracias por dejar tu Trek Marlin 7 en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el 21 de noviembre, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.\n\n¿Quieres que te avisemos en '
    || public.month_name_internal(public.maintenance_on_internal('dba00000-0000-4000-8000-000000000021', '2026-11-07')) || ', cuando le toque la próxima mantención?',
  'the same receipt, with the question at the end');
select is((select jsonb_array_length(request #> '{templateComponents,0,parameters}') from salio), 4, 'its body carries the month too');
select is((select request #>> '{templateComponents,1,index}' from salio), '1', 'the account button comes after «Sí, avísame»');
select matches((select request->>'templateDocumentToken' from salio), '^[A-Za-z0-9_-]{43}$', 'it still carries its PDF');
select is((select details->>'maintenance_question' from salio), (select content from salio), 'what was asked is kept word for word');
select is((select count(*) from public.maintenance_reminders), 0::bigint, 'asking is not a yes');

-- ---------------------------------------------------------------------------
-- «Sí, avísame»
-- ---------------------------------------------------------------------------

select pg_temp.says('56923234545', 'Sí, avísame', (select id from avisos where name = 'asks'), 'si');
select is((select jsonb_build_object('state', state, 'via', asked_via, 'bike', bike_id, 'job', job_id, 'on', due_on, 'text', asked_text = (select content from salio),
             'message', answer_message_id = (select id from public.messages where external_message_id = 'wamid.si')) from public.maintenance_reminders),
  jsonb_build_object('state', 'waiting', 'via', 'whatsapp', 'bike', 'dba00000-0000-4000-8000-000000000041', 'job', 'dba00000-0000-4000-8000-000000000021',
    'on', public.maintenance_on_internal('dba00000-0000-4000-8000-000000000021', '2026-11-07'), 'text', true, 'message', true),
  'the yes is kept with its date, its words and its message');
select is(pg_temp.reply('si'), 'Listo, Camila: te escribimos en '
    || public.month_name_internal(public.maintenance_on_internal('dba00000-0000-4000-8000-000000000021', '2026-11-07'))
    || '. Si más adelante prefieres que no, basta con decirlo por aquí.', 'and it is answered right away');
select pg_temp.says('56923234545', 'Sí, avísame', (select id from avisos where name = 'asks'), 'si2');
select is((select count(*) from public.maintenance_reminders), 1::bigint, 'a second tap adds nothing');
select is(pg_temp.reply('si2'), null, 'nor answers again');
select pg_temp.says('56923234545', 'Sí, avísame', null, 'suelto');
select is((select count(*) from public.maintenance_reminders), 1::bigint, 'the same words without the button are only words');

-- ---------------------------------------------------------------------------
-- El día que toca
-- ---------------------------------------------------------------------------

select is((select count(*) from public.maintenance_due_internal('dba00000-0000-4000-8000-000000000001', now())), 0::bigint, 'nothing leaves before its day');
select is((select due_at from public.maintenance_due_internal('dba00000-0000-4000-8000-000000000001', 'infinity')),
  (public.maintenance_on_internal('dba00000-0000-4000-8000-000000000021', '2026-11-07') + time '11:00') at time zone 'America/Santiago',
  'it is due that day, at eleven');
select ok(public.workshop_notices_next_due_internal(now()) <= (select due_at from public.maintenance_due_internal('dba00000-0000-4000-8000-000000000001', 'infinity')),
  'the pass knows when to come back for it');

update public.maintenance_reminders set due_on = '2026-11-23';
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status, created_by) values
  ('dba00000-0000-4000-8000-000000000025', 'dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011',
   'dba00000-0000-4000-8000-000000000041', 'PG-A5', 'service', 'service', 'bike', 'EN_CURSO', 'dba00000-0000-4000-8000-000000000091');
set local session_replication_role = origin;
select is((select count(*) from public.maintenance_due_internal('dba00000-0000-4000-8000-000000000001', '2026-11-24 12:00-03')), 0::bigint,
  'with the bike in the workshop it waits');
set local session_replication_role = replica;
update public.mechanic_jobs set status = 'CANCELADO' where id = 'dba00000-0000-4000-8000-000000000025';
set local session_replication_role = origin;
select pg_temp.review('PENDING');
select is(public.maintenance_remind_internal('dba00000-0000-4000-8000-000000000001', '2026-11-24 12:00-03'), 0, 'without its template approved it waits too');
select pg_temp.review('APPROVED');
select is(public.maintenance_remind_internal('dba00000-0000-4000-8000-000000000001', '2026-11-24 12:00-03'), 1, 'then it is handed over');
select is(public.maintenance_remind_internal('dba00000-0000-4000-8000-000000000001', '2026-11-24 12:05-03'), 0, 'once');
insert into avisos select 'remind', notice_id from public.maintenance_reminders;
select is((select public.workshop_notice_dispatch_whatsapp_internal(id, '2026-11-24 12:01-03', true) from avisos where name = 'remind'), 'sent', 'and goes out');
select is((select message.content from avisos join public.workshop_customer_notices notice using (id) join public.messages message on message.id = notice.message_id where name = 'remind'),
  'Hola Camila, nos pediste que te avisáramos cuando a tu Trek Marlin 7 le tocara mantención, y ya llegó la fecha. La última fue en noviembre. Puedes traerla los lunes y martes de 10:30 a 19:00. Si prefieres otro momento, respóndenos por aquí.',
  'it says what was asked, when the last one was and when to come');
select is((select request->'templateComponents' from avisos join public.workshop_customer_notices notice using (id) join public.whatsapp_outbox outbox on outbox.message_id = notice.message_id where name = 'remind'),
  '[{"type": "body", "parameters": [{"type": "text", "text": "Camila"}, {"type": "text", "text": "Trek Marlin 7"}, {"type": "text", "text": "La última fue en noviembre"}, {"type": "text", "text": "los lunes y martes de 10:30 a 19:00"}]}]'::jsonb,
  'the three answers are added by the sender');

-- ---------------------------------------------------------------------------
-- Lo que contesta
-- ---------------------------------------------------------------------------

select pg_temp.says('56923234545', 'La llevo esta semana', (select id from avisos where name = 'remind'), 'llevo');
select is(pg_temp.reply('llevo'), 'Perfecto, Camila, te esperamos.', '«La llevo esta semana» is answered');
select pg_temp.says('56923234545', 'Más adelante', (select id from avisos where name = 'remind'), 'luego');
select is((select state || ' ' || (due_on - current_date) from public.maintenance_reminders), 'waiting 60', '«Más adelante» moves it two months');
select is(pg_temp.reply('luego'), 'Sin problema, Camila: te escribimos en ' || public.month_name_internal(current_date + 60) || '.', 'and says when');
update public.maintenance_reminders set due_on = '2026-11-25';
select is(public.maintenance_remind_internal('dba00000-0000-4000-8000-000000000001', '2026-11-26 12:00-03'), 1, 'it goes out again for the same job');
insert into avisos select 'again', notice_id from public.maintenance_reminders;
select is((select public.workshop_notice_dispatch_whatsapp_internal(id, '2026-11-26 12:01-03', true) from avisos where name = 'again'), 'sent', 'a second time');
select pg_temp.says('56923234545', 'No avisarme más', (select id from avisos where name = 'again'), 'nomas');
select is((select state || ' ' || closed_reason from public.maintenance_reminders), 'stopped customer_button', '«No avisarme más» ends it');
select is(pg_temp.reply('nomas'), 'Listo, Camila: no te avisamos más por esto.', 'and is answered');

insert into avisos select 'stopped', pg_temp.deliver('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000401', '2026-12-01 08:00-03');
select is((select template_name from public.workshop_customer_notices join avisos using (id) where name = 'stopped'), 'taller_entregada_pdf_v2',
  'who said no is not asked again');
update public.maintenance_reminders set closed_at = now() - interval '13 months';
insert into avisos select 'year', pg_temp.deliver('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000401', '2026-12-01 08:00-03');
select is((select template_name from public.workshop_customer_notices join avisos using (id) where name = 'year'), 'taller_entregada_pdf_v3', 'until a year has passed');

-- Una rueda suelta no lleva la pregunta.
insert into avisos select 'wheel', pg_temp.deliver('dba00000-0000-4000-8000-000000000023', 'dba00000-0000-4000-8000-000000000403', '2026-11-07 08:00-03');
select is((select template_name from public.workshop_customer_notices join avisos using (id) where name = 'wheel'), 'taller_entregada_pdf_v2', 'a loose wheel is not asked about');

-- «Basta con decirlo por aquí».
insert into avisos select 'diego', pg_temp.deliver('dba00000-0000-4000-8000-000000000022', 'dba00000-0000-4000-8000-000000000402', '2026-11-07 08:00-03');
select pg_temp.says('56923234646', 'Sí, avísame', (select id from avisos where name = 'diego'), 'diego-si');
select pg_temp.says('56923234646', 'Hola, no me funciona el cambio', null, 'diego-cambio');
select is((select state from public.maintenance_reminders where customer_id = 'dba00000-0000-4000-8000-000000000012'), 'waiting', 'a problem with the bike is not a no');
select pg_temp.says('56923234646', 'Mejor no me avisen, gracias', null, 'diego-no');
select is((select state || ' ' || closed_reason from public.maintenance_reminders where customer_id = 'dba00000-0000-4000-8000-000000000012'),
  'stopped customer_said', 'saying it in the chat ends it');
select is(pg_temp.reply('diego-no'), 'Listo, Diego: no te avisamos más por esto.', 'and is answered');
select is((select string_agg(said, ' | ' order by said) from unnest(array['no me avisen más', 'ya no quiero el aviso', 'dejen de escribirme', 'Prefiero que no me avisen',
    'no me manden más mensajes', 'No necesito ese recordatorio', 'No avisarme más', 'Stop',
    'no me han avisado todavía', 'no he podido ir', 'me avisas cuando esté lista?', 'no quiero cambiar la cadena', 'avísame más tarde', 'no me mandaste el presupuesto']) said
    where public.maintenance_says_stop_internal(said)),
  (select string_agg(said, ' | ' order by said) from unnest(array['no me avisen más', 'ya no quiero el aviso', 'dejen de escribirme', 'Prefiero que no me avisen',
    'no me manden más mensajes', 'No necesito ese recordatorio', 'No avisarme más', 'Stop']) said),
  'only a no about being written to counts as one');

-- ---------------------------------------------------------------------------
-- Vuelve antes: la fecha se corre sola
-- ---------------------------------------------------------------------------

delete from public.maintenance_reminders;
insert into public.maintenance_reminders (tenant_id, customer_id, bike_id, job_id, due_on, asked_via, asked_text) values
  ('dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011', 'dba00000-0000-4000-8000-000000000041',
   'dba00000-0000-4000-8000-000000000021', '2027-01-10', 'whatsapp', 'La pregunta');
insert into avisos select 'back', pg_temp.deliver('dba00000-0000-4000-8000-000000000021', 'dba00000-0000-4000-8000-000000000401', '2026-12-10 08:00-03');
select is((select template_name from public.workshop_customer_notices join avisos using (id) where name = 'back'), 'taller_entregada_pdf_v2', 'who already asked is not asked twice');
select is((select due_on from public.maintenance_reminders), public.maintenance_on_internal('dba00000-0000-4000-8000-000000000021', '2026-12-10'), 'and the date counts from the new delivery');

-- Sin celular, o si apagó los avisos, no sale y queda dicho por qué.
update public.maintenance_reminders set due_on = '2026-12-11';
insert into public.customer_workshop_notice_preferences (tenant_id, customer_id, email_enabled, whatsapp_enabled, updated_at)
values ('dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011', true, false, now());
select is(public.maintenance_remind_internal('dba00000-0000-4000-8000-000000000001', '2026-12-12 12:00-03'), 1, 'who switched notices off is settled');
select is((select reminder.state || ' ' || reminder.closed_reason || ' ' || notice.state from public.maintenance_reminders reminder join public.workshop_customer_notices notice on notice.id = reminder.notice_id),
  'stopped customer_opted_out skipped', 'without writing to them');
delete from public.customer_workshop_notice_preferences where customer_id = 'dba00000-0000-4000-8000-000000000011';

-- ---------------------------------------------------------------------------
-- Quien creó el trabajo ya no está
-- ---------------------------------------------------------------------------

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('dba00000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'administra@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('dba00000-0000-4000-8000-000000000094', 'authenticated', 'authenticated', 'meson@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in ('dba00000-0000-4000-8000-000000000093', 'dba00000-0000-4000-8000-000000000094');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('dba00000-0000-4000-8000-000000000093', 'dba00000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('dba00000-0000-4000-8000-000000000094', 'dba00000-0000-4000-8000-000000000001', 'mechanic', '{}', true);
create function pg_temp.actor(p_actor uuid, p_fallback uuid) returns uuid language sql as $$
  select public.workshop_notice_actor_internal('dba00000-0000-4000-8000-000000000001', p_actor, p_fallback);
$$;
select is(pg_temp.actor('dba00000-0000-4000-8000-000000000094', 'dba00000-0000-4000-8000-000000000091'), 'dba00000-0000-4000-8000-000000000094'::uuid,
  'a notice goes out as whoever made the change');
select is(pg_temp.actor(null, 'dba00000-0000-4000-8000-000000000094'), 'dba00000-0000-4000-8000-000000000094'::uuid, 'or as who opened the job');
update public.user_profiles set is_active = false where user_id in ('dba00000-0000-4000-8000-000000000091', 'dba00000-0000-4000-8000-000000000094');
select is(pg_temp.actor('dba00000-0000-4000-8000-000000000091', 'dba00000-0000-4000-8000-000000000094'), 'dba00000-0000-4000-8000-000000000093'::uuid,
  'and as the shop when neither is there any more');
select is(pg_temp.actor('dba00000-0000-4000-8000-000000000092', null), 'dba00000-0000-4000-8000-000000000093'::uuid, 'never as someone from another shop');
update public.user_profiles set is_active = false where user_id = 'dba00000-0000-4000-8000-000000000093';
select is(pg_temp.actor('dba00000-0000-4000-8000-000000000091', null), null::uuid, 'with nobody left, nobody');
update public.user_profiles set is_active = true where user_id = 'dba00000-0000-4000-8000-000000000091';

-- ---------------------------------------------------------------------------
-- En la ficha de la bicicleta
-- ---------------------------------------------------------------------------

delete from public.maintenance_reminders;
select set_config('request.jwt.claims', '{"sub":"dba00000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'dba00000-0000-4000-8000-000000000091', true);
select is(public.bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000041'),
  '{"can_ask": true, "suggested_on": "2027-05-07"}'::jsonb, 'it offers six months after the last delivery');
select is(public.bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000043')->>'can_ask', 'false', 'without a mobile there is nothing to offer');
select throws_ok($$ select public.set_bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000043', true) $$, '23514', 'maintenance_reminder_not_available',
  'nor to write down');
select is(public.set_bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000041', true) - 'asked_at' - 'suggested_on',
  '{"can_ask": true, "state": "waiting", "due_on": "2027-05-07", "asked_via": "person"}'::jsonb, 'a person writes it down when asked at the counter');
select is(public.set_bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000041', true)->>'state', 'waiting', 'twice is the same');
select is((select count(*) || ' ' || max(noted_by::text) from public.maintenance_reminders), '1 dba00000-0000-4000-8000-000000000091', 'with who did');
select is(public.set_bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000041', false)->>'state', 'stopped', 'and takes it away');
select is((select closed_reason from public.maintenance_reminders), 'person', 'saying it was a person');
select pg_temp.turn(null);
select is(public.bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000041')->>'can_ask', 'false', 'switched off, the page offers nothing');

select set_config('request.jwt.claims', '{"sub":"dba00000-0000-4000-8000-000000000092","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'dba00000-0000-4000-8000-000000000092', true);
select throws_ok($$ select public.bike_maintenance_reminder_v1('dba00000-0000-4000-8000-000000000041') $$, 'P0002', 'bike_not_found', 'another shop does not see the bike');
set local role authenticated;
select is((select count(*) from public.maintenance_reminders), 0::bigint, 'nor who asked to be reminded');
select throws_ok($$ insert into public.maintenance_reminders (tenant_id, customer_id, bike_id, job_id, due_on, asked_via, asked_text)
  values ('dba00000-0000-4000-8000-000000000001', 'dba00000-0000-4000-8000-000000000011', 'dba00000-0000-4000-8000-000000000041', 'dba00000-0000-4000-8000-000000000021', '2027-01-01', 'person', 'No') $$,
  '42501', null, 'nobody writes the table by hand');
reset role;

select * from finish();
rollback;
