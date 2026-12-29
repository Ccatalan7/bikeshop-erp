-- Claude reviews chats knowing what the ERP shows (20261203030000). The owner
-- saw it offer to mark a job paid seven hours after the payment was on
-- record: the review read the chat and almost nothing of the job.
--
-- * The job card carries the charge (invoice, balance, every payment with its
--   time and method), who moved each status and when, the quotation's
--   history, the lines with their time and the notices the ERP sent alone.
-- * The context starts with that card per job, how the shop works, what the
--   customer owes, who wrote each message and which attachments can be
--   opened.
-- * While it reviews it can look things up, read-only and inside its own
--   shop: another job, the customer's history, the catalog with price and
--   stock, where an attachment is and older messages.
-- * The database checks on its own that a proposal is still pending: a
--   payment already on record or an extra whose line is already in the job
--   is discarded on arrival, in shadow or acting.
-- * What Claude left pending settles itself when the ERP shows somebody did
--   it: a proposal is discarded, and a task it created is completed.
-- All data is synthetic and rolled back.
begin;
select plan(54);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

delete from net.http_request_queue;
insert into public.chat_review_runtime (singleton, endpoint)
values (true, 'https://example.invalid/functions/v1/chat-review')
on conflict (singleton) do nothing;

insert into public.tenants(id, shop_name) values
  ('9f032900-0000-4000-8000-000000000001', 'Chat Review Knows Test'),
  ('9f032900-0000-4000-8000-000000000002', 'Another Shop');
insert into auth.users(id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('9f032900-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'chat-review-knows-staff@example.invalid', '', now(), '{}',
   '{"tenant_id":"9f032900-0000-4000-8000-000000000001"}', now(), now());
insert into public.employees(id, tenant_id, first_name, last_name) values
  ('9f032900-0000-4000-8000-0000000000e1', '9f032900-0000-4000-8000-000000000001',
   'Sofía', 'Mecánica');
delete from public.user_profiles
 where user_id = '9f032900-0000-4000-8000-000000000091';
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active, employee_id)
values ('9f032900-0000-4000-8000-000000000091', '9f032900-0000-4000-8000-000000000001',
  'admin', '{}', true, '9f032900-0000-4000-8000-0000000000e1');
insert into public.customers(id, tenant_id, name) values
  ('9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000001',
   'Cliente Sintético'),
  ('9f032900-0000-4000-8000-000000000112', '9f032900-0000-4000-8000-000000000001',
   'Otra Clienta'),
  ('9f032900-0000-4000-8000-000000000113', '9f032900-0000-4000-8000-000000000002',
   'Cliente De Otro Taller');
insert into public.company_settings(tenant_id, key, value, updated_at) values
  ('9f032900-0000-4000-8000-000000000001', 'chat_review_mode', 'shadow', now()),
  ('9f032900-0000-4000-8000-000000000001', 'chat_review_approved_status', 'COMENZAR', now()),
  ('9f032900-0000-4000-8000-000000000001', 'workshop_notices_started_at',
   '2026-11-05T17:15:30Z', now())
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.job_statuses(tenant_id, name, code, phase, sort_order) values
  ('9f032900-0000-4000-8000-000000000001', 'Esperando Aprobación',
   'ESPERANDO_APROBACION', 'in_progress', 0),
  ('9f032900-0000-4000-8000-000000000001', 'COMENZAR', 'COMENZAR', 'in_progress', 4),
  ('9f032900-0000-4000-8000-000000000001', 'Terminado', 'FINALIZADO', 'complete', 1)
on conflict (tenant_id, code) do nothing;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Fixtures that would otherwise post accounting or need a whole checkout go
-- in without their triggers: the review only reads them.
set local session_replication_role = replica;
insert into public.bikes(id, tenant_id, customer_id, brand, model)
values ('9f032900-0000-4000-8000-000000000141', '9f032900-0000-4000-8000-000000000001',
  '9f032900-0000-4000-8000-000000000111', 'Trek', 'Marlin 7');
insert into public.sales_invoices(id, tenant_id, invoice_number, customer_id, status,
  total, paid_amount, balance, source, date, items)
values
  ('9f032900-0000-4000-8000-000000000501', '9f032900-0000-4000-8000-000000000001',
   'FV-KNOW-1', '9f032900-0000-4000-8000-000000000111', 'paid', 64000, 64000, 0,
   'mechanic_job', now() - interval '6 hours', '[]'::jsonb),
  ('9f032900-0000-4000-8000-000000000502', '9f032900-0000-4000-8000-000000000001',
   'FV-KNOW-2', '9f032900-0000-4000-8000-000000000111', 'confirmed', 30000, 0, 30000,
   'mechanic_job', now() - interval '6 hours', '[]'::jsonb),
  ('9f032900-0000-4000-8000-000000000503', '9f032900-0000-4000-8000-000000000001',
   'FV-KNOW-3', '9f032900-0000-4000-8000-000000000111', 'paid', 9000, 9000, 0,
   'quick_sale', now() - interval '20 days',
   '[{"product_name": "Cámara 29", "quantity": 2}]'::jsonb),
  ('9f032900-0000-4000-8000-000000000504', '9f032900-0000-4000-8000-000000000001',
   'FV-KNOW-4', '9f032900-0000-4000-8000-000000000111', 'confirmed', 12000, 0, 12000,
   'mechanic_job', now() - interval '6 hours', '[]'::jsonb),
  -- Neither is owed (R-235): one was cancelled without a date, as 36 real ones were, and one was
  -- only sent. The customer's «debe» and their purchases below stay the same with them here.
  ('9f032900-0000-4000-8000-000000000505', '9f032900-0000-4000-8000-000000000001',
   'FV-KNOW-5', '9f032900-0000-4000-8000-000000000111', 'cancelled', 7000, 0, 7000,
   'manual_sale', now() - interval '1 day', '[]'::jsonb),
  ('9f032900-0000-4000-8000-000000000506', '9f032900-0000-4000-8000-000000000001',
   'FV-KNOW-6', '9f032900-0000-4000-8000-000000000111', 'sent', 5000, 0, 5000,
   'manual_sale', now() - interval '30 days', '[]'::jsonb);
