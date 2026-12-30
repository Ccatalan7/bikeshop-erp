begin;
select no_plan();

-- Lo que falta comprar se lee en la tienda de su proveedor una vez al día (20261231236000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0d060000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['public.supplier_store_daily_cap_internal(uuid)', 'public.supplier_store_daily_plan_internal(uuid, text)',
                       'public.supplier_store_same_code_internal(text, text)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')), null, 'lo de adentro es de adentro');
select is((select string_agg(r || ' ' || p, ', ') from unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p where has_table_privilege(r, 'public.supplier_store_daily_reads', p)), null, 'y el registro también');
select is((select string_agg(f, ', ') from unnest(array['public.supplier_store_next_read_v1(text, integer)', 'public.supplier_store_read_done_v1(uuid, text, jsonb, text, text, text, text)']) f
    where not has_function_privilege('authenticated', f::regprocedure, 'execute') or has_function_privilege('anon', f::regprocedure, 'execute')), null,
  'las dos puertas son de quien inició sesión');

-- ---------------------------------------------------------------------------
-- Un taller que compra en cinco sitios. Una cámara de cada uno, y dos de la primera tienda; se vende una por semana.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.k(1), 'Taller Lecturas', 'lecturas@example.invalid', 'America/Santiago', true),
  (pg_temp.k(2), 'Taller Ajeno', 'ajeno-lecturas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'persona-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[91, 92, 93]) n;
delete from public.user_profiles where user_id in (pg_temp.k(91), pg_temp.k(92), pg_temp.k(93));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.k(91), pg_temp.k(1), 'admin', '{}', true), (pg_temp.k(92), pg_temp.k(2), 'admin', '{}', true), (pg_temp.k(93), pg_temp.k(1), 'cashier', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values (pg_temp.k(11), pg_temp.k(1), 'Cámaras', 'Componentes / Ruedas / Cámaras', 3);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.k(31), pg_temp.k(1), 'Con cuenta', 'https://concuenta.example.invalid', true),
  (pg_temp.k(32), pg_temp.k(1), 'Con archivo', 'https://conarchivo.example.invalid', true),
  (pg_temp.k(33), pg_temp.k(1), 'AliExpress', 'https://www.aliexpress.com/', true),
  (pg_temp.k(34), pg_temp.k(1), 'Sin cuenta', 'https://sincuenta.example.invalid', true),
  (pg_temp.k(35), pg_temp.k(1), 'Otra con cuenta', 'https://otra.example.invalid', true);
insert into public.supplier_credentials (tenant_id, supplier_id, credential_kind, credential_key, origin_url, label, vault_secret_id, updated_at)
select pg_temp.k(1), pg_temp.k(n), 'portal_password', 'default', 'https://tienda-' || n || '.example.invalid', 'Portal', pg_temp.k(700 + n), clock_timestamp() - interval '1 day'
  from unnest(array[31, 32, 33, 35]) n;
insert into public.supplier_catalog_feeds (id, tenant_id, supplier_id, feed_key, format, endpoint_template, account_discount_percent, enabled, last_ok_at) values
  (pg_temp.k(51), pg_temp.k(1), pg_temp.k(32), 'archivo', 'mkr_csv_v1', 'https://example.invalid/a.csv?token={token}', 0, true, now() - interval '2 hours');
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, created_at)
select pg_temp.k(v.n), pg_temp.k(1), v.name, 'LEC' || v.n, pg_temp.k(11), 0, 0, 12000, 3000, true, false, pg_temp.k(v.s), v.code, now() - interval '2 years'
  from (values (101, 'Cámara Uno 26x1.9 AV48', 31, 'AA 1'), (102, 'Cámara Dos 29x1.9 FV48', 31, 'AA-2'), (103, 'Cámara Tres 20x1.9 AV48', 32, 'BB-1'),
               (104, 'Cámara Cuatro 24x1.9 AV48', 33, 'CC-1'), (105, 'Cámara Cinco 16x1.9 AV48', 34, 'DD-1'), (106, 'Cámara Seis 27.5x2.1 FV48', 35, 'EE-1')) v(n, name, s, code);
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select pg_temp.k(1), 'V-' || w, 'paid', now() - w * interval '7 days' - interval '1 day',
       (select jsonb_agg(jsonb_build_object('product_id', p.id, 'quantity', 1)) from public.products p where p.tenant_id = pg_temp.k(1))
  from generate_series(0, 51) w;
