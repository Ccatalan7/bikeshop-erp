-- Lo que un proveedor queda debiendo (20261229020000). Datos sintéticos, con rollback.
--   * Pagar más que la factura deja el saldo a favor, sin que nadie lo anote.
--   * La compra siguiente, pagada por menos justo en eso, queda pagada.
--   * Lo que el proveedor confirmó tiene su nota de crédito, una sola vez y con su frase.
--   * El IVA baja sólo con un documento: su factura electrónica o su nota electrónica.
--   * Lo que faltó en una caja queda en la misma lista, y al llegar entra al stock.
--   * Lo que no calza al peso no se toca, y lo que se suelta vuelve a deberse.
--   * Una persona dice que llegó, que lo descontaron o que no corresponde, y lo deshace.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'b1120000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('b1120000-0000-4000-8000-0000000' || lpad(n, 5, '0'))::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.t(), 'Taller Deudas', 'deudas@example.invalid', 'America/Santiago', true),
  (pg_temp.i('2'), 'Otro Taller', 'otro-deudas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i(n), 'authenticated', 'authenticated', 'persona-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array['91', '92', '93']) n;
delete from public.user_profiles where user_id in (pg_temp.i('91'), pg_temp.i('92'), pg_temp.i('93'));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.i('91'), pg_temp.t(), 'admin', '{}', true), (pg_temp.i('92'), pg_temp.i('2'), 'admin', '{}', true), (pg_temp.i('93'), pg_temp.t(), 'mechanic', '{}', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.t(), 'enforce', now(), pg_temp.i('91'))
  on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.purchase_credit_note_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.t(), 'enforce', now(), pg_temp.i('91'))
  on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.suppliers (id, tenant_id, name, rut) values
  (pg_temp.i('31'), pg_temp.t(), 'Mayorista Uno', '76.000.111-1'), (pg_temp.i('32'), pg_temp.t(), 'Comercial Dos', '76.000.222-2'), (pg_temp.i('33'), pg_temp.t(), 'Repuestos Tres', '76.000.333-3');
insert into public.products (id, tenant_id, name, sku, supplier_code, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.i('41'), pg_temp.t(), 'Cámara aro 29', 'D-41', 'C29', 5000, 1000, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0),
  (pg_temp.i('42'), pg_temp.t(), 'Cadena 8v', 'D-42', 'K8', 20000, 8000, 19, 'product', 'inventory', false, true, false, true, pg_temp.i('31'), 0, 0);

-- El banco: el nombre con que sale el Mayorista Uno se sabe por un pago ya conciliado.
create temp table medio on commit drop as
select (array_agg(id order by sort_order, id))[1] as id, (array_agg(account_id order by sort_order, id))[1] as cuenta
  from public.payment_methods where tenant_id = pg_temp.t() and code = 'transfer' and is_active;
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by)
select pg_temp.i('50'), pg_temp.t(), cuenta, repeat('d', 64), pg_temp.i('91') from medio;
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, counterparty_observed, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
select pg_temp.i('5' || r.n), pg_temp.t(), pg_temp.i('50'), 'r' || r.n, r.n, 'debit', 'TRASPASO A:MAYORISTA UNO', 'traspaso a mayorista uno', 'Mayorista Uno Internet', r.monto, 900000 - r.n, current_date - r.dias, 1, r.n, r.n, repeat(r.n::text, 64)
  from (values (1, 1000, 60), (2, 30940, 9), (3, 16660, 2)) r(n, monto, dias);
insert into public.bank_reconciliation_row_decisions (tenant_id, import_id, row_id, disposition, decided_by, action_kind)
select pg_temp.t(), pg_temp.i('50'), pg_temp.i('5' || n), case n when 1 then 'reconciled' else 'pending' end, pg_temp.i('91'), case n when 1 then 'associate_existing' else 'pending' end
  from generate_series(1, 3) n;
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, tax, iva_amount, total, paid_amount, tax_treatment, items) values
  (pg_temp.i('60'), pg_temp.t(), '700', pg_temp.i('31'), 'Mayorista Uno', now() - interval '60 days', 'paid', 840, 840, 160, 160, 1000, 1000, 'tax_included', '[]');
insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, amount, date) select pg_temp.i('70'), pg_temp.t(), pg_temp.i('60'), id, 1000, now() - interval '60 days' from medio;
insert into public.bank_reconciliation_allocations (tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount, match_kind, confidence, provider, instrument, created_by)
values (pg_temp.t(), pg_temp.i('50'), pg_temp.i('51'), 'purchase_payment', pg_temp.i('70'), 1000, 1000, 'direct', 'high', 'none', 'unknown', pg_temp.i('91'));
set local session_replication_role = origin;

