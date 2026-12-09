begin;
select plan(42);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- B6.1 y B6.2 (20261209100000 y 20261209101000): «Puede retirarla» al pasar a Retiro sin
-- servicio, y los recordatorios del presupuesto sin respuesta y de la bici sin
-- retirar, en sombra hasta que el interruptor diga `on`. Todo es sintético,
-- a horas fijas de noviembre de 2026 (Chile, -03): el lunes 2, el jueves 5,
-- el sábado 7 y el jueves 12. El taller abre de lunes a viernes de 10:30 a
-- 19:00 y los sábados de 10:30 a 15:30. El despacho real a Meta queda
-- apagado en la transacción.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b6200000-0000-4000-8000-000000000001', 'Recuerda', 'recuerda@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('b6200000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-recuerda@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'b6200000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b6200000-0000-4000-8000-000000000091', 'b6200000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('b6200000-0000-4000-8000-000000000131', 'b6200000-0000-4000-8000-000000000001',
   'recuerda-test', 'Sintético', true);
insert into public.website_settings (tenant_id, key, value) values
  ('b6200000-0000-4000-8000-000000000001', 'store_url', 'https://recuerda.example.invalid/'),
  ('b6200000-0000-4000-8000-000000000001', 'seo_geo_latitude', '-33.0245'),
  ('b6200000-0000-4000-8000-000000000001', 'seo_geo_longitude', '-71.5518'),
  ('b6200000-0000-4000-8000-000000000001', 'store_name', 'Taller Sintético'),
  ('b6200000-0000-4000-8000-000000000001', 'contact_address', 'Calle Falsa 123, Viña del Mar, Chile'),
  ('b6200000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods',
    jsonb_build_array(
      jsonb_build_object('open', jsonb_build_object('day', 1, 'time', '1030'), 'close', jsonb_build_object('day', 1, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 2, 'time', '1030'), 'close', jsonb_build_object('day', 2, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 3, 'time', '1030'), 'close', jsonb_build_object('day', 3, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 4, 'time', '1030'), 'close', jsonb_build_object('day', 4, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 5, 'time', '1030'), 'close', jsonb_build_object('day', 5, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 6, 'time', '1030'), 'close', jsonb_build_object('day', 6, 'time', '1530')))
  )::text);
insert into public.company_settings (tenant_id, key, value) values
  ('b6200000-0000-4000-8000-000000000001', 'workshop_notices_started_at', '2026-11-01T09:00:00Z');
insert into public.chile_public_holidays (holiday_date, name, source)
values ('2026-11-16', 'Feriado de prueba', 'prueba')
on conflict do nothing;

