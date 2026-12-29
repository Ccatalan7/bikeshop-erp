-- Una transferencia a un proveedor se anota cuando se hace (20261231040000). Datos sintéticos, con rollback.
--   * Queda con su asiento, una sola vez, aunque la anoten dos personas o se repita el toque.
--   * La compra que llega después la usa: el banco se mueve una vez y las cuentas quedan en cero.
--   * La línea del banco que es de esa transferencia no paga otra cosa.
--   * Lo que el proveedor debía y se descontó se descuenta en esa compra, y no en otra.
--   * Lo que no calza al peso no se toca: lo dice una persona, y se puede soltar. Suelta, no vuelve sola.
--   * Lo que ya está pagado en una compra no se anota otra vez, y lo anotado por otro camino es lo mismo.
--   * Los informes en efectivo la cuentan el día en que salió la plata, una vez.
--   * Se deshace con su reverso, y no si la cartola ya la mostró o una compra la usó.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'b2040000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.op(p_n integer) returns text language sql immutable as $$ select 'anticipo-prueba-' || p_n $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('b2040000-0000-4000-8000-0000000' || lpad(n, 5, '0'))::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.t(), 'Taller Anticipos', 'anticipos@example.invalid', 'America/Santiago', true),
  (pg_temp.i('2'), 'Otro Taller', 'otro-anticipos@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i(n), 'authenticated', 'authenticated', 'persona-anticipo-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array['91', '92', '93', '94']) n;
delete from public.user_profiles where user_id in (pg_temp.i('91'), pg_temp.i('92'), pg_temp.i('93'), pg_temp.i('94'));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.i('91'), pg_temp.t(), 'admin', '{}', true), (pg_temp.i('94'), pg_temp.t(), 'manager', '{}', true),
  (pg_temp.i('92'), pg_temp.i('2'), 'admin', '{}', true), (pg_temp.i('93'), pg_temp.t(), 'mechanic', '{}', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.t(), 'enforce', now(), pg_temp.i('91'))
  on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.purchase_credit_note_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.t(), 'enforce', now(), pg_temp.i('91'))
  on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.suppliers (id, tenant_id, name, legal_name, rut) values
  (pg_temp.i('31'), pg_temp.t(), 'Mayorista Uno', 'Importadora Uno SpA', '76.000.111-1'), (pg_temp.i('32'), pg_temp.t(), 'Comercial Dos', null, '76.000.222-2'),
  (pg_temp.i('33'), pg_temp.t(), 'Repuestos Tres', null, '76.000.333-3'), (pg_temp.i('34'), pg_temp.t(), 'Ruedas Cuatro', null, '76.000.444-4');
insert into public.products (id, tenant_id, name, sku, supplier_code, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.i('41'), pg_temp.t(), 'Cámara aro 29', 'A-41', 'C29', 5000, 1000, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0);
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status) values
  (pg_temp.i('e1'), pg_temp.t(), 'support', 'whatsapp', 'Mayorista Uno', 'supplier', pg_temp.i('31'), 'active'),
  (pg_temp.i('e2'), pg_temp.t(), 'support', 'whatsapp', 'Comercial Dos', 'supplier', pg_temp.i('32'), 'active');

create temp table medio on commit drop as
select (array_agg(id order by sort_order, id))[1] as id, (array_agg(account_id order by sort_order, id))[1] as cuenta
  from public.payment_methods where tenant_id = pg_temp.t() and code = 'transfer' and is_active;
grant select on medio to authenticated;

create function pg_temp.cotiza(p_id text, p_supplier text, p_ref text, p_total numeric, p_hours integer default 3) returns void language sql as $$
  insert into public.supplier_quotes (id, tenant_id, supplier_id, conversation_id, message_id, said_at, quote_ref, net_amount, total_amount, lines)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i(p_supplier), pg_temp.i(case p_supplier when '31' then 'e1' else 'e2' end), gen_random_uuid(), now() - make_interval(hours => p_hours), p_ref,
          round(p_total / 1.19), p_total, jsonb_build_array(jsonb_build_object('code', 'C29', 'description', 'CAMARA 29', 'quantity', 10, 'unit', round(p_total / 11.9), 'product_id', pg_temp.i('41')))) $$;
create function pg_temp.pedido(p_id text, p_supplier text, p_ref text, p_net numeric, p_days integer default 0) returns void language sql as $$
  insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i(p_supplier), 'mail', p_ref, now() - make_interval(days => p_days), p_net, round(p_net * 0.19), p_net + round(p_net * 0.19), 'ok');
  insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id)
  values (pg_temp.t(), pg_temp.i(p_id), 1, 'C29', 'CAMARA 29', 10, p_net / 10, p_net, pg_temp.i('41')) $$;
