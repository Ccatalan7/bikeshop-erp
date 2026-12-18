begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Cada pendiente sabe qué lo mueve (20261218185000). Se vuelve a mirar sólo el
-- pendiente cuyos hechos cambiaron, la revisión anota cuáles viajaron y una
-- respuesta sobre otro no cuenta. Todo es sintético y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c1070000-0000-4000-8000-000000000001', 'Huella A', 'huella-a@example.invalid', 'America/Santiago', true),
  ('c1070000-0000-4000-8000-000000000002', 'Huella B', 'huella-b@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c1070000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-huella@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'c1070000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c1070000-0000-4000-8000-000000000091', 'c1070000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('c1070000-0000-4000-8000-000000000001', 'chat_review_mode', 'shadow'),
  ('c1070000-0000-4000-8000-000000000001', 'agent_open_checks_mode', 'on');
insert into public.chat_review_runtime (singleton, enabled, endpoint)
values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true;

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('c1070000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select 'c1070000-0000-4000-8000-000000000001'::uuid $$;

-- Nada de esto queda al alcance de la app ni de la función.
select is((select count(*)::integer
     from (values
       ('public.agent_open_watch_internal(text, jsonb, text, boolean)'),
       ('public.agent_open_evidence_internal(uuid, text)'),
       ('public.agent_open_evidence_hash_internal(uuid, text)'),
       ('public.agent_open_items_due_internal(uuid, text[], boolean)'),
       ('public.agent_open_facts_items_internal(uuid, text, uuid[])')) as f(signature)
    cross join (values ('anon'), ('authenticated'), ('service_role')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0,
  'ninguna pieza nueva se llama desde afuera');
select is((select count(*)::integer
     from unnest(array['anon', 'authenticated']) r
    cross join unnest(array['select', 'insert', 'update', 'delete']) a
    where has_table_privilege(r, 'public.agent_open_check_items', a)), 0, 'ni la tabla');

-- ---------------------------------------------------------------------------
-- 1. Qué mueve a cada uno
-- ---------------------------------------------------------------------------

select is(public.agent_open_watch_internal(title, payload, null, loose), expected, title)
  from (values
    -- «Responder» escucha una respuesta escrita en el chat, no cualquier envío (R-128).
    ('Responder si la rueda sirve', null::jsonb, false, array['message_in', 'message_reply']),
    ('Mandar el presupuesto de la mantención', null, false, array['job_line', 'message_in', 'quote_decided', 'quote_sent']),
    ('Agregar el caliper al trabajo', '{"tarea_titulo": "Agregar el caliper al trabajo", "tarea_tipo": "adicional"}'::jsonb, false,
     array['delivery', 'job_line', 'job_status', 'quote_decided', 'quote_sent']),
    ('Conseguir cámara 29 x 2.10', null, true, array['purchase']),
    ('Corregir el modelo de la bici', null, false, array['bike_sheet']),
    ('Contactar por el reclamo de la cadena', null, false, '{}'::text[]),
    ('Preguntar si quiere revisar la dirección', null, false,
     array['message_in', 'message_out', 'job_line', 'job_status', 'quote_sent', 'quote_decided', 'delivery', 'bike_sheet', 'payment', 'invoice']),
    -- Suelta, encuentra su trabajo por el nombre de la bici (20261218186000).
    ('Hacer el trabajo de la Phoenix', null, true, array['delivery', 'job_line', 'job_status', 'named_job'])
  ) as t(title, payload, loose, expected);

-- ---------------------------------------------------------------------------
-- 2. Los datos: un trabajo con su chat y cuatro pendientes
-- ---------------------------------------------------------------------------

insert into public.customers (id, tenant_id, name, phone) values
  (pg_temp.id(1, 1), pg_temp.a(), 'Camila Prueba', '+56 9 1111 2222');
insert into public.job_statuses (tenant_id, name, code, phase, sort_order) values
  (pg_temp.a(), 'En curso', 'EN_CURSO', 'in_progress', 30)
on conflict (tenant_id, code) do nothing;
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, status,
  quotation_status, created_by)
values (pg_temp.id(2, 1), pg_temp.a(), pg_temp.id(1, 1), 'PG-H1', 'quotation', 'quotation', 'bike', 'EN_CURSO', 'pending',
        'c1070000-0000-4000-8000-000000000091');
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, quantity, unit_price, total_price, item_type, created_at, updated_at)
values (pg_temp.id(3, 1), pg_temp.a(), pg_temp.id(2, 1), 'Mantención de freno', 1, 9000, 9000, 'service', now() - interval '5 hours', now() - interval '5 hours'),
       (pg_temp.id(3, 2), pg_temp.a(), pg_temp.id(2, 1), 'Cadena', 1, 12000, 12000, 'product', now() - interval '5 hours', now() - interval '5 hours');
set local session_replication_role = origin;
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, created_by)
values (pg_temp.id(4, 1), pg_temp.a(), 'support', 'whatsapp', 'Camila', 'job', pg_temp.id(2, 1), 'active',
        'c1070000-0000-4000-8000-000000000091');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values (pg_temp.id(5, 1), pg_temp.id(4, 1), null, pg_temp.a(), '¿la rueda sirve?', 'text', 'inbound', now() - interval '3 hours');
insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at,
  started_at, finished_at)