insert into public.sales_payments(id, tenant_id, invoice_id, payment_method_id, amount,
  created_at)
values ('9f032900-0000-4000-8000-000000000511', '9f032900-0000-4000-8000-000000000001',
  '9f032900-0000-4000-8000-000000000501',
  (select id from public.payment_methods
    where tenant_id = '9f032900-0000-4000-8000-000000000001'
    order by sort_order, code limit 1),
  64000, now() - interval '2 hours');
insert into public.products(id, tenant_id, name, sku, price, inventory_qty, product_type,
  is_active)
values
  ('9f032900-0000-4000-8000-000000000701', '9f032900-0000-4000-8000-000000000001',
   'CALIPER FRENO MECANICO SHIMANO', 'CAL-1', 10000, 3, 'product', true),
  ('9f032900-0000-4000-8000-000000000702', '9f032900-0000-4000-8000-000000000001',
   'Disco de freno 160 mm', 'DIS-160', 15000, 0, 'product', true),
  ('9f032900-0000-4000-8000-000000000703', '9f032900-0000-4000-8000-000000000001',
   'Regulación de frenos', 'SRV-REG', 5000, 0, 'service', true),
  ('9f032900-0000-4000-8000-000000000704', '9f032900-0000-4000-8000-000000000001',
   'Caliper descontinuado', 'CAL-0', 8000, 1, 'product', false),
  ('9f032900-0000-4000-8000-000000000705', '9f032900-0000-4000-8000-000000000002',
   'Caliper de otro taller', 'CAL-X', 1, 9, 'product', true);
set local session_replication_role = origin;

-- The customer's jobs: one paid by transfer two hours ago, one invoiced that
-- still owes, one in progress with its lines, one waiting for the yes and one
-- invoiced whose payment comes later. Plus another customer's job and
-- another shop's.
insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values
  ('9f032900-0000-4000-8000-000000000211', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-PAID', 'quotation', 'pending', now() + interval '7 days', 'FINALIZADO',
   '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000212', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-OWES', 'quotation', 'pending', now() + interval '7 days', 'FINALIZADO',
   '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000213', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-LINES', 'quotation', 'pending', now() + interval '7 days', 'COMENZAR',
   '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000214', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-WAIT', 'quotation', 'pending', now() + interval '7 days',
   'ESPERANDO_APROBACION', '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000215', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-LATER', 'quotation', 'pending', now() + interval '7 days', 'FINALIZADO',
   '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000216', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000112', null,
   'KNOW-OTHER', 'quotation', 'pending', now() + interval '7 days', 'COMENZAR',
   '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000217', '9f032900-0000-4000-8000-000000000002',
   '9f032900-0000-4000-8000-000000000113', null,
   'KNOW-ELSEWHERE', 'quotation', 'pending', now() + interval '7 days', 'PENDIENTE',
   null);
insert into public.mechanic_job_items(id, tenant_id, job_id, product_name, item_type,
  quantity, unit_price, total_price, location_key, created_at, updated_at)
values
  ('9f032900-0000-4000-8000-000000000a01', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000211', 'Cambio de fundas y piolas', 'service',
   1, 64000, 64000, 'none', now() - interval '2 days', now() - interval '2 days'),
  ('9f032900-0000-4000-8000-000000000a02', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000213', 'Regulación de frenos', 'service',
   2, 5000, 10000, 'none', now() - interval '2 days', now() - interval '2 days'),
  ('9f032900-0000-4000-8000-000000000a03', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000213', 'CALIPER FRENO MECANICO SHIMANO', 'product',
   1, 10000, 10000, 'none', now() - interval '10 minutes', now() - interval '10 minutes'),
  ('9f032900-0000-4000-8000-000000000a04', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000214', 'Mantención Full', 'service',
   1, 80000, 80000, 'none', now() - interval '3 hours', now() - interval '3 hours');

-- What the ERP keeps about the paid job: its invoice, who moved it, the
-- customer's tap on the quotation card and the notice it sent alone.
set local session_replication_role = replica;
update public.mechanic_jobs
   set invoice_id = '9f032900-0000-4000-8000-000000000501', is_invoiced = true,
       is_paid = true
 where id = '9f032900-0000-4000-8000-000000000211';
update public.mechanic_jobs
   set invoice_id = '9f032900-0000-4000-8000-000000000502', is_invoiced = true
 where id = '9f032900-0000-4000-8000-000000000212';
update public.mechanic_jobs
   set invoice_id = '9f032900-0000-4000-8000-000000000504', is_invoiced = true
 where id = '9f032900-0000-4000-8000-000000000215';
insert into public.mechanic_job_status_transitions(tenant_id, job_id, occurred_at,
  from_status, to_status, to_phase, actor_user_id)
values
  ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000211',
   now() - interval '1 day', 'ESPERANDO_APROBACION', 'COMENZAR', 'in_progress',
   '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000211',
   now() - interval '7 hours', 'COMENZAR', 'FINALIZADO', 'complete',
   '9f032900-0000-4000-8000-000000000091');
insert into public.mechanic_job_mode_events(tenant_id, job_id, event_type, operation_key,
  from_quotation_status, to_quotation_status, reason, actor_id, occurred_at)
values
  ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000211',
   'quotation_status_changed', 'know-1', 'pending', 'approved',
   'Cotización aprobada por cliente vía WhatsApp (wamid.SINTETICO)', null,
   now() - interval '1 day 1 hour'),
  ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000211',
   'converted_to_billable', 'know-2', 'approved', null, null,
   '9f032900-0000-4000-8000-000000000091', now() - interval '6 hours');
insert into public.workshop_customer_notices(tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, available_at, expires_at, state, sent_at)
values
  ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000211',
   '9f032900-0000-4000-8000-000000000111', 'ready', 'whatsapp', gen_random_uuid(),
   now() - interval '7 hours', now() - interval '7 hours', now() + interval '1 day',
   'sent', now() - interval '7 hours'),
  ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000211',
   '9f032900-0000-4000-8000-000000000111', 'ready', 'email', gen_random_uuid(),
   now() - interval '7 hours', now() - interval '7 hours', now() + interval '1 day',
   'skipped', null);
