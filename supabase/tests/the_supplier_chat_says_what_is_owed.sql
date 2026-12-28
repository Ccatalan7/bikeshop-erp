-- El chat con un proveedor dice lo que queda debiendo (20261229030000). Datos sintéticos,
-- con rollback.
--   * Se lee cuando queda en calma, una vez, y sólo con el interruptor prendido.
--   * Se anota lo que está dicho: la frase en su mensaje y un monto que alguien dijo o que
--     sale de la compra. Lo demás queda como reclamo o no queda.
--   * «Te queda la diferencia» se comprueba con lo que se pagó y lo que se facturó.
--   * Lo mismo, dicho otra vez, completa lo que ya estaba. Y lo que se arregló se cierra.
begin;
select no_plan();
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'b1130000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('b1130000-0000-4000-8000-0000000' || lpad(n, 5, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.t(), 'Taller Chats', 'chats@example.invalid', 'America/Santiago', true);
insert into public.purchase_credit_note_control_settings (tenant_id, control_mode, activated_at) values (pg_temp.t(), 'enforce', now())
  on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.suppliers (id, tenant_id, name, rut) values
  (pg_temp.i('31'), pg_temp.t(), 'Mayorista Uno', '76.000.444-4'), (pg_temp.i('32'), pg_temp.t(), 'Comercial Dos', '76.000.555-5');
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.i('41'), pg_temp.t(), 'Cámara aro 29', 'CH-41', 5000, 1000, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0),
  (pg_temp.i('42'), pg_temp.t(), 'Volante 170', 'CH-42', 30000, 12000, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0);

set local session_replication_role = replica;
-- 5001: diez cámaras y dos volantes, pagada justo. 5002: se pagó antes y facturaron menos. 5003: pagada justo.
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, items, subtotal, net_amount, tax, iva_amount, total, paid_amount, balance, supplier_credit_balance, tax_treatment)
select pg_temp.i(id), pg_temp.t(), number, pg_temp.i(supplier), 'x', now() - make_interval(days => days), 'paid', items::jsonb, net, net, round(net * 0.19), round(net * 0.19), net + round(net * 0.19), paid, 0, paid - net - round(net * 0.19), 'tax_included'
  from (values
    ('61', '5001', '31', 9, '[{"line_id": "a", "product_id": "b1130000-0000-4000-8000-000000000041", "product_name": "Cámara aro 29", "quantity": 10, "unit_cost": 1000}, {"line_id": "b", "product_id": "b1130000-0000-4000-8000-000000000042", "product_name": "Volante 170", "quantity": 2, "unit_cost": 12000}]', 34000, 40460),
    ('62', '5002', '31', 5, '[{"line_id": "a", "product_id": "b1130000-0000-4000-8000-000000000041", "product_name": "Cámara aro 29", "quantity": 10, "unit_cost": 1000}]', 10000, 15000),
    ('63', '5003', '32', 5, '[{"line_id": "a", "product_id": "b1130000-0000-4000-8000-000000000041", "product_name": "Cámara aro 29", "quantity": 10, "unit_cost": 1000}]', 10000, 11900)) p(id, number, supplier, days, items, net, paid);
insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date)
select pi.tenant_id, pi.id, (select m.id from public.payment_methods m where m.tenant_id = pg_temp.t() and m.code = 'transfer' limit 1), pi.paid_amount, pi.date from public.purchase_invoices pi where pi.tenant_id = pg_temp.t();
set local session_replication_role = origin;

insert into public.conversations (id, tenant_id, type, title, status, channel, counterparty_type, context_type, context_id)
values (pg_temp.i('71'), pg_temp.t(), 'support', 'Mayorista Uno', 'active', 'whatsapp', 'supplier', 'supplier', pg_temp.i('31')),
       (pg_temp.i('72'), pg_temp.t(), 'support', 'Comercial Dos', 'active', 'whatsapp', 'supplier', 'supplier', pg_temp.i('32'));
create function pg_temp.dice(p_chat text, p_id text, p_who text, p_minutes integer, p_text text) returns bigint language sql as $$
  insert into public.messages (id, tenant_id, conversation_id, content, type, message_direction, created_at)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i(p_chat), p_text, 'text', case p_who when 'proveedor' then 'inbound' else 'outbound' end, now() - make_interval(mins => p_minutes))
  returning message_sequence $$;