create function pg_temp.caja(p_order text, p_number text) returns jsonb language sql as $$
  select public.supplier_order_receive_v1(pg_temp.i(p_order),
    (select jsonb_agg(jsonb_build_object('line', l.id, 'charged', l.quantity::integer, 'arrived', l.quantity::integer, 'product', l.product_id)) from public.supplier_order_lines l where l.order_id = pg_temp.i(p_order)),
    jsonb_build_object('number', p_number)) $$;
-- Una compra como la deja el formulario: confirmada, con su asiento y, si se dice, su pago.
create function pg_temp.compra(p_id text, p_supplier text, p_number text, p_total numeric, p_paid numeric default 0) returns void language plpgsql as $$
begin
  insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_invoice_number, source_document_kind, supplier_id, supplier_name, date, status, items, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, prepayment_model)
  select pg_temp.i(p_id), pg_temp.t(), p_number, p_number, 'tax_invoice', s.id, s.name, now(), 'draft',
         jsonb_build_array(jsonb_build_object('line_id', gen_random_uuid(), 'product_id', pg_temp.i('41'), 'product_name', 'Cámara aro 29', 'purchase_treatment', 'inventory',
                                              'quantity', 1, 'unit_cost', round(p_total / 1.19), 'discount', 0, 'iva_rate', 0.19)),
         round(p_total / 1.19), round(p_total / 1.19), p_total - round(p_total / 1.19), p_total - round(p_total / 1.19), p_total, p_total, 'tax_included', true
    from public.suppliers s where s.id = pg_temp.i(p_supplier);
  update public.purchase_invoices set status = 'confirmed', sent_date = now(), confirmed_date = now() where id = pg_temp.i(p_id);
  if p_paid > 0 then
    -- Se le pagó de más, como cuando se transfiere un pedido y facturan menos.
    if p_paid > p_total then perform set_config('app.supplier_overpayment', pg_temp.i(p_id)::text, true); end if;
    insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), pg_temp.i(p_id), medio.id, p_paid, now(), p_number from medio;
    perform set_config('app.supplier_overpayment', '', true);
  end if;
end $$;
create function pg_temp.saldo(p_id text) returns text language sql as $$
  select concat_ws('|', status, paid_amount::integer, balance::integer, supplier_credit_balance::integer, supplier_credit_received::integer) from public.purchase_invoices where id = pg_temp.i(p_id) $$;
create function pg_temp.cuenta(p_code text) returns integer language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0)::integer from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
   where j.tenant_id = pg_temp.t() and j.status = 'posted' and l.account_code = p_code $$;
create function pg_temp.banco() returns integer language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0)::integer from public.journal_entries j join public.journal_lines l on l.entry_id = j.id, medio
   where j.tenant_id = pg_temp.t() and j.status = 'posted' and l.account_id = medio.cuenta $$;
create function pg_temp.pasa() returns void language plpgsql as $$
begin
  perform pg_temp.entra(null);
  perform public.supplier_advances_settle_internal(pg_temp.t());
  perform public.supplier_dues_settle_internal(pg_temp.t());
  perform pg_temp.entra(pg_temp.i('91'));
end $$;
create function pg_temp.hoy() returns text language sql as $$
  select string_agg(item_key, ',' order by item_key) from public.agent_today_orders_internal(pg_temp.t(), null, now()) where kind = 'order_pay' $$;
create function pg_temp.hoy_dia() returns date language sql as $$ select (now() at time zone 'America/Santiago')::date $$;