values (pg_temp.id(6, 1), pg_temp.a(), pg_temp.id(4, 1), 'act', 'done', 0,
        (select max(m.message_sequence) from public.messages m where m.conversation_id = pg_temp.id(4, 1)),
        now() - interval '2 hours', now() - interval '2 hours', now() - interval '118 minutes');
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason,
  evidence_message_ids, payload, state, created_at)
select pg_temp.id(7, n), pg_temp.a(), pg_temp.id(6, 1), pg_temp.id(4, 1), pg_temp.id(2, 1), 'task', 'media', '¿la rueda sirve?',
       'motivo', array[pg_temp.id(5, 1)], payload, 'proposed', now() - interval '110 minutes'
  from (values
    (1, '{"tarea_titulo": "Responder si la rueda sirve", "tarea_tipo": "otra"}'::jsonb),
    (2, '{"tarea_titulo": "Agregar el caliper al trabajo", "tarea_tipo": "adicional"}'::jsonb),
    (3, '{"tarea_titulo": "Contactar por el reclamo de la cadena", "tarea_tipo": "otra"}'::jsonb)) v(n, payload);
-- Una tarea suelta de compra, de hace veinte días.
insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, created_by, created_at, updated_at)
values (pg_temp.id(8, 1), pg_temp.a(), 'COMPRAR ALLEN 4MM USO TALLER', 'pending', 'task', 'team',
        'c1070000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days');

create function pg_temp.due() returns text[] language sql as $$
  select coalesce(array_agg(split_part(due.item_id::text, '-', 5) order by due.item_id), '{}')
    from public.agent_open_items_due_internal(pg_temp.a(), null, false) due
$$;
create function pg_temp.hash(p_item uuid) returns text language sql as $$
  select seen.hash from public.agent_open_evidence_hash_internal(pg_temp.a(), null) seen where seen.item_id = p_item
$$;

select is(pg_temp.due(), '{}', 'nada pasó después de dejarlos: no se pregunta nada');

-- ---------------------------------------------------------------------------
-- 3. Un mensaje mueve sólo lo que espera un mensaje
-- ---------------------------------------------------------------------------

-- Una factura mandada desde la caja no responde la pregunta; una respuesta escrita
-- en el chat sí (R-128).
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
values (pg_temp.id(5, 90), pg_temp.id(4, 1), null, pg_temp.a(), 'Factura 1234', 'text', 'outbound',
        '{"source": "flutter_erp", "invoiceId": "1"}', now() - interval '10 minutes');
select is(pg_temp.due(), '{}', 'una factura desde la caja no mueve «responder»');
update public.messages set metadata = '{"source": "flutter_erp", "client_message_id": "temp-wa-90"}'
 where id = pg_temp.id(5, 90);
select is(pg_temp.due(), array['000000000001'], 'una respuesta escrita en el chat sí');
delete from public.messages where id = pg_temp.id(5, 90);

insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values (pg_temp.id(5, 2), pg_temp.id(4, 1), null, pg_temp.a(), '¿y?', 'text', 'inbound', now() - interval '10 minutes');
select is(pg_temp.due(), array['000000000001'], 'el cliente escribió: se mira la de contestar, no la del caliper ni el reclamo');

insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values (pg_temp.id(5, 3), pg_temp.id(4, 1), null, pg_temp.a(), 'hola??', 'text', 'inbound', now() - interval '1 minute');
select is(pg_temp.due(), '{}', 'uno de recién espera a que haya calma');
update public.messages set created_at = now() - interval '9 minutes' where id = pg_temp.id(5, 3);

-- ---------------------------------------------------------------------------
-- 4. La revisión lleva sólo esos, y sólo esos cuentan
-- ---------------------------------------------------------------------------

-- Pedida a mano (forzada), lleva todo lo del cliente; la pasada de cada cinco minutos
-- lleva lo que salió arriba (`agent_open_items_due_internal`).
select is(public.dispatch_agent_open_checks(pg_temp.a(), array['job:' || pg_temp.id(2, 1)], true), 1, 'se pide una revisión');
select is((select count(*)::integer from public.agent_open_check_items listed
            join public.agent_open_checks checked on checked.id = listed.check_id where checked.tenant_id = pg_temp.a()),
          3, 'con los pendientes que viajan anotados');
select is(public.dispatch_agent_open_checks(pg_temp.a(), array['job:' || pg_temp.id(2, 1)], true), 0, 'y no otra mientras está en curso');
delete from public.agent_open_checks where tenant_id = pg_temp.a();

-- Como la pasada: sólo el que cambió.
create temporary table boleto on commit drop as select pg_temp.id(11, 9) as id;
insert into public.agent_open_checks (id, tenant_id, subject, mode, token_hash, lease_until, moved_at)
values (pg_temp.id(11, 9), pg_temp.a(), 'job:' || pg_temp.id(2, 1), 'on', encode(extensions.digest('llave', 'sha256'), 'hex'),
        clock_timestamp() + interval '2 minutes', now());
insert into public.agent_open_check_items (check_id, tenant_id, item_kind, item_id)
values (pg_temp.id(11, 9), pg_temp.a(), 'action', pg_temp.id(7, 1));
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
create temporary table entregado on commit drop as
  select public.redeem_agent_open_check((select id from boleto), 'llave') as hechos;
select set_config('request.jwt.claims', '{}', true);
select is((select jsonb_array_length(hechos->'hechos'->'pendientes') from entregado), 1, 'Claude ve sólo ese pendiente');
select is((select listed.evidence_hash from public.agent_open_check_items listed where listed.check_id = (select id from boleto)),
          pg_temp.hash(pg_temp.id(7, 1)), 'y queda anotado qué vio');

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.finish_agent_open_check((select id from boleto), jsonb_build_object('pendientes', jsonb_build_array(
            jsonb_build_object('id', pg_temp.id(7, 1), 'estado', 'sigue', 'prueba', '', 'cuando', '', 'falta', 'contestarle'),
            jsonb_build_object('id', pg_temp.id(7, 2), 'estado', 'hecho', 'prueba', 'Se agregó', 'cuando', '', 'falta', ''))),
          '{}', 'claude-haiku-5-5', 0.0001, null)->>'seen', '1', 'la respuesta sobre otro pendiente no cuenta');
select set_config('request.jwt.claims', '{}', true);
select is((select count(*)::integer from public.agent_open_verdicts where item_id = pg_temp.id(7, 2)), 0,
  'del caliper no queda nada');
select ok((select listed.answered from public.agent_open_check_items listed where listed.check_id = (select id from boleto)),
  'el que contestó queda mirado');
select is(pg_temp.due(), '{}', 'con los mismos hechos no se vuelve a preguntar');

insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values (pg_temp.id(5, 4), pg_temp.id(4, 1), null, pg_temp.a(), 'ya no la necesito', 'text', 'inbound', now() - interval '6 minutes');
select is(pg_temp.due(), array['000000000001'], 'un mensaje nuevo sí');

-- ---------------------------------------------------------------------------
-- 5. Una línea que se borra también mueve
-- ---------------------------------------------------------------------------

create temporary table antes on commit drop as select pg_temp.hash(pg_temp.id(7, 2)) as h;
delete from public.mechanic_job_items where id = pg_temp.id(3, 2);
select isnt(pg_temp.hash(pg_temp.id(7, 2)), (select h from antes), 'borrar una línea cambia la huella del que espera líneas');

