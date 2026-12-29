-- Claude acting on WhatsApp chats (20261203010000, 20261203030000): in «act»
-- mode a clear written yes is kept in the job's history with the customer's
-- words and moves a job that was waiting for approval to the shop's start
-- status through the canonical status command, without closing the quotation
-- (a decided quotation freezes the job); an agreed delivery is set on an open
-- job; and a task lands unassigned in the team tray. What the ERP already
-- shows done is discarded with its reason (a job the shop already started, a
-- finished job, a date that passed); anything short of the safety rules stays
-- proposed for a person. Every applied action can be undone without stepping
-- on what a person changed afterwards, staff apply or dismiss what was left,
-- an extra's lines are confirmed by the mechanic (reopening and re-approving
-- a quotation the customer had approved with the button), and nothing repeats
-- in a later review. All data is synthetic and rolled back.
-- Each kind of action has its own switch, and a customer with several bikes in
-- the shop is left to a person (20261231120000): here a person confirms those;
-- what happens on its own is in what_claude_does_alone.sql.
begin;
select plan(62);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

delete from net.http_request_queue;
insert into public.chat_review_runtime (singleton, endpoint)
values (true, 'https://example.invalid/functions/v1/chat-review')
on conflict (singleton) do nothing;

insert into public.tenants(id, shop_name) values
  ('9f032800-0000-4000-8000-000000000001', 'Chat Review Act Test'),
  ('9f032800-0000-4000-8000-000000000002', 'Another Shop');
-- El tope del espacio de la Consola vive junto al crédito (20261205060000).
insert into public.ai_credit_settings (tenant_id, monthly_credit_microusd, credit_day,
  workspace_cap_microusd)
values ('9f032800-0000-4000-8000-000000000001', 200000000, 25, 60000000);
insert into auth.users(id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
  ('9f032800-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'chat-review-act-staff@example.invalid', '', now(), '{}',
   '{"tenant_id":"9f032800-0000-4000-8000-000000000001"}', now(), now()),
  ('9f032800-0000-4000-8000-000000000092', 'authenticated', 'authenticated',
   'chat-review-act-other@example.invalid', '', now(), '{}',
   '{"tenant_id":"9f032800-0000-4000-8000-000000000002"}', now(), now());
delete from public.user_profiles
 where user_id in ('9f032800-0000-4000-8000-000000000091',
                   '9f032800-0000-4000-8000-000000000092');
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values
  ('9f032800-0000-4000-8000-000000000091', '9f032800-0000-4000-8000-000000000001',
   'admin', '{}', true),
  ('9f032800-0000-4000-8000-000000000092', '9f032800-0000-4000-8000-000000000002',
   'admin', '{}', true);
insert into public.customers(id, tenant_id, name) values
  ('9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000001',
   'Cliente Sintético');
insert into public.company_settings(tenant_id, key, value, updated_at) values
  ('9f032800-0000-4000-8000-000000000001', 'chat_review_mode', 'act', now()),
  ('9f032800-0000-4000-8000-000000000001', 'claude_act_approval', 'on', now()),
  ('9f032800-0000-4000-8000-000000000001', 'claude_act_deadline', 'on', now()),
  ('9f032800-0000-4000-8000-000000000001', 'claude_act_task', 'on', now()),
  ('9f032800-0000-4000-8000-000000000001', 'chat_review_approved_status', 'comenzar', now());
-- The shop's own start status; the system ones come with the tenant.
insert into public.job_statuses(tenant_id, name, code, phase, sort_order) values
  ('9f032800-0000-4000-8000-000000000001', 'Esperando Aprobación',
   'ESPERANDO_APROBACION', 'in_progress', 0),
  ('9f032800-0000-4000-8000-000000000001', 'COMENZAR', 'COMENZAR', 'in_progress', 4),
  ('9f032800-0000-4000-8000-000000000001', 'Terminado', 'FINALIZADO', 'complete', 1),
  ('9f032800-0000-4000-8000-000000000001', 'Diagnóstico', 'DIAGNOSTICO', 'in_progress', 1)
on conflict (tenant_id, code) do nothing;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.bikes(id, tenant_id, customer_id, brand, model)
values ('9f032800-0000-4000-8000-000000000141', '9f032800-0000-4000-8000-000000000001',
  '9f032800-0000-4000-8000-000000000111', 'Trek', 'Marlin 7');
set local session_replication_role = origin;

-- Six jobs of the same customer: one waiting for approval, one finished,
-- one for a date that already passed, one the shop already started without
-- the written yes on record, one the customer approved with the button that
-- nobody moved on, and one still in diagnosis.
insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type,
  quotation_status, quotation_valid_until, status, created_by)
