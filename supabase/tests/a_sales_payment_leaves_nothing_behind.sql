-- Deshacer el pago de una venta no deja nada colgando (20261231205000).
--   * Uno corregido queda anulado, con quién y cuándo y su historia; uno sin correcciones se borra como siempre.
--   * El movimiento del banco que lo explicaba vuelve como pregunta, y se puede calzar y soltar de nuevo.
--   * Un depósito de tarjetas explica varios pagos: vuelve entero, con su comisión reversada.
--   * El abono de un trabajo sale de Anticipos, esté o no aplicado a la venta.
--   * Si un proceso vuelve atrás la venta y se lleva sus pagos, el banco también lo sabe. Una persona deshace primero el pago.
--   * El de un pedido web pagado, y el de una venta con plata devuelta, no se sueltan aquí: dicen dónde. Se apaga por taller.
--   * Eliminar un borrador con un pago anulado adentro lo deja anulado, con esa historia.
--   * Los libros cuadran en cada paso.
-- Por los comandos de siempre: vender, cobrar, corregir, conciliar. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ad0b0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Taller inventado', 'America/Santiago'), (pg_temp.k(2), 'Otro taller inventado', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'pago-de-venta-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[9, 8, 7]) n;
delete from public.user_profiles where user_id in (pg_temp.k(9), pg_temp.k(8), pg_temp.k(7));
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.k(9), pg_temp.k(1), 'admin', true), (pg_temp.k(8), pg_temp.k(2), 'admin', true), (pg_temp.k(7), pg_temp.k(1), 'mechanic', true);
select pg_temp.soy(9);
create temp table medio as
select (array_agg(id order by sort_order, id) filter (where code = 'transfer'))[1] as banco, (array_agg(account_id order by sort_order, id) filter (where code = 'transfer'))[1] as cuenta_banco,
       (array_agg(id order by sort_order, id) filter (where code = 'cash'))[1] as efectivo
  from public.payment_methods where tenant_id = pg_temp.k(1) and is_active;
grant select on medio to authenticated;

create function pg_temp.venta(p_n integer, p_total numeric) returns void language sql as $$
  insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, status, source, date, subtotal, net_amount, iva_amount, total, balance, tax_treatment, items)
  values (pg_temp.k(p_n), pg_temp.k(1), 'PV-FV-' || p_n, 'Cliente inventado', 'draft', 'manual_sale', now() - interval '10 days', p_total, p_total, 0, p_total, p_total, 'no_tax',
          jsonb_build_array(jsonb_build_object('line_id', p_n || '-linea', 'product_name', 'Servicio inventado', 'quantity', 1, 'unit_price', p_total, 'is_service', true)));
  update public.sales_invoices set status = 'confirmed' where id = pg_temp.k(p_n) $$;
create function pg_temp.cobra(p_n integer, p_payment integer, p_amount numeric, p_days integer default 5, p_method uuid default null) returns void language sql as $$
  insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, reference)
  select pg_temp.k(p_payment), pg_temp.k(1), pg_temp.k(p_n), coalesce(p_method, medio.banco), p_amount, now() - make_interval(days => p_days), 'Pago ' || p_payment from medio $$;
create function pg_temp.corrige(p_payment integer, p_amount numeric, p_key text) returns void language sql as $$
  select public.correct_sales_payment(payment.id, payment.updated_at, p_key, payment.payment_method_id, p_amount, payment.date, payment.reference, payment.notes, 'La cartola dice otro monto')
    from public.sales_payments payment where payment.id = pg_temp.k(p_payment) $$;
create function pg_temp.saldo(p_n integer) returns text language sql as $$
  select concat_ws(' ', status, paid_amount::integer, balance::integer) from public.sales_invoices where id = pg_temp.k(p_n) $$;
create function pg_temp.cuenta(p_code text) returns integer language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0)::integer from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.tenant_id = pg_temp.k(1) and l.account_code = p_code and e.status = 'posted' $$;
create function pg_temp.banco() returns integer language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0)::integer from public.journal_lines l join public.journal_entries e on e.id = l.entry_id, medio
   where l.tenant_id = pg_temp.k(1) and l.account_id = medio.cuenta_banco and e.status = 'posted' $$;
