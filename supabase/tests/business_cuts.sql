begin;
select no_plan();

-- 20261217090000: el negocio cortado por lo que sea, para dibujarlo y para
-- abrir una barra. Todo sintético, mirado desde el 16 de octubre de 2026 a las
-- 15:00 de Chile.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b7c00000-0000-4000-8000-000000000001', 'Cortes A', 'cortes-a@example.invalid', 'America/Santiago', true),
  ('b7c00000-0000-4000-8000-000000000002', 'Cortes B', 'cortes-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id::uuid, 'authenticated', 'authenticated', mail || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from (values ('b7c00000-0000-4000-8000-000000000011', 'cortes-jefa'), ('b7c00000-0000-4000-8000-000000000012', 'cortes-caja')) u(id, mail);
delete from public.user_profiles where user_id in ('b7c00000-0000-4000-8000-000000000011', 'b7c00000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b7c00000-0000-4000-8000-000000000011', 'b7c00000-0000-4000-8000-000000000001', 'manager', '{}', true),
  ('b7c00000-0000-4000-8000-000000000012', 'b7c00000-0000-4000-8000-000000000001', 'cashier', '{}', true);

-- Los disparadores escriben stock y libro; aquí sólo importa lo que se lee.
set local session_replication_role = replica;

create function pg_temp.u(n integer) returns uuid language sql immutable as $$ select ('b7c00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.u(101), pg_temp.u(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'), (pg_temp.u(102), pg_temp.u(1), 'Frenos', 'Componentes / Frenos'),
  (pg_temp.u(103), pg_temp.u(1), 'Frenos', 'Servicio / Frenos'), (pg_temp.u(104), pg_temp.u(1), 'Luces', 'Accesorios / Luces');
insert into public.products (id, tenant_id, name, category_id, merged_into_product_id) values
  (pg_temp.u(201), pg_temp.u(1), 'Cámara  29', pg_temp.u(101), null), (pg_temp.u(202), pg_temp.u(1), 'Cámara 29 repetida', null, pg_temp.u(201)),
  (pg_temp.u(203), pg_temp.u(1), 'Pastilla', pg_temp.u(102), null), (pg_temp.u(204), pg_temp.u(1), 'Regulación de frenos', pg_temp.u(103), null),
  (pg_temp.u(205), pg_temp.u(1), 'Luz', pg_temp.u(104), null);
insert into public.customers (id, tenant_id, name) values (pg_temp.u(301), pg_temp.u(1), 'Persona Uno');
create function pg_temp.linea(p_product integer, p_quantity numeric, p_total numeric, p_cost numeric) returns jsonb language sql as $$
  select jsonb_build_object('product_id', pg_temp.u(p_product), 'product_name', 'como se escribió', 'quantity', p_quantity, 'unit_price', p_total / p_quantity, 'line_total', p_total, 'cost', p_cost) $$;
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, date, status, source, total, net_amount, items, voided_at) values
  -- Un trabajo: cámara (con la ficha que se unió), pastilla y servicio.
  (pg_temp.u(401), pg_temp.u(1), 'C-1', pg_temp.u(301), 'Persona Uno', '2026-10-05 12:30-03', 'paid', 'mechanic_job', 23800, 20000,
    jsonb_build_array(pg_temp.linea(202, 2, 11900, 2000), pg_temp.linea(203, 1, 5950, 1000), pg_temp.linea(204, 1, 5950, 0)), null),
  -- Mesón, el mismo lunes a otra hora. Confirmada y sin pagar: una «enviada»
  -- no es venta desde 20261218040000.
  (pg_temp.u(402), pg_temp.u(1), 'C-2', null, 'Cliente Mostrador', '2026-10-05 17:10-03', 'confirmed', 'quick_sale', 10000, 10000, jsonb_build_array(pg_temp.linea(201, 1, 10000, 2000)), null),
  -- Sin hora anotada, y una línea que no explica todo el total.
  (pg_temp.u(403), pg_temp.u(1), 'C-3', null, 'Cliente Mostrador', '2026-10-07 00:00-03', 'paid', 'manual_sale', 5000, 5000, jsonb_build_array(pg_temp.linea(205, 1, 3000, 500)), null),
  -- Sin líneas.
  (pg_temp.u(404), pg_temp.u(1), 'C-4', null, '', '2026-10-16 11:00-03', 'paid', 'ecommerce', 1000, 1000, '[]', null),
  -- Septiembre, a la misma altura y después.
  (pg_temp.u(405), pg_temp.u(1), 'S-1', null, 'Cliente Mostrador', '2026-09-05 13:00-03', 'paid', 'quick_sale', 7000, 7000, jsonb_build_array(pg_temp.linea(203, 1, 7000, 1000)), null),
  (pg_temp.u(406), pg_temp.u(1), 'S-2', null, 'Cliente Mostrador', '2026-09-28 13:00-03', 'paid', 'quick_sale', 90000, 90000, jsonb_build_array(pg_temp.linea(203, 1, 90000, 1000)), null),
  -- Nada de esto cuenta.
  (pg_temp.u(407), pg_temp.u(1), 'X-1', null, 'X', '2026-10-06 13:00-03', 'cancelled', 'quick_sale', 800000, 800000, '[]', null),
  (pg_temp.u(408), pg_temp.u(1), 'X-2', null, 'X', '2026-10-06 13:00-03', 'paid', 'quick_sale', 800000, 800000, '[]', now()),
  (pg_temp.u(409), pg_temp.u(2), 'X-3', null, 'X', '2026-10-06 13:00-03', 'paid', 'quick_sale', 800000, 800000, '[]', null);
