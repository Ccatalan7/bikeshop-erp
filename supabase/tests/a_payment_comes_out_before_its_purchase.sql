-- El pago de una compra sale antes que ella, y uno que se corrigió también se puede deshacer (20261231204000).
--   * Con un pago adentro la compra no pasa a borrador, a enviada ni anulada: lo dice en una línea, con el monto.
--   * Deshacer los pagos, sacar la mercadería y volver atrás es una sola operación: todo o nada, y sólo lo que la persona vio.
--   * Un pago corregido que se deshace queda anulado, con quién y cuándo y su historia; uno sin correcciones se borra.
--   * Uno antiguo que se anotó dos veces, con el doble ya reversado, también se deshace.
--   * El movimiento del banco que lo explicaba vuelve como pregunta, y se puede calzar y soltar de nuevo.
--   * Lo transferido antes vuelve a quedar a favor y se descuenta solo al confirmar la compra otra vez.
--   * Eliminar un borrador que tuvo un pago anulado lo deja anulado, con esa historia.
--   * Los libros cuadran en cada paso. Se apaga por taller.
-- Por los comandos de siempre: comprar, recibir, pagar, corregir, conciliar, transferir. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ac1e0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Taller inventado', 'America/Santiago'), (pg_temp.k(2), 'Otro taller inventado', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'pago-adentro-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[9, 8]) n;
delete from public.user_profiles where user_id in (pg_temp.k(9), pg_temp.k(8));
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.k(9), pg_temp.k(1), 'admin', true), (pg_temp.k(8), pg_temp.k(2), 'admin', true);
select pg_temp.soy(9);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.k(10), pg_temp.k(1), 'Proveedor inventado'), (pg_temp.k(11), pg_temp.k(1), 'Proveedor que cobra antes');
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.k(1), 'enforce', now(), pg_temp.k(9))
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.purchase_credit_note_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.k(1), 'enforce', now(), pg_temp.k(9))
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity)
select pg_temp.k(20 + i), pg_temp.k(1), 'Pieza inventada ' || i, 'PA-' || i, 5000, 2000, 'product', 'inventory', false, true, false, true, 0, 0 from generate_series(1, 2) i;
create temp table medio as
select (array_agg(id order by sort_order, id) filter (where code = 'transfer'))[1] as banco, (array_agg(account_id order by sort_order, id) filter (where code = 'transfer'))[1] as cuenta_banco,
       (array_agg(id order by sort_order, id) filter (where code = 'cash'))[1] as efectivo, (array_agg(account_id order by sort_order, id) filter (where code = 'cash'))[1] as cuenta_efectivo
  from public.payment_methods where tenant_id = pg_temp.k(1) and is_active;
grant select on medio to authenticated;

create function pg_temp.compra(p_n integer, p_quantity integer, p_cost numeric, p_supplier integer default 10) returns void language sql as $$
  insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, supplier_name, status, date, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, prepayment_model, items)
  select pg_temp.k(p_n), pg_temp.k(1), pg_temp.k(p_supplier), 'PA-FC-' || p_n, 'Proveedor inventado', 'draft', now() - interval '10 days', p_quantity * p_cost, p_quantity * p_cost, 0, 0, p_quantity * p_cost, p_quantity * p_cost, 'no_tax', true,
         jsonb_build_array(jsonb_build_object('line_id', p_n || '-linea', 'product_id', pg_temp.k(21), 'product_name', 'Pieza', 'product_sku', 'PA', 'quantity', p_quantity, 'unit_cost', p_cost, 'discount', 0,
                                              'purchase_treatment', 'inventory', 'is_service', false));
  update public.purchase_invoices set status = 'confirmed', confirmed_date = now() - interval '10 days' where id = pg_temp.k(p_n) $$;
create function pg_temp.paga(p_n integer, p_payment integer, p_amount numeric, p_days integer default 5, p_cash boolean default false) returns void language sql as $$
  insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, reference)
  select pg_temp.k(p_payment), pg_temp.k(1), pg_temp.k(p_n), case when p_cash then medio.efectivo else medio.banco end, p_amount, now() - make_interval(days => p_days), 'Pago ' || p_payment from medio $$;