insert into public.website_settings (tenant_id, key, value)
select pg_temp.k(1), 'business_hours_json', jsonb_build_object('periods', (select jsonb_agg(jsonb_build_object('open', jsonb_build_object('day', d, 'time', '0000'),
       'close', jsonb_build_object('day', d, 'time', '2359'))) from generate_series(0, 6) d))::text;
set local session_replication_role = origin;
select public.refresh_stock_needs_all_internal();

create function pg_temp.regla(p_key text, p_value text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), p_key, p_value) on conflict (tenant_id, key) do update set value = excluded.value $$;
create function pg_temp.soy(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pg_temp.k(n)::text, true) $$;
-- «Con cuenta AA 1», o nada.
create function pg_temp.toca(p_idle integer default 900, p_device text default 'computador-del-taller') returns text language sql as $$
  select concat_ws(' ', r #>> '{read,supplierName}', r #>> '{read,code}') from public.supplier_store_next_read_v1(p_device, p_idle) r $$;
-- La última que se pidió, y contestarla.
create function pg_temp.ultima() returns uuid language sql as $$
  select read.id from public.supplier_store_daily_reads read where read.tenant_id = pg_temp.k(1) order by read.started_at desc limit 1 $$;
create function pg_temp.contesta(p_status text, p_offers jsonb default '[]', p_session text default 'signed_in') returns text language sql as $$
  select r ->> 'outcome' from public.supplier_store_read_done_v1(pg_temp.ultima(), p_status, p_offers, 'https://concuenta.example.invalid',
    case when p_status in ('ok', 'no_matches') then 'page_cards' end, p_session, '1.4.0') r $$;
-- Pasaron unos minutos.
create function pg_temp.pasan(p_time interval default '5 minutes') returns void language sql as $$
  update public.supplier_store_daily_reads set started_at = started_at - p_time, finished_at = finished_at - p_time where tenant_id = pg_temp.k(1) $$;
create function pg_temp.fila() returns text language sql as $$
  select concat_ws(' · ', read.outcome, read.price, read.price_note, read.quantity, read.in_stock, 'antes ' || read.price_before, 'costo ' || read.cost_before, read.cost_from_before, 'ahora ' || read.cost_now, read.cost_from_now)
    from public.supplier_store_daily_reads read where read.id = pg_temp.ultima() $$;
create function pg_temp.plan() returns text language sql as $$
  select string_agg(concat_ws(' ', plan.code, plan.done, 'espera ' || plan.waits), ', ' order by plan.code) from public.supplier_store_daily_plan_internal(pg_temp.k(1), 'computador-del-taller') plan $$;

-- ---------------------------------------------------------------------------
-- 1. Qué se lee: lo que la lista propone, de una tienda con la cuenta del taller y sin archivo.
select is((select count(*)::integer from public.stock_needs_now_internal(pg_temp.k(1)) n where n.suggest > 0), 6, 'faltan las seis');
select is(pg_temp.plan(), 'AA 1, AA-2, EE-1', 'ni la que manda su archivo, ni AliExpress, ni la tienda donde no hay cuenta');
select is((select count(*)::integer from public.supplier_store_daily_plan_internal(pg_temp.k(2))), 0, 'otro taller no lee lo de éste');

-- ---------------------------------------------------------------------------
-- 2. Apagada no lee nada y no vuelve a preguntar en horas.
select pg_temp.soy(91);
select is(public.supplier_store_next_read_v1('computador-del-taller', 9000) - 'authorityTenantId', '{"read": null, "wait": 21600}'::jsonb, 'sin ajuste está apagada');
select pg_temp.regla('supplier_store_daily', 'shadow');
select is(pg_temp.toca(), '', 'y cualquier otro valor también');
select pg_temp.regla('supplier_store_daily', 'on');
select pg_temp.soy(93);
select throws_ok($$select public.supplier_store_next_read_v1('computador-del-taller', 9000)$$, '42501', null, 'quien no ve las compras no lee por el taller');
select pg_temp.soy(91);
select throws_ok($$select public.supplier_store_next_read_v1('x', 9000)$$, '22023', null, 'sin decir qué computador es, no');

-- ---------------------------------------------------------------------------
-- 3. Cuándo: con el taller abierto, diez minutos sin que nadie toque el computador; cerrado, dos.
select is(public.supplier_store_next_read_v1('computador-del-taller', 300) - 'authorityTenantId', '{"read": null, "wait": 300}'::jsonb, 'abierto y recién usado: espera lo que falta');
insert into public.workshop_calendar_days (tenant_id, day, closed, name, origin)
select pg_temp.k(1), public.tenant_business_date(pg_temp.k(1), clock_timestamp()), true, 'Cerrado', 'workshop'
on conflict (tenant_id, day) do update set closed = true;
select is(public.supplier_store_next_read_v1('computador-del-taller', 30) - 'authorityTenantId', '{"read": null, "wait": 90}'::jsonb, 'cerrado, dos minutos');
select is((select count(*)::integer from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1)), 0, 'y mirar no anota nada');

