-- Lo que contestó el proveedor al pedido (20261229150000). Datos inventados, con rollback.
--   * El lector recibe lo pedido por chat y las capturas; un catálogo no.
--   * Una cotización vale si suma y es un mensaje suyo. Si trae menos, viene menos.
--   * Lo que no aparece se muestra y se sigue esperando; lo que dijo que no tiene, no.
--   * No nace ningún pedido, y se deja de mostrar cuando llega la factura.
begin;
select no_plan();
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'c2290000-0000-4000-8000-000000000001'::uuid $$;
-- Cada ficha parte distinto: el lector las nombra por sus primeras ocho letras.
create function pg_temp.p(n integer) returns uuid language sql immutable as $$ select ('c229004' || n || '-0000-4000-8000-000000000041')::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('c2290000-0000-4000-8000-0000000' || lpad(n, 5, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.t(), 'Taller Cotiza', 'cotiza@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.i('31'), pg_temp.t(), 'Mayorista Uno');
insert into public.products (id, tenant_id, name, sku, supplier_code, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.p(1), pg_temp.t(), 'Cámara aro 29 auto', '780001', 'C-101', 5000, 2700, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0),
  (pg_temp.p(2), pg_temp.t(), 'Volante 1 velocidad', 'V-2', 'C-202', 30000, 12800, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0),
  (pg_temp.p(3), pg_temp.t(), 'Luz delantera 350', 'L-3', 'C-303', 12000, 5900, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0),
  (pg_temp.p(4), pg_temp.t(), 'Funda de cambio, rollo', 'F-4', null, 40000, 18600, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.i('91'), 'authenticated', 'authenticated', 'cotiza-91@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.i('91');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.i('91'), pg_temp.t(), 'admin', '{}', true);
create function pg_temp.soy(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{"role": "service_role"}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true) $$;

-- El volante se le compró hace un mes a $12.970.
set local session_replication_role = replica;
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  (pg_temp.i('51'), pg_temp.t(), pg_temp.i('31'), 'mail', 'Factura 900', now() - interval '30 days', 15434, 'ok');
insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id) values
  (pg_temp.t(), pg_temp.i('51'), 1, 'C-202', 'VOLANTE 1 SPEED', 1, 12800, 12800, pg_temp.p(2));
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id) values
  (pg_temp.t(), pg_temp.i('31'), pg_temp.i('51'), 'received', now() - interval '27 days', 'purchase_receipt', 'x1');

insert into public.conversations (id, tenant_id, type, title, status, channel, counterparty_type, context_type, context_id)
values (pg_temp.i('71'), pg_temp.t(), 'support', 'Mayorista Uno', 'active', 'whatsapp', 'supplier', 'supplier', pg_temp.i('31'));
create function pg_temp.dice(p_id text, p_who text, p_minutes integer, p_text text, p_type text default 'text', p_meta jsonb default '{}') returns bigint language sql as $$
  insert into public.messages (id, tenant_id, conversation_id, content, type, message_direction, created_at, metadata)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i('71'), p_text, p_type, case p_who when 'proveedor' then 'inbound' else 'outbound' end, now() - make_interval(mins => p_minutes), p_meta)
  returning message_sequence $$;
create temp table n (k text primary key, seq bigint);
create function pg_temp.seq(p_k text) returns bigint language sql as $$ select seq from n where k = p_k $$;
create function pg_temp.captura(p_name text default 'imagen.jpg', p_size text default '150000') returns jsonb language sql as $$
  select jsonb_build_object('storage_bucket', 'chat-attachments', 'storage_path', 'x/' || p_name, 'filename', p_name, 'size_bytes', p_size) $$;