create function pg_temp.recibe(p_n integer, p_quantity integer, p_key text) returns uuid language sql as $$
  select (public.create_purchase_goods_receipt(pg_temp.k(p_n), jsonb_build_array(jsonb_build_object('line_index', 0, 'accepted_quantity', p_quantity)), now() - interval '9 days', null, null, null, p_key) ->> 'receipt_id')::uuid $$;
create function pg_temp.corrige(p_payment integer, p_amount numeric, p_key text) returns void language sql as $$
  select public.correct_purchase_payment(payment.id, payment.updated_at, p_key, payment.payment_method_id, p_amount, payment.date, payment.reference, payment.notes, 'La cartola dice otro monto')
    from public.purchase_payments payment where payment.id = pg_temp.k(p_payment) $$;
create function pg_temp.pasa(p_n integer, p_status text) returns void language sql as $$
  update public.purchase_invoices set status = p_status where id = pg_temp.k(p_n) $$;
create function pg_temp.saldo(p_n integer) returns text language sql as $$
  select concat_ws(' ', status, paid_amount::integer, balance::integer) from public.purchase_invoices where id = pg_temp.k(p_n) $$;
create function pg_temp.cuenta(p_code text) returns integer language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0)::integer from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.tenant_id = pg_temp.k(1) and l.account_code = p_code and e.status = 'posted' $$;
create function pg_temp.banco() returns integer language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0)::integer from public.journal_lines l join public.journal_entries e on e.id = l.entry_id, medio
   where l.tenant_id = pg_temp.k(1) and l.account_id = medio.cuenta_banco and e.status = 'posted' $$;
-- Bodega, deuda con proveedores y banco. Todo asiento cuadra.
create function pg_temp.libros() returns text language sql as $$
  select concat_ws(' ', pg_temp.cuenta('1105'), pg_temp.cuenta('2101'), pg_temp.banco(),
    (select case when count(*) = 0 then 'cuadra' else 'NO CUADRA' end from (select entry_id from public.journal_lines where tenant_id = pg_temp.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) mal)) $$;
create function pg_temp.dice(p_sql text) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  execute p_sql;
  return 'pasó';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return v_code || ' ' || coalesce(v_hint, '') || ' ' || v_message;
end $$;
create function pg_temp.vuelve(p_n integer, p_to text, p_receipts uuid[], p_payments integer[] default null) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  return (public.purchase_step_back_v1(pg_temp.k(p_n), p_to, p_receipts, (select array_agg(pg_temp.k(one)) from unnest(p_payments) one)))::text;
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return v_code || ' ' || coalesce(v_hint, '') || ' ' || v_message;
end $$;
-- Como lo pide la app: con su cuenta y sus permisos.
create function pg_temp.deshace(p_payment integer) returns text language plpgsql as $$
declare v_rows integer; v_code text; v_message text;
begin
  set local role authenticated;
  delete from public.purchase_payments where id = pg_temp.k(p_payment) and tenant_id = pg_temp.k(1);
  get diagnostics v_rows = row_count;
  reset role;
  return 'bien ' || v_rows;
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_message = message_text;
  return v_code || ' ' || v_message;
end $$;
savepoint limpio;

-- 1. Con un pago adentro no vuelve atrás -----------------------------------------------------------------
select pg_temp.compra(31, 10, 2000), pg_temp.paga(31, 51, 8000);
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 8000 12000 · 20000 -12000 -8000 cuadra', 'una compra pagada en parte');
select is(pg_temp.dice(format('select pg_temp.pasa(31, %L)', estado)), '23514 purchase_payment_still_posted Esta compra tiene un pago por $8.000: primero se deshace.', 'no pasa a ' || estado)
  from unnest(array['draft', 'sent', 'cancelled']) estado;
select pg_temp.paga(31, 52, 2000, 3, true);
select is(pg_temp.dice('select pg_temp.pasa(31, ''draft'')'), '23514 purchase_payment_still_posted Esta compra tiene 2 pagos por $10.000: primero se deshacen.', 'con dos dice cuántos y cuánto');

-- 2. La ventana los muestra, y salen en la misma operación -----------------------------------------------
select is((select string_agg(concat_ws(' ', item ->> 'id' = pg_temp.k(case n when 1 then 52 else 51 end)::text, (item ->> 'amount')::numeric::integer, item ->> 'bank', item ->> 'advance', item ->> 'method' is not null), ', ' order by n)
             from jsonb_array_elements(public.purchase_goods_inside_v1(pg_temp.k(31)) -> 'payments') with ordinality x(item, n)), 't 2000 false false t, t 8000 false false t', 'qué pagos hay, el último primero');
