-- Se compara cada marca que calza (20270102100000). Datos inventados, con rollback.
--   * Gana la que pesa menos por unidad que se alcanza a vender; pocas reseñas, una tienda floja o menos calidad pesan.
--   * Sola entra la marca que el taller vende en ese concepto, o la que una persona aceptó.
--   * En sombra nada cambia. Encendido, cambia la de siempre sólo si se nota.
--   * Al comprar otra marca entra ese producto y no el de siempre.
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270102-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.i(1), 'Taller Marcas', 'marcas@example.invalid', 'America/Santiago', true), (pg_temp.i(2), 'Taller Vecino', 'vecino@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true);
insert into public.product_brands (id, tenant_id, name, is_active) values (pg_temp.i(11), pg_temp.i(1), 'Alfa', true), (pg_temp.i(12), pg_temp.i(1), 'Beta', true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, brand_id) values
  (pg_temp.i(31), pg_temp.i(1), 'Pastillas Alfa', 'P-1', 0, 0, 8000, 1500, true, false, pg_temp.i(21), pg_temp.i(11)),
  (pg_temp.i(32), pg_temp.i(1), 'Pastillas Beta', 'P-2', 0, 0, 8000, 1400, true, false, pg_temp.i(21), pg_temp.i(12));
insert into public.part_grades (tenant_id, kind, brand_id, grade, reason, source) values
  (pg_temp.i(1), 'pastillas', pg_temp.i(11), 3.5, 'buena', 'claude'), (pg_temp.i(1), 'pastillas', pg_temp.i(12), 3.0, 'cumple', 'claude');
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'pastillas:z1', 'Pastillas Z1', 'Frenos', false, 62, 16, 12, 'always', 1.2, 1.2, 1.2);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(31), 'pastillas:z1', 55, current_date - 90, 1500, pg_temp.i(21)), (pg_temp.i(1), pg_temp.i(32), 'pastillas:z1', 2, null, null, pg_temp.i(21));
-- La de siempre, confirmada por una persona: 4 pares a $7.140.
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen, confirmed, confirmed_at) values
  (pg_temp.i(1), pg_temp.i(31), '100', '11', 'same', 4, 74, 108, 'a', true, now());