-- Dos cámaras para un trabajo y seis para la bodega: en el mensaje es una línea de ocho.
insert into public.stock_need_asks (id, tenant_id, supplier_id, product_id, need_key, quantity, conversation_id, asked_at) values
  (pg_temp.i('61'), pg_temp.t(), pg_temp.i('31'), pg_temp.p(1), 'camara:29:auto', 6, pg_temp.i('71'), now() - interval '300 minutes'),
  (pg_temp.i('62'), pg_temp.t(), pg_temp.i('31'), pg_temp.p(1), 'camara:29:auto', 2, pg_temp.i('71'), now() - interval '300 minutes'),
  (pg_temp.i('63'), pg_temp.t(), pg_temp.i('31'), pg_temp.p(2), 'producto:v', 1, pg_temp.i('71'), now() - interval '300 minutes'),
  (pg_temp.i('64'), pg_temp.t(), pg_temp.i('31'), pg_temp.p(3), 'producto:l', 3, pg_temp.i('71'), now() - interval '300 minutes'),
  (pg_temp.i('65'), pg_temp.t(), pg_temp.i('31'), pg_temp.p(4), 'producto:f', 1, pg_temp.i('71'), now() - interval '300 minutes');
insert into public.stock_cart_lines (id, tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, job_part_id, quantity, ask_id) values
  (pg_temp.i('162'), pg_temp.t(), 'job:1', 1, 'job', pg_temp.i('31'), 'camara:29:auto', pg_temp.p(1), pg_temp.i('99'), 2, pg_temp.i('62')),
  (pg_temp.i('165'), pg_temp.t(), 'need:f', 1, 'need', pg_temp.i('31'), 'producto:f', pg_temp.p(4), null, 1, pg_temp.i('65'));
insert into n values
  ('pedido', pg_temp.dice('801', 'taller', 299, 'Hola, ¿me puede reservar esto? • 8 × Cámara aro 29 (C-101) • 1 × Volante (C-202) • 3 × Luz delantera (C-303) • 1 × Funda de cambio')),
  ('catalogo', pg_temp.dice('802', 'proveedor', 290, 'LUCES 2026.pdf', 'file', pg_temp.captura('LUCES 2026.pdf', '1346151'))),
  ('foto1', pg_temp.dice('803', 'proveedor', 280, 'así quedaría', 'image', pg_temp.captura()));
set local session_replication_role = origin;

create function pg_temp.viene() returns text language sql as $$
  select string_agg(p.name || ' ' || a.quantity, ', ' order by p.name)
    from (select product_id, sum(quantity) as quantity from public.stock_need_asks_open_internal(pg_temp.t()) group by product_id) a join public.products p on p.id = a.product_id $$;
create function pg_temp.lee(p_result jsonb, p_mode text default 'on', p_restart boolean default false) returns jsonb language plpgsql as $$
declare v_id uuid;
begin
  if public.dispatch_supplier_chat_reads(array[pg_temp.i('71')], true, p_restart, p_mode) <> 1 then return null; end if;
  update public.supplier_chat_reads set state = 'running', token_hash = null where conversation_id = pg_temp.i('71') and state = 'dispatched' returning id into v_id;
  perform public.finish_supplier_chat_read(v_id, p_result, '{"input_tokens": 10}', 'claude-opus-5-6', 0.01, null);
  return (select jsonb_agg(f->'did') from public.supplier_chat_reads r cross join lateral jsonb_array_elements(r.found) f where r.id = v_id);
end $$;
create function pg_temp.linea(p_code text, p_name text, p_units numeric, p_price numeric, p_asked integer default null) returns jsonb language sql as $$
  select jsonb_build_object('codigo', p_code, 'producto', p_name, 'cantidad', p_units, 'precio', p_price, 'total', p_units * p_price,
                            'pedido', case when p_asked is null then '' else left(pg_temp.p(p_asked)::text, 8) end) $$;
