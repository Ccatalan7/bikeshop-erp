-- La compra de AliExpress se decide entera (20270102120000 y 140000). Datos inventados, con rollback.
--   * De lo pagado se separa el cupón, que les baja lo mismo a todas, de la rebaja de cada publicación.
--   * Manda lo que eligió una persona, después el plan, y si no hay, la que menos pesa.
--   * Una publicación rechazada no se compra aunque sea la de siempre, y una que cambió vuelve a duda.
--   * En sombra, pagar anota el producto del carro.
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270103-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
delete from public.aliexpress_sales where country = 'CL';
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.i(1), 'Taller Compra', 'compra@example.invalid', 'America/Santiago', true), (pg_temp.i(2), 'Taller Vecino', 'vecino@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true);
insert into public.product_brands (id, tenant_id, name, is_active) values (pg_temp.i(11), pg_temp.i(1), 'Alfa', true), (pg_temp.i(12), pg_temp.i(1), 'Beta', true);
insert into public.product_brands (id, tenant_id, name, is_active) values
  (pg_temp.i(13), null, 'Giroazul', true), (pg_temp.i(14), pg_temp.i(2), 'Nubegris', true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, brand_id) values
  (pg_temp.i(31), pg_temp.i(1), 'Pastillas Alfa', 'P-1', 0, 0, 8000, 1500, true, false, pg_temp.i(21), pg_temp.i(11)),
  (pg_temp.i(32), pg_temp.i(1), 'Pastillas Beta', 'P-2', 0, 0, 8000, 1400, true, false, pg_temp.i(21), pg_temp.i(12)),
  (pg_temp.i(33), pg_temp.i(1), 'Pastillas Beta corrientes', 'P-3', 0, 0, 6000, 900, true, false, pg_temp.i(21), pg_temp.i(12)),
  (pg_temp.i(34), pg_temp.i(1), 'Pastillas comunes', 'P-4', 0, 0, 6000, 900, true, false, pg_temp.i(21), pg_temp.i(13)),
  (pg_temp.i(35), pg_temp.i(1), 'Pastillas lisas', 'P-5', 0, 0, 6000, 900, true, false, pg_temp.i(21), pg_temp.i(14)),
  (pg_temp.i(36), pg_temp.i(1), 'Pastillas sin marca', 'P-6', 0, 0, 6000, 900, true, false, pg_temp.i(21), null);
insert into public.part_grades (tenant_id, kind, brand_id, grade, reason, source) values
  (pg_temp.i(1), 'pastillas', pg_temp.i(11), 3.5, 'buena', 'claude'), (pg_temp.i(1), 'pastillas', pg_temp.i(12), 3.0, 'cumple', 'claude');
insert into public.part_grades (tenant_id, kind, product_id, grade, reason, source) values (pg_temp.i(1), 'pastillas', pg_temp.i(33), 1.5, 'se gastan', 'claude');
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'pastillas:z1', 'Pastillas Z1', 'Frenos', false, 62, 16, 12, 'always', 1.2, 1.2, 1.2);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(31), 'pastillas:z1', 55, current_date - 90, 1500, pg_temp.i(21)), (pg_temp.i(1), pg_temp.i(32), 'pastillas:z1', 2, null, null, pg_temp.i(21)),
  (pg_temp.i(1), pg_temp.i(33), 'pastillas:z1', 0, null, null, pg_temp.i(21));
insert into public.purchase_cards (tenant_id, need_key, words, proof) values
  (pg_temp.i(1), 'pastillas:z1', array['brake pads'], array['Z1']);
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
  (pg_temp.i(1), '300', '31', 1, 'ok', 'CLP', 9000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda Gama', 'g1', 900, 4.8, 9, 14, now(), '10 pares de resina'),
  (pg_temp.i(1), '600', '61', 1, 'ok', 'CLP', 7000, false, 2700, true, 9000, 39, 4.8, '5000+', 'Tienda X', 'x1', 900, 4.8, 9, 14, now(), '10 pares');
update public.purchase_options o set shape = public.purchase_shape_internal(q.variant, q.properties)
  from public.aliexpress_quotes q
 where o.tenant_id = pg_temp.i(1) and q.tenant_id = o.tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id;
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.i(1), 'stock_forecast_mode', 'on'), (pg_temp.i(1), 'aliexpress_prices_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_mode', 'on'),
  (pg_temp.i(1), 'aliexpress_finds_count', 'on'), (pg_temp.i(1), 'purchase_concepts_mode', 'shadow');