-- 1. Se anota una vez --------------------------------------------------------------------------------------
select pg_temp.cotiza('501', '31', '9001', 119000);
select is(pg_temp.hoy(), 'quote:' || pg_temp.i('501') || ':pay', 'lo que pidió transferir está en Hoy');
select pg_temp.entra(pg_temp.i('91'));
select is((public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('501') || ':pay')->>'total')::integer, 119000, 'la ficha dice cuánto pidió');
create temp table una as select public.supplier_transfer_note_v1('anticipo-prueba-1', 'quote:' || pg_temp.i('501') || ':pay', 119000, pg_temp.hoy_dia(), 'bank') as r;
select is((select concat_ws('|', r->>'amount', r->>'source', r->>'ref', r ? 'already', r ? 'invoice') from una), '119000|bank|9001|f|f', 'queda anotada con su cotización');
select is(concat_ws('|', pg_temp.cuenta('1136'), pg_temp.banco()), '119000|-119000', 'sale del banco a Anticipos a Proveedores');
select is(((public.supplier_transfer_note_v1('anticipo-prueba-1', 'quote:' || pg_temp.i('501') || ':pay', 119000, pg_temp.hoy_dia(), 'bank'))->>'replayed'), 'true', 'el mismo toque dos veces es una sola');
select pg_temp.entra(pg_temp.i('94'));
select is((public.supplier_transfer_note_v1('anticipo-prueba-2', 'quote:' || pg_temp.i('501') || ':pay', 119000, pg_temp.hoy_dia(), 'bank')->>'already'), 'true', 'otra persona que la anota recibe la que ya está');
select is((select count(*)::integer from public.supplier_advances where tenant_id = pg_temp.t()), 1, 'y sigue siendo una');
select throws_ok($$select public.supplier_transfer_note_v1('anticipo-prueba-1', 'quote:' || pg_temp.i('501') || ':pay', 5000, pg_temp.hoy_dia(), 'bank')$$, '23505', 'supplier_transfer_key_reused', 'una clave usada no cambia de monto');
select is(pg_temp.hoy(), null, 'Hoy ya no pide transferir');
select is((select count(*)::integer from public.bills_ahead_internal(pg_temp.t(), pg_temp.hoy_dia() + 30) where kind = 'order'), 0, 'ni lo cuenta como por pagar');
select is((select jsonb_array_length(public.supplier_dues_v1(pg_temp.i('31'))->'advances')), 1, 'se ve como transferido sin compra');
select is((select public.bank_reconciliation_candidate_identity(pg_temp.t(), 'journal_entry', journal_entry_id)->'counterparty_names' ? 'Importadora Uno SpA' from public.supplier_advances where tenant_id = pg_temp.t()), true, 'el banco lo busca con los nombres del proveedor');

-- 2. La compra que llega la usa -------------------------------------------------------------------------------
-- El banco ya mostró la transferencia y nadie la ha conciliado.
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by) select pg_temp.i('50'), pg_temp.t(), cuenta, repeat('d', 64), pg_temp.i('91') from medio;
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, counterparty_observed, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
select pg_temp.i('5' || n), pg_temp.t(), pg_temp.i('50'), 'r' || n, n, 'debit', 'TRASPASO A:' || quien, 'traspaso a ' || lower(quien), quien, monto, 900000 - n, pg_temp.hoy_dia(), 1, n, n, repeat(n::text, 64)
  from (values (1, 'Mayorista Uno Internet', 119000), (2, 'Comercial Dos', 59500)) r(n, quien, monto);
insert into public.bank_reconciliation_row_decisions (tenant_id, import_id, row_id, disposition, decided_by, action_kind)
select pg_temp.t(), pg_temp.i('50'), pg_temp.i('5' || n), 'pending', pg_temp.i('91'), 'pending' from generate_series(1, 2) n;
select pg_temp.pedido('101', '31', 'Factura 1', 100000);
select pg_temp.entra(pg_temp.i('91'));
select is((select count(*)::integer from public.supplier_orders so cross join lateral public.supplier_order_payment_internal(so, null) p where so.id = pg_temp.i('101')), 0, 'la línea del banco de una transferencia anotada no se ofrece como otro pago');
select is(public.supplier_order_box_v1(pg_temp.i('101'))->'paid', jsonb_build_object('on', pg_temp.hoy_dia(), 'amount', 119000.00), 'la caja dice que ya está pagada');
create temp table dos as select pg_temp.caja('101', '1') as r;
select is((select concat_ws('|', (r->'invoice'->>'total')::numeric::integer, (r->'invoice'->>'balance')::numeric::integer, r->>'paid_on', r->>'bank_linked') from dos), '119000|0|' || pg_temp.hoy_dia() || '|false', 'entra pagada con lo transferido');
select is(concat_ws('|', pg_temp.cuenta('1136'), pg_temp.banco(), pg_temp.cuenta('2101')), '0|-119000|0', 'el banco se movió una vez y las cuentas quedan en cero');
select is((select count(*)::integer from public.purchase_payments where tenant_id = pg_temp.t()), 1, 'con un solo pago');
select is((public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('501') || ':pay')->'advance'->'invoice'->>'number'), '1', 'y la ficha dice en qué compra quedó');
select is((select public.supplier_dues_v1(pg_temp.i('31')) ? 'advances'), false, 'ya no queda nada transferido sin compra');
select is((select count(*)::integer from public.supplier_orders so cross join lateral public.supplier_order_payment_internal(so, null) p where so.id = pg_temp.i('101')), 0, 'la línea del banco sigue siendo de la transferencia');