select is(
  public.record_whatsapp_template_reviews_v1('b6200000-0000-4000-8000-000000000001', jsonb_build_array(
    jsonb_build_object('name', 'taller_puede_retirar_v1', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_presupuesto_recordatorio_v1', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_retiro_recordatorio_v1', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'))),
  3, 'las tres plantillas nuevas están aprobadas');

insert into public.customers (id, tenant_id, name, phone, email, auth_user_id, is_active) values
  ('b6200000-0000-4000-8000-000000000011', 'b6200000-0000-4000-8000-000000000001',
   'Camila Prueba', '+56 9 1111 2222', null, null, true),
  ('b6200000-0000-4000-8000-000000000012', 'b6200000-0000-4000-8000-000000000001',
   'Diego Prueba', '+56 9 3333 4444', null, null, true);

insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
select v.id::uuid, 'b6200000-0000-4000-8000-000000000001', v.name, v.code, v.phase, v.sort_order, false, true
  from (values
    ('b6200000-0000-4000-8000-000000000501', 'Esperando Aprobación', 'ESPERANDO_APROBACION', 'waiting', 20),
    ('b6200000-0000-4000-8000-000000000502', 'En Curso', 'EN_CURSO', 'in_progress', 30),
    ('b6200000-0000-4000-8000-000000000503', 'Terminado', 'FINALIZADO', 'complete', 60),
    ('b6200000-0000-4000-8000-000000000504', 'Retiro sin servicio', 'RETIRO_SIN_SERVICIO', 'complete', 65),
    ('b6200000-0000-4000-8000-000000000505', 'Entregado', 'ENTREGADO', 'complete', 70)
  ) as v(id, name, code, phase, sort_order)
 where not exists (
   select 1 from public.job_statuses existing
    where existing.tenant_id = 'b6200000-0000-4000-8000-000000000001' and existing.code = v.code);
create temporary table st on commit drop as
select code, id, stage from public.job_statuses
 where tenant_id = 'b6200000-0000-4000-8000-000000000001';

select is(
  (select string_agg(code || ':' || coalesce(stage, '-'), ',' order by code) from st
    where code in ('ESPERANDO_APROBACION', 'EN_CURSO', 'FINALIZADO', 'RETIRO_SIN_SERVICIO', 'ENTREGADO')),
  'EN_CURSO:taller,ENTREGADO:cerrado,ESPERANDO_APROBACION:con_cliente,FINALIZADO:para_retirar,RETIRO_SIN_SERVICIO:para_retirar',
  'cada estado de la prueba está en su etapa');

-- Los trabajos, sembrados sin sus comandos.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type,
  workflow_kind, intake_kind, status, status_id, approved_by_customer, quotation_status,
  client_request, total_cost, created_by)
select v.id::uuid, 'b6200000-0000-4000-8000-000000000001', v.customer::uuid, v.number, 'service',
       'quotation', 'bike', v.code, (select id from st where code = v.code), false, v.quote,
       'Mantención', 20000, 'b6200000-0000-4000-8000-000000000091'
  from (values
    -- R1: se devuelve sin servicio el jueves 5 a las 10:00.
    ('b6200000-0000-4000-8000-000000000201', 'b6200000-0000-4000-8000-000000000011', 'PG-R1', 'RETIRO_SIN_SERVICIO', 'rejected'),
    -- Q1: presupuesto enviado el jueves 5 a las 10:00, sin respuesta.
    ('b6200000-0000-4000-8000-000000000211', 'b6200000-0000-4000-8000-000000000011', 'PG-Q1', 'ESPERANDO_APROBACION', 'pending'),
    -- Q2: lo mismo, pero el cliente contestó en el chat.
    ('b6200000-0000-4000-8000-000000000212', 'b6200000-0000-4000-8000-000000000012', 'PG-Q2', 'ESPERANDO_APROBACION', 'pending'),
    -- Q3: el presupuesto ya está aprobado.
    ('b6200000-0000-4000-8000-000000000213', 'b6200000-0000-4000-8000-000000000011', 'PG-Q3', 'ESPERANDO_APROBACION', 'approved'),
    -- Q4: sin el sí anotado, pero ya se está trabajando.
    ('b6200000-0000-4000-8000-000000000214', 'b6200000-0000-4000-8000-000000000011', 'PG-Q4', 'EN_CURSO', 'pending'),
    -- P1: lista el lunes 2 a las 10:00 y sigue sin retirar.
    ('b6200000-0000-4000-8000-000000000221', 'b6200000-0000-4000-8000-000000000011', 'PG-P1', 'FINALIZADO', 'approved'),
    -- P2: lista el lunes 2; el cliente escribió el miércoles 4.
    ('b6200000-0000-4000-8000-000000000222', 'b6200000-0000-4000-8000-000000000012', 'PG-P2', 'FINALIZADO', 'approved'),
    -- P3: lista el lunes 2 y ya entregada.
    ('b6200000-0000-4000-8000-000000000223', 'b6200000-0000-4000-8000-000000000011', 'PG-P3', 'ENTREGADO', 'approved')
  ) as v(id, customer, number, code, quote);

insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at, from_status,
  to_status, to_status_id, to_stage, to_phase, to_triggers_completion, to_triggers_delivery, actor_user_id)
values ('b6200000-0000-4000-8000-000000000301', 'b6200000-0000-4000-8000-000000000001',
        'b6200000-0000-4000-8000-000000000201', '2026-11-05 10:00:00-03', 'EN_CURSO',
        'RETIRO_SIN_SERVICIO', (select id from st where code = 'RETIRO_SIN_SERVICIO'), 'para_retirar',
        'complete', false, false, 'b6200000-0000-4000-8000-000000000091');
set local session_replication_role = origin;

-- Los chats de los avisos ya enviados: uno por cliente.
insert into public.conversations (id, tenant_id, type, channel, status, counterparty_type, is_group,
  context_type, context_id, created_by, last_message_at) values
  ('b6200000-0000-4000-8000-000000000401', 'b6200000-0000-4000-8000-000000000001', 'support', 'whatsapp',
   'active', 'customer', false, 'job', 'b6200000-0000-4000-8000-000000000211',
   'b6200000-0000-4000-8000-000000000091', '2026-11-05 10:00:00-03'),
  ('b6200000-0000-4000-8000-000000000402', 'b6200000-0000-4000-8000-000000000001', 'support', 'whatsapp',
   'active', 'customer', false, 'job', 'b6200000-0000-4000-8000-000000000212',
   'b6200000-0000-4000-8000-000000000091', '2026-11-05 10:00:00-03');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at) values
  -- Los avisos que salieron (del taller).
  ('b6200000-0000-4000-8000-000000000611', 'b6200000-0000-4000-8000-000000000401',
   'b6200000-0000-4000-8000-000000000091', 'b6200000-0000-4000-8000-000000000001',
   'presupuesto Q1', 'text', 'outbound', '2026-11-05 10:00:00-03'),
  ('b6200000-0000-4000-8000-000000000612', 'b6200000-0000-4000-8000-000000000402',
   'b6200000-0000-4000-8000-000000000091', 'b6200000-0000-4000-8000-000000000001',
   'presupuesto Q2', 'text', 'outbound', '2026-11-05 10:00:00-03'),
  ('b6200000-0000-4000-8000-000000000621', 'b6200000-0000-4000-8000-000000000401',
   'b6200000-0000-4000-8000-000000000091', 'b6200000-0000-4000-8000-000000000001',
   'lista P1', 'text', 'outbound', '2026-11-02 10:00:00-03'),
  ('b6200000-0000-4000-8000-000000000622', 'b6200000-0000-4000-8000-000000000402',
   'b6200000-0000-4000-8000-000000000091', 'b6200000-0000-4000-8000-000000000001',
   'lista P2', 'text', 'outbound', '2026-11-02 10:00:00-03'),
  -- Lo que escribió Diego: sobre el presupuesto (jueves 5) y sobre el retiro (miércoles 4).
  ('b6200000-0000-4000-8000-000000000631', 'b6200000-0000-4000-8000-000000000402',
   null, 'b6200000-0000-4000-8000-000000000001',
   'lo veo y les aviso', 'text', 'inbound', '2026-11-05 12:00:00-03'),
  ('b6200000-0000-4000-8000-000000000632', 'b6200000-0000-4000-8000-000000000402',
   null, 'b6200000-0000-4000-8000-000000000001',
   'paso el viernes', 'text', 'inbound', '2026-11-04 18:00:00-03');

