-- El precio de hoy en AliExpress es el costo de lo que falta pedir (20261228100000).
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f228100-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.soy(n integer) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.i(n))::text, true);
  perform set_config('request.jwt.claim.sub', pg_temp.i(n)::text, true);
end
$$;
-- Las campañas de verdad dependen del día en que corre la prueba.
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.i(1), 'Precio de hoy A', 'a@example.invalid', 'America/Santiago', true), (pg_temp.i(2), 'Precio de hoy B', 'b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i(n), 'authenticated', 'authenticated', 'hoy' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from generate_series(11, 12) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.i(11), pg_temp.i(1), 'admin', '{}', true), (pg_temp.i(12), pg_temp.i(2), 'admin', '{}', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true), (pg_temp.i(22), pg_temp.i(1), 'Distribuidora Norte', null, true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service) values
  (pg_temp.i(31), pg_temp.i(1), 'Pastilla B01', 'H-1', 0, 0, 8000, 1400, true, false),
  (pg_temp.i(32), pg_temp.i(1), 'Cámara 29', 'H-2', 0, 0, 6000, 2000, true, false),
  (pg_temp.i(33), pg_temp.i(1), 'Freno trasero', 'H-3', 0, 0, 60000, 19000, true, false),
  (pg_temp.i(34), pg_temp.i(1), 'Freno delantero', 'H-4', 9, 9, 60000, 19000, true, false);
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'pastillas:b01', 'Pastillas de disco B01', 'Frenos', false, 52, 13, 12, 'always', 1, 1, 1),
  (pg_temp.i(1), 'camara:29:auto', 'Cámara 29, válvula auto', 'Cámaras', false, 52, 13, 12, 'always', 1, 1, 1),
  (pg_temp.i(1), 'freno-hidraulico:trasero', 'Freno hidráulico trasero', 'Frenos', false, 12, 3, 8, 'always', 0.2, 0.2, 0.2);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(31), 'pastillas:b01', 52, current_date - 90, 1400, pg_temp.i(21)),
  (pg_temp.i(1), pg_temp.i(32), 'camara:29:auto', 52, current_date - 90, 2000, pg_temp.i(22)),
  (pg_temp.i(1), pg_temp.i(33), 'freno-hidraulico:trasero', 12, current_date - 45, 19000, pg_temp.i(21));
insert into public.supplier_variant_resolution_revisions (
  id, tenant_id, supplier_id, listing_id, variant_key, revision_number, state, resolution_kind, option_evidence_hash, option_pack_count,
  option_unit_class, pack_evidence_conflict, edge_set_hash, operation_id, request_fingerprint, decision_source, decision_evidence, decision_evidence_hash)
select pg_temp.i(v.id), pg_temp.i(1), pg_temp.i(21), v.listing, v.variant, 1, 'active', v.kind, repeat('a', 64), v.pack, v.unit, false,
       repeat('b', 64), gen_random_uuid(), repeat('c', 64), 'operator_confirmed', '{}'::jsonb, repeat('d', 64)
  from (values (41, '1005000000000111', 'sku:111', 'homogeneous', 4, 'pair'), (42, '1005000000000222', 'sku:222', 'homogeneous', 4, 'pair'),
               (43, '1005000000000333', 'sku:333', 'composite', null, 'unknown'), (44, '1005000000000444', 'sku:444', 'single', null, 'piece'))
    as v(id, listing, variant, kind, pack, unit);