-- 3. Lo que debía se descuenta en esa compra y no en otra -----------------------------------------------------
select pg_temp.compra('601', '32', '700', 10000, 16000);
select pg_temp.pasa();
create temp table deuda as select id, amount from public.supplier_dues where tenant_id = pg_temp.t() and supplier_id = pg_temp.i('32') and state = 'open';
grant select on deuda to authenticated;
select is((select amount::integer from deuda), 6000, 'el proveedor debe lo que se le pagó de más');
-- Cotizó después de esa compra: una cotización anterior ya se dio por hecha.
select pg_temp.cotiza('502', '32', '9002', 59500, 0);
select is((select (data->'order'->>'owes')::numeric::integer from public.agent_today_orders_internal(pg_temp.t(), null, now()) where item_key = 'quote:' || pg_temp.i('502') || ':pay'), 6000, 'y la fila lo dice');
select is((select concat_ws('|', r->>'amount') from (select public.supplier_transfer_note_v1('anticipo-prueba-3', 'quote:' || pg_temp.i('502') || ':pay', 53500, pg_temp.hoy_dia(), 'bank', array[(select id from deuda)]) as r) x), '53500', 'se transfiere con el descuento');
select is((select discounted_at is not null and state = 'open' from public.supplier_dues where id = (select id from deuda)), true, 'la deuda queda descontada, esperando la compra');
-- Entra otra compra del mismo proveedor, que queda debiendo justo eso: no se come el descuento.
select pg_temp.compra('602', '32', '701', 30000, 24000);
select pg_temp.pasa();
select is((select state from public.supplier_dues where id = (select id from deuda)), 'open', 'otra compra no usa ese descuento');
select is(pg_temp.saldo('602'), 'confirmed|24000|6000|0|0', 'ni la transferencia que no es suya');
select pg_temp.compra('603', '32', '702', 59500);
select pg_temp.pasa();
select is(pg_temp.saldo('603'), 'paid|53500|0|0|6000', 'la suya queda pagada: lo transferido más lo que debía');
select is((select concat_ws('|', d.state, d.settled_how, pi.invoice_number) from public.supplier_dues d join public.purchase_invoices pi on pi.id = d.settled_invoice_id where d.id = (select id from deuda)), 'settled|payment|702', 'y la deuda dice dónde se descontó');
select is(pg_temp.saldo('602'), 'confirmed|24000|6000|0|0', 'la otra sigue debiendo lo suyo');

-- 4. Lo que no calza lo dice una persona -----------------------------------------------------------------------
select pg_temp.pedido('103', '33', 'P-3', 40000);
select is((public.supplier_transfer_note_v1('anticipo-prueba-4', 'supplier:' || pg_temp.i('33'), 50000, pg_temp.hoy_dia(), 'owner')->>'amount'), '50000', 'se anota sin pedido, y de la plata del dueño');
create temp table suelto as select id from public.supplier_advances where operation_key = pg_temp.op(4);
grant select on suelto to authenticated;
create temp table tres as select pg_temp.caja('103', '33') as r;
select is((select (r->'invoice'->>'balance')::numeric::integer from tres), 47600, 'por otro monto no la paga sola');
select is(((public.supplier_transfer_use_v1((select id from suelto), (select (r->'invoice'->>'id')::uuid from tres)))->'invoice'->>'number'), '33', 'una persona dice que es de ésa');
select is((select concat_ws('|', paid_amount::integer, balance::integer, supplier_credit_balance::integer) from public.purchase_invoices where id = (select (r->'invoice'->>'id')::uuid from tres)), '50000|0|2400', 'lo que sobra queda a favor');
select throws_ok($$select public.supplier_transfer_undo_v1((select id from suelto))$$, '55000', 'supplier_transfer_used', 'usada no se deshace');
select is((public.supplier_transfer_use_v1((select id from suelto), null) ? 'invoice'), false, 'se puede soltar');
select is((select concat_ws('|', paid_amount::integer, balance::integer) from public.purchase_invoices where id = (select (r->'invoice'->>'id')::uuid from tres)), '0|47600', 'y la compra vuelve a deber');
select is(((public.supplier_transfer_undo_v1((select id from suelto)))->>'voided'), 'true', 'suelta sí se deshace');
select is((select sum(l.debit_amount - l.credit_amount)::integer from public.journal_entries j join public.journal_lines l on l.entry_id = j.id join public.accounts a on a.id = l.account_id
            where j.tenant_id = pg_temp.t() and j.status = 'posted' and a.type = 'equity'), 0, 'con su reverso');

