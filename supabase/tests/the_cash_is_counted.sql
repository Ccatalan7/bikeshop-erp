-- La caja se cuenta y lo que falta se explica (20261218008000), una vez por
-- semana (20261230130000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

-- Un taller con su caja, dos personas, y un vecino -------------------------------

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ca5a0000-0000-4000-8000-000000000001', 'Taller Caja', 'caja@example.invalid', 'America/Santiago', true),
  ('ca5a0000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-caja@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{"account_type":"erp_staff"}', jsonb_build_object('full_name', v.name), now(), now()
  from (values ('ca5a0000-0000-4000-8000-000000000091', 'meson-caja@example.invalid', 'Mesón Prueba'),
               ('ca5a0000-0000-4000-8000-000000000092', 'duena-caja@example.invalid', 'Dueña Prueba'),
               ('ca5a0000-0000-4000-8000-000000000093', 'vecino-caja@example.invalid', 'Vecino Prueba'),
               ('ca5a0000-0000-4000-8000-000000000094', 'cajero-caja@example.invalid', 'Cajero Prueba')) v(id, mail, name);
delete from public.user_profiles where user_id::text like 'ca5a0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ca5a0000-0000-4000-8000-000000000091', 'ca5a0000-0000-4000-8000-000000000001', 'admin', '{"access_accounting":true}', true),
  ('ca5a0000-0000-4000-8000-000000000092', 'ca5a0000-0000-4000-8000-000000000001', 'admin', '{"access_accounting":true}', true),
  ('ca5a0000-0000-4000-8000-000000000093', 'ca5a0000-0000-4000-8000-000000000002', 'admin', '{"access_accounting":true}', true),
  ('ca5a0000-0000-4000-8000-000000000094', 'ca5a0000-0000-4000-8000-000000000001', 'cashier', '{"access_pos":true}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('ca5a0000-0000-4000-8000-000000000001', 'agent_today_owner', 'ca5a0000-0000-4000-8000-000000000092');
insert into public.website_settings (tenant_id, key, value)
select 'ca5a0000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d
on conflict do nothing;

insert into public.employees (id, tenant_id, first_name, last_name, status) values
  ('ca5a0000-0000-4000-8000-000000000071', 'ca5a0000-0000-4000-8000-000000000001', 'Bruno Andrés', 'Sintético', 'active'),
  ('ca5a0000-0000-4000-8000-000000000072', 'ca5a0000-0000-4000-8000-000000000001', 'Ausente', 'Sintético', 'active');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-000000000071', now() - interval '2 days', now() - interval '40 hours', 'approved');

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;
create function pg_temp.caja() returns bigint language sql as $$
  select public.cash_book_balance_internal('ca5a0000-0000-4000-8000-000000000001',
    public.tenant_cash_account_internal('ca5a0000-0000-4000-8000-000000000001'))::bigint
$$;
create function pg_temp.saldo(p_code text) returns bigint language sql as $$
  select coalesce(sum(line.debit_amount - line.credit_amount), 0)::bigint
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id and entry.status = 'posted'
   where line.tenant_id = 'ca5a0000-0000-4000-8000-000000000001' and line.account_code = p_code
$$;
create function pg_temp.corto(p jsonb) returns text language sql as $$
  select concat_ws(' / ', p->>'counted', p->>'expected', p->>'difference')
$$;

create temp table medios on commit drop as
select (array_agg(id order by id) filter (where code = 'cash'))[1] as efectivo,
       (array_agg(id order by id) filter (where code = 'transfer'))[1] as transferencia
  from public.payment_methods where tenant_id = 'ca5a0000-0000-4000-8000-000000000001';

-- Tres ventas de mesón: dos en efectivo y una por transferencia.
insert into public.sales_invoices (
  id, tenant_id, invoice_number, customer_name, status, source,
  subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment
)
select ('ca5a0000-0000-4000-8000-00000000002' || n)::uuid, 'ca5a0000-0000-4000-8000-000000000001',
       'FV-CAJA-' || n, who, 'confirmed', 'quick_sale', total, total, 0, total, 0, total, 'no_tax'
  from (values (1, 'Camila Prueba', 70000), (2, 'Cliente Mostrador', 20000), (3, 'Diego Ejemplo', 9000)) v(n, who, total);
insert into public.sales_payments (
  id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select ('ca5a0000-0000-4000-8000-00000000003' || n)::uuid, 'ca5a0000-0000-4000-8000-000000000001',
       ('ca5a0000-0000-4000-8000-00000000002' || n)::uuid, 'FV-CAJA-' || n,
       case when n = 3 then transferencia else efectivo end, 'caja-' || n, total, now()
  from medios cross join (values (1, 70000), (2, 20000), (3, 9000)) v(n, total);

-- Dos trabajos entregados que quedaron debiendo: uno con su factura, el otro
-- con la suya anulada.
set local session_replication_role = replica;
insert into public.sales_invoices (
  id, tenant_id, invoice_number, customer_name, status, source, subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment, voided_at)
values
  ('ca5a0000-0000-4000-8000-000000000024', 'ca5a0000-0000-4000-8000-000000000001', 'FV-CAJA-4', 'Elena Muestra', 'confirmed', 'quick_sale', 15000, 15000, 0, 15000, 0, 15000, 'no_tax', null),
  ('ca5a0000-0000-4000-8000-000000000025', 'ca5a0000-0000-4000-8000-000000000001', 'FV-CAJA-5', 'Fabián Muestra', 'cancelled', 'quick_sale', 12000, 12000, 0, 12000, 0, 12000, 'no_tax', now());
insert into public.customers (id, tenant_id, name, is_active) values
  ('ca5a0000-0000-4000-8000-000000000061', 'ca5a0000-0000-4000-8000-000000000001', 'Elena Muestra', true);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, priority, total_cost, invoice_id, delivered_at)
select ('ca5a0000-0000-4000-8000-00000000006' || n)::uuid, 'ca5a0000-0000-4000-8000-000000000001', 'PG-CAJA-' || n,
       'ca5a0000-0000-4000-8000-000000000061', 'service', 'ENTREGADO', 'NORMAL', 15000,
       ('ca5a0000-0000-4000-8000-00000000002' || n)::uuid, now() - interval '1 hour'
  from (values (4), (5)) v(n);
set local session_replication_role = origin;

-- Cajas del courier: una entregada y con su factura, otra entregada que pagó
-- quien la mandó (sin factura), y otra que viene en camino.
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('ca5a0000-0000-4000-8000-000000000051', 'ca5a0000-0000-4000-8000-000000000001', 'Mayorista Prueba', true);
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  ('ca5a0000-0000-4000-8000-000000000052', 'ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-000000000051', 'mail', '7001', now() - interval '6 days', 50000, 'ok');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
select 'ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-000000000051', 'ca5a0000-0000-4000-8000-000000000052',
       kind, at, 'mail', kind || n, jsonb_build_object('freight_order', n, 'carrier', 'Courier Prueba') || extra
  from (values ('shipped', '990001', now() - interval '2 days', '{"due": 11900, "sender": "MAYORISTA PRUEBA"}'::jsonb),
               ('delivered', '990001', now() - interval '3 hours', '{"received_by": "BRUNO"}'),
               ('shipped', '990002', now() - interval '2 days', '{"due": 8000, "sender": "MAYORISTA PRUEBA"}'),
               ('delivered', '990002', now() - interval '3 hours', '{"received_by": "BRUNO"}'),
               ('shipped', '990003', now() - interval '1 day', '{"due": 7000, "sender": "MAYORISTA PRUEBA"}')) v(kind, n, at, extra);
-- Los correos ya clasificados: aquí no se prueba al clasificador.
set local session_replication_role = replica;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('ca5a0000-0000-4000-8000-0000000000a1', 'ca5a0000-0000-4000-8000-000000000001', 'gmail', 'taller@caja.example', true);
insert into public.mail_messages (
  tenant_id, mailbox_id, provider_message_id, direction, kind, from_address, subject, body_text, facts, received_at, provider_read)
values
  ('ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-0000000000a1', 'flete-1', 'in', 'freight_invoice',
   'dte@courier.example', 'Factura', 'Adjunto', '{"folio": "61234", "freight_order": "990001"}', now() - interval '3 hours', true),
  ('ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-0000000000a1', 'tr-1', 'in', 'transfer',
   'avisos@banco.example', 'Transferencia recibida', 'Monto', '{"amount": "70000", "payer": "Camila Prueba"}', now() - interval '1 hour', true);
set local session_replication_role = origin;

-- 1. Quién puede ------------------------------------------------------------------

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['cash_count_context_v1()', 'record_cash_count_v1(text, numeric, jsonb, jsonb, text, uuid)',
       'list_cash_counts_v1(integer)', 'record_freight_expense_v1(text)', 'cash_count_json_internal(public.cash_counts)',
       'record_cash_item_internal(uuid, uuid, uuid, text, jsonb)', 'post_cash_expense_internal(uuid, uuid, public.accounts, uuid, uuid, text, text, text, text, text, timestamptz, numeric, numeric, text)',
       'post_cash_difference_internal(public.cash_counts, uuid, numeric, text, text)', 'ring_erp_notice_internal(uuid, uuid)',
       'agent_today_cash_internal(uuid, uuid, timestamptz)', 'freight_to_record_internal(uuid)']) f
    cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'cash_count_context_v1(): authenticated, list_cash_counts_v1(integer): authenticated, record_cash_count_v1(text, numeric, jsonb, jsonb, text, uuid): authenticated, record_freight_expense_v1(text): authenticated',
  'el equipo cuenta; lo de adentro no se llama desde afuera');