insert into public.supplier_variant_resolution_edges (tenant_id, revision_id, edge_ordinal, product_id, catalog_units_per_purchase, allocation_ratio, component_role) values
  (pg_temp.i(1), pg_temp.i(41), 1, pg_temp.i(31), 4, 1, 'homogeneous'), (pg_temp.i(1), pg_temp.i(42), 1, pg_temp.i(31), 4, 1, 'homogeneous'),
  (pg_temp.i(1), pg_temp.i(43), 1, pg_temp.i(34), 1, 0.5, 'front'), (pg_temp.i(1), pg_temp.i(43), 2, pg_temp.i(33), 1, 0.5, 'rear'),
  -- La cámara se compró alguna vez allá, pero la última fue en Norte.
  (pg_temp.i(1), pg_temp.i(44), 1, pg_temp.i(32), 1, 1, 'catalog_product');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping, shipping_has_tax, stock, days_min, days_max, read_at) values
  (pg_temp.i(1), '1005000000000111', '111', 2, 'ok', 'CLP', 6000, true, 0, true, 50, 12, 20, now()),
  (pg_temp.i(1), '1005000000000222', '222', 2, 'ok', 'CLP', 5000, true, 1000, true, 50, 10, 18, now()),
  (pg_temp.i(1), '1005000000000333', '333', 1, 'ok', 'CLP', 40000, false, 0, null, 5, 15, 25, now()),
  (pg_temp.i(1), '1005000000000444', '444', 6, 'ok', 'CLP', 900, true, 0, true, 90, 10, 18, now());
insert into public.company_settings (tenant_id, key, value) values (pg_temp.i(1), 'stock_forecast_mode', 'on');
set local session_replication_role = origin;

create function pg_temp.compra(p_need text) returns jsonb language sql as $$
  select n.buy from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = p_need
$$;
create function pg_temp.modo(p_value text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.i(1), 'aliexpress_prices_mode', p_value)
  on conflict (tenant_id, key) do update set value = excluded.value
$$;

select ok(not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r,
    unnest(array['public.aliexpress_prices_on_internal(uuid)', 'public.aliexpress_offers_internal(uuid)', 'public.stock_need_order_cost_internal(jsonb,numeric)', 'public.stock_need_whole_packs_internal(jsonb,integer)']) f
  where has_function_privilege(r, f, 'execute')), 'nadie las llama directo');

-- Apagado, nada cambia.
select is(pg_temp.compra('pastillas:b01') - 'image_url' - 'stock' - 'price' - 'sku' - 'supplier_id' - 'product_id' - 'bought_on',
  '{"name":"Pastilla B01","cost":1400,"supplier":"AliExpress"}'::jsonb, 'apagado manda la última compra');

create temporary table antes on commit drop as
  select n.need_key, n.suggest from public.stock_needs_now_internal(pg_temp.i(1)) n;
select pg_temp.modo('on');
-- La más barata puesta acá: $11.000 por ocho contra $12.000.
select is((pg_temp.compra('pastillas:b01') ->> 'cost')::numeric, 1375.00, 'encendido, el costo es el de hoy con su envío');
select is((pg_temp.compra('pastillas:b01') -> 'ali') - 'read_at' - 'arrives_from' - 'arrives_to' - 'bought_on',
  '{"state":"ok","item_id":"1005000000000222","sku_id":"222","units":4,"pack_cost":5000,"shipping_cost":1000,"stock":50,"unit_cost":1375.00,"paid":1400}'::jsonb,
  'con la variante, lo que trae el paquete y lo que se pagó antes');
