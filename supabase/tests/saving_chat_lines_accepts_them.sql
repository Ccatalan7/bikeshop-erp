begin;
select no_plan();

-- Guardar las líneas que Claude leyó en el chat acepta su propuesta, sin otra
-- tarea (20261216170000). Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7e0000-0000-4000-8000-000000000001', 'Taller Líneas', 'lineas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5e7e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-lineas@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '5e7e0000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7e0000-0000-4000-8000-000000000091', '5e7e0000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('5e7e0000-0000-4000-8000-000000000101', '5e7e0000-0000-4000-8000-000000000001', 'Persona Uno', '+56 9 1000 0001', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('5e7e0000-0000-4000-8000-000000000301', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000101', 'Marca', 'Modelo');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, client_request, created_by)
select '5e7e0000-0000-4000-8000-000000000201', '5e7e0000-0000-4000-8000-000000000001', 'PG-L-1',
       '5e7e0000-0000-4000-8000-000000000101', '5e7e0000-0000-4000-8000-000000000301', 'service', 'EN_CURSO',
       (select id from public.job_statuses where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and upper(code) = 'EN_CURSO' limit 1),
       'NORMAL', 'Frenos', '5e7e0000-0000-4000-8000-000000000091';
set local session_replication_role = replica;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type) values
  ('5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'Chat', 'active', '5e7e0000-0000-4000-8000-000000000091', 'customer');
insert into public.chat_reviews (id, tenant_id, conversation_id, state, to_sequence, finished_at) values
  ('5e7e0000-0000-4000-8000-000000000601', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000401', 'done', 1, now());
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason, evidence_message_ids, payload) values
  ('5e7e0000-0000-4000-8000-000000000701', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000601',
   '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000201', 'task', 'media', 'por 9 mil', 'Falta en las líneas',
   array[gen_random_uuid()], '{"tarea_titulo": "Agregar el caliper", "tarea_tipo": "adicional", "lineas": [{"nombre": "Caliper", "cantidad": 1, "precio": 9000}]}'),
  ('5e7e0000-0000-4000-8000-000000000702', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000601',
   '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000201', 'task', 'media', 'le aviso', 'Sin líneas',
   array[gen_random_uuid()], '{"tarea_titulo": "Avisar", "tarea_tipo": "otra"}'),
  ('5e7e0000-0000-4000-8000-000000000703', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000601',
   '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000201', 'task', 'media', 'y un cable', 'Falta en las líneas',
   array[gen_random_uuid()], '{"tarea_titulo": "Agregar el cable", "tarea_tipo": "adicional", "lineas": [{"nombre": "Cable", "cantidad": 1, "precio": 3000}]}');
set local session_replication_role = origin;

select set_config('request.jwt.claims', '{"sub": "5e7e0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7e0000-0000-4000-8000-000000000091', true);

select lives_ok($$select public.chat_review_action_command_v1('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000703', 'reopen_for_lines')$$,
  'abrir para agregar no exige haberla aceptado');
select is((select state from public.chat_review_actions where id = '5e7e0000-0000-4000-8000-000000000703'), 'proposed',
  'y si nadie guarda, sigue propuesta');

select lives_ok($$select public.chat_review_action_command_v1('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000701', 'lines_added')$$,
  'guardar las líneas de una propuesta');
select is((select state || ' ' || (applied_by = '5e7e0000-0000-4000-8000-000000000091') || ' ' || applied_auto || ' '
                  || (result->>'lines_added_at' is not null) || ' ' || coalesce(result->>'task_id', 'sin tarea')
             from public.chat_review_actions where id = '5e7e0000-0000-4000-8000-000000000701'),
  'applied true false true sin tarea', 'la acepta quien guardó, sin crear una tarea ya hecha');
select is((select count(*)::integer from public.smart_tasks where tenant_id = '5e7e0000-0000-4000-8000-000000000001'), 0, 'ninguna tarea de más');
select lives_ok($$select public.chat_review_action_command_v1('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000701', 'lines_added')$$,
  'repetirlo no hace nada');
select throws_ok($$select public.chat_review_action_command_v1('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000702', 'lines_added')$$,
  '22023', 'chat_review_action_has_no_lines', 'una propuesta sin líneas, no');
select public.chat_review_action_command_v1('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000703', 'dismiss');
select throws_ok($$select public.chat_review_action_command_v1('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000703', 'lines_added')$$,
  '22023', 'chat_review_action_has_no_lines', 'ni una descartada');

select * from finish();
rollback;