-- Los avisos ya enviados que los recordatorios siguen.
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, actor_id, recipient, state, template_name, message_id, attempt_count,
  available_at, expires_at, sent_at)
select v.id::uuid, 'b6200000-0000-4000-8000-000000000001', v.job::uuid, v.customer::uuid, v.kind,
       'whatsapp', gen_random_uuid(), v.at::timestamptz, 'b6200000-0000-4000-8000-000000000091',
       v.phone, 'sent', 'taller_sintetica', v.message::uuid, 1,
       v.at::timestamptz, v.at::timestamptz + interval '1 day', v.at::timestamptz
  from (values
    ('b6200000-0000-4000-8000-000000000711', 'b6200000-0000-4000-8000-000000000211', 'b6200000-0000-4000-8000-000000000011', 'quote_ready', '2026-11-05 10:00:00-03', '56911112222', 'b6200000-0000-4000-8000-000000000611'),
    ('b6200000-0000-4000-8000-000000000712', 'b6200000-0000-4000-8000-000000000212', 'b6200000-0000-4000-8000-000000000012', 'quote_ready', '2026-11-05 10:00:00-03', '56933334444', 'b6200000-0000-4000-8000-000000000612'),
    ('b6200000-0000-4000-8000-000000000713', 'b6200000-0000-4000-8000-000000000213', 'b6200000-0000-4000-8000-000000000011', 'quote_ready', '2026-11-05 10:00:00-03', '56911112222', 'b6200000-0000-4000-8000-000000000611'),
    ('b6200000-0000-4000-8000-000000000714', 'b6200000-0000-4000-8000-000000000214', 'b6200000-0000-4000-8000-000000000011', 'quote_ready', '2026-11-05 10:00:00-03', '56911112222', 'b6200000-0000-4000-8000-000000000611'),
    ('b6200000-0000-4000-8000-000000000721', 'b6200000-0000-4000-8000-000000000221', 'b6200000-0000-4000-8000-000000000011', 'ready', '2026-11-02 10:00:00-03', '56911112222', 'b6200000-0000-4000-8000-000000000621'),
    ('b6200000-0000-4000-8000-000000000722', 'b6200000-0000-4000-8000-000000000222', 'b6200000-0000-4000-8000-000000000012', 'ready', '2026-11-02 10:00:00-03', '56933334444', 'b6200000-0000-4000-8000-000000000622'),
    ('b6200000-0000-4000-8000-000000000723', 'b6200000-0000-4000-8000-000000000223', 'b6200000-0000-4000-8000-000000000011', 'ready', '2026-11-02 10:00:00-03', '56911112222', 'b6200000-0000-4000-8000-000000000621')
  ) as v(id, job, customer, kind, at, phone, message);