-- Por cobrar, anticipos y banco. Todo asiento cuadra, y ninguno queda sin su pago.
create function pg_temp.libros() returns text language sql as $$
  select concat_ws(' ', pg_temp.cuenta('1130'), pg_temp.cuenta('2140'), pg_temp.banco(),
    (select case when count(*) = 0 then 'cuadra' else 'NO CUADRA' end from (select entry_id from public.journal_lines where tenant_id = pg_temp.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) mal),
    (select case when count(*) > 0 then 'asientos sueltos' end from public.journal_entries entry where entry.tenant_id = pg_temp.k(1) and entry.source_module in ('sales_payments', 'sales_payment_applications')
        and not exists (select 1 from public.sales_payments payment where payment.id::text = entry.source_reference and payment.deleted_at is null))) $$;
create function pg_temp.dice(p_sql text) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  execute p_sql;
  return 'pasó';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return v_code || ' ' || coalesce(v_hint, '') || ' ' || v_message;
end $$;
-- Como lo pide la app: con su cuenta y sus permisos.
create function pg_temp.deshace(p_payment integer) returns text language plpgsql as $$
declare v_rows integer; v_code text; v_hint text; v_message text;
begin
  set local role authenticated;
  delete from public.sales_payments where id = pg_temp.k(p_payment) and tenant_id = pg_temp.k(1);
  get diagnostics v_rows = row_count;
  reset role;
  return 'bien ' || v_rows;
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return concat_ws(' ', v_code, nullif(v_hint, ''), v_message);
end $$;
create function pg_temp.ultimo(p_n integer) returns text language sql as $$
  select concat_ws(' ', fact ->> 'id' = any (array(select pg_temp.k(n)::text from generate_series(50, 79) n)), right(fact ->> 'id', 2), (fact ->> 'amount')::numeric::integer, fact ->> 'method' is not null, fact ->> 'bank', fact ->> 'together')
    from public.sales_payment_to_undo_v1(pg_temp.k(p_n)) fact $$;
savepoint limpio;

-- 1. Uno que no se corrigió se borra como siempre ---------------------------------------------------------------
select pg_temp.venta(31, 20000), pg_temp.cobra(31, 51, 8000, 5), pg_temp.cobra(31, 52, 12000, 3);
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'paid 20000 0 · 0 0 20000 cuadra', 'una venta pagada en dos veces');
select is(pg_temp.ultimo(31), 't 52 12000 t false 0', 'el que se va a deshacer es el último, sin calce en el banco');
select pg_temp.soy(8);
select is(public.sales_payment_to_undo_v1(pg_temp.k(31)), null, 'otro taller no lo ve');
select is(pg_temp.deshace(52), 'bien 0', 'ni lo deshace');
select pg_temp.soy(7);
select is(pg_temp.dice('select public.sales_payment_to_undo_v1(pg_temp.k(31))'), '42501  The active employee is not authorized to register payments', 'quien no cobra no lo pregunta');
select is(pg_temp.deshace(52), '42501 The active employee is not authorized to register payments', 'ni lo deshace');
select pg_temp.soy(9);
select is(pg_temp.deshace(52), 'bien 1', 'se deshace');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 8000 12000 · 12000 0 8000 cuadra', 'la venta vuelve a deber lo suyo');
select is((select count(*)::integer from public.sales_payments where id = pg_temp.k(52)), 0, 'y se borra');
select is(pg_temp.ultimo(31), 't 51 8000 t false 0', 'queda el otro');
select is(pg_temp.deshace(51) || ' ' || pg_temp.saldo(31), 'bien 1 confirmed 0 20000', 'y también se deshace');
select is(public.sales_payment_to_undo_v1(pg_temp.k(31)), null, 'sin pagos no hay nada que deshacer');
rollback to savepoint limpio;

