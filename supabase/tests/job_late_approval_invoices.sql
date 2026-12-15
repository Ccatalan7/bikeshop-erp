-- La aprobación que llega tarde (flujo del trabajo, bloque 4, tramo 1b,
-- 20261215110000). Con las puertas contables en `on` y el trabajo ya en
-- Terminado, aprobar con el botón de WhatsApp o desde el portal deja la factura
-- confirmada, con su stock y su asiento, igual que registrarla en la app. Un
-- segundo toque no factura dos veces; en sombra no factura; y terminar no le
-- pide permiso de contabilidad a quien termina. Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Datos sintéticos, con
-- rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(21);

update public.whatsapp_outbox_runtime set enabled = false;

-- 1. La puerta la llaman sólo los comandos.
select ok(not has_function_privilege('authenticated',
    'public.mechanic_job_invoice_late_approval_internal(uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.mechanic_job_invoice_late_approval_internal(uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.mechanic_job_invoice_late_approval_internal(uuid,uuid,text)', 'EXECUTE'),
  'la puerta de la aprobación tardía no se llama desde afuera');

-- 2. Un taller, quien administra, un mecánico sin contabilidad y un cliente
-- con su cuenta del portal.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c4160000-0000-4000-8000-000000000001', 'Aprobación tardía', 'tarde@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c4160000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-tarde@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('c4160000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'mecanico-tarde@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('c4160000-0000-4000-8000-000000000013', 'authenticated', 'authenticated',
   'cliente-tarde@example.invalid', '', now(),
   '{"account_type":"public_store_customer","customer_tenant_id":"c4160000-0000-4000-8000-000000000001"}'::jsonb,
   '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (
  'c4160000-0000-4000-8000-000000000011', 'c4160000-0000-4000-8000-000000000012',
  'c4160000-0000-4000-8000-000000000013');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c4160000-0000-4000-8000-000000000011', 'c4160000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('c4160000-0000-4000-8000-000000000012', 'c4160000-0000-4000-8000-000000000001', 'mechanic', '{}', true);
delete from public.customers where auth_user_id = 'c4160000-0000-4000-8000-000000000013';
insert into public.customers (id, tenant_id, name, email, phone, is_active, auth_user_id) values
  ('c4160000-0000-4000-8000-000000000101', 'c4160000-0000-4000-8000-000000000001',
   'Camila Torres', 'cliente-tarde@example.invalid', '+56 9 0000 0021', true,
   'c4160000-0000-4000-8000-000000000013');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('c4160000-0000-4000-8000-000000000301', 'c4160000-0000-4000-8000-000000000001',
   'c4160000-0000-4000-8000-000000000101', 'Trek', 'Marlin 5');
insert into public.products (
  id, tenant_id, name, sku, price, cost, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level
) values (
  'c4160000-0000-4000-8000-000000000401', 'c4160000-0000-4000-8000-000000000001',
  'Cámara 29', 'TARDE-CAMARA-29', 5000, 2000, 'product', false, true, 0, 0, 0, 100);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 10, stock_quantity = 10
 where id = 'c4160000-0000-4000-8000-000000000401';
select set_config('app.skip_stock_adjustment_trigger', '', true);

create temp table st on commit drop as
select upper(code) as code, id from public.job_statuses
 where tenant_id = 'c4160000-0000-4000-8000-000000000001';

-- 3. Cuatro presupuestos en el taller, sin la aprobación: 201 la manda con el
-- botón, 202 desde el portal, 203 la tiene y lo termina el mecánico, y 204 se
-- aprueba con las puertas en sombra.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, created_by, arrival_date
)
select ('c4160000-0000-4000-8000-000000000' || v.n)::uuid, 'c4160000-0000-4000-8000-000000000001',
       'PG-T-' || v.n, 'c4160000-0000-4000-8000-000000000101', 'c4160000-0000-4000-8000-000000000301',
       'quotation', 'pending', now() + interval '10 days',
       'EN_CURSO', (select id from st where code = 'EN_CURSO'), 'NORMAL', 'Cambio de cámara',
       'c4160000-0000-4000-8000-000000000011', now() - interval '3 days'