-- ---------------------------------------------------------------------------
-- 6. Una compra nueva despierta la de comprar, aunque haya muchas parecidas
-- ---------------------------------------------------------------------------

insert into public.suppliers (id, tenant_id, name) values (pg_temp.id(9, 1), pg_temp.a(), 'Proveedor de prueba');
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, date, status, items, created_at)
select pg_temp.id(10, n), pg_temp.a(), 'X-' || n, pg_temp.id(9, 1), now() - (n || ' days')::interval, 'received',
       jsonb_build_array(jsonb_build_object('product_name', 'LLAVE ALLEN 4MM CROMADA', 'quantity', 1)),
       now() - (n || ' days')::interval
  from generate_series(2, 10) n;
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, line_kind, line_nature, classification_status,
  description, product_name_snapshot, quantity, created_at, updated_at)
select pg_temp.a(), pg_temp.id(10, n), 1, 'item', 'inventory', 'classified', 'LLAVE ALLEN 4MM CROMADA', 'LLAVE ALLEN 4MM CROMADA', 1,
       now() - (n || ' days')::interval, now() - (n || ' days')::interval
  from generate_series(2, 10) n;
set local session_replication_role = origin;
select is((select count(*)::integer from public.agent_open_purchases_internal(pg_temp.a(), 'COMPRAR ALLEN 4MM USO TALLER', now() - interval '20 days')),
  8, 'lo que se le muestra a Claude sigue siendo lo más parecido');
select is((select count(*)::integer from public.agent_open_evidence_internal(pg_temp.a(), 'task:' || pg_temp.id(8, 1)) e
            where e.kind = 'purchase'), 9, 'pero lo que la despierta son todas');
select ok(pg_temp.id(8, 1) = any (select due.item_id from public.agent_open_items_due_internal(pg_temp.a(), null, false) due),
  'y queda por mirar');

-- ---------------------------------------------------------------------------
-- 7. Lo que Claude no contestó se vuelve a preguntar, pero no enseguida
-- ---------------------------------------------------------------------------

insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at, started_at, finished_at)
values (pg_temp.id(11, 1), pg_temp.a(), 'task:' || pg_temp.id(8, 1), 'on', 'done', now(), clock_timestamp(), clock_timestamp());
insert into public.agent_open_check_items (check_id, tenant_id, item_kind, item_id, evidence_hash, answered)
values (pg_temp.id(11, 1), pg_temp.a(), 'task', pg_temp.id(8, 1), pg_temp.hash(pg_temp.id(8, 1)), false);
select ok(not (pg_temp.id(8, 1) = any (select due.item_id from public.agent_open_items_due_internal(pg_temp.a(), null, false) due)),
  'una revisión que no lo contestó lo deja descansar media hora');
update public.agent_open_checks set finished_at = clock_timestamp() - interval '31 minutes' where id = pg_temp.id(11, 1);
select ok(pg_temp.id(8, 1) = any (select due.item_id from public.agent_open_items_due_internal(pg_temp.a(), null, false) due),
  'y después vuelve, porque nadie lo miró');

-- ---------------------------------------------------------------------------
-- 8. Lo que vio una revisión en sombra no cambia lo que ve el taller
-- ---------------------------------------------------------------------------

insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at, finished_at)
values (pg_temp.id(11, 2), pg_temp.a(), 'task:' || pg_temp.id(8, 1), 'shadow', 'done', now(), clock_timestamp());
insert into public.agent_open_verdicts (tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, proof, proof_at)
values (pg_temp.a(), pg_temp.id(11, 2), 'task', pg_temp.id(8, 1), 'COMPRAR ALLEN 4MM USO TALLER', false, 'done',
        'Se compró la llave', now() - interval '2 days');
select is((select today.data->'task'->'seen' from public.agent_today_tasks_internal(pg_temp.a(), null, now()) today
            where today.data->'task'->>'id' = pg_temp.id(8, 1)::text), null, 'en sombra no aparece «Parece hecha»');