create temporary view recuerda as
select job.job_number, notice.kind, notice.occurrence, notice.state, notice.reason,
       notice.template_name, notice.available_at, notice.message_id
  from public.workshop_customer_notices notice
  join public.mechanic_jobs job on job.id = notice.job_id and job.tenant_id = notice.tenant_id
 where notice.tenant_id = 'b6200000-0000-4000-8000-000000000001'
   and notice.channel = 'whatsapp'
   and notice.kind in ('released', 'quote_reminder', 'pickup_reminder');

-- ---------------------------------------------------------------------------
-- La hora abierta del taller
-- ---------------------------------------------------------------------------

select is(public.workshop_notice_open_slot_internal('b6200000-0000-4000-8000-000000000001',
            '2026-11-05 12:00:00-03'), '2026-11-05 12:00:00-03'::timestamptz,
  'en horario, la misma hora');
select is(public.workshop_notice_open_slot_internal('b6200000-0000-4000-8000-000000000001',
            '2026-11-05 08:00:00-03'), '2026-11-05 10:30:00-03'::timestamptz,
  'antes de abrir, a la hora de abrir');
select is(public.workshop_notice_open_slot_internal('b6200000-0000-4000-8000-000000000001',
            '2026-11-07 16:00:00-03'), '2026-11-09 10:30:00-03'::timestamptz,
  'el sábado después de las 15:30 salta el domingo: lunes a las 10:30');
select is(public.workshop_notice_open_slot_internal('b6200000-0000-4000-8000-000000000001',
            '2026-11-13 20:00:00-03'), '2026-11-14 10:30:00-03'::timestamptz,
  'el viernes de noche, el sábado a las 10:30');
select is(public.workshop_notice_open_slot_internal('b6200000-0000-4000-8000-000000000001',
            '2026-11-15 11:00:00-03'), '2026-11-17 10:30:00-03'::timestamptz,
  'el domingo antes de un lunes feriado, el martes');
select is(public.workshop_notice_open_slot_internal('b6100000-0000-4000-8000-0000000000ff',
            '2026-11-08 11:00:00-03'), '2026-11-08 11:00:00-03'::timestamptz,
  'sin horario publicado, la hora tal cual');

-- ---------------------------------------------------------------------------
-- Jueves 5, 10:15: «Puede retirarla» y los recordatorios de retiro, en sombra
-- ---------------------------------------------------------------------------

select is(public.workshop_notice_reminders_mode_internal('b6200000-0000-4000-8000-000000000001'),
  'shadow', 'sin fila, los recordatorios parten en sombra');

select ok((public.process_workshop_customer_notices_v1('2026-11-05 10:15:00-03') ->> 'in_hours')::boolean,
  'la pasada del jueves 5 a las 10:15');

select is((select state || ':' || template_name from recuerda where job_number = 'PG-R1' and kind = 'released'),
  'sent:taller_puede_retirar_v1', 'Retiro sin servicio avisa «Puede retirarla»');
select is((select message.content from recuerda
             join public.messages message on message.id = recuerda.message_id
            where recuerda.job_number = 'PG-R1' and recuerda.kind = 'released'),
  'Hola Camila, tu bicicleta ya está disponible para el retiro en el taller. Puedes pasar de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30. Si necesitas coordinar el retiro, avísanos por aquí.',
  'con el texto aprobado y el horario del taller');
