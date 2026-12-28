-- Lo que se compra por primera vez en AliExpress llega con su producto
-- (20261228230000). Datos sintéticos, con rollback.
--   * Se pregunta una vez por variante, con los productos vivos del taller.
--   * Lo seguro queda puesto y por confirmar; lo dudoso se ofrece primero.
--   * No enseña la variante hasta que una persona lo confirma.
--   * La compra registrada a mano aprende sólo si el producto está en su factura.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'a12e0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n text) returns uuid language sql immutable as $$ select ('a12e0000-0000-4000-8000-0000000001' || n)::uuid $$;
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('a12e0000-0000-4000-8000-0000000003' || n)::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{"role":"service_role"}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.t(), 'Taller Nombre', 'nombre-ali@example.invalid', 'America/Santiago', true),
  ('a12e0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-nombre@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('a12e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-nombre@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'a12e0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values ('a12e0000-0000-4000-8000-000000000091', pg_temp.t(), 'admin', '{}', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values
  (pg_temp.t(), 'enforce', now(), 'a12e0000-0000-4000-8000-000000000091') on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.suppliers (id, tenant_id, name, website, is_active) values (pg_temp.s('01'), pg_temp.t(), 'AliExpress', 'https://www.aliexpress.com/', true);
insert into public.products (id, tenant_id, name, website_name, brand, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.p('21'), pg_temp.t(), 'FRENO DEL', 'Freno Epsilon delantero', 'Epsilon', 'NO-21', 45000, 19000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 1, 1),
  (pg_temp.p('22'), pg_temp.t(), 'FRENO TRAS', 'Freno Epsilon trasero', 'Epsilon', 'NO-22', 45000, 19000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('23'), pg_temp.t(), 'JUEGO DIRECCION 44/44', null, null, 'NO-23', 25000, 7000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('24'), pg_temp.t(), 'JUEGO VIEJO', null, null, 'NO-24', 25000, 7000, 19, 'product', 'inventory', false, true, false, false, pg_temp.s('01'), 0, 0),
  (pg_temp.p('25'), pg_temp.t(), 'MANTENCION', null, null, 'NO-25', 25000, 0, 19, 'service', 'inventory', true, false, false, true, null, 0, 0);
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service, is_active) values
  (pg_temp.p('29'), 'a12e0000-0000-4000-8000-000000000002', 'Freno de otro taller', 'AJENO', 1, 1, 19, 'product', false, true);

select pg_temp.entra(null);
select ok(public.store_aliexpress_connection(pg_temp.t(), 'a12e0000-0000-4000-8000-000000000091', null, 'uso', now() + interval '30 days', 'renueva', now() + interval '60 days', 'compras@example.test', '7000005678'), 'se conecta la cuenta');

create function pg_temp.guarda(p_orders jsonb) returns boolean language plpgsql as $$
declare v_run uuid := gen_random_uuid();
begin
  insert into public.aliexpress_reads (tenant_id, run_id, asked_at) values (pg_temp.t(), v_run, now() - interval '5 minutes')
  on conflict (tenant_id) do update set run_id = excluded.run_id, asked_at = excluded.asked_at;
  return public.store_aliexpress_reading(pg_temp.t(), v_run, '[]', p_orders, true, null);
end $$;
create function pg_temp.pedido(p_id text, p_days integer, p_total numeric, p_lines jsonb, p_more jsonb default '{}') returns jsonb language sql immutable as $$
  select jsonb_build_object('order_id', p_id, 'family', true, 'status', 'WAIT_BUYER_ACCEPT_GOODS', 'logistics_status', 'SELLER_SEND_GOODS',
    'created_text', to_char((now() - make_interval(days => p_days)) at time zone 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI:SS'),
    'paid_text', to_char((now() - make_interval(days => p_days)) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS".5Z"'), 'currency', 'CLP', 'total', p_total, 'store', 'Tienda', 'lines', p_lines, 'packages', '[]'::jsonb) || p_more $$;
create function pg_temp.lineas(p_days integer) returns text[] language sql stable as $$
  select array_agg(coalesce((select sku from public.products p where p.id = l.product_id), '?') || case when l.source ? 'guess' then '~' else '' end || ' ' || l.quantity::integer || ' = ' || l.line_net::integer order by l.line_no)
    from public.supplier_order_lines l join public.supplier_orders so on so.id = l.order_id
   where so.tenant_id = pg_temp.t() and so.ordered_at between now() - make_interval(days => p_days + 1) and now() - make_interval(days => p_days - 1) $$;

-- 1. Qué falta reconocer -----------------------------------------------------------

select is(public.aliexpress_items_to_name_internal(pg_temp.t()), null, 'sin compras no hay qué preguntar');
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000015678', 10, 39000, '[{"item_id":"1005000000000021","sku_id":"211","name":"Hydraulic brake set","title":"Frenos","variant":"LF RR","packs":1,"paid":39000,"photo_url":"https://ae01.alicdn.com/kf/a.jpg"}]'),
  pg_temp.pedido('8300000000025678', 10, 14000, '[{"item_id":"1005000000000022","sku_id":"221","name":"Headset","title":"Auriculares","variant":"4444S","packs":2,"paid":14000}]'),
  pg_temp.pedido('8300000000035678', 10, 8000, '[{"item_id":"1005000000000023","sku_id":"231","name":"Brake pads","title":"Pastillas","variant":"MS","packs":2,"paid":8000}]'))), 'llega una compra con tres cosas nuevas');