-- 5. Un pedido, dos partes, y una compra que se anula ------------------------------------------------------------
select pg_temp.pedido('104', '34', 'P-4', 20000);
select is((public.supplier_transfer_note_v1('anticipo-prueba-5', 'order:' || pg_temp.i('104') || ':pay', 10000, pg_temp.hoy_dia(), 'bank')->>'amount'), '10000', 'una parte');
select is((public.supplier_transfer_note_v1('anticipo-prueba-6', 'order:' || pg_temp.i('104') || ':pay', 13800, pg_temp.hoy_dia(), 'cash', '{}', null, true)->>'amount'), '13800', 'y la otra, dicha como otra');
create temp table cuatro as select pg_temp.caja('104', '44') as r;
select is((select concat_ws('|', (r->'invoice'->>'total')::numeric::integer, (r->'invoice'->>'balance')::numeric::integer) from cuatro), '23800|0', 'el pedido usa las dos, por ser suyas');
select is(pg_temp.cuenta('1136'), 0, 'no queda nada en Anticipos');
set local session_replication_role = replica;
update public.purchase_invoices pi set status = 'cancelled' from cuatro where pi.id = (r->'invoice'->>'id')::uuid;
set local session_replication_role = origin;
select pg_temp.pasa();
select is((select count(*)::integer from public.supplier_advances a where a.tenant_id = pg_temp.t() and a.supplier_id = pg_temp.i('34') and public.supplier_advance_payment_internal(a) is null), 2, 'si esa compra se anula, las dos vuelven a estar libres');
select is(pg_temp.cuenta('1136'), 23800, 'y la plata vuelve a estar en Anticipos');

-- 6. Quien no anota pagos ingresa la caja igual -------------------------------------------------------------------
select pg_temp.cotiza('503', '31', '9003', 23800);
select is((public.supplier_transfer_note_v1('anticipo-prueba-7', 'quote:' || pg_temp.i('503') || ':pay', 23800, pg_temp.hoy_dia(), 'bank')->>'amount'), '23800', 'el dueño transfirió');
select pg_temp.pedido('105', '31', 'Factura 5', 20000);
select pg_temp.entra(pg_temp.i('93'));
select throws_ok($$select public.supplier_transfer_note_v1('anticipo-prueba-8', 'quote:' || pg_temp.i('503') || ':pay', 23800, pg_temp.hoy_dia(), 'bank')$$, '42501', 'supplier_transfer_forbidden', 'un mecánico no anota pagos');
create temp table cinco as select pg_temp.caja('105', '5') as r;
select is((select (r->'invoice'->>'balance')::numeric::integer from cinco), 23800, 'su caja entra por pagar');
select pg_temp.pasa();
select is((select concat_ws('|', paid_amount::integer, balance::integer) from public.purchase_invoices where id = (select (r->'invoice'->>'id')::uuid from cinco)), '23800|0', 'y el pase la paga con lo transferido');
select is(pg_temp.cuenta('1136'), 23800, 'sin tocar lo de otro proveedor');

-- 7. Lo que el banco ya mostró existió ------------------------------------------------------------------------------
select pg_temp.cotiza('504', '31', '9004', 7000);
select is((public.supplier_transfer_note_v1('anticipo-prueba-9', 'quote:' || pg_temp.i('504') || ':pay', 7000, pg_temp.hoy_dia(), 'bank')->>'amount'), '7000', 'otra transferencia');
set local session_replication_role = replica;
insert into public.bank_reconciliation_allocations (tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount, match_kind, confidence, provider, instrument, created_by)
select pg_temp.t(), pg_temp.i('50'), pg_temp.i('51'), 'journal_entry', journal_entry_id, 7000, 7000, 'direct', 'high', 'none', 'unknown', pg_temp.i('91') from public.supplier_advances where operation_key = pg_temp.op(9);
set local session_replication_role = origin;
select throws_ok($$select public.supplier_transfer_undo_v1((select id from public.supplier_advances where operation_key = pg_temp.op(9)))$$, '55000', 'supplier_transfer_in_bank', 'la que está en la cartola no se deshace desde aquí');
select is((public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('504') || ':pay')->'bank'->>'name'), 'Mayorista Uno', 'y enseña con qué nombre sale en el banco');