create temp table n (k text primary key, seq bigint);
insert into n values
  ('falta', pg_temp.dice('71', '801', 'taller', 300, 'Hola, en la 5001 faltaron 2 cámaras')),
  ('ok', pg_temp.dice('71', '802', 'proveedor', 290, 'Tienes razón, te quedan $2.380 a favor para la próxima')),
  ('volante', pg_temp.dice('71', '803', 'taller', 280, 'Y un volante venía sin la biela izquierda')),
  ('dif', pg_temp.dice('72', '811', 'proveedor', 200, 'No quedaban las direcciones, la diferencia de dinero te queda como saldo'));

create function pg_temp.lee(p_chat text, p_items jsonb, p_mode text default 'on', p_restart boolean default false) returns jsonb language plpgsql as $$
declare v_id uuid;
begin
  if public.dispatch_supplier_chat_reads(array[pg_temp.i(p_chat)], true, p_restart, p_mode) <> 1 then return null; end if;
  update public.supplier_chat_reads set state = 'running', token_hash = null where conversation_id = pg_temp.i(p_chat) and state = 'dispatched' returning id into v_id;
  perform public.finish_supplier_chat_read(v_id, jsonb_build_object('novedades', p_items), '{"input_tokens": 10}', 'claude-opus-5-6', 0.01, null);
  return (select jsonb_agg(f->'did') from public.supplier_chat_reads r cross join lateral jsonb_array_elements(r.found) f where r.id = v_id);
end $$;
create function pg_temp.cosa(p_more jsonb) returns jsonb language sql as $$
  select '{"pendiente": "", "que": "debe", "tipo": "plata", "motivo": "falto", "monto": null, "producto": "", "cantidad": 1, "compra": "", "linea": null, "mensajes": [], "cita": "", "seguro": true}'::jsonb || p_more $$;
create function pg_temp.seq(p_k text) returns bigint language sql as $$ select seq from n where k = p_k $$;
create function pg_temp.debe() returns text language sql as $$
  select string_agg(concat_ws('|', kind, state, reason, amount::integer, item, quantity), ' ' order by created_at, id) from public.supplier_dues where tenant_id = pg_temp.t() and state in ('claimed', 'open') $$;

insert into public.chat_review_runtime (singleton, enabled, endpoint, quiet_minutes, max_per_run) values (true, true, 'https://example.supabase.co/functions/v1/chat-review', 10, 6)
  on conflict (singleton) do update set enabled = true;

-- 1. Cuándo se lee -----------------------------------------------------------------------
select is(public.dispatch_supplier_chat_reads(), 0, 'sin el interruptor no se lee nada');
select throws_ok($$ select public.dispatch_supplier_chat_reads(null, true, true) $$, '22023', null, 'desde el principio, sólo una conversación nombrada');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'supplier_chat_reader', 'on');
select is(public.dispatch_supplier_chat_reads(array[pg_temp.i('71')], true), 1, 'se manda a leer');
select is(public.dispatch_supplier_chat_reads(array[pg_temp.i('71')], true), 0, 'y no dos veces a la vez');
select is((select q.body->>'supplier_read_id' from net.http_request_queue q where q.body ? 'supplier_read_id' limit 1),
  (select id::text from public.supplier_chat_reads where state = 'dispatched'), 'con su boleto');

create temp table leido as
select public.redeem_supplier_chat_read(r.id, q.body->>'token') as j, r.id
  from public.supplier_chat_reads r join net.http_request_queue q on q.body->>'supplier_read_id' = r.id::text;
