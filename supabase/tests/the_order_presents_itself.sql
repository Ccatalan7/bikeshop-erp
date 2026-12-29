-- El pedido se presenta solo cuando le toca a su proveedor (20261229170000, 175000 y 200000).
--   * La base suma cada pedido como su carro: decisiones, publicaciones y repuestos de trabajos.
--   * Le toca por tiempo, si ya hay bastante; o antes, si en dos semanas se juntó lo de siempre.
--   * AliExpress espera su campaña con cupones, salvo que esperar cueste más.
--   * «Hoy» trae uno por proveedor y no da por hecho lo que nadie pidió.
--   * Suena una vez al día, con el taller abierto, y el mismo pedido no se repite esa semana.
-- Todo inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0de50000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.entra(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.k(n))::text, true),
         set_config('request.jwt.claim.sub', pg_temp.k(n)::text, true) $$;
-- El martes que viene (o el de hoy) a las 12:34 del taller, y cualquier otro momento desde ahí.
create function pg_temp.dia(p_days integer default 0, p_time time default '12:34') returns timestamptz language sql stable as $$
  select (current_date + (9 - extract(isodow from current_date)::integer) % 7 + p_days + p_time) at time zone 'America/Santiago' $$;

-- El último paso no sale a la red.
create temp table suena (shop uuid, notice uuid);
create or replace function public.ring_erp_notice_internal(p_tenant_id uuid, p_notice_id uuid)
returns void language sql as $$ insert into pg_temp.suena values (p_tenant_id, p_notice_id) $$;

-- 1. Quién puede -------------------------------------------------------------------

select ok(not exists (
  select from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
   where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
     and p.proname in ('stock_orders_internal', 'stock_supplier_turns_internal', 'stock_order_placed_internal', 'stock_order_notice_internal', 'present_stock_orders_internal',
                       'aliexpress_sale_internal', 'aliexpress_sale_words_internal')),
  'nada de esto se llama desde afuera');
select ok((select relrowsecurity from pg_class where oid = 'public.aliexpress_sales'::regclass)
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r where has_table_privilege(r, 'public.aliexpress_sales', 'select,insert,update,delete')),
  'las campañas tampoco');
select ok((select relrowsecurity from pg_class where oid = 'public.stock_order_presentations'::regclass)
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r where has_table_privilege(r, 'public.stock_order_presentations', 'select,insert,update,delete')),
  'lo presentado no se lee ni se escribe desde afuera');
select is((select disposition from public.workshop_backup_policy_internal() where table_name = 'stock_order_presentations'), 'exclude', 'recuperar un trabajo no lo toca');

-- 2. El taller ---------------------------------------------------------------------

-- Las campañas de verdad dependen del día en que corre la prueba.
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.k(n), 'Taller inventado ' || n, 'pedido' || n || '@example.invalid', 'America/Santiago', true from generate_series(1, 2) n;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'pedido' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from generate_series(11, 12) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.k(11), pg_temp.k(1), 'admin', '{}', true), (pg_temp.k(12), pg_temp.k(2), 'admin', '{}', true);
insert into public.website_settings (tenant_id, key, value)
select pg_temp.k(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object('open', jsonb_build_object('day', d, 'time', '1030'),
         'close', jsonb_build_object('day', d, 'time', case when d = 6 then '1530' else '1900' end))))::text from generate_series(1, 6) d;
delete from public.workshop_calendar_days where tenant_id in (pg_temp.k(1), pg_temp.k(2));
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.k(21), pg_temp.k(1), 'AliExpress', 'https://es.aliexpress.com', true), (pg_temp.k(22), pg_temp.k(1), 'Repuestos Uno', null, true),
  (pg_temp.k(23), pg_temp.k(1), 'Repuestos Dos', null, true), (pg_temp.k(24), pg_temp.k(2), 'De otro taller', null, true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, is_service, inventory_qty, stock_quantity)
select pg_temp.k(n), pg_temp.k(case when n = 36 then 2 else 1 end), 'Ficha inventada ' || n, 'PI-' || n, 9000, 1000, true, false, 0, 0 from generate_series(31, 38) n;
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean)
select pg_temp.k(t), key, label, 'Inventada', false, 0, 0, 0, 'order', 0, 0, 0
  from (values (1, 'a', 'Pastillas'), (1, 'b', 'Maza'), (1, 'c', 'Cadena'), (1, 'd', 'Neumático'), (2, 'z', 'Ajena')) v(t, key, label);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