create function pg_temp.pedido(p_id text, p_ref text, p_days integer, p_net numeric, p_lines jsonb, p_supplier text default '31') returns void language sql as $$
  insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i(p_supplier), 'mail', p_ref, now() - make_interval(days => p_days), p_net, round(p_net * 0.19), p_net + round(p_net * 0.19), 'ok');
  insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id)
  select pg_temp.t(), pg_temp.i(p_id), n, l->>0, l->>1, (l->>2)::numeric, (l->>3)::numeric, (l->>2)::numeric * (l->>3)::numeric, pg_temp.i(l->>4)
    from jsonb_array_elements(p_lines) with ordinality as e(l, n) $$;
create function pg_temp.factura(p_id text, p_supplier text, p_folio text, p_net numeric, p_lines jsonb) returns void language sql as $$
  insert into public.received_tax_documents (id, tenant_id, issuer_party_id, supplier_id, document_type_code, normalized_folio, display_folio, issued_on, received_at, net_amount, tax_amount, total_amount, status, source, metadata)
  select pg_temp.i(p_id), pg_temp.t(), s.party_id, s.id, '33', p_folio, p_folio, current_date, now() - interval '1 hour', p_net, round(p_net * 0.19), p_net + round(p_net * 0.19), 'captured', 'integration',
         jsonb_build_object('message', pg_temp.i(p_id), 'lines', (select jsonb_agg(jsonb_build_object('n', n, 'code', l->>0, 'name', l->>1, 'quantity', (l->>2)::numeric, 'price', (l->>3)::numeric,
                                                                                                      'amount', (l->>2)::numeric * (l->>3)::numeric)) from jsonb_array_elements(p_lines) with ordinality as e(l, n)))
    from public.suppliers s where s.id = pg_temp.i(p_supplier) $$;
create function pg_temp.caja(p_order text, p_number text) returns jsonb language sql as $$
  select public.supplier_order_receive_v1(pg_temp.i(p_order),
    (select jsonb_agg(jsonb_build_object('line', l.id, 'charged', l.quantity::integer, 'arrived', l.quantity::integer, 'product', l.product_id)) from public.supplier_order_lines l where l.order_id = pg_temp.i(p_order)),
    jsonb_build_object('number', p_number)) $$;
-- Una compra como la deja el formulario: confirmada, con su asiento y su pago.
create function pg_temp.compra(p_id text, p_supplier text, p_number text, p_days integer, p_lines jsonb, p_paid numeric) returns void language plpgsql as $$
declare v_net numeric := (select sum((l->>1)::numeric * (l->>2)::numeric) from jsonb_array_elements(p_lines) l);
begin
  insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_invoice_number, source_document_kind, supplier_id, supplier_name, date, status, items, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, prepayment_model)
  select pg_temp.i(p_id), pg_temp.t(), p_number, p_number, 'tax_invoice', s.id, s.name, now() - make_interval(days => p_days), 'draft',
         (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('line_id', gen_random_uuid(), 'product_id', case when l->>3 <> '' then pg_temp.i(l->>3) end, 'product_name', l->>0, 'purchase_treatment', 'inventory',
                                                                'quantity', (l->>1)::integer, 'unit_cost', (l->>2)::numeric, 'discount', 0, 'iva_rate', 0.19))) from jsonb_array_elements(p_lines) l),
         v_net, v_net, round(v_net * 0.19), round(v_net * 0.19), v_net + round(v_net * 0.19), v_net + round(v_net * 0.19), 'tax_included', true
    from public.suppliers s where s.id = pg_temp.i(p_supplier);
  update public.purchase_invoices set status = 'confirmed', sent_date = now(), confirmed_date = now() where id = pg_temp.i(p_id);
  if p_paid > 0 then
    insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), pg_temp.i(p_id), medio.id, p_paid, now() - make_interval(days => p_days), p_number from medio;
  end if;
end $$;
create function pg_temp.saldo(p_id text) returns text language sql as $$
  select concat_ws('|', status, paid_amount::integer, balance::integer, supplier_credit_balance::integer, supplier_credit_received::integer, supplier_credit_used::integer, credited_amount::integer) from public.purchase_invoices where id = pg_temp.i(p_id) $$;
create function pg_temp.pasa() returns void language plpgsql as $$
begin
  perform pg_temp.entra(null);
  perform public.supplier_dues_settle_internal(pg_temp.t());
  perform pg_temp.entra(pg_temp.i('91'));
end $$;

