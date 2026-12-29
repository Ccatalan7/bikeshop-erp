-- La lista de gastos lee una página con sus cifras (20261231084000, 20261231085000). Todo inventado; ninguna cifra depende de la
-- hora de la prueba: «hoy» es el 20 de marzo de 2026 a mediodía en Chile.
begin;
select no_plan();

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('9a570000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.as_user(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{}' else json_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.id(p_n)::text, ''), true);
$$;
-- La página, como la lee esa persona.
create function pg_temp.page(p_who integer, p_query jsonb default '{}') returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  v := public.expenses_page_v1('{"now": "2026-03-20T15:00:00Z"}'::jsonb || p_query);
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;
-- Lo que se ve de cada fila: el día, sus números y el total.
create function pg_temp.seen(p_page jsonb) returns text language sql as $$
  select string_agg((r->>'day') || ' ' || (select string_agg(i->>'number', '+' order by n) from jsonb_array_elements(r->'items') with ordinality x(i, n))
                    || ' ' || (r->>'total')::numeric::integer, ' | ' order by o)
    from jsonb_array_elements(p_page->'rows') with ordinality l(r, o) $$;

select ok(not has_function_privilege('anon', 'public.expenses_page_v1(jsonb)', 'execute')
      and not has_function_privilege('service_role', 'public.expenses_page_v1(jsonb)', 'execute')
      and has_function_privilege('authenticated', 'public.expenses_page_v1(jsonb)', 'execute'), 'sólo con una sesión');
select ok(not prosecdef and provolatile = 's', 'lee con los permisos de quien pregunta') from pg_proc where oid = 'public.expenses_page_v1(jsonb)'::regprocedure;
set local role authenticated;
select throws_ok('select public.expenses_page_v1()', '42501', null::text, 'sin sesión no hay lista');
reset role;

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, timezone, is_active)
values (pg_temp.id(1), 'Taller Uno', 'America/Santiago', true), (pg_temp.id(2), 'Taller Dos', 'America/Santiago', true), (pg_temp.id(3), 'Taller Lejos', 'Pacific/Auckland', true);
insert into auth.users (id, aud, role, email, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select pg_temp.id(n), 'authenticated', 'authenticated', 'gastos' || n || '@example.invalid', now(), now(), '{"account_type": "erp_staff"}', '{}' from generate_series(11, 15) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{"access_purchases": true}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{"access_pos": true}', true),
  (pg_temp.id(14), pg_temp.id(2), 'admin', '{}', true),
  (pg_temp.id(15), pg_temp.id(3), 'admin', '{}', true);
insert into public.expense_categories (id, tenant_id, name) values
  (pg_temp.id(21), pg_temp.id(1), 'Insumos'), (pg_temp.id(22), pg_temp.id(1), 'Transporte'), (pg_temp.id(23), pg_temp.id(1), 'Nómina');
-- La línea guarda cómo se llamaba la cuenta entonces; se muestra cómo se llama hoy. La 6801 ya no está.
insert into public.accounts (id, tenant_id, code, name, type, category, is_active)
select pg_temp.id(90 + n), pg_temp.id(1), code, name, 'expense', 'operatingExpense', true
  from (values (1, '7001', 'Insumos del taller'), (2, '6402', 'Fletes'), (3, '6101-01', 'Sueldo de Ana'), (4, '6101-02', 'Sueldo de Beto')) c(n, code, name);
insert into public.payment_methods (id, tenant_id, code, name, account_id) values
  (pg_temp.id(31), pg_temp.id(1), 'cash', 'Efectivo', pg_temp.id(81)), (pg_temp.id(32), pg_temp.id(1), 'transfer', 'Transferencia', pg_temp.id(82));
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, date) values (pg_temp.id(41), pg_temp.id(1), '7788', 'Distribuidora Valle', '2026-03-10');