insert into public.payment_methods (id, tenant_id, code, name, account_id) values
  (pg_temp.u(501), pg_temp.u(1), 'CASH-X', 'Efectivo', pg_temp.u(901)), (pg_temp.u(502), pg_temp.u(1), 'CARD-X', 'Tarjeta', pg_temp.u(901));
insert into public.sales_payments (tenant_id, payment_method_id, invoice_id, invoice_reference, amount, date, deleted_at) values
  (pg_temp.u(1), pg_temp.u(501), pg_temp.u(401), 'C-1', 20000, '2026-10-05 12:40-03', null), (pg_temp.u(1), pg_temp.u(502), pg_temp.u(401), 'C-1', 3800, '2026-10-06 12:40-03', null),
  (pg_temp.u(1), pg_temp.u(501), pg_temp.u(402), 'C-2', 999999, '2026-10-06 12:40-03', now());
insert into public.expense_categories (id, tenant_id, name) values (pg_temp.u(601), pg_temp.u(1), 'Transporte'), (pg_temp.u(602), pg_temp.u(1), 'Oficina');
insert into public.expenses (id, tenant_id, expense_number, category_id, supplier_name, issue_date, total_amount, posting_status, notes) values
  (pg_temp.u(611), pg_temp.u(1), 'GTO-X1', pg_temp.u(601), 'Encomiendas', '2026-10-02 12:00-03', 4000, 'posted', 'un flete'),
  (pg_temp.u(612), pg_temp.u(1), 'GTO-X2', pg_temp.u(602), null, '2026-10-03 12:00-03', 1500, 'posted', null),
  (pg_temp.u(613), pg_temp.u(1), 'GTO-X3', pg_temp.u(602), null, '2026-10-03 12:00-03', 70000, 'draft', null);
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, date, status, total) values
  (pg_temp.u(621), pg_temp.u(1), 'P-1', 'Distribuidora', '2026-10-02 12:00-03', 'confirmed', 60000), (pg_temp.u(622), pg_temp.u(1), 'P-2', 'Distribuidora', '2026-10-02 12:00-03', 'draft', 60000);