-- 2. Un pago corregido ---------------------------------------------------------------------------------------------
select pg_temp.venta(31, 20000), pg_temp.cobra(31, 51, 20000);
select pg_temp.corrige(51, 18000, 'pv-corrige');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 18000 2000 · 2000 0 18000 cuadra', 'corregido, la venta debe la diferencia');
select is(pg_temp.dice(format('update public.sales_payments set deleted_at = now() where id = %L', pg_temp.k(51))), '23514  Payment identity and server-owned tax fields are immutable', 'anularlo a mano sigue sin poderse');
select is(pg_temp.deshace(51), 'bien 0', 'se deshace como cualquiera');
select is((select concat_ws(' ', count(*), bool_and(deleted_at is not null), bool_and(deleted_by = pg_temp.k(9)), sum(amount)::integer) from public.sales_payments where id = pg_temp.k(51)), '1 t t 18000', 'queda anulado, con quién y cuándo');
select is((select concat_ws(' ', count(*), min(before_snapshot ->> 'amount'), min(after_snapshot ->> 'amount'), min(reason)) from public.sales_payment_edit_events where payment_id = pg_temp.k(51)), '1 20000.00 18000.00 La cartola dice otro monto', 'y su historia intacta');
select is((select string_agg(concat_ws(' ', action, outcome), ', ') from public.inventory_accounting_operations where document_type = 'sales_payment' and document_id = pg_temp.k(51) and after_snapshot ->> 'deleted_at' is not null), 'update completed', 'el rastro lo cuenta');
select is((select concat_ws(' ', count(*), min(title), min(data ->> 'is_voided')) from public.erp_notifications where entity_type = 'sales_payment' and entity_id = pg_temp.k(51)), '1 Pago anulado true', 'y el aviso también');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 0 20000 · 20000 0 0 cuadra', 'la venta vuelve a deberse entera');
select is(pg_temp.deshace(51), 'bien 0', 'pedirlo de nuevo no hace nada');
select is((select concat_ws(' ', count(*), bool_and(deleted_by = pg_temp.k(9))) from public.sales_payments where id = pg_temp.k(51)), '1 t', 'y sigue ahí');
select is(public.sales_payment_to_undo_v1(pg_temp.k(31)), null, 'un pago anulado no se ofrece deshacer');
select pg_temp.cobra(31, 53, 20000, 2);
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'paid 20000 0 · 0 0 20000 cuadra', 'se cobra de nuevo, una sola vez');
select is(pg_temp.deshace(53), 'bien 1', 'ése no se corrigió: se borra');

-- 3. Eliminar un borrador con un pago anulado adentro ----------------------------------------------------------------
update public.sales_invoices set status = 'draft' where id = pg_temp.k(31);
set local role authenticated;
delete from public.sales_invoices where id = pg_temp.k(31);
reset role;
select is((select concat_ws(' ', invoice.status, invoice.voided_by = pg_temp.k(9), invoice.void_reason, count(payment.id), count(event.id)) from public.sales_invoices invoice left join public.sales_payments payment on payment.invoice_id = invoice.id
             left join public.sales_payment_edit_events event on event.payment_id = payment.id where invoice.id = pg_temp.k(31) group by invoice.id), 'cancelled t Borrador eliminado: tuvo un pago que se deshizo 1 1', 'eliminarlo lo deja anulado, con su historia');
select pg_temp.venta(32, 1000), pg_temp.cobra(32, 54, 1000);
select is(pg_temp.deshace(54), 'bien 1', 'otra, con un pago sin corregir');
update public.sales_invoices set status = 'draft' where id = pg_temp.k(32);
delete from public.sales_invoices where id = pg_temp.k(32);
select is((select count(*)::integer from public.sales_invoices where id = pg_temp.k(32)), 0, 'se borra como siempre');
select is(pg_temp.libros(), '0 0 0 cuadra', 'y los libros quedan en cero');
select pg_temp.venta(33, 20000), pg_temp.cobra(33, 57, 8000);
select is(pg_temp.dice(format('update public.sales_invoices set status = ''draft'' where id = %L', pg_temp.k(33))), '23514 sales_payment_still_posted Esta venta tiene un pago: primero se deshace.', 'una persona deshace primero el pago');
select is(pg_temp.saldo(33) || ' · ' || pg_temp.libros(), 'confirmed 8000 12000 · 12000 0 8000 cuadra', 'y no se movió nada');
select pg_temp.soy();
update public.sales_invoices set status = 'draft' where id = pg_temp.k(33);
select pg_temp.soy(9);
delete from public.sales_invoices where id = pg_temp.k(33);
select is((select concat_ws(' ', invoice.status, invoice.void_reason, (select count(*) from public.sales_payments payment where payment.invoice_id = invoice.id and payment.deleted_at is not null)) from public.sales_invoices invoice where invoice.id = pg_temp.k(33)),
  'cancelled Borrador eliminado: tuvo un pago que se deshizo 1', 'lo que anuló un proceso, sin correcciones, tampoco se va con el borrador');
rollback to savepoint limpio;