-- n, taller, día y hora, total, categoría, medio, quién, cuenta, nota
create temp table inventado (n integer, shop integer, at timestamptz, total integer, category integer, method integer, who integer, account text, notes text, supplier text);
insert into inventado values
  (101, 1, '2026-03-19T00:00:00Z', 5000, 21, 31, 11, '7001', 'Guantes y ESPONJAS', 'Ferretería Ñuble'),
  (102, 1, '2026-03-18T23:30:00Z', 12500, 22, 31, 12, '6402', 'Entrega', 'Courier'),
  -- A las 22:00 de Chile ya es 16 en UTC: es del 15.
  (103, 1, '2026-03-16T01:00:00Z', 3000, 21, 32, 11, '7001', 'Aceite', null),
  (104, 1, '2026-03-15T00:00:00Z', 70000, 23, 32, 11, '6101-01', 'Pago de salario', 'Ana'),
  (105, 1, '2026-03-15T00:00:00Z', 50000, 23, 31, 11, '6101-02', 'Pago de salario', 'Beto'),
  (106, 1, '2026-02-28T00:00:00Z', 9000, null, null, 11, '6801', 'Sin categoría', null),
  (107, 1, '2026-02-10T00:00:00Z', 40000, 23, 31, 11, '6101-01', 'Un solo sueldo', 'Ana'),
  (108, 1, '2026-02-05T00:00:00Z', 1000, 21, 31, 12, '7001', 'Lija', null),
  (201, 2, '2026-03-19T00:00:00Z', 99999, null, null, 14, '7001', 'Ajeno', null),
  (301, 3, '2026-03-18T12:30:00Z', 100, null, null, 15, '7001', 'Otra zona', null);
insert into public.expenses (id, tenant_id, expense_number, category_id, supplier_name, document_type, document_number, issue_date, posting_status, payment_status,
    payment_method_id, subtotal, total_amount, amount_paid, balance, notes, created_by, created_at)
select pg_temp.id(n), pg_temp.id(shop), 'GTO-' || n, pg_temp.id(category), supplier, 'receipt', case n when 101 then 'B-555' end, at, 'posted', 'paid',
       pg_temp.id(method), total, total, total, 0, notes, pg_temp.id(who), '2026-03-19T00:00:00Z'::timestamptz + n * interval '1 minute'
  from inventado;
insert into public.expense_lines (id, tenant_id, expense_id, line_index, account_id, account_code, account_name, description, quantity, unit_price, subtotal, total)
select pg_temp.id(n + 500), pg_temp.id(shop), pg_temp.id(n), 0,
       coalesce((select a.id from public.accounts a where a.tenant_id = pg_temp.id(shop) and a.code = account), gen_random_uuid()), account, 'Cuenta ' || account, 'Detalle ' || n, 1, total, total, total from inventado;
insert into public.expense_links (id, tenant_id, expense_id, purchase_invoice_id, link_kind, allocated_amount)
values (pg_temp.id(61), pg_temp.id(1), pg_temp.id(102), pg_temp.id(41), 'delivery', 12500);
insert into public.expense_payments (id, tenant_id, expense_id, payment_method_id, amount, payment_date)
values (pg_temp.id(71), pg_temp.id(1), pg_temp.id(106), pg_temp.id(31), 4000, now()), (pg_temp.id(72), pg_temp.id(1), pg_temp.id(106), pg_temp.id(32), 5000, now());
set local session_replication_role = origin;

-- 1. Lo que ve quien lleva la contabilidad -------------------------------------------------------------------
select is(pg_temp.seen(pg_temp.page(11)),
  '2026-03-19 GTO-101 5000 | 2026-03-18 GTO-102 12500 | 2026-03-15 GTO-105+GTO-104 120000 | 2026-03-15 GTO-103 3000 | 2026-02-28 GTO-106 9000 | 2026-02-10 GTO-107 40000 | 2026-02-05 GTO-108 1000',
  'por día, lo último primero; los sueldos del mismo día, en una línea, y uno solo, como cualquiera');
select is(pg_temp.page(11) - 'rows' - 'months' - 'kinds' - 'tenant_id',
  '{"page": 1, "total": 7, "books": true, "today": "2026-03-20", "all": 8, "count": 8, "sum": 190500, "owed": {"count": 0, "total": 0}}'::jsonb, 'las cifras de arriba');