insert into public.purchase_options (tenant_id, need_key, item_id, sku_id, fits, why, units, brand, product_id, grade, reviews, sold, seen) values
  (pg_temp.i(1), 'pastillas:z1', '100', '11', 'yes', null, 4, 'ALFA', pg_temp.i(31), 3.5, 74, 108, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '200', '21', 'yes', null, 10, 'Beta', pg_temp.i(32), 3, 2591, 5000, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '300', '31', 'yes', null, 10, 'Gama', null, 4, 900, 5000, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '400', '41', 'doubt', 'compuesto', 10, 'Beta', null, 3, 900, 5000, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '500', '', 'no', 'es para otro freno', 1, null, null, null, 9, 30, 'a');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping, shipping_has_tax, free_over, stock, rating, sold, store, store_id, reviews, described, days_min, days_max, read_at) values
  (pg_temp.i(1), '100', '11', 2, 'ok', 'CLP', 6000, false, 2700, true, 9000, 60, 4.9, '108', 'Tienda Alfa', 'a1', 74, 4.8, 9, 14, now()),
  (pg_temp.i(1), '200', '21', 1, 'ok', 'CLP', 12000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda Beta', 'b1', 2591, 4.8, 9, 14, now()),
  (pg_temp.i(1), '300', '31', 1, 'ok', 'CLP', 9000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda Gama', 'g1', 900, 4.8, 9, 14, now()),
  (pg_temp.i(1), '400', '41', 1, 'ok', 'CLP', 8000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda Beta', 'b1', 900, 4.8, 9, 14, now());
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.i(1), 'stock_forecast_mode', 'on'), (pg_temp.i(1), 'aliexpress_prices_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_mode', 'on'),
  (pg_temp.i(1), 'aliexpress_finds_count', 'on'), (pg_temp.i(1), 'purchase_concepts_mode', 'shadow');
set local session_replication_role = origin;

create function pg_temp.orden() returns text language sql as $$
  select string_agg(o.item_id || case when o.trusted then '*' else '' end, ' ' order by o.place) from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o $$;
create function pg_temp.compra() returns text language sql as $$
  select concat_ws(' ', o.offer ->> 'item_id', o.offer ->> 'units', o.offer ->> 'list_cost', o.offer ->> 'pack_cost', o.offer ->> 'brand', 'antes ' || (o.offer #>> '{usual,item_id}'))
    from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(31) $$;
create function pg_temp.como(p_user integer) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.i(p_user), 'role', 'authenticated', 'tenant_id', pg_temp.i(1))::text, true);
end $$;

-- 1. Cuánto pesa cada una ----------------------------------------------------------

select is(array[public.purchase_worry_internal(4.8, 300, 4.8, 0, 3, 3) < public.purchase_worry_internal(4.9, 9, 4.8, 0, 3, 3),
                public.purchase_worry_internal(4.8, 300, 4.3, 0, 3, 3) > public.purchase_worry_internal(4.8, 300, 4.8, 0, 3, 3),
                public.purchase_worry_internal(4.8, 300, 4.8, 8, 3, 3) < public.purchase_worry_internal(4.8, 300, 4.8, 0, 3, 3),
                public.purchase_worry_internal(4.8, 300, 4.8, 0, 2.5, 3) > public.purchase_worry_internal(4.8, 300, 4.8, 0, 3, 3),
                public.purchase_worry_internal(null, null, null, null, null, null) is not null],
  array[true, true, true, true, true], 'pesan las pocas reseñas, una tienda que no describe bien, lo desconocido y la calidad');
select is(array[public.purchase_brand_key_internal('BÉTA®'), public.purchase_brand_key_internal('NoName'), public.purchase_brand_key_internal('Sin marca'), public.purchase_brand_key_internal(null)],
  array['beta', null, null, null], 'la misma marca escrita de otra forma es la misma');

-- 2. Cuál gana ----------------------------------------------------------------------

select is(pg_temp.orden(), '200* 100* 300 400', 'primero las marcas que el taller vende; la nueva y la dudosa quedan propuestas');
select is((select (o.said ->> 'pack_cost')::numeric from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.item_id = '200'),
  round(12000 * 1.19 * (1 - public.aliexpress_discount_internal(pg_temp.i(1)))), 'con IVA y con el descuento que se suele conseguir');
select is((select count(*)::integer from public.purchase_options_internal(pg_temp.i(2))), 0, 'de otro taller no se ve nada');

-- Un paquete que no se alcanza a vender no es barato.
set local session_replication_role = replica;
update public.stock_needs set weekly_mean = 0.05, used_year = 2 where tenant_id = pg_temp.i(1);
set local session_replication_role = origin;
select is((select o.item_id from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.place = 1), '100', 'si se venden dos al año, diez pares no convienen');
set local session_replication_role = replica;
update public.stock_needs set weekly_mean = 1.2, used_year = 62 where tenant_id = pg_temp.i(1);
set local session_replication_role = origin;

-- 3. En sombra y encendido ------------------------------------------------------------

select is(pg_temp.compra(), '100 4 7140', 'en sombra se compra la de siempre');
set local session_replication_role = replica;
update public.company_settings set value = 'on' where tenant_id = pg_temp.i(1) and key = 'purchase_concepts_mode';
set local session_replication_role = origin;
select is(pg_temp.compra(), '200 10 14280 Beta antes 100',
  'encendido, diez pares de la otra marca por lo que costaban ocho');
select is((select jsonb_build_array(o.offer -> 'paid' is not null, o.offer -> 'product_id', o.offer -> 'trusted') from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(31)),
  jsonb_build_array(true, to_jsonb(pg_temp.i(32)), null), 'dice lo que se pagaba antes y qué producto llega');
set local session_replication_role = replica;
update public.aliexpress_quotes set price = 14400 where tenant_id = pg_temp.i(1) and item_id = '200';
set local session_replication_role = origin;
select is(split_part(pg_temp.compra(), ' ', 1), '100', 'por poca diferencia no se cambia');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'item_gone' where tenant_id = pg_temp.i(1) and item_id = '100';
set local session_replication_role = origin;
select is(split_part(pg_temp.compra(), ' ', 1), '200', 'si la de siempre ya no se vende, entra la que calza');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'ok', price = case item_id when '200' then 12000 else 6000 end where tenant_id = pg_temp.i(1) and item_id in ('100', '200');
set local session_replication_role = origin;

-- 4. Lo que dice una persona queda y manda ----------------------------------------------

set local session_replication_role = replica;
insert into auth.users (id, email) values (pg_temp.i(41), 'equipo@example.invalid');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.i(41), pg_temp.i(1), 'admin', true);
set local session_replication_role = origin;
select pg_temp.como(41);
select is(jsonb_array_length(public.purchase_card_v1('pastillas:z1') -> 'options'), 4, 'la ficha trae las que se pueden comprar');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'brand_yes') #>> '{lessons,0,says}', 'Sirve Gama', 'aceptar una marca queda dicho');
select is(pg_temp.orden(), '300* 200* 100* 400', 'y desde ahí compite como las demás');
select is(split_part(pg_temp.compra(), ' ', 1), '300', 'y se compra si gana');
select is(jsonb_array_length(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'brand_yes') -> 'lessons'), 1, 'decirlo dos veces no lo repite');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'brand_no') #>> '{lessons,0,says}', 'No comprar Gama', 'decir lo contrario retira lo anterior');
select is(pg_temp.orden(), '200* 100* 400 300', 'la rechazada queda al final');
select is(jsonb_array_length(public.purchase_option_say_v1('pastillas:z1', '200', '21', 'store_no') -> 'lessons'), 2, 'una tienda también se puede rechazar');
select is(pg_temp.orden(), '100* 300 200 400', 'y ninguna de las suyas se propone');
select is(jsonb_array_length(public.purchase_lesson_retire_v1((select id from public.purchase_lessons where tenant_id = pg_temp.i(1) and rule = 'store_no'), 'pastillas:z1') -> 'lessons'), 1, 'lo aprendido se puede quitar');
select is((select count(*)::integer from public.purchase_lessons where tenant_id = pg_temp.i(1) and retired_at is not null), 2, 'y lo quitado se conserva');
select throws_ok($$select public.purchase_option_say_v1('pastillas:z1', '300', '31', 'cualquiera')$$, '22023', 'purchase_lesson_invalid', 'sólo se aprende lo que tiene efecto');
select throws_ok($$select public.purchase_card_v1('no:existe')$$, '22023', 'stock_need_unknown', 'un concepto que no existe no tiene ficha');