-- 1. Se pagó el pedido entero y facturaron menos -------------------------------------
select pg_temp.pedido('101', 'P-1', 10, 26000, '[["C29", "CAMARA 29", 10, 1000, "41"], ["K8", "CADENA 8V", 2, 8000, "42"]]');
select pg_temp.factura('201', '31', '9001', 10000, '[["C29", "CAMARA 29", 10, 1000]]');
select is(public.supplier_order_bill_internal(pg_temp.i('201')), pg_temp.i('101'), 'la factura llega a su pedido');
select is((select concat_ws('|', total_amount::integer, ordered_total::integer) from public.supplier_orders where id = pg_temp.i('101')), '11900|30940', 'el pedido recuerda cuánto era cuando se pagó');
select pg_temp.entra(pg_temp.i('91'));
select is((public.supplier_order_box_v1(pg_temp.i('101'))->'paid'->>'amount')::numeric::integer, 30940, 'la caja encuentra ese pago');
create temp table una as select pg_temp.caja('101', '9001') as r;
select is((select concat_ws('|', r->'invoice'->>'number', (r->'invoice'->>'total')::numeric::integer, (r->'invoice'->>'balance')::numeric::integer, r->>'bank_linked') from una), '9001|11900|0|true', 'entra por lo facturado y el movimiento del banco queda conciliado');
select is((select concat_ws('|', pi.paid_amount::integer, pi.supplier_credit_balance::integer, pi.credited_amount::integer) from public.purchase_invoices pi, una where pi.id = (r->'invoice'->>'id')::uuid), '30940|19040|0', 'lo que se pagó de más queda a favor, sin nota de crédito');
select is((select count(*)::integer from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
            where j.tenant_id = pg_temp.t() and l.account_code = '2101' and j.source_module = 'purchase_payments' and l.debit_amount = 30940), 1, 'el pago va por lo que salió del banco');
select is((select concat_ws('|', d->>'kind', d->>'state', d->>'reason', (d->>'amount')::numeric::integer, d->'invoice'->>'number') from jsonb_array_elements(public.supplier_dues_v1()->'dues') d), 'money|open|overpaid|19040|9001', 'y se lee como lo que ese proveedor debe');

-- 2. La compra siguiente, por menos justo en eso ---------------------------------------
select pg_temp.pedido('102', 'P-2', 4, 30000, '[["C29", "CAMARA 29", 30, 1000, "41"]]');
select is((select (public.supplier_order_box_v1(pg_temp.i('102'))->'paid'->>'amount')::numeric::integer), 16660, 'el pago con el descuento se reconoce');
select is((select jsonb_array_length(public.supplier_order_box_v1(pg_temp.i('102'))->'dues')), 1, 'y la caja dice lo que debía');
create temp table dos as select pg_temp.caja('102', '9002') as r;
select is((select concat_ws('|', (r->'invoice'->>'total')::numeric::integer, (r->'invoice'->>'balance')::numeric::integer, r->>'bank_linked') from dos), '35700|0|true', 'queda pagada: 16.660 del banco y 19.040 que le debían');
select is((select concat_ws('|', pi.paid_amount::integer, pi.supplier_credit_received::integer) from public.purchase_invoices pi, dos where pi.id = (r->'invoice'->>'id')::uuid), '16660|19040', 'se sabe cuánto fue cada cosa');
select is((select concat_ws('|', pi.supplier_credit_balance::integer, pi.supplier_credit_used::integer) from public.purchase_invoices pi, una where pi.id = (r->'invoice'->>'id')::uuid), '0|19040', 'la primera ya no tiene saldo');
select is((select concat_ws('|', d.state, d.settled_how, pi.invoice_number) from public.supplier_dues d join public.purchase_invoices pi on pi.id = d.settled_invoice_id where d.tenant_id = pg_temp.t()), 'settled|payment|9002', 'la deuda se cierra diciendo dónde se descontó');
select is(public.supplier_dues_v1()->'dues', '[]'::jsonb, 'no queda nada por cobrar');
select is((select sum(l.credit_amount - l.debit_amount)::integer from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
            where j.tenant_id = pg_temp.t() and l.account_code = '2101' and j.status = 'posted'), 0, 'las dos compras cuadran en Cuentas por Pagar');

-- La app guarda la compra con el saldo que ella calcula: el que vale es el de la base.
update public.purchase_invoices pi set balance = 19040, notes = 'x' from dos where pi.id = (r->'invoice'->>'id')::uuid;
select is((select concat_ws('|', pi.status, pi.balance::integer) from public.purchase_invoices pi, dos where pi.id = (r->'invoice'->>'id')::uuid), 'paid|0', 'guardarla de nuevo no la deja debiendo');