insert into public.smart_tasks(id, tenant_id, title, status, task_kind, visibility,
  linked_job_id, created_at, completed_at)
values ('9f032900-0000-4000-8000-000000000801', '9f032900-0000-4000-8000-000000000001',
  'Mandar fotos del disco', 'completed', 'task', 'team',
  '9f032900-0000-4000-8000-000000000213', now() - interval '1 day', now() - interval '3 hours');
set local session_replication_role = origin;

insert into public.conversations(id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
values
  ('9f032900-0000-4000-8000-000000000311', '9f032900-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Chat review knows', 'job', '9f032900-0000-4000-8000-000000000211',
   'active', '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000312', '9f032900-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Otro chat', 'job', '9f032900-0000-4000-8000-000000000216',
   'active', '9f032900-0000-4000-8000-000000000091');
insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active)
values ('9f032900-0000-4000-8000-000000000611', '9f032900-0000-4000-8000-000000000001',
  'chat-review-knows-phone', 'Synthetic', true);
insert into public.whatsapp_conversation_bindings(id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name)
values
  ('9f032900-0000-4000-8000-000000000621', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000311', '9f032900-0000-4000-8000-000000000611',
   '9f032900-0000-4000-8000-000000000111', '56900000031', '56900000031', 'Cliente Sintético');

insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, metadata, created_at)
values
  ('9f032900-0000-4000-8000-000000000401', '9f032900-0000-4000-8000-000000000311',
   '9f032900-0000-4000-8000-000000000091', '9f032900-0000-4000-8000-000000000001',
   'Tu bici está lista para retiro', 'text', 'outbound',
   '{"source": "workshop_notice", "template_purpose": "workshop_ready"}'::jsonb,
   now() - interval '7 hours'),
  ('9f032900-0000-4000-8000-000000000402', '9f032900-0000-4000-8000-000000000311',
   '9f032900-0000-4000-8000-000000000091', '9f032900-0000-4000-8000-000000000001',
   'Son $64.000; el caliper sale $10.000 aparte', 'text', 'outbound',
   '{"source": "flutter_erp"}'::jsonb, now() - interval '4 hours'),
  ('9f032900-0000-4000-8000-000000000403', '9f032900-0000-4000-8000-000000000311',
   null, '9f032900-0000-4000-8000-000000000001', 'Aprobar presupuesto', 'text', 'inbound',
   '{"whatsapp_job_action": {"action": "approve_quote"}}'::jsonb, now() - interval '3 hours'),
  ('9f032900-0000-4000-8000-000000000404', '9f032900-0000-4000-8000-000000000311',
   null, '9f032900-0000-4000-8000-000000000001', null, 'image', 'inbound',
   '{"storage_bucket": "chat-attachments", "storage_path": "t/c/comprobante.jpg",
     "content_type": "image/jpeg", "size_bytes": 42850, "filename": "imagen.jpg"}'::jsonb,
   now() - interval '150 minutes'),
  ('9f032900-0000-4000-8000-000000000405', '9f032900-0000-4000-8000-000000000311',
   null, '9f032900-0000-4000-8000-000000000001', 'Depositado, gracias. Dale con el caliper',
   'text', 'inbound', '{}'::jsonb, now() - interval '149 minutes'),
  ('9f032900-0000-4000-8000-000000000406', '9f032900-0000-4000-8000-000000000311',
   null, '9f032900-0000-4000-8000-000000000001', null, 'image', 'inbound',
   '{"storage_bucket": "chat-attachments", "storage_path": "t/c/sticker.webp",
     "content_type": "image/webp", "size_bytes": 30954, "filename": "imagen.webp",
     "raw_payload": {"message": {"type": "sticker"}}}'::jsonb,
   now() - interval '148 minutes'),
  ('9f032900-0000-4000-8000-000000000407', '9f032900-0000-4000-8000-000000000311',
   null, '9f032900-0000-4000-8000-000000000001', null, 'file', 'inbound',
   '{"storage_bucket": "chat-attachments", "storage_path": "t/c/voz.ogg",
     "content_type": "audio/ogg", "size_bytes": 9000, "filename": "audio.ogg"}'::jsonb,
   now() - interval '147 minutes'),
  ('9f032900-0000-4000-8000-000000000408', '9f032900-0000-4000-8000-000000000312',
   null, '9f032900-0000-4000-8000-000000000001', null, 'image', 'inbound',
   '{"storage_bucket": "chat-attachments", "storage_path": "t/x/otro.jpg",
     "content_type": "image/jpeg", "size_bytes": 100, "filename": "otro.jpg"}'::jsonb,
   now() - interval '146 minutes');

-- 1. The job card, as someone opening the ERP would see the job.
create temporary table card on commit drop as
select public.chat_review_job_card_internal(job) as body
  from public.mechanic_jobs job
 where job.id = '9f032900-0000-4000-8000-000000000211';
select is((select (body->'cobro'->>'factura') || ':' || (body->'cobro'->>'estado') || ':'
                  || (body->'cobro'->>'saldo')::numeric::int::text || ':'
                  || (body->'cobro'->'pagos'->0->>'monto')::numeric::int::text || ':'
                  || (body->'cobro'->'pagos'->0->>'medio')
             from card),
  'FV-KNOW-1:pagada:0:64000:' || (
    select name from public.payment_methods
     where tenant_id = '9f032900-0000-4000-8000-000000000001'
     order by sort_order, code limit 1),
  'the card says the job is paid, by how much and how');