values
  ('9f032800-0000-4000-8000-000000000215', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000141',
   'ACT-WAITING', 'quotation', 'pending', now() + interval '7 days',
   'ESPERANDO_APROBACION', '9f032800-0000-4000-8000-000000000091'),
  ('9f032800-0000-4000-8000-000000000218', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000141',
   'ACT-STARTED', 'quotation', 'pending', now() + interval '7 days', 'COMENZAR',
   '9f032800-0000-4000-8000-000000000091'),
  ('9f032800-0000-4000-8000-000000000216', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000141',
   'ACT-FINISHED', 'quotation', 'pending', now() + interval '7 days', 'FINALIZADO',
   '9f032800-0000-4000-8000-000000000091'),
  ('9f032800-0000-4000-8000-000000000217', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000141',
   'ACT-PAST', 'quotation', 'pending', now() + interval '7 days', 'COMENZAR',
   '9f032800-0000-4000-8000-000000000091'),
  ('9f032800-0000-4000-8000-000000000219', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000141',
   'ACT-BUTTON', 'quotation', 'pending', now() + interval '7 days',
   'ESPERANDO_APROBACION', '9f032800-0000-4000-8000-000000000091'),
  ('9f032800-0000-4000-8000-00000000021a', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000111', '9f032800-0000-4000-8000-000000000141',
   'ACT-DIAG', 'quotation', 'pending', now() + interval '7 days', 'DIAGNOSTICO',
   '9f032800-0000-4000-8000-000000000091');
insert into public.mechanic_job_items(tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('9f032800-0000-4000-8000-000000000001', '9f032800-0000-4000-8000-000000000215',
  'Mantención Full', 'service', 1, 80000, 80000, 'none'),
  ('9f032800-0000-4000-8000-000000000001', '9f032800-0000-4000-8000-000000000219',
  'Ajuste de frenos', 'service', 1, 12000, 12000, 'none');

insert into public.conversations(id, tenant_id, type, channel, title, context_type, context_id,
  status, created_by)
values
  ('9f032800-0000-4000-8000-000000000312', '9f032800-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Chat review act', 'job', '9f032800-0000-4000-8000-000000000215',
   'active', '9f032800-0000-4000-8000-000000000091');
insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active)
values ('9f032800-0000-4000-8000-000000000611', '9f032800-0000-4000-8000-000000000001',
  'chat-review-act-phone', 'Synthetic', true);
insert into public.whatsapp_conversation_bindings(id, tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number, contact_name)
values
  ('9f032800-0000-4000-8000-000000000621', '9f032800-0000-4000-8000-000000000001',
   '9f032800-0000-4000-8000-000000000312', '9f032800-0000-4000-8000-000000000611',
   '9f032800-0000-4000-8000-000000000111', '56900000021', '56900000021', 'Cliente Sintético');

insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
values
  ('9f032800-0000-4000-8000-000000000401', '9f032800-0000-4000-8000-000000000312',
   '9f032800-0000-4000-8000-000000000091', '9f032800-0000-4000-8000-000000000001',
   'Son $80.000 la mantención; el caliper sale $10.000 aparte', 'text', 'outbound',
   now() - interval '1 hour'),
  ('9f032800-0000-4000-8000-000000000402', '9f032800-0000-4000-8000-000000000312',
   null, '9f032800-0000-4000-8000-000000000001', 'aprobado entonces', 'text', 'inbound',
   now() - interval '50 minutes'),
  ('9f032800-0000-4000-8000-000000000403', '9f032800-0000-4000-8000-000000000312',
   null, '9f032800-0000-4000-8000-000000000001', 'la paso a buscar el sábado en la mañana',
   'text', 'inbound', now() - interval '49 minutes'),
  ('9f032800-0000-4000-8000-000000000404', '9f032800-0000-4000-8000-000000000312',
   '9f032800-0000-4000-8000-000000000091', '9f032800-0000-4000-8000-000000000001',
   'perfecto, te aviso', 'text', 'outbound', now() - interval '48 minutes');