-- ---------------------------------------------------------------------------
-- 4. De a una, con pausa, y una vez al día.
select is(pg_temp.toca(300), 'Con cuenta AA 1', 'cerrado, lee la primera');
select is(pg_temp.toca(), '', 'mientras una se lee no parte otra, ni en otro computador');
select is(pg_temp.contesta('ok', '[{"sku": "aa1", "name": "Cámara 29", "price": 2500, "priceNote": "neto", "inStock": true, "quantity": 7}, {"sku": "ZZ", "name": "Otra", "price": 1}]'), 'read', 'se leyó por su código, aunque la tienda lo escriba distinto');
select is(pg_temp.fila(), 'read · 2500 · neto · 7 · t · ahora 2500 · store', 'queda el precio, el stock y con qué se decide ahora');
select is(pg_temp.contesta('ok', '[{"sku": "aa1", "price": 9}]'), 'read', 'contestar otra vez');
select is(pg_temp.fila(), 'read · 2500 · neto · 7 · t · ahora 2500 · store', 'no la cambia');
select is((select count(*)::integer from public.supplier_store_readings where tenant_id = pg_temp.k(1)), 1, 'ni anota dos lecturas');
select is((select offers -> 0 ->> 'sku' from public.supplier_store_readings where tenant_id = pg_temp.k(1)), 'AA 1', 'la lectura queda con el código de la ficha');
select is(pg_temp.toca(), '', 'entre una y la otra hay una pausa');
select ok((select (public.supplier_store_next_read_v1('computador-del-taller', 900) ->> 'wait')::integer between 1 and 100), 'y dice cuánto');
select pg_temp.pasan();
select is(pg_temp.toca(), 'Otra con cuenta EE-1', 'la que sigue es de la otra tienda');
select is(pg_temp.contesta('no_matches'), 'not_there', 'la tienda no lo muestra');
select is(pg_temp.fila(), 'not_there', 'y eso no cambia el costo ni dice que no le queda');
select pg_temp.pasan();
select is(pg_temp.toca(), 'Con cuenta AA-2', 'después vuelve a la primera');
select is(pg_temp.contesta('ok', '[{"sku": "AA-2", "name": "Cámara 26", "price": 1800, "priceNote": "neto", "inStock": false}]'), 'read', 'se leyó');
select pg_temp.pasan();
select is(public.supplier_store_next_read_v1('computador-del-taller', 900) - 'authorityTenantId', '{"read": null, "wait": 10800}'::jsonb, 'leído todo, por hoy no se pregunta más');
select is(pg_temp.plan(), 'AA 1 read, AA-2 read, EE-1 not_there', 'el registro lo dice');