-- 4. Calzado con el banco ---------------------------------------------------------------------------------------------
-- Una transferencia pagó dos ventas, y al día siguiente hubo un depósito de tarjetas.
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values (pg_temp.k(41), pg_temp.k(1), '1140-PV', 'Por recibir de la máquina', 'asset', 'currentAsset', true), (pg_temp.k(42), pg_temp.k(1), '6601-PV', 'Comisión de la máquina', 'expense', 'financialExpense', true);
insert into public.payment_terminal_profiles (id, tenant_id, provider_code, provider_name, terminal_name, clearing_account_id, commission_expense_account_id, settlement_account_id, descriptor_patterns, is_active)
select pg_temp.k(43), pg_temp.k(1), 'transbank', 'Operador', 'Local', pg_temp.k(41), pg_temp.k(42), medio.cuenta_banco, array['operador inventado'], true from medio;
insert into public.payment_methods (id, tenant_id, code, name, account_id, is_active, settlement_provider, payment_instrument, usage_scope, terminal_profile_id) values
  (pg_temp.k(44), pg_temp.k(1), 'pv_debito', 'Débito inventado', pg_temp.k(41), true, 'transbank', 'debit', 'inbound', pg_temp.k(43));
create temp table cartola as
select public.save_bank_statement_import_v1('pago-de-venta:leer', repeat('c', 64), repeat('d', 64), (select cuenta_banco from medio), '{"source_type":"pdf_text","parser_name":"banco_chile_statement","filename_extension":"pdf"}',
  jsonb_build_array(
    jsonb_build_object('source_row_id', 'uno', 'ordinal', 1, 'booking_date', (now() - interval '5 days')::date, 'direction', 'credit', 'amount', 25000, 'description', 'Traspaso De: Cliente',
      'normalized_description', 'traspaso de: cliente', 'source_page', 1, 'source_line_start', 1, 'source_line_end', 1, 'fingerprint', repeat('1', 64)),
    jsonb_build_object('source_row_id', 'dos', 'ordinal', 2, 'booking_date', (now() - interval '4 days')::date, 'direction', 'credit', 'amount', 78000, 'description', 'Pago: Operador Inventado',
      'normalized_description', 'pago operador inventado', 'source_page', 1, 'source_line_start', 2, 'source_line_end', 2, 'fingerprint', repeat('2', 64)))) as recibo;
create function pg_temp.fila(p_id text) returns uuid language sql as $$ select (item ->> 'row_id')::uuid from cartola, jsonb_array_elements(recibo -> 'rows') item where item ->> 'source_row_id' = p_id $$;
create function pg_temp.calza(p_id text, p_key text, p_parts jsonb) returns text language sql as $$
  select pg_temp.dice(format('select public.apply_bank_reconciliation_actions_v3(%L, %s, %L, %L)', imported.id, imported.revision, p_key,
    (select jsonb_agg(case when otra = p_id then jsonb_build_object('row_id', pg_temp.fila(otra), 'action', 'associate_existing', 'allocations', (
        select jsonb_agg(jsonb_build_object('row_id', pg_temp.fila(otra), 'target_kind', 'sales_payment', 'target_id', pg_temp.k((part ->> 0)::integer), 'bank_amount', (part ->> 1)::integer, 'target_amount', (part ->> 2)::integer,
          'match_kind', case when otra = 'dos' then 'processor_estimate' else 'direct' end, 'confidence', case when otra = 'dos' then 'medium' else 'high' end,
          'provider', case when otra = 'dos' then 'transbank' else 'none' end, 'instrument', case when otra = 'dos' then 'debit' else 'unknown' end)) from jsonb_array_elements(p_parts) part))
      else jsonb_build_object('row_id', pg_temp.fila(otra), 'action', 'pending') end)
     from unnest(array['uno', 'dos']) otra
     where otra = p_id or not exists (select 1 from public.bank_reconciliation_row_decisions done where done.row_id = pg_temp.fila(otra) and done.disposition <> 'pending'))))
    from public.bank_statement_imports imported where imported.id = (select (recibo ->> 'import_id')::uuid from cartola) $$;
create function pg_temp.movimiento(p_id text) returns text language sql as $$
  select concat_ws(' ', decision.disposition, (select count(*) from public.bank_reconciliation_allocations seen where seen.row_id = decision.row_id)) from public.bank_reconciliation_row_decisions decision where decision.row_id = pg_temp.fila(p_id) $$;
create function pg_temp.a_nada() returns integer language sql as $$
  select count(*)::integer from public.bank_reconciliation_allocations seen where seen.tenant_id = pg_temp.k(1) and not public.bank_target_live_internal(seen.tenant_id, seen.target_kind, seen.target_id) $$;
savepoint con_banco;