select pg_temp.k(t), pg_temp.k(p), key, 1, current_date - 60, cost, pg_temp.k(s)
  from (values (1, 31, 'a', 1000, 21), (1, 32, 'b', 500, 21), (1, 33, 'c', 2000, 22), (1, 34, 'd', 1000, 23), (2, 36, 'z', 1000, 24)) v(t, p, key, cost, s);
insert into public.stock_need_choices (tenant_id, need_key, rhythm, min_units) values
  (pg_temp.k(1), 'a', 'always', 4), (pg_temp.k(1), 'b', 'order', 2), (pg_temp.k(1), 'c', 'order', 5), (pg_temp.k(1), 'd', 'order', 3), (pg_temp.k(2), 'z', 'order', 9);
insert into public.stock_supplier_cycles (tenant_id, supplier_id, every_days, lead_days) values
  (pg_temp.k(1), pg_temp.k(21), 45, 13), (pg_temp.k(1), pg_temp.k(22), 40, 7), (pg_temp.k(1), pg_temp.k(23), 40, 7), (pg_temp.k(2), pg_temp.k(24), 30, 7);
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, created_at, status, items, subtotal, total, tax_treatment)
select pg_temp.k(40 + n), pg_temp.k(t), 'PI-' || n, pg_temp.k(s), 'Inventada', pg_temp.dia(-d), pg_temp.dia(-d), st, '[]', total, total, trato
  from (values (1, 1, 21, 46, 'paid', 8000, 'no_tax'), (2, 1, 22, 15, 'received', 10000, 'tax_included'), (3, 1, 23, 50, 'received', 20000, 'tax_included'),
               (4, 2, 24, 90, 'paid', 1000, 'tax_included'), (5, 1, 22, 3, 'draft', 99000, 'tax_included')) v(n, t, s, d, st, total, trato);
set local session_replication_role = origin;
select pg_temp.entra(11);

-- 3. La cuenta del carro -------------------------------------------------------------

create function pg_temp.pedido(n integer) returns text language sql as $$
  select coalesce((select concat_ws(' · ', o.things, o.units, o.net::integer, coalesce(o.payable::integer::text, 'sin total'), o.counted::integer, nullif(o.gone, 0) || ' agotada', nullif(o.jobs, 0) || ' de un trabajo')
                     from public.stock_orders_internal(pg_temp.k(1)) o where o.supplier_id = pg_temp.k(n)), 'nada') $$;
create function pg_temp.pone(p jsonb) returns text language sql as $$
  select public.stock_cart_save_v1(p, coalesce((select c.revision from public.stock_cart_lines c where c.tenant_id = pg_temp.k(1) and not c.superseded and c.kind = p ->> 'kind'
      and (c.need_key is not distinct from p ->> 'need_key') and (p ->> 'kind' <> 'job' or c.job_part_id::text = p ->> 'job_part_id') limit 1), 0)) ->> 'ok' $$;
select is(pg_temp.pedido(21), '2 · 6 · 5000 · 5000 · 5000 · 1 agotada', 'lo que se propone, sin IVA a quien no lo cobra aparte');
select is(pg_temp.pedido(22), '1 · 5 · 10000 · 11900 · 11900', 'y con IVA a los demás');
select is((select count(*)::integer from public.stock_orders_internal(pg_temp.k(1))), 3, 'uno por proveedor, sólo de este taller');
select is((select jsonb_agg(n - 'supplier' order by n ->> 'key') from public.stock_orders_internal(pg_temp.k(1)) o cross join lateral jsonb_array_elements(o.needs) n where o.supplier_id = pg_temp.k(21)),
  '[{"key":"a","label":"Pastillas","suggest":4,"state":"none"},{"key":"b","label":"Maza","suggest":2,"state":"none"}]'::jsonb, 'con lo que lleva');
