begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Lo pendiente se vuelve a mirar cuando algo se mueve (20261217020000): qué está
-- pendiente, cuándo hay algo nuevo que preguntar, qué hechos recibe Claude, y qué
-- se cierra: sólo lo que dejó Claude, con un dato posterior que lo pruebe, nunca un
-- reclamo ni lo que una persona volvió a abrir. Todo es sintético y se deshace.
update public.whatsapp_outbox_runtime set enabled = false;
delete from public.company_settings where key in ('chat_review_mode', 'agent_open_checks_mode');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e400000-0000-4000-8000-000000000001', 'Pendientes A', 'pendientes-a@example.invalid', 'America/Santiago', true),
  ('5e400000-0000-4000-8000-000000000002', 'Pendientes B', 'pendientes-b@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id, 'authenticated', 'authenticated', email, '', now(), '{}', '{}', now(), now()
  from (values ('5e400000-0000-4000-8000-000000000091'::uuid, 'equipo-pendientes@example.invalid'),
               ('5e400000-0000-4000-8000-000000000092'::uuid, 'otro-taller@example.invalid')) u(id, email);
delete from public.user_profiles where user_id in ('5e400000-0000-4000-8000-000000000091', '5e400000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e400000-0000-4000-8000-000000000091', '5e400000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e400000-0000-4000-8000-000000000092', '5e400000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('5e400000-0000-4000-8000-000000000001', 'chat_review_mode', 'shadow'),
  ('5e400000-0000-4000-8000-000000000002', 'chat_review_mode', 'shadow');
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('5e400000-0000-4000-8000-000000000131', '5e400000-0000-4000-8000-000000000001', 'pendientes-test', 'Sintético', true);

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('5e400000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '5e400000-0000-4000-8000-000000000001'::uuid $$;

-- ---------------------------------------------------------------------------
-- Permisos
-- ---------------------------------------------------------------------------

select is((select count(*)::integer
     from unnest(array['agent_open_checks', 'agent_open_verdicts']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['select', 'insert', 'update', 'delete']) a
    where has_table_privilege(r, 'public.' || t, a)), 0, 'nadie lee ni escribe las tablas directo');
select is((select string_agg(p.proname || ':' || r, ', ')
     from pg_proc p cross join unnest(array['anon', 'authenticated']) r
    where p.pronamespace = 'public'::regnamespace and p.proname like '%agent_open%'
      and has_function_privilege(r, p.oid, 'execute')), 'agent_open_reopen_v1:authenticated',
  'la app sólo puede volver a abrir');
select is((select string_agg(p.proname, ', ' order by p.proname)
     from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname like '%agent_open%'
      and has_function_privilege('service_role', p.oid, 'execute')), 'finish_agent_open_check, redeem_agent_open_check',
  'la función sólo canjea y entrega');

-- ---------------------------------------------------------------------------
-- Los datos: cinco clientes, un chat cada uno
-- ---------------------------------------------------------------------------

insert into public.customers (id, tenant_id, name, phone)
select pg_temp.id(1, n), pg_temp.a(), 'Cliente ' || n, '+56 9 1111 000' || n from generate_series(1, 6) n;
set local session_replication_role = replica;
insert into public.bikes (id, tenant_id, customer_id, brand, model, created_at, updated_at)
select pg_temp.id(6, n), pg_temp.a(), pg_temp.id(1, n), 'Marca' || n, 'Modelo' || n, now() - interval '30 days', now() - interval '30 days'
  from generate_series(1, 6) n;
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status,
  quotation_status, created_by, created_at, updated_at, status_updated_at)
select pg_temp.id(2, n), pg_temp.a(), pg_temp.id(1, n), pg_temp.id(6, n), 'PG-X' || n, 'quotation', 'quotation', 'bike', 'EN_CURSO', 'pending',
       '5e400000-0000-4000-8000-000000000091', now() - interval '9 days', now() - interval '9 days', now() - interval '9 days'
  from generate_series(1, 6) n;
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, counterparty_type, created_by)
select pg_temp.id(3, n), pg_temp.a(), 'support', 'whatsapp', 'Chat ' || n, 'job', pg_temp.id(2, n), 'active', 'customer', '5e400000-0000-4000-8000-000000000091'
  from generate_series(1, 6) n;
insert into public.whatsapp_conversation_bindings (id, tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name, last_inbound_at)
select pg_temp.id(4, n), pg_temp.a(), pg_temp.id(3, n), '5e400000-0000-4000-8000-000000000131', pg_temp.id(1, n), '5691111000' || n, '+5691111000' || n, 'Cliente ' || n, now() - interval '3 hours'
  from generate_series(1, 6) n;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
select pg_temp.id(5, n), pg_temp.id(3, n), null, pg_temp.a(), 'hola, ¿cómo va?', 'text', 'inbound', now() - interval '3 hours'
  from generate_series(1, 6) n;
insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at, finished_at)
select pg_temp.id(7, n), pg_temp.a(), pg_temp.id(3, n), 'shadow', 'done', 0,
       (select message.message_sequence from public.messages message where message.id = pg_temp.id(5, n)),
       now() - interval '2 hours', now() - interval '2 hours', now() - interval '119 minutes'
  from generate_series(1, 6) n;
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason, evidence_message_ids, payload, state, created_at, applied_at)
select pg_temp.id(8, n), pg_temp.a(), pg_temp.id(7, n), pg_temp.id(3, n), pg_temp.id(2, n), 'task', 'alta', cita, 'motivo', array[pg_temp.id(5, n)],
       jsonb_build_object('tarea_titulo', titulo, 'tarea_tipo', 'otra'), estado, now() - interval '2 hours', case when estado = 'applied' then now() - interval '2 hours' end
  from (values
    (1, 'Corregir el modelo de la bici', 'es una Modelo Nuevo', 'applied'),
    (2, 'Pasar el trabajo a Retiro sin servicio', 'mejor la retiro', 'proposed'),
    (3, 'Contactar por el reclamo de la cadena', 'se tranca igual', 'applied'),
    (4, 'Subir el precio del servicio', 'ok', 'proposed'),
    (5, 'Avisar si llega la pieza', 'dale', 'proposed'),
    (6, 'Cosa de hace un mes', 'ok', 'proposed')) v(n, titulo, cita, estado);