select is((pg_temp.compra('pastillas:b01') #>> '{ali,arrives_to}')::date - (pg_temp.compra('pastillas:b01') #>> '{ali,arrives_from}')::date, 8, 'y cuándo llegaría');
select ok(not (pg_temp.compra('camara:29:auto') ? 'ali') and (pg_temp.compra('camara:29:auto') ->> 'cost')::numeric = 2000,
  'lo que ahora se le compra a otro conserva su costo');
select is((pg_temp.compra('freno-hidraulico:trasero') ->> 'cost')::numeric, 23800.00, 'de un juego, la mitad, con el IVA que falta');

select is((select n.suggest % 4 = 0 and n.suggest between antes.suggest and antes.suggest + 7
             from public.stock_needs_now_internal(pg_temp.i(1)) n join antes using (need_key) where n.need_key = 'pastillas:b01'),
  true, 'lo que se propone se completa hasta el paquete');
select is(array[public.stock_need_whole_packs_internal(pg_temp.compra('pastillas:b01'), 7), public.stock_need_whole_packs_internal(pg_temp.compra('pastillas:b01'), 0),
                public.stock_need_whole_packs_internal(pg_temp.compra('camara:29:auto'), 7)], array[8, 0, 7], 'siete de a cuatro son ocho, y lo demás queda igual');

-- Un paquete entra si, en promedio, sus unidades pagan (20261228150000).
create function pg_temp.de_a(p_units integer, p_price numeric) returns integer language plpgsql as $$
declare r integer;
begin
  set local session_replication_role = replica;
  update public.supplier_variant_resolution_edges set catalog_units_per_purchase = p_units where revision_id = pg_temp.i(42);
  update public.supplier_variant_resolution_revisions set option_pack_count = p_units where id = pg_temp.i(42);
  update public.aliexpress_quotes set price = p_price where tenant_id = pg_temp.i(1) and sku_id = '222';
  update public.aliexpress_quotes set state = case when p_units = 4 then 'ok' else 'out_of_stock' end where tenant_id = pg_temp.i(1) and sku_id = '111';
  set local session_replication_role = origin;
  select n.suggest into r from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = 'pastillas:b01';
  return r;
end $$;
select is(array[pg_temp.de_a(1, 1375), pg_temp.de_a(10, 12750)], array[11, 10], 'once, si vienen de a diez, son diez: los otros nueve se quedarían en el estante');
select is(pg_temp.de_a(100, 127500), 100, 'lo que hace falta se propone aunque venga en un paquete grande');
select is(pg_temp.de_a(4, 5000), 12, 'y de a cuatro, doce');

-- Lo que se paga.
select is(public.stock_need_order_cost_internal(pg_temp.compra('pastillas:b01'), 7), 11000::numeric, 'siete se piden en dos paquetes de cuatro');
select is(public.stock_need_order_cost_internal(pg_temp.compra('freno-hidraulico:trasero'), 1), 47600::numeric, 'de un juego se pagan los dos');
-- Si faltan los dos lados, un juego trae el par (20261228140000).
create function pg_temp.frenos() returns text language sql as $$
  select string_agg(n.label || ' ' || n.suggest || '+' || n.topup, ', ' order by n.need_key) from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key like 'freno%'
$$;
update public.products set stock_quantity = 0, inventory_qty = 0 where id = pg_temp.i(34);
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'freno-hidraulico:delantero', 'Freno hidráulico delantero', 'Frenos', false, 6, 2, 6, 'always', 0.1, 0.1, 0.1);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(34), 'freno-hidraulico:delantero', 6, current_date - 45, 19000, pg_temp.i(21));
select is(pg_temp.frenos(), 'Freno hidráulico delantero 0+0, Freno hidráulico trasero 3+0', 'lo pide el lado al que más le falta y el otro viene adentro');
update public.stock_needs set weekly_mean = 0.5, weekly_variance = 0.5 where tenant_id = pg_temp.i(1) and need_key = 'freno-hidraulico:delantero';
select is(pg_temp.frenos(), 'Freno hidráulico delantero 6+0, Freno hidráulico trasero 0+0', 'sea cual sea');
select pg_temp.modo('off');
select is(pg_temp.frenos(), 'Freno hidráulico delantero 6+0, Freno hidráulico trasero 3+0', 'sin el precio de hoy no se sabe que es un juego');
select pg_temp.modo('on');
update public.aliexpress_quotes set state = 'out_of_stock' where tenant_id = pg_temp.i(1) and sku_id = '333';
select is(pg_temp.frenos(), 'Freno hidráulico delantero 6+0, Freno hidráulico trasero 3+0', 'si el juego no se puede comprar, cada lado sigue faltando');
select is(public.stock_need_order_cost_internal(pg_temp.compra('freno-hidraulico:trasero'), 1), 38000::numeric, 'y cuesta lo que costó el juego entero');
update public.aliexpress_quotes set state = 'ok' where tenant_id = pg_temp.i(1) and sku_id = '333';
delete from public.stock_need_products where tenant_id = pg_temp.i(1) and need_key = 'freno-hidraulico:delantero';
delete from public.stock_needs where tenant_id = pg_temp.i(1) and need_key = 'freno-hidraulico:delantero';
update public.products set stock_quantity = 9, inventory_qty = 9 where id = pg_temp.i(34);
select is(public.stock_need_order_cost_internal(pg_temp.compra('camara:29:auto'), 3), 6000::numeric, 'lo demás, por unidad');
select is(public.stock_need_order_cost_internal(pg_temp.compra('pastillas:b01'), 0), 0::numeric, 'nada cuesta nada');

