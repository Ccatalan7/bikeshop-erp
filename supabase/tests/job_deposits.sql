-- El abono de un trabajo (flujo del trabajo, bloque 4, tramo 4, 20261215230000).
-- Apagado, cobrar antes de terminar confirma la factura como siempre. Prendido,
-- lo que entra antes de terminar queda en «Anticipos de Clientes» (2140), la
-- factura sigue en borrador y el trabajo se sigue editando; terminar la confirma
-- con el abono aplicado; volver, cancelar y «Deshacer» no pierden un peso.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Datos
-- sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(68);

-- 1. Quién puede qué.
select ok(not has_function_privilege('authenticated',
    'public.apply_sales_deposits_internal(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.sales_payments_to_deposits_internal(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.sales_payment_is_job_deposit_internal(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.job_deposits_mode_v1()', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.job_deposits_set_mode_v1(text)', 'EXECUTE'),
  'lo de adentro sólo lo llaman los comandos');
select ok(has_function_privilege('authenticated', 'public.job_deposits_mode_v1()', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)', 'EXECUTE'),
  'la app lee el interruptor y sigue cobrando con el mismo comando');

-- 2. El taller.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c4230000-0000-4000-8000-000000000001', 'Abonos', 'abonos@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c4230000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-abonos@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'c4230000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c4230000-0000-4000-8000-000000000011', 'c4230000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('c4230000-0000-4000-8000-000000000101', 'c4230000-0000-4000-8000-000000000001',
   'Cliente que abona', '+56 9 1234 5678', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('c4230000-0000-4000-8000-000000000301', 'c4230000-0000-4000-8000-000000000001',
   'c4230000-0000-4000-8000-000000000101', 'Oxford', 'Beast');
insert into public.products (
  id, tenant_id, name, sku, price, cost, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level
) values (
  'c4230000-0000-4000-8000-000000000401', 'c4230000-0000-4000-8000-000000000001',
  'Cadena 8 velocidades', 'ABONO-CADENA-8', 15000, 8000, 'product', false,
  true, 0, 0, 0, 100);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 10, stock_quantity = 10
 where id = 'c4230000-0000-4000-8000-000000000401';
select set_config('app.skip_stock_adjustment_trigger', '', true);

create temp table st on commit drop as
select upper(code) as code, id from public.job_statuses
 where tenant_id = 'c4230000-0000-4000-8000-000000000001';
create temp table efectivo on commit drop as
select method.id, account.code as cuenta
  from public.payment_methods method
  join public.accounts account on account.id = method.account_id
 where method.tenant_id = 'c4230000-0000-4000-8000-000000000001' and method.is_active
 order by method.sort_order limit 1;

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind,
  status, status_id, priority, client_request, created_by, arrival_date
)
select ('c4230000-0000-4000-8000-0000000002' || lpad(n::text, 2, '0'))::uuid,
       'c4230000-0000-4000-8000-000000000001', 'PG-A-' || n,
       'c4230000-0000-4000-8000-000000000101', 'c4230000-0000-4000-8000-000000000301',
       'service', 'service', 'bike', 'EN_CURSO', (select id from st where code = 'EN_CURSO'),
       'NORMAL', 'Trabajo ' || n, 'c4230000-0000-4000-8000-000000000011', now() - interval '5 days'
from generate_series(1, 10) n;
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id)
select tenant_id, id, bike_id from public.mechanic_jobs
 where tenant_id = 'c4230000-0000-4000-8000-000000000001';
-- Cada uno: una cadena y su mano de obra, $24.000.
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_sku, product_name,
  item_type, quantity, unit_price, total_price, location_key)
select job.tenant_id, job.id, line.product_id::uuid, line.sku, line.name, line.kind, 1, line.price, line.price, 'none'
from public.mechanic_jobs job
cross join (values
  ('c4230000-0000-4000-8000-000000000401', 'ABONO-CADENA-8', 'Cadena 8 velocidades', 'product', 15000),
  (null, null, 'Cambio de cadena', 'service', 9000)) as line(product_id, sku, name, kind, price)
where job.tenant_id = 'c4230000-0000-4000-8000-000000000001';

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4230000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4230000-0000-4000-8000-000000000011', true);
select public.create_billable_invoice_from_mechanic_job(id) from public.mechanic_jobs
 where tenant_id = 'c4230000-0000-4000-8000-000000000001';

create temp view factura as
select job.job_number as numero, job.id as job_id, job.status as trabajo, job.is_paid,
       invoice.id, invoice.invoice_number, invoice.status, invoice.total::bigint as total,
       invoice.paid_amount::bigint as pagado, invoice.balance::bigint as saldo, invoice.date
  from public.mechanic_jobs job
  join public.sales_invoices invoice
    on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
 where job.tenant_id = 'c4230000-0000-4000-8000-000000000001';