-- 1. The shop's mode travels with the review.
select is(public.chat_review_tenant_mode_internal('9f032800-0000-4000-8000-000000000001'),
  'act', 'the shop is in act mode');
select is(public.chat_review_tenant_mode_internal('9f032800-0000-4000-8000-000000000002'),
  'off', 'a shop without the setting is off');
select is((public.chat_review_approved_status_internal('9f032800-0000-4000-8000-000000000001')).code
          || ':' || array_to_string(public.chat_review_waiting_statuses_internal('9f032800-0000-4000-8000-000000000001'), ','),
  'COMENZAR:ESPERANDO_APROBACION',
  'the shop says where a job goes on a yes; it waits in «Esperando aprobación» unless told otherwise');
select is((public.chat_review_approved_status_internal(
    '9f032800-0000-4000-8000-000000000002')).id, null,
  'a shop that never chose a start status has none');

-- The customer approved one quotation with the button, and nobody moved it.
-- The button path writes the approval first (20261207090000), then closes
-- the quotation.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select public.mechanic_job_register_messaging_approval_internal(
  '9f032800-0000-4000-8000-000000000219', 'whatsapp_button', '12000',
  '{}'::jsonb, 'whatsapp-button:wamid.ACT-BUTTON');
select public.transition_mechanic_job_quotation(
  '9f032800-0000-4000-8000-000000000219', 'approved', 'Aprobado con el botón',
  '9f032800-0000-4000-8000-0000000009b1');
select set_config('request.jwt.claims', '{}', true);

select is(public.dispatch_chat_reviews(
    array['9f032800-0000-4000-8000-000000000312']::uuid[], true), 1,
  'the conversation is dispatched');
select is((select mode from public.chat_reviews where tenant_id = '9f032800-0000-4000-8000-000000000001'),
  'act', 'the review is stamped with the mode of the shop');
select throws_ok($$select public.dispatch_chat_reviews(null, true, true)$$,
  '22023', null, 'reading again from the start needs the conversations named');

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where tenant_id = '9f032800-0000-4000-8000-000000000001';

-- 2. Finishing applies what meets the safety rules and leaves the rest.
select is(public.finish_chat_review(
  (select id from public.chat_reviews where tenant_id = '9f032800-0000-4000-8000-000000000001'),
  jsonb_build_object('resumen', 'Aprobó y retira el sábado.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'ACT-WAITING',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000402'),
        'cita', 'aprobado entonces', 'seguridad', 'alta', 'motivo', 'Aprueba sin condiciones.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'ACT-STARTED',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000402'),
        'cita', 'aprobado entonces', 'seguridad', 'alta', 'motivo', 'Aprueba sin condiciones.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'ACT-DIAG',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000402'),
        'cita', 'aprobado entonces', 'seguridad', 'alta', 'motivo', 'Aprueba el precio que se le dio por chat.',
        'en_el_erp', 'Sigue en DIAGNOSTICO y nunca ha partido.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'ACT-BUTTON',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000402'),
        'cita', 'aprobado entonces', 'seguridad', 'alta', 'motivo', 'Aprobó con el botón y sigue esperando.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'ACT-WAITING',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000403'),
        'cita', 'la paso a buscar el sábado en la mañana', 'seguridad', 'media', 'motivo', 'Retira el sábado.',
        'plazo', '2031-03-08 11:00', 'plazo_acordado', 'el sábado en la mañana',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'ACT-FINISHED',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000403'),
        'cita', 'la paso a buscar el sábado en la mañana', 'seguridad', 'alta', 'motivo', 'Ya está terminada.',
        'plazo', '2031-03-08 11:00', 'plazo_acordado', 'el sábado',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'ACT-STARTED',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000403'),
        'cita', 'la paso a buscar el sábado en la mañana', 'seguridad', 'baja', 'motivo', 'No queda claro de cuál bici habla.',
        'plazo', '2031-03-08 11:00', 'plazo_acordado', 'el sábado',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'ACT-PAST',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000403'),
        'cita', 'la paso a buscar el sábado en la mañana', 'seguridad', 'alta', 'motivo', 'Fecha que ya pasó.',
        'plazo', '2020-01-04 11:00', 'plazo_acordado', 'el sábado',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'ACT-WAITING',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000401'),
        'cita', 'el caliper sale $10.000 aparte', 'seguridad', 'alta', 'motivo', 'Adicional acordado que no está en las líneas.',
        'en_el_erp', 'Las líneas suman $80.000 y no hay caliper.', 'tarea_tipo', 'adicional',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', 'Agregar caliper $10.000 a ACT-WAITING', 'tarea_detalle', 'El cliente aceptó.',
        'tarea_vence', '2031-03-07', 'lineas', jsonb_build_array(
          jsonb_build_object('nombre', 'Caliper', 'sku', 'CAL-1', 'cantidad', 1, 'precio', 10000),
          jsonb_build_object('nombre', '', 'cantidad', 1, 'precio', 5),
          jsonb_build_object('nombre', 'Sin cantidad', 'cantidad', 0, 'precio', 5))),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'ACT-BUTTON',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000401'),
        'cita', 'el caliper sale $10.000 aparte', 'seguridad', 'alta', 'motivo', 'Adicional sobre un presupuesto ya aprobado.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', 'Agregar disco $15.000 a ACT-BUTTON', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', jsonb_build_array(
          jsonb_build_object('nombre', 'Disco 160 mm', 'cantidad', 1, 'precio', 15000))),
      jsonb_build_object('tipo', 'tarea', 'trabajo', '',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000404'),
        'cita', 'perfecto, te aviso', 'seguridad', 'baja', 'motivo', 'Sospecha.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', 'Avisar al cliente', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'plazo', 'trabajo', 'ACT-WAITING',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000403'),
        'cita', 'el sábado', 'seguridad', 'alta', 'motivo', 'Fecha que no existe.',
        'plazo', '2031-02-31 11:00', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb)
    )),
  '{"input_tokens":5000,"output_tokens":900}'::jsonb, 'claude-opus-5-5', 0.0380),
  '{"ok": true, "saved": 11, "state": "done", "applied": 2, "dropped": 1, "already_done": 3}'::jsonb,
  'eleven actions are kept: the two tasks applied, three already done in the ERP; a date that does not exist is dropped');
