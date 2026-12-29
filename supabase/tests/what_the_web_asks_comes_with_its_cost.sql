-- Lo que se pide cotizar en la web llega con su costo de hoy y su plazo de verdad (20261230040000).
begin;
select plan(58);

insert into public.tenants (id, shop_name) values
  ('9f230040-0000-4000-8000-000000000001', 'Cotiza A'),
  ('9f230040-0000-4000-8000-000000000002', 'Cotiza B');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f230040-0001-4000-8000-000000000001', 'cotiza-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f230040-0001-4000-8000-000000000001';
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f230040-0001-4000-8000-000000000001', '9f230040-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  ('9f230040-0002-4000-8000-000000000001', '9f230040-0000-4000-8000-000000000001', 'AliExpress', 'https://www.aliexpress.com/', true),
  ('9f230040-0002-4000-8000-000000000002', '9f230040-0000-4000-8000-000000000001', 'Otro proveedor', 'https://otro.test/', true);
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, is_active, supplier_id, image_url) values
  ('9f230040-0003-4000-8000-000000000001', '9f230040-0000-4000-8000-000000000001', 'Maza Epsilon 32H', 'M-1', 59500, 30000, 19, true, '9f230040-0002-4000-8000-000000000001', 'https://ae01.alicdn.com/kf/maza.jpg'),
  ('9f230040-0003-4000-8000-000000000002', '9f230040-0000-4000-8000-000000000001', 'Neumático 29', 'N-1', 25000, 9000, 19, true, '9f230040-0002-4000-8000-000000000002', null),
  ('9f230040-0003-4000-8000-000000000003', '9f230040-0000-4000-8000-000000000001', 'Volante Epsilon', 'V-1', 40000, 20000, 19, true, '9f230040-0002-4000-8000-000000000001', 'https://ae01.alicdn.com/kf/volante.jpg');
insert into public.customers (id, tenant_id, name, email, is_active) values
  ('9f230040-0004-4000-8000-000000000001', '9f230040-0000-4000-8000-000000000001', 'Rosa Prueba', 'rosa@example.invalid', true);
-- Las campañas y los descuentos de verdad dependen del día en que corre la prueba.
delete from public.aliexpress_sales;

create function pg_temp.pide(p_quote uuid, p_number text, p_products uuid[]) returns uuid language plpgsql as $$
begin
  insert into public.customer_quotes (id, tenant_id, quote_number, status, source, customer_id, customer_name, customer_email, notify_email, notify_whatsapp, request_idempotency_key)
  values (p_quote, '9f230040-0000-4000-8000-000000000001', p_number, 'confirming', 'web', '9f230040-0004-4000-8000-000000000001', 'Rosa Prueba', 'rosa@example.invalid', true, false, gen_random_uuid()::text);
  insert into public.customer_quote_lines (tenant_id, quote_id, line_no, product_id, product_sku, product_name, quantity, stock_at_request, kind_at_request, unit_price_reference)
  select product.tenant_id, p_quote, asked.ordinality::smallint, product.id, product.sku, product.name, 1, 0, 'to_confirm', product.price
    from unnest(p_products) with ordinality asked(id, ordinality) join public.products product on product.id = asked.id;
  return public.customer_quote_prepare_offer_internal(p_quote, 'system', null, null, null);
end;
$$;
create function pg_temp.linea(p_quote uuid, p_no integer) returns public.customer_quote_offer_lines language sql as $$
  select line from public.customer_quote_offer_lines line join public.customer_quote_offers offer on offer.id = line.offer_id
   where offer.quote_id = p_quote and offer.status = 'draft' and line.line_no = p_no
$$;
create function pg_temp.busca() returns text[] language sql as $$
  select array_agg((value ->> 'need') || ' ' || (value ->> 'name') || ' x' || (value ->> 'units'))
    from jsonb_array_elements(public.aliexpress_search_list_internal('9f230040-0000-4000-8000-000000000001'))
$$;
create function pg_temp.pedidas() returns integer language sql as $$
  select count(*)::integer from net.http_request_queue where url like '%/aliexpress-search' and body ->> 'tenant_id' = '9f230040-0000-4000-8000-000000000001'
$$;
create function pg_temp.habiles(p_days integer) returns integer language sql as $$
  select count(*)::integer from generate_series(1, p_days) step
   where public.chile_business_day_internal(public.tenant_business_date('9f230040-0000-4000-8000-000000000001', clock_timestamp()) + step)
$$;