select ok((select outbox.request -> 'templateComponents' -> 0 -> 'parameters' -> 0 ->> 'type' = 'location'
             and outbox.request -> 'templateComponents' -> 2 ->> 'sub_type' = 'url'
             from recuerda
             join public.whatsapp_outbox outbox on outbox.message_id = recuerda.message_id
            where recuerda.job_number = 'PG-R1' and recuerda.kind = 'released'),
  'con el mapa arriba y «Ver mi trabajo»');
select is((select count(*)::integer from public.workshop_customer_notices notice
            where notice.tenant_id = 'b6200000-0000-4000-8000-000000000001'
              and notice.job_id = 'b6200000-0000-4000-8000-000000000201' and notice.kind = 'ready'), 0,
  'y no es «lista para retiro»');

select is((select state || ':' || reason || ':' || occurrence from recuerda
            where job_number = 'PG-P1' and kind = 'pickup_reminder'),
  'skipped:shadow:1', 'la bici lista hace 3 días se anota en sombra, sin salir');
select is((select available_at from recuerda where job_number = 'PG-P1' and kind = 'pickup_reminder'),
  '2026-11-05 10:30:00-03'::timestamptz, 'para la hora en que abre el taller');
select is((select state || ':' || reason from recuerda where job_number = 'PG-P2' and kind = 'pickup_reminder'),
  'skipped:customer_in_contact', 'el cliente que escribió en los últimos 3 días no recibe recordatorio');
select is((select count(*)::integer from recuerda where job_number = 'PG-P3'), 0,
  'una bici ya entregada no anota nada');

-- ---------------------------------------------------------------------------
-- Sábado 7, 10:30: el interruptor en `on` y los recordatorios del presupuesto
-- ---------------------------------------------------------------------------

insert into public.company_settings (tenant_id, key, value) values
  ('b6200000-0000-4000-8000-000000000001', 'workshop_notice_reminders_mode', 'on');

select is((select min(due.due_at) from public.workshop_notice_reminders_due_internal(
             'b6200000-0000-4000-8000-000000000001', '2026-11-07 00:00:00-03', 'infinity') due),
  '2026-11-07 10:00:00-03'::timestamptz, 'lo siguiente que vence es el presupuesto de Q1, a los 2 días');
select ok(public.workshop_notices_next_due_internal('2026-11-07 09:00:00-03') <= '2026-11-07 10:00:00-03',
  'y la pasada sabe volver a esa hora sin que nadie escriba');

select ok((public.process_workshop_customer_notices_v1('2026-11-07 10:30:00-03') ->> 'in_hours')::boolean,
  'la pasada del sábado 7 a las 10:30');

select is((select state || ':' || template_name from recuerda where job_number = 'PG-Q1' and kind = 'quote_reminder'),
  'sent:taller_presupuesto_recordatorio_v1', 'el presupuesto sin respuesta se recuerda');
select is((select message.content from recuerda
             join public.messages message on message.id = recuerda.message_id
            where recuerda.job_number = 'PG-Q1' and recuerda.kind = 'quote_reminder'),
  'Hola Camila, te escribimos por el presupuesto de tu bicicleta que te enviamos hace unos días y que todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo conversamos por aquí.',
  'con el texto aprobado');
select is((select outbox.request ->> 'actionType' from recuerda
             join public.whatsapp_outbox outbox on outbox.message_id = recuerda.message_id
            where recuerda.job_number = 'PG-Q1' and recuerda.kind = 'quote_reminder'),
  'review_quote', 'y «Revisar y aprobar» pide el resumen, como el presupuesto');
select is((select state || ':' || reason from recuerda where job_number = 'PG-Q2' and kind = 'quote_reminder'),
  'skipped:customer_replied', 'el cliente que contestó en el chat no recibe recordatorio');
select is((select count(*)::integer from recuerda where job_number in ('PG-Q3', 'PG-Q4')), 0,
  'ni el presupuesto aprobado ni el trabajo que ya entró al taller');

-- ---------------------------------------------------------------------------
-- Jueves 12: el segundo recordatorio de retiro, a los 10 días
-- ---------------------------------------------------------------------------