update public.chat_review_actions set created_at = now() - interval '22 days' where id = pg_temp.id(8, 6);
insert into public.smart_tasks (id, tenant_id, title, description, status, task_kind, visibility, created_by, linked_job_id, created_at, updated_at)
values (pg_temp.id(9, 1), pg_temp.a(), 'Corregir el modelo de la bici', 'La dejó Claude al leer el chat.', 'pending', 'task', 'team', '5e400000-0000-4000-8000-000000000091', pg_temp.id(2, 1), now() - interval '2 hours', now() - interval '2 hours'),
       (pg_temp.id(9, 3), pg_temp.a(), 'Contactar por el reclamo de la cadena', null, 'pending', 'task', 'team', null, pg_temp.id(2, 3), now() - interval '2 hours', now() - interval '2 hours'),
       (pg_temp.id(9, 10), pg_temp.a(), 'Conseguir cámaras 20 para BMX', null, 'pending', 'task', 'team', '5e400000-0000-4000-8000-000000000091', null, now() - interval '20 days', now() - interval '20 days'),
       (pg_temp.id(9, 11), pg_temp.a(), 'Cosa privada', null, 'pending', 'task', 'private', '5e400000-0000-4000-8000-000000000091', null, now() - interval '1 day', now() - interval '1 day'),
       (pg_temp.id(9, 12), pg_temp.a(), 'Una nota', null, 'pending', 'note', 'team', '5e400000-0000-4000-8000-000000000091', null, now() - interval '1 day', now() - interval '1 day'),
       (pg_temp.id(9, 13), pg_temp.a(), 'Ya terminada', null, 'completed', 'task', 'team', null, null, now() - interval '1 day', now() - interval '1 day'),
       (pg_temp.id(9, 14), pg_temp.a(), 'Pedir la firma del cliente 4', null, 'pending', 'task', 'team', '5e400000-0000-4000-8000-000000000091', pg_temp.id(2, 4), now() - interval '2 hours', now() - interval '2 hours'),
       (pg_temp.id(9, 15), '5e400000-0000-4000-8000-000000000002', 'De otro taller', null, 'pending', 'task', 'team', null, null, now() - interval '1 day', now() - interval '1 day');
