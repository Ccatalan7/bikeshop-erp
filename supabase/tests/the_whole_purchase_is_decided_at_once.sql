-- La compra de AliExpress se decide entera (20270102120000). Datos inventados, con rollback.
--   * De lo pagado se separa el cupón, que les baja lo mismo a todas, de la rebaja de cada publicación.
--   * Manda lo que eligió una persona, después el plan, y si no hay, la que menos pesa.
--   * Una publicación rechazada no se compra aunque sea la de siempre, y una que cambió vuelve a duda.
--   * En sombra, pagar anota el producto del carro.
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270103-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.i(1), 'Taller Compra', 'compra@example.invalid', 'America/Santiago', true), (pg_temp.i(2), 'Taller Vecino', 'vecino@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true);
insert into public.product_brands (id, tenant_id, name, is_active) values (pg_temp.i(11), pg_temp.i(1), 'Alfa', true), (pg_temp.i(12), pg_temp.i(1), 'Beta', true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, brand_id) values
  (pg_temp.i(31), pg_temp.i(1), 'Pastillas Alfa', 'P-1', 0, 0, 8000, 1500, true, false, pg_temp.i(21), pg_temp.i(11)),
  (pg_temp.i(32), pg_temp.i(1), 'Pastillas Beta', 'P-2', 0, 0, 8000, 1400, true, false, pg_temp.i(21), pg_temp.i(12)),
  (pg_temp.i(33), pg_temp.i(1), 'Pastillas Beta corrientes', 'P-3', 0, 0, 6000, 900, true, false, pg_temp.i(21), pg_temp.i(12));
insert into public.part_grades (tenant_id, kind, brand_id, grade, reason, source) values
  (pg_temp.i(1), 'pastillas', pg_temp.i(11), 3.5, 'buena', 'claude'), (pg_temp.i(1), 'pastillas', pg_temp.i(12), 3.0, 'cumple', 'claude');
insert into public.part_grades (tenant_id, kind, product_id, grade, reason, source) values (pg_temp.i(1), 'pastillas', pg_temp.i(33), 1.5, 'se gastan', 'claude');
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'pastillas:z1', 'Pastillas Z1', 'Frenos', false, 62, 16, 12, 'always', 1.2, 1.2, 1.2);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(31), 'pastillas:z1', 55, current_date - 90, 1500, pg_temp.i(21)), (pg_temp.i(1), pg_temp.i(32), 'pastillas:z1', 2, null, null, pg_temp.i(21)),
  (pg_temp.i(1), pg_temp.i(33), 'pastillas:z1', 0, null, null, pg_temp.i(21));
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen, confirmed, confirmed_at) values
  (pg_temp.i(1), pg_temp.i(31), '100', '11', 'same', 4, 74, 108, 'a', true, now());