-- 5. Qué producto llega -------------------------------------------------------------------

select is(public.note_aliexpress_checkout_v1(jsonb_build_array(
  jsonb_build_object('item_id', '20000', 'sku_id', '21000', 'product_id', pg_temp.i(31), 'units', 10),
  jsonb_build_object('item_id', '30000', 'sku_id', '31000', 'product_id', pg_temp.i(31), 'units', 10),
  jsonb_build_object('item_id', '10000', 'sku_id', '11000', 'product_id', pg_temp.i(31), 'units', 4))), 3, 'sin saber de qué marca es, vale lo que dijo el carro');
set local session_replication_role = replica;
delete from public.aliexpress_item_names where tenant_id = pg_temp.i(1);
update public.purchase_options set item_id = item_id || '00', sku_id = sku_id || '000' where tenant_id = pg_temp.i(1) and sku_id <> '';
set local session_replication_role = origin;
select is(public.note_aliexpress_checkout_v1(jsonb_build_array(
  jsonb_build_object('item_id', '20000', 'sku_id', '21000', 'product_id', pg_temp.i(31), 'units', 10),
  jsonb_build_object('item_id', '30000', 'sku_id', '31000', 'product_id', pg_temp.i(31), 'units', 10),
  jsonb_build_object('item_id', '10000', 'sku_id', '11000', 'product_id', pg_temp.i(31), 'units', 4))), 2, 'de la marca que el taller no tiene no se dice cuál es');
select is((select string_agg(n.item_id || ' ' || n.name, ', ' order by n.item_id) from public.aliexpress_item_names n where n.tenant_id = pg_temp.i(1)),
  '10000 Pastillas Alfa, 20000 Pastillas Beta', 'y de la otra marca, entra el producto de esa marca');

-- Un precio leído sin su envío conserva el que se sabía (20270102110000).
set local session_replication_role = replica;
update public.aliexpress_quotes set shipping = 2700, free_over = 9000 where tenant_id = pg_temp.i(1) and item_id = '100';
set local session_replication_role = origin;
select public.keep_aliexpress_quotes_internal(pg_temp.i(1), '[{"item_id":"100","sku_id":"11","packs":2,"state":"ok","currency":"CLP","price":6100,"rating":4.9}]');
select is((select array[q.price, q.shipping, q.free_over] from public.aliexpress_quotes q where q.tenant_id = pg_temp.i(1) and q.item_id = '100'), array[6100, 2700, 9000]::numeric[], 'un precio sin envío no borra el envío');
select public.keep_aliexpress_quotes_internal(pg_temp.i(1), '[{"item_id":"100","sku_id":"11","packs":2,"state":"not_shipped","currency":"CLP","price":6100,"rating":4.9}]');
select is((select q.shipping from public.aliexpress_quotes q where q.tenant_id = pg_temp.i(1) and q.item_id = '100'), null, 'si ya no la traen, sí');

-- 6. Quién escribe ---------------------------------------------------------------------------

select throws_ok($$select public.save_purchase_concept(pg_temp.i(1), pg_temp.i(90), 'pastillas:z1', null, 1, '[]', '[]', null, null)$$, '42501', null, 'sólo el servidor guarda una búsqueda');
select is((select count(*)::integer from pg_policies where schemaname = 'public' and tablename in ('purchase_cards', 'purchase_options', 'purchase_lessons')), 0, 'las tablas se leen sólo por sus funciones');

select * from finish();
rollback;