-- El plazo -----------------------------------------------------------------------------
select is((select count(*)::integer from public.supplier_promise_days_internal('9f230040-0000-4000-8000-000000000001', '9f230040-0002-4000-8000-000000000002')), 0,
  'sin historia no se inventa un plazo');
select is((select count(*)::integer from public.supplier_promise_days_internal('9f230040-0000-4000-8000-000000000001', null)), 0, 'ni sin proveedor');
select results_eq($$select lead_min::integer, lead_max::integer from public.supplier_promise_days_internal('9f230040-0000-4000-8000-000000000001', '9f230040-0002-4000-8000-000000000002', 14)$$,
  $$select pg_temp.habiles(14), pg_temp.habiles(16)$$, 'lo que dice la publicación, en días hábiles y con dos días de holgura');
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at)
select ('9f230040-0005-4000-8000-00000000000' || n)::uuid, '9f230040-0000-4000-8000-000000000001', '9f230040-0002-4000-8000-000000000002', 'mail', 'T-' || n, now() - make_interval(days => 40 - n)
  from generate_series(1, 3) n;
insert into public.supplier_order_events (tenant_id, order_id, kind, occurred_at, source_type, source_id)
select '9f230040-0000-4000-8000-000000000001', ('9f230040-0005-4000-8000-00000000000' || n)::uuid, 'delivered',
       now() - make_interval(days => 40 - n) + make_interval(days => (array[4, 6, 9])[n]) - interval '1 hour', 'mail', 'aviso-' || n
  from generate_series(1, 3) n;
select results_eq($$select lead_min::integer, lead_max::integer from public.supplier_promise_days_internal('9f230040-0000-4000-8000-000000000001', '9f230040-0002-4000-8000-000000000002')$$,
  $$select pg_temp.habiles(6), pg_temp.habiles(11)$$, 'con tres llegadas: lo que demora siempre y lo que más ha demorado');

-- Sin la cuenta conectada, como antes ----------------------------------------------------
select isnt(pg_temp.pide('9f230040-0006-4000-8000-000000000009', 'COT-T-9', array['9f230040-0003-4000-8000-000000000001']::uuid[]), null, 'se pide la maza');
select is((select count(*)::integer from public.customer_quote_supplier_tasks where quote_id = '9f230040-0006-4000-8000-000000000009' and status = 'open'), 1,
  'sin conexión queda la tarea de preguntarle');
select is(public.read_web_quotes_on_ali_v1(), 0, 'y no se busca');
update public.customer_quotes set status = 'cancelled', cancelled_at = now() where id = '9f230040-0006-4000-8000-000000000009';

-- Conectada ----------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok(public.store_aliexpress_connection('9f230040-0000-4000-8000-000000000001', '9f230040-0001-4000-8000-000000000001', null,
  'uso-1', now() + interval '30 days', 'renueva-1', now() + interval '60 days', 'compras@example.test', '1'), 'se conecta');
insert into public.company_settings (tenant_id, key, value) values ('9f230040-0000-4000-8000-000000000001', 'aliexpress_finds_mode', 'on');
select is(public.aliexpress_reads_alone_internal('9f230040-0000-4000-8000-000000000001'), true, 'el taller lee AliExpress solo');
select is(public.aliexpress_reads_alone_internal('9f230040-0000-4000-8000-000000000002'), false, 'otro taller no');

select isnt(pg_temp.pide('9f230040-0006-4000-8000-000000000001', 'COT-T-1',
  array['9f230040-0003-4000-8000-000000000001', '9f230040-0003-4000-8000-000000000002']::uuid[]), null, 'una maza y un neumático');
select results_eq($$select supplier_id from public.customer_quote_supplier_tasks where quote_id = '9f230040-0006-4000-8000-000000000001' and status = 'open'$$,
  $$values ('9f230040-0002-4000-8000-000000000002'::uuid)$$, 'se le escribe sólo al que tiene a quién escribirle');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 2)).lead_days_min::integer, pg_temp.habiles(6), 'la línea trae el plazo de su proveedor');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).lead_days_min, null, 'la de AliExpress espera su lectura');
select is(pg_temp.pedidas(), 0, 'pedirla no hace esperar al cliente por una lectura');
select is(public.read_web_quotes_on_ali_v1(), 1, 'la busca la pasada de las cotizaciones');
select is(pg_temp.pedidas(), 1, 'por la vía oficial');
select is(public.read_web_quotes_on_ali_v1(), 0, 'y no dos veces a la vez');
select is(pg_temp.busca(), array['web Maza Epsilon 32H x1'], 'la maza, aunque el taller no la tenga por reponer; el neumático no');