select is(pg_temp.vuelve(31, 'draft', '{}'), '23514 purchase_payment_still_posted Esta compra tiene 2 pagos por $10.000: primero se deshacen.', 'una app anterior no los deshace sin decirlo');
select is(pg_temp.vuelve(31, 'draft', '{}', array[51]), 'P0001 purchase_goods_changed Cambió lo que se ha pagado de esta compra.', 'sólo se deshace lo que la persona vio');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 10000 10000 · 20000 -10000 -8000 cuadra', 'y si no calza no se mueve nada');
select pg_temp.soy(8);
select is(pg_temp.vuelve(31, 'draft', '{}', array[51, 52]), 'P0002  Esta compra ya no está.', 'otro taller no la ve');
select pg_temp.soy(9);
select is(pg_temp.vuelve(31, 'draft', '{}', array[51, 52])::jsonb, '{"status": "draft", "receipts": 0, "units": 0, "below_zero": 0, "payments": 2, "amount": 10000, "replayed": false}'::jsonb, 'se deshacen los dos y vuelve a borrador');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'draft 0 20000 · 0 0 0 cuadra', 'sin deuda ni plata colgando');
select is((select count(*)::integer from public.purchase_payments where invoice_id = pg_temp.k(31)), 0, 'los que no se corrigieron se borran como siempre');
select is(pg_temp.vuelve(31, 'draft', '{}', array[51, 52])::jsonb ->> 'replayed', 'true', 'pedirlo dos veces no hace nada más');
rollback to savepoint limpio;

-- 3. Con la mercadería adentro, todo o nada ------------------------------------------------------------------
select pg_temp.compra(31, 10, 2000), pg_temp.paga(31, 51, 8000);
create temp table recibido as select pg_temp.recibe(31, 10, 'pa-una') as id;
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 8000 12000 · 20000 -12000 -8000 cuadra', 'recibida y pagada en parte');
savepoint recibida;
-- El asiento de su pago ya no está: deshacerlo se niega, y es lo último que se intenta.
delete from public.journal_entries where tenant_id = pg_temp.k(1) and source_module = 'purchase_payments' and source_reference = pg_temp.k(51)::text;
select matches(pg_temp.vuelve(31, 'draft', array[(select id from recibido)], array[51]), '^23514 .*no recognized settlement journal', 'si un pago no se puede deshacer, no se deshace nada');
select is((select concat_ws(' ', receipt.status, product.inventory_qty) from public.purchase_receipts receipt, public.products product where receipt.id = (select id from recibido) and product.id = pg_temp.k(21)), 'posted 10', 'ni la mercadería');
rollback to savepoint recibida;
select is(pg_temp.vuelve(31, 'sent', array[(select id from recibido)], array[51])::jsonb, '{"status": "sent", "receipts": 1, "units": 10, "below_zero": 0, "payments": 1, "amount": 8000, "replayed": false}'::jsonb, 'sale la mercadería y se deshace el pago');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros() || ' · ' || (select inventory_qty from public.products where id = pg_temp.k(21)), 'sent 0 20000 · 0 0 0 cuadra · 0', 'no queda nada adentro');
rollback to savepoint limpio;

-- 4. Un pago corregido ---------------------------------------------------------------------------------------
select pg_temp.compra(31, 10, 2000), pg_temp.paga(31, 51, 20000);
select pg_temp.corrige(51, 18000, 'pa-corrige');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 18000 2000 · 20000 -2000 -18000 cuadra', 'corregido, la compra debe la diferencia');
select is(pg_temp.dice(format('update public.purchase_payments set deleted_at = now() where id = %L', pg_temp.k(51))), '23514  Purchase payment identity is immutable', 'anularlo a mano sigue sin poderse');
select is(pg_temp.deshace(51), 'bien 0', 'se deshace como cualquiera');
select is((select concat_ws(' ', count(*), bool_and(deleted_at is not null), bool_and(deleted_by = pg_temp.k(9)), sum(amount)::integer) from public.purchase_payments where id = pg_temp.k(51)), '1 t t 18000', 'queda anulado, con quién y cuándo');
select is((select concat_ws(' ', count(*), min(before_snapshot ->> 'amount'), min(after_snapshot ->> 'amount'), min(reason)) from public.purchase_payment_edit_events where payment_id = pg_temp.k(51)), '1 20000.00 18000.00 La cartola dice otro monto', 'y su historia intacta');
select is((select string_agg(concat_ws(' ', action, outcome, after_snapshot ->> 'deleted_at' is not null), ', ' order by started_at, action) from public.inventory_accounting_operations where document_type = 'purchase_payment' and document_id = pg_temp.k(51)
           and after_snapshot ->> 'deleted_at' is not null), 'update completed t', 'el rastro lo cuenta');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 0 20000 · 20000 -20000 0 cuadra', 'la compra vuelve a deberse entera');