from (values ('201'), ('202'), ('203'), ('204')) as v(n);
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id)
select 'c4160000-0000-4000-8000-000000000001', ('c4160000-0000-4000-8000-000000000' || v.n)::uuid,
       'c4160000-0000-4000-8000-000000000301'
from (values ('201'), ('202'), ('203'), ('204')) as v(n);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
select 'c4160000-0000-4000-8000-000000000001', ('c4160000-0000-4000-8000-000000000' || v.n)::uuid,
       item.product_id::uuid, item.name, item.kind, 1, item.price, item.price, 'none'
from (values ('201'), ('202'), ('203'), ('204')) as v(n)
cross join (values
  ('c4160000-0000-4000-8000-000000000401', 'Cámara 29', 'product', 5000),
  (null, 'Cambio de cámara', 'service', 7000)) as item(product_id, name, kind, price);

insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by) values
  ('c4160000-0000-4000-8000-000000000312', 'c4160000-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Aprobación tardía', 'job', 'c4160000-0000-4000-8000-000000000201',
   'active', 'c4160000-0000-4000-8000-000000000011');
insert into public.conversation_contexts (tenant_id, conversation_id, context_type, context_id)
select 'c4160000-0000-4000-8000-000000000001', 'c4160000-0000-4000-8000-000000000312', 'job',
       ('c4160000-0000-4000-8000-000000000' || v.n)::uuid
from (values ('202'), ('204')) as v(n)
on conflict do nothing;
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  ('c4160000-0000-4000-8000-000000000312', 'c4160000-0000-4000-8000-000000000013',
   'c4160000-0000-4000-8000-000000000001', 'member')
on conflict do nothing;
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('c4160000-0000-4000-8000-000000000611', 'c4160000-0000-4000-8000-000000000001',
   'tarde-phone', 'Sintético', true);
insert into public.whatsapp_conversation_bindings (id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name) values
  ('c4160000-0000-4000-8000-000000000621', 'c4160000-0000-4000-8000-000000000001',
   'c4160000-0000-4000-8000-000000000312', 'c4160000-0000-4000-8000-000000000611',
   'c4160000-0000-4000-8000-000000000101', '56900000021', '56900000021', 'Camila Torres');

-- Las tarjetas del presupuesto que quedaron en el chat y el toque del cliente.
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
select ('c4160000-0000-4000-8000-000000000' || v.card)::uuid,
       'c4160000-0000-4000-8000-000000000312', 'c4160000-0000-4000-8000-000000000011',
       'c4160000-0000-4000-8000-000000000001', 'Presupuesto', 'action_request',
       jsonb_build_object(
         'action_type', 'approve_quote', 'action_kind', 'job', 'amount', '12000',
         'target_id', 'c4160000-0000-4000-8000-000000000' || v.job,
         'jobId', 'c4160000-0000-4000-8000-000000000' || v.job,
         'action_revision_ms', 1760000000001,
         'action_token', 'job:c4160000-0000-4000-8000-000000000' || v.job || ':approve_quote:1760000000001',
         'action_allowed_actions', jsonb_build_array('approve_quote', 'reject_quote'),
         'status', 'pending'),
       v.provider, v.external, 'outbound'
from (values
  ('441', '201', 'whatsapp', 'wamid.tarde.card.201'),
  ('442', '202', null, null),
  ('444', '204', 'whatsapp', 'wamid.tarde.card.204')) as v(card, job, provider, external);
insert into public.whatsapp_webhook_events (id, tenant_id, channel_id, event_key, event_type,
  direction, payload)