create function pg_temp.publicacion(p_verdict text, p_units integer, p_price numeric default 700) returns jsonb language sql as $$
  select jsonb_build_object('kind', 'listing', 'supplier_id', pg_temp.k(21), 'need_key', 'a', 'quantity', p_units, 'listing', jsonb_build_object('item_id', '123456', 'variant_key', 'sku:' || p_verdict,
    'variant', 'Una', 'title', 'Pieza inventada', 'url', 'https://www.aliexpress.com/item/123456.html', 'pack_size', 2, 'price', p_price, 'currency', 'CLP', 'shipping', 100, 'read_at', now(),
    'verdict', p_verdict, 'evidence', '{"facts":[]}'::jsonb)) $$;
savepoint carro;
select is(pg_temp.pone(jsonb_build_object('kind', 'need', 'supplier_id', pg_temp.k(21), 'need_key', 'a', 'product_id', pg_temp.k(31), 'quantity', 10)), 'true', 'alguien pide diez');
select is(pg_temp.pedido(21), '2 · 12 · 11000 · 11000 · 11000 · 1 agotada', 'vale lo que decidió');
select is(pg_temp.pone(jsonb_build_object('kind', 'need', 'supplier_id', pg_temp.k(21), 'need_key', 'a', 'product_id', pg_temp.k(31), 'quantity', 0)), 'true', 'o la saca');
select is(pg_temp.pedido(21), '1 · 2 · 1000 · 1000 · 1000', 'y ya no va');
select is(pg_temp.pone(jsonb_build_object('kind', 'need', 'supplier_id', pg_temp.k(23), 'need_key', 'a', 'product_id', pg_temp.k(31), 'quantity', 4)), 'true', 'la pasa a otro proveedor');
select is(pg_temp.pedido(21) || ' / ' || pg_temp.pedido(23), '1 · 2 · 1000 · 1000 · 1000 / 2 · 7 · 7000 · 8330 · 8330 · 1 agotada', 'y suma allá, con IVA');
rollback to savepoint carro;
select is(pg_temp.pone(pg_temp.publicacion('match', 4)), 'true', 'se elige una publicación que calza');
select is(pg_temp.pedido(21), '2 · 6 · 2500 · 2500 · 2500 · 1 agotada', 'ocupa el lugar de la de siempre, con su envío una vez');
rollback to savepoint carro;
select is(pg_temp.pone(pg_temp.publicacion('conflict', 4)), 'true', 'una que no calza');
select is(pg_temp.pedido(21), '3 · 10 · 6500 · 6500 · 6500 · 2 agotada', 'no cubre nada: van las dos');
rollback to savepoint carro;
select is(pg_temp.pone(jsonb_build_object('kind', 'product', 'supplier_id', pg_temp.k(22), 'product_id', pg_temp.k(35), 'quantity', 3)), 'true', 'una ficha que no se proponía');
select is(pg_temp.pedido(22), '2 · 8 · 13000 · 15470 · 15470', 'también va');
set local session_replication_role = replica;
update public.products set cost = 0 where id = pg_temp.k(35);
set local session_replication_role = origin;
select is(pg_temp.pedido(22), '2 · 8 · 10000 · sin total · 11900', 'sin el costo de algo no se dice un total a medias');
rollback to savepoint carro;

-- Un trabajo espera un repuesto que nadie ha pedido.
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(51), pg_temp.k(1), 'Ana Ejemplo', true);
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, client_request, arrival_date) values
  (pg_temp.k(52), pg_temp.k(1), pg_temp.k(51), 'PG-INV1', 'service', 'service', 'bike', 'Cambiar', now());