-- Con su 5 % de descuento global, como las manda.
create function pg_temp.cotiza(p_k text, p_ref text, p_lines jsonb, p_more jsonb default '{}') returns jsonb language sql as $$
  with s as (select sum((l->>'total')::numeric) as sub from jsonb_array_elements(p_lines) l), t as (select sub, round(sub * 0.95) as net from s)
  select jsonb_build_object('documentos', jsonb_build_array(jsonb_build_object('mensaje', pg_temp.seq(p_k), 'clase', 'cotizacion', 'numero', p_ref, 'lineas', p_lines,
           'subtotal', sub, 'neto', net, 'iva', round(net * 0.19), 'total', net + round(net * 0.19)) || p_more)) from t $$;
create function pg_temp.se_ve() returns text language sql as $$
  select string_agg(concat_ws(' | ', q->>'ref', (q->>'total')::numeric::integer, case when q ? 'paid' then 'pagada' end, 'pedidas ' || (q->>'asked'),
           'faltan ' || (select string_agg((m->>'quantity') || ' ' || (m->>'name'), ', ') from jsonb_array_elements(q->'missing') m),
           'menos ' || (select string_agg((m->>'quantity') || ' de ' || (m->>'asked') || ' ' || (m->>'name'), ', ') from jsonb_array_elements(q->'less') m),
           'de más ' || (select string_agg((m->>'quantity') || ' ' || (m->>'name'), ', ') from jsonb_array_elements(q->'extra') m),
           'subió ' || (select string_agg((m->>'name') || ' ' || (m->>'was')::numeric::integer || '→' || (m->>'now')::numeric::integer, ', ') from jsonb_array_elements(q->'raised') m),
           'pedido por ' || (q->>'order_total')::numeric::integer), ' // ')
    from jsonb_array_elements(public.supplier_quotes_rows_internal(pg_temp.t(), pg_temp.i('31'))) q $$;