select ('c4160000-0000-4000-8000-0000000006' || v.n)::uuid, 'c4160000-0000-4000-8000-000000000001',
       'c4160000-0000-4000-8000-000000000611', 'message:wamid.tarde.tap.' || v.n, 'message', 'inbound',
       jsonb_build_object('message', jsonb_build_object(
         'id', 'wamid.tarde.tap.' || v.n, 'from', '56900000021',
         'context', jsonb_build_object('id', 'wamid.tarde.card.' || v.job),
         'interactive', jsonb_build_object('button_reply', jsonb_build_object(
           'id', 'job:c4160000-0000-4000-8000-000000000' || v.job || ':approve_quote:1760000000001'))))
from (values ('31', '201'), ('32', '201'), ('34', '204')) as v(n, job);
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction)
select 'c4160000-0000-4000-8000-000000000312', null, 'c4160000-0000-4000-8000-000000000001',
       'Aprobar presupuesto', 'text', '{}'::jsonb, 'whatsapp', 'wamid.tarde.tap.' || v.n, 'inbound'
from (values ('31'), ('32'), ('34')) as v(n);

create temp view factura as
select job.id as job_id, job.status as estado, job.workflow_kind, invoice.id, invoice.status,
       invoice.total::bigint as total,
       (select count(*) from public.journal_entries entry
         where entry.tenant_id = job.tenant_id
           and entry.source_module = 'sales_invoices'
           and entry.source_reference = invoice.invoice_number) as asientos
  from public.mechanic_jobs job
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
 where job.tenant_id = 'c4160000-0000-4000-8000-000000000001';
create temp view stock as
select inventory_qty::int as qty from public.products
 where id = 'c4160000-0000-4000-8000-000000000401';
create temp table r (paso text, respuesta jsonb) on commit drop;
grant all on r to service_role, authenticated;

-- 4. Las puertas en sombra: el botón aprueba y no factura.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4160000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4160000-0000-4000-8000-000000000011', true);
select public.transition_mechanic_job_status_v2('c4160000-0000-4000-8000-000000000204',
  (select id from st where code = 'FINALIZADO'), 't:terminar-204');
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
insert into r select 'sombra', public.apply_whatsapp_job_action(
  'c4160000-0000-4000-8000-000000000204', 'approve_quote', 'wamid.tarde.tap.34', '{}'::jsonb,
  'wamid.tarde.card.204', 1760000000001);
reset role;
select ok((select not (respuesta ? 'invoice') and respuesta->>'quotation_status' = 'approved'
             from r where paso = 'sombra'), 'en sombra el botón aprueba y no dice nada de la factura');
select is((select id from factura where job_id = 'c4160000-0000-4000-8000-000000000204'), null,
  'y el trabajo sigue sin factura');

-- 5. Encendidas: los trabajos se terminan sin la aprobación.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4160000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4160000-0000-4000-8000-000000000011', true);
select is(public.job_accounting_gates_set_mode_v1('on'), 'on', 'se encienden las puertas');
select is((public.transition_mechanic_job_status_v2('c4160000-0000-4000-8000-000000000201',
  (select id from st where code = 'FINALIZADO'), 't:terminar-201') -> 'invoice' ->> 'result'),
  'sin_si', 'terminar sin la aprobación no factura');
select public.transition_mechanic_job_status_v2('c4160000-0000-4000-8000-000000000202',
  (select id from st where code = 'FINALIZADO'), 't:terminar-202');

-- 6. El botón de WhatsApp, con el trabajo ya terminado.
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
insert into r select 'boton', public.apply_whatsapp_job_action(
  'c4160000-0000-4000-8000-000000000201', 'approve_quote', 'wamid.tarde.tap.31', '{}'::jsonb,
  'wamid.tarde.card.201', 1760000000001);
reset role;
select is((select respuesta -> 'invoice' ->> 'result' from r where paso = 'boton'), 'facturada',
  'el botón deja la factura en el momento');
