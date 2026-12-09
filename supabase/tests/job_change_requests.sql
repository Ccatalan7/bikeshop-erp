begin;
select plan(46);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- B3.3 del ciclo del trabajo (20261209130000): «Pedir aprobación» y
-- «Notificar» un cambio después del sí, y los toques «Sí, háganlo» y «No,
-- gracias». Todo es sintético; el despacho real a Meta queda apagado en la
-- transacción.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b3300000-0000-4000-8000-000000000001', 'Cambios pedidos', 'cambios-pedidos@example.invalid',
   'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('b3300000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-cambios@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'b3300000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b3300000-0000-4000-8000-000000000091', 'b3300000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('b3300000-0000-4000-8000-000000000131', 'b3300000-0000-4000-8000-000000000001',
   'cambios-test', 'Sintético', true);

select is(
  public.record_whatsapp_template_reviews_v1('b3300000-0000-4000-8000-000000000001', jsonb_build_array(
    jsonb_build_object('name', 'taller_cambio_aprobacion_v1', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_cambio_aviso_v1', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'))),
  2, 'las dos plantillas del cambio están aprobadas');

insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('b3300000-0000-4000-8000-000000000011', 'b3300000-0000-4000-8000-000000000001',
   'Camila Prueba', '+56 9 1111 2222', true),
  ('b3300000-0000-4000-8000-000000000012', 'b3300000-0000-4000-8000-000000000001',
   'Diego Prueba', '+56 2 2345 6789', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b3300000-0000-4000-8000-000000000301', 'b3300000-0000-4000-8000-000000000001',
   'b3300000-0000-4000-8000-000000000011', 'Oxford', 'Merak'),
  ('b3300000-0000-4000-8000-000000000302', 'b3300000-0000-4000-8000-000000000001',
   'b3300000-0000-4000-8000-000000000012', 'Trek', 'Marlin 7');

-- J1: el trabajo del cambio. J2: cliente con teléfono fijo. J3: sin
-- aprobación. J4: ya entregado.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
)
select v.id::uuid, 'b3300000-0000-4000-8000-000000000001', v.number, v.customer::uuid, v.bike::uuid,
       'quotation', 'pending', now() + interval '7 days', 'PENDIENTE',
       (select id from public.job_statuses
         where tenant_id = 'b3300000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
       'NORMAL', 'Mantención', 0, 'b3300000-0000-4000-8000-000000000091'
  from (values
    ('b3300000-0000-4000-8000-000000000201', 'PG-C1', 'b3300000-0000-4000-8000-000000000011', 'b3300000-0000-4000-8000-000000000301'),
    ('b3300000-0000-4000-8000-000000000202', 'PG-C2', 'b3300000-0000-4000-8000-000000000012', 'b3300000-0000-4000-8000-000000000302'),
    ('b3300000-0000-4000-8000-000000000203', 'PG-C3', 'b3300000-0000-4000-8000-000000000011', 'b3300000-0000-4000-8000-000000000301')
  ) as v(id, number, customer, bike);
set local session_replication_role = replica;
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  status, priority, client_request, total_cost, created_by
) values (
  'b3300000-0000-4000-8000-000000000204', 'b3300000-0000-4000-8000-000000000001', 'PG-C4',
  'b3300000-0000-4000-8000-000000000011', 'b3300000-0000-4000-8000-000000000301',
  'quotation', 'approved', 'ENTREGADO', 'NORMAL', 'Mantención', 0,
  'b3300000-0000-4000-8000-000000000091');
set local session_replication_role = origin;

insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b3300000-0000-4000-8000-000000000501', 'b3300000-0000-4000-8000-000000000001',
  'b3300000-0000-4000-8000-000000000201', 'Mantención general', 'service', 1, 20000, 20000, 'none');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select public.register_mechanic_job_approval_v1(
  'b3300000-0000-4000-8000-000000000201', 'in_person', null, 'b33-presupuesto');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Al desarmar, la cadena gastada: una línea nueva, por aprobar.
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b3300000-0000-4000-8000-000000000502', 'b3300000-0000-4000-8000-000000000001',
  'b3300000-0000-4000-8000-000000000201', 'Cadena KMC 8v', 'product', 1, 12000, 12000, 'none');

-- ---------------------------------------------------------------------------
-- «Pedir aprobación»
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);