select is((select body->'cobro'->'pagos'->0->>'cuando' from card),
  to_char((now() - interval '2 hours') at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI'),
  'with the time of each payment, in Chile time');
select is((select jsonb_agg((step->>'de') || '>' || (step->>'a') || ':' || (step->>'quien'))::text
             from card, jsonb_array_elements(body->'estados') step
            where step->>'de' is not null),
  '["ESPERANDO_APROBACION>COMENZAR:Sofía Mecánica", "COMENZAR>FINALIZADO:Sofía Mecánica"]',
  'who moved the job through each status, in order');
select is((select jsonb_agg((step->>'paso') || '|' || coalesce(step->>'quien', '-') || '|'
                            || coalesce(step->>'motivo', '-'))::text
             from card, jsonb_array_elements(body->'presupuesto'->'historia') step),
  '["pending → approved|el cliente, con el botón de WhatsApp|Cotización aprobada por cliente vía WhatsApp", "se facturó|Sofía Mecánica|-"]',
  'the quotation''s history: the customer''s tap, without the message id, and who invoiced');
select is((select body->'avisos' from card),
  jsonb_build_array(jsonb_build_object(
    'cuando', to_char((now() - interval '7 hours') at time zone 'America/Santiago',
                      'YYYY-MM-DD HH24:MI'),
    'aviso', 'bici lista para retiro', 'estado', 'enviado')),
  'the notices the ERP sent alone by WhatsApp; the e-mail it had nowhere to send is noise');
select is((select (body->'lineas'->0->>'tipo') || ':' || (body->'lineas'->0->>'agregada')
             from card),
  'servicio:' || to_char((now() - interval '2 days') at time zone 'America/Santiago',
                         'YYYY-MM-DD HH24:MI'),
  'each line with its kind and when it was added');
select is((select public.chat_review_job_card_internal(job)->'cobro'->>'estado'
             from public.mechanic_jobs job
            where job.id = '9f032900-0000-4000-8000-000000000214'),
  'sin factura: todavía no se cobra', 'a job that was never invoiced says so');

-- 2. The context a review starts with.
select is(public.dispatch_chat_reviews(
    array['9f032900-0000-4000-8000-000000000311']::uuid[], true), 1,
  'the conversation is dispatched');
update public.chat_reviews
   set token_hash = encode(extensions.digest('boleto-sintetico', 'sha256'), 'hex')
 where tenant_id = '9f032900-0000-4000-8000-000000000001';
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
create temporary table context on commit drop as
select public.redeem_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032900-0000-4000-8000-000000000001'), 'boleto-sintetico') as body;
select is((select (body->'taller'->>'estado_de_partida') || ':'
                  || (body->'taller'->'estados_de_espera')::text || ':'
                  || jsonb_array_length(body->'taller'->'avisos_automaticos')
             from context),
  'COMENZAR:["ESPERANDO_APROBACION"]:4',
  'how the shop works: where a job goes on a yes, where it waits, and what the ERP sends alone');
select is((select (body->'cliente'->>'nombre') || ':' || (body->'cliente'->>'debe')::numeric::int::text
                  || ':' || (body->'cliente'->>'trabajos_en_total')
             from context),
  'Cliente Sintético:42000:5', 'the customer, what they owe and how many jobs they have had');
select is((select jsonb_agg(job->>'numero' order by job->>'numero')::text
             from context, jsonb_array_elements(body->'trabajos') job),
  '["KNOW-LATER", "KNOW-LINES", "KNOW-OWES", "KNOW-PAID", "KNOW-WAIT"]',
  'the card of each of the customer''s jobs, and nobody else''s');
select is((select jsonb_agg(coalesce(message->>'quien', message->>'de'))::text
             from context, jsonb_array_elements(body->'mensajes') message),
  '["el ERP, automático", "Sofía Mecánica", "cliente", "cliente", "cliente", "cliente", "cliente"]',
  'who wrote each message: the ERP alone, a person of the shop by name, or the customer');
select is((select jsonb_agg(coalesce(message->>'boton', '-') || '/' || (message->>'tipo') || '/'
                            || coalesce(message->'adjunto'->>'se_puede_abrir', '-'))::text
             from context, jsonb_array_elements(body->'mensajes') message
            where message->>'id' not in ('9f032900-0000-4000-8000-000000000401',
                                         '9f032900-0000-4000-8000-000000000402')),
  '["approve_quote/text/-", "-/image/true", "-/text/-", "-/sticker/-", "-/file/false"]',
  'the button the customer tapped, a photo that can be opened, a sticker and a voice note that cannot');
select is((select (body->'tareas'->0->>'titulo') || ':' || (body->'tareas'->0->>'estado')
                  || ':' || (body->'tareas'->0->>'la_dejo')
             from context),
  'Mandar fotos del disco:hecha:una persona',
  'the tasks include what somebody closed a few hours ago');
select ok((select lease_until > clock_timestamp() + interval '5 minutes'
             from public.chat_reviews
            where tenant_id = '9f032900-0000-4000-8000-000000000001'),
  'a review that may look things up has six minutes');

-- 3. What Claude can look up while it reviews.
create temporary table review_id on commit drop as
select id from public.chat_reviews where tenant_id = '9f032900-0000-4000-8000-000000000001';
select is((select public.chat_review_lookup((select id from review_id), 'ver_trabajo',
    '{"numero": "know-other"}'::jsonb)->>'cliente'),
  'Otra Clienta', 'another job of the shop is read by its number');
select is((select public.chat_review_lookup((select id from review_id), 'ver_trabajo',
    '{"numero": "KNOW-OTHER"}'::jsonb)->>'es_del_cliente_del_chat'),
  'false', 'saying it belongs to somebody else');
select is((select public.chat_review_lookup((select id from review_id), 'ver_trabajo',
    '{"numero": "KNOW-ELSEWHERE"}'::jsonb)->>'error'),
  'No hay un trabajo con ese número en este taller.',
  'another shop''s job does not exist for this review');
create temporary table history on commit drop as
select public.chat_review_lookup((select id from review_id), 'ver_cliente', '{}'::jsonb) as body;
select is((select jsonb_array_length(body->'trabajos')::text || ':' || (body->'bicis'->>0)
                  || ':' || (body->'compras_en_tienda'->0->>'factura') || ':'
                  || (body->'compras_en_tienda'->0->>'productos')
             from history),
  '5:Trek Marlin 7:FV-KNOW-3:2 × Cámara 29',
  'the customer''s history: jobs, bikes and what they bought at the counter');
select is((select jsonb_agg(job->>'cobro' order by job->>'numero')::text
             from history, jsonb_array_elements(body->'trabajos') job),
  '["facturado, sin pagar", "sin factura", "facturado, sin pagar", "pagado", "sin factura"]',
  'with how each job stands on its charge');
select is((select jsonb_agg((item->>'sku') || ':' || (item->>'stock'))::text
             from jsonb_array_elements(public.chat_review_lookup((select id from review_id),
               'buscar_catalogo', '{"texto": "Calipers"}'::jsonb)->'resultados') item),
  '["CAL-1:3"]',
  'the catalog finds a plural by its singular, with stock; not the inactive one nor another shop''s');
select is((select (item->>'nombre') || ':' || (item->>'precio')::numeric::int::text || ':'
                  || (item->>'stock')
             from jsonb_array_elements(public.chat_review_lookup((select id from review_id),
               'buscar_catalogo', '{"texto": "disco 160"}'::jsonb)->'resultados') item),
  'Disco de freno 160 mm:15000:0', 'a product without stock is found, and says it has none');
select is((select (item->>'tipo') || ':' || coalesce(item->>'stock', 'sin stock')
             from jsonb_array_elements(public.chat_review_lookup((select id from review_id),
               'buscar_catalogo', '{"texto": "regulacion"}'::jsonb)->'resultados') item),
  'servicio:sin stock', 'a service is found without its accent and has no stock to speak of');
select is((select (body->'resultados')::text || ':' || (body->>'nota' is not null)::text
             from (select public.chat_review_lookup((select id from review_id),
               'buscar_catalogo', '{"texto": "cuadro titanio"}'::jsonb) as body) search),
  '[]:true', 'nothing found says to try other words');
select is(public.chat_review_lookup((select id from review_id), 'ver_adjunto',
    '{"mensaje_id": "9f032900-0000-4000-8000-000000000404"}'::jsonb)
    - 'cuando',
  '{"bucket": "chat-attachments", "path": "t/c/comprobante.jpg", "formato": "image/jpeg",
    "bytes": 42850, "archivo": "imagen.jpg", "de": "cliente"}'::jsonb,
  'an attachment of this chat is located, for the function to download');