select is((select estado || ' ' || workflow_kind || ' ' || status || ' ' || total || ' ' || asientos
             from factura where job_id = 'c4160000-0000-4000-8000-000000000201'),
  'FINALIZADO service confirmed 12000 1', 'confirmada, con su asiento, y el trabajo sigue terminado');
select is((select qty from stock), 9, 'la cámara salió del stock');
select is((select channel || ' ' || approved_total::bigint from public.mechanic_job_approvals
            where job_id = 'c4160000-0000-4000-8000-000000000201' and undone_at is null),
  'whatsapp_button 12000', 'la aprobación quedó con su canal y su monto');
select is((select message.metadata #>> '{whatsapp_job_action,response,invoice,result}'
             from public.messages message where message.external_message_id = 'wamid.tarde.tap.31'),
  'facturada', 'el recibo del mensaje guarda qué pasó con la factura');

select is((select string_agg(distinct message.content, ' | ') from public.messages message
            where message.conversation_id = 'c4160000-0000-4000-8000-000000000312'
              and message.message_direction = 'outbound' and message.type = 'text'),
  'Gracias, Camila, quedó aprobado.',
  'la respuesta no le promete empezar un trabajo que ya está terminado');

-- Un segundo toque es la misma decisión.
set local role service_role;
insert into r select 'otra-vez', public.apply_whatsapp_job_action(
  'c4160000-0000-4000-8000-000000000201', 'approve_quote', 'wamid.tarde.tap.32', '{}'::jsonb,
  'wamid.tarde.card.201', 1760000000001);
reset role;
select is((select respuesta ->> 'duplicate' from r where paso = 'otra-vez'), 'true',
  'el segundo toque responde que ya estaba');
select is((select count(*)::int || ' ' || (select qty from stock) from public.sales_invoices
            where tenant_id = 'c4160000-0000-4000-8000-000000000001'), '1 9',
  'sigue habiendo una factura y una cámara fuera del stock');

-- 7. El portal: aprueba el cliente, con su cuenta y sin permiso de nada más.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4160000-0000-4000-8000-000000000013"}', true);
select set_config('request.jwt.claim.sub', 'c4160000-0000-4000-8000-000000000013', true);
set local role authenticated;
select lives_ok($$select public.respond_to_action_request(
  'c4160000-0000-4000-8000-000000000442', 'approve_quote', 'accepted', '{}'::jsonb)$$,
  'el cliente aprueba desde el portal');
reset role;
select is((select estado || ' ' || workflow_kind || ' ' || status || ' ' || total || ' ' || asientos
             from factura where job_id = 'c4160000-0000-4000-8000-000000000202'),
  'FINALIZADO service confirmed 12000 1', 'y la factura queda confirmada con su asiento');
select is((select qty from stock), 8, 'con su cámara fuera del stock');
select is(coalesce(current_setting('app.messaging_customer_quote_transition_tenant', true), ''), '',
  'el permiso del cliente se cierra al terminar');

-- 8. Quien termina no necesita permiso de contabilidad.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4160000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'c4160000-0000-4000-8000-000000000012', true);
select ok(not public.can_manage_tenant_accounting('c4160000-0000-4000-8000-000000000001'),
  'el mecánico no tiene contabilidad');
select is((public.transition_mechanic_job_status_v2('c4160000-0000-4000-8000-000000000203',
  (select id from st where code = 'FINALIZADO'), 't:terminar-203', null, null, null,
  'finish', 'in_person') -> 'invoice' ->> 'result'), 'facturada',
  'termina con la aprobación en el mismo toque y queda facturada');
select is((select status || ' ' || asientos from factura
            where job_id = 'c4160000-0000-4000-8000-000000000203'), 'confirmed 1',
  'confirmada, con su asiento');
select is((select sum(line.debit_amount) = sum(line.credit_amount)
             from public.journal_entries entry
             join public.journal_lines line on line.entry_id = entry.id
            where entry.tenant_id = 'c4160000-0000-4000-8000-000000000001'), true,
  'el libro cuadra');

select * from finish();
rollback;
