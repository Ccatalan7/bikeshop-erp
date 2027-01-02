-- El presupuesto de compra sale del registro (20261230160000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado. El mes se prueba en un día fijo, el jueves 17-12-2026 a las 08:00; lo pedido, en el día en
-- que corre la prueba.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

create function pg_temp.t(n integer) returns uuid language sql immutable as $$ select ('d1600000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.i(n integer) returns uuid language sql immutable as $$ select ('d1600000-0000-4000-8000-0000000' || lpad(n::text, 5, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.t(n), 'Taller Presupuesto ' || n, 'presupuesto-' || n || '@example.invalid', 'America/Santiago', true from generate_series(1, 3) n;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i(n), 'authenticated', 'authenticated', 'presupuesto-u' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now() from generate_series(91, 94) n;
delete from public.user_profiles where user_id in (select pg_temp.i(n) from generate_series(91, 94) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.i(91), pg_temp.t(1), 'admin', '{"access_accounting":true}', true),
  (pg_temp.i(92), pg_temp.t(1), 'cashier', '{"access_purchases":true}', true),
  (pg_temp.i(93), pg_temp.t(1), 'mechanic', '{}', true),
  (pg_temp.i(94), pg_temp.t(2), 'admin', '{"access_accounting":true}', true);
insert into public.website_settings (tenant_id, key, value)
select tenant.id, 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from (select pg_temp.t(n) as id from generate_series(1, 3) n) tenant cross join generate_series(1, 6) d group by tenant.id
on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id in (select pg_temp.t(n) from generate_series(1, 3) n);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.i(31), pg_temp.t(1), 'Mayorista Uno'), (pg_temp.i(32), pg_temp.t(1), 'Mayorista Dos');

create function pg_temp.mes(p_at text default '2026-12-17 08:00', p_tenant integer default 1) returns jsonb language sql as $$
  select public.purchase_month_internal(pg_temp.t(p_tenant), p_at::timestamp at time zone 'America/Santiago') $$;
create function pg_temp.dice(p_month jsonb) returns text language sql as $$
  select concat_ws(' ', p_month->>'share', p_month->>'share_months', p_month->>'income', p_month->>'expected', p_month->>'budget', p_month->>'bought', p_month->>'ordered', p_month->>'left') $$;
create function pg_temp.compra(p_id integer, p_day text, p_total numeric, p_status text default 'received', p_tenant integer default 1) returns void language sql as $$
  insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, status, date, subtotal, total, balance, paid_amount)
  values (pg_temp.i(p_id), pg_temp.t(p_tenant), 'FC-PRE-' || p_id, case when p_tenant = 1 then pg_temp.i(31) end, 'Mayorista Uno', p_status, p_day::timestamp at time zone 'America/Santiago', p_total, p_total, 0, p_total) $$;
create function pg_temp.entra(p_user integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', pg_temp.i(p_user), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.i(p_user)::text, ''), true) $$;

-- 1. Lo de adentro no se llama desde afuera -------------------------------------------------------------------
select is((select string_agg(f || ' ' || r, ', ' order by f, r)
     from unnest(array['purchase_month_internal(uuid, timestamptz)', 'purchases_on_order_internal(uuid)', 'purchase_budget_v1()']) f cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), 'purchase_budget_v1() authenticated', 'sólo la puerta de quien compra');

-- 2. Un año: $100.000 cada día abierto, y una cuarta parte en compras -----------------------------------------
set local session_replication_role = replica;
insert into public.sales_invoices (id, tenant_id, invoice_number, status, source, subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment)
select pg_temp.i(20 + n), pg_temp.t(n), 'FV-PRE-' || n, 'paid', 'quick_sale', 1, 1, 0, 1, 1, 0, 'no_tax' from generate_series(1, 2) n;
create temp table medio on commit drop as select tenant_id, min(id::text)::uuid as id from public.payment_methods where tenant_id in (pg_temp.t(1), pg_temp.t(2)) and code = 'transfer' group by tenant_id;
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), pg_temp.t(1), pg_temp.i(21), 'FV-PRE-1', medio.id, 'dia-' || day::date, 100000, (day::date + time '12:00') at time zone 'America/Santiago'
  from medio cross join generate_series(timestamp '2025-11-01', timestamp '2026-12-16', interval '1 day') day
 where medio.tenant_id = pg_temp.t(1) and extract(isodow from day) < 7;
-- Las compras caen en cuatro meses del año: el mes suelto salta, el año no.
create temp table anio on commit drop as
select sum(payment.amount) as entro from public.sales_payments payment
 where payment.tenant_id = pg_temp.t(1) and payment.date >= '2025-12-01 00:00-03' and payment.date < '2026-12-01 00:00-03';