select is((select array[j->'hechos'->>'proveedor', j#>>'{hechos,mensajes,1,de}', j#>>'{hechos,mensajes,1,nuevo}', j#>>'{hechos,compras,0,compra}', j#>>'{hechos,compras,1,lineas,0,valor_con_iva}'] from leido),
  array['Mayorista Uno', 'proveedor', 'true', '5002', '11900'], 'con el chat, las compras y lo que vale cada línea');
select is((select public.redeem_supplier_chat_read(id, 'otro') from leido), null, 'el boleto se usa una vez');

-- 2. Lo que está dicho se anota ------------------------------------------------------------
select is((select public.finish_supplier_chat_read(id, jsonb_build_object('novedades', jsonb_build_array(
    pg_temp.cosa(jsonb_build_object('monto', 2380, 'producto', 'cámaras', 'cantidad', 2, 'compra', '5001', 'linea', 1, 'mensajes', jsonb_build_array(pg_temp.seq('falta'), pg_temp.seq('ok')), 'cita', 'te quedan $2.380 a favor')),
    pg_temp.cosa(jsonb_build_object('que', 'reclamo', 'tipo', 'producto', 'producto', 'Biela izquierda', 'compra', '5001', 'linea', 2, 'mensajes', jsonb_build_array(pg_temp.seq('volante')), 'cita', 'un volante venía sin la biela izquierda')),
    pg_temp.cosa(jsonb_build_object('monto', 90000, 'mensajes', jsonb_build_array(pg_temp.seq('ok')), 'cita', 'te debo noventa lucas')))),
  '{"input_tokens": 900}', 'claude-opus-5-6', 0.02, null)->>'wrote' from leido), '2', 'dos de tres');
select is(pg_temp.debe(), 'money|open|missing|2380|cámaras|2 goods|claimed|missing|Biela izquierda|1 money|open|overpaid|3100', 'lo que aceptó lo debe; lo que no ha contestado queda como reclamo');
select is((select found->2->'did' from public.supplier_chat_reads), '{"did": "nada", "why": "la_frase_no_esta"}', 'lo que nadie dijo no se anota');
select is((select concat_ws('|', n.total_amount::integer, l.product_id = pg_temp.i('41'), l.credited_quantity) from public.purchase_credit_notes n join public.purchase_credit_note_lines l on l.purchase_credit_note_id = n.id where n.purchase_invoice_id = pg_temp.i('61')), '2380|t|2', 'y la nota de crédito queda hecha');
select is((select concat_ws('|', state, cost_usd::float, (usage->>'input_tokens')) from public.supplier_chat_reads), 'done|0.02|900', 'con lo que costó leerlo');

-- 3. «Te queda la diferencia» ------------------------------------------------------------------
select is(pg_temp.lee('72', jsonb_build_array(pg_temp.cosa(jsonb_build_object('motivo', 'no_facturado', 'compra', '5003', 'mensajes', jsonb_build_array(pg_temp.seq('dif')), 'cita', 'la diferencia de dinero te queda como saldo'))))->0->>'why',
  'se_pago_lo_facturado', 'se pagó justo lo facturado: no hay diferencia');
insert into n values ('dif2', pg_temp.dice('71', '804', 'proveedor', 60, 'De la 5002 te queda la diferencia a favor'));
select is(pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('motivo', 'no_facturado', 'monto', 5000, 'compra', '5002', 'mensajes', jsonb_build_array(pg_temp.seq('dif2')), 'cita', 'te queda la diferencia a favor'))))->0->>'amount',
  '3100.00', 'se pagó de más: es lo que muestra el banco, no lo que alguien calculó');
select is((select count(*)::integer from public.purchase_credit_notes where purchase_invoice_id = pg_temp.i('62')), 0, 'y no necesita nota: ya estaba en los libros');
select is((select concat_ws('|', source, reason, quote) from public.supplier_dues where purchase_invoice_id = pg_temp.i('62')), 'chat|overpaid|te queda la diferencia a favor', 'con su frase, una sola vez');

-- 4. Montos ----------------------------------------------------------------------------------------
insert into n values ('caro', pg_temp.dice('71', '805', 'proveedor', 50, 'Ya, las cámaras te las descuento'));
select is(pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('motivo', 'danado', 'monto', 77777, 'producto', 'cámaras', 'cantidad', 3, 'mensajes', jsonb_build_array(pg_temp.seq('caro')), 'cita', 'las cámaras te las descuento'))))->0->>'state',
  'claimed', 'un monto que nadie dijo no se anota: queda como reclamo');
select is((select amount from public.supplier_dues where message_id = pg_temp.i('805')), null, 'sin monto');

insert into n values ('malas', pg_temp.dice('71', '809', 'proveedor', 45, 'Si vinieron malas te las descuento, sin problema'));
select is((select concat_ws('|', d->>'state', (d->>'amount')::numeric::integer) from jsonb_array_elements(pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('motivo', 'danado', 'producto', 'cámaras', 'cantidad', 3, 'compra', '5002', 'linea', 1,
    'mensajes', jsonb_build_array(pg_temp.seq('malas')), 'cita', 'te las descuento'))))) d), 'open|3570', 'si nadie dijo el monto, sale de lo que valen en la compra (20261229040000)');

-- 5. Lo mismo, dicho otra vez --------------------------------------------------------------------------
insert into n values ('mando', pg_temp.dice('71', '806', 'proveedor', 40, 'La biela te la mando con el próximo pedido'));
select is(pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('tipo', 'producto', 'producto', 'Biela izquierda', 'pendiente', (select left(id::text, 8) from public.supplier_dues where item = 'Biela izquierda'),
    'mensajes', jsonb_build_array(pg_temp.seq('mando')), 'cita', 'te la mando con el próximo pedido'))))->0->>'did', 'completado', 'el proveedor aceptó el reclamo');