update public.chat_review_actions action set result = jsonb_build_object('task_id', pg_temp.id(9, 1)) where action.id = pg_temp.id(8, 1);
update public.chat_review_actions action set result = jsonb_build_object('task_id', pg_temp.id(9, 3)) where action.id = pg_temp.id(8, 3);
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- Qué está pendiente
-- ---------------------------------------------------------------------------

select results_eq(
  $$ select item.item_kind, item.title, item.subject = 'customer:' || item.customer_id, item.by_claude
       from public.agent_open_items_internal(pg_temp.a()) item order by item.title $$,
  $$ values ('action', 'Avisar si llega la pieza', true, true),
            ('task', 'Conseguir cámaras 20 para BMX', null, false),
            ('task', 'Contactar por el reclamo de la cadena', true, true),
            ('task', 'Corregir el modelo de la bici', true, true),
            ('action', 'Pasar el trabajo a Retiro sin servicio', true, true),
            ('task', 'Pedir la firma del cliente 4', true, false),
            ('action', 'Subir el precio del servicio', true, true) $$,
  'lo propuesto y las tareas abiertas del equipo, una vez cada una: ni privadas, ni notas, ni terminadas, ni vencidas, ni de otro taller');
select is((select item.left_at from public.agent_open_items_internal(pg_temp.a()) item where item.item_id = pg_temp.id(9, 1)),
  (select review.started_at from public.chat_reviews review where review.id = pg_temp.id(7, 1)),
  'una tarea de Claude cuenta desde lo que había leído');

-- ---------------------------------------------------------------------------
-- Cuándo hay algo que preguntar
-- ---------------------------------------------------------------------------

create function pg_temp.due() returns text[] language sql as $$
  select coalesce(array_agg(split_part(due.subject, '-', 5) order by due.subject), '{}') from public.agent_open_due_internal(pg_temp.a(), null, false) due
$$;
select is(pg_temp.due(), '{}', 'nada se movió desde que se dejó: no se pregunta nada');

set local session_replication_role = replica;
update public.bikes set model = 'Modelo Nuevo', updated_at = now() - interval '100 minutes' where id = pg_temp.id(6, 1);
set local session_replication_role = origin;
select is(pg_temp.due(), array['000000000001'], 'se corrigió la ficha de la bici: se vuelve a mirar');

set local session_replication_role = replica;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, external_status, metadata, created_at) values
  (pg_temp.id(5, 22), pg_temp.id(3, 2), '5e400000-0000-4000-8000-000000000091', pg_temp.a(), 'la dejamos lista para que la retires', 'text', 'outbound', 'delivered', '{"source": "flutter_erp"}', now() - interval '90 minutes'),
  (pg_temp.id(5, 24), pg_temp.id(3, 4), '5e400000-0000-4000-8000-000000000091', pg_temp.a(), 'quedó en $7.000', 'text', 'outbound', 'failed', '{"source": "flutter_erp"}', now() - interval '1 minute');
set local session_replication_role = origin;
select is(pg_temp.due(), array['000000000001', '000000000002'], 'un mensaje del taller también cuenta; uno de recién espera a que haya calma');

insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'agent_open_checks_mode', 'off');
select is(pg_temp.due(), '{}', 'apagado no pregunta');
update public.company_settings set value = 'cualquier cosa' where tenant_id = pg_temp.a() and key = 'agent_open_checks_mode';
select is(public.agent_open_checks_mode_internal(pg_temp.a()), 'shadow', 'un valor raro es sombra');

-- ---------------------------------------------------------------------------
-- Los hechos
-- ---------------------------------------------------------------------------

select is((select public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 1)) #>> '{bicicletas,0,bici}'), 'Marca1 Modelo Nuevo', 've cómo está la ficha ahora');
select is((select jsonb_array_length(public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 4))->'pendientes')), 2, 'los pendientes de un cliente van juntos');
select is((select public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 4)) #>> '{mensajes,1,no_llego}'), 'true', 'un mensaje que falló se lee como que no llegó');
select ok((select not (public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 4)) #> '{mensajes,0}') ? 'no_llego'), 'el que llegó no lo dice');
select is(public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 6)), null, 'sin pendientes no hay nada que mirar');