select is((select array_agg(job.job_number || ':' || action.kind || ':' || (action.result->>'would') order by job.job_number, action.kind)::text
             from public.chat_review_actions action join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001' and action.result ? 'would'),
  '{ACT-BUTTON:quote_approval:otra_bici,ACT-DIAG:quote_approval:no_esperaba_el_si,ACT-STARTED:deadline:no_es_seguro,ACT-WAITING:deadline:otra_bici,ACT-WAITING:quote_approval:otra_bici}',
  'one yes and one date for a customer with several bikes wait for a person, and each says why');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032800-0000-4000-8000-000000000091"}', true);
select public.chat_review_action_command_v1('9f032800-0000-4000-8000-000000000001', action.id, 'apply')
  from public.chat_review_actions action join public.mechanic_jobs job on job.id = action.job_id
 where action.tenant_id = '9f032800-0000-4000-8000-000000000001' and action.result->>'would' = 'otra_bici'
 order by job.job_number desc, action.kind desc;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);

select is((select array_agg(job.job_number || ':' || action.kind || ':' || action.state
                            order by job.job_number, action.kind)::text
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001'),
  '{ACT-BUTTON:quote_approval:applied,ACT-BUTTON:task:applied,ACT-DIAG:quote_approval:proposed,ACT-FINISHED:deadline:skipped,ACT-PAST:deadline:skipped,ACT-STARTED:deadline:proposed,ACT-STARTED:quote_approval:skipped,ACT-WAITING:deadline:applied,ACT-WAITING:quote_approval:applied,ACT-WAITING:task:applied}',
  'the clear ones are applied; a job still in diagnosis and a doubtful delivery wait for a person; what is already done is discarded');
select is((select array_agg(job.job_number || ':' || (action.result->>'skip_reason')
                            order by job.job_number)::text
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
              and action.state = 'skipped'),
  '{ACT-FINISHED:job_closed,ACT-PAST:expired,ACT-STARTED:already_started}',
  'each discarded one says why: the job is finished, the date passed, the shop already started it');
select is((select state from public.chat_review_actions
            where tenant_id = '9f032800-0000-4000-8000-000000000001' and kind = 'task' and job_id is null),
  'proposed', 'a low-confidence task is not created on its own');

-- 3. The written yes: the job leaves the wait and its quotation is approved.
--    Approving no longer freezes the job (20261207100000, B1.3).
select is((select status || ':' || quotation_status || ':' || approved_by_customer::text
             from public.mechanic_jobs where id = '9f032800-0000-4000-8000-000000000215'),
  'COMENZAR:approved:true',
  'the waiting job moves to the shop''s start status and its quotation is approved');
select is((select count(*)::int from public.mechanic_job_status_transitions
            where job_id = '9f032800-0000-4000-8000-000000000215'
              and from_status = 'ESPERANDO_APROBACION' and to_status = 'COMENZAR'),
  1, 'through the canonical status command, which leaves its ledger row');
select is((select count(*)::int from public.mechanic_job_timeline
            where job_id in ('9f032800-0000-4000-8000-000000000215',
                             '9f032800-0000-4000-8000-000000000218')
              and event_type = 'approved'
              and description = 'Aprobado · WhatsApp escrito · $80.000 · «aprobado entonces»'),
  1, 'the yes is in the waiting job''s history with the customer''s words, and nowhere else');
select is((select approval.channel || ':' || approval.scope || ':'
                  || (approval.approved_at = message.created_at)::text
             from public.mechanic_job_approvals approval
             join public.messages message
               on message.id = '9f032800-0000-4000-8000-000000000402'
            where approval.job_id = '9f032800-0000-4000-8000-000000000215'),
  'whatsapp_text:quote:true',
  'the written yes is the job''s approval, at the time the customer wrote it (20261207090000)');
select is((select (result->>'total')::numeric::text || ':' || (result->>'moved_to')
                  || ':' || (before->>'status')
             from public.chat_review_actions
            where tenant_id = '9f032800-0000-4000-8000-000000000001' and kind = 'quote_approval'
              and job_id = '9f032800-0000-4000-8000-000000000215'),
  '80000:COMENZAR:ESPERANDO_APROBACION',
  'the action keeps the total, where the job went and where it was');
select is((select job.status || ':' || action.state || ':' || (action.applied_at is null)::text
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001' and action.kind = 'quote_approval'
              and action.job_id = '9f032800-0000-4000-8000-000000000218'),
  'COMENZAR:skipped:true', 'a job the shop had already started needs nothing: the yes is already on the board');
select is((select job.status || ':' || job.quotation_status || ':'
                  || (action.result->>'by_button')
             from public.chat_review_actions action
             join public.mechanic_jobs job on job.id = action.job_id
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001' and action.kind = 'quote_approval'
              and action.job_id = '9f032800-0000-4000-8000-000000000219'),
  'COMENZAR:approved:true',
  'a job approved with the button that nobody moved is moved too');

-- 4. The delivery and the task.
select is((select deadline from public.mechanic_jobs
            where id = '9f032800-0000-4000-8000-000000000215'),
  '2031-03-08 11:00'::timestamp at time zone 'America/Santiago',
  'the delivery is set in Chile time');
select is((select task.status || ':' || task.visibility || ':'
                  || coalesce(task.assigned_to::text, 'unassigned') || ':'
                  || to_char(task.due_date at time zone 'America/Santiago',
                             'YYYY-MM-DD HH24:MI')
             from public.smart_tasks task
            where task.tenant_id = '9f032800-0000-4000-8000-000000000001'
              and task.linked_job_id = '9f032800-0000-4000-8000-000000000215'),
  'pending:team:unassigned:2031-03-07 18:00',
  'the task lands unassigned in the team tray, on its job, with its day');
select is((select payload->'lineas' from public.chat_review_actions
            where tenant_id = '9f032800-0000-4000-8000-000000000001' and kind = 'task'
              and job_id = '9f032800-0000-4000-8000-000000000215'),
  '[{"sku": "CAL-1", "nombre": "Caliper", "precio": 10000, "cantidad": 1}]'::jsonb,
  'only the lines that make sense are kept for the mechanic to confirm, with their catalog code');
select is((select (payload->>'tarea_tipo') || '|' || (payload->>'erp') || '|'
                  || (task.description like '%En el ERP: Las líneas suman $80.000 y no hay caliper.%')::text
             from public.chat_review_actions action
             join public.smart_tasks task on task.id::text = action.result->>'task_id'
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001' and action.kind = 'task'
              and action.job_id = '9f032800-0000-4000-8000-000000000215'),
  'adicional|Las líneas suman $80.000 y no hay caliper.|true',
  'the action and its task keep what Claude checked in the ERP');
select is((select count(*)::int from public.mechanic_job_items
            where job_id = '9f032800-0000-4000-8000-000000000215'),
  1, 'no line is added to the job on its own');

-- 5. The bell is for a customer's yes that Claude registered on its own.
select is((select count(*)::int from public.erp_notifications
            where tenant_id = '9f032800-0000-4000-8000-000000000001' and type = 'chat_review_actions'),
  0, 'a review that only left tasks and proposals rings no bell');

-- 6. Only the shop's staff read it.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032800-0000-4000-8000-000000000092"}', true);
select throws_ok($$select public.chat_review_overview_v1(
    '9f032800-0000-4000-8000-000000000001')$$,
  '42501', null, 'another shop''s staff cannot read the reviews');