create temp view stock as
select inventory_qty::int as qty from public.products where id = 'c4230000-0000-4000-8000-000000000401';
-- Lo que el libro dice hoy de una cuenta: débitos menos créditos.
create or replace function pg_temp.cuenta(p_code text) returns bigint language sql as $$
  select coalesce(sum(line.debit_amount - line.credit_amount), 0)::bigint
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id
   where entry.tenant_id = 'c4230000-0000-4000-8000-000000000001' and line.account_code = p_code;
$$;
create or replace function pg_temp.mover(
  p_number text, p_code text, p_key text, p_undo boolean default false
) returns jsonb language plpgsql as $$
declare v_job uuid; v_undo uuid;
begin
  select job_id into v_job from factura where numero = p_number;
  if p_undo then
    select t.id into v_undo from public.mechanic_job_status_transitions t
     where t.job_id = v_job order by t.occurred_at desc, t.created_at desc limit 1;
  end if;
  return public.transition_mechanic_job_status_v2(
    v_job, (select id from st where code = p_code), p_key, null, null, v_undo);
end;
$$;
create or replace function pg_temp.cobrar(p_number text, p_amount numeric, p_key text) returns jsonb
language sql as $$
  select public.register_sales_payment_with_invoice_tax(
    (select id from factura where numero = p_number), (select id from efectivo), p_key,
    p_amount, now(), null, null, 'no_tax');
$$;
create or replace function pg_temp.estado(p_number text) returns text language sql as $$
  select trabajo || ' ' || status || ' ' || pagado || '/' || total || ' saldo ' || saldo
    from factura where numero = p_number;
$$;
select public.job_accounting_gates_set_mode_v1('on');

-- 3. Apagado: cobrar confirma la factura, como siempre.
select is(public.job_deposits_mode_v1(), 'off', 'parte apagado');
select is(pg_temp.cobrar('PG-A-6', 10000, 'a:cobro-6') ->> 'deposit', 'false',
  'apagado, lo que entra no es un abono');
select is(pg_temp.estado('PG-A-6') || ' ' || (select qty from stock),
  'EN_CURSO confirmed 10000/24000 saldo 14000 9', 'confirma la factura y saca el stock');
select is(pg_temp.cuenta('2140'), 0::bigint, 'sin cuenta de anticipos');
select is(public.mechanic_job_invoice_lock_internal('c4230000-0000-4000-8000-000000000001',
    (select id from factura where numero = 'PG-A-6')), 'paid', 'y el trabajo queda cerrado');

select is(public.job_deposits_set_mode_v1('on'), 'on', 'el administrador los prende');
create temp table base on commit drop as
select pg_temp.cuenta('1130') as cxc, pg_temp.cuenta((select cuenta from efectivo)) as caja,
       pg_temp.cuenta('4100') as ventas, (select qty from stock) as qty;

-- 4. Un abono: entra a la caja, la factura sigue en borrador y el trabajo abierto.
select is(pg_temp.cobrar('PG-A-1', 10000, 'a:abono-1') ->> 'deposit', 'true', 'es un abono');
select is(pg_temp.estado('PG-A-1'), 'EN_CURSO draft 10000/24000 saldo 14000',
  'la factura sigue en borrador, con lo abonado y su saldo');
select is((select pg_temp.cuenta(cuenta) - base.caja from efectivo, base), 10000::bigint,
  'el dinero está en la caja');
select is(pg_temp.cuenta('2140'), -10000::bigint, 'y se le debe al cliente');
select is((select pg_temp.cuenta('4100') - ventas from base), 0::bigint, 'sin venta todavía');
select is((select qty - (select qty from stock) from base), 0, 'ni stock');
select is(public.mechanic_job_invoice_lock_internal('c4230000-0000-4000-8000-000000000001',
    (select id from factura where numero = 'PG-A-1')), null, 'el trabajo se sigue editando');
select is((select is_paid from factura where numero = 'PG-A-1'), false, 'y no figura pagado');
select is(pg_temp.cobrar('PG-A-1', 10000, 'a:abono-1') ->> 'replayed', 'true',
  'la misma llave no abona dos veces');
select throws_ok($$ select pg_temp.cobrar('PG-A-1', 20000, 'a:abono-1-de-mas') $$, 'P0001', null,
  'no se abona más que el saldo');

-- Se agrega una pieza con el abono dentro: la factura la toma.
update public.mechanic_job_items set unit_price = 12000, total_price = 12000
 where job_id = 'c4230000-0000-4000-8000-000000000201' and item_type = 'service';