select is((select concat_ws('|', c->>'greeting', c->>'item', (c->>'approved_total')::numeric::bigint,
             (c->>'total')::numeric::bigint, (c->>'amount')::numeric::bigint, coalesce(c->>'blocked', '-'),
             c #>> '{templates,approval}', c #>> '{templates,notice}', coalesce(c->>'last_choice', '-'),
             coalesce(c->>'pending_request_at', '-'))
             from (select public.mechanic_job_change_context_v1('b3300000-0000-4000-8000-000000000201') as c) contexto),
  'Camila|Oxford Merak|20000|32000|12000|-|true|true|-|-',
  'la barra lee el saludo y la bici de la plantilla, lo aprobado y lo de hoy');

create temporary table pedido on commit drop as
select public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
  'approval', '  la cadena   gastada ', 'b33-op-1') as r;

select is((select concat_ws('|', r->>'ok', r->>'kind', r->>'duplicate',
             (r->>'amount')::numeric::bigint, (r->>'total')::numeric::bigint) from pedido),
  'true|approval|false|12000|32000', 'pide el sí por lo que sube: $12.000 sobre $20.000');

create temporary view cambio as
select notice.*
  from public.workshop_customer_notices notice
 where notice.tenant_id = 'b3300000-0000-4000-8000-000000000001'
   and notice.kind in ('change_approval', 'change_notice');

select is((select concat_ws('|', kind, state, template_name, occurrence, recipient)
             from cambio where id = (select (r->>'notice_id')::uuid from pedido)),
  'change_approval|sent|taller_cambio_aprobacion_v1|1|56911112222',
  'sale en el momento, con la plantilla del cambio');
select is((select concat_ws('|', details->>'description', details->>'operation_key',
             (details->>'approved_total')::numeric::bigint,
             jsonb_array_length(details->'lines'), details #>> '{lines,0,name}', details #>> '{lines,0,state}')
             from cambio where id = (select (r->>'notice_id')::uuid from pedido)),
  'la cadena gastada|b33-op-1|20000|1|Cadena KMC 8v|pending',
  'guarda lo escrito, sin espacios de más, y las líneas por aprobar con su versión');
select ok((select details #>> '{lines,0,version}' is not null
             from cambio where id = (select (r->>'notice_id')::uuid from pedido)),
  'cada línea guarda su versión');
select is((select message.content
             from cambio
             join public.messages message on message.id = cambio.message_id
            where cambio.id = (select (r->>'notice_id')::uuid from pedido)),
  'Hola Camila, durante el servicio de tu Oxford Merak encontramos la cadena gastada. Este cambio tiene un valor de $12.000 y necesitamos tu confirmación antes de hacerlo.',
  'con el texto aprobado por Meta');
select is((select concat_ws('|', outbox.request->>'templateName', outbox.request->>'actionType',
             outbox.request->>'actionKind', (outbox.request->>'amount')::numeric::bigint,
             (outbox.request #>> '{metadata,workshop_notice_id}' = cambio.id::text)::text)
             from cambio
             join public.whatsapp_outbox outbox on outbox.message_id = cambio.message_id
            where cambio.id = (select (r->>'notice_id')::uuid from pedido)),
  'taller_cambio_aprobacion_v1|approve_change|job|32000|true',
  '«Sí, háganlo» lleva su clave y el total con el cambio');

select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
            'approval', 'la cadena gastada', 'b33-op-1')) ->> 'duplicate',
  'true', 'la misma orden dos veces es un solo mensaje');
select is((select count(*)::integer from cambio
            where job_id = 'b3300000-0000-4000-8000-000000000201' and kind = 'change_approval'),
  1, 'y no anota otro aviso');
select is((select concat_ws('|', c->>'last_choice', (c->>'pending_request_at' is not null)::text)
             from (select public.mechanic_job_change_context_v1('b3300000-0000-4000-8000-000000000201') as c) contexto),
  'request|true', 'la barra sabe que se pidió el sí y que espera respuesta');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- ---------------------------------------------------------------------------