insert into public.supply_needs (id, tenant_id, origin_kind, original_description, quantity, mechanic_job_id, product_id, identity_state, usage_state, supply_state)
values (pg_temp.k(53), pg_temp.k(1), 'mechanic_job', 'Cambio', 1, pg_temp.k(52), pg_temp.k(37), 'confirmed', 'pending', 'open');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount)
values (pg_temp.k(1), pg_temp.k(42), 1, pg_temp.k(37), 'Cambio', 1, 7000, 7000);
set local session_replication_role = origin;
select is(pg_temp.pedido(22), '2 · 6 · 17000 · 20230 · 20230 · 1 de un trabajo', 'lo que espera un trabajo va en el mismo pedido');
select is((select o.needs #>> '{0,label}' from public.stock_orders_internal(pg_temp.k(1)) o where o.supplier_id = pg_temp.k(22)), 'Ficha inventada 37', 'y va primero');
select is(pg_temp.pone(jsonb_build_object('kind', 'job', 'supplier_id', pg_temp.k(22), 'job_part_id', pg_temp.k(53), 'product_id', pg_temp.k(37), 'quantity', 0)), 'true', 'se compra en otra parte');
select is(pg_temp.pedido(22), '1 · 5 · 10000 · 11900 · 11900', 'y sale del pedido');
rollback to savepoint carro;
select is((select string_agg(o.supplier || ' ' || o.payable, ', ' order by o.supplier) from public.stock_orders_internal(pg_temp.k(1), (select jsonb_agg(to_jsonb(n)) from public.stock_needs_now_internal(pg_temp.k(1)) n)) o),
  (select string_agg(o.supplier || ' ' || o.payable, ', ' order by o.supplier) from public.stock_orders_internal(pg_temp.k(1)) o), 'da lo mismo con las necesidades ya leídas');

-- 4. A quién le toca -----------------------------------------------------------------

create function pg_temp.toca(p_now timestamptz default pg_temp.dia()) returns text language sql as $$
  select coalesce(string_agg(t.supplier, ', ' order by t.loses desc, t.supplier), 'a nadie') from public.stock_supplier_turns_internal(pg_temp.k(1), p_now) t where t.due $$;
create function pg_temp.dia_local(p_days integer) returns date language sql stable as $$ select (pg_temp.dia(p_days) at time zone 'America/Santiago')::date $$;
create function pg_temp.campana(p_from integer, p_to integer, p_off numeric default 0.2, p_state text default 'seen') returns void language sql as $$
  insert into public.aliexpress_sales (starts_on, ends_on, name, state, off) values (pg_temp.dia_local(p_from), pg_temp.dia_local(p_to), 'Inventada', p_state, p_off) $$;
create function pg_temp.espera(p_now timestamptz default pg_temp.dia()) returns text language sql as $$
  select coalesce(string_agg(t.supplier, ', ' order by t.supplier), 'nadie') from public.stock_supplier_turns_internal(pg_temp.k(1), p_now) t where t.waits $$;
create function pg_temp.asistente() returns text language sql as $$
  select string_agg(distinct rtrim(said, '.'), ' | ')
    from jsonb_array_elements(public.assistant_list_stock_needs_v1(null, 'to_order', 20) -> 'items') r
   cross join lateral regexp_split_to_table(r.value ->> 'detail', '\. ') said where said ~ '^(Conviene esperar|Le toca pedido a AliExpress)' $$;
select is((select concat_ws(' ', t.last_on = (pg_temp.dia(-46) at time zone 'America/Santiago')::date, t.every_days, t.usual::integer) from public.stock_supplier_turns_internal(pg_temp.k(1), pg_temp.dia()) t where t.supplier_id = pg_temp.k(21)),
  't 45 8000', 'cuándo fue la última, cada cuánto y cuánto se le suele comprar; un borrador no cuenta');
select is(pg_temp.toca(), 'AliExpress, Repuestos Uno', 'a uno por tiempo, al otro porque ya juntó lo de siempre; un pedido chico espera');
select is(pg_temp.toca(pg_temp.dia(-2)), 'a nadie', 'antes de los 45 días, o de dos semanas, no');
savepoint turno;
update public.stock_need_choices set min_units = 30 where tenant_id = pg_temp.k(1) and need_key = 'd';
select is(pg_temp.toca() like '%Repuestos Dos%', true, 'cuando el chico crece, le toca');
rollback to savepoint turno;
set local session_replication_role = replica;
delete from public.purchase_invoices where supplier_id = pg_temp.k(21);
set local session_replication_role = origin;
select is(pg_temp.toca(), 'Repuestos Uno', 'a quien nunca se le compró nada no le toca solo');
rollback to savepoint turno;
insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, actor) values (pg_temp.k(1), pg_temp.k(21), pg_temp.k(31), 'a', 1, pg_temp.k(11));
select is(pg_temp.toca(), 'Repuestos Uno', 'recién pedido, ya no toca aunque falte su factura');
update public.stock_need_asks set cancelled_at = now() where tenant_id = pg_temp.k(1);
select is(pg_temp.toca(), 'AliExpress, Repuestos Uno', 'si no se pidió, vuelve');
rollback to savepoint turno;
insert into public.supplier_orders (tenant_id, supplier_id, origin, order_ref, ordered_at) values (pg_temp.k(1), pg_temp.k(22), 'mail', 'INV-1', pg_temp.dia(-1));
select is(pg_temp.toca(), 'AliExpress', 'un pedido leído de su correo también cuenta');
rollback to savepoint turno;

-- La campaña con cupones. AliExpress lleva 46 días, se le compra cada 45 y su carro suma $5.000.
select is((select count(*)::integer from public.stock_supplier_turns_internal(pg_temp.k(1), pg_temp.dia()) t where t.sale is not null or t.waits), 0, 'sin campañas conocidas todo sigue igual');
select pg_temp.campana(3, 9);
select is(pg_temp.toca() || ' / ' || pg_temp.espera(), 'Repuestos Uno / AliExpress', 'falta poco para su campaña: espera, y sólo AliExpress');
select is(pg_temp.toca(pg_temp.dia(3)) || ' / ' || pg_temp.espera(pg_temp.dia(3)), 'AliExpress, Repuestos Uno / nadie', 'el día en que abre, le toca');
select is(pg_temp.toca(pg_temp.dia(9)) || ' / ' || pg_temp.espera(pg_temp.dia(9)), 'AliExpress, Repuestos Uno / nadie', 'y hasta el último');
select is(pg_temp.toca(pg_temp.dia(10)), 'AliExpress, Repuestos Uno', 'pasada la última que se conoce, no espera nada');
select is((select t.sale - 'starts_on' - 'ends_on' from public.stock_supplier_turns_internal(pg_temp.k(1), pg_temp.dia()) t where t.supplier_id = pg_temp.k(21)),
  '{"name":"Inventada","open":false,"off":0.2,"saves":1250}'::jsonb, 'cuánto más se pagaría sin cupón: con él, $5.000; sin él, $6.250');
rollback to savepoint turno;
-- Con lo que falta, en dos semanas se pierden $3.000: en tres días, $643.
create function pg_temp.pierde(p_off numeric) returns text language sql as $$
  update public.aliexpress_sales set off = p_off;
  select concat_ws(' ', t.loses::integer, (t.sale ->> 'saves'), case when t.waits then 'espera' when t.due then 'le toca' end)
    from public.stock_supplier_turns_internal(pg_temp.k(1), pg_temp.dia(), (select jsonb_agg(to_jsonb(n) || '{"loses":2}') from public.stock_needs_now_internal(pg_temp.k(1)) n)) t
   where t.supplier_id = pg_temp.k(21) $$;
select pg_temp.campana(3, 9);
select is(pg_temp.pierde(0.2) || ' / ' || pg_temp.pierde(0.1), '3000 1250 espera / 3000 556 le toca', 'si esperar cuesta más de lo que baja el cupón, no espera');
rollback to savepoint turno;
select pg_temp.campana(22, 28);
select is(pg_temp.toca(), 'AliExpress, Repuestos Uno', 'ni espera más de tres semanas');
rollback to savepoint turno;
-- Un trabajo que espera su repuesto de AliExpress.
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(51), pg_temp.k(1), 'Ana Ejemplo', true);
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, client_request, arrival_date) values
  (pg_temp.k(52), pg_temp.k(1), pg_temp.k(51), 'PG-INV1', 'service', 'service', 'bike', 'Cambiar', now());