select public.sync_job_to_invoice('c4230000-0000-4000-8000-000000000201');
select is(pg_temp.estado('PG-A-1'), 'EN_CURSO draft 10000/27000 saldo 17000',
  'un precio nuevo cambia el total y el saldo, no el abono');

-- 5. Terminar confirma la factura con el abono aplicado.
select is(pg_temp.mover('PG-A-1', 'FINALIZADO', 'a:terminar-1') -> 'invoice' ->> 'result',
  'confirmada', 'terminar la confirma');
select is(pg_temp.estado('PG-A-1'), 'FINALIZADO confirmed 10000/27000 saldo 17000', 'con su saldo');
select is(pg_temp.cuenta('2140'), 0::bigint, 'el anticipo se aplicó entero');
select is((select pg_temp.cuenta('1130') - cxc from base), 17000::bigint, 'por cobrar queda el saldo');
select is((select (pg_temp.cuenta('4100') - ventas) from base), -27000::bigint, 'y la venta completa');
select is((select qty - (select qty from stock) from base), 1, 'con la cadena fuera');
select is((select count(*)::int from public.journal_entries
            where tenant_id = 'c4230000-0000-4000-8000-000000000001'
              and source_module = 'sales_payment_applications'), 1, 'un asiento por abono aplicado');

-- «Deshacer» lo deja como antes de terminar.
select pg_temp.mover('PG-A-1', 'EN_CURSO', 'a:deshacer-1', true);
select is(pg_temp.estado('PG-A-1') || ' ' || pg_temp.cuenta('2140'),
  'EN_CURSO draft 10000/27000 saldo 17000 -10000', '«Deshacer» devuelve el borrador y el anticipo');
select is((select pg_temp.cuenta('1130') - cxc from base), 0::bigint, 'nada por cobrar');

-- Terminar otra vez, cobrar el saldo, y volver: cobrada completa después de
-- terminar, no se toca.
select pg_temp.mover('PG-A-1', 'FINALIZADO', 'a:terminar-1b');
select is(pg_temp.cobrar('PG-A-1', 17000, 'a:saldo-1') ->> 'deposit', 'false',
  'con el trabajo terminado, lo que entra paga la factura');
select is(pg_temp.estado('PG-A-1'), 'FINALIZADO paid 27000/27000 saldo 0', 'que queda pagada');
select is((select is_paid from factura where numero = 'PG-A-1'), true, 'y el trabajo, pagado');
select is(pg_temp.mover('PG-A-1', 'EN_CURSO', 'a:volver-1') -> 'invoice' ->> 'result', 'con_pagos',
  'cobrada completa después de terminar no se reabre');
select is(pg_temp.estado('PG-A-1'), 'EN_CURSO paid 27000/27000 saldo 0', 'sigue pagada');

-- 6. Pagado completo por adelantado.
select pg_temp.cobrar('PG-A-2', 24000, 'a:todo-2');
select is(pg_temp.estado('PG-A-2'), 'EN_CURSO draft 24000/24000 saldo 0', 'pagado entero, sin confirmar');
select is(pg_temp.mover('PG-A-2', 'ENTREGADO', 'a:entregar-2') -> 'invoice' ->> 'result', 'confirmada',
  'entregarlo la confirma');
select is(pg_temp.estado('PG-A-2') || ' ' || pg_temp.cuenta('2140'), 'ENTREGADO paid 24000/24000 saldo 0 0',
  'y queda pagada');
select is(pg_temp.mover('PG-A-2', 'EN_CURSO', 'a:volver-2') -> 'invoice' ->> 'result', 'reabierta',
  'todo lo pagado era abono: al volver se reabre');
select is(pg_temp.estado('PG-A-2') || ' ' || pg_temp.cuenta('2140'), 'EN_CURSO draft 24000/24000 saldo 0 -24000',
  'y el dinero vuelve a ser un anticipo');
select is(pg_temp.mover('PG-A-2', 'ENTREGADO', 'a:deshacer-2', true) -> 'invoice' ->> 'result', 'repuesta',
  '«Deshacer» la repone');
select is(pg_temp.estado('PG-A-2') || ' ' || pg_temp.cuenta('2140'), 'ENTREGADO paid 24000/24000 saldo 0 0',
  'pagada como estaba');

-- 7. Cancelar con un abono: el borrador queda vivo y dice cuánto se debe.
select pg_temp.cobrar('PG-A-3', 5000, 'a:abono-3');
select is(pg_temp.mover('PG-A-3', 'CANCELADO', 'a:cancelar-3') -> 'invoice' ->> 'result', 'con_abono',
  'el registro dice que tiene un abono');