select throws_ok($$select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select id from public.chat_review_actions
      where tenant_id = '9f032800-0000-4000-8000-000000000001' limit 1), 'undo')$$,
  '42501', null, 'nor undo them');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032800-0000-4000-8000-000000000091"}', true);
create temporary table overview on commit drop as
select public.chat_review_overview_v1('9f032800-0000-4000-8000-000000000001') as body;
select is((select body->>'mode' from overview), 'act', 'the overview says the mode');
select is((select (body->>'can_edit') || ':' || (body->>'month_cost_usd') || ':'
                  || (body->>'month_cap_usd') from overview),
  'true:0.04:60.00', 'and who may change it, the month''s spend and its cap');
select is((select jsonb_array_length(body->'items') from overview), 11,
  'with every action');
select is((select item->'job'->>'number' || ':' || (item->'customer'->>'name') || ':'
                  || (item->'evidence'->>'from') || ':' || (item->'job'->>'status')
             from overview, jsonb_array_elements(body->'items') item
            where item->>'kind' = 'quote_approval'
              and item->'job'->>'number' = 'ACT-WAITING'),
  'ACT-WAITING:Cliente Sintético:cliente:COMENZAR',
  'each one carries its job, its customer and who wrote the proof');
select is((select jsonb_array_length(public.chat_review_notes_v1(
    '9f032800-0000-4000-8000-000000000001', null, '9f032800-0000-4000-8000-000000000215')->'items')),
  3, 'a job''s notes are its own actions');