insert into public.suppliers (id, tenant_id, name) values (pg_temp.id(11, 1), pg_temp.a(), 'Proveedor de prueba');
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, date, status, items, created_at) values
  (pg_temp.id(12, 1), pg_temp.a(), 'X-1', pg_temp.id(11, 1), now() - interval '5 days', 'received',
   '[{"product_name": "CAMARA 20 X 1.50/2.20", "quantity": 3}, {"product_name": "CAMARA 26 X 1.50/2.20", "quantity": 9}, {"product_name": "Cadena 8v", "quantity": 2}]', now() - interval '5 days');
-- Sus líneas, como las deja el ERP (20261218186000 las mira por línea).
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, line_kind, line_nature, classification_status,
  description, product_name_snapshot, quantity, created_at, updated_at)
select pg_temp.a(), pg_temp.id(12, 1), n, 'item', 'inventory', 'classified', name, name, qty, now() - interval '5 days', now() - interval '5 days'
  from (values (1, 'CAMARA 20 X 1.50/2.20', 3), (2, 'CAMARA 26 X 1.50/2.20', 9), (3, 'Cadena 8v', 2)) v(n, name, qty);
set local session_replication_role = origin;
select results_eq($$ select product, quantity from public.agent_open_purchases_internal(pg_temp.a(), 'Conseguir cámaras 20 para BMX', now() - interval '20 days') $$,
  $$ values ('CAMARA 20 X 1.50/2.20', 3::numeric) $$, 'el 20 es la medida de la cámara, no el del «2.20»');
select is((select count(*)::integer from public.agent_open_purchases_internal(pg_temp.a(), 'Conseguir cámaras 20 para BMX', now() - interval '1 day')), 0, 'lo comprado antes no prueba nada');
select is((select count(*)::integer from public.agent_open_purchases_internal('5e400000-0000-4000-8000-000000000002', 'Conseguir cámaras 20 para BMX', now() - interval '20 days')), 0, 'ni lo de otro taller');
select is(public.agent_open_words_internal('COMPRAR ALLEN 4MM USO TALLER'), array['4mm', 'allen'], 'quedan las palabras que nombran algo');

-- ---------------------------------------------------------------------------
-- El boleto y la respuesta
-- ---------------------------------------------------------------------------

insert into public.chat_review_runtime (singleton, enabled, endpoint) values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true;
select is(public.dispatch_agent_open_checks(pg_temp.a(), array['customer:' || pg_temp.id(1, 1)], true), 1, 'se pide una');
select is(public.dispatch_agent_open_checks(pg_temp.a(), array['customer:' || pg_temp.id(1, 1)], true), 0, 'y no otra mientras está en curso');

create function pg_temp.ticket(p_subject text, p_mode text) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  delete from public.agent_open_checks where subject = p_subject and state in ('dispatched', 'running');
  insert into public.agent_open_checks (tenant_id, subject, mode, token_hash, lease_until, moved_at)
  values (pg_temp.a(), p_subject, p_mode, encode(extensions.digest('llave', 'sha256'), 'hex'), clock_timestamp() + interval '2 minutes',
          coalesce(public.agent_open_moved_internal(pg_temp.a(), p_subject), now()))
  returning id into v_id;
  -- Como el despacho: anota qué pendientes viajan (20261218185000).
  insert into public.agent_open_check_items (check_id, tenant_id, item_kind, item_id)
  select v_id, pg_temp.a(), item.item_kind, item.item_id
    from public.agent_open_items_internal(pg_temp.a()) item where item.subject = p_subject;
  return v_id;
end $$;
create function pg_temp.answer(p_check uuid, p_items jsonb) returns jsonb language plpgsql as $$
declare v_out jsonb;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  perform public.redeem_agent_open_check(p_check, 'llave');
  v_out := public.finish_agent_open_check(p_check, jsonb_build_object('pendientes', p_items), '{"input_tokens": 10, "output_tokens": 5}', 'claude-haiku-5-5', 0.0005, null);
  perform set_config('request.jwt.claims', '{}', true);
  return v_out;