select is(pg_temp.page(11)->'months',
  '[{"month": "2026-03-01", "count": 5, "total": 140500}, {"month": "2026-02-01", "count": 3, "total": 50000, "by_now": 41000}]'::jsonb,
  'cada mes con su total, y del anterior, cuánto iba a esta altura');
select is(pg_temp.page(11)->'kinds',
  '[{"id": "sueldos", "name": "Sueldos", "count": 3, "total": 160000}, {"id": "6402", "name": "Fletes", "count": 1, "total": 12500}, {"id": "6801", "name": "Cuenta 6801", "count": 1, "total": 9000}, {"id": "7001", "name": "Insumos del taller", "count": 3, "total": 9000}]'::jsonb,
  'en qué se fue, por cuenta y con el nombre que tiene hoy; los sueldos, juntos');
select is((select string_agg((r->>'opens') || '/' || (r->>'closes'), ' ' order by o) from jsonb_array_elements(pg_temp.page(11)->'rows') with ordinality l(r, o)),
  'true/false false/false false/false false/true true/false false/false false/true', 'dónde empieza y termina cada mes');
select is(pg_temp.page(11)->'rows'->0->'items'->0,
  '{"id": "9a570000-0000-4000-8000-000000000101", "number": "GTO-101", "notes": "Guantes y ESPONJAS", "detail": "Detalle 101", "document": "B-555", "supplier": "Ferretería Ñuble", "kind": "Insumos del taller", "method": "Efectivo", "total": 5000}'::jsonb,
  'un gasto trae lo que se ve, y no dice que está pagado');
select is(pg_temp.page(11)->'rows'->1->'items'->0->'purchase', '{"number": "7788", "supplier": "Distribuidora Valle", "kind": "delivery"}'::jsonb, 'el flete dice de qué compra es');
select is(pg_temp.page(11)->'rows'->4->'items'->0->>'method', 'Pago mixto', 'sin medio en el encabezado, el de sus pagos');

-- 2. El día es el que se escribió ------------------------------------------------------------------------------
select is((select string_agg(e.expense_number, ',') from public.expenses e
            join lateral (select (r->>'day')::date as day from jsonb_array_elements(pg_temp.page(case when e.tenant_id = pg_temp.id(1) then 11 when e.tenant_id = pg_temp.id(2) then 14 else 15 end)->'rows') r
                           where r->'items' @> jsonb_build_array(jsonb_build_object('id', e.id))) seen on true
           where e.tenant_id in (pg_temp.id(1), pg_temp.id(2), pg_temp.id(3)) and seen.day is distinct from public.accounting_day_internal(e.tenant_id, e.issue_date)),
  null, 'el mismo día que usan los asientos, en cada taller');
select is(pg_temp.seen(pg_temp.page(15)), '2026-03-19 GTO-301 100', 'con la zona horaria del taller');

-- 3. Buscar y filtrar --------------------------------------------------------------------------------------------
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["esponjas", "nuble"]}')), '2026-03-19 GTO-101 5000', 'sin tildes ni mayúsculas, y en dos campos');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["1[ \\t().+$,/:–-]*2[ \\t().+$,/:–-]*5[ \\t().+$,/:–-]*0[ \\t().+$,/:–-]*0"]}')), '2026-03-18 GTO-102 12500', 'por el monto, con o sin punto');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["distribuidora"]}')), '2026-03-18 GTO-102 12500', 'por la compra a la que pertenece');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["cuenta 6801"]}')), '2026-02-28 GTO-106 9000', 'por la cuenta');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["b-555"]}')), '2026-03-19 GTO-101 5000', 'por el número de la boleta');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["18/03/2026"]}')), '2026-03-18 GTO-102 12500', 'por el día');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["beto"]}')), '2026-03-15 GTO-105 50000', 'de los sueldos de un día, sólo el que se busca');
select is(pg_temp.page(11, '{"patterns": ["nada de esto"]}') @> '{"total": 0, "count": 0, "all": 8, "sum": 0, "rows": [], "months": [], "kinds": []}', true, 'sin resultados no falla');
select is(pg_temp.seen(pg_temp.page(11, '{"kind": "7001"}')), '2026-03-19 GTO-101 5000 | 2026-03-15 GTO-103 3000 | 2026-02-05 GTO-108 1000', 'una cuenta');
select is(pg_temp.page(11, '{"kind": "7001"}')->'kinds', pg_temp.page(11)->'kinds', 'y se pueden seguir eligiendo las demás');
select is(pg_temp.seen(pg_temp.page(11, '{"kind": "sueldos"}')), '2026-03-15 GTO-105+GTO-104 120000 | 2026-02-10 GTO-107 40000', 'los sueldos, de todas sus cuentas');
select is(pg_temp.seen(pg_temp.page(11, '{"patterns": ["transporte"]}')), '2026-03-18 GTO-102 12500', 'su categoría también se busca');
select is(pg_temp.seen(pg_temp.page(11, '{"from": "2026-02-28", "to": "2026-03-15"}')), '2026-03-15 GTO-105+GTO-104 120000 | 2026-03-15 GTO-103 3000 | 2026-02-28 GTO-106 9000', 'entre dos días, con los dos');