-- «Sí, háganlo»
-- ---------------------------------------------------------------------------
-- La tarjeta como la deja whatsapp-send al entregarla.
update public.messages message
   set type = 'action_request',
       external_provider = 'whatsapp',
       external_message_id = 'wamid.cambio.card1',
       created_at = '2026-12-09 10:00:00-03',
       metadata = coalesce(message.metadata, '{}'::jsonb) || jsonb_build_object(
         'action_type', 'approve_change', 'action_kind', 'job',
         'target_id', 'b3300000-0000-4000-8000-000000000201',
         'jobId', 'b3300000-0000-4000-8000-000000000201',
         'action_revision_ms', 1760000000101,
         'action_token', 'job:b3300000-0000-4000-8000-000000000201:approve_change:1760000000101',
         'action_reject_token', 'job:b3300000-0000-4000-8000-000000000201:decline_change:1760000000101',
         'action_allowed_actions', jsonb_build_array('approve_change', 'decline_change'),
         'workshop_notice_id', (select r->>'notice_id' from pedido),
         'status', 'pending')
 where message.id = (select message_id from cambio where id = (select (r->>'notice_id')::uuid from pedido));

create temporary table toques(n int primary key, wamid text, card text, payload jsonb) on commit drop;
grant all on toques to service_role;
insert into toques values
  (1, 'wamid.cambio.si', 'wamid.cambio.card1', jsonb_build_object('button', jsonb_build_object(
     'payload', 'job:b3300000-0000-4000-8000-000000000201:approve_change:1760000000101',
     'text', 'Sí, háganlo'))),
  (2, 'wamid.cambio.no', 'wamid.cambio.card2', jsonb_build_object('button', jsonb_build_object(
     'payload', 'job:b3300000-0000-4000-8000-000000000201:decline_change:1760000000102',
     'text', 'No, gracias')));

insert into public.whatsapp_webhook_events(id, tenant_id, channel_id, event_key, event_type,
  direction, payload)
select ('b3300000-0000-4000-8000-00000000070' || n)::uuid,
  'b3300000-0000-4000-8000-000000000001', 'b3300000-0000-4000-8000-000000000131',
  'message:' || wamid, 'message', 'inbound',
  jsonb_build_object('message', jsonb_build_object('id', wamid, 'from', '56911112222',
    'context', jsonb_build_object('id', card)) || payload)
from toques;

insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
select 'b3300000-0000-4000-8000-000000000801',
  (select message.conversation_id from public.messages message where message.external_message_id = 'wamid.cambio.card1'),
  null, 'b3300000-0000-4000-8000-000000000001', 'Sí, háganlo', 'text',
  jsonb_build_object('raw_payload', jsonb_build_object('message',
    jsonb_build_object('id', wamid, 'context', jsonb_build_object('id', card)) || payload)),
  'whatsapp', wamid, 'inbound'
from toques where n = 1;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
select lives_ok(
  $$select public.apply_whatsapp_job_action('b3300000-0000-4000-8000-000000000201',
      'approve_change', 'wamid.cambio.si', '{}'::jsonb, 'wamid.cambio.card1', 1760000000101)$$,
  '«Sí, háganlo» se aplica');
reset role;
select set_config('request.jwt.claims', '{}', true);

select is((select concat_ws('|', scope, channel, approved_total::bigint,
             (evidence->>'workshop_notice_id' = (select r->>'notice_id' from pedido))::text,
             evidence->>'change')
             from public.mechanic_job_approvals
            where job_id = 'b3300000-0000-4000-8000-000000000201' and undone_at is null
            order by approved_at desc, created_at desc limit 1),
  'change|whatsapp_button|32000|true|la cadena gastada',
  'anota el sí al cambio con el total que vio el cliente');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select is((select string_agg(state, ',' order by product_name)
             from public.mechanic_job_line_approvals_v1('b3300000-0000-4000-8000-000000000201')),
  'approved,approved', 'y las dos líneas quedan aprobadas');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select concat_ws('|', metadata->>'status', (metadata ? 'responded_at')::text)
             from public.messages where external_message_id = 'wamid.cambio.card1'),
  'accepted|true', 'la tarjeta queda respondida');
select is((select m.content from public.messages m
            where m.metadata->>'client_message_id' = 'card-reply:wamid.cambio.si'),
  'Listo, Camila: lo agregamos al trabajo de tu Oxford Merak. Te avisamos por aquí apenas esté lista.',
  'y el cliente lee que se agregó');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select is((select coalesce(c->>'pending_request_at', '-')
             from (select public.mechanic_job_change_context_v1('b3300000-0000-4000-8000-000000000201') as c) contexto),
  '-', 'con el sí anotado, el pedido deja de esperar');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- ---------------------------------------------------------------------------