select throws_ok($$select public.chat_review_notes_v1(
    '9f032800-0000-4000-8000-000000000001')$$,
  '22023', null, 'notes need a conversation or a job');

-- 7. Undo.
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'quote_approval' and job.job_number = 'ACT-WAITING'),
    'undo')->'item'->>'state'),
  'undone', 'undoing the yes marks the action undone');
select is((select status || ':' || quotation_status
             from public.mechanic_jobs where id = '9f032800-0000-4000-8000-000000000215'),
  'ESPERANDO_APROBACION:pending', 'and the job waits for approval again');
select is((select (approval.undone_at is not null)::text || ':'
                  || (select count(*)::text from public.mechanic_job_timeline line
                       where line.job_id = approval.job_id
                         and line.event_type = 'approval_undone')
             from public.mechanic_job_approvals approval
            where approval.job_id = '9f032800-0000-4000-8000-000000000215'),
  'true:1', 'and its approval is undone, with one line in the history');
-- A job that never started and waits somewhere else is moved by a person.
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'quote_approval' and job.job_number = 'ACT-DIAG'),
    'apply')->'item'->'result'->>'moved_to'),
  'COMENZAR', 'a person applies the yes of a job in diagnosis, and it goes to the start status');
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'quote_approval' and job.job_number = 'ACT-DIAG'),
    'undo')->'item'->'job'->>'status'),
  'DIAGNOSTICO', 'and undoing it puts the job back in diagnosis');
-- Somebody moved the button-approved job on before the undo.
select public.transition_mechanic_job_status(
  '9f032800-0000-4000-8000-000000000219',
  (select id from public.job_statuses
    where tenant_id = '9f032800-0000-4000-8000-000000000001' and code = 'DIAGNOSTICO'),
  'chat-review-test-moved-on');
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'quote_approval' and job.job_number = 'ACT-BUTTON'),
    'undo')->'item'->'result'->>'undo_note'),
  'estado_cambiado_despues', 'undo notices the job was moved on by hand');
select is((select status || ':' || quotation_status from public.mechanic_jobs
            where id = '9f032800-0000-4000-8000-000000000219'),
  'DIAGNOSTICO:approved', 'and leaves it, and the customer''s button approval, alone');
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'deadline' and job.job_number = 'ACT-WAITING'),
    'undo')->'item'->>'state'),
  'undone', 'undoing the delivery marks the action undone');