-- En la lista se ve que falta saber de dos, aunque sólo a uno se le escriba (20261230060000).
create function pg_temp.lista(p_number text) returns jsonb language sql as $$
  select value from jsonb_array_elements(public.customer_quote_inbox_v1('9f230040-0000-4000-8000-000000000001') -> 'quotes') where value ->> 'number' = p_number
$$;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f230040-0001-4000-8000-000000000001"}', true);
select is((pg_temp.lista('COT-T-1') ->> 'openTasks')::integer, 2, 'la lista cuenta a los dos proveedores');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);

-- Va antes que lo que falta en el taller.
insert into public.stock_needs (tenant_id, need_key, label, family) values ('9f230040-0000-4000-8000-000000000001', 'volante:32', 'Volante 32', 'Transmisión');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  ('9f230040-0000-4000-8000-000000000001', '9f230040-0003-4000-8000-000000000003', 'volante:32', 20, '2026-09-28', 20000, '9f230040-0002-4000-8000-000000000001');
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id) values
  ('9f230040-0000-4000-8000-000000000001', 'n1', 1, 'need', '9f230040-0002-4000-8000-000000000001', 'volante:32', '9f230040-0003-4000-8000-000000000003', 10, '9f230040-0001-4000-8000-000000000001');
select is(pg_temp.busca(), array['web Maza Epsilon 32H x1', 'volante:32 Volante Epsilon x10'], 'lo que espera un cliente va primero');

-- Lo encontrado --------------------------------------------------------------------------
update public.aliexpress_reads set search_run_id = '9f230040-0008-4000-8000-000000000001' where tenant_id = '9f230040-0000-4000-8000-000000000001';
create function pg_temp.guarda(p_run uuid, p_product uuid, p_finds jsonb, p_quotes jsonb, p_end boolean) returns boolean language sql as $$
  select public.save_aliexpress_search('9f230040-0000-4000-8000-000000000001', p_run, p_product, 5, p_finds, p_quotes, 'claude-x', null, p_end)
$$;
select ok(pg_temp.guarda('9f230040-0008-4000-8000-000000000001', '9f230040-0003-4000-8000-000000000001',
  '[{"item_id":"1005000000000021","sku_id":"1","verdict":"same","units":1,"reviews":300,"sold":900,"seen":"a"},
    {"item_id":"1005000000000022","sku_id":"2","verdict":"same","units":1,"reviews":300,"sold":900,"seen":"b"},
    {"item_id":"1005000000000023","sku_id":"3","verdict":"same","units":1,"reviews":300,"sold":900,"seen":"c"},
    {"item_id":"1005000000000024","sku_id":"4","verdict":"unsure","units":1,"reviews":300,"sold":900,"seen":"d"}]',
  '[{"item_id":"1005000000000021","sku_id":"1","packs":1,"state":"ok","title":"Maza","variant":"Trasera 32H","currency":"CLP","price":39000,"price_has_tax":true,"stock":9,"shipping":0,"shipping_has_tax":true,"days_min":9,"days_max":14,"rating":4.9,"sold":"900","store":"Tienda Uno","others":[]},
    {"item_id":"1005000000000022","sku_id":"2","packs":1,"state":"ok","title":"Maza","variant":"Trasera 32H","currency":"CLP","price":35000,"price_has_tax":true,"stock":9,"shipping":8000,"shipping_has_tax":true,"days_min":9,"days_max":14,"rating":4.7,"sold":"900","store":"Tienda Dos","others":[]},
    {"item_id":"1005000000000023","sku_id":"3","packs":1,"state":"ok","title":"Maza","variant":"Trasera 32H","currency":"CLP","price":20000,"price_has_tax":true,"stock":0,"shipping":0,"shipping_has_tax":true,"days_min":9,"days_max":14,"rating":4.9,"sold":"900","store":"Sin stock","others":[]},
    {"item_id":"1005000000000024","sku_id":"4","packs":1,"state":"ok","title":"Maza","variant":"Trasera","currency":"CLP","price":10000,"price_has_tax":true,"stock":9,"shipping":0,"shipping_has_tax":true,"days_min":9,"days_max":14,"rating":4.9,"sold":"900","store":"En duda","others":[]}]',
  false), 'se guarda lo que salió');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).unit_cost_net, null, 'mientras busca no se escribe nada');

-- Otro cliente pide un volante mientras se busca.
select isnt(pg_temp.pide('9f230040-0006-4000-8000-000000000002', 'COT-T-2', array['9f230040-0003-4000-8000-000000000003']::uuid[]), null, 'otra cotización al mismo tiempo');
select ok(pg_temp.guarda('9f230040-0008-4000-8000-000000000001', null, '[]', '[]', true), 'al terminar');