insert into public.aliexpress_reads (tenant_id, asked_at) values (pg_temp.i(1), now());
-- Una compra pagada: el cupón bajó 10 % a las cuatro, y a dos además su propia rebaja. Y una sin pagar.
insert into public.aliexpress_orders (tenant_id, order_id, status, created_text, paid_text, currency, store, store_id, lines, packages, noted_at) values
  (pg_temp.i(1), '9001', 'FINISH', '2026-09-29 03:00:10', '2026-09-28T12:01:00.980-07:00[America/Los_Angeles]', 'CLP', 'Tienda Alfa', 'a1',
   '[{"item_id":"100","sku_id":"11","packs":3,"price":1000,"discount":840,"shipping":0,"paid":2570},{"item_id":"101","sku_id":"12","packs":1,"price":1000,"discount":100,"shipping":0,"paid":1071}]', '[{"code":"x"}]', now()),
  (pg_temp.i(1), '9002', 'FINISH', '2026-09-29 03:00:10', '2026-09-28T12:01:00.980-07:00[America/Los_Angeles]', 'CLP', 'Tienda Beta', 'b1',
   '[{"item_id":"201","sku_id":"22","packs":2,"price":1000,"discount":200,"shipping":0,"paid":2142},{"item_id":"200","sku_id":"21","packs":4,"price":1000,"discount":1120,"shipping":0,"paid":3427}]', '[{"code":"x"}]', now()),
  (pg_temp.i(1), '9003', 'PLACE_ORDER_SUCCESS', '2026-10-01 03:00:40', null, 'CLP', 'Tienda Beta', 'b1',
   '[{"item_id":"200","sku_id":"21","packs":4,"price":1000,"discount":0}]', '[]', now());
set local session_replication_role = origin;

create function pg_temp.orden() returns text language sql as $$
  select string_agg(o.item_id || case when o.trusted then '*' else '' end, ' ' order by o.place) from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o $$;
create function pg_temp.compra() returns text language sql as $$
  select concat_ws(' ', o.offer ->> 'state', o.offer ->> 'item_id', o.offer ->> 'why') from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(31) $$;
create function pg_temp.oferta(n integer) returns jsonb language sql as $$
  select o.offer from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(n)
$$;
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
update public.purchase_options set product_id = pg_temp.i(32) where tenant_id = pg_temp.i(1) and item_id = '200';
update public.aliexpress_quotes set variant = '10 pares para otro freno' where tenant_id = pg_temp.i(1) and item_id = '200';
set local session_replication_role = origin;
select is((select o.said ->> 'doubt' from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.item_id = '200'), 'cambió la publicación', 'si la opción dice otra cosa, vuelve a duda');
select is(pg_temp.compra(), 'ok 100', 'y mientras tanto se compra la de siempre');
set local session_replication_role = replica;
update public.aliexpress_quotes set variant = '10 pares' where tenant_id = pg_temp.i(1) and item_id = '200';
-- La de siempre trae diez en un paquete. De la otra hacen falta dos.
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
select pg_temp.modo('shadow');
select is(pg_temp.compra(), 'ok 100', 'en sombra el veto no cambia el carro');
select pg_temp.modo('off');
select is(pg_temp.compra(), 'ok 100', 'apagado tampoco cambia el carro');
select pg_temp.modo('on');
select is(pg_temp.compra(), 'refused 100', 'al encenderlo el veto sigue vigente');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'listing_yes') #>> '{lessons,0,says}', 'Se usa Gama, de a 10', 'elegir una opción queda dicho');
select is(pg_temp.compra(), 'ok 300', 'y se compra, aunque el taller no vendiera esa marca');
select is((select count(*)::integer from jsonb_array_elements(public.purchase_option_say_v1('pastillas:z1', '200', '21', 'listing_yes') -> 'lessons') l where l.value ->> 'rule' = 'listing_yes'), 1, 'hay una sola elegida');
select is(pg_temp.compra(), 'refused 100', 'lo rechazado pesa más que lo elegido');
update public.purchase_lessons set retired_at = now() where tenant_id = pg_temp.i(1);