select is((select string_agg(r || ' ' || p, ', ' order by r, p)
     from unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
    where has_table_privilege(r, 'public.cash_counts', p)),
  'authenticated SELECT', 'un conteo se lee, y se escribe sólo con su comando');
select throws_like($$select public.cash_count_context_v1()$$, '%cash_count_forbidden%', 'sin sesión no se ve la caja');

-- 2. Qué debería haber, y qué parece faltar ------------------------------------------

select pg_temp.entra('ca5a0000-0000-4000-8000-000000000091');
create temp table antes on commit drop as select public.cash_count_context_v1() as c;
select is((select (c->>'expected')::bigint from antes), 90000::bigint, 'dos ventas en efectivo');
select is(
  (select jsonb_agg(jsonb_build_object('k', hint->>'kind', 'a', hint->'amount', 'q', coalesce(hint->>'supplier', hint->>'customer')) order by hint->>'kind')
     from antes, jsonb_array_elements(c->'hints') hint),
  '[{"k":"freight","a":-11900,"q":"Mayorista Prueba"},{"k":"owes","a":15000,"q":"Elena Muestra"},{"k":"sale_transferred","a":-70000,"q":"Camila Prueba"}]'::jsonb,
  'el flete con factura, quien se fue debiendo y la venta que llegó por transferencia; el envío que pagó otro, el que viene y la factura anulada, no');