select pg_temp.compra(40 + n, (array['2026-01-15', '2026-04-02', '2026-07-30', '2026-11-20'])[n], (select entro from anio) / 16) from generate_series(1, 4) n;
set local session_replication_role = origin;

select is(pg_temp.dice(pg_temp.mes()), '25.0 12 1400000 2700000 675000 0 0 675000',
  'la cuarta parte de lo que entra: catorce días que ya entraron y trece que faltan');
select is((select string_agg(to_char((h->>'month')::date, 'MM') || ':' || ((h->>'bought')::numeric > 0)::integer, ' ' order by h->>'month') from jsonb_array_elements(pg_temp.mes()->'history') h),
  '12:0 01:1 02:0 03:0 04:1 05:0 06:0 07:1 08:0 09:0 10:0 11:1 12:0', 'cada mes con lo que entró y lo que se compró');
select is(pg_temp.mes()->'next', '{"month": "2027-01-01", "budget": 650000}'::jsonb, 'enero parte con lo suyo');
select is(pg_temp.mes()->>'week', '152000', 'y por semana');

-- 3. Lo comprado este mes, y lo que no cuenta -------------------------------------------------------------------
set local session_replication_role = replica;
select pg_temp.compra(51, '2026-12-10', 200000), pg_temp.compra(52, '2026-12-11', 999000, 'draft'), pg_temp.compra(53, '2026-12-11', 999000, 'cancelled'), pg_temp.compra(54, '2026-12-01', 50000, 'paid');
insert into public.purchase_credit_notes (id, tenant_id, purchase_invoice_id, credit_note_number, status, issue_date, reason_code, reason, net_amount, tax_amount, total_amount, idempotency_key, operation_id, journal_entry_id)
values (pg_temp.i(55), pg_temp.t(1), pg_temp.i(51), 'NC-PRE-1', 'posted', '2026-12-12 12:00-03', 'price_adjustment', 'Prueba', 20000, 0, 20000, 'nc-pre-1', gen_random_uuid(), gen_random_uuid()),
       (pg_temp.i(56), pg_temp.t(1), pg_temp.i(51), 'NC-PRE-2', 'voided', '2026-12-12 12:00-03', 'price_adjustment', 'Prueba', 70000, 0, 70000, 'nc-pre-2', gen_random_uuid(), gen_random_uuid());
set local session_replication_role = origin;
select is(pg_temp.dice(pg_temp.mes()), '25.0 12 1400000 2700000 675000 230000 0 445000', 'un borrador y una anulada no son compras; la nota de crédito vuelve');
select is(pg_temp.mes('2027-01-04 08:00')->>'bought', '0', 'el mes que sigue parte de nuevo');

-- 4. Si entra menos, hay menos ------------------------------------------------------------------------------------
create temp table antes on commit drop as select pg_temp.mes('2026-12-31 20:00') as m;
select is((select pg_temp.dice(m) from antes), '25.0 12 1400000 1400000 350000 230000 0 120000', 'terminado el mes, manda lo que entró');
set local session_replication_role = replica;
update public.sales_payments set amount = 50000 where tenant_id = pg_temp.t(1) and date >= '2026-12-01 00:00-03';
select is(pg_temp.dice(pg_temp.mes('2026-12-31 20:00')), '25.0 12 700000 700000 175000 230000 0 -55000', 'con la mitad, la mitad; y bajo cero es lo que se pasó');
update public.sales_payments set amount = 100000 where tenant_id = pg_temp.t(1) and date >= '2026-12-01 00:00-03';
set local session_replication_role = origin;

-- 5. Lo pedido que no tiene factura ---------------------------------------------------------------------------------
set local session_replication_role = replica;
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  (pg_temp.i(61), pg_temp.t(1), pg_temp.i(31), 'mail', 'PED-1', now() - interval '2 days', 90000, 'ok'),
  (pg_temp.i(62), pg_temp.t(1), pg_temp.i(32), 'mail', 'PED-2', now() - interval '45 days', 800000, 'ok'),
  (pg_temp.i(63), pg_temp.t(1), pg_temp.i(32), 'mail', 'PED-3', now() - interval '45 days', 7000, 'ok'),
  (pg_temp.i(64), pg_temp.t(1), pg_temp.i(32), 'mail', 'PED-4', now() - interval '9 days', 600000, 'ok'),
  (pg_temp.i(65), pg_temp.t(1), pg_temp.i(32), 'mail', 'PED-5', now() - interval '9 days', 500000, 'ok');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id) values
  (pg_temp.t(1), pg_temp.i(32), pg_temp.i(63), 'shipped', now() - interval '40 days', 'mail', 'x63'),
  (pg_temp.t(1), pg_temp.i(32), pg_temp.i(64), 'received', now() - interval '8 days', 'purchase_receipt', 'x64'),
  (pg_temp.t(1), pg_temp.i(32), pg_temp.i(65), 'registered', now() - interval '8 days', 'purchase_invoice', pg_temp.i(54)::text);