end $$;
create function pg_temp.stamp(p_at timestamptz) returns text language sql as $$ select to_char(p_at at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') $$;

create temporary table boletos (n integer primary key, id uuid) on commit drop;
insert into boletos select 1, pg_temp.ticket('customer:' || pg_temp.id(1, 1), 'shadow');
select throws_ok($$ select public.redeem_agent_open_check((select id from boletos where n = 1), 'llave') $$, '42501', null, 'sólo el servidor canjea');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.redeem_agent_open_check((select id from boletos where n = 1), 'otra'), null, 'con otra llave no abre');
select is((select public.redeem_agent_open_check((select id from boletos where n = 1), 'llave') #>> '{hechos,pendientes,0,titulo}'), 'Corregir el modelo de la bici', 'con la suya entrega los hechos');
select is(public.redeem_agent_open_check((select id from boletos where n = 1), 'llave'), null, 'y sirve una sola vez');
select is((select public.finish_agent_open_check((select id from boletos where n = 1), jsonb_build_object('pendientes', jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(9, 1), 'estado', 'hecho', 'prueba', 'La ficha dice Marca1 Modelo Nuevo', 'cuando', pg_temp.stamp(now() - interval '100 minutes'), 'falta', ''))),
     '{}', 'claude-haiku-5-5', 0.0005, null)), '{"ok": true, "seen": 1, "state": "done", "closed": 0}'::jsonb, 'en sombra se anota y no se cierra');
select set_config('request.jwt.claims', '{}', true);
select is((select status from public.smart_tasks where id = pg_temp.id(9, 1)), 'pending', 'la tarea sigue ahí');
select is((select verdict || ':' || proof from public.agent_open_verdicts where item_id = pg_temp.id(9, 1)), 'done:La ficha dice Marca1 Modelo Nuevo', 'con lo que habría hecho y su prueba');
select is(pg_temp.due(), array['000000000002', '000000000010'], 'lo ya mirado no se vuelve a preguntar; la tarea suelta sí, porque se compró algo que le calza');

select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 1), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(9, 1), 'estado', 'hecho', 'prueba', 'La ficha dice Marca1 Modelo Nuevo', 'cuando', pg_temp.stamp(now() - interval '100 minutes'), 'falta', '')))->>'closed', '1', 'prendido la cierra');
select is((select status from public.smart_tasks where id = pg_temp.id(9, 1)), 'completed', 'la tarea queda hecha');
select is((select result->>'closed_reason' || '/' || (result->>'closed_proof') from public.chat_review_actions where id = pg_temp.id(8, 1)), 'seen_done/La ficha dice Marca1 Modelo Nuevo', 'y la propuesta de donde salió sabe por qué');

-- Lo que no alcanza a ser prueba.
select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 2), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(8, 2), 'estado', 'hecho', 'prueba', '', 'cuando', pg_temp.stamp(now() - interval '90 minutes'), 'falta', '')))->>'closed', '0', 'sin un dato no se cierra');
select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 2), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(8, 2), 'estado', 'hecho', 'prueba', 'Estaba antes', 'cuando', pg_temp.stamp(now() - interval '5 hours'), 'falta', '')))->>'closed', '0', 'con un dato de antes de dejarlo, tampoco');
select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 2), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(8, 2), 'estado', 'sigue', 'prueba', '', 'cuando', '', 'falta', 'pasarlo en la tabla')))->>'closed', '0', 'y lo que sigue, sigue');
select is((select array_agg(verdict order by created_at) from public.agent_open_verdicts where item_id = pg_temp.id(8, 2)), array['open', 'open', 'open'], 'las tres quedan como pendiente');
select is((select missing from public.agent_open_verdicts where item_id = pg_temp.id(8, 2) order by created_at desc limit 1), 'pasarlo en la tabla', 'con lo que falta');
select is((select public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 2)) #>> '{pendientes,0,visto_antes,falta}'), 'pasarlo en la tabla', 'y la próxima vez lo sabe');
select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 2), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(8, 2), 'estado', 'no_corresponde', 'prueba', 'El cliente la deja igual', 'cuando', '', 'falta', '')))->>'closed', '1', 'lo que ya no corresponde también se va');
select is((select state || ':' || (result->>'skip_reason') from public.chat_review_actions where id = pg_temp.id(8, 2)), 'skipped:seen_gone', 'como una propuesta que no hacía falta');

select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 3), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(9, 3), 'estado', 'hecho', 'prueba', 'Se le respondió', 'cuando', pg_temp.stamp(now() - interval '1 hour'), 'falta', '')))->>'closed', '0', 'un reclamo lo cierra una persona');
select is((select status from public.smart_tasks where id = pg_temp.id(9, 3)), 'pending', 'y sigue en la lista');