insert into public.purchase_options (tenant_id, need_key, item_id, sku_id, fits, why, units, brand, product_id, grade, reviews, sold, seen) values
  (pg_temp.i(1), 'pastillas:z1', '100', '11', 'yes', null, 4, 'ALFA', pg_temp.i(31), 3.5, 74, 108, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '200', '21', 'yes', null, 10, 'Beta', pg_temp.i(32), 3, 2591, 5000, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '300', '31', 'yes', null, 10, 'Gama', null, 4, 900, 5000, 'a'),
  (pg_temp.i(1), 'pastillas:z1', '600', '61', 'yes', null, 10, null, pg_temp.i(32), 3, 900, 5000, 'a');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping, shipping_has_tax, free_over, stock, rating, sold, store, store_id, reviews, described, days_min, days_max, read_at, variant) values
  (pg_temp.i(1), '100', '11', 2, 'ok', 'CLP', 6000, false, 2700, true, 9000, 60, 4.9, '108', 'Tienda Alfa', 'a1', 74, 4.8, 9, 14, now(), '4 pares'),
  (pg_temp.i(1), '200', '21', 1, 'ok', 'CLP', 12000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda Beta', 'b1', 2591, 4.8, 9, 14, now(), '10 pares'),
  (pg_temp.i(1), '300', '31', 1, 'ok', 'CLP', 9000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda Gama', 'g1', 900, 4.8, 9, 14, now(), '10 pares'),
  (pg_temp.i(1), '600', '61', 1, 'ok', 'CLP', 7000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda X', 'x1', 900, 4.8, 9, 14, now(), '10 pares');
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.i(1), 'stock_forecast_mode', 'on'), (pg_temp.i(1), 'aliexpress_prices_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_mode', 'on'),
  (pg_temp.i(1), 'aliexpress_finds_count', 'on'), (pg_temp.i(1), 'purchase_concepts_mode', 'shadow');
insert into public.aliexpress_reads (tenant_id, asked_at, plan_run_id) values (pg_temp.i(1), now(), pg_temp.i(90));
-- Una compra pagada: el cupón bajó 10 % a las cuatro, y a dos además su propia rebaja. Y una sin pagar.
insert into public.aliexpress_orders (tenant_id, order_id, status, created_text, paid_text, currency, store, store_id, lines, packages, noted_at) values
  (pg_temp.i(1), '9001', 'FINISH', '2026-09-29 03:00:10', '2026-09-29 03:01:00', 'CLP', 'Tienda Alfa', 'a1',
   '[{"item_id":"100","sku_id":"11","packs":3,"price":1000,"discount":840},{"item_id":"101","sku_id":"12","packs":1,"price":1000,"discount":100}]', '[{"code":"x"}]', now()),
  (pg_temp.i(1), '9002', 'FINISH', '2026-09-29 03:00:40', '2026-09-29 03:01:00', 'CLP', 'Tienda Beta', 'b1',
   '[{"item_id":"201","sku_id":"22","packs":2,"price":1000,"discount":200},{"item_id":"200","sku_id":"21","packs":4,"price":1000,"discount":1120}]', '[{"code":"x"}]', now()),
  (pg_temp.i(1), '9003', 'PLACE_ORDER_SUCCESS', '2026-10-01 03:00:40', null, 'CLP', 'Tienda Beta', 'b1',
   '[{"item_id":"200","sku_id":"21","packs":4,"price":1000,"discount":0}]', '[]', now());
set local session_replication_role = origin;

create function pg_temp.orden() returns text language sql as $$
  select string_agg(o.item_id || case when o.trusted then '*' else '' end, ' ' order by o.place) from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o $$;
create function pg_temp.compra() returns text language sql as $$
  select concat_ws(' ', o.offer ->> 'state', o.offer ->> 'item_id', o.offer ->> 'why') from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(31) $$;
create function pg_temp.modo(p_mode text) returns void language sql as $$
  update public.company_settings set value = p_mode where tenant_id = pg_temp.i(1) and key = 'purchase_concepts_mode' $$;
create function pg_temp.como(p_role text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.i(41), 'role', p_role, 'tenant_id', pg_temp.i(1))::text, true);
end $$;
set local session_replication_role = replica;
insert into auth.users (id, email) values (pg_temp.i(41), 'equipo@example.invalid');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.i(41), pg_temp.i(1), 'admin', true);
set local session_replication_role = origin;
select pg_temp.como('authenticated');

-- 1. Lo que enseña lo pagado ---------------------------------------------------------

select is((select jsonb_agg(jsonb_build_array(p.item_id, p.packs, p.coupon, p.own) order by p.item_id) from public.aliexpress_paid_internal(pg_temp.i(1)) p),
  '[["100", 3, 0.1000, 0.2000], ["101", 1, 0.1000, 0.0000], ["200", 4, 0.1000, 0.2000], ["201", 2, 0.1000, 0.0000]]'::jsonb,
  'el cupón es lo que bajaron todas; lo demás es de cada publicación, y lo que no se pagó no enseña');
select is((select count(*)::integer from public.aliexpress_paid_internal(pg_temp.i(2))), 0, 'de otro taller no se ve nada');

-- 2. Lo que encontró la revisión --------------------------------------------------------