set local session_replication_role = origin;
select is(public.purchases_on_order_internal(pg_temp.t(1)), 97000::numeric,
  'lo de hace dos días y lo que viene en camino hace mes y medio; no lo que nadie compró, ni lo que llegó, ni lo que ya es una factura');
select is(pg_temp.mes()->>'left', '348000', 'y ya no queda para otra cosa');
select is(public.purchases_on_order_internal(pg_temp.t(2)), 0::numeric, 'cada taller ve lo suyo');

-- 6. La parte se puede fijar --------------------------------------------------------------------------------------------
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(1), 'purchase_share', '20');
select is(pg_temp.dice(pg_temp.mes()), '20.0 1400000 2700000 540000 230000 97000 213000', 'un quinto, si alguien lo decide');
update public.company_settings set value = 'mucho' where tenant_id = pg_temp.t(1) and key = 'purchase_share';
select is(pg_temp.mes()->>'share', '25.0', 'un valor que no es un porcentaje no cambia nada');
delete from public.company_settings where tenant_id = pg_temp.t(1) and key = 'purchase_share';

-- 7. Sin historia no hay presupuesto ------------------------------------------------------------------------------------
select is(pg_temp.mes('2026-12-17 08:00', 3) ? 'budget', false, 'un taller que recién parte');
set local session_replication_role = replica;
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), pg_temp.t(2), pg_temp.i(22), 'FV-PRE-2', medio.id, 'v-' || day::date, 100000, (day::date + time '12:00') at time zone 'America/Santiago'
  from medio cross join generate_series(timestamp '2026-06-01', timestamp '2026-12-16', interval '1 day') day where medio.tenant_id = pg_temp.t(2) and extract(isodow from day) < 7;
select pg_temp.compra(71, '2026-10-05', 300000, 'received', 2), pg_temp.compra(72, '2026-11-05', 300000, 'received', 2);
set local session_replication_role = origin;
select is(pg_temp.mes('2026-12-17 08:00', 2) ? 'budget', false, 'con compras en dos meses todavía no se sabe la costumbre');
select ok((public.cash_ahead_internal(pg_temp.t(2), 4, timestamp '2026-12-17 08:00' at time zone 'America/Santiago') ? 'month') is false, 'y «Disponible» sigue con lo que aguanta la semana más justa');
set local session_replication_role = replica;
select pg_temp.compra(73, '2026-09-05', 300000, 'received', 2);
set local session_replication_role = origin;
select is(pg_temp.mes('2026-12-17 08:00', 2)->>'share', '5.7', 'con tres, sí: seis meses vendidos y $900.000 comprados');
select is(pg_temp.mes('2026-12-17 08:00', 2)->>'expected', '2700000', 'sin un diciembre anterior, el mes se espera a su ritmo y no al 60 %');

-- 8. Quién ve qué ---------------------------------------------------------------------------------------------------------
select pg_temp.entra(91);
select is((select string_agg(key, ',' order by key) from jsonb_object_keys(public.purchase_budget_v1()->'month') key),
  'bought,budget,expected,history,income,left,month,next,ordered,share,share_months,week', 'quien lleva la contabilidad ve de dónde sale');
-- Las dos puertas miran el mes de hoy, así que la parte cambia con el calendario: tienen que decir la misma.
select is(public.cash_ahead_v1(4)->'month'->>'share', coalesce(public.purchase_budget_v1()->'month'->>'share', 'sin parte'), 'y «Disponible» trae el mes');
select is((public.cash_ahead_v1(4)->>'budget')::bigint, (public.cash_ahead_v1(4)#>>'{month,week}')::bigint, 'con su ritmo por semana');
select pg_temp.entra(92);
select is((select string_agg(key, ',' order by key) from jsonb_object_keys(public.purchase_budget_v1()->'month') key), 'bought,left,month,ordered', 'quien compra ve lo que queda, y no cuánto entra');
select is((select b#>>'{weeks,0,balance}' = greatest((b#>>'{month,left}')::bigint, 0)::text from public.purchase_budget_v1() b), true, 'una app de antes juzga con lo mismo');
select pg_temp.entra(93);
select throws_like('select public.purchase_budget_v1()', '%purchase_budget_forbidden%', 'el mecánico, nada');
select pg_temp.entra(null);

select * from finish();
rollback;