-- La segunda se anula: lo descontado vuelve a deberse.
set local session_replication_role = replica;
update public.purchase_invoices pi set status = 'cancelled' from dos where pi.id = (r->'invoice'->>'id')::uuid;
set local session_replication_role = origin;
select pg_temp.pasa();
select is((select concat_ws('|', pi.supplier_credit_balance::integer, pi.supplier_credit_used::integer) from public.purchase_invoices pi, una where pi.id = (r->'invoice'->>'id')::uuid), '19040|0', 'si esa compra se anula, el saldo vuelve');
select is((select d.state from public.supplier_dues d where d.tenant_id = pg_temp.t()), 'open', 'y se vuelve a deber');

-- 3. Lo que el proveedor confirmó tiene su nota -----------------------------------------
create function pg_temp.dijo(p_id text, p_supplier text, p_purchase text, p_amount numeric, p_reason text, p_quote text, p_product text default null, p_quantity integer default null) returns void language sql as $$
  insert into public.supplier_dues (id, tenant_id, supplier_id, kind, state, reason, amount, quantity, product_id, purchase_invoice_id, quote, said_at, source)
  values (pg_temp.i(p_id), pg_temp.t(), pg_temp.i(p_supplier), 'money', 'open', p_reason, p_amount, p_quantity, pg_temp.i(p_product), pg_temp.i(p_purchase), p_quote, now() - interval '2 days', 'chat') $$;
create function pg_temp.notas(p_purchase text) returns text language sql as $$
  select string_agg(concat_ws(':', net_amount::integer, tax_amount::integer, coalesce(supplier_credit_note_number, 'interna'), case when created_by is null then 'sola' else 'persona' end), ' ' order by created_at)
    from public.purchase_credit_notes where purchase_invoice_id = pg_temp.i(p_purchase) and status = 'posted' $$;

select pg_temp.compra('301', '32', '5001', 20, '[["Cámara aro 29", 10, 1000, "41"], ["Cadena 8v", 1, 8000, "42"]]', 21420);
select pg_temp.dijo('401', '32', '301', 2380, 'missing', 'faltaron 2 cámaras, te quedan $2.380 a favor', '41', 2);
select pg_temp.pasa();
select is(pg_temp.saldo('301'), 'paid|21420|0|2380|0|0|2380', 'la nota le baja la compra y deja el saldo');
select is(pg_temp.notas('301'), '2000:380:interna:sola', 'la hizo el sistema');
select matches((select n.reason from public.purchase_credit_notes n where n.purchase_invoice_id = pg_temp.i('301')), '^Comercial Dos, .*«faltaron 2 cámaras, te quedan \$2\.380 a favor»$', 'el motivo es quién lo dijo y con qué palabras');
select is((select string_agg(l.account_code || ':' || l.debit_amount::integer || ':' || l.credit_amount::integer, ' ' order by l.account_code) from public.purchase_credit_notes n join public.journal_lines l on l.entry_id = n.journal_entry_id where n.purchase_invoice_id = pg_temp.i('301')),
  '1105:0:2000 2101:2380:0 2125:0:380', 'el asiento cuadra, y su IVA espera la nota del proveedor');
select is((select concat_ws('|', l.product_id = pg_temp.i('41'), l.credited_quantity) from public.purchase_credit_note_lines l where l.purchase_invoice_id = pg_temp.i('301')), 't|2', 'va sobre lo que faltó');
select pg_temp.pasa();
select is(pg_temp.notas('301'), '2000:380:interna:sola', 'otra pasada no la repite');
select is((select d->>'lacks_document' from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('32'))->'dues') d), 'true', 'falta la del proveedor, y se dice (20261229050000)');
select is((select d->>'formal_note' from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('32'))->'dues') d), 'Falta la del proveedor: sólo él la puede emitir', 'también en palabras');

-- Llega su nota electrónica: es la que vale, con su IVA.
insert into public.received_tax_documents (id, tenant_id, issuer_party_id, supplier_id, document_type_code, normalized_folio, display_folio, issued_on, received_at, net_amount, tax_amount, total_amount, status, source, metadata)
select pg_temp.i('211'), pg_temp.t(), s.party_id, s.id, '61', '77', '77', current_date, now(), 2000, 380, 2380, 'captured', 'integration', '{"references": [{"type": "33", "folio": "5001"}]}' from public.suppliers s where s.id = pg_temp.i('32');
select pg_temp.pasa();
select is(pg_temp.notas('301'), '2000:380:77:sola', 'reemplaza a la interna');
select is(pg_temp.saldo('301'), 'paid|21420|0|2380|0|0|2380', 'y el saldo es el mismo');
select is((select string_agg(code || ':' || total, ' ' order by code) from (select l.account_code as code, sum(l.debit_amount - l.credit_amount)::integer as total
             from public.journal_entries j join public.journal_lines l on l.entry_id = j.id where j.tenant_id = pg_temp.t() and j.source_module = 'purchase_credit_notes' and l.account_code in ('2120', '2125') group by 1) x), '2120:-380 2125:0', 'recién ahí baja el IVA');