select is(pg_temp.orden(), '200* 100* 600 300', 'sin marca no hereda la confianza del producto que dicen que es');
select pg_temp.modo('on');
select is(pg_temp.compra(), 'ok 200', 'encendido y sin plan, la que menos pesa');
set local session_replication_role = replica;
update public.purchase_options set product_id = pg_temp.i(33) where tenant_id = pg_temp.i(1) and item_id = '200';
set local session_replication_role = origin;
select is(pg_temp.orden(), '100* 600 300 200', 'un producto con mala nota no usa la de su marca');
set local session_replication_role = replica;
update public.purchase_options set product_id = pg_temp.i(32), shape = public.purchase_shape_internal('10 pares', '{}') where tenant_id = pg_temp.i(1) and item_id = '200';
update public.aliexpress_quotes set variant = '10 pares para otro freno' where tenant_id = pg_temp.i(1) and item_id = '200';
set local session_replication_role = origin;
select is((select o.said ->> 'doubt' from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.item_id = '200'), 'cambió la publicación', 'si la opción dice otra cosa, vuelve a duda');
select is(pg_temp.compra(), 'ok 100', 'y mientras tanto se compra la de siempre');
set local session_replication_role = replica;
update public.aliexpress_quotes set variant = '10 pares' where tenant_id = pg_temp.i(1) and item_id = '200';
-- Faltan 10: la de siempre trae 10 en un paquete y la otra 8, así que hacen falta dos.
update public.stock_needs set weekly_mean = 0.05, used_year = 2 where tenant_id = pg_temp.i(1);
update public.purchase_options set units = case item_id when '100' then 10 else 8 end where tenant_id = pg_temp.i(1) and item_id in ('100', '200');
update public.aliexpress_quotes set packs = case item_id when '100' then 1 else 2 end, price = case item_id when '100' then 10000 else 7000 end where tenant_id = pg_temp.i(1) and item_id in ('100', '200');
set local session_replication_role = origin;
select is((select o.item_id from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.place = 1), '100', 'dos paquetes se comparan por lo que falta, no cada uno por lo suyo');
set local session_replication_role = replica;
update public.stock_needs set weekly_mean = 1.2, used_year = 62 where tenant_id = pg_temp.i(1);
update public.purchase_options set units = case item_id when '100' then 4 else 10 end where tenant_id = pg_temp.i(1) and item_id in ('100', '200');
update public.aliexpress_quotes set packs = case item_id when '100' then 2 else 1 end, price = case item_id when '100' then 6000 else 12000 end where tenant_id = pg_temp.i(1) and item_id in ('100', '200');
set local session_replication_role = origin;