select is((select deadline from public.mechanic_jobs
            where id = '9f032800-0000-4000-8000-000000000215'),
  null, 'and the job has the delivery it had before');

-- 8. A person applies what was left; a delivery edited by hand afterwards is
--    not stepped on by undo.
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'deadline' and job.job_number = 'ACT-STARTED'),
    'apply')->'item'->>'applied_auto'),
  'false', 'a person applies a proposed delivery, and it is on record as theirs');
update public.mechanic_jobs set deadline = '2031-04-01 12:00+00'
 where id = '9f032800-0000-4000-8000-000000000218';
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'deadline' and job.job_number = 'ACT-STARTED'),
    'undo')->'item'->'result'->>'undo_note'),
  'entrega_cambiada_despues', 'undo notices the delivery was changed by hand');
select is((select deadline from public.mechanic_jobs
            where id = '9f032800-0000-4000-8000-000000000218'),
  '2031-04-01 12:00+00'::timestamptz, 'and leaves it alone');
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'task' and action.job_id is null),
    'dismiss')->'item'->>'state'),
  'skipped', 'a person dismisses a proposal');

-- 9. The extra's lines. On an open quotation the mechanic saves them and the
--    task is done; a done task is not undone.
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'task' and job.job_number = 'ACT-WAITING'),
    'lines_added')->'item'->'task'->>'status'),
  'completed', 'confirming the lines completes the task');
select is((select quotation_status from public.mechanic_jobs
            where id = '9f032800-0000-4000-8000-000000000215'),
  'pending', 'and an open quotation stays open');
select throws_ok($$select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'task' and job.job_number = 'ACT-WAITING'),
    'undo')$$,
  'P0001', 'La tarea ya está completada: no hay nada que deshacer.',
  'a completed task has nothing to undo');
--    On a quotation the customer approved with the button, the lines are
--    closed: it is reopened with the reason, and approved again once saved.
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'task' and job.job_number = 'ACT-BUTTON'),
    'reopen_for_lines')->'item'->'job'->>'quotation_status'),
  'pending', 'an approved quotation is reopened to take the extra');
-- The mechanic saves the extra's line.
insert into public.mechanic_job_items(tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('9f032800-0000-4000-8000-000000000001', '9f032800-0000-4000-8000-000000000219',
  'Pastillas de freno', 'service', 1, 15000, 15000, 'none');
select is((select public.chat_review_action_command_v1(
    '9f032800-0000-4000-8000-000000000001',
    (select action.id from public.chat_review_actions action
      join public.mechanic_jobs job on job.id = action.job_id
      where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
        and action.kind = 'task' and job.job_number = 'ACT-BUTTON'),
    'lines_added')->'item'->'job'->>'quotation_status'),
  'approved', 'and is approved again once the mechanic saved the lines');
select is((select string_agg(channel || ':' || scope, ',' order by created_at)
             from public.mechanic_job_approvals
            where job_id = '9f032800-0000-4000-8000-000000000219'
              and undone_at is null),
  'whatsapp_button:quote,whatsapp_text:change',
  'the extra the customer accepted in writing is an approved change, and nothing reads «En el ERP»');
select is((select array_agg(coalesce(from_quotation_status, '-') || '>' || to_quotation_status
                            || ':' || left(reason, 20) order by occurred_at)::text
             from public.mechanic_job_mode_events
            where job_id = '9f032800-0000-4000-8000-000000000219'
              and event_type = 'quotation_status_changed'),
  '{"pending>approved:Aprobado con el botó","approved>pending:Adicional acordado p","pending>approved:Adicional aceptado p"}',
  'both steps are in the quotation''s history with the customer''s words');

-- 10. The mode switch.
select throws_ok($$select public.chat_review_set_mode_v1(
    '9f032800-0000-4000-8000-000000000001', 'turbo')$$,
  '22023', null, 'an unknown mode is refused');
select is((select public.chat_review_set_mode_v1(
    '9f032800-0000-4000-8000-000000000001', 'shadow')->>'mode'),
  'shadow', 'an admin switches the shop to proposing only');

-- 11. A later review does not repeat what was already decided, and in
--     shadow nothing is applied or announced.
select set_config('request.jwt.claims', '{}', true);
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
values ('9f032800-0000-4000-8000-000000000405', '9f032800-0000-4000-8000-000000000312',
  null, '9f032800-0000-4000-8000-000000000001', 'gracias', 'text', 'inbound', now());
select is(public.dispatch_chat_reviews(
    array['9f032800-0000-4000-8000-000000000312']::uuid[], true), 1,
  'a new message from the customer brings the conversation back');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where tenant_id = '9f032800-0000-4000-8000-000000000001' and state = 'dispatched';
select is(public.finish_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032800-0000-4000-8000-000000000001' and state = 'running'),
  jsonb_build_object('resumen', 'Agradece.',
    'acciones', jsonb_build_array(
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'ACT-WAITING',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000402'),
        'cita', 'aprobado entonces', 'seguridad', 'alta', 'motivo', 'Aprueba.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'aprobacion_presupuesto', 'trabajo', 'ACT-BUTTON',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000405'),
        'cita', 'gracias', 'seguridad', 'alta', 'motivo', 'Ya consta y nadie espera.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', '', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb),
      jsonb_build_object('tipo', 'tarea', 'trabajo', 'ACT-WAITING',
        'mensajes_evidencia', jsonb_build_array('9f032800-0000-4000-8000-000000000405'),
        'cita', 'gracias', 'seguridad', 'alta', 'motivo', 'Algo nuevo.',
        'plazo', '', 'plazo_acordado', '',
        'tarea_titulo', 'Responder el agradecimiento', 'tarea_detalle', '',
        'tarea_vence', '', 'lineas', '[]'::jsonb)
    )),
  '{}'::jsonb, 'claude-opus-5-5', 0.01),
  '{"ok": true, "saved": 2, "state": "done", "applied": 0, "dropped": 0, "already_done": 1}'::jsonb,
  'the yes someone undid is not proposed again; in shadow the rest is only proposed, and what is done is discarded');