select is((select jsonb_agg(public.chat_review_lookup((select id from review_id), 'ver_adjunto',
               jsonb_build_object('mensaje_id', message_id))->>'error')::text
             from unnest(array['9f032900-0000-4000-8000-000000000405',
                               '9f032900-0000-4000-8000-000000000408', 'no-es-un-id'])
                    as message_id),
  '["Ese mensaje no tiene un adjunto guardado.", "Ese mensaje no tiene un adjunto guardado.", "Falta el id del mensaje."]',
  'a message without one, another chat''s attachment and a bad id are refused');
select is((select jsonb_agg(right(message->>'id', 3))::text
             from jsonb_array_elements(public.chat_review_lookup((select id from review_id),
               'ver_mensajes_anteriores', jsonb_build_object('antes_de_n', (
                 select message_sequence from public.messages
                  where id = '9f032900-0000-4000-8000-000000000403')))->'mensajes') message),
  '["401", "402"]', 'older messages are read back from a point');
select is((select public.chat_review_lookup((select id from review_id), 'borrar_todo',
    '{}'::jsonb)->>'error'),
  'Consulta desconocida.', 'there is nothing to call but the lookups');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032900-0000-4000-8000-000000000091"}', true);
select throws_ok($$select public.chat_review_lookup(
    (select id from review_id), 'ver_cliente', '{}'::jsonb)$$,
  '42501', null, 'the shop''s own staff cannot call the lookups: only the review does');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);

-- 4. The database checks that each proposal is still pending.
select is(public.finish_chat_review(
  (select id from review_id),
  jsonb_build_object('resumen', 'Pagó y aceptó el caliper.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'KNOW-PAID',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000404',
                                                '9f032900-0000-4000-8000-000000000405'),
        'cita', 'Depositado, gracias', 'seguridad', 'media',
        'motivo', 'Dice que transfirió.', 'en_el_erp', 'No lo miré.',
        'tarea_tipo', 'pago', 'monto', 64000,
        'tarea_titulo', 'Confirmar transferencia de $64.000 de KNOW-PAID',
        'tarea_detalle', '', 'tarea_vence', '', 'plazo', '', 'plazo_acordado', '',
        'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'KNOW-OWES',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000405'),
        'cita', 'Depositado, gracias', 'seguridad', 'media',
        'motivo', 'Dice que transfirió.', 'en_el_erp', 'FV-KNOW-2 con saldo $30.000 y sin pagos.',
        'tarea_tipo', 'pago', 'monto', 30000,
        'tarea_titulo', 'Confirmar transferencia de $30.000 de KNOW-OWES',
        'tarea_detalle', '', 'tarea_vence', '', 'plazo', '', 'plazo_acordado', '',
        'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'KNOW-LINES',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000402',
                                                '9f032900-0000-4000-8000-000000000405'),
        'cita', 'Dale con el caliper', 'seguridad', 'alta',
        'motivo', 'Aceptó el caliper.', 'en_el_erp', 'No lo miré.',
        'tarea_tipo', 'adicional', 'monto', 0,
        'tarea_titulo', 'Agregar caliper $10.000 a KNOW-LINES',
        'tarea_detalle', '', 'tarea_vence', '', 'plazo', '', 'plazo_acordado', '',
        'lineas', jsonb_build_array(jsonb_build_object(
          'nombre', 'Calipers mecánicos', 'sku', 'CAL-1', 'cantidad', 1, 'precio', 10000))),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'KNOW-LINES',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000403'),
        'cita', 'Aprobar presupuesto', 'seguridad', 'alta',
        'motivo', 'Otra regulación acordada.', 'en_el_erp', 'Hay dos regulaciones de antes.',
        'tarea_tipo', 'adicional', 'monto', 0,
        'tarea_titulo', 'Agregar otra regulación de frenos a KNOW-LINES',
        'tarea_detalle', '', 'tarea_vence', '', 'plazo', '', 'plazo_acordado', '',
        'lineas', jsonb_build_array(jsonb_build_object(
          'nombre', 'Regulación de frenos', 'sku', '', 'cantidad', 1, 'precio', 5000))),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'KNOW-WAIT',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000405'),
        'cita', 'Dale con el caliper', 'seguridad', 'media',
        'motivo', 'Aprueba sólo una parte.', 'en_el_erp', 'Sigue en ESPERANDO_APROBACION.',
        'tarea_tipo', 'no_aplica', 'monto', 0,
        'tarea_titulo', '', 'tarea_detalle', '', 'tarea_vence', '',
        'plazo', '', 'plazo_acordado', '', 'lineas', '[]'::jsonb)
    )),
  '{"input_tokens":9000,"output_tokens":900,"llamadas":2,"consultas":{"ver_adjunto":1}}'::jsonb,
  'claude-opus-5-5', 0.0540),
  '{"ok": true, "saved": 5, "state": "done", "applied": 0, "dropped": 0, "already_done": 2}'::jsonb,
  'five actions are kept, and two are already done in the ERP');