-- 4. Por páginas ---------------------------------------------------------------------------------------------------
select is(pg_temp.seen(pg_temp.page(11, '{"page_size": 3, "page": 2}')), '2026-03-15 GTO-103 3000 | 2026-02-28 GTO-106 9000 | 2026-02-10 GTO-107 40000', 'la segunda sigue donde terminó la primera');
select is((pg_temp.page(11, '{"page_size": 3, "page": 99}')->>'page')::integer, 3, 'una página que no existe es la última');
select is(pg_temp.page(11, '{"page_size": 3, "page": 2}')->'months', pg_temp.page(11)->'months', 'los totales son de todo, no de la página');

-- 5. Lo que no es normal ---------------------------------------------------------------------------------------------
set local session_replication_role = replica;
update public.expenses set payment_status = 'pending', amount_paid = 0, balance = total_amount where id = pg_temp.id(103);
update public.expenses set posting_status = 'void' where id = pg_temp.id(101);
update public.expenses set posting_status = 'draft', payment_status = 'pending', balance = total_amount where id = pg_temp.id(108);
set local session_replication_role = origin;
select is(pg_temp.page(11)->'owed', '{"count": 1, "total": 3000}'::jsonb, 'lo que se debe: contabilizado y sin pagar');
select is(pg_temp.seen(pg_temp.page(11, '{"owed": true}')), '2026-03-15 GTO-103 3000', 'y se puede ver solo');
select is(pg_temp.page(11)->'rows'->3->'items'->0->'owes', '3000'::jsonb, 'su fila dice cuánto');
select is((pg_temp.page(11)->'rows'->0->'items'->0->>'state') || ' ' || (pg_temp.page(11)->'rows'->0->>'total'), 'void 0', 'el anulado se ve y no suma');
select is(pg_temp.page(11)->'months'->0->'total', '135500'::jsonb, 'ni en el mes');
select is(pg_temp.page(11)->'rows'->6->'items'->0->>'state', 'draft', 'un borrador lo dice');

-- 6. Quien compra sin llevar la contabilidad ----------------------------------------------------------------------------
select is(pg_temp.seen(pg_temp.page(12)), '2026-03-18 GTO-102 12500 | 2026-02-05 GTO-108 1000', 've los suyos');
select is(pg_temp.page(12) @> '{"books": false, "sum": null, "all": 2}' and not (pg_temp.page(12)->'months'->0 ? 'total') and not (pg_temp.page(12)->'kinds'->0 ? 'total'), true,
  'sin el total del mes: sería el de sus gastos, no el del taller');
set local session_replication_role = replica;
update public.expenses set created_by = pg_temp.id(11) where id = pg_temp.id(102);
set local session_replication_role = origin;
select is(pg_temp.seen(pg_temp.page(12)), '2026-03-18 GTO-102 12500 | 2026-02-05 GTO-108 1000', 'y el flete de una compra, aunque lo haya anotado otra persona');
select is(pg_temp.page(13) @> '{"total": 0, "all": 0}', true, 'sin ese permiso, nada');
select is(pg_temp.seen(pg_temp.page(14)), '2026-03-19 GTO-201 99999', 'otro taller ve lo suyo');

select * from finish();
rollback;