select is((select string_agg(state || '|' || quote, ' ') from public.supplier_dues where item = 'Biela izquierda'), 'open|te la mando con el próximo pedido', 'es el mismo, y ahora lo debe');
insert into n values ('plata', pg_temp.dice('71', '807', 'proveedor', 30, 'No me quedan bielas sueltas, te dejo 4.000 a favor'));
select pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('monto', 4000, 'pendiente', (select left(id::text, 8) from public.supplier_dues where item = 'Biela izquierda'),
    'mensajes', jsonb_build_array(pg_temp.seq('plata')), 'cita', 'te dejo 4.000 a favor'))));
select is((select concat_ws('|', kind, state, amount::integer, credit_note_id is not null) from public.supplier_dues where item = 'Biela izquierda'), 'money|open|4000|t', 'la pieza pasó a plata, con su nota');
select is((select supplier_credit_balance::integer from public.purchase_invoices where id = pg_temp.i('61')), 6380, 'y se suma a lo que ya debía por esa compra');

-- Leído de nuevo desde el principio, no se repite.
select is((select string_agg(d->>'did', ',') from jsonb_array_elements(pg_temp.lee('71', jsonb_build_array(
    pg_temp.cosa(jsonb_build_object('monto', 2380, 'producto', 'cámaras', 'cantidad', 2, 'compra', '5001', 'linea', 1, 'mensajes', jsonb_build_array(pg_temp.seq('ok')), 'cita', 'te quedan $2.380 a favor'))), 'on', true)) d), 'completado', 'leerlo de nuevo no lo repite');
select is((select concat_ws('|', count(*), sum(total_amount)::integer) from public.purchase_credit_notes where purchase_invoice_id = pg_temp.i('61') and status = 'posted'), '2|6380', 'ni hace otra nota');

-- 6. Lo que se arregló ---------------------------------------------------------------------------------------
insert into public.supplier_dues (id, tenant_id, supplier_id, kind, reason, item, quantity, source) values (pg_temp.i('405'), pg_temp.t(), pg_temp.i('31'), 'goods', 'damaged', 'Pedal', 1, 'chat');
insert into n values ('llego', pg_temp.dice('71', '808', 'taller', 20, 'Llegó el pedal, gracias'));
select is(pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('que', 'saldado', 'tipo', 'producto', 'pendiente', 'b1130000', 'mensajes', jsonb_build_array(pg_temp.seq('llego')), 'cita', 'Llegó el pedal', 'seguro', false))), 'shadow')->0->>'why', 'no_es_seguro', 'con una duda no se cierra');
select is(pg_temp.lee('71', jsonb_build_array(pg_temp.cosa(jsonb_build_object('que', 'saldado', 'tipo', 'producto', 'pendiente', 'b1130000', 'mensajes', jsonb_build_array(pg_temp.seq('llego')), 'cita', 'Llegó el pedal'))))->0->>'did', 'cerrado', 'llegó');
select is((select concat_ws('|', state, settled_how) from public.supplier_dues where id = pg_temp.i('405')), 'settled|arrived', 'y queda cerrado');

-- 7. En sombra no se toca nada, y cada cosa es de quien es ------------------------------------------------------
insert into n values ('sombra', pg_temp.dice('72', '812', 'proveedor', 10, 'Te quedan 1.000 a favor'));
create temp table antes as select count(*) as n from public.supplier_dues;
select is(pg_temp.lee('72', jsonb_build_array(pg_temp.cosa(jsonb_build_object('monto', 1000, 'compra', '5003', 'mensajes', jsonb_build_array(pg_temp.seq('sombra')), 'cita', 'te quedan 1.000 a favor'))), 'shadow')->0->>'did', 'nuevo', 'en sombra dice lo que anotaría');
select is((select count(*) from public.supplier_dues), (select n from antes), 'y no lo anota');
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
select throws_ok($$ select public.finish_supplier_chat_read(gen_random_uuid(), '{}', '{}', 'x', 0, null) $$, '42501');
select ok(not has_function_privilege('authenticated', 'public.redeem_supplier_chat_read(uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.dispatch_supplier_chat_reads(uuid[],boolean,boolean,text,text)', 'execute')
  and not has_function_privilege('service_role', 'public.supplier_chat_item_internal(public.supplier_chat_reads,jsonb,boolean)', 'execute')
  and not has_table_privilege('authenticated', 'public.supplier_chat_reads', 'select'), 'nadie más entra');

select * from finish();
rollback;