select pg_temp.venta(31, 20000), pg_temp.venta(32, 5000);
select pg_temp.cobra(31, 51, 20000), pg_temp.cobra(32, 52, 5000);
select is(pg_temp.calza('uno', 'pago-de-venta:calza', '[[51, 20000, 20000], [52, 5000, 5000]]'), 'pasó', 'el movimiento explica los dos pagos');
select is(pg_temp.movimiento('uno'), 'reconciled 2', 'queda conciliado');
select is(pg_temp.ultimo(31), 't 51 20000 t true 1', 'antes de deshacerlo se sabe que está calzado, y con otro más');
select pg_temp.corrige(51, 19000, 'pv-corrige-calzado');
select is(pg_temp.deshace(51), 'bien 0', 'corregido y calzado, igual se deshace');
select is(pg_temp.movimiento('uno'), 'pending 0', 'y su movimiento vuelve como pregunta');
select is((select concat_ws(' ', count(*), min(reason), bool_and(created_by = pg_temp.k(9)), min(jsonb_array_length(allocations))) from public.bank_reconciliation_undos where tenant_id = pg_temp.k(1)), '1 Se deshizo el pago que lo explicaba t 2', 'con su porqué, quién y lo que explicaba');
select is(pg_temp.saldo(32) || ' · ' || pg_temp.saldo(31), 'paid 5000 0 · confirmed 0 20000', 'el pago de la otra venta sigue');
select pg_temp.cobra(31, 53, 20000, 4);
select is(pg_temp.calza('uno', 'pago-de-venta:calza-otra-vez', '[[53, 20000, 20000], [52, 5000, 5000]]'), 'pasó', 'el movimiento se calza con el pago nuevo');
select is(pg_temp.deshace(53) || ' ' || pg_temp.movimiento('uno'), 'bien 1 pending 0', 'y se suelta otra vez, también con uno que se borra');
select is(pg_temp.a_nada() || ' · ' || pg_temp.libros(), '0 · 20000 0 5000 cuadra', 'ningún movimiento queda explicado por algo que ya no existe, y los libros cuadran');
rollback to savepoint con_banco;

-- 5. Un depósito de tarjetas explica dos ventas, y trae su comisión -----------------------------------------------------
select pg_temp.venta(31, 50000), pg_temp.venta(32, 30000);
select pg_temp.cobra(31, 51, 50000, 6, pg_temp.k(44)), pg_temp.cobra(32, 52, 30000, 6, pg_temp.k(44));
select is(pg_temp.calza('dos', 'pago-de-venta:tarjetas', '[[51, 48750, 50000], [52, 29250, 30000]]'), 'pasó', 'el depósito los explica a los dos');
select is(concat_ws(' ', pg_temp.movimiento('dos'), pg_temp.banco(), pg_temp.cuenta('1140-PV'), pg_temp.cuenta('6601-PV')), 'reconciled 2 78000 2000 0', 'entró al banco, y la comisión queda por anotar a fin de mes');
select is(pg_temp.ultimo(31), 't 51 50000 t true 1', 'se sabe que otro pago queda sin calzar con él');
select is(pg_temp.deshace(51) || ' ' || pg_temp.movimiento('dos'), 'bien 1 pending 0', 'al deshacer uno, el depósito vuelve entero como pregunta');
select is(concat_ws(' ', pg_temp.banco(), pg_temp.cuenta('1140-PV'), pg_temp.cuenta('6601-PV'), pg_temp.libros()), '0 30000 0 50000 0 0 cuadra', 'fuera del banco, y el otro pago sigue por recibir');
select is((select concat_ws(' ', count(*), count(reversed_at)) from public.payment_terminal_settlements where tenant_id = pg_temp.k(1)), '1 1', 'la liquidación queda reversada');
select is(pg_temp.a_nada(), 0, 'y nada queda explicado por lo que no existe');
rollback to savepoint con_banco;