select is(pg_temp.deshace(51), 'bien 0', 'pedirlo de nuevo no hace nada');
select is(jsonb_array_length(public.purchase_goods_inside_v1(pg_temp.k(31)) -> 'payments'), 0, 'un pago anulado no está adentro');
select pg_temp.paga(31, 53, 20000, 2);
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'paid 20000 0 · 20000 0 -20000 cuadra', 'se paga de nuevo, una sola vez');
select is(pg_temp.vuelve(31, 'draft', '{}', array[53]), '23514 purchase_step_back_status Esta compra está pagada: primero se deshace su pago.', 'pagada entera, primero su pago');
select is(pg_temp.deshace(53), 'bien 1', 'ése no se corrigió: se borra');

-- 5. Eliminar un borrador que tuvo un pago anulado ---------------------------------------------------------------
select is(pg_temp.vuelve(31, 'draft', '{}', '{}')::jsonb ->> 'status', 'draft', 'sin pagos vigentes vuelve a borrador');
set local role authenticated;
delete from public.purchase_invoices where id = pg_temp.k(31);
reset role;
select is((select concat_ws(' ', invoice.status, count(payment.id), count(event.id)) from public.purchase_invoices invoice left join public.purchase_payments payment on payment.invoice_id = invoice.id
             left join public.purchase_payment_edit_events event on event.payment_id = payment.id where invoice.id = pg_temp.k(31) group by invoice.status), 'cancelled 1 1', 'eliminarlo lo deja anulado, con su historia');
select pg_temp.compra(32, 1, 1000);
select pg_temp.pasa(32, 'draft');
delete from public.purchase_invoices where id = pg_temp.k(32);
select is((select count(*)::integer from public.purchase_invoices where id = pg_temp.k(32)), 0, 'uno sin esa historia se borra como siempre');
select is(pg_temp.libros(), '0 0 0 cuadra', 'y los libros quedan en cero');
rollback to savepoint limpio;

-- 5b. Un pago antiguo, con su asiento a nombre de la compra. Se anotó dos veces y el doble ya se reversó ------------------
select pg_temp.compra(31, 10, 2000), pg_temp.paga(31, 51, 20000);
set local session_replication_role = replica;
update public.journal_entries set source_reference = 'PA-FC-31', source_document_id = null, source_document_type = null where source_module = 'purchase_payments' and source_reference = pg_temp.k(51)::text;
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, source_reference, status, total_debit, total_credit, reversal_of_id)
select pg_temp.k(60 + n), pg_temp.k(1), 'PA-DOBLE-' || n, current_date - 5, 'El mismo pago', 'payment', 'purchase_payments', 'PA-FC-31', 'posted', 20000, 20000, case when n = 2 then pg_temp.k(61) end from generate_series(1, 2) n;
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, debit_amount, credit_amount)
select l.tenant_id, pg_temp.k(60 + n), l.account_id, l.account_code, l.account_name, case n when 1 then l.debit_amount else l.credit_amount end, case n when 1 then l.credit_amount else l.debit_amount end
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id cross join generate_series(1, 2) n where e.source_module = 'purchase_payments' and e.source_reference = 'PA-FC-31' and e.id not in (pg_temp.k(61), pg_temp.k(62));
set local session_replication_role = origin;
select is(pg_temp.libros() || ' ' || (select count(*) from public.journal_entries where source_module = 'purchase_payments' and tenant_id = pg_temp.k(1)), '20000 0 -20000 cuadra 3', 'tres asientos, uno vigente');
select is(pg_temp.deshace(51), 'bien 1', 'se deshace');
select is(pg_temp.saldo(31) || ' · ' || pg_temp.libros(), 'confirmed 0 20000 · 20000 -20000 0 cuadra', 'con el asiento vigente, y sin tocar los otros dos');
rollback to savepoint limpio;