select ok((public.process_workshop_customer_notices_v1('2026-11-12 10:05:00-03') ->> 'in_hours')::boolean,
  'la pasada del jueves 12 a las 10:05');
select is((select state || ':' || occurrence from recuerda
            where job_number = 'PG-P1' and kind = 'pickup_reminder' and occurrence = 2),
  'pending:2', 'el de los 10 días, con el interruptor en on');
select is((select available_at from recuerda
            where job_number = 'PG-P1' and kind = 'pickup_reminder' and occurrence = 2),
  '2026-11-12 10:30:00-03'::timestamptz, 'espera a que abra el taller');
select is((select state || ':' || occurrence from recuerda
            where job_number = 'PG-P2' and kind = 'pickup_reminder' and occurrence = 2),
  'pending:2', 'cada vez se mira sola: el de los 10 días sale aunque el de los 3 se calló (20261209101000)');
select ok(public.workshop_notices_next_due_internal('2026-11-12 10:06:00-03') <= '2026-11-12 10:30:00-03',
  'la pasada vuelve a las 10:30');

select ok((public.process_workshop_customer_notices_v1('2026-11-12 10:31:00-03') ->> 'in_hours')::boolean,
  'la pasada del jueves 12 a las 10:31');
select is((select state || ':' || template_name from recuerda
            where job_number = 'PG-P1' and kind = 'pickup_reminder' and occurrence = 2),
  'sent:taller_retiro_recordatorio_v1', 'sale el recordatorio de retiro');
select is((select message.content from recuerda
             join public.messages message on message.id = recuerda.message_id
            where recuerda.job_number = 'PG-P1' and recuerda.kind = 'pickup_reminder' and recuerda.occurrence = 2),
  'Hola Camila, te recordamos que el trabajo de tu bicicleta está terminado y listo para el retiro. Puedes pasar de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30. Si necesitas coordinar el retiro, avísanos por aquí.',
  'con el texto aprobado');
select is((select string_agg(occurrence::text || ':' || coalesce(reason, state), ',' order by occurrence)
             from recuerda where job_number = 'PG-P1' and kind = 'pickup_reminder'),
  '1:shadow,2:sent', 'cada vez en su fila');

-- ---------------------------------------------------------------------------
-- Lo que ve la revisión de Claude, la página y el interruptor
-- ---------------------------------------------------------------------------

select is((select string_agg(aviso.item ->> 'aviso', ',' order by aviso.ord)
             from jsonb_array_elements(
               public.chat_review_job_card_internal(
                 (select job from public.mechanic_jobs job where job.id = 'b6200000-0000-4000-8000-000000000221')
               ) -> 'avisos') with ordinality as aviso(item, ord)),
  'bici lista para retiro,recordatorio de retiro',
  'la revisión nombra el recordatorio y no ve lo anotado en sombra');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'b6200000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'b6200000-0000-4000-8000-000000000091', true);
select is(public.workshop_customer_notice_overview_v1('b6200000-0000-4000-8000-000000000001') ->> 'reminders_mode',
  'on', 'la página de avisos lee el modo');
select is(public.update_workshop_customer_notice_settings_v1('b6200000-0000-4000-8000-000000000001',
            jsonb_build_object('reminders_mode', 'off')) ->> 'reminders_mode',
  'off', 'y lo cambia');
select throws_ok(
  $$select public.update_workshop_customer_notice_settings_v1('b6200000-0000-4000-8000-000000000001',
      jsonb_build_object('reminders_mode', 'siempre'))$$,
  '22023', 'workshop_notices_invalid', 'un modo que no existe se rechaza');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select count(*)::integer from public.workshop_notice_reminders_due_internal(
             'b6200000-0000-4000-8000-000000000001', '-infinity', 'infinity')), 0,
  'apagados, no vence ninguno');

-- Las reglas, sueltas
select is(public.workshop_notice_stale_reason_internal('released',
            (select job from public.mechanic_jobs job where job.id = 'b6200000-0000-4000-8000-000000000221')),
  'job_moved_on', '«Puede retirarla» no vale fuera de Retiro sin servicio');
select ok(public.workshop_notice_rearms_internal('released', 'skipped', 'job_moved_on',
            '2026-11-05 10:00:00-03', '2026-11-05 11:00:00-03'),
  'y se rearma como «lista» si fue un falso comienzo');

select * from finish();
rollback;