-- 6. La venta vuelve atrás sola y se lleva sus pagos ----------------------------------------------------------------
select pg_temp.venta(31, 25000), pg_temp.cobra(31, 51, 25000);
select is(pg_temp.calza('uno', 'pago-de-venta:sola', '[[51, 25000, 25000]]'), 'pasó', 'un pago calzado');
select pg_temp.soy();
update public.sales_invoices set status = 'sent' where id = pg_temp.k(31);
select is((select deleted_at is not null from public.sales_payments where id = pg_temp.k(51)), true, 'el pago queda anulado con ella');
select is(pg_temp.movimiento('uno') || ' ' || pg_temp.a_nada(), 'pending 0 0', 'y su movimiento vuelve como pregunta');
select is((select created_by from public.bank_reconciliation_undos where tenant_id = pg_temp.k(1)), pg_temp.k(9), 'a nombre de quien lo había calzado');
delete from public.sales_payments where id = pg_temp.k(51);
select is((select count(*)::integer from public.sales_payments where id = pg_temp.k(51)), 0, 'uno anulado sin historia se puede borrar');
select pg_temp.soy(9);
rollback to savepoint con_banco;

-- 7. El abono de un trabajo ----------------------------------------------------------------------------------------------
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(11), pg_temp.k(1), 'Cliente que abona', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.k(12), pg_temp.k(1), pg_temp.k(11), 'Marca', 'Modelo');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, status, status_id, priority, client_request, created_by, arrival_date)
select pg_temp.k(13), pg_temp.k(1), 'PV-1', pg_temp.k(11), pg_temp.k(12), 'service', 'service', 'bike', 'EN_CURSO', status.id, 'NORMAL', 'Un trabajo', pg_temp.k(9), now() - interval '5 days'
  from public.job_statuses status where status.tenant_id = pg_temp.k(1) and upper(status.code) = 'EN_CURSO';
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id) values (pg_temp.k(1), pg_temp.k(13), pg_temp.k(12));
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key) values (pg_temp.k(1), pg_temp.k(13), 'Mano de obra', 'service', 1, 40000, 40000, 'none');
select public.create_billable_invoice_from_mechanic_job(pg_temp.k(13));
create function pg_temp.factura() returns uuid language sql as $$ select invoice_id from public.mechanic_jobs where id = pg_temp.k(13) $$;
create function pg_temp.trabajo() returns text language sql as $$
  select concat_ws(' ', invoice.status, invoice.paid_amount::integer, invoice.balance::integer) from public.sales_invoices invoice where invoice.id = pg_temp.factura() $$;
insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, date) select pg_temp.k(55), pg_temp.k(1), pg_temp.factura(), medio.banco, 25000, now() - interval '5 days' from medio;
select is(pg_temp.trabajo() || ' · ' || pg_temp.libros(), 'draft 25000 15000 · 0 -25000 25000 cuadra', 'el abono se le debe al cliente');
select pg_temp.corrige(55, 24000, 'pv-corrige-abono');
savepoint con_abono;
select is(pg_temp.deshace(55) || ' ' || pg_temp.trabajo() || ' · ' || pg_temp.libros(), 'bien 0 draft 0 40000 · 0 0 0 cuadra', 'corregido, se deshace y sale de Anticipos');
rollback to savepoint con_abono;
update public.sales_invoices set status = 'confirmed' where id = pg_temp.factura();
select is(pg_temp.trabajo() || ' · ' || pg_temp.libros(), 'confirmed 24000 16000 · 16000 0 24000 cuadra', 'terminado el trabajo, el abono paga la venta');
select is(pg_temp.deshace(55) || ' ' || pg_temp.trabajo() || ' · ' || pg_temp.libros(), 'bien 0 confirmed 0 40000 · 40000 0 0 cuadra', 'ya aplicado, se deshace con sus dos asientos');
insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, date) select pg_temp.k(56), pg_temp.k(1), pg_temp.factura(), medio.banco, 40000, now() - interval '2 days' from medio;
set local session_replication_role = replica;
update public.sales_payments set created_at = now() - interval '2 days' where id = pg_temp.k(56);
set local session_replication_role = origin;
select is((public.agent_today_paid_internal(pg_temp.k(1), jsonb_build_array(jsonb_build_object('kind', 'job_pickup', 'data', jsonb_build_object('job', jsonb_build_object('id', pg_temp.k(13), 'total', 40000, 'balance', 0))))) ->> pg_temp.k(13)::text)::timestamptz,
  (select created_at from public.sales_payments where id = pg_temp.k(56)), '«Hoy» dice cuándo se pagó por el pago que sigue en pie');
select is(pg_temp.deshace(56), 'bien 1', 'y ése también se deshace');
update public.sales_invoices set status = 'draft' where id = pg_temp.factura();
select matches(pg_temp.dice(format('delete from public.sales_invoices where id = %L', pg_temp.factura())), '^23503 .*mechanic_jobs_invoice_id_fkey', 'la factura de un trabajo no se elimina aparte, ni se anula sola');
rollback to savepoint limpio;