-- ---------------------------------------------------------------------------
-- 5. El costo de hoy la usa, y lo que no le queda no va solo en su pedido.
select pg_temp.regla('stock_cost_today', 'on');
select public.refresh_stock_prices_internal(pg_temp.k(1));
select is((select string_agg(concat_ws(' ', product.supplier_code, c.cost::integer, c.source, 'quedan ' || c.theirs, case when c.gone then 'no tiene' end), ' · ' order by product.supplier_code)
             from public.stock_costs_internal(pg_temp.k(1)) c join public.products product on product.id = c.product_id where product.supplier_id = pg_temp.k(31)),
  'AA 1 2500 store quedan 7 · AA-2 1800 store quedan 0 no tiene', 'el precio y el stock de su tienda');
select is((select string_agg(l.value->>'label', ', ' order by l.value->>'label') from public.stock_orders_internal(pg_temp.k(1)) o
   cross join lateral jsonb_array_elements(o.needs) l where o.supplier = 'Con cuenta'), (select n.label from public.stock_needs_now_internal(pg_temp.k(1)) n where n.need_key like 'camara:26%'),
  'su pedido lleva sólo la que tiene');
update public.supplier_store_readings set checked_at = checked_at - interval '4 days' where tenant_id = pg_temp.k(1);
select public.refresh_stock_prices_internal(pg_temp.k(1));
select is((select bool_or(c.gone) from public.stock_costs_internal(pg_temp.k(1)) c), false, 'un «no queda» de hace cuatro días ya no decide');
-- Lo que pierde cada una ordena la lista, y lo leído lo movió: aquí se prueba otra cosa.
select pg_temp.regla('stock_cost_today', 'off');

-- Al otro día se lee de nuevo, y queda qué cambió.
update public.supplier_store_daily_reads set day = day - 1 where tenant_id = pg_temp.k(1);
select pg_temp.pasan('1 day');
select is(pg_temp.toca(), 'Con cuenta AA 1', 'otro día, otra lectura');
select is(pg_temp.contesta('ok', '[{"sku": "AA 1", "name": "Cámara 29", "price": 2750, "priceNote": "neto", "inStock": true}]'), 'read', 'con otro precio');
select is(pg_temp.fila(), 'read · 2750 · neto · t · antes 2500 · costo 2500 · store · ahora 2750 · store', 'dice lo que costaba y lo que cuesta');

-- ---------------------------------------------------------------------------
-- 6. Al primer signo de que la tienda no quiere, no se le pregunta más ese día.
select pg_temp.pasan();
select is(pg_temp.toca(), 'Otra con cuenta EE-1', 'la otra tienda');
select is(pg_temp.contesta('login_required', '[]', 'signed_out'), 'sign_in', 'pide entrar');
select is((select count(*)::integer from public.supplier_store_readings where tenant_id = pg_temp.k(1) and supplier_id = pg_temp.k(35)), 1, 'el tropiezo no hace descansar al asistente');
select is(pg_temp.plan(), 'AA 1 read, AA-2, EE-1 espera sign_in', 'desde ese computador, a esa tienda no se le pregunta más hoy');
select is((select string_agg(plan.code, ' ' order by plan.code) from public.supplier_store_daily_plan_internal(pg_temp.k(1), 'otro-computador') plan where plan.done is null and plan.waits is null),
  'AA-2 EE-1', 'otro computador puede tener la sesión');
select pg_temp.pasan();
select is(pg_temp.toca(), 'Con cuenta AA-2', 'sigue');
select is(pg_temp.contesta('ok', '[{"sku": "AA-2", "name": "Cámara 26", "price": 3900}]', 'signed_out'), 'sign_in', 'un precio sin la cuenta es el del público: no sirve');
select is(pg_temp.fila(), 'sign_in · costo 1800 · store', 'y no queda como precio');