select is(
  (select jsonb_agg(paid->>'detail') from antes, jsonb_array_elements(c->'other_payments') paid),
  '["FV-CAJA-3"]'::jsonb, 'lo que no quedó en efectivo y el banco no ha mostrado');
select is((select c->'workers'->0->>'name' from antes), 'Bruno Sintético', 'quien ha venido, por su primer nombre');
select is((select jsonb_array_length(c->'workers') from antes), 1, 'y quien no ha venido no aparece');
select ok((select not exists (select 1 from jsonb_array_elements(c->'methods') m where m->>'code' in ('cash', 'check')) from antes),
  'los medios para corregir un cobro no incluyen el efectivo');
select is((select c->'last' from antes), null, 'nadie ha contado todavía');

-- 3. Contar, explicando ---------------------------------------------------------------

create temp table conteo on commit drop as
select public.record_cash_count_v1('caja:prueba:1', 70600,
  '{"20000":3,"10000":1,"500":1,"100":1}'::jsonb,
  '[{"kind":"purchase","amount":2500,"what":"Paños","category":"cleaning"},
    {"kind":"wage","amount":5000,"employee_id":"ca5a0000-0000-4000-8000-000000000071"},
    {"kind":"deposit","amount":10000,"what":"Dueña"},
    {"kind":"purchase","amount":0,"what":"Sin monto","title":"Sin monto"}]'::jsonb,
  'Se pagó con sencillo', null) as c;
select is((select pg_temp.corto(c) from conteo), '70600 / 72500 / -1900', 'falta lo que no se explicó');
select is(pg_temp.caja(), 70600::bigint, 'el libro queda en lo contado');
select is(
  (select jsonb_agg(jsonb_build_object('k', item->>'kind', 'ok', item->'ok', 'a', item->'amount')) from conteo, jsonb_array_elements(c->'items') item),
  '[{"k":"purchase","ok":true,"a":-2500},{"k":"wage","ok":true,"a":-5000},{"k":"deposit","ok":true,"a":-10000},{"k":"purchase","ok":false,"a":null}]'::jsonb,
  'lo que falla queda nombrado y no bota el conteo');