select is((select concat_ws('|', d->>'note', d->>'official', d->>'lacks_document') from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('32'))->'dues') d), (select credit_note_number || '|77' from public.purchase_credit_notes where purchase_invoice_id = pg_temp.i('301') and status = 'posted'), 'la deuda queda con la suya');
select pg_temp.pasa();
select is((select concat_ws('|', status, count(*) over ()) from public.received_tax_documents where document_type_code = '61'), 'validated|1', 'y el documento no se lee dos veces');

-- 4. Anotada por más que su factura, con una nota a mano que quedó corta --------------------
select pg_temp.compra('302', '33', '6001', 15, '[["Pedal", 5, 2000, "41"], ["Línea 2", 1, 2000, ""]]', 14280);
select lives_ok($$ select public.create_purchase_credit_note(pg_temp.i('302'), '[{"line_index": 1, "credited_quantity": 1, "net_amount": 1700, "tax_amount": 323}]', now(), 'goods_return', 'Cambio por uno parecido', null, 'a-mano') $$, 'una persona la hace como siempre');
select pg_temp.factura('202', '33', '6001', 10000, '[["P1", "PEDAL", 5, 2000]]');
select pg_temp.pasa();
select is((select concat_ws('|', source, amount::integer, reason) from public.supplier_dues where purchase_invoice_id = pg_temp.i('302')), 'books|2023|other', 'lo que ya estaba en los libros también se debe');
select is(pg_temp.notas('302'), '1700:323:interna:persona', 'y no se le hace otra nota');
-- El proveedor dijo cuánto era: se completa la diferencia, con el IVA que la factura no tenía.
update public.supplier_dues set source = 'chat', amount = 2380, quote = 'tienes $2.380 a favor', said_at = now() where purchase_invoice_id = pg_temp.i('302');
select pg_temp.pasa();
select is(pg_temp.notas('302'), '1700:323:interna:persona 300:57:interna:sola', 'la diferencia, y nada más');
select is(pg_temp.saldo('302'), 'paid|14280|0|2380|0|0|2380', 'la compra queda en lo que dice su factura');
select is((select d ? 'lacks_document' from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('33'))->'dues') d), false, 'a quien ya facturó de menos no se le pide nada');
select is((select d->>'formal_note' from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('33'))->'dues') d), 'No hace falta: su factura ya viene por lo que corresponde', 'y se dice (20261229070000)');

-- 5. Lo que no calza no se toca -----------------------------------------------------------
select pg_temp.compra('303', '32', '5002', 5, '[["Cámara aro 29", 10, 1000, "41"]]', 9000);
select pg_temp.pasa();
select is(pg_temp.saldo('303'), 'confirmed|9000|2900|0|0|0|0', 'quedó debiendo otra cosa: se deja como está');
select throws_like($$ insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), pg_temp.i('303'), medio.id, 5000, now(), 'x' from medio $$, '%excede el saldo%', 'una persona no paga más de lo que falta');
insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), pg_temp.i('303'), medio.id, 520, now(), 'x' from medio;
select pg_temp.pasa();
select is(pg_temp.saldo('303'), 'paid|9520|0|0|2380|0|0', 'cuando la diferencia es justo la deuda, se descuenta');
select throws_like($$ insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), pg_temp.i('303'), medio.id, 100, now(), 'x' from medio $$, '%excede el saldo%', 'y ya no queda nada que pagar');
select is((select concat_ws('|', c->>'how', c->>'settled_in', (c->>'amount')::numeric::integer) from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('32'))->'closed') c), 'payment|5002|2380', 'se ve dónde se descontó');

-- Una persona lo deshace, y la pasada no lo vuelve a juntar.
select is(jsonb_array_length(public.supplier_due_close_v1(pg_temp.i('401'), 'open')->'dues'), 1, 'se puede deshacer');
select pg_temp.pasa();
select is(pg_temp.saldo('303') || ' ' || pg_temp.saldo('301'), 'confirmed|9520|2380|0|0|0|0 paid|21420|0|2380|0|0|2380', 'las dos quedan como estaban');
-- Y si la dice descontada, se descuenta ahí.
select is(jsonb_array_length(public.supplier_due_close_v1(pg_temp.i('401'), 'discounted')->'dues'), 0, 'lo dice una persona');
select is(pg_temp.saldo('303') || ' ' || pg_temp.saldo('301'), 'paid|9520|0|0|2380|0|0 paid|21420|0|0|0|2380|2380', 'y se descuenta');