update public.supplier_store_daily_reads set day = day - 1 where tenant_id = pg_temp.k(1);
select pg_temp.pasan('1 day');
select is(pg_temp.toca(), 'Con cuenta AA 1', 'al otro día se intenta de nuevo');
select is(pg_temp.contesta('blocked'), 'blocked', 'una verificación');
select is(pg_temp.plan(), 'AA 1 blocked espera blocked, AA-2 espera blocked, EE-1', 'la frena entera');
update public.supplier_store_daily_reads set day = day - 1 where tenant_id = pg_temp.k(1);
select is(pg_temp.plan(), 'AA 1, AA-2, EE-1', 'descansa ese día');
update public.supplier_store_daily_reads set day = day - 1 where tenant_id = pg_temp.k(1);
insert into public.supplier_store_daily_reads (tenant_id, day, supplier_id, product_id, need_key, code, device, started_by, started_at, finished_at, outcome)
select pg_temp.k(1), public.tenant_business_date(pg_temp.k(1), clock_timestamp()) - 1, pg_temp.k(31), pg_temp.k(101), 'x', 'AA 1', 'computador-del-taller', pg_temp.k(91), now() - interval '1 day', now() - interval '1 day', 'blocked';
select is(pg_temp.plan(), 'AA 1 espera blocked, AA-2 espera blocked, EE-1', 'la segunda seguida, tres');
delete from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1);

-- Dos páginas seguidas que no se entienden.
select is(pg_temp.toca() || ' ' || pg_temp.contesta('unreadable'), 'Con cuenta AA 1 unreadable', 'una página que no se entendió');
select is(pg_temp.plan(), 'AA 1 unreadable, AA-2, EE-1', 'una sola no la frena');
select pg_temp.pasan();
select is(pg_temp.toca() || ' ' || pg_temp.contesta('site_down'), 'Otra con cuenta EE-1 down', 'una tienda caída');
select pg_temp.pasan();
select is(pg_temp.toca() || ' ' || pg_temp.contesta('ok', '[{"sku": "OTRO", "name": "x", "price": 1}]'), 'Con cuenta AA-2 unreadable', 'ofertas sin el código que se pidió no son la cosa');
select is(pg_temp.plan(), 'AA 1 unreadable espera unreadable, AA-2 unreadable espera unreadable, EE-1 down espera down', 'dos seguidas, sí');
delete from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1);

-- Lo que ayer no se pudo leer va al final: si no, las mismas frenarían a la tienda todos los días.
create function pg_temp.antes(p_product integer, p_outcome text, p_ago interval) returns void language sql as $$
  insert into public.supplier_store_daily_reads (tenant_id, day, supplier_id, product_id, need_key, code, device, started_by, started_at, finished_at, outcome)
  select pg_temp.k(1), public.tenant_business_date(pg_temp.k(1), clock_timestamp()) - ceil(extract(epoch from p_ago) / 86400)::integer, pg_temp.k(31), pg_temp.k(p_product),
         'x', 'xx', 'computador-del-taller', pg_temp.k(91), clock_timestamp() - p_ago, clock_timestamp() - p_ago, p_outcome $$;
create function pg_temp.orden() returns text language sql as $$
  select string_agg(plan.code, ', ' order by plan.turn) from public.supplier_store_daily_plan_internal(pg_temp.k(1), 'computador-del-taller') plan $$;