-- 6. Calzado con el banco ---------------------------------------------------------------------------------------------
-- Una transferencia pagó dos compras.
select pg_temp.compra(31, 10, 2000), pg_temp.compra(32, 5, 1000);
select pg_temp.paga(31, 51, 20000), pg_temp.paga(32, 52, 5000);
create temp table cartola as
select public.save_bank_statement_import_v1('pago-adentro:leer', repeat('c', 64), repeat('d', 64), (select cuenta_banco from medio), '{"source_type":"pdf_text","parser_name":"banco_chile_statement","filename_extension":"pdf"}',
  jsonb_build_array(jsonb_build_object('source_row_id', 'uno', 'ordinal', 1, 'booking_date', (now() - interval '5 days')::date, 'direction', 'debit', 'amount', 25000, 'description', 'Traspaso A: Proveedor',
    'normalized_description', 'traspaso a: proveedor', 'source_page', 1, 'source_line_start', 1, 'source_line_end', 1, 'fingerprint', repeat('1', 64)))) as recibo;
create function pg_temp.fila() returns uuid language sql as $$ select (recibo -> 'rows' -> 0 ->> 'row_id')::uuid from cartola $$;
create function pg_temp.calza(p_key text, p_parts jsonb) returns text language sql as $$
  select pg_temp.dice(format('select public.apply_bank_reconciliation_actions_v3(%L, %s, %L, %L)', imported.id, imported.revision, p_key,
    jsonb_build_array(jsonb_build_object('row_id', pg_temp.fila(), 'action', 'associate_existing', 'allocations', (
      select jsonb_agg(jsonb_build_object('row_id', pg_temp.fila(), 'target_kind', 'purchase_payment', 'target_id', pg_temp.k((part ->> 0)::integer), 'bank_amount', (part ->> 1)::integer, 'target_amount', (part ->> 1)::integer,
        'match_kind', 'direct', 'confidence', 'high', 'provider', 'none', 'instrument', 'unknown')) from jsonb_array_elements(p_parts) part)))))
    from public.bank_statement_imports imported where imported.id = (select (recibo ->> 'import_id')::uuid from cartola) $$;
create function pg_temp.movimiento() returns text language sql as $$
  select concat_ws(' ', decision.disposition, (select count(*) from public.bank_reconciliation_allocations seen where seen.row_id = decision.row_id)) from public.bank_reconciliation_row_decisions decision where decision.row_id = pg_temp.fila() $$;
