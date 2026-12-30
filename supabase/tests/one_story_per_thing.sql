-- La historia de una cosa se lee en un solo lugar (20261231180000 y 20261231191000). Datos sintéticos, con rollback.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('570a0000-0000-4000-8000-000000000001', 'Taller Historia', 'historia@example.invalid', 'America/Santiago', true),
  ('570a0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-historia@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('570a0000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 's' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}', '{}', now(), now() from unnest(array['91', '92', '93', '94']) n;
delete from public.user_profiles where user_id::text like '570a0000-%';
create function pg_temp.t() returns uuid language sql immutable as $$ select '570a0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.id(n text) returns uuid language sql immutable as $$ select ('570a0000-0000-4000-8000-000000000' || n)::uuid $$;
create function pg_temp.h(p_hours numeric) returns timestamptz language sql stable as $$
  select date_trunc('hour', now() - interval '5 days') + make_interval(secs => p_hours * 3600) $$;
create function pg_temp.entra(p_user text, p_door text default null) returns void language sql as $$
  select set_config('request.path', coalesce('/rpc/' || p_door, ''), true),
         set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object('sub', pg_temp.id(p_user),
           'role', case when p_user is null then 'service_role' else 'authenticated' end, 'exp', 4102444800))::text, true) $$;

set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.id('201'), pg_temp.t(), 'Vera', 'Ejemplo'), (pg_temp.id('202'), pg_temp.t(), 'Beto', 'Ejemplo'),
  (pg_temp.id('203'), pg_temp.t(), 'Dueña', 'Ejemplo'), (pg_temp.id('204'), '570a0000-0000-4000-8000-000000000002', 'Ajena', 'Ejemplo');
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.id('091'), pg_temp.t(), pg_temp.id('201'), 'mechanic', '{}', true),
  (pg_temp.id('092'), pg_temp.t(), pg_temp.id('202'), 'mechanic', '{}', true),
  (pg_temp.id('093'), pg_temp.t(), pg_temp.id('203'), 'admin', '{}', true),
  (pg_temp.id('094'), '570a0000-0000-4000-8000-000000000002', pg_temp.id('204'), 'admin', '{}', true);
-- Vera de 0 a 4 h, Beto de 4 a 9 h.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.id('201'), pg_temp.h(0), pg_temp.h(4), 'completed'),
  (pg_temp.t(), pg_temp.id('202'), pg_temp.h(4), pg_temp.h(9), 'completed');
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id('301'), pg_temp.t(), 'Cliente Ejemplo', true);
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, subtotal, net_amount, iva_amount, total, created_at) values
  (pg_temp.id('701'), pg_temp.t(), 'HIST-1', pg_temp.id('301'), 'confirmed', 60000, 50420, 9580, 60000, pg_temp.h(5));
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, priority, client_request, deadline, created_at, created_by, invoice_id) values
  (pg_temp.id('401'), pg_temp.t(), 'HISTORIA-1', pg_temp.id('301'), 'service', 'EN_CURSO', 'NORMAL', 'Revisar frenos', pg_temp.h(100), pg_temp.h(1), pg_temp.id('091'), pg_temp.id('701'));
-- La recepción: su línea entró con ella. Después entraron dos juntas.
insert into public.mechanic_job_timeline (tenant_id, job_id, event_type, new_value, created_at, change_actor) values
  (pg_temp.t(), pg_temp.id('401'), 'created', 'PENDIENTE', pg_temp.h(1), null),
  (pg_temp.t(), pg_temp.id('401'), 'parts_added', 'Mano de obra', pg_temp.h(1), null),
  (pg_temp.t(), pg_temp.id('401'), 'parts_added', 'Cadena Beta', pg_temp.h(2), jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('091'), 'name', 'Vera Ejemplo')),
  (pg_temp.t(), pg_temp.id('401'), 'parts_added', 'Piñón Alfa', pg_temp.h(2), jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('091'), 'name', 'Vera Ejemplo'));
-- El presupuesto sale (y mueve el trabajo solo), el cliente aprueba con su botón (y lo vuelve a mover).
insert into public.mechanic_job_quote_versions (id, tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source, sent_by) values
  (pg_temp.id('501'), pg_temp.t(), pg_temp.id('401'), 1, 60000, '{}', 'h1', pg_temp.h(3), pg_temp.h(3), 1, 'envio', pg_temp.id('091'));
insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at, from_status, to_status, actor_user_id, step, step_source) values
  (pg_temp.id('510'), pg_temp.t(), pg_temp.id('401'), pg_temp.h(1), null, 'PENDIENTE', pg_temp.id('091'), null, null),
  (pg_temp.id('511'), pg_temp.t(), pg_temp.id('401'), pg_temp.h(3) + interval '1 second', 'PENDIENTE', 'ESPERANDO_APROBACION', pg_temp.id('091'), 'send_quote', 'accion'),
  (pg_temp.id('512'), pg_temp.t(), pg_temp.id('401'), pg_temp.h(3.5) + interval '1 second', 'ESPERANDO_APROBACION', 'EN_CURSO', null, 'approve', 'accion');
insert into public.mechanic_job_approvals (id, tenant_id, job_id, scope, channel, approved_total, snapshot, evidence, actor_id, approved_at, created_at, operation_key) values
  (pg_temp.id('521'), pg_temp.t(), pg_temp.id('401'), 'quote', 'whatsapp_button', 60000, '{}', '{}', null, pg_temp.h(3.5), pg_temp.h(3.5), 'hist-1');
-- Beto, con la cuenta de Vera, a las 6 h; y un ida y vuelta que no cuenta.
insert into public.record_changes (tenant_id, record_kind, record_id, field, before, after, at, change_actor) values
  (pg_temp.t(), 'job', pg_temp.id('401')::text, 'priority', 'ALTA', 'NORMAL', pg_temp.h(6),
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('091'), 'name', 'Vera Ejemplo', 'on', 'macos'));
insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at, from_status, to_status, actor_user_id, undoes_transition_id) values
  (pg_temp.id('513'), pg_temp.t(), pg_temp.id('401'), pg_temp.h(6.5), 'EN_CURSO', 'TERMINADO', pg_temp.id('092'), null),
  (pg_temp.id('514'), pg_temp.t(), pg_temp.id('401'), pg_temp.h(6.6), 'TERMINADO', 'EN_CURSO', pg_temp.id('092'), pg_temp.id('513'));
insert into public.payment_methods (id, tenant_id, code, name, account_id) values (pg_temp.id('712'), pg_temp.t(), 'hist_web', 'Mercado Pago', pg_temp.id('713'));
insert into public.sales_payments (id, tenant_id, invoice_id, amount, date, created_at, payment_method_id) values
  (pg_temp.id('711'), pg_temp.t(), pg_temp.id('701'), 40000, pg_temp.h(7), pg_temp.h(7), pg_temp.id('712'));
insert into public.inventory_accounting_operations (id, tenant_id, operation_key, source_channel, action, document_type, document_id, outcome, old_status, new_status, before_snapshot, after_snapshot, started_at, created_at, actor_id, change_actor) values
  (pg_temp.id('721'), pg_temp.t(), 'h-ins', 'mechanic_job', 'insert', 'sales_invoice', pg_temp.id('701'), 'completed', null, 'draft', null, '{"total": 60000}', pg_temp.h(5), pg_temp.h(5), pg_temp.id('092'), null),
  (pg_temp.id('722'), pg_temp.t(), 'h-conf', 'manual_sale', 'update', 'sales_invoice', pg_temp.id('701'), 'completed', 'draft', 'confirmed', '{"total": 60000}', '{"total": 60000}', pg_temp.h(5.5), pg_temp.h(5.5), pg_temp.id('092'), null),
  (pg_temp.id('723'), pg_temp.t(), 'h-pago', 'ecommerce_payment', 'insert', 'sales_payment', pg_temp.id('711'), 'completed', null, null, null, '{}', pg_temp.h(7), pg_temp.h(7), null, '{"kind": "customer", "source": "web"}');
set local session_replication_role = origin;