select is(pg_temp.estado('PG-A-3') || ' ' || pg_temp.cuenta('2140'), 'CANCELADO draft 5000/24000 saldo 19000 -5000',
  'el borrador no se anula');
-- Terminado con abono y cancelado: se va la venta y queda el anticipo.
select pg_temp.cobrar('PG-A-4', 8000, 'a:abono-4');
select pg_temp.mover('PG-A-4', 'FINALIZADO', 'a:terminar-4');
select is(pg_temp.mover('PG-A-4', 'CANCELADO', 'a:cancelar-4') -> 'invoice' ->> 'result', 'abono_reabierto',
  'cancelar uno terminado con abono reabre su factura');
select is(pg_temp.estado('PG-A-4') || ' ' || pg_temp.cuenta('2140'), 'CANCELADO draft 8000/24000 saldo 16000 -13000',
  'sin venta, y lo abonado se le debe');
select is(pg_temp.mover('PG-A-4', 'FINALIZADO', 'a:deshacer-4', true) -> 'invoice' ->> 'result', 'repuesta',
  '«Deshacer» repone la venta');
select is(pg_temp.estado('PG-A-4') || ' ' || pg_temp.cuenta('2140'), 'FINALIZADO confirmed 8000/24000 saldo 16000 -5000',
  'con su abono aplicado');

-- 8. Un cobro parcial después de terminar también vuelve como abono.
select pg_temp.mover('PG-A-5', 'FINALIZADO', 'a:terminar-5');
select pg_temp.cobrar('PG-A-5', 4000, 'a:parcial-5');
select is(pg_temp.mover('PG-A-5', 'EN_CURSO', 'a:volver-5') -> 'invoice' ->> 'result', 'reabierta',
  'con saldo pendiente se reabre');
select is(pg_temp.estado('PG-A-5') || ' ' || pg_temp.cuenta('2140'), 'EN_CURSO draft 4000/24000 saldo 20000 -9000',
  'y lo cobrado queda como abono');
select is((select count(*)::int from public.sales_payments
            where tenant_id = 'c4230000-0000-4000-8000-000000000001' and deleted_at is not null), 0,
  'ningún pago se borró');

-- Corregir el medio o el monto de un abono lo deja en anticipos.
select lives_ok($$ select public.correct_sales_payment(
    payment.id, payment.updated_at, 'a:corregir-5', payment.payment_method_id, 6000,
    payment.date, null, null, 'El abono era de seis mil')
  from public.sales_payments payment
  where payment.idempotency_key = 'a:parcial-5'
    and payment.tenant_id = 'c4230000-0000-4000-8000-000000000001' $$, 'un abono se corrige');
select is(pg_temp.estado('PG-A-5') || ' ' || pg_temp.cuenta('2140'), 'EN_CURSO draft 6000/24000 saldo 18000 -11000',
  'con su asiento en la misma cuenta');

-- 9. Lo que pasa en el mostrador con un abono dentro.
-- El pago con tarjeta lleva su IVA desde el día en que entró, y la venta lo
-- reconoce una sola vez.
select public.register_sales_payment_with_invoice_tax(
  (select id from factura where numero = 'PG-A-7'), (select id from efectivo), 'a:tarjeta-7',
  11900, now(), null, null, 'tax_included');
select is((select net_amount::bigint || ' ' || iva_amount::bigint from public.sales_payments
            where idempotency_key = 'a:tarjeta-7'
              and tenant_id = 'c4230000-0000-4000-8000-000000000001'), '10000 1900',
  'un abono con tarjeta guarda su neto y su IVA');
select is(pg_temp.cuenta('2150'), 0::bigint, 'sin venta, el libro todavía no tiene débito fiscal');
select pg_temp.mover('PG-A-7', 'FINALIZADO', 'a:terminar-7');
select is(pg_temp.cuenta('2150'), -3832::bigint, 'terminar lo registra por la venta completa');

-- Confirmada a mano con una fecha anterior al abono: el anticipo no se aplica
-- antes de haber entrado.
update public.sales_invoices set date = now() - interval '20 days'
 where id = (select id from factura where numero = 'PG-A-8');
select pg_temp.cobrar('PG-A-8', 3000, 'a:abono-8');
update public.sales_invoices set status = 'confirmed'
 where id = (select id from factura where numero = 'PG-A-8');