-- Todas las pantallas suman lo mismo.
select pg_temp.soy(11);
select is(public.aliexpress_connection_v1() - 'read_at', '{"state":"none","can_connect":true,"prices":true}'::jsonb, 'el carro sabe que rigen los precios de hoy');
select ok((public.aliexpress_connection_v1() ->> 'read_at')::timestamptz > now() - interval '1 minute', 'y cuándo se leyeron');
insert into public.aliexpress_reads (tenant_id) values (pg_temp.i(1));
select is(public.aliexpress_connection_v1() ->> 'reading', 'true', 'o que se están leyendo');
create function pg_temp.total() returns numeric language sql as $$
  select sum(public.stock_need_order_cost_internal(n.buy, n.suggest)) from public.stock_needs_now_internal(pg_temp.i(1)) n where n.suggest > 0
$$;
select ok(pg_temp.total() > 0, 'hay algo que pedir');
select is((select round(sum(o.net)) from public.stock_orders_internal(pg_temp.i(1)) o), round(pg_temp.total()), 'los pedidos que presenta «Hoy» suman ese total');

-- Y lo que se paga: IVA sólo a quien lo cobra aparte.
create function pg_temp.hoy() returns jsonb language sql as $$
  select jsonb_build_object('count', sum(o.things), 'net', sum(o.net), 'payable', case when bool_and(o.payable is not null) then sum(o.payable) end)
    from public.stock_orders_internal(pg_temp.i(1)) o
$$;
create function pg_temp.pagado(p_sin_iva uuid) returns numeric language sql as $$
  select round(sum(public.stock_need_order_cost_internal(n.buy, n.suggest)
                   * case when (n.buy ->> 'supplier_id')::uuid = p_sin_iva then 1 else 1.19 end))
    from public.stock_needs_now_internal(pg_temp.i(1)) n where n.suggest > 0
$$;
select is((pg_temp.hoy() ->> 'payable')::numeric, pg_temp.pagado(null), 'sin saber cómo cobra un proveedor, se le suma el IVA');
savepoint sin_iva;
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, total, tax_treatment)
values (pg_temp.i(61), pg_temp.i(1), 'HOY-1', pg_temp.i(21), 'AliExpress', now() - interval '50 days', 'received', 1000, 1000, 'no_tax');
set local session_replication_role = origin;
select is((pg_temp.hoy() ->> 'payable')::numeric, pg_temp.pagado(pg_temp.i(21)), 'a quien no lo cobra aparte no se le suma');
select ok((pg_temp.hoy() ->> 'payable')::numeric between (pg_temp.hoy() ->> 'net')::numeric + 1 and (pg_temp.hoy() ->> 'net')::numeric * 1.19 - 1,
  'así que el total queda entre lo neto y todo con IVA');
select ok(public.agent_today_line_internal('stock_buy', pg_temp.hoy(), now(), 'America/Santiago')
            like '%' || public.agent_money_internal((pg_temp.hoy() ->> 'payable')::numeric) || ' con IVA%', 'el asistente lee la misma cifra');