select is(public.purchase_option_say_v1('pastillas:z1', '200', '21', 'store_no') #>> '{lessons,0,says}', 'No comprarle a Tienda Beta', 'se rechaza una tienda');
select is(public.purchase_option_say_v1('pastillas:z1', '100', '11', 'listing_no') #>> '{lessons,0,says}', 'No calza ALFA', 'y la publicación de siempre');
select is(pg_temp.compra(), 'refused 100', 'la de siempre rechazada no se compra');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'listing_yes') #>> '{lessons,0,says}', 'Se usa Gama, de a 10', 'elegir una opción queda dicho');
select is(pg_temp.compra(), 'ok 300', 'y se compra, aunque el taller no vendiera esa marca');
select is((select count(*)::integer from jsonb_array_elements(public.purchase_option_say_v1('pastillas:z1', '200', '21', 'listing_yes') -> 'lessons') l where l.value ->> 'rule' = 'listing_yes'), 1, 'hay una sola elegida');
select is(pg_temp.compra(), 'refused 100', 'lo rechazado pesa más que lo elegido');
update public.purchase_lessons set retired_at = now() where tenant_id = pg_temp.i(1);

-- En sombra, pagar anota el producto del carro.
set local session_replication_role = replica;
insert into public.purchase_options (tenant_id, need_key, item_id, sku_id, fits, units, brand, product_id, seen) values (pg_temp.i(1), 'pastillas:z1', '20000', '21000', 'yes', 10, 'Beta', pg_temp.i(32), 'a');
set local session_replication_role = origin;
select pg_temp.modo('shadow');
select is(public.note_aliexpress_checkout_v1(jsonb_build_array(jsonb_build_object('item_id', '20000', 'sku_id', '21000', 'product_id', pg_temp.i(31), 'units', 10))), 1, 'se anota lo que se va a pagar');
select is((select n.name from public.aliexpress_item_names n where n.tenant_id = pg_temp.i(1) and n.item_id = '20000'), 'Pastillas Alfa', 'con el producto del carro');
select pg_temp.modo('on');
select ok(public.note_aliexpress_checkout_v1(jsonb_build_array(jsonb_build_object('item_id', '20000', 'sku_id', '21000', 'product_id', pg_temp.i(31), 'units', 10))) is not null, 'encendido se anota de nuevo');
select is((select n.name from public.aliexpress_item_names n where n.tenant_id = pg_temp.i(1) and n.item_id = '20000'), 'Pastillas Beta', 'y entra la marca que de verdad se compra');
delete from public.purchase_options where tenant_id = pg_temp.i(1) and item_id = '20000';

-- 3. Lo que recibe el comprador -----------------------------------------------------------

create temporary table visto as select public.purchase_brief_internal(pg_temp.i(1)) as b;
select is((select jsonb_build_array(jsonb_array_length(b -> 'needs'), b #>> '{needs,0,need}', b #>> '{needs,0,count}', (b #>> '{needs,0,wanted}')::integer > 0, b #> '{needs,0,must}') from visto),
  '[1, "pastillas:z1", "par", true, false]'::jsonb, 'lo que falta, contado como lo cuenta el taller');
select is((select string_agg((o.value ->> 'id') || case when (o.value ->> 'trusted')::boolean then '*' else '' end || case when (o.value ->> 'usual')::boolean then ' siempre' else '' end, ', ' order by o.ordinality)
             from visto cross join lateral jsonb_array_elements(b #> '{needs,0,options}') with ordinality o), '200:21*, 100:11* siempre, 600:61, 300:31', 'con sus opciones, y cuál es la de siempre');
select is((select (o.value ->> 'price') || ' ' || (o.value ->> 'shipping') || ' ' || (o.value ->> 'free_over') from visto cross join lateral jsonb_array_elements(b #> '{needs,0,options}') o where o.value ->> 'id' = '200:21'),
  '14280 2700 9000', 'el precio con IVA y el envío aparte: si es gratis lo dice el carro completo');
select ok((select (o.value #>> '{likely,2}')::numeric > (o.value #>> '{likely,0}')::numeric from visto cross join lateral jsonb_array_elements(b #> '{needs,0,options}') o where o.value ->> 'id' = '200:21'),
  'lo que suele bajar llevando varias es más que llevando una');
select is((select b -> 'paid' -> 0 from visto), '{"off": 0.000, "way": "de a 1", "lines": 1}'::jsonb, 'y lo que enseñó lo pagado');

-- 4. El plan manda sobre la que menos pesa --------------------------------------------------

select is(pg_temp.compra(), 'ok 200', 'sin plan, la que menos pesa');
select pg_temp.como('service_role');
select is(public.save_purchase_plan(pg_temp.i(1), pg_temp.i(91), '{"picks":[]}', 'm', null), false, 'otra corrida no guarda nada');
select is(public.save_purchase_plan(pg_temp.i(1), pg_temp.i(90), jsonb_build_object(
  'picks', jsonb_build_array(jsonb_build_object('need', 'pastillas:z1', 'option', '100:11', 'packs', 2, 'kind', 'usual', 'why', null)),
  'left', '[]'::jsonb, 'offers', jsonb_build_array(jsonb_build_object('need', 'pastillas:z1', 'option', '300:31', 'saves', 3570, 'why', 'Mejor nota')),
  'wait', null, 'totals', '{"listed":14280,"shipping":0,"coupon":null,"pay":14280,"usual":15000}'::jsonb, 'says', 'Todo junto', 'reviewed', true,
  'learned', '[{"need":"pastillas:z1","says":"De a 10 sale menos"},{"need":"no:existe","says":"x"},{"need":null,"says":"  "}]'::jsonb), 'm', null), true, 'el plan queda guardado');
select is((select jsonb_build_array(r.plan_finished_at is not null, r.plan_run_id) from public.aliexpress_reads r where r.tenant_id = pg_temp.i(1)), '[true, null]'::jsonb, 'y la corrida, cerrada');
select is(pg_temp.compra(), 'ok 100', 'el plan se quedó con la de siempre y no se discute');
select is((select string_agg(l.says || ' ' || l.source, ', ') from public.purchase_lessons l where l.tenant_id = pg_temp.i(1) and l.retired_at is null), 'De a 10 sale menos claude', 'lo que aprendió queda anotado, y sólo lo que se entiende');
select is((select j -> 'offers' -> 0 ->> 'brand' from (select public.purchase_plan_json_internal(pg_temp.i(1)) as j) x), 'Gama', 'la pantalla sabe qué marca nueva se ofrece');
select is((select (j ->> 'saves')::numeric from (select public.purchase_plan_json_internal(pg_temp.i(1)) as j) x), 720::numeric, 'y cuánto baja todo junto');
update public.aliexpress_plans set plan = jsonb_set(plan, '{picks,0}', '{"need":"pastillas:z1","option":"200:21","packs":1,"kind":"price","why":"2 pares más por lo mismo"}') where tenant_id = pg_temp.i(1);
select is(pg_temp.compra(), 'ok 200 2 pares más por lo mismo', 'y dice por qué');
select is((select o.offer #>> '{usual,brand}' from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(31)), 'Alfa', 'y a qué marca reemplaza');
select pg_temp.como('authenticated');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'listing_yes') ->> 'key', 'pastillas:z1', 'una persona elige otra');
select is(pg_temp.compra(), 'ok 300', 'y manda sobre el plan');
select is((select j -> 'offers' from (select public.purchase_plan_json_internal(pg_temp.i(1)) as j) x), null, 'lo que ya se respondió no se vuelve a ofrecer');
update public.purchase_lessons set retired_at = now() where tenant_id = pg_temp.i(1);
update public.aliexpress_plans set plan = jsonb_set(plan, '{picks,0,option}', '"100:11"'), checked_at = now() - interval '37 hours' where tenant_id = pg_temp.i(1);
select is(pg_temp.compra(), 'ok 200', 'un plan de ayer ya no decide');
update public.aliexpress_plans set checked_at = now() where tenant_id = pg_temp.i(1);
select pg_temp.modo('shadow');
select is(array[pg_temp.compra(), public.purchase_plan_json_internal(pg_temp.i(1))::text], array['ok 100', null], 'en sombra el carro no lo mira');

-- 5. Lo que encuentra el comprador, y cuándo no hay nada que decidir (20270102130000) ---------------

set local session_replication_role = replica;
update public.aliexpress_reads set plan_run_id = pg_temp.i(92) where tenant_id = pg_temp.i(1);
set local session_replication_role = origin;
select pg_temp.como('service_role');
create temporary table hallado as select public.keep_purchase_options(pg_temp.i(1), pg_temp.i(92), 'pastillas:z1',
  '[{"item_id":"700","sku_id":"71","fits":"yes","units":10,"brand":"Beta","grade":3,"seen":"b"},{"item_id":"800","sku_id":"81","fits":"yes","units":10,"brand":"Delta","grade":4,"seen":"b"}]'::jsonb,
  '[{"item_id":"700","sku_id":"71","packs":1,"state":"ok","currency":"CLP","price":8000,"price_has_tax":false,"shipping":2700,"shipping_has_tax":true,"free_over":9000,"stock":9,"rating":4.8,"reviews":300,"store":"Tienda 7","store_id":"s7","title":"Diez pares"},
    {"item_id":"800","sku_id":"81","packs":1,"state":"ok","currency":"CLP","price":7000,"price_has_tax":false,"shipping":2700,"shipping_has_tax":true,"free_over":9000,"stock":9,"rating":4.8,"reviews":300,"store":"Tienda 8","store_id":"s8","title":"Diez pares"}]'::jsonb, 'm') as o;
select is((select string_agg((x.value ->> 'id') || ' ' || (x.value ->> 'price') || ' ' || (x.value ->> 'trusted'), ', ' order by x.value ->> 'id') from hallado cross join lateral jsonb_array_elements(o) x),
  '700:71 9520 true, 800:81 8330 false', 'lo encontrado vuelve con su precio y si puede entrar solo: lo dice la base');
select is(public.keep_purchase_options(pg_temp.i(1), pg_temp.i(93), 'pastillas:z1', '[]', '[]', 'm'), null, 'otra corrida no guarda nada');
select is(public.aliexpress_likely_internal('[{"packs":3,"item_id":"a","store_id":"s","own":0.3},{"packs":4,"item_id":"a","store_id":"s","own":0.3}]', 'a', 's') ->> 2 > public.aliexpress_likely_internal('[{"packs":3,"item_id":"a","store_id":"s","own":0.3},{"packs":4,"item_id":"a","store_id":"s","own":0.3}]', 'x', 'y') ->> 2,
  true, 'la misma publicación promete más que una cualquiera');

-- Una caja de cien que se cuenta a ojo: sale por piezas y se compra por cajas.
select is((select jsonb_build_array(b #>> '{needs,0,monthly}', b #>> '{needs,0,count}') from (select public.purchase_brief_internal(pg_temp.i(1)) as b) x), (select jsonb_build_array(round(n.per_month, 3)::text, 'par') from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = 'pastillas:z1'),
  'lo que se cuenta de a una sigue igual');

-- 6. Quién escribe ---------------------------------------------------------------------------

select pg_temp.como('authenticated');
select throws_ok($$select public.save_purchase_plan(pg_temp.i(1), pg_temp.i(90), '{}', null, null)$$, '42501', null, 'sólo el servidor guarda un plan');
select throws_ok($$select public.redeem_purchase_plan(pg_temp.i(1), 'x')$$, '42501', null, 'ni lo pide cualquiera');
select is((select count(*)::integer from pg_policies where schemaname = 'public' and tablename = 'aliexpress_plans'), 0, 'la tabla se lee sólo por sus funciones');

select * from finish();
rollback;