-- 8. Cada taller lo suyo, y el interruptor --------------------------------------------------------------------------
select pg_temp.entra(pg_temp.i('92'));
select throws_ok($$select public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('504') || ':pay')$$, 'P0002', 'supplier_transfer_not_found', 'otro taller no la ve');
select throws_ok($$select public.supplier_transfer_note_v1('anticipo-prueba-10', 'quote:' || pg_temp.i('504') || ':pay', 7000, pg_temp.hoy_dia(), 'bank')$$, 'P0002', 'supplier_transfer_not_found', 'ni la anota');
select pg_temp.entra(pg_temp.i('91'));
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'supplier_transfers_mode', 'off');
select throws_ok($$select public.supplier_transfer_note_v1('anticipo-prueba-11', 'supplier:' || pg_temp.i('33'), 7000, pg_temp.hoy_dia(), 'bank')$$, '55000', 'supplier_transfer_off', 'apagado no anota');
select is((public.supplier_transfer_sheet_v1('quote:' || pg_temp.i('504') || ':pay')->>'on'), 'false', 'y la ficha lo sabe');
select is(has_function_privilege('anon', 'public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean)', 'execute')
          or has_function_privilege('authenticated', 'public.supplier_advance_apply_internal(uuid, uuid, uuid, boolean)', 'execute')
          or has_table_privilege('authenticated', 'public.supplier_money_out', 'select')
          or has_table_privilege('authenticated', 'public.supplier_advances', 'select'), false, 'nadie entra por otro lado');
select ok(exists (select 1 from public.workshop_backup_policy_internal() p where p::text like '%supplier_advances%'), 'el respaldo la conoce');

delete from public.company_settings where tenant_id = pg_temp.t() and key = 'supplier_transfers_mode';

-- 9. La misma plata no entra dos veces, venga por donde venga --------------------------------------------------------
insert into public.suppliers (id, tenant_id, name, rut) select pg_temp.i('6' || n), pg_temp.t(), 'Proveedor ' || n, '77.000.00' || n || '-' || n from generate_series(1, 9) n;
-- La cartola pagó la caja, y después alguien anota esa transferencia.
select pg_temp.compra('801', '61', '801', 59500, 59500);
create temp table antes as select pg_temp.banco() as banco, pg_temp.cuenta('1136') as anticipos;
select is((public.supplier_transfer_note_v1('anticipo-prueba-20', 'supplier:' || pg_temp.i('61'), 59500, pg_temp.hoy_dia(), 'bank')->'paid'->>'number'), '801', 'lo que ya está pagado en una compra no se anota: se dice en cuál');
select is(concat_ws('|', pg_temp.banco(), pg_temp.cuenta('1136')), (select concat_ws('|', banco, anticipos) from antes), 'y los libros no se mueven');
select is((public.supplier_transfer_note_v1('anticipo-prueba-21', 'supplier:' || pg_temp.i('61'), 59500, pg_temp.hoy_dia(), 'bank', '{}', null, true)->>'amount'), '59500', 'si era otra, se dice y queda');

-- Una persona la anota por lo que cotizó y otra por su pedido.
insert into public.supplier_quotes (id, tenant_id, supplier_id, said_at, quote_ref, net_amount, total_amount, lines, message_id, conversation_id)
select pg_temp.i('562'), pg_temp.t(), pg_temp.i('62'), now(), 'C-62', 100000, 119000, '[]', gen_random_uuid(), pg_temp.i('e2');
select pg_temp.pedido('162', '62', 'P-62', 100000);
select is((public.supplier_transfer_note_v1('anticipo-prueba-22', 'quote:' || pg_temp.i('562') || ':pay', 119000, pg_temp.hoy_dia(), 'bank')->>'amount'), '119000', 'una la anota por la cotización');
select is((public.supplier_transfer_note_v1('anticipo-prueba-23', 'order:' || pg_temp.i('162') || ':pay', 119000, pg_temp.hoy_dia() - 1, 'bank')->>'already'), 'true', 'la otra, por el pedido, recibe la misma');
select is((select concat_ws('|', count(*), bool_and(quote_id = pg_temp.i('562') and order_id = pg_temp.i('162'))) from public.supplier_advances where supplier_id = pg_temp.i('62')), '1|t', 'que queda con las dos señas');