create function pg_temp.lee(p_kind text, p_id text) returns jsonb language sql stable as $$ select public.change_history_v1(p_kind, p_id) $$;
create function pg_temp.dice(p_change jsonb) returns text language sql immutable as $$
  select concat_ws(' ', p_change->>'aspect', p_change->>'what', nullif(concat_ws('→', p_change->>'before', p_change->>'after'), ''),
    p_change->>'amount', p_change->>'label',
    '[' || coalesce(p_change#>>'{actor,kind}', 'sin firma') || coalesce(' ' || split_part(p_change#>>'{actor,name}', ' ', 1), '')
        || coalesce(' por ' || coalesce(split_part(p_change#>>'{actor,cause,name}', ' ', 1), p_change#>>'{actor,cause,kind}'), '')
        || case when p_change->'actor' ? 'there' then ' estaba ' || coalesce((select string_agg(x, ',') from jsonb_array_elements_text(p_change#>'{actor,there}') x), 'alguien') else '' end || ']',
    (select string_agg('+' || (x->>'aspect') || ' ' || (x->>'after'), ' ') from jsonb_array_elements(p_change->'then') x)) $$;

-- La historia, vista por la dueña.
select pg_temp.entra('093');
select is((select string_agg(pg_temp.dice(c), E'\n' order by o) from jsonb_array_elements(pg_temp.lee('job', pg_temp.id('401')::text)->'changes') with ordinality x(c, o)),
E'payment paid 40000 Mercado Pago [customer]\n'
'priority ALTA→NORMAL [person Vera estaba Beto]\n'
'approval quote 60000 [customer] +status EN_CURSO\n'
'quote sent 60000 [person Vera] +status ESPERANDO_APROBACION\n'
'line added Cadena Beta · Piñón Alfa [person Vera]\n'
'created [person Vera]',
'una sola historia: lo que se movió solo va dentro de lo que lo causó, y lo deshecho no está');
select is(pg_temp.lee('job', pg_temp.id('401')::text)->>'more', 'false', 'no queda más');
select is(jsonb_array_length(public.change_history_v1('job', pg_temp.id('401')::text, null, 2)->'changes'), 2, 'se lee por partes');
select is(public.change_history_v1('job', pg_temp.id('401')::text, null, 2)->>'more', 'true', 'y dice que hay más');
select is(pg_temp.dice(public.change_history_v1('job', pg_temp.id('401')::text, pg_temp.h(2.5), 5)#>'{changes,0}'), 'line added Cadena Beta · Piñón Alfa [person Vera]', 'lo de antes de una hora');
select is(pg_temp.dice(public.change_history_v1('job', pg_temp.id('401')::text, pg_temp.h(6), 5)#>'{changes,0}'), 'priority ALTA→NORMAL [person Vera estaba Beto]', 'lo de esa misma hora también: la página puede cortar entre dos cosas de un mismo guardado');

-- Las marcas.
create function pg_temp.marca(p_slot text) returns text language sql stable as $$
  select pg_temp.dice(public.change_marks_v1('job', array[pg_temp.id('401')::text])#>array[pg_temp.id('401')::text, p_slot]) $$;
select is(pg_temp.marca('status'), 'status approve ESPERANDO_APROBACION→EN_CURSO [system por customer]', 'el estado lo movió solo, al aprobar el cliente');
select is(pg_temp.marca('last'), 'payment paid 40000 Mercado Pago [customer]', 'lo último de todo');
select is(pg_temp.marca('priority'), 'priority ALTA→NORMAL [person Vera estaba Beto]', 'la cuenta de alguien que no estaba');
select ok(not (public.change_marks_v1('job', array[pg_temp.id('401')::text])->(pg_temp.id('401')::text) ? 'deadline'), 'lo que no cambió no trae marca');

-- Los nombres de quien estaba.
select pg_temp.entra('092');
select is(pg_temp.marca('priority'), 'priority ALTA→NORMAL [person Vera estaba alguien]', 'un compañero ve que no estaba, no quién sí');
select pg_temp.entra('091');
select is(pg_temp.marca('priority'), 'priority ALTA→NORMAL [person Vera estaba Beto]', 'su dueña sí lo ve');
update public.record_changes set at = pg_temp.h(6) where record_id = pg_temp.id('401')::text;
set local session_replication_role = replica;
update public.record_changes set change_actor = change_actor || '{"on": "android"}' where record_id = pg_temp.id('401')::text;
set local session_replication_role = origin;
select is(pg_temp.marca('priority'), 'priority ALTA→NORMAL [person Vera]', 'desde su teléfono no hay duda');

-- Lo que Claude cambió leyendo un chat: la frase, el chat y cómo se deshace.
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at) values
  (pg_temp.id('601'), pg_temp.t(), 'support', 'whatsapp', 'Chat', 'active', pg_temp.id('091'), 'customer', now());
select pg_temp.entra(null, 'finish_chat_review');
update public.mechanic_jobs set deadline = pg_temp.h(150) where id = pg_temp.id('401');
set local session_replication_role = replica;
insert into public.chat_reviews (id, tenant_id, conversation_id, state, to_sequence) values (pg_temp.id('610'), pg_temp.t(), pg_temp.id('601'), 'done', 1);
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason, evidence_message_ids, payload, state, applied_at, applied_auto, before, result) values
  (pg_temp.id('611'), pg_temp.t(), pg_temp.id('610'), pg_temp.id('601'), pg_temp.id('401'), 'deadline', 'alta', 'para el miércoles', 'dijo cuándo', array[pg_temp.id('620')], '{}', 'applied', now(), true,
   jsonb_build_object('deadline', pg_temp.h(100)), jsonb_build_object('deadline', pg_temp.h(150)));
set local session_replication_role = origin;
select pg_temp.entra('093');
select is((select concat_ws(' ', m#>>'{actor,kind}', m->>'quote', m->>'undo_id') from (select public.change_marks_v1('job', array[pg_temp.id('401')::text])#>array[pg_temp.id('401')::text, 'deadline'] as m) x),
  'claude para el miércoles chat_action:' || pg_temp.id('611')::text, 'el plazo dice que fue Claude, con qué frase y cómo deshacerlo');
-- Alguien lo cambió después y lo dejó igual: ya no es de Claude.
update public.record_changes set at = now() - interval '20 minutes' where field = 'deadline';
set local session_replication_role = replica;
update public.chat_review_actions set applied_at = now() - interval '20 minutes' where id = pg_temp.id('611');
set local session_replication_role = origin;
update public.mechanic_jobs set deadline = pg_temp.h(160) where id = pg_temp.id('401');
select ok(not (public.change_marks_v1('job', array[pg_temp.id('401')::text])#>array[pg_temp.id('401')::text, 'deadline'] ? 'undo_id'), 'cambiado después, ya no se ofrece deshacer');
select is(public.undo_change_v1('chat_action:' || pg_temp.id('611')::text), '{"undone": false, "why": "changed_later"}'::jsonb, 'ni se deshace aunque lo pidan');
select is((select deadline from public.mechanic_jobs where id = pg_temp.id('401')), pg_temp.h(160), 'y el plazo de la persona sigue');
delete from public.record_changes where field = 'deadline';
update public.mechanic_jobs set deadline = pg_temp.h(150) where id = pg_temp.id('401');
delete from public.record_changes where field = 'deadline';
select is(public.undo_change_v1('chat_action:' || pg_temp.id('611')::text), '{"undone": true}'::jsonb, 'si sigue siendo lo último, se deshace');
select is((select deadline from public.mechanic_jobs where id = pg_temp.id('401')), pg_temp.h(100), 'y vuelve a lo que era');
select is(public.undo_change_v1('chat_action:' || pg_temp.id('611')::text)->>'why', 'already', 'una sola vez');
select throws_ok($$ select public.undo_change_v1('payment:570a0000-0000-4000-8000-000000000711') $$, '22023', 'undo_unknown', 'un pago no se deshace desde aquí');

-- La factura.
select is((select string_agg(pg_temp.dice(c), E'\n' order by o) from jsonb_array_elements(pg_temp.lee('invoice', pg_temp.id('701')::text)->'changes') with ordinality x(c, o)),
E'payment paid 40000 Mercado Pago [customer]\nstatus draft→confirmed [person Beto]\ncreated draft 60000 [person Beto]', 'la factura: en qué quedó y quién pagó');

select is(public.change_marks_v1('invoice', array[pg_temp.id('701')::text])#>>array[pg_temp.id('701')::text, 'payment', 'times'], '1', 'la marca de los pagos dice cuántos son');

-- El pedido.
insert into public.supplier_orders (id, tenant_id, supplier_id) select pg_temp.id('801'), pg_temp.t(), pg_temp.id('802') where false;
set local session_replication_role = replica;
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, change_actor) values
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('801'), 'shipped', pg_temp.h(1), 'mail', 'm1', '{"kind": "system", "source": "clock"}'),
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('801'), 'received', pg_temp.h(8), 'purchase_receipt', pg_temp.id('803')::text,
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('092'), 'name', 'Beto Ejemplo'));
set local session_replication_role = origin;
select is((select string_agg(pg_temp.dice(c), E'\n' order by o) from jsonb_array_elements(pg_temp.lee('order', pg_temp.id('801')::text)->'changes') with ordinality x(c, o)),
E'received received [person Beto]\nshipment shipped [supplier]', 'el pedido: lo que dijo el correo es del proveedor, lo que llegó es de quien lo ingresó');

-- Un pedido con dos facturas: el monto las distingue, y un origen que no es una factura no bota la lectura.
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, status, subtotal, iva_amount, total, date) values
  (pg_temp.id('804'), pg_temp.t(), 'F-1', pg_temp.id('802'), 'draft', 10000, 1900, 11900, pg_temp.h(8)),
  (pg_temp.id('805'), pg_temp.t(), 'F-2', pg_temp.id('802'), 'draft', 20000, 3800, 23800, pg_temp.h(8));
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id) values
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('806'), 'registered', pg_temp.h(8), 'purchase_invoice', pg_temp.id('804')::text),
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('806'), 'registered', pg_temp.h(8.1), 'purchase_invoice', pg_temp.id('805')::text),
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('806'), 'registered', pg_temp.h(8.2), 'purchase_invoice', 'no-es-un-id');
set local session_replication_role = origin;
select is((select string_agg(pg_temp.dice(c), E'\n' order by o) from jsonb_array_elements(pg_temp.lee('order', pg_temp.id('806')::text)->'changes') with ordinality x(c, o)),
E'received registered [sin firma]\nreceived registered 23800 [sin firma]\nreceived registered 11900 [sin firma]', 'cada compra registrada dice su monto');

-- Un aviso que salió por dos vías es uno; el que se mandó otra vez es otro.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, created_at, created_by) values
  (pg_temp.id('402'), pg_temp.t(), 'HISTORIA-2', pg_temp.id('301'), 'service', 'PENDIENTE', pg_temp.h(1), pg_temp.id('091'));
insert into public.workshop_customer_notices (tenant_id, job_id, customer_id, source_id, source_at, kind, channel, occurrence, state, available_at, expires_at, sent_at) values
  (pg_temp.t(), pg_temp.id('402'), pg_temp.id('301'), pg_temp.id('403'), pg_temp.h(2), 'ready', 'email', 1, 'sent', pg_temp.h(2), pg_temp.h(9), pg_temp.h(2) + interval '1 second'),
  (pg_temp.t(), pg_temp.id('402'), pg_temp.id('301'), pg_temp.id('403'), pg_temp.h(2), 'ready', 'whatsapp', 1, 'sent', pg_temp.h(2), pg_temp.h(9), pg_temp.h(2)),
  (pg_temp.t(), pg_temp.id('402'), pg_temp.id('301'), pg_temp.id('404'), pg_temp.h(3), 'ready', 'whatsapp', 2, 'sent', pg_temp.h(3), pg_temp.h(9), pg_temp.h(3)),
  (pg_temp.t(), pg_temp.id('402'), pg_temp.id('301'), pg_temp.id('402'), pg_temp.h(1), 'received', 'email', 1, 'skipped', pg_temp.h(1), pg_temp.h(9), null);
set local session_replication_role = origin;
select is((select string_agg(concat_ws(' ', c->>'what', c->>'note', (c->>'at')::timestamptz = pg_temp.h(2)), E'\n' order by o)
             from jsonb_array_elements(pg_temp.lee('job', pg_temp.id('402')::text)->'changes') with ordinality x(c, o) where c->>'aspect' = 'notice'),
E'ready whatsapp f\nready whatsapp,email t', 'un aviso por WhatsApp y por correo se cuenta una vez, a la hora del primero; el que no salió, no');

-- Lo que se guardó de una vez tiene la misma hora: crearlo fue lo primero.
set local session_replication_role = replica;
insert into public.mechanic_job_approvals (id, tenant_id, job_id, scope, channel, approved_total, snapshot, evidence, actor_id, approved_at, created_at, operation_key) values
  (pg_temp.id('522'), pg_temp.t(), pg_temp.id('402'), 'quote', 'in_person', 5000, '{}', '{}', pg_temp.id('091'), pg_temp.h(1), pg_temp.h(1), 'hist-2');
set local session_replication_role = origin;
select is((select string_agg(c->>'aspect', ' ' order by o) from jsonb_array_elements(pg_temp.lee('job', pg_temp.id('402')::text)->'changes') with ordinality x(c, o) where c->>'aspect' <> 'notice'),
  'approval created', 'un trabajo aprobado al recibirlo: la aprobación encima de la recepción');
-- La anotación de una venta rápida termina después que su pago.
set local session_replication_role = replica;
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, subtotal, net_amount, iva_amount, total, created_at) values
  (pg_temp.id('702'), pg_temp.t(), 'HIST-2', pg_temp.id('301'), 'paid', 5000, 4202, 798, 5000, pg_temp.h(5));
insert into public.sales_payments (id, tenant_id, invoice_id, amount, date, created_at, payment_method_id) values
  (pg_temp.id('714'), pg_temp.t(), pg_temp.id('702'), 5000, pg_temp.h(5), pg_temp.h(5), pg_temp.id('712'));
insert into public.inventory_accounting_operations (id, tenant_id, operation_key, source_channel, action, document_type, document_id, outcome, new_status, after_snapshot, started_at, created_at, actor_id) values
  (pg_temp.id('724'), pg_temp.t(), 'h-ins-2', 'quick_sale', 'insert', 'sales_invoice', pg_temp.id('702'), 'completed', 'paid', '{"total": 5000}', pg_temp.h(5) + interval '700 milliseconds', pg_temp.h(5), pg_temp.id('092'));
set local session_replication_role = origin;
select is((select string_agg(c->>'aspect', ' ' order by o) from jsonb_array_elements(pg_temp.lee('invoice', pg_temp.id('702')::text)->'changes') with ordinality x(c, o)),
  'payment created', 'y el pago encima de la creación, aunque se haya anotado antes');

-- Los códigos que la base permite son los que la app sabe decir. Si esto falla, el código nuevo se escribe en
-- lib/shared/widgets/change_mark_copy.dart y en su prueba, y después aquí: sin eso la historia dice «Aviso al cliente».
create function pg_temp.codigos(p_table text, p_column text) returns text language sql stable as $$
  select string_agg(distinct m.code[1], ' ' order by m.code[1])
    from pg_constraint k cross join lateral regexp_matches(pg_get_constraintdef(k.oid), '''([a-z_]+)''::text', 'g') m(code)
   where k.conrelid = p_table::regclass and k.contype = 'c' and pg_get_constraintdef(k.oid) ~ ('^CHECK \(\(' || p_column || ' = ANY') $$;
select is(pg_temp.codigos('public.workshop_customer_notices', 'kind'),
  'change_approval change_notice delivered maintenance_reminder part_late part_ordered pickup_reminder quote_ready quote_reminder ready received reception_copy released storage_notice',
  'cada aviso tiene sus palabras');
select is(pg_temp.codigos('public.workshop_customer_notices', 'channel'), 'email whatsapp', 'y cada vía');
select is(pg_temp.codigos('public.mechanic_job_reception_acceptances', 'method'), 'quote_button signature signature_link whatsapp_button',
  'cada forma de aceptar la recepción');
select is(pg_temp.codigos('public.mechanic_job_approvals', 'channel'), 'customer_link erp in_person phone whatsapp_button whatsapp_text workshop',
  'cada forma de aprobar');
select is(pg_temp.codigos('public.supplier_order_events', 'kind'), 'delivered invoiced ordered out_for_delivery ready received registered shipped',
  'y cada paso de un pedido');

-- Una tarea: la dejó Claude leyendo un chat y la terminó una persona.
set local session_replication_role = replica;
insert into public.smart_task_events (id, tenant_id, task_id, event_type, task_version, payload, created_at, actor_user_id, change_actor) values
  (pg_temp.id('811'), pg_temp.t(), pg_temp.id('810'), 'created', 1, '{}', pg_temp.h(1), null, '{"kind": "claude", "source": "chat"}'),
  (pg_temp.id('812'), pg_temp.t(), pg_temp.id('810'), 'completed', 2, '{}', pg_temp.h(8), pg_temp.id('092'), null);
set local session_replication_role = origin;
select is((select string_agg(pg_temp.dice(c), E'\n' order by o) from jsonb_array_elements(pg_temp.lee('task', pg_temp.id('810')::text)->'changes') with ordinality x(c, o)),
E'task completed [person Beto]\ntask created [claude]', 'la tarea: quién la dejó y quién la terminó, también la de antes de la firma');
select is(pg_temp.lee('task', pg_temp.id('810')::text)#>>'{changes,0,id}', 'task:' || pg_temp.id('812'), 'cada cambio dice qué evento es');

-- Un ajuste: la prueba del agente apagado.
update public.company_settings set value = 'x' where false;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'chat_review_mode', 'act');
update public.company_settings set value = 'shadow' where tenant_id = pg_temp.t() and key = 'chat_review_mode';
select is(pg_temp.dice(public.change_marks_v1('setting', array['chat_review_mode', 'no_existe'])#>'{chat_review_mode,value}'), 'value act→shadow [person Dueña]', 'el interruptor dice qué cambió y quién');
select ok(not (public.change_marks_v1('setting', array['chat_review_mode', 'no_existe']) ? 'no_existe'), 'el que nadie tocó no inventa nada');

-- Un producto: su precio y lo suyo en la web.
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, show_on_website) values
  (pg_temp.id('851'), pg_temp.t(), 'Cadena Beta', 'HIST-851', 10000, 5000, true, false);
update public.products set price = 12000, website_price = 11000 where id = pg_temp.id('851');
select is((select string_agg(pg_temp.dice(c), E'\n' order by c->>'aspect') from jsonb_array_elements(pg_temp.lee('product', pg_temp.id('851')::text)->'changes') c),
E'price 10000→12000 [person Dueña]\nwebsite_price 11000 [person Dueña]', 'el precio de un producto: de cuánto a cuánto y quién');

-- El asistente las encuentra solo, por su descripción; deshacer no se ofrece por ahí.
select is((select string_agg(c.name, ' ' order by c.name) from assistant_runtime.data_calculations_internal_v1() c
            where c.name in ('change_history_v1', 'change_marks_v1', 'undo_change_v1') and c.what is not null),
  'change_history_v1 change_marks_v1', 'el asistente puede leer quién cambió qué');

-- De quien mira o de otro. Beto movió la prioridad a las 6 h con la cuenta de Vera, que no estaba.
create function pg_temp.mio(p_slot text) returns text language sql stable as $$
  select coalesce(public.change_marks_v1('job', array[pg_temp.id('401')::text])#>>array[pg_temp.id('401')::text, p_slot, 'actor', 'mine'], 'no') $$;
create function pg_temp.desde(p_platform text) returns void language sql as $$
  select set_config('request.headers', jsonb_build_object('x-client-info', 'supabase-flutter/2.18.3; platform=' || p_platform)::text, true) $$;
set local session_replication_role = replica;
delete from public.record_changes where record_id = pg_temp.id('401')::text;
insert into public.record_changes (tenant_id, record_kind, record_id, field, before, after, at, change_actor) values
  (pg_temp.t(), 'job', pg_temp.id('401')::text, 'priority', 'ALTA', 'NORMAL', pg_temp.h(6),
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('091'), 'name', 'Vera Ejemplo', 'on', 'macos')),
  (pg_temp.t(), 'job', pg_temp.id('401')::text, 'diagnosis', null, 'Cadena estirada', pg_temp.h(5),
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('092'), 'name', 'Beto Ejemplo', 'on', 'macos')),
  (pg_temp.t(), 'job', pg_temp.id('401')::text, 'work_performed', null, 'Cambio de cadena', pg_temp.h(20),
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('092'), 'name', 'Beto Ejemplo', 'on', 'android'));
set local session_replication_role = origin;
select pg_temp.entra('092'), pg_temp.desde('macOS');
select is(pg_temp.mio('diagnosis') || ' ' || pg_temp.mio('work'), 'true true', 'lo que hizo él, en el computador o en su teléfono, es suyo');
select is(pg_temp.mio('priority'), 'no', 'lo que hizo con la cuenta de otra persona no se le puede atribuir desde la suya');
select is(jsonb_array_length((select c->'actor' from jsonb_array_elements(pg_temp.lee('job', pg_temp.id('401')::text)->'changes') c where c->>'aspect' = 'priority')->'there'), 0,
  'y no ve quién estaba');
select pg_temp.entra('091');
select is(pg_temp.mio('priority'), 'no', 'Vera ve que con su cuenta alguien más la movió');
select is(pg_temp.mio('diagnosis'), 'no', 'y lo de Beto es de Beto');
-- El computador del taller, con la cuenta de Vera y sólo Beto adentro.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.id('202'), now() - interval '1 hour', null, 'ongoing');
select is(pg_temp.mio('priority'), 'true', 'en el computador del taller, a Beto no se le marca lo que hizo él con la cuenta que está puesta');
select pg_temp.desde('android');
select is(pg_temp.mio('priority'), 'no', 'en el teléfono de Vera es Vera: ahí sí se le marca');
select pg_temp.entra('093'), pg_temp.desde('macOS');
select is(pg_temp.mio('priority') || ' ' || pg_temp.mio('diagnosis') || ' ' || pg_temp.mio('work'), 'no no no', 'la dueña ve de quién es cada cosa');
select ok(public.change_marks_v1('job', array[pg_temp.id('401')::text])::text !~ '"person":', 'la ficha de la persona no sale de la base');
select set_config('request.headers', '{roto', true);
select isnt(public.change_marks_v1('job', array[pg_temp.id('401')::text]), '{}'::jsonb, 'una cabecera ilegible no bota las marcas');
select set_config('request.headers', '', true);

-- Estaban los dos y el computador es de todos: firma la cuenta, y se dice que no estaba sola.
set local session_replication_role = replica;
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.id('201'), pg_temp.h(6.5), pg_temp.h(8), 'completed');
update public.record_changes set at = pg_temp.h(7) where record_id = pg_temp.id('401')::text and field = 'priority';
set local session_replication_role = origin;
create function pg_temp.autor(p_slot text) returns jsonb language sql stable as $$
  select public.change_marks_v1('job', array[pg_temp.id('401')::text])#>array[pg_temp.id('401')::text, p_slot, 'actor'] $$;
select is((select concat_ws(' ', a->>'name', a->>'there', a->>'also') from (select pg_temp.autor('priority') as a) x), 'Vera Ejemplo ["Beto"]',
  'estaba Vera, y también Beto');
select pg_temp.entra('092');
select ok(not (pg_temp.autor('priority') ? 'also') and not (pg_temp.autor('priority') ? 'there'), 'a Beto no se le dice quién más estaba');
select pg_temp.entra('093');

-- Una lista pide sólo lo último de cada cosa.
select is((select string_agg(k, ',') from jsonb_object_keys(public.change_marks_v1('job', array[pg_temp.id('401')::text], array['last'])->(pg_temp.id('401')::text)) k),
  'last', 'pide sólo lo que muestra');
select is(public.change_marks_v1('job', array[pg_temp.id('401')::text], array['last'])#>array[pg_temp.id('401')::text, 'last'],
  public.change_marks_v1('job', array[pg_temp.id('401')::text])#>array[pg_temp.id('401')::text, 'last'], 'y es lo mismo que en la lectura entera');

-- El interruptor de las marcas.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'change_marks_mode', 'off');
select is(public.change_marks_v1('job', array[pg_temp.id('401')::text]), '{}'::jsonb, 'apagadas, la pantalla no recibe ninguna');
delete from public.company_settings where tenant_id = pg_temp.t() and key = 'change_marks_mode';
select isnt(public.change_marks_v1('job', array[pg_temp.id('401')::text]), '{}'::jsonb, 'encendidas, vuelven');

-- Quién puede.
select pg_temp.entra('094');
select is(jsonb_array_length(pg_temp.lee('job', pg_temp.id('401')::text)->'changes'), 0, 'otro taller no ve nada');
select is(public.change_marks_v1('job', array[pg_temp.id('401')::text]), '{}'::jsonb, 'tampoco en las marcas');
select throws_ok($$ select public.change_history_v1('cosa', 'x') $$, '22023', 'change_kind_unknown', 'un tipo que no existe se dice');
select throws_ok($$ select public.change_marks_v1('job', array_fill('x'::text, array[401])) $$, '22023', 'change_marks_too_many', 'una lista sin fin no');
select set_config('request.jwt.claims', '{"role": "anon"}', true);
select throws_ok($$ select public.change_history_v1('job', 'x') $$, '42501', 'No autorizado', 'sin cuenta no se lee');
select ok(not has_function_privilege('anon', 'public.change_marks_v1(text,text[],text[])', 'execute') and not has_function_privilege('anon', 'public.undo_change_v1(text)', 'execute'), 'ni se llama');

select * from finish();
rollback;