-- «No, gracias», con una línea cambiada después del pedido
-- ---------------------------------------------------------------------------
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values
  ('b3300000-0000-4000-8000-000000000503', 'b3300000-0000-4000-8000-000000000001',
   'b3300000-0000-4000-8000-000000000201', 'Pastillas de freno', 'product', 1, 8000, 8000, 'none'),
  ('b3300000-0000-4000-8000-000000000504', 'b3300000-0000-4000-8000-000000000001',
   'b3300000-0000-4000-8000-000000000201', 'Cable de cambio', 'product', 1, 3000, 3000, 'none');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
create temporary table pedido2 on commit drop as
select public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
  'approval', 'las pastillas y el cable gastados', 'b33-op-2') as r;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select concat_ws('|', r->>'ok', (r->>'amount')::numeric::bigint) from pedido2),
  'true|11000', 'el segundo pedido es por lo que sube de nuevo');
select is((select concat_ws('|', occurrence, jsonb_array_length(details->'lines'))
             from cambio where id = (select (r->>'notice_id')::uuid from pedido2)),
  '2|2', 'es la vez 2, con las dos líneas nuevas');

-- Alguien corrige el cable después de pedir el sí. En producción es otra
-- transacción y su `updated_at` cambia; aquí `now()` no avanza, así que la
-- hora se pone a mano.
set local session_replication_role = replica;
update public.mechanic_job_items
   set unit_price = 3500, total_price = 3500, updated_at = '2026-12-09 10:20:00-03'
 where id = 'b3300000-0000-4000-8000-000000000504';
set local session_replication_role = origin;

update public.messages message
   set type = 'action_request',
       external_provider = 'whatsapp',
       external_message_id = 'wamid.cambio.card2',
       created_at = '2026-12-09 10:30:00-03',
       metadata = coalesce(message.metadata, '{}'::jsonb) || jsonb_build_object(
         'action_type', 'approve_change', 'action_kind', 'job',
         'target_id', 'b3300000-0000-4000-8000-000000000201',
         'jobId', 'b3300000-0000-4000-8000-000000000201',
         'action_revision_ms', 1760000000102,
         'action_token', 'job:b3300000-0000-4000-8000-000000000201:approve_change:1760000000102',
         'action_reject_token', 'job:b3300000-0000-4000-8000-000000000201:decline_change:1760000000102',
         'action_allowed_actions', jsonb_build_array('approve_change', 'decline_change'),
         'workshop_notice_id', (select r->>'notice_id' from pedido2),
         'status', 'pending')
 where message.id = (select message_id from cambio where id = (select (r->>'notice_id')::uuid from pedido2));

insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
select 'b3300000-0000-4000-8000-000000000802',
  (select message.conversation_id from public.messages message where message.external_message_id = 'wamid.cambio.card2'),
  null, 'b3300000-0000-4000-8000-000000000001', 'No, gracias', 'text',
  jsonb_build_object('raw_payload', jsonb_build_object('message',
    jsonb_build_object('id', wamid, 'context', jsonb_build_object('id', card)) || payload)),
  'whatsapp', wamid, 'inbound'
from toques where n = 2;

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
create temporary table no_gracias on commit drop as
select public.apply_whatsapp_job_action('b3300000-0000-4000-8000-000000000201',
  'decline_change', 'wamid.cambio.no', '{}'::jsonb, 'wamid.cambio.card2', 1760000000102) as r;
reset role;
select set_config('request.jwt.claims', '{}', true);

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select is((select string_agg(product_name || ':' || state, ',' order by product_name)
             from public.mechanic_job_line_approvals_v1('b3300000-0000-4000-8000-000000000201')
            where item_id in ('b3300000-0000-4000-8000-000000000503', 'b3300000-0000-4000-8000-000000000504')),
  'Cable de cambio:pending,Pastillas de freno:declined',
  '«No, gracias» deja no aceptada la línea tal como se pidió; la corregida sigue por aprobar');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select count(*)::integer
             from no_gracias, jsonb_array_elements(no_gracias.r->'declined') line
            where line ? 'kept' and line->>'item_id' = 'b3300000-0000-4000-8000-000000000504'),
  1, 'y la respuesta dice cuál se quedó');