insert into public.supply_needs (id, tenant_id, origin_kind, original_description, quantity, mechanic_job_id, product_id, identity_state, usage_state, supply_state)
values (pg_temp.k(53), pg_temp.k(1), 'mechanic_job', 'Maza', 1, pg_temp.k(52), pg_temp.k(37), 'confirmed', 'pending', 'open');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount)
values (pg_temp.k(1), pg_temp.k(41), 1, pg_temp.k(37), 'Maza', 1, 7000, 7000);
set local session_replication_role = origin;
select is((select t.jobs from public.stock_supplier_turns_internal(pg_temp.k(1), pg_temp.dia()) t where t.supplier_id = pg_temp.k(21)), 1, 'un trabajo espera algo de AliExpress');
savepoint trabajo;
select pg_temp.campana(4, 9);
select is(pg_temp.espera(), 'nadie', 'el cliente no espera un cupón cuatro días');
rollback to savepoint trabajo;
select pg_temp.campana(3, 9);
select is(pg_temp.espera(), 'AliExpress', 'tres sí');
rollback to savepoint turno;
-- Con la campaña abierta se mira hasta la siguiente.
update public.stock_supplier_cycles set every_days = 60 where tenant_id = pg_temp.k(1) and supplier_id = pg_temp.k(21);
select is(pg_temp.toca(), 'Repuestos Uno', 'a los 60 días todavía no le toca');
select pg_temp.campana(-1, 5);
select is(pg_temp.toca(), 'Repuestos Uno', 'ni con campaña, si no iba a tocarle pronto');
select pg_temp.campana(14, 20);
select is(pg_temp.toca(), 'AliExpress, Repuestos Uno', 'si le iba a tocar antes de la siguiente, se aprovecha ésta');
rollback to savepoint turno;
select is(public.aliexpress_sale_words_internal('{"starts_on":"2027-01-01","ends_on":"2027-01-07","open":false}') || ' / ' || public.aliexpress_sale_words_internal('{"starts_on":"2027-09-28","ends_on":"2027-10-07","open":false}')
  || ' / ' || public.aliexpress_sale_words_internal('{"starts_on":"2027-01-01","ends_on":"2027-01-07","open":true}'),
  'del 1 al 7 de enero / del 28 de septiembre al 7 de octubre / hasta el 7 de enero', 'las fechas, como se dicen');