-- Su compra se anula y, antes del pase, una persona la usa en otra.
select is((public.supplier_transfer_note_v1('anticipo-prueba-24', 'supplier:' || pg_temp.i('63'), 47600, pg_temp.hoy_dia(), 'bank')->>'amount'), '47600', 'una transferencia suelta');
create temp table sesenta_y_tres as select id, pg_temp.cuenta('1136') as anticipos from public.supplier_advances where operation_key = pg_temp.op(24);
grant select on sesenta_y_tres to authenticated;
select pg_temp.compra('831', '63', '831', 47600);
select pg_temp.pasa();
select is(pg_temp.saldo('831'), 'paid|47600|0|0|0', 'paga la compra que debe justo eso');
set local session_replication_role = replica;
update public.purchase_invoices set status = 'cancelled' where id = pg_temp.i('831');
set local session_replication_role = origin;
select pg_temp.compra('832', '63', '832', 47600);
select is((public.supplier_transfer_use_v1((select id from sesenta_y_tres), pg_temp.i('832'))->'invoice'->>'number'), '832', 'anulada, se usa en otra');
select is((select concat_ws('|', count(*), sum(amount)::integer) from public.purchase_payments payment where payment.invoice_id in (pg_temp.i('831'), pg_temp.i('832'))), '1|47600', 'con un solo pago');
select is(pg_temp.cuenta('1136'), (select anticipos - 47600 from sesenta_y_tres), 'y Anticipos baja una vez');

-- Lo que alguien soltó no vuelve solo a la misma compra: ni con el botón ni borrando el pago ahí.
select is((public.supplier_transfer_use_v1((select id from sesenta_y_tres), null) ? 'invoice'), false, 'se suelta');
select pg_temp.pasa();
select is(pg_temp.saldo('832'), 'confirmed|0|47600|0|0', 'el pase no la vuelve a poner');
select is((public.supplier_transfer_use_v1((select id from sesenta_y_tres), pg_temp.i('832'))->'invoice'->>'number'), '832', 'una persona sí');
select throws_ok($$select set_config('app.purchase_payment_correction_command', 'true', true); update public.purchase_payments set amount = 40000 where invoice_id = pg_temp.i('832')$$, '23514', 'Este pago es de una transferencia ya anotada. Elimínalo para soltarla.', 'ese pago no se corrige');
select set_config('app.purchase_payment_correction_command', '', true);
delete from public.purchase_payments where invoice_id = pg_temp.i('832');
select pg_temp.pasa();
select is(pg_temp.saldo('832'), 'confirmed|0|47600|0|0', 'ni al borrar el pago en la compra');

-- Dos compras deben lo mismo: no elige.
select is((public.supplier_transfer_note_v1('anticipo-prueba-25', 'supplier:' || pg_temp.i('64'), 35700, pg_temp.hoy_dia(), 'bank')->>'amount'), '35700', 'otra suelta');
select pg_temp.compra('841', '64', '841', 35700);
select pg_temp.compra('842', '64', '842', 35700);
select isnt(public.supplier_advance_take_internal(pg_temp.t(), pg_temp.i('842'), null, pg_temp.i('91')), null, 'la caja sabe que hay una por ese monto, y no busca otro pago');
select is(pg_temp.saldo('842'), 'confirmed|0|35700|0|0', 'pero no la toma, porque también puede ser de la otra');
select pg_temp.pasa();
select is((select count(*)::integer from public.supplier_advances a where a.supplier_id = pg_temp.i('64') and public.supplier_advance_payment_internal(a) is null), 1, 'y el pase tampoco: lo dice una persona');

-- Alguien abonó la compra mientras se elegía.
select is((public.supplier_transfer_note_v1('anticipo-prueba-26', 'supplier:' || pg_temp.i('65'), 23800, pg_temp.hoy_dia(), 'bank')->>'amount'), '23800', 'otra más');
select pg_temp.compra('851', '65', '851', 23800, 4000);
select is((select public.supplier_advance_apply_internal(id, pg_temp.i('851'), null) from public.supplier_advances where operation_key = pg_temp.op(26)), null, 'si ya no debe justo eso, no se aplica sola');

-- Salió un día y la compra es de otro: cada cosa en su día.
create function pg_temp.salidas(p_from interval, p_to interval) returns numeric language sql as $$
  select coalesce(sum(told.amount), 0) from public.get_income_statement_data_internal(now() - p_from, now() + p_to, true) told where told.account_code = '5000' $$;