-- 8. El de un pedido web -------------------------------------------------------------------------------------------------
select pg_temp.venta(31, 20000), pg_temp.venta(32, 5000);
insert into public.payment_methods (id, tenant_id, code, name, account_id, is_active, usage_scope) select pg_temp.k(45), pg_temp.k(1), 'mercadopago', 'La pasarela', account_id, true, 'inbound' from public.payment_methods where id = (select banco from medio)
on conflict (tenant_id, code) do nothing;
create temp table pasarela as select id from public.payment_methods where tenant_id = pg_temp.k(1) and code = 'mercadopago';
grant select on pasarela to authenticated;
select pg_temp.cobra(31, 51, 20000, 5, (select id from pasarela)), pg_temp.cobra(32, 52, 5000);
set local session_replication_role = replica;
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, status, payment_method, payment_status, total, sales_invoice_id, manual_payment_id) values
  (pg_temp.k(61), pg_temp.k(1), 'PV-WEB-1', 'a@example.invalid', 'Cliente web', 'confirmed', 'mercadopago', 'paid', 20000, pg_temp.k(31), null),
  (pg_temp.k(62), pg_temp.k(1), 'PV-WEB-2', 'b@example.invalid', 'Cliente web', 'confirmed', 'transfer', 'paid', 5000, pg_temp.k(32), pg_temp.k(52));
set local session_replication_role = origin;
savepoint con_web;
select is(pg_temp.deshace(51), '23514 sales_payment_of_online_order Este pago es del pedido web PV-WEB-1: se corrige en el pedido.', 'cobrado por la tienda, se corrige en el pedido');
select is(pg_temp.deshace(52), '23514 sales_payment_of_online_order Este pago es del pedido web PV-WEB-2: se corrige en el pedido.', 'su transferencia confirmada, también');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.saldo(32) || ' · ' || pg_temp.libros(), 'paid 20000 0 · paid 5000 0 · 0 0 25000 cuadra', 'y no se movió nada');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'sales_payment_undo_guard', 'off') on conflict (tenant_id, key) do update set value = 'off';
select is(pg_temp.deshace(51), 'bien 1', 'apagada, se deshace como antes');
select is(pg_temp.deshace(52), '23514 sales_payment_of_online_order Este pago es del pedido web PV-WEB-2: se corrige en el pedido.', 'el que el pedido señala no: la base no lo borraría');
rollback to savepoint con_web;
set local session_replication_role = replica;
update public.online_orders set is_test = true where id = pg_temp.k(61);
set local session_replication_role = origin;
select is(pg_temp.deshace(51), 'bien 1', 'el de un pedido de prueba no la necesita');
rollback to savepoint con_web;
-- La misma venta, pagada en el mesón y no por la tienda.
set local session_replication_role = replica;
update public.online_orders set payment_method = 'cash_on_delivery', payment_status = 'pending' where id = pg_temp.k(61);
set local session_replication_role = origin;
select is(pg_temp.deshace(51), 'bien 1', 'un pedido que no se pagó en la web se deshace como cualquiera');
rollback to savepoint limpio;

-- 9. Con plata devuelta -----------------------------------------------------------------------------------------------------
select pg_temp.venta(31, 20000), pg_temp.cobra(31, 51, 12000, 5), pg_temp.cobra(31, 52, 8000, 3);
set local session_replication_role = replica;
insert into public.sales_customer_refunds (id, tenant_id, sales_invoice_id, sales_credit_note_id, refund_number, refunded_at, payment_method_id, amount, reference, reason, idempotency_key, operation_id, journal_entry_id, status)
select pg_temp.k(63), pg_temp.k(1), pg_temp.k(31), pg_temp.k(64), 'PV-RC-1', now(), medio.banco, 9000, 'x', 'x', 'pv-devuelve', pg_temp.k(65), pg_temp.k(66), 'posted' from medio;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, status, date, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, prepayment_model, items) values
  (pg_temp.k(71), pg_temp.k(1), 'PV-FC-1', 'Proveedor inventado', 'paid', now(), 6000, 6000, 0, 0, 6000, 0, 'no_tax', true, '[]');
insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.k(72), pg_temp.k(1), pg_temp.k(71), medio.banco, 6000, now(), 'x' from medio;
insert into public.purchase_supplier_refunds (id, tenant_id, purchase_invoice_id, purchase_credit_note_id, refund_number, refunded_at, payment_method_id, amount, reference, reason, idempotency_key, operation_id, journal_entry_id, status)
select pg_temp.k(73), pg_temp.k(1), pg_temp.k(71), pg_temp.k(74), 'PV-RP-1', now(), medio.banco, 2000, 'x', 'x', 'pv-devuelve', pg_temp.k(75), pg_temp.k(76), 'posted' from medio;
set local session_replication_role = origin;
savepoint devuelto;
select is(pg_temp.deshace(51), '23514 sales_payment_already_refunded De esta venta ya se devolvieron $9.000: primero se anula esa devolución.', 'no se deshace lo que ya se devolvió');
select is(pg_temp.deshace(52), 'bien 1', 'el que no hace falta para esa devolución, sí');
select matches(pg_temp.deshace(51), '^23514 sales_payment_already_refunded ', 'y deshecho ése, el otro ya no');
rollback to savepoint devuelto;
set local session_replication_role = replica;
update public.sales_customer_refunds set status = 'voided' where id = pg_temp.k(63);
set local session_replication_role = origin;
select is(pg_temp.deshace(51), 'bien 1', 'anulada la devolución, también');
select is(pg_temp.dice(format('delete from public.purchase_payments where id = %L', pg_temp.k(72))), '23514 purchase_payment_already_refunded De esta compra el proveedor ya devolvió $2.000: primero se anula esa devolución.', 'y en una compra es igual');
rollback to savepoint limpio;

-- 10. Lo que debe una venta con nota de crédito ----------------------------------------------------------------------------
select pg_temp.venta(31, 20000), pg_temp.cobra(31, 51, 20000);
set local session_replication_role = replica;
insert into public.sales_credit_notes select (jsonb_populate_record(null::public.sales_credit_notes, jsonb_build_object('id', pg_temp.k(64), 'tenant_id', pg_temp.k(1), 'sales_invoice_id', pg_temp.k(31), 'credit_note_number', 'PV-NC-1',
  'status', 'posted', 'official_dte_status', 'internal', 'issue_date', now(), 'reason_code', 'other', 'reason', 'x', 'net_amount', 5000, 'tax_amount', 0, 'cost_amount', 0, 'total_amount', 5000, 'idempotency_key', 'pv-nota',
  'operation_id', pg_temp.k(65), 'journal_entry_id', pg_temp.k(66), 'created_at', now()))).*;
set local session_replication_role = origin;
select public.recalculate_sales_invoice_settlement(pg_temp.k(31));
select is((select concat_ws(' ', status, paid_amount::integer, credited_amount::integer, balance::integer, customer_credit_balance::integer) from public.sales_invoices where id = pg_temp.k(31)), 'paid 20000 5000 0 5000', 'pagada, y con 5.000 a favor del cliente');
select is(pg_temp.deshace(51), 'bien 1', 'se deshace su pago');
select is((select concat_ws(' ', status, paid_amount::integer, credited_amount::integer, balance::integer, customer_credit_balance::integer) from public.sales_invoices where id = pg_temp.k(31)), 'confirmed 0 5000 15000 0', 'y debe lo que no se le acreditó');
rollback to savepoint limpio;

-- Dos a la vez: cada uno mira las devoluciones con el banco y el documento tomados, no antes.
select is((select string_agg(name, ', ') from unnest(array['public.sales_payment_undone()', 'public.purchase_payment_undone()']) name
             where pg_get_functiondef(name::regprocedure) !~ 'bank_lock_internal.*for update;.*_refunds refund'), null, 'dos pagos deshechos a la vez no pasan los dos por la misma devolución');

-- 11. Quién puede llamar qué --------------------------------------------------------------------------------------------------
select is((select string_agg(name, ', ') from unnest(array['public.sales_payment_undone()', 'public.sale_keeps_its_history()', 'public.bank_release_payment_internal(uuid,text,uuid)', 'public.sales_payment_undo_guard_on_internal(uuid)', 'public.purchase_payment_undone()']) name
             where has_function_privilege('anon', name, 'execute') or has_function_privilege('authenticated', name, 'execute')), null, 'lo de adentro no se llama desde afuera');
select is(has_function_privilege('authenticated', 'public.sales_payment_to_undo_v1(uuid)', 'execute') || ' ' || has_function_privilege('anon', 'public.sales_payment_to_undo_v1(uuid)', 'execute'), 'true false', 'preguntar qué se deshace, sólo con cuenta');

select * from finish();
rollback;