create function pg_temp.por_pagar() returns text language sql as $$
  select string_agg(item_key || ' ' || (data#>>'{order,total}')::numeric::integer, ',') from public.agent_today_orders_internal(pg_temp.t(), pg_temp.i('91'), clock_timestamp()) where kind = 'order_pay' $$;

insert into public.chat_review_runtime (singleton, enabled, endpoint, quiet_minutes, max_per_run) values (true, true, 'https://example.supabase.co/functions/v1/chat-review', 10, 6)
  on conflict (singleton) do update set enabled = true;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'supplier_chat_reader', 'on');

-- 1. Lo que recibe el lector ------------------------------------------------------------------
select is(pg_temp.viene(), 'Cámara aro 29 auto 8, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1', 'recién pedido, viene todo');
select is(public.purchases_on_order_internal(pg_temp.t()), 84133::numeric, 'y ya cuenta en el presupuesto del mes, a lo que costó la última vez y con IVA');
select public.dispatch_supplier_chat_reads(array[pg_temp.i('71')], true);
create temp table leido as
select public.redeem_supplier_chat_read(r.id, q.body->>'token') as j, r.id
  from public.supplier_chat_reads r join net.http_request_queue q on q.body->>'supplier_read_id' = r.id::text;
select is((select string_agg(concat_ws(' ', a->>'cantidad', a->>'producto', a->>'codigo'), ', ' order by a->>'producto') from leido, jsonb_array_elements(j#>'{hechos,pedido_por_chat}') a),
  '8 Cámara aro 29 auto C-101, 1 Funda de cambio, rollo F-4, 3 Luz delantera 350 C-303, 1 Volante 1 velocidad C-202', 'lo pedido, sumado por producto y con su código');
select is((select j->'adjuntos' from leido), jsonb_build_array(jsonb_build_object('n', pg_temp.seq('foto1'), 'bucket', 'chat-attachments', 'path', 'x/imagen.jpg', 'archivo', 'imagen.jpg')),
  'la captura, y no el catálogo');
select public.finish_supplier_chat_read(id, '{}', '{}', 'claude-opus-5-6', 0.01, null) from leido;

-- 2. Una cotización con diferencias ---------------------------------------------------------------
select is(pg_temp.lee(pg_temp.cotiza('foto1', '400123', jsonb_build_array(
    pg_temp.linea('C-101', 'CAMARA 29X1.75/2.40 48MM', 5, 2700, 1), pg_temp.linea('C-202', 'VOLANTE 1 SPEED', 1, 13700, 2), pg_temp.linea('C-404', 'BOMBIN PLASTICO', 2, 5300),
    pg_temp.linea('', 'FUNDA CAMBIO 50 MTS', 1, 18600, 4))), 'shadow', true)->0->>'did', 'cotizo', 'en sombra dice lo que haría');
select is((select count(*)::integer from public.supplier_quotes), 0, 'y no guarda nada');
create temp table uno as select pg_temp.lee(pg_temp.cotiza('foto1', '400123', jsonb_build_array(
    pg_temp.linea('C-101', 'CAMARA 29X1.75/2.40 48MM', 5, 2700, 1), pg_temp.linea('C-202', 'VOLANTE 1 SPEED', 1, 13700, 2), pg_temp.linea('C-404', 'BOMBIN PLASTICO', 2, 5300),
    pg_temp.linea('', 'FUNDA CAMBIO 50 MTS', 1, 18600, 4))), 'on', true)->0 as did;
select is((select concat_ws(' ', did->>'did', did->>'ref', (did->>'total')::numeric::integer, did->>'lines', did->>'freed') from uno), 'cotizo 400123 63760 4 3', 'suma: se guarda, y tres cámaras dejan de venir');
select is(pg_temp.viene(), 'Cámara aro 29 auto 5, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1',
  'vienen cinco cámaras; la luz que no aparece se sigue esperando, porque pudo ser un descuido');
select is((select string_agg(quantity || '→' || offered, ' ' order by id) from public.stock_need_asks where product_id = pg_temp.p(1)), '6→3 2→2', 'primero las del trabajo que espera');
select is(pg_temp.se_ve(), '400123 | 63760 | pedidas 4 | faltan 3 Luz delantera 350 | menos 5 de 8 Cámara aro 29 auto | de más 2 BOMBIN PLASTICO | subió Volante 1 velocidad 12800→13700',
  'y se ve qué falta, qué viene en menor cantidad, qué no se pidió y qué subió');
select is((select count(*)::integer from public.supplier_orders where tenant_id = pg_temp.t()), 1, 'no nace ningún pedido: cotizar no es comprar');
select is(pg_temp.por_pagar(), 'quote:' || (select id from public.supplier_quotes) || ':pay 63760', 'quien paga ve cuánto le pidieron');
select is(public.purchases_on_order_internal(pg_temp.t()), 63760::numeric, 'y desde que cotiza, el presupuesto cuenta lo que dijo el proveedor');

-- 3. La corregida manda -------------------------------------------------------------------------------
insert into n values ('foto2', pg_temp.dice('804', 'proveedor', 270, 'Imagen recibida', 'image', pg_temp.captura('otra.png')));
create temp table dos as select pg_temp.lee(pg_temp.cotiza('foto2', '400123', jsonb_build_array(
    pg_temp.linea('C-101', 'CAMARA 29X1.75/2.40 48MM', 8, 2700, 1), pg_temp.linea('C-202', 'VOLANTE 1 SPEED', 1, 12800, 2), pg_temp.linea('C-303', 'LUZ DELANTERA USB 350', 3, 5900),
    pg_temp.linea('', 'FUNDA CAMBIO 50 MTS', 1, 18600, 4)))) as did;
select is(pg_temp.viene(), 'Cámara aro 29 auto 8, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1', 'ahora vienen las ocho; la luz se reconoce por su código');
select is(pg_temp.se_ve(), '400123 | 79926 | pedidas 4', 'sin diferencias queda sólo el total');

-- El código manda sobre lo que se emparejó por el nombre (20261229160000).
select is((select string_agg(l->>'code' || ' ' || (l->>'answers' = pg_temp.p(1)::text)::text, ', ') from jsonb_array_elements(pg_temp.lee(pg_temp.cotiza('foto2', '400123', jsonb_build_array(
    pg_temp.linea('C-101', 'CAMARA 29X1.75/2.40 48MM', 8, 2700, 3), pg_temp.linea('ZZ', 'CAMARA SIN FICHA', 2, 2700, 1))), 'shadow', true)->0->'lines') l), 'C-101 true, ZZ true', 'su código dice cuál es, aunque se haya emparejado con otra');

-- 4. Lo que no vale -------------------------------------------------------------------------------------
insert into n values ('foto3', pg_temp.dice('805', 'proveedor', 260, 'Imagen recibida', 'image', pg_temp.captura()));
select is(pg_temp.lee(pg_temp.cotiza('foto3', '9', jsonb_build_array(pg_temp.linea('C-101', 'CAMARA', 8, 2700, 1)), '{"total": 99000}'), 'shadow')->0->>'why', 'no_suma', 'si el total no calza, no se leyó bien');
select is(pg_temp.lee(pg_temp.cotiza('foto3', '9', jsonb_build_array(pg_temp.linea('C-101', 'CAMARA', 8, 2700, 1)), '{"clase": "lista"}'), 'shadow', true)->0->>'why', 'es_lista', 'una lista de precios no contesta el pedido');
select is(pg_temp.lee(pg_temp.cotiza('pedido', '9', jsonb_build_array(pg_temp.linea('C-101', 'CAMARA', 8, 2700, 1))), 'shadow', true)->0->>'why', 'no_es_su_mensaje', 'lo que mandó el taller no es su respuesta');

-- 5. Dicho en palabras ----------------------------------------------------------------------------------------
insert into n values ('nofunda', pg_temp.dice('806', 'proveedor', 250, 'Oye la funda de cambio no me queda'));
create function pg_temp.dijo(p_asked integer, p_units integer, p_k text, p_quote text, p_more jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('respuestas', jsonb_build_array(jsonb_build_object('pedido', left(pg_temp.p(p_asked)::text, 8), 'manda', p_units, 'mensajes', jsonb_build_array(pg_temp.seq(p_k)), 'cita', p_quote, 'seguro', true) || p_more)) $$;
select is(pg_temp.lee(pg_temp.dijo(4, 0, 'nofunda', 'la funda de cambio no me queda', '{"seguro": false}'), 'shadow')->0->>'why', 'no_es_seguro', 'con una duda no se saca nada');
select is(pg_temp.lee(pg_temp.dijo(4, 0, 'nofunda', 'no tengo fundas'), 'shadow', true)->0->>'why', 'la_frase_no_esta', 'ni con algo que nadie dijo');
select is((select concat_ws(' ', d->>'did', d->>'asked', d->>'sends') from (select pg_temp.lee(pg_temp.dijo(4, 0, 'nofunda', 'la funda de cambio no me queda'))->0 as d) x), 'contesto 1 0', 'lo dijo');
select is(pg_temp.viene(), 'Cámara aro 29 auto 8, Luz delantera 350 3, Volante 1 velocidad 1', 'la funda deja de venir');
select is((select concat_ws(' ', a.offered, a.cancelled_at is not null, c.superseded) from public.stock_need_asks a join public.stock_cart_lines c on c.ask_id = a.id where a.id = pg_temp.i('65')), '0 t t', 'y no vuelve al carro de quien no la tiene');
insert into n values ('sifunda', pg_temp.dice('807', 'proveedor', 240, 'Encontré una funda, va 1 rollo'));
select pg_temp.lee(pg_temp.dijo(4, 1, 'sifunda', 'va 1 rollo'));
select is(pg_temp.viene(), 'Cámara aro 29 auto 8, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1', 'si después la encuentra, vuelve');

-- 6. «No corresponde» --------------------------------------------------------------------------------------------
insert into n values ('foto4', pg_temp.dice('808', 'proveedor', 230, 'Imagen recibida', 'image', pg_temp.captura()));
select pg_temp.lee(pg_temp.cotiza('foto4', '400150', jsonb_build_array(pg_temp.linea('C-101', 'CAMARA', 1, 2700, 1))));
select is(pg_temp.viene(), 'Cámara aro 29 auto 1, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1', 'una de otra cosa rebajó las cámaras');
select pg_temp.soy(pg_temp.i('91'));
select is((select string_agg(q->>'ref', ',') from jsonb_array_elements(public.supplier_quote_drop_v1((select id from public.supplier_quotes where quote_ref = '400150'))->'quotes') q), '400123', 'se saca, y vuelve a valer la anterior');
select is(pg_temp.viene(), 'Cámara aro 29 auto 8, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1', 'con sus ocho cámaras');
select is((select string_agg(q->>'ref', ',') from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('31'))->'quotes') q), '400123', 'es lo que lee la pantalla del chat');
select public.supplier_quote_drop_v1((select id from public.supplier_quotes where quote_ref = '400150'), true);
select is(pg_temp.viene(), 'Cámara aro 29 auto 1, Funda de cambio, rollo 1, Luz delantera 350 3, Volante 1 velocidad 1', '«Deshacer» la deja como estaba');
select public.supplier_quote_drop_v1((select id from public.supplier_quotes where quote_ref = '400150'));
select pg_temp.soy(null);
select is(pg_temp.lee(pg_temp.cotiza('foto4', '400150', jsonb_build_array(pg_temp.linea('C-101', 'CAMARA', 1, 2700, 1))), 'on', true)->0->>'why', 'ya_se_descarto', 'leída de nuevo, no vuelve sola');

-- 7. Pagada, y la factura -------------------------------------------------------------------------------------------
select isnt(pg_temp.por_pagar(), null, 'todavía por pagar');
insert into n values ('comprobante', pg_temp.dice('809', 'taller', 100, 'Imagen enviada', 'image', pg_temp.captura()));
select is(pg_temp.por_pagar(), null, 'sale el comprobante y ya no se pide transferir');
select is(pg_temp.se_ve(), null, 'pagada y sin diferencias, no hay nada que mirar');
insert into n values ('foto5', pg_temp.dice('810', 'proveedor', 90, 'Imagen recibida', 'image', pg_temp.captura()));
select pg_temp.lee(pg_temp.cotiza('foto5', '400123', jsonb_build_array(pg_temp.linea('C-101', 'CAMARA', 8, 2700, 1), pg_temp.linea('C-202', 'VOLANTE', 1, 12800, 2), pg_temp.linea('', 'FUNDA', 1, 18600, 4))));
insert into n values ('comprobante2', pg_temp.dice('811', 'taller', 80, 'Imagen enviada', 'image', pg_temp.captura()));
select is(pg_temp.se_ve(), '400123 | 59917 | pagada | pedidas 4 | faltan 3 Luz delantera 350', 'pagada y con algo que falta, se sigue viendo');
insert into public.supplier_order_events (tenant_id, supplier_id, kind, occurred_at, source_type, source_id) values (pg_temp.t(), pg_temp.i('31'), 'invoiced', now() - interval '10 minutes', 'mail', 'f1');
select is(pg_temp.se_ve(), null, 'llegó la factura: desde ahí manda la caja');
select is(public.purchases_on_order_internal(pg_temp.t()), 59917::numeric, 'el presupuesto la cuenta hasta que la compra se ingresa');
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, status, date, subtotal, total, balance, paid_amount)
values (pg_temp.i('701'), pg_temp.t(), 'FC-COT-1', pg_temp.i('31'), 'Mayorista Uno', 'received', now(), 59917, 59917, 0, 59917);
set local session_replication_role = origin;
select is(public.purchases_on_order_internal(pg_temp.t()), 0::numeric, 'y ahí ya no está pedida: está comprada');
set local session_replication_role = replica;
delete from public.purchase_invoices where id = pg_temp.i('701');
set local session_replication_role = origin;
delete from public.supplier_order_events where source_id = 'f1';

-- 8. A la semana sin comprobante -------------------------------------------------------------------------------------------
set local session_replication_role = replica;
update public.stock_need_asks set asked_at = now() - interval '8 days' where tenant_id = pg_temp.t();
update public.messages set created_at = now() - interval '8 days' + interval '1 minute' where id = pg_temp.i('801');
set local session_replication_role = origin;
select isnt(pg_temp.viene(), null, 'a los ocho días con su comprobante, sigue viniendo');
set local session_replication_role = replica;
delete from public.messages where tenant_id = pg_temp.t() and message_direction = 'outbound' and type = 'image';
set local session_replication_role = origin;
select is(pg_temp.viene(), null, 'sin comprobante, a la semana no se compró');

-- 9. El total, dicho en palabras, contra un pedido hecho en su sitio ---------------------------------------------------------------
delete from public.stock_need_asks where tenant_id = pg_temp.t();
delete from public.supplier_quotes where tenant_id = pg_temp.t();
create function pg_temp.pide(p_amount integer, p_k text) returns jsonb language sql as $$ select jsonb_build_object('a_transferir', jsonb_build_object('monto', p_amount, 'mensaje', pg_temp.seq(p_k))) $$;
insert into n values ('total', pg_temp.dice('812', 'proveedor', 30, 'El monto a transferir sería de $180.500.-'));
select is(pg_temp.lee(pg_temp.pide(180500, 'total'), 'shadow')->0->>'why', 'nada_pedido', 'sin nada pedido, un monto suelto no dice nada');
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  (pg_temp.i('52'), pg_temp.t(), pg_temp.i('31'), 'mail', '55001', now() - interval '20 hours', 221000, 'ok');
insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net) values (pg_temp.t(), pg_temp.i('52'), 1, 'D-1', 'Juego de dirección', 5, 7000, 35000);
select is(pg_temp.lee(pg_temp.pide(183000, 'total'), 'shadow', true)->0->>'why', 'nadie_lo_dijo', 'ni uno que nadie escribió');
select is(pg_temp.lee(pg_temp.pide(180500, 'total'))->0->>'did', 'pidio_transferir', 'con un pedido abierto, sí');
select is(pg_temp.se_ve(), '180500 | pedidas 1 | pedido por 221000', 'y se compara con lo que sumaba el pedido');
select is(pg_temp.por_pagar(), 'quote:' || (select id from public.supplier_quotes) || ':pay 180500', 'quien paga ve el monto que pidieron, no el del pedido');
insert into n values ('foto6', pg_temp.dice('813', 'proveedor', 20, 'Imagen recibida', 'image', pg_temp.captura()));
select pg_temp.lee(pg_temp.cotiza('foto6', '700456', jsonb_build_array(pg_temp.linea('D-1', 'JGO DIRECCION', 3, 7000))));
select is(pg_temp.se_ve(), '700456 | 23741 | pedidas 1 | menos 3 de 5 Juego de dirección | pedido por 221000', 'una captura se compara línea a línea, por su código');

-- 10. Quién puede -------------------------------------------------------------------------------------------------------------------
select pg_temp.soy(gen_random_uuid());
select throws_ok($$ select public.supplier_quote_drop_v1(gen_random_uuid()) $$, '42501', null, 'nadie de afuera la saca');
select ok(not has_table_privilege('authenticated', 'public.supplier_quotes', 'select') and not has_table_privilege('anon', 'public.supplier_quotes', 'select')
  and not has_function_privilege('service_role', 'public.supplier_chat_quote_internal(public.supplier_chat_reads,jsonb,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.supplier_quote_drop_v1(uuid,boolean)', 'execute'), 'ni la lee');
select is((select disposition from public.workshop_backup_policy_internal() where table_name = 'supplier_quotes') is not null, true, 'y está en el respaldo');

select * from finish();
rollback;