select is((select array_agg(job.job_number || ':' || action.state || ':'
                            || coalesce(action.result->>'skip_reason', '-')
                            order by job.job_number, action.created_at, action.id)::text
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032900-0000-4000-8000-000000000001'),
  '{KNOW-LINES:skipped:already_added,KNOW-LINES:proposed:-,KNOW-OWES:proposed:-,KNOW-PAID:skipped:already_paid,KNOW-WAIT:proposed:-}',
  'a payment on record and a line already in the job are discarded; a line that was there from before with the same price is not taken for the extra');
select is((select (payload->>'tarea_tipo') || ':' || (payload->>'monto') || ':' || (payload->>'erp')
             from public.chat_review_actions
            where tenant_id = '9f032900-0000-4000-8000-000000000001'
              and job_id = '9f032900-0000-4000-8000-000000000212'),
  'pago:30000:FV-KNOW-2 con saldo $30.000 y sin pagos.',
  'a payment to confirm keeps its amount and what Claude saw in the ERP');
select is((select usage->'consultas'->>'ver_adjunto' || ':' || (usage->>'acciones_ya_hechas')
             from public.chat_reviews where id = (select id from review_id)),
  '1:2', 'the review keeps what it looked up and how many were already done');

-- 5. What was left pending settles itself when somebody does it.
set local session_replication_role = replica;
insert into public.sales_payments(id, tenant_id, invoice_id, payment_method_id, amount,
  created_at)
values ('9f032900-0000-4000-8000-000000000512', '9f032900-0000-4000-8000-000000000001',
  '9f032900-0000-4000-8000-000000000502',
  (select id from public.payment_methods
    where tenant_id = '9f032900-0000-4000-8000-000000000001'
    order by sort_order, code limit 1),
  30000, now());
set local session_replication_role = origin;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032900-0000-4000-8000-000000000091"}', true);
select public.transition_mechanic_job_status(
  '9f032900-0000-4000-8000-000000000214',
  (select id from public.job_statuses
    where tenant_id = '9f032900-0000-4000-8000-000000000001' and code = 'COMENZAR'),
  'chat-review-knows-somebody-started-it');
select is((select jsonb_array_length(public.chat_review_notes_v1(
    '9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000311')->'items')),
  1, 'opening the chat shows only what is still pending: the other regulation');
select is((select array_agg(job.job_number || ':' || action.state || ':'
                            || coalesce(action.result->>'skip_reason', '-')
                            order by job.job_number)::text
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032900-0000-4000-8000-000000000001'
              and job.job_number in ('KNOW-OWES', 'KNOW-WAIT')),
  '{KNOW-OWES:skipped:already_paid,KNOW-WAIT:skipped:already_started}',
  'the payment somebody registered and the job somebody started closed their proposals');
select is((select count(*)::int from public.smart_tasks
            where tenant_id = '9f032900-0000-4000-8000-000000000001'
              and id <> '9f032900-0000-4000-8000-000000000801'),
  0, 'and in shadow no task was ever created');
select is((select public.chat_review_action_command_v1(
    '9f032900-0000-4000-8000-000000000001',
    (select id from public.chat_review_actions
      where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'proposed'),
    'apply')->'item'->'task'->>'status'),
  'pending', 'a person applies the extra that is really missing, and its task is created');

-- 6. Acting: a task Claude created closes when the ERP shows it done.
select set_config('request.jwt.claims', '{}', true);
update public.company_settings set value = 'act'
 where tenant_id = '9f032900-0000-4000-8000-000000000001' and key = 'chat_review_mode';
-- Each kind has its own switch (20261231120000).
insert into public.company_settings(tenant_id, key, value, updated_at) values
  ('9f032900-0000-4000-8000-000000000001', 'claude_act_task', 'on', now()),
  ('9f032900-0000-4000-8000-000000000001', 'claude_act_approval', 'on', now()),
  ('9f032900-0000-4000-8000-000000000001', 'claude_act_deadline', 'on', now());
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, metadata, created_at)
values ('9f032900-0000-4000-8000-000000000409', '9f032900-0000-4000-8000-000000000311',
  null, '9f032900-0000-4000-8000-000000000001',
  'Te transferí los $12.000 de la otra. Y ponle el disco también', 'text', 'inbound',
  '{}'::jsonb, now());
select is(public.dispatch_chat_reviews(
    array['9f032900-0000-4000-8000-000000000311']::uuid[], true), 1,
  'a new message brings the conversation back, now acting');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'dispatched';
