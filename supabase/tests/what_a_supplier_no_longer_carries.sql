begin;
select no_plan();

-- Lo que un proveedor dejó de traer no va solo en su pedido (20261231630000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0ce60000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;

select is((select string_agg(r, ', ') from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, 'public.supplier_left_brands_internal(uuid)', 'execute')), null, 'es de adentro');

-- ---------------------------------------------------------------------------
-- Dos proveedores. La Distribuidora trae dos marcas y va a dejar una. Se vende una cámara de cada una por semana.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.k(1), 'Taller Marcas', 'marcas@example.invalid', 'America/Santiago', true),
  (pg_temp.k(2), 'Taller Ajeno', 'ajeno-marcas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.k(91), 'authenticated', 'authenticated', 'equipo-marcas@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.k(91);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.k(91), pg_temp.k(1), 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values (pg_temp.k(11), pg_temp.k(1), 'Cámaras', 'Componentes / Ruedas / Cámaras', 3);
insert into public.product_brands (id, tenant_id, name, is_active) values
  (pg_temp.k(21), null, 'Marca Se Va', true), (pg_temp.k(22), null, 'Marca Queda', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.k(31), pg_temp.k(1), 'Distribuidora', 'https://distribuidora.example.invalid', true),
  (pg_temp.k(32), pg_temp.k(1), 'Otra', null, true),
  (pg_temp.k(39), pg_temp.k(2), 'Ajena', null, true);
insert into public.supplier_credentials (tenant_id, supplier_id, credential_kind, credential_key, origin_url, label, vault_secret_id, updated_at) values
  (pg_temp.k(1), pg_temp.k(31), 'portal_password', 'default', 'https://distribuidora.example.invalid', 'Portal', pg_temp.k(731), clock_timestamp() - interval '1 day');
insert into public.stock_supplier_cycles (tenant_id, supplier_id, every_days, lead_days) values (pg_temp.k(1), pg_temp.k(31), 40, 7), (pg_temp.k(1), pg_temp.k(32), 40, 7);
insert into public.supplier_brands (tenant_id, supplier_id, brand_id, official, source) values
  (pg_temp.k(1), pg_temp.k(31), pg_temp.k(21), true, 'records'), (pg_temp.k(1), pg_temp.k(31), pg_temp.k(22), false, 'records'),
  (pg_temp.k(1), pg_temp.k(32), pg_temp.k(21), false, 'records'), (pg_temp.k(1), pg_temp.k(32), pg_temp.k(22), false, 'records');
insert into public.supplier_brands (tenant_id, supplier_id, brand_id, source, removed_at) values (pg_temp.k(2), pg_temp.k(39), pg_temp.k(21), 'manual', now() - interval '1 year');
insert into public.products (id, tenant_id, name, sku, category_id, brand_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, created_at)
select pg_temp.k(v.n), pg_temp.k(1), v.name, 'MAR' || v.n, pg_temp.k(11), pg_temp.k(v.b), 0, 0, 12000, 3000, true, false, pg_temp.k(v.s), v.code, now() - interval '2 years'
  from (values (101, 'Cámara Uno 26x1.9 AV48', 21, 31, 'AA-1'), (102, 'Cámara Dos 29x1.9 FV48', 21, 31, 'AA-2'),
               (103, 'Cámara Tres 29x2.1 FV48', 22, 32, 'BB-1'), (104, 'Cámara Cuatro 20x1.9 AV48', 22, 31, 'AA-4')) v(n, name, b, s, code);
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select pg_temp.k(1), 'V-' || w, 'paid', now() - w * interval '7 days' - interval '1 day',
       (select jsonb_agg(jsonb_build_object('product_id', p.id, 'quantity', case p.id when pg_temp.k(102) then 2 else 1 end)) from public.products p where p.tenant_id = pg_temp.k(1))
  from generate_series(0, 51) w;
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, subtotal, total, status, date, created_at, tax_treatment)
select pg_temp.k(400 + v.n), pg_temp.k(1), pg_temp.k(v.s), 'C-' || v.n, v.net, round(v.net * 1.19), 'received', at.noon, at.noon, 'tax_included'
  from (values (1, 31, 90000, 60), (2, 32, 30000, 100), (3, 32, 30000, 300)) v(n, s, net, days)
 cross join lateral (select ((now() at time zone 'America/Santiago')::date - v.days + time '12:00') at time zone 'America/Santiago' as noon) at;
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount)
select pg_temp.k(1), pg_temp.k(400 + v.n), v.line, pg_temp.k(v.p), 'Línea', 10, 3000, 30000
  from (values (1, 1, 101), (1, 2, 102), (1, 3, 104), (2, 1, 103), (3, 1, 102)) v(n, line, p);