select is(pg_temp.saldo('6199'), 1900::bigint, 'lo que no se explicó va a Diferencias de Caja');
select is(pg_temp.saldo('1102'), 10000::bigint, 'lo que se llevaron queda por llegar al banco');
select is(pg_temp.saldo('6205'), 2500::bigint, 'la compra chica, en su cuenta');
select is((select amount::bigint from public.employee_advances where tenant_id = 'ca5a0000-0000-4000-8000-000000000001'), 5000::bigint,
  'el adelanto se descuenta en el próximo sueldo');
select is((select c->>'by' from conteo), 'Mesón Prueba', 'dice quién contó');

-- Quien cobra y no lleva los sueldos ve el monto que salió y no a quién se le pagó (20261230100000).
create temp table salidas on commit drop as select 'x'::text as quien, '{}'::jsonb as fila where false;
insert into salidas select 'mesón', item from jsonb_array_elements(public.list_cash_counts_v1(5)->'counts') n, jsonb_array_elements(n->'items') item where item->>'kind' = 'wage';
select pg_temp.entra('ca5a0000-0000-4000-8000-000000000094');
insert into salidas select 'cajero', item from jsonb_array_elements(public.list_cash_counts_v1(5)->'counts') n, jsonb_array_elements(n->'items') item where item->>'kind' = 'wage';
insert into salidas select 'cajero al contar', item from jsonb_array_elements(public.cash_count_context_v1()->'last'->'items') item where item->>'kind' = 'wage';
select ok((select fila::text like '%Bruno%' from salidas where quien = 'mesón'), 'quien lleva los sueldos ve a quién');
select is((select jsonb_agg(jsonb_build_object('q', quien, 't', fila->>'title', 'a', fila->'amount') order by quien) from salidas where quien <> 'mesón'),
  '[{"q":"cajero","t":"Pago al equipo","a":-5000},{"q":"cajero al contar","t":"Pago al equipo","a":-5000}]'::jsonb, 'quien cobra, sólo cuánto');
select ok((select bool_and(fila::text !~ 'Bruno|ca5a0000-0000-4000-8000-000000000071') from salidas where quien <> 'mesón'), 'sin nombre ni ficha');
select pg_temp.entra('ca5a0000-0000-4000-8000-000000000091');

-- El mismo envío otra vez, y la misma clave con otra cosa.
select is(
  (select (public.record_cash_count_v1('caja:prueba:1', 70600, null, '[]'::jsonb, null, null)) - 'replayed'),
  (select c - 'replayed' from conteo), 'repetir el envío devuelve el mismo conteo');
select is((select count(*)::integer from public.cash_counts where tenant_id = 'ca5a0000-0000-4000-8000-000000000001'), 1, 'y no hay otro');
select throws_like($$select public.record_cash_count_v1('caja:prueba:1', 99, null, null, null, null)$$,
  '%cash_count_key_reused%', 'la misma clave con otro monto no pisa lo guardado');
select throws_like($$select public.record_cash_count_v1('caja:prueba:mala', 70000, '{"20000":3}'::jsonb, null, null, null)$$,
  '%cash_count_denominations_mismatch%', 'los billetes tienen que sumar el total');
select throws_like($$select public.record_cash_count_v1('caja:prueba:mala', -1, null, null, null, null)$$,
  '%cash_count_invalid%', 'no se cuenta menos que cero');

-- 4. El aviso a quien manda -------------------------------------------------------------

select is(
  (select jsonb_agg(jsonb_build_object('t', title, 'b', body, 's', severity, 'r', route, 'para', recipient_user_id))
     from public.erp_notifications where tenant_id = 'ca5a0000-0000-4000-8000-000000000001' and type = 'cash_counted'),
  '[{"t":"Caja contada · $70.600","b":"Faltan $1.900 · 3 cosas anotadas · Mesón Prueba","s":"warning","r":"/accounting/cash","para":"ca5a0000-0000-4000-8000-000000000092"}]'::jsonb,
  'con la cifra, lo que falta y quién contó');

-- 5. Lo que se anota después y es de antes ------------------------------------------------