select is(to_jsonb(pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)) ->> 'unit_cost_net', '39000.00', 'el costo es el de la que sale menos puesta en el taller: ni la del envío caro, ni la agotada, ni la dudosa');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).supplier_offer ->> 'item_id', '1005000000000021', 'y se sabe cuál es');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).staff_note,
  'AliExpress ' || to_char(public.tenant_business_date('9f230040-0000-4000-8000-000000000001', clock_timestamp()), 'DD-MM')
    || ': $39.000 con envío · Trasera 32H · Tienda Uno 4,9 · quedan 9 · a $59.500 deja $11.000', 'con lo que deja al precio publicado, sin el IVA');
select results_eq($$select (pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).lead_days_min::integer, (pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).lead_days_max::integer$$,
  $$select pg_temp.habiles(14), pg_temp.habiles(16)$$, 'y el plazo que da la publicación');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).availability, 'pending', 'sigue por confirmar');
select is((select status from public.customer_quotes where id = '9f230040-0006-4000-8000-000000000001'), 'confirming', 'y nada le llegó al cliente');
select is((select count(*)::integer from public.customer_quote_messages where quote_id = '9f230040-0006-4000-8000-000000000001' and kind = 'offer'), 0, 'ni un mensaje');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 2)).unit_cost_net, null, 'lo del otro proveedor no se toca');
select ok(not pg_temp.busca() @> array['web Maza Epsilon 32H x1'], 'lo ya buscado no se busca de nuevo');

-- Se lee cada día mientras espera.
create function pg_temp.lee() returns text[] language sql as $$
  select array_agg(value ->> 'item_id' order by value ->> 'item_id')
    from jsonb_array_elements(public.aliexpress_reading_list_internal('9f230040-0000-4000-8000-000000000001') -> 'variants')
$$;
select is(pg_temp.lee(), array['1005000000000021', '1005000000000022', '1005000000000023'], 'el precio se lee cada madrugada; el de la dudosa no');
update public.aliexpress_quotes set price = 41000 where item_id = '1005000000000021';
update public.aliexpress_reads set run_id = '9f230040-0008-4000-8000-000000000002' where tenant_id = '9f230040-0000-4000-8000-000000000001';
select ok(public.store_aliexpress_reading('9f230040-0000-4000-8000-000000000001', '9f230040-0008-4000-8000-000000000002', '[]', '[]', true, null), 'al terminar esa lectura');
select matches((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).staff_note, '\$41\.000 con envío .* deja \$9\.000$', 'la línea dice el de hoy');

-- Lo que escribió una persona se queda.
update public.customer_quote_offer_lines set staff_note = 'Preguntar por el color' where id = (pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).id;
update public.aliexpress_quotes set price = 42000 where item_id = '1005000000000021';
select is(public.customer_quote_price_ali_lines_internal('9f230040-0000-4000-8000-000000000001'), 1, 'otra pasada');
select is((pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).staff_note, 'Preguntar por el color', 'no borra la nota');
select is(to_jsonb(pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)) ->> 'unit_cost_net', '42000.00', 'y el costo sí se pone al día');

-- Lo que no aparece se dice.
update public.aliexpress_reads set search_run_id = '9f230040-0008-4000-8000-000000000003' where tenant_id = '9f230040-0000-4000-8000-000000000001';
select ok(pg_temp.guarda('9f230040-0008-4000-8000-000000000003', '9f230040-0003-4000-8000-000000000003', '[]', '[]', true), 'del volante no sale nada');
select matches((pg_temp.linea('9f230040-0006-4000-8000-000000000002', 1)).staff_note, '^AliExpress \d\d-\d\d: la misma no aparece$', 'y la línea lo dice');

-- Confirmada, ya no cambia sola; y el cliente no ve nada de esto.
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f230040-0001-4000-8000-000000000001"}', true);
select ok(public.customer_quote_confirm_line_v1('9f230040-0000-4000-8000-000000000001', (pg_temp.linea('9f230040-0006-4000-8000-000000000001', 1)).id,
  '{"availability":"on_order","lead_days_min":8,"lead_days_max":12,"unit_cost_net":42000,"customer_note":"Es el modelo de la foto","staff_note":"interna"}') is not null, 'una persona confirma');
select ok(public.customer_quote_confirm_line_v1('9f230040-0000-4000-8000-000000000001', (pg_temp.linea('9f230040-0006-4000-8000-000000000001', 2)).id,
  '{"availability":"unavailable"}') is not null, 'y dice que del neumático no hay');