rollback to savepoint sin_iva;
savepoint sin_costo;
update public.stock_need_products set bought_cost = null where tenant_id = pg_temp.i(1) and need_key = 'camara:29:auto';
update public.products set cost = 0 where id = pg_temp.i(32);
select is((pg_temp.compra('camara:29:auto') ->> 'cost')::numeric, 0::numeric, 'una cosa sin costo conocido');
select is(pg_temp.hoy() -> 'payable', 'null'::jsonb, 'deja el total sin decir, y no a medias');
rollback to savepoint sin_costo;
savepoint sin_proveedor;
delete from public.stock_need_products where tenant_id = pg_temp.i(1) and need_key = 'camara:29:auto';
select is((select string_agg(need_key, ',') from public.stock_needs_now_internal(pg_temp.i(1)) where suggest > 0 and buy ->> 'supplier_id' is null),
  'camara:29:auto', 'una cosa que nunca se compró');
select is((pg_temp.hoy() ->> 'payable')::numeric,
  (select round(sum(public.stock_need_order_cost_internal(n.buy, n.suggest) * 1.19))
     from public.stock_needs_now_internal(pg_temp.i(1)) n where n.suggest > 0 and n.buy ->> 'supplier_id' is not null),
  'no está en ningún pedido y no suma, como en la lista');
rollback to savepoint sin_proveedor;
create temporary table dice on commit drop as
  select i from jsonb_array_elements(public.assistant_list_stock_needs_v1(null, 'to_order', 20) -> 'items') i;
select is((select max((i ->> 'mustOrderNet')::numeric) from dice), round(pg_temp.total()), 'y el asistente también');
select ok((select i ->> 'detail' like '%Precio de hoy en AliExpress con IVA y envío: % de 4, antes 1400 cada una y hoy 1375, llegaría entre el __-__ y el __-__%'
             from dice where i ->> 'need' = 'Pastillas de disco B01'), 'el asistente dice de dónde sale');
select ok((select max(octet_length(i ->> 'detail')) < 1536 from dice), 'dentro de lo que el asistente puede leer');
select is((select p ->> 'cost' from jsonb_array_elements(public.stock_needs_v1() -> 'needs') n, jsonb_array_elements(n -> 'products') p
            where n ->> 'key' = 'pastillas:b01'), '1375.00', 'la ficha de la lista trae el mismo costo');