select is(public.finish_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'running'),
  jsonb_build_object('resumen', 'Avisa otro pago y pide el disco.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'KNOW-LATER',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000409'),
        'cita', 'Te transferí los $12.000 de la otra', 'seguridad', 'media',
        'motivo', 'Dice que transfirió.', 'en_el_erp', 'FV-KNOW-4 con saldo $12.000 y sin pagos.',
        'tarea_tipo', 'pago', 'monto', 12000,
        'tarea_titulo', 'Confirmar transferencia de $12.000 de KNOW-LATER',
        'tarea_detalle', '', 'tarea_vence', '', 'plazo', '', 'plazo_acordado', '',
        'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'KNOW-LINES',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-000000000409'),
        'cita', 'ponle el disco también', 'seguridad', 'alta',
        'motivo', 'Pidió el disco.', 'en_el_erp', 'No hay disco en las líneas.',
        'tarea_tipo', 'adicional', 'monto', 0,
        'tarea_titulo', 'Agregar disco $15.000 a KNOW-LINES',
        'tarea_detalle', '', 'tarea_vence', '', 'plazo', '', 'plazo_acordado', '',
        'lineas', jsonb_build_array(jsonb_build_object(
          'nombre', 'Disco de freno 160 mm', 'sku', 'DIS-160', 'cantidad', 1,
          'precio', 15000)))
    )),
  '{}'::jsonb, 'claude-opus-5-5', 0.02),
  '{"ok": true, "saved": 2, "state": "done", "applied": 2, "dropped": 0, "already_done": 0}'::jsonb,
  'what the ERP does not show yet becomes two tasks');
-- The team registers the payment and adds the disc by hand, without ticking
-- any task.
select set_config('request.jwt.claims', '{}', true);
set local session_replication_role = replica;
insert into public.sales_payments(id, tenant_id, invoice_id, payment_method_id, amount,
  created_at)
values ('9f032900-0000-4000-8000-000000000513', '9f032900-0000-4000-8000-000000000001',
  '9f032900-0000-4000-8000-000000000504',
  (select id from public.payment_methods
    where tenant_id = '9f032900-0000-4000-8000-000000000001'
    order by sort_order, code limit 1),
  12000, now());
set local session_replication_role = origin;
insert into public.mechanic_job_items(tenant_id, job_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
values ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000213',
  'DISCO DE FRENO 160 MM 6 PERNOS', 'product', 1, 15000, 15000, 'none');
select is(public.dispatch_chat_reviews(), 0,
  'the schedule, outside its hours or switched off, dispatches nothing');
select is((select array_agg(job.job_number || ':' || task.status || ':'
                            || (action.result->>'closed_reason') order by job.job_number)::text
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
             join public.smart_tasks task on task.id::text = action.result->>'task_id'
            where action.tenant_id = '9f032900-0000-4000-8000-000000000001'
              and action.applied_auto),
  '{KNOW-LATER:completed:already_paid,KNOW-LINES:completed:already_added}',
  'but it still closes Claude''s two tasks: the payment is on record and the disc is in the job');
select is((select (result->>'lines_added_at' is not null)::text
             from public.chat_review_actions action
            where action.tenant_id = '9f032900-0000-4000-8000-000000000001'
              and action.applied_auto
              and action.job_id = '9f032900-0000-4000-8000-000000000213'),
  'true', 'and the extra stops offering its lines to the mechanic');
select is((select task.status from public.smart_tasks task
            join public.chat_review_actions action
              on task.id::text = action.result->>'task_id'
           where action.tenant_id = '9f032900-0000-4000-8000-000000000001'
             and not action.applied_auto),
  'pending', 'a task whose extra nobody added stays open');

-- 7. A written yes waits for a person when it is not clean, and a tap on the
--    button for a job that is not waiting is left for a person too.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values
  ('9f032900-0000-4000-8000-000000000218', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-DOUBT', 'quotation', 'pending', now() + interval '7 days',
   'ESPERANDO_APROBACION', '9f032900-0000-4000-8000-000000000091'),
  ('9f032900-0000-4000-8000-000000000219', '9f032900-0000-4000-8000-000000000001',
   '9f032900-0000-4000-8000-000000000111', '9f032900-0000-4000-8000-000000000141',
   'KNOW-TAPPED', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', '9f032900-0000-4000-8000-000000000091');
insert into public.mechanic_job_items(tenant_id, job_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
values ('9f032900-0000-4000-8000-000000000001', '9f032900-0000-4000-8000-000000000219',
  'Ajuste de frenos', 'service', 1, 12000, 12000, 'none');
-- The button path writes the approval first (20261207090000).
select public.mechanic_job_register_messaging_approval_internal(
  '9f032900-0000-4000-8000-000000000219', 'whatsapp_button', '12000',
  '{}'::jsonb, 'whatsapp-button:wamid.KNOW-TAPPED');
select public.transition_mechanic_job_quotation(
  '9f032900-0000-4000-8000-000000000219', 'approved', 'Aprobado con el botón',
  '9f032900-0000-4000-8000-0000000009c1');
select set_config('request.jwt.claims', '{}', true);
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, metadata, created_at)
values ('9f032900-0000-4000-8000-00000000040a', '9f032900-0000-4000-8000-000000000311',
  null, '9f032900-0000-4000-8000-000000000001', 'dale, pero sin la cadena', 'text',
  'inbound', '{}'::jsonb, now());
select public.dispatch_chat_reviews(
  array['9f032900-0000-4000-8000-000000000311']::uuid[], true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'dispatched';
select is(public.finish_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'running'),
  jsonb_build_object('resumen', 'Aprueba con un cambio.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'KNOW-DOUBT',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-00000000040a'),
        'cita', 'dale, pero sin la cadena', 'seguridad', 'media',
        'motivo', 'Pide sacar la cadena.', 'en_el_erp', 'Sigue en ESPERANDO_APROBACION.',
        'tarea_tipo', 'no_aplica', 'monto', 0,
        'tarea_titulo', '', 'tarea_detalle', '', 'tarea_vence', '',
        'plazo', '', 'plazo_acordado', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'KNOW-TAPPED',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-00000000040a'),
        'cita', 'dale, pero sin la cadena', 'seguridad', 'alta',
        'motivo', 'Aprobó con el botón y nadie lo movió.', 'en_el_erp', 'Sigue en PENDIENTE.',
        'tarea_tipo', 'no_aplica', 'monto', 0,
        'tarea_titulo', '', 'tarea_detalle', '', 'tarea_vence', '',
        'plazo', '', 'plazo_acordado', '', 'lineas', '[]'::jsonb)
    )),
  '{}'::jsonb, 'claude-opus-5-5', 0.02),
  '{"ok": true, "saved": 2, "state": "done", "applied": 0, "dropped": 0, "already_done": 0}'::jsonb,
  'a yes with a condition and a tap on a job that is not waiting are both left for a person');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032900-0000-4000-8000-000000000091"}', true);