create temp table salidas as select pg_temp.salidas('40 days', '1 day') as antes;
select is((public.supplier_transfer_note_v1('anticipo-prueba-27', 'supplier:' || pg_temp.i('66'), 71400, pg_temp.hoy_dia() - 20, 'bank')->>'amount'), '71400', 'se transfirió hace veinte días');
select is(pg_temp.salidas('40 days', '-10 days'), 71400::numeric, 'en efectivo cuenta ese día');
update auth.users set raw_app_meta_data = '{"account_type": "erp_staff"}' where id = pg_temp.i('91');
select is((select concat_ws('|', source_type, description, amount::integer) from public.get_expense_period_details(now() - interval '40 days', now() - interval '10 days', true)), 'supplier_advance|Proveedor 6|71400', 'y se ve de quién fue');
select pg_temp.compra('861', '66', '861', 71400);
select pg_temp.pasa();
select is(pg_temp.saldo('861'), 'paid|71400|0|0|0', 'la compra de hoy la usa');
select is((select sum(l.debit_amount - l.credit_amount)::integer from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
            join public.supplier_advances a on a.operation_key = pg_temp.op(27) and (j.source_reference = a.id::text or j.source_reference = a.payment_id::text)
            where l.account_code = '1136' and j.entry_date::date < pg_temp.hoy_dia()), 71400, 'hasta hoy la plata estaba en Anticipos');
select is(pg_temp.salidas('40 days', '1 day') - (select antes from salidas), 71400::numeric, 'y en efectivo no se cuenta otra vez');

-- La factura vino con el descuento hecho; o se transfirió todo y no hubo descuento.
select pg_temp.compra('871', '67', '871', 10000, 16000);
select pg_temp.compra('872', '67', '872', 30000, 24000);
select pg_temp.pasa();
select is((select count(*)::integer from public.supplier_dues where supplier_id = pg_temp.i('67') and state = 'open'), 0, 'lo que debía se descuenta donde calza justo');
select pg_temp.compra('873', '68', '873', 10000, 16000);
select pg_temp.pasa();
select pg_temp.pedido('168', '68', 'P-68', 50000);
select is((select public.supplier_transfer_note_v1('anticipo-prueba-28', 'order:' || pg_temp.i('168') || ':pay', 53500, pg_temp.hoy_dia(), 'bank', array(select id from public.supplier_dues where supplier_id = pg_temp.i('68') and state = 'open'))->>'amount'), '53500', 'se transfiere con el descuento');
select pg_temp.compra('874', '68', '874', 40000, 34000);
select pg_temp.compra('875', '68', '875', 53500);
select is((public.supplier_transfer_use_v1((select id from public.supplier_advances where operation_key = pg_temp.op(28)), pg_temp.i('875'))->'invoice'->>'number'), '875', 'facturaron con el descuento hecho');
select is((select state from public.supplier_dues where supplier_id = pg_temp.i('68')), 'settled', 'la deuda se cierra');
select is(pg_temp.saldo('874'), 'confirmed|34000|6000|0|0', 'sin tocar la otra compra que debe eso mismo');
select pg_temp.compra('876', '69', '876', 10000, 16000);
select pg_temp.pasa();
select pg_temp.pedido('169', '69', 'P-69', 50000);
select is((select public.supplier_transfer_note_v1('anticipo-prueba-29', 'order:' || pg_temp.i('169') || ':pay', 59500, pg_temp.hoy_dia(), 'bank', array(select id from public.supplier_dues where supplier_id = pg_temp.i('69') and state = 'open'))->>'amount'), '59500', 'dijo que descontaba y transfirió todo');
create temp table seis as select pg_temp.caja('169', '877') as r;
select is((select (r->'invoice'->>'balance')::numeric::integer from seis), 0, 'la compra queda pagada');
select is((select concat_ws('|', state, discounted_at is null) from public.supplier_dues where supplier_id = pg_temp.i('69')), 'open|t', 'y todavía nos debe: ese descuento no ocurrió');

-- Lo transferido sin compra ya está gastado en el presupuesto del mes.
create temp table presupuesto as select public.purchases_on_order_internal(pg_temp.t()) as antes;
insert into public.suppliers (id, tenant_id, name, rut) values (pg_temp.i('70'), pg_temp.t(), 'Proveedor Diez', '77.000.010-0');
select is((public.supplier_transfer_note_v1('anticipo-prueba-30', 'supplier:' || pg_temp.i('70'), 11900, pg_temp.hoy_dia(), 'cash')->>'amount'), '11900', 'una de la caja');
select is(public.purchases_on_order_internal(pg_temp.t()) - (select antes from presupuesto), 11900::numeric, 'cuenta como comprado aunque no haya llegado la factura');

select is((select count(*)::integer from public.journal_entries j where j.tenant_id = pg_temp.t() and j.total_debit <> j.total_credit), 0, 'todo asiento cuadra');
select is(pg_temp.cuenta('1136'), (select coalesce(sum(a.amount), 0)::integer from public.supplier_advances a where a.tenant_id = pg_temp.t() and a.voided_at is null and public.supplier_advance_payment_internal(a) is null),
          'y Anticipos es justo lo transferido sin compra');

select * from finish();
rollback;