select is(
  (select jsonb_build_object('afuera', page->'handed', 'desde', page->>'handed_since',
            'fletes', (select jsonb_agg(concat(box->>'supplier', ' ', box->>'amount')) from jsonb_array_elements(page->'freights') box))
     from public.list_cash_counts_v1(5) page),
  jsonb_build_object('afuera', 10000, 'desde', (now() at time zone 'America/Santiago')::date::text,
    'fletes', '["Mayorista Prueba -11900"]'::jsonb),
  'la página dice lo que está por depositar, desde cuándo, y el flete sin anotar');
create temp table flete on commit drop as select public.record_freight_expense_v1('990001') as f;
select is((select (f->>'amount')::integer from flete), 11900, 'el flete, por lo que dice su factura');
select is(pg_temp.caja(), 70600::bigint, 'esa plata ya no estaba cuando se contó: el libro no se mueve');
select is(
  (select pg_temp.corto(row) from jsonb_array_elements(public.list_cash_counts_v1(5)->'counts') row),
  '70600 / 60600 / 10000', 'y ese conteo queda explicado con él');
select is((select public.list_cash_counts_v1(5)->'freights'), '[]'::jsonb, 'y sale de lo que falta anotar');
select is((select tax_amount::bigint from public.expenses where id = (select (f->>'expense_id')::uuid from flete)), 1900::bigint,
  'con su IVA');
select is((select (public.record_freight_expense_v1('990001'))->'replayed'), 'true'::jsonb, 'otro toque no lo paga dos veces');
select is((select count(*)::integer from public.expenses where tenant_id = 'ca5a0000-0000-4000-8000-000000000001' and document_number = '61234'), 1,
  'y hay un solo gasto');
select throws_like($$select public.record_freight_expense_v1('990002')$$, '%freight_not_found%', 'el que pagó otro no se anota');

-- Y si ese gasto se borra, el conteo vuelve a como estaba.
delete from public.expenses where id = (select (f->>'expense_id')::uuid from flete);
select is(pg_temp.caja(), 70600::bigint, 'borrarlo tampoco mueve el libro');
select is(
  (select pg_temp.corto(row) from jsonb_array_elements(public.list_cash_counts_v1(5)->'counts') row),
  '70600 / 72500 / -1900', 'y el conteo vuelve a mostrar lo que faltaba');
select is((select jsonb_array_length(public.list_cash_counts_v1(5)->'freights')), 1, 'y el flete vuelve a estar sin anotar');

-- 6. Contar de nuevo es corregir ---------------------------------------------------------

select is((select public.cash_count_context_v1()->>'replaces'), (select c->>'id' from conteo), 'al rato, el conteo nuevo corrige al anterior');
select is((select (public.cash_count_context_v1()->>'expected')::bigint), 72500::bigint, 'y se compara con lo mismo');
create temp table corregido on commit drop as
select public.record_cash_count_v1('caja:prueba:2', 72500, null,
  jsonb_build_array(jsonb_build_object('kind', 'sale_method', 'payment_id', 'ca5a0000-0000-4000-8000-000000000032',
    'method_id', (select transferencia from medios))), null, (select (c->>'id')::uuid from conteo)) as c;
select is((select pg_temp.corto(c) from corregido), '72500 / 52500 / 20000', 'una venta que no fue en efectivo baja lo que debería haber');
select is((select method.code from public.sales_payments payment join public.payment_methods method on method.id = payment.payment_method_id
            where payment.id = 'ca5a0000-0000-4000-8000-000000000032'), 'transfer', 'y queda con su medio de verdad');
select is(pg_temp.caja(), 72500::bigint, 'el libro, en lo último que se contó');
select is(pg_temp.saldo('6199'), -20000::bigint, 'con una sola diferencia, no la suma de las dos');
select is(
  (select jsonb_agg(jsonb_build_object('t', title, 'b', body)) from public.erp_notifications
    where tenant_id = 'ca5a0000-0000-4000-8000-000000000001' and type = 'cash_counted'),
  '[{"t":"Caja contada · $72.500","b":"Sobran $20.000 · 1 cosa anotada · Mesón Prueba"}]'::jsonb,
  'y el aviso es el mismo, con la cifra nueva');
select is((select jsonb_array_length(public.list_cash_counts_v1(5)->'counts')), 1, 'en la lista queda sólo el que vale');