-- Una marca más cara no saca la pieza del carro: cuánto deja se mira con la más barata que calza.
set local session_replication_role = replica;
update public.aliexpress_quotes set price = 90000 where tenant_id = pg_temp.i(1) and item_id = '300';
set local session_replication_role = origin;
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'listing_yes') #>> '{lessons,0,rule}', 'listing_yes', 'se elige una que cuesta más que el precio de venta');
select is(pg_temp.compra(), 'ok 300', 'y ésa es la que va');
select ok((select p.ratio > 1 from public.stock_need_position_internal(pg_temp.i(1)) p where p.need_key = 'pastillas:z1'), 'la pieza sigue valiendo lo que deja con la más barata');
select ok((select n.suggest > 0 from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = 'pastillas:z1'), 'y sigue en el carro');
update public.purchase_lessons set retired_at = now() where tenant_id = pg_temp.i(1) and retired_at is null;
set local session_replication_role = replica;
update public.aliexpress_quotes set price = 9000 where tenant_id = pg_temp.i(1) and item_id = '300';
set local session_replication_role = origin;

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
select is((select b #> '{needs,0,card,proof}' from visto), '["Z1"]'::jsonb, 'la búsqueda conserva los códigos que prueban el calce');
select is((select b #> '{needs,0,fixed}' from visto), 'false'::jsonb, 'sin elección del equipo se puede cambiar de opción');

-- 4. El plan manda sobre la que menos pesa --------------------------------------------------

select is(pg_temp.compra(), 'ok 200', 'sin plan, la que menos pesa');
select pg_temp.como('service_role');
-- La prueba de la lección debe venir de esta misma revisión.
update public.aliexpress_reads set plan_ticket_hash = encode(extensions.digest('prueba', 'sha256'), 'hex'),
       plan_ticket_until = clock_timestamp() + interval '5 minutes' where tenant_id = pg_temp.i(1);
create temporary table turno as select (public.redeem_purchase_plan(pg_temp.i(1), 'prueba') ->> 'run')::uuid as id;
select is(public.save_purchase_plan(pg_temp.i(1), pg_temp.i(91), '{"picks":[]}', 'm', null), false, 'otra corrida no guarda nada');
select is(public.save_purchase_plan(pg_temp.i(1), (select id from turno), jsonb_build_object(
  'picks', jsonb_build_array(jsonb_build_object('need', 'pastillas:z1', 'option', '100:11', 'price', 7140, 'packs', 2, 'kind', 'usual', 'why', null)),
  'left', '[]'::jsonb, 'offers', jsonb_build_array(jsonb_build_object('need', 'pastillas:z1', 'option', '300:31', 'saves', 3570, 'why', 'Mejor nota')),
  'wait', null, 'totals', '{"listed":14280,"shipping":0,"coupon":null,"pay":14280,"usual":15000}'::jsonb, 'says', 'Todo junto', 'reviewed', true,
  'learned', '[
    {"action":"add","need":"pastillas:z1","id":"","says":"En Gama la variante de 10 pares es de resina","reason":"","proof":{"options":["300:31"],"results":[],"searches":[]}},
    {"action":"add","need":"no:existe","id":"","says":"Buscar por material","reason":"","proof":{"options":["300:31"],"results":[],"searches":[]}},
    {"action":"add","need":null,"id":"","says":"  ","reason":"","proof":{"options":["300:31"],"results":[],"searches":[]}},
    {"need":"pastillas:z1","says":"De a 10 sale menos"}]'::jsonb), 'm', null), true, 'el plan queda guardado');
select is((select jsonb_build_array(r.plan_finished_at is not null, r.plan_run_id) from public.aliexpress_reads r where r.tenant_id = pg_temp.i(1)), '[true, null]'::jsonb, 'y la corrida, cerrada');
select is(pg_temp.compra(), 'ok 100', 'el plan se quedó con la de siempre y no se discute');
select is((select jsonb_agg(jsonb_build_array(l.says, l.source, l.basis #> '{proof,options}')) from public.purchase_lessons l
            where l.tenant_id = pg_temp.i(1) and l.retired_at is null),
  '[["En Gama la variante de 10 pares es de resina","claude",["300:31"]]]'::jsonb, 'sólo se guarda la lección con prueba y ficha válidas');
select is((select j -> 'offers' -> 0 ->> 'brand' from (select public.purchase_plan_json_internal(pg_temp.i(1)) as j) x), 'Gama', 'la pantalla sabe qué marca nueva se ofrece');
select is((select (j ->> 'saves')::numeric from (select public.purchase_plan_json_internal(pg_temp.i(1)) as j) x), 720::numeric, 'y cuánto baja todo junto');
update public.aliexpress_quotes set price = 6300 where tenant_id = pg_temp.i(1) and item_id = '100';
select is(pg_temp.compra(), 'ok 100', 'al subir justo 5 % por paquete con IVA todavía manda el plan');
update public.aliexpress_quotes set price = 6301 where tenant_id = pg_temp.i(1) and item_id = '100';
select is(pg_temp.compra(), 'ok 200', 'al superar el 5 % se vuelve a comparar');
update public.aliexpress_quotes set price = 6000 where tenant_id = pg_temp.i(1) and item_id = '100';
update public.aliexpress_plans set plan = plan #- '{picks,0,price}' where tenant_id = pg_temp.i(1);
select is(pg_temp.compra(), 'ok 200', 'un plan viejo sin precio comparable no manda');
update public.aliexpress_plans set plan = jsonb_set(plan, '{picks,0}', '{"need":"pastillas:z1","option":"200:21","price":14280,"packs":1,"kind":"price","why":"2 pares más por lo mismo"}') where tenant_id = pg_temp.i(1);
select is(pg_temp.compra(), 'ok 200 2 pares más por lo mismo', 'y dice por qué');
select is((select o.offer #>> '{usual,brand}' from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id = pg_temp.i(31)), 'Alfa', 'y a qué marca reemplaza');
select is(pg_temp.oferta(31) #> '{usual,units}', '4'::jsonb, 'se sabe cuántos pares traía la de siempre');
select pg_temp.como('authenticated');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'listing_yes') ->> 'key', 'pastillas:z1', 'una persona elige otra');
select is(pg_temp.compra(), 'ok 300', 'y manda sobre el plan');
select is((select l.basis ->> 'shape' from public.purchase_lessons l where l.tenant_id = pg_temp.i(1) and l.need_key = 'pastillas:z1'
            and l.rule = 'listing_yes' and l.retired_at is null),
  (select public.purchase_shape_internal(q.variant, q.properties) from public.aliexpress_quotes q
    where q.tenant_id = pg_temp.i(1) and q.item_id = '300' and q.sku_id = '31'),
  'al aprobar queda la versión que vio el equipo');
select is((select n -> 'fixed' from jsonb_array_elements(public.purchase_brief_internal(pg_temp.i(1)) -> 'needs') n
            where n ->> 'need' = 'pastillas:z1'), 'true'::jsonb, 'la revisión recibe la elección como fija');
update public.aliexpress_quotes set variant = '10 pares metálicos' where tenant_id = pg_temp.i(1) and item_id = '300';
select is((select jsonb_build_array(o.trusted, o.said ? 'chosen', o.said ? 'doubt')
             from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.item_id = '300'),
  '[false,false,true]'::jsonb, 'una variante distinta pierde la aprobación y vuelve a duda');
select ok(not exists (select 1 from public.purchase_live_lessons_internal(pg_temp.i(1)) l
                       where l.need_key = 'pastillas:z1' and l.rule = 'listing_yes'),
  'una aprobación vencida tampoco va al modelo como una instrucción vigente');
select is(pg_temp.compra(), 'ok 200 2 pares más por lo mismo', 'vuelven a competir las demás');
select is(public.purchase_option_say_v1('pastillas:z1', '300', '31', 'listing_yes') ->> 'key', 'pastillas:z1',
  'se puede aprobar la nueva variante');
select is(pg_temp.compra(), 'ok 300', 'la nueva aprobación sí manda');
select ok(not (pg_temp.oferta(31) ? 'doubt'), 'la nueva aprobación aclara la duda sobre esta variante');
select is((select j -> 'offers' from (select public.purchase_plan_json_internal(pg_temp.i(1)) as j) x), null, 'lo que ya se respondió no se vuelve a ofrecer');
update public.purchase_lessons set retired_at = now() where tenant_id = pg_temp.i(1);
update public.aliexpress_plans set plan = jsonb_set(plan, '{picks,0}', '{"need":"pastillas:z1","option":"100:11","price":7140,"packs":2,"kind":"usual","why":null}'),
       checked_at = now() - interval '37 hours' where tenant_id = pg_temp.i(1);
select is(pg_temp.compra(), 'ok 200', 'un plan de ayer ya no decide');
update public.aliexpress_plans set checked_at = now() where tenant_id = pg_temp.i(1);
select pg_temp.modo('shadow');
select is(array[pg_temp.compra(), public.purchase_plan_json_internal(pg_temp.i(1))::text], array['ok 100', null], 'en sombra el carro no lo mira');

-- 5. Lo que encuentra el comprador, y cuándo no hay nada que decidir (20270102130000) ---------------

select pg_temp.como('service_role');
update public.aliexpress_reads set plan_ticket_hash = encode(extensions.digest('buscar', 'sha256'), 'hex'),
       plan_ticket_until = clock_timestamp() + interval '5 minutes' where tenant_id = pg_temp.i(1);
create temporary table busqueda as select (public.redeem_purchase_plan(pg_temp.i(1), 'buscar') ->> 'run')::uuid as id;
create temporary table hallado as select public.keep_purchase_options(pg_temp.i(1), (select id from busqueda), 'pastillas:z1',
  '{"words":"Z1 brake pads","options":[{"item_id":"700","sku_id":"71","fits":"yes","units":10,"brand":"Beta","grade":3,"seen":"b"},{"item_id":"800","sku_id":"81","fits":"yes","units":10,"brand":"Delta","grade":4,"seen":"b"}]}'::jsonb,
  '[{"item_id":"700","sku_id":"71","packs":1,"state":"ok","currency":"CLP","price":8000,"price_has_tax":false,"shipping":2700,"shipping_has_tax":true,"free_over":9000,"stock":9,"rating":4.8,"reviews":300,"store":"Tienda 7","store_id":"s7","title":"Diez pares"},
    {"item_id":"800","sku_id":"81","packs":1,"state":"ok","currency":"CLP","price":7000,"price_has_tax":false,"shipping":2700,"shipping_has_tax":true,"free_over":9000,"stock":9,"rating":4.8,"reviews":300,"store":"Tienda 8","store_id":"s8","title":"Diez pares"}]'::jsonb, 'm') as o;
select is((select string_agg((x.value ->> 'id') || ' ' || (x.value ->> 'price') || ' ' || (x.value ->> 'trusted'), ', ' order by x.value ->> 'id') from hallado cross join lateral jsonb_array_elements(o) x),
  '700:71 9520 true, 800:81 8330 false', 'lo encontrado vuelve con su precio y si puede entrar solo: lo dice la base');
select ok((select plan_memory -> 'run' @> '{"searches":[{"need":"pastillas:z1","words":"Z1 brake pads"}],"options":[{"need":"pastillas:z1","id":"700:71"}]}'
             from public.aliexpress_reads where tenant_id = pg_temp.i(1)), 'la frase y las opciones quedan como prueba de la misma revisión');
select is(public.keep_purchase_options(pg_temp.i(1), pg_temp.i(93), 'pastillas:z1', '[]', '[]', 'm'), null, 'otra corrida no guarda nada');
select is(public.aliexpress_likely_internal('[{"packs":3,"item_id":"a","store_id":"s","own":0.3},{"packs":4,"item_id":"a","store_id":"s","own":0.3}]', 'a', 's') ->> 2 > public.aliexpress_likely_internal('[{"packs":3,"item_id":"a","store_id":"s","own":0.3},{"packs":4,"item_id":"a","store_id":"s","own":0.3}]', 'x', 'y') ->> 2,
  true, 'la misma publicación promete más que una cualquiera');

-- El par es la unidad que se descuenta al vender estas pastillas.
select is((select jsonb_build_array(b #>> '{needs,0,monthly}', b #>> '{needs,0,count}') from (select public.purchase_brief_internal(pg_temp.i(1)) as b) x), (select jsonb_build_array(round(n.per_month, 3)::text, 'par') from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = 'pastillas:z1'),
  'lo que se cuenta de a una sigue igual');

-- 6. Una sola propuesta para el carro ------------------------------------------------------

-- Hay publicaciones más baratas en la búsqueda antigua. La ficha ya las dejó en duda.
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen, alike) values
  (pg_temp.i(1), pg_temp.i(31), '902', '92', 'same', 4, 74, 108, 'a', 1),
  (pg_temp.i(1), pg_temp.i(32), '903', '93', 'same', 4, 74, 108, 'a', 1);
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping,
                                     shipping_has_tax, stock, rating, sold, store, store_id, reviews, read_at) values
  (pg_temp.i(1), '902', '92', 2, 'ok', 'CLP', 800, false, 0, true, 80, 4.9, '108', 'Tienda Brisa', 'b9', 74, now()),
  (pg_temp.i(1), '903', '93', 2, 'ok', 'CLP', 900, false, 0, true, 80, 4.9, '108', 'Tienda Nube', 'n9', 74, now());
insert into public.purchase_options (tenant_id, need_key, item_id, sku_id, fits, units, brand, product_id, seen) values
  (pg_temp.i(1), 'pastillas:z1', '902', '92', 'doubt', 4, 'Alfa', pg_temp.i(31), 'a'),
  (pg_temp.i(1), 'pastillas:z1', '903', '93', 'doubt', 4, 'Beta', pg_temp.i(32), 'a');
select is((select jsonb_agg(jsonb_build_array(o.item_id, o.trusted) order by o.item_id)
             from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.item_id in ('902','903')),
          '[["902",false],["903",false]]'::jsonb, 'un hallazgo no duplica ni aprueba una opción en duda');
select is(pg_temp.oferta(31) #>> '{other,item_id}', '902', 'en sombra se conserva la alternativa barata a la conocida');
select is(pg_temp.oferta(32) #>> '{other,item_id}', '903', 'también se conserva la que no tenía variante conocida');
update public.aliexpress_plans set plan = jsonb_set(plan, '{picks,0,why}', '"Mejor ajuste"') where tenant_id = pg_temp.i(1);
select pg_temp.modo('on');
select ok(pg_temp.oferta(31) @> '{"item_id":"100","state":"ok"}' and not pg_temp.oferta(31) ?| array['other','maybe'],
  'si ya decidió el comprador, no se ofrece una segunda alternativa');
select ok(pg_temp.oferta(32) -> 'other' @> '{"item_id":"100","counts":true,"fits":true,"brand":"ALFA","why":"Mejor ajuste"}',
  'sin variante conocida manda la propuesta con marca y motivo, aunque haya algo más barato');
update public.purchase_options set fits = 'doubt' where tenant_id = pg_temp.i(1) and need_key = 'pastillas:z1' and fits = 'yes';
select is(pg_temp.oferta(32) #>> '{other,item_id}', '903', 'sin opción de confianza vuelve a servir la búsqueda anterior');
update public.purchase_options set fits = 'yes' where tenant_id = pg_temp.i(1) and need_key = 'pastillas:z1' and item_id not in ('902','903');

-- Una decisión de dejar fuera cubre ambas ramas, aun con alternativas baratas.
create function pg_temp.dejar(motivo text) returns void language sql as $$
  update public.aliexpress_plans set plan = plan || jsonb_build_object('picks', '[]'::jsonb,
    'left', jsonb_build_array(jsonb_build_object('need', 'pastillas:z1', 'kind', motivo, 'why', 'Resolver en el taller')))
   where tenant_id = pg_temp.i(1)
$$;
create function pg_temp.omitidas() returns boolean language sql as $$
  select count(*) = 2 and bool_and(coalesce(o.offer @> '{"state":"skipped","why":"Resolver en el taller"}'
    and not o.offer ?| array['other','maybe'], false))
    from public.aliexpress_offers_internal(pg_temp.i(1)) o where o.product_id in (pg_temp.i(31), pg_temp.i(32))
$$;
select pg_temp.dejar('wait');
select ok(pg_temp.oferta(31) ->> 'state' = 'ok' and pg_temp.oferta(32) ? 'other', 'esperar una campaña no quita la opción');
select pg_temp.dejar('local');
select ok(pg_temp.omitidas(), 'si se compra en Chile queda el motivo y ninguna alternativa');
select is((select jsonb_build_array(o.things, o.units, o.payable, o.listed, o.needs, o.apart #> '{0,state}', o.apart #> '{0,why}')
             from public.stock_orders_internal(pg_temp.i(1)) o where o.supplier_id = pg_temp.i(21)),
  '[0,0,0,0,[],"skipped","Resolver en el taller"]'::jsonb, 'aun si era la única línea queda aparte sin cobrarla');
select ok(public.purchase_brief_internal(pg_temp.i(1)) -> 'needs' @> '[{"need":"pastillas:z1"}]'::jsonb,
  'la próxima revisión puede reconsiderar lo que quedó aparte');
select pg_temp.dejar('not_worth');
select ok(pg_temp.omitidas(), 'tampoco se ofrece lo que no conviene');
select pg_temp.dejar('no_option');
select ok(pg_temp.omitidas(), 'sin opción segura no se cuela una sugerencia antigua');
select pg_temp.modo('shadow');
select ok(pg_temp.oferta(31) ->> 'state' = 'ok' and pg_temp.oferta(32) ? 'other', 'en sombra el plan no deja nada afuera');
select pg_temp.modo('on');
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id)
values (pg_temp.i(1), 'need:pastillas:z1', 1, 'need', pg_temp.i(21), 'pastillas:z1', pg_temp.i(31), 2, pg_temp.i(41));
select ok(pg_temp.oferta(31) ->> 'state' = 'ok' and pg_temp.oferta(32) ? 'other', 'lo que se puso a mano sí se puede comprar');
select is((select jsonb_build_array(o.things, o.units, o.payable > 0)
             from public.stock_orders_internal(pg_temp.i(1)) o where o.supplier_id = pg_temp.i(21)),
  '[1,2,true]'::jsonb, 'la compra manual vuelve al total con la cantidad indicada');
update public.stock_cart_lines set quantity = 0 where tenant_id = pg_temp.i(1) and line_key = 'need:pastillas:z1';
select ok(pg_temp.omitidas(), 'una línea en cero no fuerza una compra');
update public.aliexpress_plans set checked_at = now() - interval '37 hours' where tenant_id = pg_temp.i(1);
select ok(pg_temp.oferta(31) ->> 'state' = 'ok' and pg_temp.oferta(32) ? 'other', 'un plan vencido ya no deja cosas afuera');
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id)
values (pg_temp.i(1), 'product:' || pg_temp.i(21) || ':' || pg_temp.i(31), 1, 'product', pg_temp.i(21), 'pastillas:z1', pg_temp.i(31), 4, pg_temp.i(41));
select ok(public.purchase_brief_internal(pg_temp.i(1)) -> 'needs' @> '[{"need":"fijo","fixed":true,"must":true}]'::jsonb,
  'una ficha puesta a mano cuenta para el cupón y no se puede cambiar');

-- 7. La marca y las publicaciones encontradas -----------------------------------------------

insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(36), 'pastillas:z1', 0, current_date - 541, 900, pg_temp.i(21));
create function pg_temp.sin_marca() returns boolean language sql as $$
  select exists (select 1 from public.purchase_brands_sold_internal(pg_temp.i(1), 'pastillas:z1') b where b.brand_key is null)
$$;
select is(pg_temp.sin_marca(), false, 'una ficha sin marca y sin movimiento reciente no basta');
update public.stock_need_products set bought_on = current_date - 540 where tenant_id = pg_temp.i(1) and product_id = pg_temp.i(36);
select is(pg_temp.sin_marca(), true, 'una compra de hace 540 días todavía cuenta');
update public.stock_need_products set sold_year = 1, bought_on = null, bought_cost = null where tenant_id = pg_temp.i(1) and product_id = pg_temp.i(36);
select is(pg_temp.sin_marca(), true, 'una venta en el año también cuenta');
update public.stock_need_products set sold_year = 0 where tenant_id = pg_temp.i(1) and product_id = pg_temp.i(36);
insert into public.part_grades (tenant_id, kind, product_id, grade, reason, source)
values (pg_temp.i(1), 'pastillas', pg_temp.i(36), 3.5, 'cumple', 'claude');

-- Los límites se aplican a los antecedentes del hallazgo. La cotización trae más reseñas.
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, differs, units, reviews, sold, seen, alike, confirmed, confirmed_at)
select pg_temp.i(1), pg_temp.i(f.producto), f.item, '91', f.veredicto, case when f.veredicto = 'unsure' then 'Duda de calce' end,
       7, f.resenas, f.ventas, 'b', 1, f.si,
       case when f.si is not null then now() end
  from (values (36,'900','same',20,50,null), (31,'901','same',20,50,null),
               (36,'904','unsure',20,50,true), (36,'905','same',20,50,false),
               (36,'906','same',20,49,null), (36,'907','same',19,50,null),
               (36,'908','same',20,50,null), (36,'909','same',20,50,null),
               (33,'910','same',20,50,null)) f(producto,item,veredicto,resenas,ventas,si);
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping,
                                     shipping_has_tax, stock, rating, sold, store, store_id, reviews, read_at)
select pg_temp.i(1), f.item_id, f.sku_id, 1, 'ok', 'CLP', 13500, false, 0, true, 80, 4.9, '108', 'Tienda Lago', 'l9', 74,
       case when f.item_id = '908' then now() - interval '8 days' else now() end
  from public.aliexpress_finds f
 where f.tenant_id = pg_temp.i(1) and f.sku_id = '91' and f.item_id <> '909';
create temporary table encontradas as
  select o.* from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.sku_id = '91';
select is((select array_agg(item_id order by item_id) from encontradas), array['900','901','910'],
  'quedan fuera las dudosas, rechazadas, sin respaldo o sin cotización vigente');
select is((select jsonb_build_array(units, trusted, said -> 'grade') from encontradas where item_id = '900'),
  '[7,true,3.5]'::jsonb, 'una coincidencia firme puede entrar sin marca ni evaluación de la variante');
select is((select jsonb_build_array(said -> 'brand', said -> 'grade') from encontradas where item_id = '901'),
  '["Alfa",3.5]'::jsonb, 'la publicación toma la marca y nota del producto');
select is((select jsonb_build_array(trusted, said -> 'grade') from encontradas where item_id = '910'),
  '[false,1.5]'::jsonb, 'un hallazgo sigue sujeto a la nota mínima');

select pg_temp.como('authenticated');
select is(public.purchase_option_say_v1('pastillas:z1', '900', '91', 'listing_yes') ->> 'key', 'pastillas:z1',
  'el equipo puede elegir una coincidencia por foto desde la ficha');
select ok((select o.said ? 'chosen' from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o
            where o.item_id = '900'), 'la elección por foto queda fija como las demás');
select throws_ok($$select public.purchase_option_say_v1('pastillas:z1','905','91','listing_yes')$$,
  '22023','purchase_option_unknown','una foto descartada no se convierte en opción');
update public.purchase_lessons set retired_at = clock_timestamp()
 where tenant_id = pg_temp.i(1) and rule = 'listing_yes' and retired_at is null;

-- Una referencia antigua a una marca de otro taller no debe revelar su nombre.
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(34), 'pastillas:z1', 1, current_date - 90, 900, pg_temp.i(21)),
  (pg_temp.i(1), pg_temp.i(35), 'pastillas:z1', 1, current_date - 90, 900, pg_temp.i(21));
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen, confirmed, confirmed_at) values
  (pg_temp.i(1), pg_temp.i(34), '911', '94', 'same', 4, 74, 108, 'a', true, now()),
  (pg_temp.i(1), pg_temp.i(35), '912', '95', 'same', 4, 74, 108, 'a', true, now());
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping,
                                     shipping_has_tax, stock, rating, sold, store, store_id, reviews, read_at) values
  (pg_temp.i(1), '911', '94', 2, 'ok', 'CLP', 18500, false, 0, true, 80, 4.9, '108', 'Tienda Sur', 's9', 74, now()),
  (pg_temp.i(1), '912', '95', 2, 'ok', 'CLP', 18500, false, 0, true, 80, 4.9, '108', 'Tienda Sur', 's9', 74, now());
select is((select count(*) from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') where item_id in ('911','912')),
  2::bigint, 'también se consideran hallazgos ya confirmados');
select is(pg_temp.oferta(34) #>> '{usual,brand}', 'Giroazul', 'la compra permite la marca global');
select ok(pg_temp.oferta(35) ? 'usual' and (pg_temp.oferta(35) #>> '{usual,brand}') is distinct from 'Nubegris',
  'al reemplazar tampoco se dice la marca de otra empresa');
select ok(not exists (select 1 from public.purchase_options_internal(pg_temp.i(1), 'pastillas:z1') o where o.said ->> 'brand' = 'Nubegris'),
  'la ficha no importa la marca ajena desde una publicación');

-- 8. Quién escribe ---------------------------------------------------------------------------

select pg_temp.como('authenticated');
select throws_ok($$select public.save_purchase_plan(pg_temp.i(1), pg_temp.i(90), '{}', null, null)$$, '42501', null, 'sólo el servidor guarda un plan');
select throws_ok($$select public.redeem_purchase_plan(pg_temp.i(1), 'x')$$, '42501', null, 'ni lo pide cualquiera');
select is((select count(*)::integer from pg_policies where schemaname = 'public' and tablename = 'aliexpress_plans'), 0, 'la tabla se lee sólo por sus funciones');

select * from finish();
rollback;