select is(pg_temp.lineas(10), array['? 1 = 39000', '? 2 = 14000', '? 2 = 8000'], 'nadie sabe qué son');

create temporary table pregunta on commit drop as select public.aliexpress_items_to_name_internal(pg_temp.t()) as r;
select is((select r #> '{items,0}' from pregunta),
  '{"item_id":"1005000000000021","sku_id":"211","variant":"LF RR","photo":"https://ae01.alicdn.com/kf/a.jpg","price":39000,"title":"Frenos","name":"Hydraulic brake set"}'::jsonb, 'se pregunta con su foto, su variante y su precio');
select is((select jsonb_array_length(r -> 'items') from pregunta), 3, 'las tres juntas');
select is((select r #> '{items,1,price}' from pregunta), '7000'::jsonb, 'el precio es el de cada paquete');
select is((select jsonb_path_query_array(r, '$.catalog[*].name') from pregunta), '["Freno Epsilon delantero", "Freno Epsilon trasero", "JUEGO DIRECCION 44/44"]'::jsonb,
  'entre los productos vivos de este taller, sin servicios');
select is((select tries from public.aliexpress_item_names where tenant_id = pg_temp.t() and item_id = '1005000000000021'), 1, 'queda anotado que se preguntó');

-- 2. Lo que contesta ---------------------------------------------------------------

select is(public.save_aliexpress_item_names(pg_temp.t(), 'claude-prueba', jsonb_build_array(
  jsonb_build_object('item_id', '1005000000000021', 'sku_id', '211', 'name', 'Freno Epsilon delantero y trasero', 'units', 1, 'sure', true,
    'products', jsonb_build_array(jsonb_build_object('id', pg_temp.p('21'), 'units', 1), jsonb_build_object('id', pg_temp.p('22'), 'units', 1))),
  jsonb_build_object('item_id', '1005000000000022', 'sku_id', '221', 'name', 'Juego de dirección 44/44', 'units', 1, 'sure', false,
    'products', jsonb_build_array(jsonb_build_object('id', pg_temp.p('23'), 'units', 1))),
  jsonb_build_object('item_id', '1005000000000023', 'sku_id', '231', 'name', '  Pastillas  MS ', 'units', 4, 'sure', true, 'products', '[]'::jsonb))), 3, 'se guardan las tres');
select is(pg_temp.lineas(10), array['NO-21~ 1 = 19500', 'NO-22~ 1 = 19500', '? 2 = 14000', '? 8 = 8000'],
  'lo seguro queda puesto por confirmar; lo dudoso no; y lo que no existe ya trae sus unidades');
select is(public.aliexpress_items_to_name_internal(pg_temp.t()), null, 'no se vuelve a preguntar');
select is(public.aliexpress_names_apply_internal(pg_temp.t()), 0, 'ni se vuelve a escribir');
select is((select sum(l.line_net) from public.supplier_order_lines l where l.tenant_id = pg_temp.t()), 61000::numeric, 'la compra suma lo mismo');
select is((select sum(quantity)::integer from public.supplier_incoming_lines_internal(pg_temp.t()) where product_id = pg_temp.p('22')), 1, 'lo reconocido ya cuenta como en camino');
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000021', '211'), null, 'pero todavía no enseña qué es esa variante');

-- 3. La caja -----------------------------------------------------------------------

create function pg_temp.compra() returns uuid language sql stable as $$
  select so.id from public.supplier_orders so where so.tenant_id = pg_temp.t() and so.ordered_at between now() - interval '11 days' and now() - interval '9 days' $$;
create function pg_temp.linea(p_item text, p_sku text default null) returns jsonb language sql stable as $$
  select l from jsonb_array_elements(public.supplier_order_box_v1(pg_temp.compra()) -> 'lines') l
   where l ->> 'pack' like '%' || p_item || '%' and (p_sku is null or l #>> '{product,sku}' = p_sku) $$;
select pg_temp.entra('a12e0000-0000-4000-8000-000000000091');
select is(pg_temp.linea('1005000000000021', 'NO-21') -> 'guess', 'true'::jsonb, 'lo que puso Claude viene por confirmar');
select is((select (l ->> 'name') || ' / ' || (l #>> '{candidates,0,sku}') || ' / ' || coalesce(l ->> 'guess', 'no') from pg_temp.linea('1005000000000022') l),
  'Juego de dirección 44/44 / NO-23 / no', 'lo dudoso trae su nombre y se ofrece primero');
select is((select (l ->> 'name') || ' ' || (l ->> 'units') || ' x ' || (l ->> 'quantity') from pg_temp.linea('1005000000000023') l), 'Pastillas  MS 4 x 8', 'lo nuevo trae con qué nombre crearlo');
select is(public.supplier_orders_in_transit_v1() #>> '{orders,0,arrival,on}',
  (public.supplier_order_arrival_internal((select so from public.supplier_orders so where so.id = pg_temp.compra())) ->> 'on'), 'lo que viene dice cuándo llega');

select is(public.supplier_order_box_v1(pg_temp.compra()) #>> '{arrival,on}', public.supplier_orders_in_transit_v1() #>> '{orders,0,arrival,on}', 'y la caja también');

select lives_ok(format($$select public.supplier_order_pack_v1(%L, '[{"product":"%s","units":1}]')$$, pg_temp.linea('1005000000000022') ->> 'id', pg_temp.p('23')), 'una persona elige el dudoso');
select pg_temp.entra(null);
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000022', '221') #>> '{0,product}', pg_temp.p('23')::text, 'y eso sí queda aprendido');

-- 4. La misma variante otra vez, antes de abrir la primera -------------------------

select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000045678', 5, 78000, '[{"item_id":"1005000000000021","sku_id":"211","name":"Hydraulic brake set","title":"Frenos","variant":"LF RR","packs":2,"paid":78000}]'),
  pg_temp.pedido('8300000000055678', 5, 7000, '[{"item_id":"1005000000000023","sku_id":"231","name":"Brake pads","title":"Pastillas","variant":"MS","packs":1,"paid":7000}]'))), 'se compra de nuevo');
select is(pg_temp.lineas(5), array['NO-21~ 2 = 39000', 'NO-22~ 2 = 39000', '? 4 = 7000'], 'se propone lo mismo sin preguntar otra vez');
select is(public.aliexpress_items_to_name_internal(pg_temp.t()), null, 'ni con lo que no existe');

-- 5. Confirmar ---------------------------------------------------------------------

select pg_temp.entra('a12e0000-0000-4000-8000-000000000091');
select lives_ok(format($$select public.supplier_order_pack_v1(%L, '[{"product":"%s","units":4}]')$$, pg_temp.linea('1005000000000023') ->> 'id', pg_temp.p('23')), 'se dice qué es lo nuevo');
select lives_ok($$select public.supplier_order_receive_v1(pg_temp.compra(),
  (select jsonb_agg(jsonb_build_object('line', l ->> 'id', 'charged', (l ->> 'quantity')::integer, 'arrived', (l ->> 'quantity')::integer, 'product', l #>> '{product,id}'))
     from jsonb_array_elements(public.supplier_order_box_v1(pg_temp.compra()) -> 'lines') l), '{"number":"NOMBRE-1"}')$$, 'y se ingresa la caja');
select pg_temp.entra(null);
select is(pg_temp.lineas(10), array['NO-21 1 = 19500', 'NO-22 1 = 19500', 'NO-23 2 = 14000', 'NO-23 8 = 8000'], 'ingresarla es confirmarlo');
select is((select jsonb_path_query_array(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000021', '211'), '$[*].share')), '[0.500000, 0.500000]'::jsonb, 'y la variante queda aprendida con sus dos productos');

-- 6. La que se registró a mano -----------------------------------------------------

set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, total, paid_amount, tax_treatment, items) values
  ('a12e0000-0000-4000-8000-0000000005f1', pg_temp.t(), 'NOMBRE-2', pg_temp.s('01'), 'AliExpress', now() - interval '60 days', 'paid', 30000, 30000, 30000, 30000, 'no_tax',
   '[{"product_name":"x","source_order_numbers":["8300000000905678","8300000000915678"]}]');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  (pg_temp.t(), 'a12e0000-0000-4000-8000-0000000005f1', 1, pg_temp.p('21'), 'Freno', 1, 20000, 20000);
set local session_replication_role = origin;
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000905678', 60, 20000, '[{"item_id":"1005000000000031","sku_id":"311","title":"Freno","packs":1,"paid":20000}]'),
  pg_temp.pedido('8300000000915678', 60, 10000, '[{"item_id":"1005000000000032","sku_id":"321","title":"Otra cosa","packs":1,"paid":10000}]'))), 'se leen los pedidos de una compra vieja');
select is(jsonb_array_length(public.aliexpress_items_to_name_internal(pg_temp.t()) -> 'items'), 2, 'también se pregunta por ella');
select is(jsonb_array_length((select r -> 'known' from (select public.aliexpress_items_to_name_internal(pg_temp.t()) as r) x)), 3, 'contando cómo recibió el taller las demás');
select is(public.save_aliexpress_item_names(pg_temp.t(), 'claude-prueba', jsonb_build_array(
  jsonb_build_object('item_id', '1005000000000031', 'sku_id', '311', 'name', 'Freno delantero', 'units', 1, 'sure', false, 'products', jsonb_build_array(jsonb_build_object('id', pg_temp.p('21'), 'units', 1))),
  jsonb_build_object('item_id', '1005000000000032', 'sku_id', '321', 'name', 'Juego de dirección', 'units', 1, 'sure', true, 'products', jsonb_build_array(jsonb_build_object('id', pg_temp.p('23'), 'units', 1))))), 1, 'uno está en la factura');
select is(pg_temp.lineas(60), array['? 1 = 10000', 'NO-21 1 = 20000'], 'ése se aprende; el que no está en ella no se adivina');

-- 7. Lo que no se acepta -----------------------------------------------------------

select ok(pg_temp.guarda(jsonb_build_array(pg_temp.pedido('8300000000065678', 3, 5000,
  '[{"item_id":"1005000000000041","sku_id":"411","title":"Freno","packs":1,"paid":2500},{"item_id":"1005000000000042","title":"Sin variante","packs":1,"paid":2500}]'))), 'otra compra');
select is((select array_agg(e ->> 'sku_id' order by e ->> 'item_id') from jsonb_array_elements(public.aliexpress_items_to_name_internal(pg_temp.t()) -> 'items') e), array['411', ''], 'una publicación sin variantes también se pregunta');
select public.save_aliexpress_item_names(pg_temp.t(), 'claude-prueba', jsonb_build_array(
  jsonb_build_object('item_id', '1005000000000041', 'sku_id', '411', 'name', 'Freno', 'units', 1, 'sure', true, 'products', jsonb_build_array(jsonb_build_object('id', pg_temp.p('29'), 'units', 1))),
  jsonb_build_object('item_id', '1005000000000042', 'sku_id', '', 'name', '', 'units', 1, 'sure', true, 'products', '[]'::jsonb)));
select is((select sure::text || ' ' || parts::text from public.aliexpress_item_names where tenant_id = pg_temp.t() and item_id = '1005000000000041'), 'false []', 'un producto de otro taller no entra');
select is(jsonb_array_length(public.aliexpress_items_to_name_internal(pg_temp.t()) -> 'items'), 1, 'lo que quedó sin nombre se pregunta de nuevo');
select is(jsonb_array_length(public.aliexpress_items_to_name_internal(pg_temp.t()) -> 'items'), 1, 'hasta tres veces');
select is(public.aliexpress_items_to_name_internal(pg_temp.t()), null, 'y después lo elige una persona');

-- 8. Lo que se abre en el navegador -------------------------------------------------

insert into public.aliexpress_orders (tenant_id, order_id, noted_by) values (pg_temp.t(), '8300000000075678', 'browser'), (pg_temp.t(), '8300000000085678', 'browser');
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000075678', 90, 5000, '[{"item_id":"1005000000000051","sku_id":"511","title":"Viejo","packs":1,"paid":5000}]'),
  pg_temp.pedido('8300000000085678', 20, 6000, '[{"item_id":"1005000000000052","sku_id":"521","title":"Reciente","packs":1,"paid":6000}]'))), 'se abren dos pedidos');
select is(pg_temp.lineas(90), null, 'el de hace meses no vuelve a entrar');
select is(pg_temp.lineas(20), array['? 1 = 6000'], 'el reciente sí');

-- 9. Quién puede -------------------------------------------------------------------

select is((select count(*)::integer from pg_proc p cross join unnest(array['anon', 'authenticated']) r
   where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
     and p.proname in ('aliexpress_items_to_name_internal', 'aliexpress_names_apply_internal', 'save_aliexpress_item_names', 'aliexpress_order_lines_internal', 'supplier_line_options_internal',
                       'aliexpress_line_parts_internal', 'supplier_orders_in_transit_internal')), 0, 'nada de esto lo llama una persona');
select ok(not has_table_privilege('authenticated', 'public.aliexpress_item_names', 'select') and not has_table_privilege('anon', 'public.aliexpress_item_names', 'select'), 'ni lee la tabla');

select * from finish();
rollback;