select public.stock_cart_save_v1(jsonb_build_object('kind', 'need', 'supplier_id', pg_temp.i(21), 'product_id', pg_temp.i(31), 'need_key', 'pastillas:b01', 'quantity', 7));
select is(public.stock_needs_v1() #> '{cart,0,buy,ali,pack_cost}', '5000'::jsonb, 'y la línea que dejó el equipo en el carro');

-- Lo que cobra de verdad (20261228210000 y 20261229210000): el precio oficial con IVA, menos
-- lo que descuentan las tiendas y menos el cupón de la campaña en que se compra.
savepoint de_verdad;
create function pg_temp.pedido(n integer, p_day date, p_sale numeric, p_discount numeric, p_paid numeric, p_shop integer default 1) returns void language sql as $$
  insert into public.aliexpress_orders (tenant_id, order_id, status, created_text, currency, lines)
  values (pg_temp.i(p_shop), '82' || lpad(n::text, 14, '0'), 'FINISH', p_day::text || ' 08:00:21', 'CLP',
          jsonb_build_array(jsonb_build_object('sale', p_sale, 'discount', p_discount, 'paid', p_paid)))
$$;
create function pg_temp.descuento(p_shop integer default 1) returns numeric language sql as $$ select public.aliexpress_discount_internal(pg_temp.i(p_shop)) $$;
create function pg_temp.campana(p_from integer, p_off numeric) returns void language sql as $$
  insert into public.aliexpress_sales (starts_on, ends_on, name, state, off) values (current_date + p_from, current_date + p_from + 6, 'Inventada', 'seen', p_off) $$;
select pg_temp.pedido(1, current_date - 30, 10000, 1000, 10710), pg_temp.pedido(2, current_date - 30, 10000, 3250, 8033);
select is(pg_temp.descuento(), 0::numeric, 'con dos pedidos no se sabe qué fue cupón y qué de cada tienda');
select pg_temp.pedido(3, current_date - 30, 10000, 3250, 8033);
select is(pg_temp.descuento(), 0.17, 'con tres, el cupón es el 10 % que bajó todo parejo: lo demás es de las tiendas');
select pg_temp.campana(5, 0.10);
select is(pg_temp.descuento(), 0.25, 'y encima va el cupón de la campaña que viene');
savepoint campana;
update public.aliexpress_sales set starts_on = current_date + 30, ends_on = current_date + 36;
select is(pg_temp.descuento(), 0.17, 'una que está lejos no cuenta');
rollback to savepoint campana;
select pg_temp.pedido(4, current_date - 60, 10000, 0, 11900), pg_temp.pedido(5, current_date - 60, 10000, 5000, 5950), pg_temp.pedido(6, current_date - 60, 10000, 5000, 5950);
select is(pg_temp.descuento(), 0.25, 'las tiendas bajan más en campaña: una compra sin cupón no se mezcla');
savepoint sin_cupon;
delete from public.aliexpress_orders where tenant_id = pg_temp.i(1) and created_text like (current_date - 30)::text || '%';
select is(pg_temp.descuento(), 0.40, 'si es lo único que hay, vale');
rollback to savepoint sin_cupon;
select pg_temp.pedido(7, current_date - 400, 90000, 0, 107100), pg_temp.pedido(8, current_date - 30, 50000, null, 59500), pg_temp.pedido(9, current_date - 30, 50000, 0, 0);
select is(pg_temp.descuento(), 0.25, 'no cuentan el de hace más de un año, el que no lo dice ni el que no se pagó');
select is(pg_temp.descuento(2), 0.10, 'ni los de otro taller: a ése le queda sólo el cupón, que es para todos');
savepoint exagerado;
update public.aliexpress_sales set off = 0.49;
select is(pg_temp.descuento(), 0.5, 'y nunca más de la mitad');
rollback to savepoint exagerado;
-- El envío es gratis desde un monto por compra completa; el IVA se suma antes de descontar.
update public.aliexpress_quotes set price_has_tax = false, shipping = 2700, shipping_has_tax = null, free_over = 9000 where tenant_id = pg_temp.i(1) and sku_id = '222';
select is((pg_temp.compra('pastillas:b01') -> 'ali') - 'read_at' - 'arrives_from' - 'arrives_to' - 'bought_on',
  '{"state":"ok","item_id":"1005000000000222","sku_id":"222","units":4,"pack_cost":4463,"list_cost":5950,"shipping_cost":0,"free_over":9000,"stock":50,"unit_cost":1115.75,"paid":1400}'::jsonb,
  'lo que se pagaría, lo que sería sin descuento y desde cuánto no hay envío');
select is(public.stock_need_order_cost_internal(pg_temp.compra('pastillas:b01'), 7), 8926::numeric, 'el pedido suma lo que se pagaría');
select ok((select i ->> 'detail' like '%Precio de hoy en AliExpress con IVA y envío, menos el 25 % que suele bajar al pagar en una campaña con cupones: % de 4, antes 1400 cada una y hoy 1116 (sin ese descuento, 1488), llegaría%'
             from jsonb_array_elements(public.assistant_list_stock_needs_v1(null, 'to_order', 20) -> 'items') i where i ->> 'need' = 'Pastillas de disco B01'),
  'y el asistente dice las dos cifras');
rollback to savepoint de_verdad;

-- El precio de cada día queda guardado: uno por día y por variante.
create function pg_temp.dias() returns text language sql as $$
  select string_agg(d.day - current_date || ':' || coalesce(d.price::text, '-') || ':' || d.state, ' ' order by d.day)
    from public.aliexpress_price_days d where d.tenant_id = pg_temp.i(1) and d.sku_id = '222'
$$;
savepoint por_dia;
update public.aliexpress_quotes set price = 5200, read_at = (current_date - 1 + time '15:00') at time zone 'America/Santiago' where tenant_id = pg_temp.i(1) and sku_id = '222';
update public.aliexpress_quotes set price = 5100, read_at = (current_date + time '09:00') at time zone 'America/Santiago' where tenant_id = pg_temp.i(1) and sku_id = '222';
update public.aliexpress_quotes set price = 4900, read_at = (current_date + time '19:00') at time zone 'America/Santiago' where tenant_id = pg_temp.i(1) and sku_id = '222';
select is(pg_temp.dias(), '-1:5200:ok 0:4900:ok', 'el último de cada día');
update public.aliexpress_quotes set error = 'timeout', failed_at = now(), price = 1 where tenant_id = pg_temp.i(1) and sku_id = '222';
select is(pg_temp.dias(), '-1:5200:ok 0:4900:ok', 'una lectura que falló no cambia el del día');
rollback to savepoint por_dia;
select ok(not exists (select from unnest(array['anon', 'authenticated']) r where has_table_privilege(r, 'public.aliexpress_price_days', 'select'))
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.aliexpress_discount_internal(uuid)', 'public.keep_aliexpress_price_day_internal()']) f
                   where has_function_privilege(r, f, 'execute')), 'nadie lo mira ni lo llama directo');