select is((select count(*)::integer from (
    select entry.id from public.journal_entries entry join public.journal_lines line on line.entry_id = entry.id
     where entry.tenant_id = 'ca5a0000-0000-4000-8000-000000000001' group by entry.id
    having sum(line.debit_amount) <> sum(line.credit_amount)) bad), 0, 'ningún asiento descuadrado');

-- 7. En «Hoy» -------------------------------------------------------------------------------

-- Hoy, mañana y pasado tienen turno hasta las 19. La semana configurada
-- arriba no basta si la fecha de la corrida deja un feriado entre conteos.
update public.workshop_calendar_days
   set closed = false
 where tenant_id = 'ca5a0000-0000-4000-8000-000000000001' and origin = 'holiday'
   and day between (now() at time zone 'America/Santiago')::date
               and (now() at time zone 'America/Santiago')::date + 2;

create function pg_temp.hoy(p_hora text) returns jsonb language sql as $$
  select (select jsonb_build_object('g', row.grp, 'desde', row.fresh_at is not null, 'dias', row.data#>>'{cash,days}')
            from public.agent_today_cash_internal('ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-000000000091',
              (((now() at time zone 'America/Santiago')::date + 2)::text || ' ' || p_hora)::timestamp at time zone 'America/Santiago') row
           where row.kind = 'cash_count')
$$;
-- Una vez por semana (20261230130000): pg_temp.hoy mira pasado mañana.
create function pg_temp.contada_hace(p_dias integer, p_hora text) returns void language sql as $$
  update public.cash_counts
     set counted_at = (((now() at time zone 'America/Santiago')::date + 2 - p_dias)::text || ' ' || p_hora)::timestamp at time zone 'America/Santiago'
   where tenant_id = 'ca5a0000-0000-4000-8000-000000000001' and replaced_by is null
$$;
select pg_temp.contada_hace(6, '11:00');
select is(pg_temp.hoy('12:00'), null, 'a los seis días todavía no toca');
select is(pg_temp.hoy('18:20'), null, 'tampoco al cerrar');
select pg_temp.contada_hace(7, '18:50');
select is(pg_temp.hoy('12:00'), '{"g":"calm","desde":false,"dias":"7"}'::jsonb, 'a la semana sale desde la mañana, sin esperar la hora en que se contó');
select is(pg_temp.hoy('18:20'), '{"g":"first","desde":true,"dias":"7"}'::jsonb, 'cerca del cierre, primero; y un «Después» de la mañana ya no vale');
select pg_temp.contada_hace(20, '17:30');
select is(pg_temp.hoy('12:00'), '{"g":"calm","desde":false,"dias":"20"}'::jsonb, 'y sigue ahí hasta que se cuenta');

-- Un día sin turno no cambia cuándo toca.
insert into public.workshop_calendar_days (tenant_id, day, closed, name, origin)
values ('ca5a0000-0000-4000-8000-000000000001', (now() at time zone 'America/Santiago')::date + 1,
        true, 'Sin turno', 'workshop')
on conflict (tenant_id, day) do update set closed = true;
select pg_temp.contada_hace(2, '18:50');
select is(pg_temp.hoy('12:00'), null, 'contada antes de un día cerrado: no toca');

select is(
  (select jsonb_agg(row.data->'freight'->>'order') from public.agent_today_cash_internal(
     'ca5a0000-0000-4000-8000-000000000001', 'ca5a0000-0000-4000-8000-000000000091', now()) row where row.kind = 'freight_pay'),
  '["990001"]'::jsonb, 'el flete sin anotar');

-- 8. El vecino ---------------------------------------------------------------------------------

select pg_temp.entra('ca5a0000-0000-4000-8000-000000000093');
select is((select public.list_cash_counts_v1(5)->'counts'), '[]'::jsonb, 'otro taller no ve estos conteos');
select is(
  (select item->'ok' from jsonb_array_elements(public.record_cash_count_v1('caja:vecino:1', 0, null,
     '[{"kind":"sale_method","payment_id":"ca5a0000-0000-4000-8000-000000000031","method_id":null}]'::jsonb, null, null)->'items') item),
  'false'::jsonb, 'ni corrige un cobro ajeno');
select throws_like($$select public.record_freight_expense_v1('990001')$$, '%freight_not_found%', 'ni paga su flete');
select is(
  (select replaced_by from public.cash_counts where id = (select (c->>'id')::uuid from corregido)), null,
  'ni reemplaza su conteo');

select * from finish();
rollback;