-- La nota se anula: la compra que la usó vuelve a deber.
select lives_ok($$ select public.void_purchase_credit_note((select id from public.purchase_credit_notes where purchase_invoice_id = pg_temp.i('301') and status = 'posted'), 'Estaba mal', 'anula-1') $$, 'anular una nota ya descontada no falla');
select pg_temp.pasa();
select is(pg_temp.saldo('303'), 'confirmed|9520|2380|0|0|0|0', 'la compra que la usó vuelve a deber');

-- 6. Lo que faltó en una caja ------------------------------------------------------------------
select pg_temp.pedido('103', 'P-3', 3, 18000, '[["C29", "CAMARA 29", 10, 1000, "41"], ["K8", "CADENA 8V", 1, 8000, "42"]]');
create temp table antes as select stock_quantity as n from public.products where id = pg_temp.i('41');
create temp table tres as select public.supplier_order_receive_v1(pg_temp.i('103'),
  (select jsonb_agg(jsonb_build_object('line', l.id, 'charged', l.quantity::integer, 'arrived', case when l.line_no = 1 then 8 else 0 end, 'product', l.product_id)) from public.supplier_order_lines l where l.order_id = pg_temp.i('103')),
  '{"number": "9003"}') as r;
select is((select string_agg(concat_ws('|', d->>'kind', d->>'reason', d->>'item', d->>'quantity', d->'invoice'->>'number'), ' ' order by d->>'item') from jsonb_array_elements(public.supplier_dues_v1(pg_temp.i('31'))->'dues') d where d->>'kind' = 'goods'),
  'goods|missing|Cadena 8v|1|9003 goods|missing|Cámara aro 29|2|9003', 'lo que faltó lo debe el proveedor');
select is((select p.stock_quantity - antes.n from public.products p, antes where p.id = pg_temp.i('41')), 8, 'entró lo que venía');
select pg_temp.entra(pg_temp.i('93'));
select is(jsonb_array_length(public.supplier_due_close_v1((select id from public.supplier_dues where item = 'Cámara aro 29' and state = 'open'), 'arrived')->'dues'), 2, 'quien recibe la caja dice que llegó');
select throws_ok($$ select public.supplier_due_close_v1((select id from public.supplier_dues where kind = 'money' and state = 'open' limit 1), 'dropped') $$, '42501', null, 'la plata es de quien lleva la contabilidad');
select pg_temp.entra(pg_temp.i('91'));
select is((select p.stock_quantity - antes.n from public.products p, antes where p.id = pg_temp.i('41')), 10, 'y entra al stock');
select is((select effective_status from public.purchase_receipt_resolution_case_view where product_id = pg_temp.i('41') and tenant_id = pg_temp.t()), 'resolved', 'el faltante de la compra queda resuelto');
select public.supplier_due_close_v1((select id from public.supplier_dues where item = 'Cámara aro 29'), 'open');
select is((select state from public.supplier_dues where item = 'Cámara aro 29'), 'settled', 'lo que entró al stock no se deshace por aquí');
-- La cadena no llega: el proveedor la deja a favor.
update public.supplier_dues set kind = 'money', amount = 9520, source = 'chat', quote = 'la cadena te la dejo a favor', said_at = now() where item = 'Cadena 8v';
select pg_temp.pasa();
select is((select concat_ws('|', l.credited_quantity, l.total_amount::integer, c.effective_status) from public.purchase_credit_note_lines l
             join public.purchase_receipt_resolution_case_view c on c.purchase_invoice_id = l.purchase_invoice_id and c.source_line_key = l.source_line_key where l.product_id = pg_temp.i('42')), '1|9520|resolved', 'la nota resuelve ese faltante');

-- 7. Lo que dice una persona -----------------------------------------------------------------
insert into public.supplier_dues (id, tenant_id, supplier_id, kind, reason, item, quantity, purchase_invoice_id, source) values
  (pg_temp.i('402'), pg_temp.t(), pg_temp.i('33'), 'goods', 'missing', 'Biela izquierda', 1, pg_temp.i('302'), 'chat');
select is(jsonb_array_length(public.supplier_due_close_v1(pg_temp.i('402'), 'arrived')->'dues'), 1, 'llegó');
select is(jsonb_array_length(public.supplier_due_close_v1(pg_temp.i('402'), 'open')->'dues'), 2, 'se puede deshacer');
select is((select concat_ws('|', state, settled_at is null, closed_by is null) from public.supplier_dues where id = pg_temp.i('402')), 'open|t|t', 'queda como estaba');
select throws_ok($$ select public.supplier_due_close_v1(pg_temp.i('402'), 'discounted') $$, '22023');