select is((select application.entry_date >= deposit.entry_date
             from public.sales_payments payment
             join public.journal_entries deposit on deposit.tenant_id = payment.tenant_id
              and deposit.source_module = 'sales_payments' and deposit.source_reference = payment.id::text
             join public.journal_entries application on application.tenant_id = payment.tenant_id
              and application.source_module = 'sales_payment_applications'
              and application.source_reference = payment.id::text
            where payment.idempotency_key = 'a:abono-8'
              and payment.tenant_id = 'c4230000-0000-4000-8000-000000000001'), true,
  'confirmarla en Ventas también aplica el abono, nunca antes de su fecha');
select is(pg_temp.estado('PG-A-8'), 'EN_CURSO confirmed 3000/24000 saldo 21000', 'y queda con su saldo');

-- Corregir un abono ya aplicado lo deja como un pago de la factura.
select lives_ok($$ select public.correct_sales_payment(
    payment.id, payment.updated_at, 'a:corregir-8', payment.payment_method_id, 4000,
    payment.date, null, null, 'Eran cuatro mil')
  from public.sales_payments payment
  where payment.idempotency_key = 'a:abono-8'
    and payment.tenant_id = 'c4230000-0000-4000-8000-000000000001' $$, 'un abono aplicado se corrige');
select is((select count(*)::int || ' ' || sum(line.credit_amount)::bigint
             from public.journal_entries entry
             join public.journal_lines line on line.entry_id = entry.id and line.account_code = '1130'
             join public.sales_payments payment on payment.id::text = entry.source_reference
            where payment.idempotency_key = 'a:abono-8'
              and entry.tenant_id = 'c4230000-0000-4000-8000-000000000001'), '1 4000',
  'con un solo asiento contra lo por cobrar');

-- Eliminar el pago lo saca entero, abonado o aplicado.
select pg_temp.cobrar('PG-A-9', 7000, 'a:abono-9');
select pg_temp.mover('PG-A-9', 'CANCELADO', 'a:cancelar-9');
delete from public.sales_payments where idempotency_key = 'a:abono-9'
  and tenant_id = 'c4230000-0000-4000-8000-000000000001';
select is(pg_temp.estado('PG-A-9'), 'CANCELADO draft 0/24000 saldo 24000',
  'devuelto el abono de un cancelado, su borrador queda en cero');
delete from public.sales_payments where idempotency_key = 'a:tarjeta-7'
  and tenant_id = 'c4230000-0000-4000-8000-000000000001';
select is(pg_temp.estado('PG-A-7'), 'FINALIZADO confirmed 0/24000 saldo 24000',
  'eliminar uno ya aplicado deja la factura por cobrar entera');
select is((select count(*)::int from public.journal_entries entry
            where entry.tenant_id = 'c4230000-0000-4000-8000-000000000001'
              and entry.source_module in ('sales_payments', 'sales_payment_applications')
              and not exists (select 1 from public.sales_payments payment
                               where payment.id::text = entry.source_reference)), 0,
  'ningún asiento queda sin su pago');

-- Un trabajo archivado con su abono no pierde el dinero de vista.
select lives_ok($$ select public.set_mechanic_job_archived(
    (select job_id from factura where numero = 'PG-A-3'), true, 'Duplicado', 'a:archivar-3') $$,
  'un trabajo con abono se puede archivar');
select is(pg_temp.estado('PG-A-3'), 'CANCELADO draft 5000/24000 saldo 19000', 'y el abono sigue en su borrador');

-- Apagarlos con un abono esperando no lo deja varado.
select pg_temp.cobrar('PG-A-10', 9000, 'a:abono-10');
select public.job_deposits_set_mode_v1('off');
select is(pg_temp.mover('PG-A-10', 'FINALIZADO', 'a:terminar-10') -> 'invoice' ->> 'result', 'confirmada',
  'con los abonos apagados, terminar confirma igual la factura');
select is(pg_temp.estado('PG-A-10'), 'FINALIZADO confirmed 9000/24000 saldo 15000', 'con el abono aplicado');
select public.job_deposits_set_mode_v1('on');

-- 10. El libro cuadra, y lo que se debe es lo abonado sin confirmar.
select is((select coalesce(sum(line.debit_amount), 0) = coalesce(sum(line.credit_amount), 0)
             from public.journal_entries entry
             join public.journal_lines line on line.entry_id = entry.id
            where entry.tenant_id = 'c4230000-0000-4000-8000-000000000001'), true, 'el libro cuadra');
select is(-pg_temp.cuenta('2140'), (select sum(pagado)::bigint from factura where status = 'draft'),
  'los anticipos son lo pagado en facturas sin confirmar');
select is(pg_temp.cuenta('1130'), (select sum(saldo)::bigint from factura where status in ('confirmed', 'paid')),
  'y lo por cobrar, el saldo de las confirmadas');

select * from finish();
rollback;