-- Dos trabajos esperan una: la que se le ha comprado sólo a la Distribuidora y la que también vendió Otra.
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(51), pg_temp.k(1), 'Cliente Prueba', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.k(61), pg_temp.k(1), pg_temp.k(51), 'Oxford', 'Uno');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, priority, client_request, total_cost, created_by)
select pg_temp.k(n), pg_temp.k(1), 'PG-MAR-' || n, pg_temp.k(51), pg_temp.k(61), 'ESPERANDO_REPUESTOS', 'NORMAL', 'Cambiar la cámara', 0, pg_temp.k(91) from unnest(array[201, 202]) n;
insert into public.supply_needs (id, tenant_id, origin_kind, mechanic_job_id, product_id, original_description, quantity, unit, identity_state, supply_state, usage_state, created_at) values
  (pg_temp.k(301), pg_temp.k(1), 'mechanic_job', pg_temp.k(201), pg_temp.k(101), 'Cámara 26', 1, 'unit', 'confirmed', 'open', 'pending', now()),
  (pg_temp.k(302), pg_temp.k(1), 'mechanic_job', pg_temp.k(202), pg_temp.k(102), 'Cámara 29', 1, 'unit', 'confirmed', 'open', 'pending', now());
set local session_replication_role = origin;
select public.refresh_stock_needs_internal(pg_temp.k(1));

create function pg_temp.soy(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p_user::text, true) $$;
-- «Distribuidora falta», «Distribuidora falta ya no trae Marca Se Va».
create function pg_temp.falta(p_key text) returns text language sql as $$
  select concat_ws(' ', n.buy->>'supplier', case when n.suggest > 0 then 'falta' else 'no falta' end, 'ya no trae ' || (n.buy->>'gone_brand'), case when n.buy ? 'gone' then 'marcada' end)
    from public.stock_needs_now_internal(pg_temp.k(1)) n where n.need_key = p_key $$;
-- Lo que lleva su pedido, sin lo de los trabajos.
create function pg_temp.pedido(p_supplier text) returns text language sql as $$
  select string_agg(l.value->>'key', ', ' order by l.value->>'key') from public.stock_orders_internal(pg_temp.k(1)) o
   cross join lateral jsonb_array_elements(o.needs) l where o.supplier = p_supplier and l.value->>'key' not like 'job:%' $$;
create function pg_temp.de_trabajos(p_supplier text) returns bigint language sql as $$
  select count(*) from public.stock_orders_internal(pg_temp.k(1)) o cross join lateral jsonb_array_elements(o.needs) l where o.supplier = p_supplier and l.value->>'key' like 'job:%' $$;