update public.agent_open_checks set mode = 'on' where id = pg_temp.id(11, 2);
select is((select today.data->'task'->'seen'->>'proof' from public.agent_today_tasks_internal(pg_temp.a(), null, now()) today
            where today.data->'task'->>'id' = pg_temp.id(8, 1)::text), 'Se compró la llave', 'prendida, sí');

-- ---------------------------------------------------------------------------
-- 9. Una tarea suelta cuyo trabajo ya había terminado se mira una vez (20261218186000)
-- ---------------------------------------------------------------------------

insert into public.customers (id, tenant_id, name, phone) values
  (pg_temp.id(1, 2), pg_temp.a(), 'Diego Prueba', '+56 9 3333 4444');
insert into public.bikes (id, tenant_id, customer_id, brand, model, created_at, updated_at)
values (pg_temp.id(12, 1), pg_temp.a(), pg_temp.id(1, 2), 'Phoenix', '04D', now() - interval '30 days', now() - interval '30 days');
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status,
  quotation_status, created_by, created_at, status_updated_at)
values (pg_temp.id(2, 2), pg_temp.a(), pg_temp.id(1, 2), pg_temp.id(12, 1), 'PG-H2', 'quotation', 'quotation', 'bike', 'FINALIZADO',
        'pending', 'c1070000-0000-4000-8000-000000000091', now() - interval '30 days', now() - interval '25 days');
set local session_replication_role = origin;
insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, created_by, created_at, updated_at)
values (pg_temp.id(8, 2), pg_temp.a(), 'Hacer el trabajo de la Phoenix 04D', 'pending', 'task', 'team',
        'c1070000-0000-4000-8000-000000000091', now() - interval '20 days', now() - interval '20 days');
select is((select array_agg(e.kind) from public.agent_open_evidence_internal(pg_temp.a(), 'task:' || pg_temp.id(8, 2)) e),
          array['named_job'], 'la encuentra por la bici que nombra');
select ok(pg_temp.id(8, 2) = any (select due.item_id from public.agent_open_items_due_internal(pg_temp.a(), null, false) due),
  'y como el trabajo ya terminó, se mira aunque no haya pasado nada después');

-- ---------------------------------------------------------------------------
-- 10. Si los hechos cambian mientras Claude contesta, no se cierra con lo que vio
-- ---------------------------------------------------------------------------

insert into public.agent_open_checks (id, tenant_id, subject, mode, token_hash, lease_until, moved_at)
values (pg_temp.id(11, 10), pg_temp.a(), 'job:' || pg_temp.id(2, 1), 'on', encode(extensions.digest('llave', 'sha256'), 'hex'),
        clock_timestamp() + interval '2 minutes', now());
insert into public.agent_open_check_items (check_id, tenant_id, item_kind, item_id)
values (pg_temp.id(11, 10), pg_temp.a(), 'action', pg_temp.id(7, 1));
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok(public.redeem_agent_open_check(pg_temp.id(11, 10), 'llave') is not null, 'Claude recibe los hechos');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values (pg_temp.id(5, 5), pg_temp.id(4, 1), null, pg_temp.a(), 'ya está, gracias', 'text', 'inbound', now() - interval '5 minutes');
select is(public.finish_agent_open_check(pg_temp.id(11, 10), jsonb_build_object('pendientes', jsonb_build_array(
            jsonb_build_object('id', pg_temp.id(7, 1), 'estado', 'no_corresponde', 'prueba', 'Dijo que ya no la necesita',
                               'cuando', to_char((now() - interval '6 minutes') at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI'),
                               'falta', ''))),
          '{}', 'claude-haiku-5-5', 0.0001, null)->>'closed', '0', 'llegó un mensaje mientras contestaba: no se cierra');
select set_config('request.jwt.claims', '{}', true);
select is((select state from public.chat_review_actions where id = pg_temp.id(7, 1)), 'proposed', 'y sigue propuesta');

-- ---------------------------------------------------------------------------
-- 11. El de siempre, por cliente, sigue respondiendo
-- ---------------------------------------------------------------------------

select ok((select count(*) from public.agent_open_due_internal(pg_temp.a(), null, false)) >= 1, 'el resumen por cliente responde');
select is((select count(*)::integer from public.agent_open_items_due_internal('c1070000-0000-4000-8000-000000000002', null, false)), 0,
  'otro taller no ve nada de éste');

select * from finish();
rollback;