-- Lo que lee el asistente cabe en lo que acepta (512 bytes por dato) y dice las dos cosas.
create temp table ahora on commit drop as select (now() at time zone 'America/Santiago')::date as hoy;
insert into public.aliexpress_sales (starts_on, ends_on, name, state, off) select hoy + 3, hoy + 9, 'Inventada', 'expected', 0.2 from ahora;
set local session_replication_role = replica;
update public.purchase_invoices set date = now() - interval '50 days' where tenant_id = pg_temp.k(1) and status <> 'draft';
set local session_replication_role = origin;
select is(pg_temp.asistente(), 'Conviene esperar para pedirle a AliExpress: su próxima campaña con cupones sería '
  || (select public.aliexpress_sale_words_internal(jsonb_build_object('starts_on', hoy + 3, 'ends_on', hoy + 9, 'open', false)) from ahora) || ', y sin cupón su carro saldría cerca de $1.000 más', 'el asistente dice que conviene esperar, hasta cuándo y por qué');
update public.aliexpress_sales set starts_on = (select hoy - 1 from ahora), ends_on = (select hoy + 2 from ahora);
select is(pg_temp.asistente(), 'Le toca pedido a AliExpress: la última compra fue hace 50 días y se le compra cada 45; su carro ya está armado y hay campaña con cupones '
  || (select public.aliexpress_sale_words_internal(jsonb_build_object('starts_on', hoy - 1, 'ends_on', hoy + 2, 'open', true)) from ahora), 'y con campaña, que es el momento');
rollback to savepoint turno;

-- 5. «Hoy» ----------------------------------------------------------------------------