select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 4), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(9, 14), 'estado', 'hecho', 'prueba', 'Firmó', 'cuando', pg_temp.stamp(now() - interval '1 hour'), 'falta', ''),
     jsonb_build_object('id', pg_temp.id(9, 15), 'estado', 'hecho', 'prueba', 'De otro taller', 'cuando', pg_temp.stamp(now() - interval '1 hour'), 'falta', ''),
     jsonb_build_object('id', pg_temp.id(9, 1), 'estado', 'hecho', 'prueba', 'De otro cliente', 'cuando', pg_temp.stamp(now() - interval '1 hour'), 'falta', '')))->>'seen', '1', 'sólo cuenta lo que se le preguntó');
-- Desde el 2026-12-18 (20261218180000) también se cierra lo que anotó una persona, con
-- su prueba, y se reabre igual que lo demás.
select is((select status from public.smart_tasks where id = pg_temp.id(9, 14)), 'completed', 'lo que anotó una persona también se cierra');
select is((select verdict || ':' || (applied_at is not null)::text from public.agent_open_verdicts where item_id = pg_temp.id(9, 14)), 'done:true', 'con lo que se vio');

-- ---------------------------------------------------------------------------
-- Volver a abrir
-- ---------------------------------------------------------------------------

create function pg_temp.as_staff(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user::text, true) $$;
create temporary table vistos on commit drop as
  select item_id, id from public.agent_open_verdicts where applied_at is not null;
grant select on vistos to authenticated;
select pg_temp.as_staff('5e400000-0000-4000-8000-000000000092');
select throws_ok($$ select public.agent_open_reopen_v1((select id from vistos where item_id = pg_temp.id(9, 1))) $$, 'P0002', null, 'de otro taller no se toca');
select pg_temp.as_staff('5e400000-0000-4000-8000-000000000091');
select lives_ok($$ select public.agent_open_reopen_v1((select id from vistos where item_id = pg_temp.id(9, 1))) $$, 'una persona dice que no estaba hecho');
select is((select status from public.smart_tasks where id = pg_temp.id(9, 1)), 'pending', 'la tarea vuelve');
select ok((select not (result ? 'closed_reason') from public.chat_review_actions where id = pg_temp.id(8, 1)), 'y su propuesta también');
select lives_ok($$ select public.agent_open_reopen_v1((select id from vistos where item_id = pg_temp.id(8, 2))) $$, 'lo mismo con una propuesta');
select is((select state from public.chat_review_actions where id = pg_temp.id(8, 2)), 'proposed', 'que vuelve a estar propuesta');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select is(pg_temp.answer(pg_temp.ticket('customer:' || pg_temp.id(1, 1), 'on'), jsonb_build_array(
     jsonb_build_object('id', pg_temp.id(9, 1), 'estado', 'hecho', 'prueba', 'La ficha dice Marca1 Modelo Nuevo', 'cuando', pg_temp.stamp(now() - interval '100 minutes'), 'falta', '')))->>'closed', '0', 'lo que alguien volvió a abrir no se cierra más solo');
select is((select public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 1)) #>> '{pendientes,0,visto_antes,reabierto}'),
  'Se había dado por hecho y una persona lo volvió a abrir', 'y Claude lo sabe');

-- ---------------------------------------------------------------------------
-- El gasto y las fallas
-- ---------------------------------------------------------------------------

select is((select spend.chats from private.ai_claude_spend(pg_temp.a(), now() - interval '1 day') spend),
  (select sum(round(cost_usd * 1000000))::bigint from public.agent_open_checks where tenant_id = pg_temp.a()), 'lo que cuesta mirar cuenta en el mismo medidor');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
insert into boletos select 2, pg_temp.ticket('customer:' || pg_temp.id(1, 5), 'on');
select isnt(public.redeem_agent_open_check((select id from boletos where n = 2), 'llave'), null, 'un boleto más');
select is(public.finish_agent_open_check((select id from boletos where n = 2), '{}', '{}', 'claude-haiku-5-5', null, 'limite')->>'state', 'failed', 'una falla queda como falla');
select is(public.finish_agent_open_check((select id from boletos where n = 2), '{}', '{}', 'claude-haiku-5-5', null, null)->>'error', 'not_running', 'y no se responde dos veces');

select * from finish();
rollback;