select is(pg_temp.calza('pago-adentro:calza', '[[51, 20000], [52, 5000]]'), 'pasó', 'el movimiento explica los dos pagos');
select is(pg_temp.movimiento(), 'reconciled 2', 'queda conciliado');
select is((public.purchase_goods_inside_v1(pg_temp.k(31)) #>> '{payments,0,bank}'), 'true', 'la compra sabe que su pago está calzado');
select pg_temp.corrige(51, 19000, 'pa-corrige-calzado');
select is(pg_temp.deshace(51), 'bien 0', 'corregido y calzado, igual se deshace');
select is(pg_temp.movimiento(), 'pending 0', 'y su movimiento vuelve como pregunta');
select is((select concat_ws(' ', count(*), min(reason), bool_and(created_by = pg_temp.k(9)), min(jsonb_array_length(allocations))) from public.bank_reconciliation_undos where tenant_id = pg_temp.k(1)), '1 Se deshizo el pago que lo explicaba t 2', 'con su porqué, quién y lo que explicaba');
select is(pg_temp.saldo(32) || ' · ' || pg_temp.saldo(31), 'paid 5000 0 · confirmed 0 20000', 'el pago de la otra compra sigue');
select pg_temp.paga(31, 53, 20000, 4);
select is(pg_temp.calza('pago-adentro:calza-otra-vez', '[[53, 20000], [52, 5000]]'), 'pasó', 'el movimiento se calza con el pago nuevo');
select is(pg_temp.deshace(53) || ' ' || pg_temp.movimiento(), 'bien 1 pending 0', 'y se suelta otra vez, también con uno que se borra');
select is((select count(*)::integer from public.bank_reconciliation_allocations seen where seen.tenant_id = pg_temp.k(1) and not public.bank_target_live_internal(seen.tenant_id, seen.target_kind, seen.target_id)), 0, 'ningún movimiento queda explicado por algo que ya no existe');
select is(pg_temp.libros(), '25000 -20000 -5000 cuadra', 'y los libros cuadran');
rollback to savepoint limpio;

-- 7. Lo que se había transferido antes ---------------------------------------------------------------------------
create function pg_temp.pase() returns void language plpgsql as $$
begin
  perform pg_temp.soy();
  perform public.supplier_advances_settle_internal(pg_temp.k(1));
  perform pg_temp.soy(9);
end $$;
select is((public.supplier_transfer_note_v1('pago-adentro-transferencia', 'supplier:' || pg_temp.k(11), 20000, (now() at time zone 'America/Santiago')::date, 'bank') ->> 'amount'), '20000', 'se transfirió antes de tener la compra');
select pg_temp.compra(33, 10, 2000, 11);
select pg_temp.pase();
select is(pg_temp.saldo(33) || ' · ' || pg_temp.cuenta('1136'), 'paid 20000 0 · 0', 'la compra la usa');
-- Se compró una más: queda debiendo, con la transferencia adentro.
update public.purchase_invoices set items = jsonb_set(items, '{0,quantity}', '11'), subtotal = 22000, net_amount = 22000, total = 22000 where id = pg_temp.k(33);
select is(pg_temp.saldo(33), 'confirmed 20000 2000', 'debe lo que falta');
select is((public.purchase_goods_inside_v1(pg_temp.k(33)) #>> '{payments,0,advance}'), 'true', 'la ventana sabe que es plata a favor');
select is(pg_temp.dice('select pg_temp.pasa(33, ''draft'')'), '23514 purchase_payment_still_posted Esta compra tiene un pago por $20.000: primero se deshace.', 'tampoco vuelve con ella adentro');
select is(pg_temp.dice('select pg_temp.pasa(33, ''cancelled'')'), '23514 purchase_payment_still_posted Esta compra tiene un pago por $20.000: primero se deshace.', 'ni se anula: por un rato los libros tendrían un pago sin su deuda');
select is((public.purchase_step_back_v1(pg_temp.k(33), 'draft', '{}', (select array_agg(id) from public.purchase_payments where invoice_id = pg_temp.k(33))) ->> 'payments'), '1', 'se suelta y vuelve a borrador');
select is(pg_temp.cuenta('1136') || ' ' || pg_temp.libros(), '20000 0 0 -20000 cuadra', 'la plata queda a favor, y el banco no se mueve');
update public.purchase_invoices set items = jsonb_set(items, '{0,quantity}', '10'), subtotal = 20000, net_amount = 20000, total = 20000, balance = 20000 where id = pg_temp.k(33);
select pg_temp.pasa(33, 'confirmed');
select pg_temp.pase();
select is(pg_temp.saldo(33) || ' · ' || pg_temp.cuenta('1136'), 'paid 20000 0 · 0', 'al confirmarla de nuevo se descuenta sola');
rollback to savepoint limpio;

-- 8. Apagada ------------------------------------------------------------------------------------------------------
select pg_temp.compra(31, 10, 2000), pg_temp.paga(31, 51, 8000);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'purchase_step_back_guard', 'off')
on conflict (tenant_id, key) do update set value = 'off';
select is(jsonb_array_length(public.purchase_goods_inside_v1(pg_temp.k(31)) -> 'payments'), 0, 'apagada, la app sigue como antes');
select is(pg_temp.dice('select pg_temp.pasa(31, ''draft'')'), 'pasó', 'y la base también');
select is((select concat_ws(' ', old_status, new_status, (before_snapshot ->> 'paid_amount')::numeric::integer) from public.inventory_accounting_operations where document_type = 'purchase_invoice' and document_id = pg_temp.k(31) and old_status = 'confirmed' and new_status = 'draft'), 'confirmed draft 8000', 'pero queda anotado lo que habría frenado');

select * from finish();
rollback;