select is((select metadata->>'status' from public.messages where external_message_id = 'wamid.cambio.card2'),
  'declined', 'la tarjeta queda respondida con el no');
select is((select m.content from public.messages m
            where m.metadata->>'client_message_id' = 'card-reply:wamid.cambio.no'),
  'Entendido, Camila: no lo hacemos. Seguimos con lo que ya estaba aprobado y te avisamos por aquí apenas esté lista.',
  'y el cliente lee que se sigue con lo aprobado');
select is((select count(*)::integer from public.mechanic_job_approvals
            where job_id = 'b3300000-0000-4000-8000-000000000201' and undone_at is null),
  2, 'el no no anota otro sí');

-- ---------------------------------------------------------------------------
-- «Notificar»: el taller autoriza y se le cuenta al cliente
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
create temporary table aviso on commit drop as
select public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
  'notice', 'cambiamos el cable de cambio', 'b33-op-3') as r;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select concat_ws('|', r->>'ok', r->>'kind', r #>> '{approval,scope}') from aviso),
  'true|notice|change', '«Notificar» sale y anota el sí del taller');
select is((select concat_ws('|', kind, state, template_name)
             from cambio where id = (select (r->>'notice_id')::uuid from aviso)),
  'change_notice|sent|taller_cambio_aviso_v1', 'con la plantilla del aviso');
select is((select message.content
             from cambio
             join public.messages message on message.id = cambio.message_id
            where cambio.id = (select (r->>'notice_id')::uuid from aviso)),
  format('Hola Camila, hicimos un cambio en el servicio de tu Oxford Merak y te lo contamos: cambiamos el cable de cambio. Con esto, el total queda en %s. Si tienes alguna duda, lo conversamos por aquí.',
    public.workshop_notice_money_internal(
      (select (details->>'total')::numeric from cambio where id = (select (r->>'notice_id')::uuid from aviso)))),
  'cuenta lo que se hizo y el total nuevo');
select is((select concat_ws('|', scope, channel,
             (approved_total = (select (details->>'total')::numeric from cambio
                                where id = (select (r->>'notice_id')::uuid from aviso)))::text,
             (evidence->>'workshop_notice_id' = (select r->>'notice_id' from aviso))::text)
             from public.mechanic_job_approvals
            where job_id = 'b3300000-0000-4000-8000-000000000201' and undone_at is null
            order by approved_at desc, created_at desc limit 1),
  'change|workshop|true|true', 'el sí queda como autorización del taller, con el aviso como prueba');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select is((select state from public.mechanic_job_line_approvals_v1('b3300000-0000-4000-8000-000000000201')
            where item_id = 'b3300000-0000-4000-8000-000000000504'),
  'approved', 'y el cable corregido queda aprobado');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select is((select public.mechanic_job_change_context_v1('b3300000-0000-4000-8000-000000000203') ->> 'last_choice'),
  'notify', 'el último camino con la clienta vale para sus otros trabajos');
select is((select concat_ws('|',
             public.mechanic_job_change_context_v1('b3300000-0000-4000-8000-000000000202') ->> 'blocked',
             public.mechanic_job_change_context_v1('b3300000-0000-4000-8000-000000000204') ->> 'blocked')),
  'no_mobile|job_closed', 'y dice antes de mandar por qué no saldría');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- ---------------------------------------------------------------------------
-- Lo que no sale, y lo dice
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);

select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
            'approval', 'otra cosa', 'b33-op-4')) ->> 'reason',
  'no_increase', 'sin nada que suba desde el último sí, no hay qué pedir');
select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
            'notice', 'ok', 'b33-op-5')) ->> 'reason',
  'no_description', 'sin el detalle no sale');
select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
            'notice', repeat('x', 161), 'b33-op-6')) ->> 'reason',
  'description_too_long', 'ni con más de 160 letras');
select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000202',
            'approval', 'el eje quebrado', 'b33-op-7')) ->> 'reason',
  'no_mobile', 'un teléfono fijo no recibe WhatsApp');