select is((select (item->'job'->>'status') || ':' || (item->'result'->>'by_button')
             from (select public.chat_review_action_command_v1(
               '9f032900-0000-4000-8000-000000000001',
               (select id from public.chat_review_actions
                 where tenant_id = '9f032900-0000-4000-8000-000000000001'
                   and job_id = '9f032900-0000-4000-8000-000000000219'),
               'apply')->'item' as item) applied),
  'COMENZAR:true', 'and when the person applies the tapped one, the job goes to the start status');

-- 8. A customer with several bikes in the shop: whose date is it? A person
--    says. And only a yes registered on its own rings the bell (20261231120000).
select set_config('request.jwt.claims', '{}', true);
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, metadata, created_at)
values ('9f032900-0000-4000-8000-00000000040b', '9f032900-0000-4000-8000-000000000311',
  null, '9f032900-0000-4000-8000-000000000001', 'la paso a buscar el sábado en la mañana',
  'text', 'inbound', '{}'::jsonb, now());
select public.dispatch_chat_reviews(
  array['9f032900-0000-4000-8000-000000000311']::uuid[], true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'dispatched';
select is(public.finish_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032900-0000-4000-8000-000000000001' and state = 'running'),
  jsonb_build_object('resumen', 'Retira el sábado.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'KNOW-DOUBT',
        'mensajes_evidencia', jsonb_build_array('9f032900-0000-4000-8000-00000000040b'),
        'cita', 'la paso a buscar el sábado en la mañana', 'seguridad', 'alta',
        'motivo', 'Quedó para el sábado.', 'en_el_erp', 'El trabajo no tiene plazo.',
        'tarea_tipo', 'no_aplica', 'monto', 0,
        'tarea_titulo', '', 'tarea_detalle', '', 'tarea_vence', '',
        'plazo', '2031-03-08 11:00', 'plazo_acordado', 'el sábado en la mañana',
        'lineas', '[]'::jsonb)
    )),
  '{}'::jsonb, 'claude-opus-5-5', 0.02),
  '{"ok": true, "saved": 1, "state": "done", "applied": 0, "dropped": 0, "already_done": 0}'::jsonb,
  'a delivery agreed by a customer with several bikes waits for a person');
select is((select count(*)::int || ':' || (select action.result->>'would' from public.chat_review_actions action
             where action.tenant_id = '9f032900-0000-4000-8000-000000000001' and action.kind = 'deadline')
             from public.erp_notifications notice
            where notice.tenant_id = '9f032900-0000-4000-8000-000000000001'
              and notice.type = 'chat_review_actions'),
  '0:otra_bici', 'it says why, and none of it rings the bell');

-- 9. A chat read for the first time starts at its last fortnight
--    (20261203050000): one whose customer wrote only a month ago is not
--    dispatched, and when they write again the old message is context.
select set_config('request.jwt.claims', '{}', true);
insert into public.conversations(id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
values ('9f032900-0000-4000-8000-000000000313', '9f032900-0000-4000-8000-000000000001',
  'support', 'whatsapp', 'Chat antiguo', 'job', '9f032900-0000-4000-8000-000000000216',
  'active', '9f032900-0000-4000-8000-000000000091');
insert into public.whatsapp_conversation_bindings(id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name)
values ('9f032900-0000-4000-8000-000000000622', '9f032900-0000-4000-8000-000000000001',
  '9f032900-0000-4000-8000-000000000313', '9f032900-0000-4000-8000-000000000611',
  '9f032900-0000-4000-8000-000000000112', '56900000032', '56900000032', 'Otra Clienta');
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, metadata, created_at)
values ('9f032900-0000-4000-8000-000000000411', '9f032900-0000-4000-8000-000000000313',
  null, '9f032900-0000-4000-8000-000000000001', '¿me cotizas una cadena?', 'text',
  'inbound', '{}'::jsonb, now() - interval '30 days');
select is(public.dispatch_chat_reviews(
    array['9f032900-0000-4000-8000-000000000313']::uuid[], true), 0,
  'a chat whose customer wrote only a month ago is not read');
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, metadata, created_at)
values ('9f032900-0000-4000-8000-000000000412', '9f032900-0000-4000-8000-000000000313',
  null, '9f032900-0000-4000-8000-000000000001', 'hola, ¿tienen hora mañana?', 'text',
  'inbound', '{}'::jsonb, now());
select is(public.dispatch_chat_reviews(
    array['9f032900-0000-4000-8000-000000000313']::uuid[], true), 1,
  'when they write again the chat is read');
select is((select review.from_sequence from public.chat_reviews review
            where review.conversation_id = '9f032900-0000-4000-8000-000000000313'),
  (select message_sequence from public.messages
    where id = '9f032900-0000-4000-8000-000000000411'),
  'from after the month-old message, which travels as context');
select is(public.dispatch_chat_reviews(
    array['9f032900-0000-4000-8000-000000000311']::uuid[], true, true), 1,
  'reading a chat again from its first message stays a deliberate, named act');
select is((select review.from_sequence from public.chat_reviews review
            where review.conversation_id = '9f032900-0000-4000-8000-000000000311'
              and review.state = 'dispatched'),
  0::bigint, 'and that one starts at zero');

-- R-235: a cancelled invoice says so on the job's card and owes nothing, dated or not.
set local session_replication_role = replica;
update public.sales_invoices set status = 'cancelled' where id = '9f032900-0000-4000-8000-000000000504';
set local session_replication_role = origin;
select is((select public.chat_review_job_card_internal(job)->'cobro'->>'estado'
             from public.mechanic_jobs job where job.invoice_id = '9f032900-0000-4000-8000-000000000504'),
  'anulada', 'a cancelled invoice without a date is not «emitida, con saldo»');
select ok((select not (public.chat_review_job_card_internal(job)->'cobro' ? 'saldo')
             from public.mechanic_jobs job where job.invoice_id = '9f032900-0000-4000-8000-000000000504'),
  'and it has no balance to collect');
select * from finish();
rollback;