select is(pg_temp.orden(), 'AA 1, EE-1, AA-2', 'sin historia, el orden de la lista');
select pg_temp.antes(101, 'unreadable', '1 day'), pg_temp.antes(102, 'not_there', '1 day');
select is(pg_temp.orden(), 'EE-1, AA-2, AA 1', 'la que ayer no se entendió, al final; la que la tienda no muestra, en su lugar');
select is(pg_temp.toca() || ' ' || pg_temp.contesta('left'), 'Otra con cuenta EE-1 left', 'y se lee en ese orden');
delete from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1);
select pg_temp.antes(101, 'unreadable', '2 days'), pg_temp.antes(101, 'read', '1 day');
select is(pg_temp.orden(), 'AA 1, EE-1, AA-2', 'y si después se leyó, vuelve a su lugar');
delete from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1);
-- Con una ya leída hoy, dos silencios no son una página que cambió; cuatro, sí.
select pg_temp.antes(105, 'read', '0'), pg_temp.antes(105, 'unreadable', '0'), pg_temp.antes(105, 'unreadable', '0');
select is(pg_temp.plan(), 'AA 1, AA-2, EE-1', 'dos después de leer una no la frenan');
select pg_temp.antes(105, 'unreadable', '0'), pg_temp.antes(105, 'unreadable', '0');
select is(pg_temp.plan(), 'AA 1 espera unreadable, AA-2 espera unreadable, EE-1', 'cuatro, sí');
delete from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1);

-- Un sitio que no abre desde un computador puede abrir desde otro.
select is(pg_temp.toca() || ' ' || pg_temp.contesta('unreachable', '[]', null), 'Con cuenta AA 1 unreachable', 'desde aquí no abre');
select pg_temp.pasan();
select is(pg_temp.toca(), 'Otra con cuenta EE-1', 'éste sigue con otra tienda');
select is(pg_temp.contesta('ok', '[{"sku": "EE-1", "name": "Cámara 27.5", "price": 3000, "priceNote": "neto"}]'), 'read', 'que sí abre');
select pg_temp.pasan();
select is(pg_temp.toca(900, 'otro-computador'), 'Con cuenta AA 1', 'y otro computador lo intenta');

-- Alguien volvió a usar el computador: se suelta y se intenta otra vez, no más.
select is(pg_temp.contesta('left'), 'left', 'se suelta');
select pg_temp.pasan('15 minutes');
select is(pg_temp.toca(900, 'otro-computador') || ' ' || pg_temp.contesta('left'), 'Con cuenta AA 1 left', 'se intenta otra vez');
select pg_temp.pasan('15 minutes');
select is(pg_temp.toca(900, 'otro-computador'), 'Con cuenta AA-2', 'a la segunda pasa a la que sigue');
-- La app se cerró a medio leer.
select pg_temp.pasan('15 minutes');
select is(pg_temp.toca(900, 'otro-computador'), 'Con cuenta AA-2', 'una lectura que nadie terminó no frena a las demás');
delete from public.supplier_store_daily_reads where tenant_id = pg_temp.k(1);

-- El tope por tienda.
select pg_temp.regla('supplier_store_daily_cap', '1');
select is(pg_temp.toca() || ' ' || pg_temp.contesta('no_matches'), 'Con cuenta AA 1 not_there', 'con tope de una');
select is(pg_temp.plan(), 'AA 1 not_there espera cap, AA-2 espera cap, EE-1', 'la segunda queda para otro día');
select pg_temp.regla('supplier_store_daily_cap', 'muchas');
select is(public.supplier_store_daily_cap_internal(pg_temp.k(1)), 20, 'un tope mal escrito es el de siempre');

-- ---------------------------------------------------------------------------
-- 7. Nadie anota por otro.
select pg_temp.soy(92);
select throws_ok($$select public.supplier_store_read_done_v1(pg_temp.ultima(), 'left')$$, '22023', null, 'ni desde otro taller');
select pg_temp.soy(91);
select throws_ok($$select public.supplier_store_read_done_v1(gen_random_uuid(), 'left')$$, '22023', null, 'ni una lectura que no se pidió');
select pg_temp.pasan();
select pg_temp.toca();
select throws_ok($$select public.supplier_store_read_done_v1(pg_temp.ultima(), 'cualquiera')$$, '22023', null, 'ni con un resultado que no existe');
select ok((select bool_and(exists (select 1 from public.workshop_backup_policy_internal() p where p::text like '%supplier_store_daily_reads%'))), 'la recuperación del taller sabe del registro');

select * from finish();
rollback;