select is((select status from public.mechanic_jobs
            where id = '9f032800-0000-4000-8000-000000000215'),
  'ESPERANDO_APROBACION', 'so the job stays as the person left it');
select is((select count(*)::int from public.erp_notifications
            where tenant_id = '9f032800-0000-4000-8000-000000000001' and type = 'chat_review_actions'),
  0, 'and a shadow review rings no bell');
--     A yes for a job that already went through the start status is not
--     even left for a person, in shadow either.
select is((select action.state || ':' || (action.result->>'skip_reason')
             from public.chat_review_actions action
            where action.tenant_id = '9f032800-0000-4000-8000-000000000001'
              and action.kind = 'quote_approval'
              and action.job_id = '9f032800-0000-4000-8000-000000000219'
              and action.evidence_message_ids
                    = array['9f032800-0000-4000-8000-000000000405']::uuid[]),
  'skipped:already_started', 'a yes for a job that already started is discarded on arrival');

-- 12. Claude stopped for something a person fixes: one notice a day.
select set_config('request.jwt.claims', '{}', true);
insert into public.messages(id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at)
values ('9f032800-0000-4000-8000-000000000406', '9f032800-0000-4000-8000-000000000312',
  null, '9f032800-0000-4000-8000-000000000001', '¿hola?', 'text', 'inbound', now());
select public.dispatch_chat_reviews(
  array['9f032800-0000-4000-8000-000000000312']::uuid[], true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.chat_reviews set state = 'running', token_hash = null
 where tenant_id = '9f032800-0000-4000-8000-000000000001' and state = 'dispatched';
select public.finish_chat_review(
  (select id from public.chat_reviews
    where tenant_id = '9f032800-0000-4000-8000-000000000001' and state = 'running'),
  '{}'::jsonb, '{}'::jsonb, 'claude-opus-5-5', null, 'sin_saldo');
select public.chat_review_notify_failure_internal('9f032800-0000-4000-8000-000000000001', 'sin_saldo');
select is((select count(*)::int || ':' || max(severity) from public.erp_notifications
            where tenant_id = '9f032800-0000-4000-8000-000000000001' and type = 'claude_stopped'),
  '1:warning', 'running out of balance is announced once a day, not per attempt, as Claude stopped in the whole ERP');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"9f032800-0000-4000-8000-000000000091"}', true);
select is((select public.chat_review_overview_v1('9f032800-0000-4000-8000-000000000001')->'failure'->>'code'),
  'sin_saldo', 'and the overview says why Claude is not reviewing');

select * from finish();
rollback;