select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000203',
            'approval', 'el eje quebrado', 'b33-op-8')) ->> 'reason',
  'no_approval', 'sin un sí anterior no hay cambio que pedir');
select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000204',
            'notice', 'el eje quebrado', 'b33-op-9')) ->> 'reason',
  'job_closed', 'un trabajo entregado no recibe cambios');
select throws_ok(
  $$select public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
      'otra', 'el eje quebrado', 'b33-op-10')$$,
  '22023', null, 'un cambio se pide o se cuenta, nada más');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Meta todavía no aprueba la plantilla: no queda esperando.
select is(
  public.record_whatsapp_template_reviews_v1('b3300000-0000-4000-8000-000000000001', jsonb_build_array(
    jsonb_build_object('name', 'taller_cambio_aprobacion_v1', 'language', 'es_CL', 'status', 'PENDING', 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_cambio_aviso_v1', 'language', 'es_CL', 'status', 'APPROVED', 'category', 'UTILITY'))),
  2, 'la plantilla del pedido vuelve a revisión');
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b3300000-0000-4000-8000-000000000505', 'b3300000-0000-4000-8000-000000000001',
  'b3300000-0000-4000-8000-000000000201', 'Cámara 29', 'product', 1, 6000, 6000, 'none');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3300000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', 'b3300000-0000-4000-8000-000000000091', true);
select is((public.request_mechanic_job_change_v1('b3300000-0000-4000-8000-000000000201',
            'approval', 'la cámara pinchada', 'b33-op-11')) ->> 'reason',
  'template_not_approved', 'sin la plantilla aprobada lo dice');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select concat_ws('|', state, reason, (message_id is null)::text)
             from cambio where details->>'operation_key' = 'b33-op-11'),
  'skipped|template_not_approved|true', 'y el pedido queda anotado sin salir, para registrar el sí a mano');

-- ---------------------------------------------------------------------------
-- La revisión de Claude y los permisos
-- ---------------------------------------------------------------------------
select ok((select string_agg(aviso.item ->> 'aviso', ',')
             from jsonb_array_elements(
               public.chat_review_job_card_internal(
                 (select job from public.mechanic_jobs job where job.id = 'b3300000-0000-4000-8000-000000000201')
               ) -> 'avisos') as aviso(item))
          like '%pedido de aprobación de un cambio%aviso de un cambio, autorizado por el taller%'
       or (select string_agg(aviso.item ->> 'aviso', ',')
             from jsonb_array_elements(
               public.chat_review_job_card_internal(
                 (select job from public.mechanic_jobs job where job.id = 'b3300000-0000-4000-8000-000000000201')
               ) -> 'avisos') as aviso(item))
          like '%aviso de un cambio, autorizado por el taller%pedido de aprobación de un cambio%',
  'la revisión de Claude nombra el pedido y el aviso del cambio');
select ok(has_function_privilege('authenticated',
    'public.request_mechanic_job_change_v1(uuid,text,text,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.request_mechanic_job_change_v1(uuid,text,text,text)', 'EXECUTE'),
  'quien atiende pide el cambio; nadie sin sesión');
select ok(has_function_privilege('authenticated',
    'public.mechanic_job_change_context_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.mechanic_job_change_context_v1(uuid)', 'EXECUTE'),
  'el contexto de la barra, sólo con sesión');
select ok(not has_function_privilege('authenticated',
    'public.job_change_request_refusal_internal(text,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.job_change_request_refusal_internal(text,text)', 'EXECUTE'),
  'las negativas internas están cerradas');
select throws_ok(
  $$insert into public.workshop_customer_notices (tenant_id, job_id, customer_id, kind, channel,
      occurrence, source_id, source_at, actor_id, recipient, state, attempt_count, available_at,
      expires_at, details)
    values ('b3300000-0000-4000-8000-000000000001', 'b3300000-0000-4000-8000-000000000201',
      'b3300000-0000-4000-8000-000000000011', 'change_approval', 'whatsapp', 99, gen_random_uuid(),
      now(), 'b3300000-0000-4000-8000-000000000091', '56911112222', 'pending', 0, now(),
      now() + interval '1 day', '[]'::jsonb)$$,
  '23514', 'new row for relation "workshop_customer_notices" violates check constraint "workshop_customer_notices_details"',
  'el detalle de un aviso es un objeto');

select * from finish();
rollback;