create function pg_temp.repuesto(p_job integer) returns text language sql as $$
  select concat_ws(' ', part->>'step', 'a ' || (part#>>'{buy,supplier}'), (part#>>'{left,supplier}') || ' ya no trae ' || (part#>>'{left,brand}'))
    from jsonb_array_elements(public.job_parts_display_internal(pg_temp.k(1), array[pg_temp.k(p_job)], clock_timestamp(), false)) job
   cross join lateral jsonb_array_elements(job->'parts') part $$;
create function pg_temp.tienda() returns text language sql as $$
  select string_agg(plan.code, ', ' order by plan.code) from public.supplier_store_daily_plan_internal(pg_temp.k(1)) plan $$;
-- Todo lo que cambia, en una línea.
create function pg_temp.como_esta() returns text language sql as $$
  select concat_ws(' · ', pg_temp.falta('camara:26:auto'), pg_temp.falta('camara:29:francesa'), pg_temp.falta('camara:20:auto'), pg_temp.pedido('Distribuidora'),
                   pg_temp.de_trabajos('Distribuidora'), pg_temp.repuesto(201), pg_temp.repuesto(202), pg_temp.tienda()) $$;

-- ---------------------------------------------------------------------------
-- 1. Mientras la trae, todo se le pide a ella.
create temp table antes as select pg_temp.como_esta() as linea;
select is((select linea from antes), 'Distribuidora falta · Distribuidora falta · Distribuidora falta · camara:20:auto, camara:26:auto, camara:29:francesa · 2 · missing a Distribuidora · missing a Distribuidora · AA-1, AA-2, AA-4',
  'las tres cosas y los dos repuestos van en su pedido');
select is((select count(*)::integer from public.supplier_left_brands_internal(pg_temp.k(1))), 0, 'lo que dejó el proveedor de otro taller no cuenta');

-- 2. Avisó que la deja mañana: hoy todavía se le puede pedir.
update public.supplier_brands set removed_at = clock_timestamp() + interval '1 day' where tenant_id = pg_temp.k(1) and supplier_id = pg_temp.k(31) and brand_id = pg_temp.k(21);
select is(pg_temp.como_esta(), (select linea from antes), 'con la fecha por venir, todo sigue como estaba');

-- ---------------------------------------------------------------------------
-- 3. La dejó. Alguien se la quita en su ficha.
update public.supplier_brands set removed_at = null where tenant_id = pg_temp.k(1) and supplier_id = pg_temp.k(31) and brand_id = pg_temp.k(21);
select pg_temp.soy(pg_temp.k(91));
select lives_ok($$select public.remove_supplier_brand_v1(pg_temp.k(1), pg_temp.k(31), pg_temp.k(21))$$, 'se le quita la marca en su ficha');
select is(pg_temp.falta('camara:26:auto'), 'Distribuidora falta ya no trae Marca Se Va marcada', 'no hay otra: sigue faltando y dice por qué');
select is(pg_temp.falta('camara:29:francesa'), 'Otra falta', 'la que tiene reemplazo se le pide a quien la tiene');
select is(pg_temp.falta('camara:20:auto'), 'Distribuidora falta', 'la otra marca se le sigue pidiendo');
select is(pg_temp.pedido('Distribuidora'), 'camara:20:auto', 'en su pedido queda lo que todavía trae');
select is((select concat_ws(' ', p->>'gone', p->>'gone_brand') from jsonb_array_elements(public.stock_needs_v1()->'needs') n cross join lateral jsonb_array_elements(n->'products') p
            where p->>'id' = pg_temp.k(102)::text), 'true Marca Se Va', 'la ficha sigue a la vista, con su marca');
select is((select substring(i->>'detail' from 'Distribuidora ya no trae[^.]*') from jsonb_array_elements(public.assistant_list_stock_needs_v1('camara 26', 'to_order', 5)->'items') i),
  'Distribuidora ya no trae Marca Se Va: no va en su pedido', 'el asistente lo dice igual');
select is(pg_temp.tienda(), 'AA-4', 'y su tienda no se lee por algo que ya no está');

-- Una persona lo puede pedir igual.
select lives_ok($$select public.stock_cart_save_v1(jsonb_build_object('kind', 'need', 'need_key', 'camara:26:auto', 'quantity', 2, 'supplier_id', pg_temp.k(31), 'product_id', pg_temp.k(101)), 0)$$, 'alguien la suma');
select is(pg_temp.pedido('Distribuidora'), 'camara:20:auto, camara:26:auto', 'y va');
select is((select r.data#>>'{buy,gone_brand}' from public.stock_cart_rows_internal(pg_temp.k(1)) r), 'Marca Se Va', 'en el carro también se dice');
set local session_replication_role = replica;
delete from public.stock_cart_lines where tenant_id = pg_temp.k(1);
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- 4. El repuesto que espera un trabajo.
select is(pg_temp.repuesto(202), 'missing a Otra', 'se le pide al último que todavía la trae');
select is(pg_temp.repuesto(201), 'missing Distribuidora ya no trae Marca Se Va', 'si no hay, no se propone a nadie y se dice quién la dejó');
select is(pg_temp.de_trabajos('Distribuidora') || ' y ' || pg_temp.de_trabajos('Otra'), '0 y 1', 'y cada uno va en el pedido que corresponde');

-- ---------------------------------------------------------------------------
-- 5. A quien la dejó tampoco se le ofrece lo que a otro le falta.
select public.remove_supplier_brand_v1(pg_temp.k(1), pg_temp.k(32), pg_temp.k(22));
select matches(pg_temp.falta('camara:29:francesa'), 'marcada$', 'ahora ninguno de los dos trae la suya');
select is((select string_agg(o.buy->>'supplier', ', ') from public.stock_order_offers_internal(pg_temp.k(1)) o where o.need_key = 'camara:29:francesa'), null, 'y no se ofrece al otro');
select public.save_supplier_brand_v1(pg_temp.k(1), pg_temp.k(32), pg_temp.k(22));

-- ---------------------------------------------------------------------------
-- 6. Se repone la marca y todo vuelve.
select lives_ok($$select public.save_supplier_brand_v1(pg_temp.k(1), pg_temp.k(31), pg_temp.k(21))$$, 'la vuelve a traer');
select is(pg_temp.como_esta(), (select linea from antes), 'como estaba al principio');

select * from finish();
rollback;