select is((pg_temp.lista('COT-T-1') ->> 'openTasks')::integer, 0, 'con todo contestado está lista');
select is((pg_temp.lista('COT-T-2') ->> 'openTasks')::integer, 1, 'la que sólo espera a AliExpress no');
select ok((pg_temp.lista('COT-T-2') ->> 'nextDueAt')::timestamptz > now(), 'y tiene su plazo');
select is(public.customer_quote_price_ali_lines_internal('9f230040-0000-4000-8000-000000000001'), 0, 'lo confirmado no se vuelve a escribir');
select ok(public.customer_quote_send_offer_v1('9f230040-0000-4000-8000-000000000001', '9f230040-0006-4000-8000-000000000001', gen_random_uuid(), null) is not null, 'y la manda');
select ok((select shown::text like '%Es el modelo de la foto%' and shown::text not like '%Tienda Uno%' and shown::text not like '%42000%' and shown::text not like '%interna%'
             from (select public.customer_quote_public_projection_internal('9f230040-0006-4000-8000-000000000001') as shown) page),
  'el cliente lee su nota y no el costo, la tienda ni la nota interna');
select ok(not coalesce(pg_temp.lee(), array[]::text[]) && array['1005000000000021', '1005000000000022'], 'y su precio ya no se lee cada día');

-- La pide un cliente de la tienda, que no es del taller ----------------------------------
select set_config('request.jwt.claims', '{}', true);
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f230040-0001-4000-8000-000000000003', 'rosa@example.invalid', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f230040-0001-4000-8000-000000000003';
update public.customers set auth_user_id = '9f230040-0001-4000-8000-000000000003', phone = '9 1234 5678' where id = '9f230040-0004-4000-8000-000000000001';
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service, is_active, is_published, show_on_website, supplier_id, image_url) values
  ('9f230040-0003-4000-8000-000000000004', '9f230040-0000-4000-8000-000000000001', 'Maza Epsilon 36H', 'M-2', 59500, 30000, 19, 'product', false, true, true, true, '9f230040-0002-4000-8000-000000000001', 'https://ae01.alicdn.com/kf/maza36.jpg'),
  ('9f230040-0003-4000-8000-000000000005', '9f230040-0000-4000-8000-000000000001', 'Neumático 27.5', 'N-2', 25000, 9000, 19, 'product', false, true, true, true, '9f230040-0002-4000-8000-000000000002', null);
insert into public.product_on_order_terms (product_id, tenant_id, supplier_id, is_active, quote_when_sold_out) values
  ('9f230040-0003-4000-8000-000000000004', '9f230040-0000-4000-8000-000000000001', null, false, true),
  ('9f230040-0003-4000-8000-000000000005', '9f230040-0000-4000-8000-000000000001', null, false, true);
create temporary table antes on commit drop as select pg_temp.pedidas() as n;
create temporary table pedida (r jsonb) on commit drop;
grant all on pedida to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"9f230040-0001-4000-8000-000000000003","role":"authenticated"}', true);
select lives_ok($$insert into pedida select public.request_public_customer_quote_v1('9f230040-0000-4000-8000-000000000001',
  '{"request_idempotency_key":"9f230040-0009-4000-8000-000000000001","notify_email":true,"notify_whatsapp":false,
    "items":[{"product_id":"9f230040-0003-4000-8000-000000000004","quantity":1},{"product_id":"9f230040-0003-4000-8000-000000000005","quantity":2}]}')$$,
  'desde su cuenta');
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is((select r ->> 'replay' from pedida), 'false', 'entra');
select is((select count(*)::integer from public.customer_quote_supplier_tasks task where task.quote_id = (select (r ->> 'quote_id')::uuid from pedida) and task.status = 'open'), 1,
  'con la tarea del que tiene a quién escribirle');
select is((pg_temp.linea((select (r ->> 'quote_id')::uuid from pedida), 2)).lead_days_max::integer, pg_temp.habiles(11), 'el plazo de su proveedor');
update public.aliexpress_reads set search_asked_at = now() - interval '5 minutes' where tenant_id = '9f230040-0000-4000-8000-000000000001';
select is(public.read_web_quotes_on_ali_v1(), 1, 'y lo de AliExpress lo busca la pasada');
select is(pg_temp.pedidas(), (select n + 1 from antes), 'una vez');
select ok(pg_temp.busca() @> array['web Maza Epsilon 36H x1'], 'por ese producto');

select * from finish();
rollback;