-- «No corresponde»: la nota que hizo el sistema se anula. Si se deshace, se hace de nuevo.
select pg_temp.compra('304', '33', '6004', 3, '[["Pedal", 5, 2000, "41"]]', 11900);
select pg_temp.dijo('404', '33', '304', 1190, 'price', 'te dejo $1.190 a favor');
select pg_temp.pasa();
select is(pg_temp.saldo('304'), 'paid|11900|0|1190|0|0|1190', 'tiene su nota');
select public.supplier_due_close_v1(pg_temp.i('404'), 'dropped');
select pg_temp.pasa();
select is(pg_temp.saldo('304'), 'paid|11900|0|0|0|0|0', 'no correspondía: la nota se anula y no vuelve');
select public.supplier_due_close_v1(pg_temp.i('404'), 'open');
select pg_temp.pasa();
select is(pg_temp.saldo('304'), 'paid|11900|0|1190|0|0|1190', 'se deshace y se hace de nuevo');

-- Ya lo descontaron, y el pedido viene en camino: se sabe al ingresarlo.
select pg_temp.pedido('104', 'P-4', 1, 30000, '[["C29", "CAMARA 29", 30, 1000, "41"]]', '33');
select is((select d->>'discounted' from jsonb_array_elements(public.supplier_due_close_v1(pg_temp.i('404'), 'discounted')->'dues') d where d->>'id' = pg_temp.i('404')::text), 'true', 'queda esperando esa compra');
select pg_temp.pasa();
select is(pg_temp.saldo('304'), 'paid|11900|0|1190|0|0|1190', 'mientras tanto no se toca');
update public.supplier_dues set discounted_at = now() - interval '1 hour' where id = pg_temp.i('404');
create temp table cuatro as select pg_temp.caja('104', '6005') as r;
insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), (r->'invoice'->>'id')::uuid, medio.id, 34000, now(), 'x' from medio, cuatro;
select pg_temp.pasa();
select is((select concat_ws('|', pi.balance::integer, pi.supplier_credit_received::integer) from public.purchase_invoices pi, cuatro where pi.id = (r->'invoice'->>'id')::uuid), '510|1190', 'se descuenta en la que llegó, aunque deba otra cosa');
select is((select concat_ws('|', state, settled_how) from public.supplier_dues where id = pg_temp.i('404')), 'settled|payment', 'y queda cerrada');

-- Vino descontado dentro de la factura: la compra quedó pagada entera, y la nota ya no va.
select pg_temp.compra('306', '33', '6006', 1, '[["Pedal", 5, 2000, "41"]]', 11900);
select pg_temp.dijo('406', '33', '306', 2000, 'price', 'te dejo 2 lucas a favor');
select pg_temp.pasa();
set local session_replication_role = replica;
update public.purchase_invoices pi set balance = 0 from cuatro where pi.id = (r->'invoice'->>'id')::uuid;
set local session_replication_role = origin;
select public.supplier_due_close_v1(pg_temp.i('406'), 'discounted');
select is(pg_temp.saldo('306'), 'paid|11900|0|0|0|0|0', 'sin una compra que deba, la nota se anula');
select is((select settled_how from public.supplier_dues where id = pg_temp.i('406')), 'invoice', 'y se sabe por qué');

-- No se sabía de qué compra era: es la que quedó debiendo justo eso.
insert into public.supplier_dues (id, tenant_id, supplier_id, kind, reason, amount, quote, said_at, source)
values (pg_temp.i('407'), pg_temp.t(), pg_temp.i('33'), 'money', 'freight', 900, 'te devuelvo el envío en la próxima', now() - interval '3 days', 'chat');
select pg_temp.compra('307', '33', '6007', 0, '[["Pedal", 5, 2000, "41"]]', 11000);
select pg_temp.pasa();
select is(pg_temp.saldo('307') || ' ' || pg_temp.notas('307'), 'paid|11000|0|0|0|0|900 756:144:interna:sola', 'la nota va en esa compra');
select is((select concat_ws('|', state, settled_how) from public.supplier_dues where id = pg_temp.i('407')), 'settled|invoice', 'y queda cerrada');

-- Dos deudas por la misma compra: se descuenta la que calza, y la otra sigue.
select pg_temp.compra('308', '33', '6008', 1, '[["Cámara aro 29", 10, 1000, "41"]]', 11900);
select set_config('app.supplier_overpayment', pg_temp.i('308')::text, true);
insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference) select pg_temp.t(), pg_temp.i('308'), medio.id, 500, now(), 'x' from medio;
select set_config('app.supplier_overpayment', '', true);
select pg_temp.pasa();
select pg_temp.dijo('408', '33', '308', 3570, 'missing', 'te descuento las 3 cámaras', '41', 3);
select pg_temp.pasa();
select is((select string_agg(concat_ws('|', source, reason, amount::integer), ' ' order by amount) from public.supplier_dues where purchase_invoice_id = pg_temp.i('308') and state = 'open') || ' ' || pg_temp.saldo('308'),
  'books|overpaid|500 chat|missing|3570 paid|12400|0|4070|0|0|3570', 'cada una por lo suyo');