insert into public.job_statuses (id, tenant_id, name, code) values (pg_temp.u(701), pg_temp.u(1), 'En curso', 'X_CURSO');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.u(711), pg_temp.u(1), pg_temp.u(301), 'Trek', 'Marlin'), (pg_temp.u(712), pg_temp.u(1), pg_temp.u(301), 'TREK ', 'X'), (pg_temp.u(713), pg_temp.u(1), pg_temp.u(301), null, null);
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, status, status_id, workflow_kind, intake_kind, created_at, delivered_at, deleted_at) values
  (pg_temp.u(721), pg_temp.u(1), pg_temp.u(301), pg_temp.u(711), 'PG-X1', 'X', pg_temp.u(701), 'service', 'bike', '2026-10-05 12:10-03', '2026-10-06 12:00-03', null),
  (pg_temp.u(722), pg_temp.u(1), pg_temp.u(301), pg_temp.u(712), 'PG-X2', 'X', pg_temp.u(701), 'service', 'bike', '2026-10-05 12:50-03', null, null),
  (pg_temp.u(723), pg_temp.u(1), pg_temp.u(301), pg_temp.u(713), 'PG-X3', 'X', null, 'service', 'bike', '2026-10-10 11:00-03', null, null),
  (pg_temp.u(724), pg_temp.u(1), pg_temp.u(301), null, 'VTA-X', 'X', null, 'sale', 'none', '2026-10-10 11:00-03', null, null),
  (pg_temp.u(725), pg_temp.u(1), pg_temp.u(301), pg_temp.u(711), 'PG-X4', 'X', null, 'service', 'bike', '2026-10-10 11:00-03', null, now());
insert into public.employees (id, tenant_id, first_name, last_name, hourly_rate, status) values (pg_temp.u(801), pg_temp.u(1), 'Mecánica', 'Cortes', 4000, 'active'), (pg_temp.u(802), pg_temp.u(1), 'Mesón', 'Cortes', 5000, 'active');
insert into public.attendances (id, tenant_id, employee_id, check_in, check_out, worked_hours) values
  (pg_temp.u(811), pg_temp.u(1), pg_temp.u(801), '2026-10-05 10:00-03', '2026-10-05 18:00-03', 8), (pg_temp.u(812), pg_temp.u(1), pg_temp.u(801), '2026-10-06 10:00-03', '2026-10-06 17:30-03', 7.5),
  (pg_temp.u(813), pg_temp.u(1), pg_temp.u(802), '2026-10-06 10:00-03', '2026-10-06 14:00-03', 4);
delete from public.accounts where tenant_id in (pg_temp.u(1), pg_temp.u(2));
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  (pg_temp.u(901), pg_temp.u(1), '4100', 'Ingresos', 'income', 'operatingIncome', true), (pg_temp.u(902), pg_temp.u(1), '5100', 'Costo', 'expense', 'costOfGoodsSold', true),
  (pg_temp.u(903), pg_temp.u(1), '6201', 'Arriendo', 'expense', 'operatingExpense', true), (pg_temp.u(904), pg_temp.u(1), '6402', 'Transporte', 'expense', 'operatingExpense', true);
create function pg_temp.asiento(p_n integer, p_day date, p_account integer, p_debit numeric, p_credit numeric, p_module text default 'x', p_ref text default null) returns void language plpgsql as $$
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit, source_module, source_reference)
    values (pg_temp.u(p_n), pg_temp.u(1), 'CUT-' || p_n, p_day, 'corte', 'general', 'posted', greatest(p_debit, p_credit), greatest(p_debit, p_credit), p_module, p_ref);
  insert into public.journal_lines (tenant_id, entry_id, account_id, debit_amount, credit_amount) values (pg_temp.u(1), pg_temp.u(p_n), pg_temp.u(p_account), p_debit, p_credit);
end $$;
-- Octubre: 36.000 netos; la mercadería costó 7.500 en las ventas y 2.500 de un flete.
select pg_temp.asiento(921, '2026-10-05', 901, 0, 36000), pg_temp.asiento(922, '2026-10-05', 902, 10000, 0), pg_temp.asiento(923, '2026-10-01', 903, 15000, 0),
       pg_temp.asiento(924, '2026-10-02', 904, 4000, 0, 'expenses', 'GTO-X1'), pg_temp.asiento(925, '2026-10-02', 904, 600, 0);
set local session_replication_role = origin;

create function pg_temp.corte(p_measure text, p_by text, p_from date default '2026-10-01', p_to date default '2026-10-31', p_filters text default '[]',
  p_compare text default 'none', p_limit integer default 12, p_split text default null) returns jsonb language sql as $$
  select public.business_cut_internal(pg_temp.u(1), p_measure, p_by, p_split, p_from, p_to, p_filters::jsonb, p_compare, p_limit, '2026-10-16 15:00-03') $$;
create function pg_temp.filas(p_cut jsonb) returns text language sql as $$
  select string_agg((r->>'label') || '=' || (r->>'value'), ', ' order by n) from jsonb_array_elements(p_cut->'rows') with ordinality x(r, n) $$;