select is((select string_agg(concat_ws(' ', regexp_replace(item_key, '^.*(..):\d{4}-W\d\d$', '\1'), kind, grp, rank, data ->> 'count', data ->> 'payable', data #>> '{turn,supplier}', data #>> '{turn,days}'), ' | ' order by rank)
             from public.agent_today_stock_internal(pg_temp.k(1), null, pg_temp.dia()) where kind = 'stock_buy'),
  '21 stock_buy first 2 2 5000 AliExpress 46 | 22 stock_buy calm 4.01 1 11900 Repuestos Uno 15', 'una fila por pedido, primero donde ya no queda');
select is(public.agent_today_line_internal('stock_buy', (select data from public.agent_today_stock_internal(pg_temp.k(1), null, pg_temp.dia()) where kind = 'stock_buy' and rank = 2), now(), 'America/Santiago'),
  'Toca pedirle a AliExpress: 2 cosas ya en su carro · $5.000 con IVA · última compra hace 46 días · Pastillas, Maza', 'el asistente dice lo mismo');
select is(public.agent_today_title_internal('stock_buy', '{"turn":{"supplier":"AliExpress"}}'), 'Pedido a AliExpress', 'y así queda al hacerlo');
select is(public.agent_today_title_internal('stock_buy', '{"count":3}'), 'Lo que faltaba pedir', 'lo guardado antes se sigue leyendo');

set local session_replication_role = replica;
update public.purchase_invoices set date = now() - interval '50 days' where tenant_id = pg_temp.k(1) and status <> 'draft';
set local session_replication_role = origin;
create function pg_temp.hoy() returns text language sql as $$
  select string_agg(i.value #>> '{turn,supplier}', ', ' order by i.ordinality) from jsonb_array_elements(public.agent_today_v1() -> 'items') with ordinality i where i.value ->> 'kind' = 'stock_buy' $$;
create function pg_temp.termino() returns text language sql as $$
  select string_agg((i.snapshot ->> 'title') || ': ' || coalesce(i.outcome, 'pendiente'), ', ' order by i.snapshot ->> 'title') from public.agent_today_items i where i.tenant_id = pg_temp.k(1) and i.kind = 'stock_buy' $$;
select is(pg_temp.hoy(), 'AliExpress, Repuestos Uno', 'se ven los dos');
insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, actor) values (pg_temp.k(1), pg_temp.k(21), pg_temp.k(31), 'a', 1, pg_temp.k(11));
update public.stock_need_choices set min_units = 1 where tenant_id = pg_temp.k(1) and need_key = 'c';
select is(pg_temp.hoy(), null, 'uno se pidió y al otro ya casi no le falta nada');
select is(pg_temp.termino(), 'Pedido a AliExpress: done, Pedido a Repuestos Uno: moved', 'sólo el que se pidió queda hecho');
rollback to savepoint turno;

-- 6. El aviso -------------------------------------------------------------------------

create function pg_temp.presenta(p_now timestamptz default pg_temp.dia()) returns integer language sql as $$ select public.present_stock_orders_internal(p_now) $$;
create function pg_temp.presentados() returns text language sql as $$
  select string_agg(s.name || case when x.notice_id is null then '' else ' con aviso' end, ', ' order by x.day) from public.stock_order_presentations x join public.suppliers s on s.id = x.supplier_id $$;
select is(pg_temp.presenta(), 0, 'sin encenderlo, nada');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'stock_order_notice_mode', 'shadow');
savepoint sombra;
select is(pg_temp.presenta(), 1, 'en sombra lo anota');
select is(pg_temp.presentados() || ' ' || (select count(*) from suena), 'AliExpress 0', 'y no suena');
rollback to savepoint sombra;
update public.company_settings set value = 'on' where tenant_id = pg_temp.k(1) and key = 'stock_order_notice_mode';
select is(pg_temp.presenta(pg_temp.dia(0, '12:15')) + pg_temp.presenta(pg_temp.dia(0, '18:30')) + pg_temp.presenta(pg_temp.dia(0, '21:00')) + pg_temp.presenta(pg_temp.dia(-2)), 0, 'en las primeras dos horas, por cerrar, cerrado o en domingo, no');
select is(pg_temp.presenta(), 1, 'con el taller abierto se presenta');
select is((select title || ' | ' || body || ' | ' || route || ' | ' || (recipient_user_id is null) from public.erp_notifications where tenant_id = pg_temp.k(1) and type = 'stock_order_ready'),
  'Toca pedir a AliExpress · $5.000 | 2 cosas en el carro: Pastillas ×4, Maza ×2. Última compra hace 46 días. | /purchases/cart/' || pg_temp.k(21) || ' | true', 'a quién, cuánto, qué lleva y hace cuánto; abre ese carro');
select is((select count(*)::integer from suena s join public.stock_order_presentations x on x.notice_id = s.notice where s.shop = pg_temp.k(1)), 1, 'suena ése');
select is(pg_temp.presenta(pg_temp.dia(0, '13:34')), 0, 'una vez al día');
select is(pg_temp.presenta(pg_temp.dia(1)), 1, 'al otro día, el que sigue');
select is(pg_temp.presentados(), 'AliExpress con aviso, Repuestos Uno con aviso', 'cada uno con el suyo');
select is(pg_temp.presenta(pg_temp.dia(2)) + pg_temp.presenta(pg_temp.dia(6)), 0, 'el mismo pedido no se repite en la semana');
select is(pg_temp.presenta(pg_temp.dia(7)), 1, 'si nadie lo pidió, a la semana sí');
select is(pg_temp.presentados(), 'AliExpress con aviso, Repuestos Uno con aviso, AliExpress con aviso', 'el que más pierde');
rollback to savepoint sombra;
-- Con campaña, el aviso dice hasta cuándo y queda anotado con cuál se presentó.
update public.company_settings set value = 'on' where tenant_id = pg_temp.k(1) and key = 'stock_order_notice_mode';
select pg_temp.campana(-1, 3);
select is(pg_temp.presenta(), 1, 'con cupón se presenta');
select is((select n.body like '%hace 46 días. Con cupón hasta el %.' from public.erp_notifications n where n.tenant_id = pg_temp.k(1) and n.type = 'stock_order_ready'), true, 'y el aviso lo dice');
select is((select x.sale ->> 'name' from public.stock_order_presentations x where x.tenant_id = pg_temp.k(1)), 'Inventada', 'queda con qué campaña fue');
select is((select data #>> '{turn,sale,ends_on}' from public.agent_today_stock_internal(pg_temp.k(1), null, pg_temp.dia()) where data #>> '{turn,supplier}' = 'AliExpress'), pg_temp.dia_local(3)::text, '«Hoy» también lo sabe');
rollback to savepoint sombra;
update public.company_settings set value = 'on' where tenant_id = pg_temp.k(1) and key = 'stock_order_notice_mode';
select pg_temp.campana(3, 9);
select is(pg_temp.presenta(), 1, 'si AliExpress espera, se presenta el que sigue');
select is(pg_temp.presentados(), 'Repuestos Uno con aviso', 'y no se pierde el día');
rollback to savepoint sombra;
-- A quien se le escribe, en día de semana; una compra por internet, también el sábado.
insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, actor) values (pg_temp.k(1), pg_temp.k(21), pg_temp.k(31), 'a', 1, pg_temp.k(11));
select is(pg_temp.presenta(pg_temp.dia(4)), 0, 'el sábado no se le escribe a un proveedor');
update public.stock_need_asks set cancelled_at = now() where tenant_id = pg_temp.k(1);
select is(pg_temp.presenta(pg_temp.dia(4)), 1, 'AliExpress sí');
select is((select w.title || ' | ' || w.body from public.stock_order_notice_internal('Repuestos Uno', 5, null, '[{"label":"Cadena","suggest":5},{"label":"Maza","suggest":1},{"label":"Tee","suggest":2},{"label":"Asiento","suggest":1},{"label":"Pedal","suggest":2}]', null) w),
  'Toca pedir a Repuestos Uno | 5 cosas en el carro: Cadena ×5, Maza ×1, Tee ×2 y 2 más.', 'sin total o sin fecha no se inventa');
select is((select w.body from public.stock_order_notice_internal('AliExpress', 1, 1000, '[{"label":"Maza","suggest":1}]', 1, '{"open":true,"expected":true,"starts_on":"2027-01-01","ends_on":"2027-01-07"}') w),
  '1 cosa en el carro: Maza ×1. Última compra hace 1 día. Campaña esperada hasta el 7 de enero.', 'una fecha del año pasado no se da por segura');

-- 7. Lo que AliExpress cerró sin pagar ---------------------------------------------------

set local session_replication_role = replica;
insert into public.aliexpress_orders (tenant_id, order_id, noted_by, read_at, status, packages) values
  (pg_temp.k(1), '8300000000015678', 'person', now(), 'FINISH', '[]'), (pg_temp.k(1), '8300000000025678', 'person', now(), 'PLACE_ORDER_SUCCESS', '[]');
set local session_replication_role = origin;
select is((public.aliexpress_purchase_v1('8300000000015678') ->> 'state') || ' ' || (public.aliexpress_purchase_v1('8300000000025678') ->> 'state'), 'cancelled unpaid', 'cerrado sin pagar no está por pagar');

select * from finish();
rollback;