select pg_temp.compra('309', '33', '6009', 0, '[["Cámara aro 29", 10, 1000, "41"]]', 8330);
select pg_temp.pasa();
select is(pg_temp.saldo('309') || ' ' || pg_temp.saldo('308'), 'paid|8330|0|0|3570|0|0 paid|12400|0|500|0|3570|3570', 'se descuenta la que calza');
select is((select string_agg(concat_ws('|', state, amount::integer), ' ' order by amount) from public.supplier_dues where purchase_invoice_id = pg_temp.i('308')), 'open|500 settled|3570', 'y la otra sigue');

-- 8. Pagado en línea: se cobra justo (20261229060000) --------------------------------------------
select pg_temp.pedido('105', 'P-5', 1, 10000, '[["C29", "CAMARA 29", 10, 1000, "41"]]');
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, counterparty_observed, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
values (pg_temp.i('54'), pg_temp.t(), pg_temp.i('50'), 'r4', 4, 'debit', 'TRASPASO A:MAYORISTA UNO', 'traspaso a mayorista uno', 'Mayorista Uno Internet', 12500, 899996, current_date, 1, 4, 4, repeat('4', 64));
insert into public.bank_reconciliation_row_decisions (tenant_id, import_id, row_id, disposition, decided_by, action_kind) values (pg_temp.t(), pg_temp.i('50'), pg_temp.i('54'), 'pending', pg_temp.i('91'), 'pending');
select is((public.supplier_order_box_v1(pg_temp.i('105'))->'paid'->>'amount')::numeric::integer, 12500, 'a un mayorista se le puede pagar una cifra parecida');
update public.supplier_orders set origin = 'portal', paid_at = ordered_at where id = pg_temp.i('105');
select is((public.supplier_order_box_v1(pg_temp.i('105'))->'paid'->>'amount')::numeric::integer, 11900, 'en línea, un cargo parecido es de otra compra');
-- Un vendedor anuló lo suyo después de cobrarlo.
insert into public.supplier_order_lines (tenant_id, order_id, line_no, description, quantity, unit_net, line_net) values (pg_temp.t(), pg_temp.i('105'), 2, 'GUANTES', 1, 5000, 5000);
select public.aliexpress_purchase_total_internal(pg_temp.i('105'));
delete from public.supplier_order_lines where order_id = pg_temp.i('105') and line_no = 2;
select public.aliexpress_purchase_total_internal(pg_temp.i('105'));
select is((select concat_ws('|', total_amount::integer, ordered_total::integer) from public.supplier_orders where id = pg_temp.i('105')), '10000|15000', 'la compra recuerda lo que se cobró');
select is((public.supplier_order_box_v1(pg_temp.i('105'))->'paid'->>'amount')::numeric::integer, 15000, 'y la caja lo dice');
create temp table cinco as select pg_temp.caja('105', '9005') as r;
select is((select concat_ws('|', pi.total::integer, pi.paid_amount::integer, pi.balance::integer, pi.supplier_credit_balance::integer) from public.purchase_invoices pi, cinco where pi.id = (r->'invoice'->>'id')::uuid),
  '10000|15000|0|5000', 'lo anulado queda a favor hasta que lo devuelva');

-- 9. Cada uno lo suyo --------------------------------------------------------------------------
select is((select count(*)::integer from public.purchase_invoices pi join public.journal_entries j on j.tenant_id = pi.tenant_id and j.status = 'posted'
            where pi.tenant_id = pg_temp.t() and j.total_debit <> j.total_credit), 0, 'ningún asiento quedó descuadrado');
select pg_temp.entra(pg_temp.i('92'));
select is(public.supplier_dues_v1()->'dues', '[]'::jsonb, 'otro taller no ve nada');
select throws_ok($$ select public.supplier_due_close_v1(pg_temp.i('402'), 'arrived') $$, 'P0002');
select pg_temp.entra(null);
select throws_ok($$ select public.supplier_dues_v1() $$, '42501');
select ok(not has_table_privilege('authenticated', 'public.supplier_dues', 'select') and not has_table_privilege('authenticated', 'public.supplier_credit_applications', 'select')
  and not has_function_privilege('authenticated', 'public.supplier_dues_settle_internal(uuid,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.supplier_due_close_internal(uuid,uuid,uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.purchase_credit_note_void_internal(uuid,uuid,uuid,text,text)', 'execute')
  and not has_function_privilege('service_role', 'public.purchase_credit_note_post_internal(uuid,uuid,uuid,jsonb,timestamptz,text,text,text,text,numeric)', 'execute'), 'las tablas y las piezas de adentro están cerradas');

select * from finish();
rollback;