-- Lo vendido.
select is(pg_temp.filas(pg_temp.corte('sold', 'category')), 'Repuestos de ruedas=21900, Repuestos de frenos=5950, Servicios de frenos=5950, Luces=3000, Sin categoría=3000',
  'por categoría, con lo que las líneas no explican y sin lo anulado ni lo ajeno');
select is((pg_temp.corte('sold', 'category')->>'total')::numeric, 39800::numeric, 'el total es el de las facturas');
select is(pg_temp.filas(pg_temp.corte('sold', 'product')), 'Cámara 29=21900, Pastilla=5950, Regulación de frenos=5950, Luz=3000, Sin detalle=3000',
  'la ficha que se unió cuenta con la que quedó, con su nombre de hoy');
select is((pg_temp.corte('net', 'group')->>'total')::numeric, 36000::numeric, 'sin IVA, según cada factura');
select is((pg_temp.corte('margin', 'group')->>'total')::numeric, 28500::numeric, 'el margen descuenta el costo de cada línea');
select is((pg_temp.corte('units', 'product')#>>'{rows,0,value}')::numeric, 3::numeric, 'las unidades');
select is(pg_temp.filas(pg_temp.corte('tickets', 'channel')), 'Mostrador=2, Taller=1, Web=1', 'las ventas se cuentan una vez');
select is((select count(*)::int || ' ' || (c#>>'{rows,15,partial}') || ' ' || (c#>>'{rows,1,value}') || ' ' || (c#>>'{rows,1,opens}') || ' ' || (c->>'end')
  from (select pg_temp.corte('sold', 'day') c) x, jsonb_array_elements(c->'rows') group by c), '16 true 0 false 2026-10-16',
  'por día salen todos, hasta hoy, y hoy va a medias');
select is(pg_temp.corte('sold', 'day', '2026-06-01', '2026-10-16')->>'by', 'week', 'más de dos meses no se lee por día');
select is(pg_temp.filas(pg_temp.corte('sold', 'weekday')), 'lunes=33800, martes=0, miércoles=5000, jueves=0, viernes=1000, sábado=0', 'la semana de lunes a sábado');
select is((select pg_temp.filas(c) || ' | ' || (c->>'restValue') from (select pg_temp.corte('sold', 'hour') c) x),
  '11:00=1000, 12:00=23800, 13:00=0, 14:00=0, 15:00=0, 16:00=0, 17:00=10000 | 5000', 'lo que no tiene hora va aparte');
select is((pg_temp.corte('sold', 'hour', '2026-07-01', '2026-07-20')->>'restValue')::numeric, 0::numeric, 'sin ventas no hay horas');

select is(pg_temp.filas(pg_temp.corte('goods', 'product')), 'Cámara 29=6000, Pastilla=1000, Luz=500', 'lo que no costó nada no sale en la lista');
select is((select string_agg((r->>'label') || '=' || (r->>'value') || '/' || (r->>'previous'), ', ' order by n) from jsonb_array_elements(
    pg_temp.corte('sold', 'product', '2026-10-16', '2026-10-16', p_compare => 'previous')->'rows') with ordinality x(r, n)), 'Sin detalle=1000/0', 'ni lo que no tuvo nada ahora ni antes');
-- Contra lo anterior, a la misma altura.
select is((select (c->>'previousTotal') || ' ' || (c->>'previousStart') || ' ' || (c->>'previousEnd') || ' ' || (c->>'previousPeriod') || ' ' || (c#>>'{rows,4,previous}')
  from (select pg_temp.corte('sold', 'day', p_to => '2026-10-16', p_compare => 'previous') c) x), '7000 2026-09-01 2026-09-16 1 sept – 16 sept 7000',
  'el 5 contra el 5, y lo del 28 no cuenta');
select is(pg_temp.filas(pg_temp.corte('sold', 'category', p_compare => 'year', p_limit => 1)), 'Repuestos de ruedas=21900', 'sin el año pasado, igual sale');

-- Con una segunda división.
select is((select string_agg((s->>'label') || '=' || (s->>'value'), ', ' order by n) || ' | ' || (c#>>'{rows,1,parts}') || ' | ' || (c#>>'{rows,0,parts}')
  from (select pg_temp.corte('sold', 'month', '2026-09-01', '2026-10-31', p_split => 'group') c) x, jsonb_array_elements(c->'series') with ordinality y(s, n) group by c),
  'Repuestos=124850, Servicios=5950, Accesorios=3000, Sin categoría=3000 | [27850, 5950, 3000, 3000] | [97000, 0, 0, 0]', 'cada mes, repartido entre los mismos grupos');
select is((select (c#>>'{series,0,label}') || ' ' || jsonb_array_length(c->'series') || ' ' || (c#>>'{rows,1,parts}') from (select pg_temp.corte('jobs', 'hour', p_split => 'weekday') c) x),
  'lunes 2 [2, 0]', 'la hora contra el día de la semana');
select throws_ok($$select pg_temp.corte('tickets', 'month', p_split => 'category')$$, '22023', null, 'una venta con tres categorías no se reparte entre ellas');

-- Con filtro: por llave, por nombre o por lo que contiene.
select is(pg_temp.filas(pg_temp.corte('sold', 'product', p_filters => '[{"by":"category","key":"Componentes / Frenos"}]')), 'Pastilla=5950', 'por su llave');
select is(pg_temp.corte('sold', 'product', p_filters => '[{"by":"product","key":"camara"}]')#>>'{filters,0}', '{"by": "product", "key": "' || pg_temp.u(201) || '", "found": true, "label": "Cámara 29"}', 'por una palabra, sin tilde');
select is(pg_temp.filas(pg_temp.corte('sold', 'category', p_filters => '[{"by":"category","key":"frenos"}]')), 'Repuestos de frenos=5950, Servicios de frenos=5950', 'y si calzan dos, van las dos');
select is((select (c->>'total') || ' ' || (c#>>'{filters,0,found}') from (select pg_temp.corte('sold', 'category', p_filters => '[{"by":"customer","key":"nadie así"}]') c) x), '0 false', 'lo que no aparece, se dice');

-- Los documentos.
select is((select string_agg((d->>'kind') || ' ' || (d->>'title') || ' ' || (d->>'value'), ', ' order by n) || ' | ' || (c->>'restGroups') || ' ' || (c->>'restValue')
  from (select pg_temp.corte('sold', 'record', p_limit => 2) c) x, jsonb_array_elements(c->'records') with ordinality y(d, n) group by c),
  'sales_invoice C-4 1000, sales_invoice C-3 5000 | 2 33800', 'del más nuevo al más viejo, y cuánto queda');
select is((pg_temp.corte('tickets', 'record')#>>'{records,3,value}')::numeric, 23800::numeric, 'una venta contada muestra su monto');
select is(pg_temp.corte('jobs', 'record')#>>'{records,0,value}', null, 'un trabajo no inventa uno');
select is((select string_agg((d->>'title') || ' ' || (d->>'value'), ', ' order by n) || ' | ' || (c->>'restGroups') from (select pg_temp.corte('goods', 'record') c) x,
  jsonb_array_elements(c->'records') with ordinality y(d, n) group by c), 'C-3 500, C-2 2000, C-1 5000 | 0', 'una venta sin costo no va en lo que costó la mercadería');

-- Lo demás del negocio.
select is(pg_temp.filas(pg_temp.corte('collected', 'method')), 'Efectivo=20000, Tarjeta=3800', 'lo cobrado, sin el pago borrado');
select is(pg_temp.filas(pg_temp.corte('spent', 'expense_type')), 'Transporte=4000, Oficina=1500', 'los gastos anotados, no el borrador');
select is(pg_temp.filas(pg_temp.corte('bought', 'supplier')), 'Distribuidora=60000', 'las compras, no el borrador');
select is(pg_temp.filas(pg_temp.corte('jobs', 'brand')), 'TREK=2, Sin marca=1', 'los trabajos que entraron, sin ventas ni borrados');
select is((pg_temp.corte('delivered', 'day')->>'total')::numeric, 1::numeric, 'los entregados');
select is(pg_temp.filas(pg_temp.corte('hours', 'person')), 'Mecánica=15.5, Mesón=4.0', 'las horas');
select is(pg_temp.filas(pg_temp.corte('wages', 'person')), 'Mecánica=62000, Mesón=20000', 'los sueldos por horas');

-- El resultado, hasta el gasto que hay detrás.
select is(pg_temp.filas(pg_temp.corte('result', 'month', '2026-10-01', '2026-10-16')), 'oct=' || (36000 - 10000 - 7742 - 82000 - 4600), 'el mes, con los sueldos y el arriendo de sus días');
select is(pg_temp.filas(pg_temp.corte('result', 'part')), 'Vendido sin IVA=36000, Mercadería=-10000, Sueldos=-82000, Arriendo=-7742, Otros gastos=-4600', 'un mes en partes');
select is((select sum((r->>'value')::numeric) from jsonb_array_elements(pg_temp.corte('result', 'part')->'rows') r), (pg_temp.corte('result', 'part')->>'total')::numeric, 'las partes suman el resultado');
select is((select pg_temp.filas(c) || ' | ' || (c->>'total') from (select pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"goods"}]') c) x),
  'Repuestos de ruedas=6000, Repuestos de frenos=1000, Luces=500, Compras directas y ajustes=2500 | 10000', 'lo de adentro suma lo de afuera, sin lo que no costó nada');
select is(pg_temp.filas(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"wages"}]')), 'Mecánica=62000, Mesón=20000', 'los sueldos que nadie anotó, por persona');
select is(pg_temp.filas(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"rent"}]')), 'Lo que va del mes=7742', 'el arriendo de un mes a medias');
select is(pg_temp.filas(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"other"}]')), 'Transporte=4600', 'otros gastos, por cuenta');
select is((select string_agg((d->>'kind') || ' ' || (d->>'title') || ' ' || (d->>'value'), ', ' order by d->>'value' desc) from jsonb_array_elements(
    pg_temp.corte('result', 'record', p_filters => '[{"by":"part","key":"other"},{"by":"account","key":"' || pg_temp.u(904) || '"}]')->'records') d),
  'journal_entry Transporte 600, expense Encomiendas 4000', 'el movimiento que nació de un gasto abre ese gasto');
select throws_ok($$select pg_temp.corte('result', 'detail')$$, '22023', null, 'el detalle es de una parte');

-- Abrir una fila.
create function pg_temp.adentro(p_cut jsonb, p_into text, p_then text default null) returns text language sql as $$
  select (c->>'measure') || ' ' || (c->>'by') || ' ' || (c->>'start') || ' ' || (c->>'end') || ' ' || coalesce((select string_agg((f->>'by') || '=' || (f->>'key'), ',') from jsonb_array_elements(c->'filters') f), '-')
    from (select public.business_cut_into_internal(p_cut, p_into::jsonb, p_then) c) x $$;
select is(pg_temp.adentro(pg_temp.corte('sold', 'month', '2026-09-01', '2026-10-31'), '{"key":"2026-10"}'), 'sold category 2026-10-01 2026-10-16 -', 'un mes achica las fechas');
select is(pg_temp.adentro(pg_temp.corte('sold', 'month', '2026-09-01', '2026-10-31'), '{"key":"2026-09"}', 'day'), 'sold day 2026-09-01 2026-09-30 -', 'y se corta por donde se pida');
select is(pg_temp.adentro(pg_temp.corte('sold', 'day'), '{"key":"2026-10-05"}'), 'sold record 2026-10-05 2026-10-05 -', 'un día abre sus ventas');
select is(pg_temp.adentro(pg_temp.corte('sold', 'category'), '{"key":"Componentes / Ruedas"}'), 'sold product 2026-10-01 2026-10-16 category=Componentes / Ruedas', 'una categoría, sus productos');
select is(pg_temp.adentro(pg_temp.corte('jobs', 'hour', p_split => 'weekday'), '{"key":"12","split":"1"}'), 'jobs record 2026-10-01 2026-10-16 hour=12,weekday=1', 'un cuadro del mapa, sus trabajos');
select is(pg_temp.adentro(pg_temp.corte('result', 'month', '2026-10-01', '2026-10-16'), '{"key":"2026-10"}'), 'result part 2026-10-01 2026-10-16 -', 'el resultado de un mes, en partes');
select is(pg_temp.adentro(pg_temp.corte('result', 'part'), '{"key":"goods"}'), 'result detail 2026-10-01 2026-10-16 part=goods', 'una parte, su detalle');
select is(pg_temp.adentro(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"goods"}]'), '{"key":"Componentes / Ruedas"}'), 'goods product 2026-10-01 2026-10-16 category=Componentes / Ruedas', 'y de ahí, los productos');
select is(pg_temp.adentro(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"wages"}]'), '{"key":"' || pg_temp.u(801) || '"}'), 'wages week 2026-10-01 2026-10-16 person=' || pg_temp.u(801), 'una persona, sus semanas');
select is(pg_temp.adentro(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"other"}]'), '{"key":"' || pg_temp.u(904) || '","kind":"account"}'),
  'result record 2026-10-01 2026-10-16 part=other,account=' || pg_temp.u(904), 'una cuenta, sus movimientos');
select throws_ok($$select pg_temp.adentro(pg_temp.corte('sold', 'record'), '{"key":"x"}')$$, '22023', null, 'un documento no se abre aquí');
-- Sus pestañas: las de la fila que se tocó, con las fechas de lo que quedó.
create function pg_temp.pestanas(p_cut jsonb, p_into text) returns text language sql as $$
  select string_agg(tab->>'label', ', ' order by n) from jsonb_array_elements(public.business_cut_into_internal(p_cut, p_into::jsonb, null)->'tabs') with ordinality x(tab, n) $$;
select is(pg_temp.pestanas(pg_temp.corte('sold', 'month', '2026-04-01', '2026-10-31'), '{"key":"2026-09"}'), 'Categorías, Días, Productos, Clientes, Ventas', 'un mes se abre en días aunque el gráfico sea de medio año');
select is(pg_temp.pestanas(pg_temp.corte('sold', 'category'), '{"key":"Componentes / Ruedas"}'), 'Productos, Clientes, Ventas', 'media quincena no se mira por mes');
select is(pg_temp.pestanas(pg_temp.corte('result', 'detail', p_filters => '[{"by":"part","key":"goods"}]'), '{"key":"Componentes / Ruedas"}'), 'Productos, Ventas', 'con el nombre de lo que quedó adentro');

-- Cómo se dicen las fechas.
select is((select string_agg(public.business_cut_period_internal(a::date, b::date, '2026-10-16'), ' | ') from (values ('2026-10-05', '2026-10-05'), ('2026-09-01', '2026-09-30'),
    ('2025-09-01', '2025-09-30'), ('2026-10-01', '2026-10-16'), ('2026-07-01', '2026-10-16'), ('2025-11-01', '2026-09-30'), ('2026-09-17', '2026-10-16')) x(a, b)),
  'lun 5 oct | septiembre | septiembre 2025 | octubre, al 16 | jul – oct | nov 25 – sept 26 | 17 sept – 16 oct', 'como se dicen');

-- La puerta de la app y la del asistente.
select set_config('request.jwt.claims', '{"sub": "b7c00000-0000-4000-8000-000000000011", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', 'b7c00000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is((select (c->>'measureLabel') || ' ' || (c->>'byLabel') || ', ' || (c->>'period') || ', ' || (c->>'unit') || ' ' || jsonb_array_length(c->'periods') || ' ' || (c->>'total')
  from (select public.business_cut_v1('{"measure":"sold","by":"category","start":"2026-09-01","end":"2026-09-30"}') c) x), 'Vendido por categoría, '
  -- Lleva el año cuando ya no es el que corre.
  || case when extract(year from now() at time zone 'America/Santiago') = 2026 then 'septiembre' else 'septiembre 2026' end || ', clp 5 97000', 'la app recibe cómo escribirlo');
select is((select (c->>'by') || ' ' || (c#>>'{filters,0,label}') || ' ' || (c->>'total') from (select public.business_cut_v1(
  '{"measure":"sold","by":"category","start":"2026-09-01","end":"2026-09-30","into":{"key":"Componentes / Frenos"},"then":"record"}') c) x), 'record Repuestos de frenos 97000', 'y abre una fila por donde se elija');
select is((select string_agg(t->>'by', ' ' order by n) from jsonb_array_elements(public.business_cut_v1(
  '{"measure":"sold","by":"month","start":"2026-04-01","end":"2026-09-30","into":{"key":"2026-09"}}')->'tabs') with ordinality x(t, n)), 'category day product customer record', 'con sus pestañas');
select is((select (c->>'by') || ' ' || coalesce(c->>'split', '-') || ' ' || jsonb_array_length(c->'rows') from (select public.business_cut_v1(
  '{"measure":"collected","by":"month","split":"group","start":"2026-09-01","end":"2026-09-30"}') c) x), 'day - 30', 'al cambiar la medida o las fechas, lo que no calza se acomoda');
select is((select (c->>'by') || ' ' || (c->>'split') from (select public.business_cut_v1(
  '{"measure":"sold","by":"month","split":"group","start":"2026-08-01","end":"2026-09-30"}') c) x), 'month group', 'y lo que calza se queda');
select is((select string_agg(m->>'key', ' ' order by n) from jsonb_array_elements(public.business_cut_v1('{"measure":"sold","by":"month","start":"2026-09-01","end":"2026-09-30"}')->'measures') with ordinality x(m, n)),
  'sold collected margin units tickets', 'las otras medidas');
select is((select (e->>'status') || ' ' || (e->>'resultCount') || ' ' || (e#>>'{items,0,total}') || ' ' || (e->>'authorityTenantId') from (
  select public.assistant_cut_business_v1('sold', 'category', null, '2026-09-01', '2026-09-30', null, 'none', 5) e) x), 'success 1 97000 b7c00000-0000-4000-8000-000000000001', 'el asistente recibe el corte entero');
select throws_ok($$select public.assistant_cut_business_v1('sold', 'category', null, '2026-09-01', '2026-09-30', null, 'none', 25)$$, '22023', null, 'no más de 24');
select throws_ok($$select public.assistant_cut_business_v1('sold', 'color', null, '2026-09-01', '2026-09-30', null, 'none', 5)$$, '22023', null, 'ni por lo que no existe');
select throws_ok($$select public.business_cut_v1('{"measure":"sold","by":"category","start":"ayer","end":"2026-09-30"}')$$, '22023', null, 'ni fechas que no son');
select throws_ok($$select public.business_cut_v1('{"measure":"todo","by":"category","start":"2026-09-01","end":"2026-09-30"}')$$, '22023', null, 'ni medidas que no son');
select throws_ok($$select pg_temp.corte('sold', 'day')$$, '42501', null, 'la lectura de adentro no se llama desde la app');
select set_config('request.jwt.claims', '{"sub": "b7c00000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', 'b7c00000-0000-4000-8000-000000000012', true);
select is((select string_agg(m->>'key', ' ' order by n) from jsonb_array_elements(public.business_cut_v1('{"measure":"sold","by":"month","start":"2026-09-01","end":"2026-09-30"}')->'measures') with ordinality x(m, n)),
  'sold collected units tickets', 'a quien no ve la contabilidad no se le ofrece el margen');
select throws_ok($$select public.business_cut_v1('{"measure":"margin","by":"month","start":"2026-09-01","end":"2026-09-30"}')$$, '42501', 'AI tool is not available', 'ni se le da');
select throws_ok($$select public.business_cut_v1('{"measure":"result","by":"month","start":"2026-09-01","end":"2026-09-30"}')$$, '42501', 'AI tool is not available', 'ni el resultado');
select throws_ok($$select public.assistant_cut_business_v1('wages', 'person', null, '2026-09-01', '2026-09-30', null, 'none', 5)$$, '42501', 'AI tool is not available', 'ni los sueldos');
reset role;

select is((select risk || ' ' || policy_decision || ' ' || max_result_count from assistant_runtime.assistant_tool_receipt_contract_internal_v1('cut_business')), 'read allowed 62', 'con su recibo');
select is((select string_agg(p.proname || ': ' || r, ', ' order by p.proname, r) from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
   cross join unnest(array['anon', 'authenticated', 'service_role']) r where p.proname like '%business%cut%' || '' and has_function_privilege(r, p.oid, 'execute')
      or p.proname = 'assistant_cut_business_v1' and n.nspname = 'public' and has_function_privilege(r, p.oid, 'execute')),
  'assistant_cut_business_v1: authenticated, business_cut_v1: authenticated', 'dos puertas, y sólo para quien entró');

select * from finish();
rollback;