-- La propuesta sin tocar se encarga tal cual: la base la compara con la suya.
savepoint encargo;
delete from public.stock_cart_lines where tenant_id = pg_temp.i(1);
select is(cardinality(public.stock_cart_ask_v1(pg_temp.i(21), (select jsonb_build_array(jsonb_build_object('kind', 'need', 'supplier_id', pg_temp.i(21),
    'product_id', n.buy ->> 'product_id', 'need_key', n.need_key, 'quantity', n.suggest, 'revision', 0))
  from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = 'pastillas:b01'))), 1, 'lo completado hasta el paquete se puede encargar');
rollback to encargo;

-- Cuando no se puede volver a comprar.
update public.aliexpress_quotes set state = 'out_of_stock' where tenant_id = pg_temp.i(1) and sku_id = '222';
select is(pg_temp.compra('pastillas:b01') #>> '{ali,sku_id}', '111', 'sin stock de una, la otra que ya se compró');
update public.aliexpress_quotes set state = 'sku_gone', price = null where tenant_id = pg_temp.i(1) and sku_id = '111';
select is(jsonb_build_object('c', pg_temp.compra('pastillas:b01') -> 'cost', 's', pg_temp.compra('pastillas:b01') #> '{ali,state}'),
  '{"c":1400,"s":"out_of_stock"}'::jsonb, 'si no queda ninguna, el costo de la última compra y por qué');
select is(public.stock_need_order_cost_internal(pg_temp.compra('pastillas:b01'), 7), 9800::numeric, 'y el pedido se suma con ése');
update public.aliexpress_quotes set state = 'ok', price = 5000, shipping = null where tenant_id = pg_temp.i(1) and sku_id = '222';
select is(jsonb_build_object('c', pg_temp.compra('pastillas:b01') -> 'cost', 's', pg_temp.compra('pastillas:b01') #> '{ali,state}'),
  '{"c":1400,"s":"unread"}'::jsonb, 'sin el envío no hay costo de hoy');
update public.aliexpress_quotes set shipping = 0, currency = 'USD' where tenant_id = pg_temp.i(1) and sku_id = '222';
select is(pg_temp.compra('pastillas:b01') #>> '{ali,sku_id}', '111', 'en otra moneda no se suma');
update public.aliexpress_quotes set currency = 'CLP', read_at = now() - interval '8 days' where tenant_id = pg_temp.i(1);
select ok(not (pg_temp.compra('pastillas:b01') ? 'ali') and (pg_temp.compra('pastillas:b01') ->> 'cost')::numeric = 1400, 'lo leído hace más de una semana no es el de hoy');

select is((select count(*)::integer from public.aliexpress_offers_internal(pg_temp.i(2))), 0, 'otro taller no ve nada');
select * from finish();
rollback;
