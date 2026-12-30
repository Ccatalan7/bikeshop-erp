-- Una compra cuya mercadería ya entró no vuelve atrás sin sacarla antes (20261231203000).
--   * A borrador, a enviada ni anulada: lo dice en una línea, con los números de sus recepciones. Con una nota de
--     crédito vigente, tampoco.
--   * Sacarla y volver atrás es una sola operación: o sale todo y la compra vuelve, o no se mueve nada. Se anula lo que
--     la persona vio.
--   * Anular se puede aunque una parte ya se vendió: sale todo y la ficha queda bajo cero. Lo de una ficha unida sale
--     de la que quedó, y lo de una que después se convirtió en juego, de sus piezas.
--   * Una recepción anulada no mueve el costo promedio y sale a lo que entró: la bodega calza con su cuenta y no queda
--     nada sin explicar.
--   * Corregida y recibida de nuevo, el stock queda donde estaba y lo vendido toma el costo corregido.
--   * Se apaga por taller; apagada, el paso atrás igual queda anotado.
-- Por los comandos de siempre: comprar, recibir, vender, pagar, devolver, anular. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ac1d0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name) values (pg_temp.k(1), 'Taller inventado'), (pg_temp.k(2), 'Otro taller inventado');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.k(9), 'authenticated', 'authenticated', 'mercaderia-adentro@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role) values (pg_temp.k(9), pg_temp.k(1), 'admin');
update auth.users set raw_user_meta_data = jsonb_build_object('tenant_id', pg_temp.k(1)) where id = pg_temp.k(9);
select pg_temp.soy(9);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.k(10), pg_temp.k(1), 'Proveedor inventado');
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.k(1), 'enforce', now(), pg_temp.k(9))
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.purchase_credit_note_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.k(1), 'enforce', now(), pg_temp.k(9))
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity)
select pg_temp.k(20 + i), pg_temp.k(1), 'Pieza inventada ' || i, 'MA-' || i, 5000, 2000, 'product', 'inventory', false, true, false, true, 0, 0 from generate_series(1, 6) i;

create function pg_temp.lineas(p_products integer[], p_quantity integer, p_cost numeric) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('line_id', product || '-linea', 'product_id', pg_temp.k(product), 'product_name', 'Pieza', 'product_sku', 'MA', 'quantity', p_quantity,
    'unit_cost', p_cost, 'discount', 0, 'purchase_treatment', 'inventory', 'is_service', false) order by product) from unnest(p_products) product $$;
create function pg_temp.compra(p_n integer, p_products integer[], p_quantity integer, p_cost numeric) returns void language sql as $$
  insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, supplier_name, status, date, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, items)
  select pg_temp.k(p_n), pg_temp.k(1), pg_temp.k(10), 'MA-FC-' || p_n, 'Proveedor inventado', 'draft', now() - interval '10 days', x.net, x.net, 0, 0, x.net, x.net, 'no_tax', pg_temp.lineas(p_products, p_quantity, p_cost)
    from (select cardinality(p_products) * p_quantity * p_cost as net) x;
  update public.purchase_invoices set status = 'confirmed', confirmed_date = now() - interval '10 days' where id = pg_temp.k(p_n) $$;
-- Recibe [p_quantity] de cada línea y devuelve la recepción.
create function pg_temp.recibe(p_n integer, p_quantity integer, p_key text, p_days integer default 9) returns uuid language sql as $$
  select (public.create_purchase_goods_receipt(pg_temp.k(p_n),
    (select jsonb_agg(jsonb_build_object('line_index', i, 'accepted_quantity', p_quantity)) from generate_series(0, (select jsonb_array_length(items) from public.purchase_invoices where id = pg_temp.k(p_n)) - 1) i),
    now() - make_interval(days => p_days), null, null, null, p_key) ->> 'receipt_id')::uuid $$;
create function pg_temp.vende(p_n integer, p_product integer, p_quantity integer) returns void language sql as $$
  insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, status, date, subtotal, net_amount, iva_amount, total, balance, tax_treatment, items)
  values (pg_temp.k(p_n), pg_temp.k(1), 'MA-FV-' || p_n, 'Cliente inventado', 'confirmed', now() - interval '5 days', 5000 * p_quantity, 5000 * p_quantity, 0, 5000 * p_quantity, 5000 * p_quantity, 'no_tax',
          jsonb_build_array(jsonb_build_object('product_id', pg_temp.k(p_product), 'product_name', 'Pieza', 'product_sku', 'MA', 'quantity', p_quantity, 'unit_price', 5000, 'line_total', 5000 * p_quantity,
            'cost', 2000, 'purchase_treatment', 'inventory', 'is_service', false))) $$;
create function pg_temp.pasa(p_n integer, p_status text) returns void language sql as $$
  update public.purchase_invoices set status = p_status where id = pg_temp.k(p_n) $$;
create function pg_temp.numero(p_receipt uuid) returns text language sql as $$ select receipt_number from public.purchase_receipts where id = p_receipt $$;
create function pg_temp.estado(p_n integer) returns text language sql as $$ select status from public.purchase_invoices where id = pg_temp.k(p_n) $$;
create function pg_temp.stock(p_product integer) returns integer language sql as $$
  select case when inventory_qty = stock_quantity then inventory_qty else -999 end from public.products where id = pg_temp.k(p_product) $$;
create function pg_temp.suma(p_product integer) returns integer language sql as $$
  select coalesce(sum(case when type = 'IN' then abs(quantity) else -abs(quantity) end), 0)::integer from public.stock_movements where product_id = pg_temp.k(p_product) $$;
create function pg_temp.costo(p_product integer) returns numeric language sql as $$ select cost from public.products where id = pg_temp.k(p_product) $$;
create function pg_temp.cuenta(p_code text) returns numeric language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.tenant_id = pg_temp.k(1) and l.account_code = p_code and e.status = 'posted' $$;
create function pg_temp.bodega() returns numeric language sql as $$
  select coalesce(sum(x.value_after), 0) from (select distinct on (l.root_product_id) l.value_after from public.product_cost_ledger l where l.tenant_id = pg_temp.k(1) order by l.root_product_id, l.seq desc) x $$;
create function pg_temp.asientos(p_n integer) returns integer language sql as $$
  select count(*)::integer from public.journal_entries where tenant_id = pg_temp.k(1) and source_module = 'purchase_invoices' and source_reference = 'MA-FC-' || p_n and status = 'posted' $$;
-- Lo que lee la app del rechazo.
create function pg_temp.negativa(p_n integer, p_status text) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  perform pg_temp.pasa(p_n, p_status);
  return 'pasó';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return v_code || ' ' || coalesce(v_hint, '') || ' ' || v_message;
end $$;

-- Lo que separa a la bodega de su cuenta y nadie resuelve solo.
create function pg_temp.sin_explicar() returns text language sql as $$
  select string_agg(g.document_type || ' ' || round(g.gap), ', ' order by g.document_type) from private.inventory_account_gaps_v1(pg_temp.k(1)) g where not g.settles_alone and abs(g.gap) >= 1 $$;
create function pg_temp.vuelve(p_n integer, p_to text, p_receipts uuid[]) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  return (public.purchase_step_back_v1(pg_temp.k(p_n), p_to, p_receipts))::text;
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return v_code || ' ' || coalesce(v_hint, '') || ' ' || v_message;
end $$;
create temp table recibido (que text primary key, id uuid);
create function pg_temp.r(p_que text) returns uuid language sql as $$ select id from recibido where que = p_que $$;
savepoint limpio;

-- 1. Con la mercadería adentro no vuelve atrás ------------------------------------------------
select pg_temp.compra(31, array[21, 22], 10, 2000);
insert into recibido select 'una', pg_temp.recibe(31, 10, 'una');
select pg_temp.vende(41, 21, 8);
select is(array[pg_temp.stock(21), pg_temp.stock(22)], array[2, 10], 'entraron diez de cada una y salieron ocho de la primera');
select is(array[pg_temp.bodega(), pg_temp.cuenta('1105')], array[24000, 24000]::numeric[], 'la bodega vale lo que dice su cuenta');
select is(pg_temp.negativa(31, estado), '23514 purchase_receipt_still_posted La mercadería de esta compra ya entró: primero se anula su recepción (' || pg_temp.numero(pg_temp.r('una')) || ').', 'no pasa a ' || estado)
  from unnest(array['draft', 'sent', 'cancelled']) estado;
select is(pg_temp.estado(31) || ' ' || pg_temp.asientos(31), 'confirmed 1', 'sigue confirmada, con su asiento');

-- 2. Sacarla y volver atrás, en una sola operación ------------------------------------------------
select is(public.purchase_goods_inside_v1(pg_temp.k(31)) - 'receipts', '{"first": true, "below_zero": 1, "payments": []}'::jsonb, 'antes de sacarla dice cuántos quedan bajo cero');
select is((public.purchase_goods_inside_v1(pg_temp.k(31)) #> '{receipts,0}') - 'received_at', jsonb_build_object('id', pg_temp.r('una'), 'number', pg_temp.numero(pg_temp.r('una')), 'units', 20), 'y qué recepción es');
select is(pg_temp.vuelve(31, 'draft', '{}'), 'P0001 purchase_goods_changed Cambió lo que entró de esta compra.', 'sólo se saca lo que la persona vio');
select is(array[pg_temp.stock(21), pg_temp.stock(22)], array[2, 10], 'y si no calza no se mueve nada');
select is(pg_temp.vuelve(31, 'draft', array[pg_temp.r('una')])::jsonb, '{"status": "draft", "receipts": 1, "units": 20, "below_zero": 1, "payments": 0, "amount": 0, "replayed": false}'::jsonb, 'sale todo y vuelve a borrador');
select is(array[pg_temp.stock(21), pg_temp.stock(22)], array[-8, 0], 'las ocho vendidas quedan debiendo');
select is(array[pg_temp.suma(21), pg_temp.suma(22)], array[-8, 0], 'y los movimientos suman lo mismo');
select is(pg_temp.estado(31) || ' ' || pg_temp.asientos(31), 'draft 0', 'su asiento se va con ella');
select is((select void_reason from public.purchase_receipts where id = pg_temp.r('una')), 'La compra vuelve a borrador', 'la recepción queda anulada, con su motivo');
select is(array[pg_temp.bodega(), pg_temp.cuenta('1105')], array[-16000, -16000]::numeric[], 'la bodega y su cuenta quedan debiendo lo vendido');
select is(pg_temp.vuelve(31, 'draft', array[pg_temp.r('una')])::jsonb ->> 'replayed', 'true', 'pedirlo dos veces no saca dos veces');
select is(pg_temp.stock(21), -8, 'el stock no se movió de nuevo');

-- 3. Corregida y recibida de nuevo ------------------------------------------------------------
update public.purchase_invoices set items = pg_temp.lineas(array[21, 22], 10, 1800), subtotal = 36000, net_amount = 36000, total = 36000, balance = 36000 where id = pg_temp.k(31);
select pg_temp.pasa(31, 'confirmed');
insert into recibido select 'de nuevo', pg_temp.recibe(31, 10, 'de-nuevo', 0);
select is(array[pg_temp.stock(21), pg_temp.stock(22)], array[2, 10], 'el stock queda donde estaba: lo vendido no revive');
select is(array[pg_temp.costo(21), pg_temp.costo(22)], array[1800, 1800]::numeric[], 'cada una cuesta lo corregido');
select private.settle_inventory_cost_v1(pg_temp.k(1));
select is(array[pg_temp.bodega(), pg_temp.cuenta('1105'), pg_temp.cuenta('5100')], array[21600, 21600, 14400]::numeric[], 'tras el cierre, las doce que quedan y las ocho vendidas a $1.800');
select is(pg_temp.sin_explicar(), null, 'y no queda nada sin explicar');
rollback to savepoint limpio;

-- 4. Una más cara que el resto, con algo ya vendido ---------------------------------------------
-- Al promedio: dos a $1.000 y dos a $5.000 son $3.000 cada una. Sin la cara, la vendida costó $1.000.
select pg_temp.compra(31, array[21], 2, 1000), pg_temp.compra(32, array[21], 2, 5000);
insert into recibido select 'barata', pg_temp.recibe(31, 2, 'barata');
insert into recibido select 'cara', pg_temp.recibe(32, 2, 'cara', 8);
select pg_temp.vende(41, 21, 1);
select is(array[pg_temp.costo(21), pg_temp.cuenta('5100'), pg_temp.cuenta('1105')], array[3000, 3000, 9000]::numeric[], 'se vendió una a $3.000');
select is(pg_temp.vuelve(32, 'draft', array[pg_temp.r('cara')])::jsonb ->> 'status', 'draft', 'la cara vuelve a borrador');
select is(array[pg_temp.stock(21), pg_temp.costo(21)], array[1, 1000]::numeric[], 'queda una, a $1.000');
select is(pg_temp.sin_explicar(), null, 'lo que separa a la bodega de su cuenta es sólo costo de lo vendido');
select private.settle_inventory_cost_v1(pg_temp.k(1));
select is(array[pg_temp.bodega(), pg_temp.cuenta('1105'), pg_temp.cuenta('5100')], array[1000, 1000, 1000]::numeric[], 'tras el cierre, como si la cara no hubiera entrado');

-- 5. Recibida de nuevo con el día en que llegó, no cambia el costo de nada ------------------------------
select pg_temp.pasa(32, 'confirmed');
insert into recibido select 'cara otra vez', pg_temp.recibe(32, 2, 'cara-otra-vez', 8);
select private.settle_inventory_cost_v1(pg_temp.k(1));
select is(array[pg_temp.stock(21), pg_temp.costo(21), pg_temp.bodega(), pg_temp.cuenta('1105'), pg_temp.cuenta('5100')], array[3, 3000, 9000, 9000, 3000]::numeric[], 'todo vuelve a donde estaba');
select is(pg_temp.sin_explicar(), null, 'sin restos');
select is((select count(*)::integer from public.product_cost_ledger_failures where tenant_id = pg_temp.k(1)), 0, 'ninguna tarjeta falló');
rollback to savepoint limpio;

-- 5b. Recibida con fecha de mañana y anulada hoy: su salida va antes que su entrada, y sale a lo que entró.
select pg_temp.compra(31, array[21], 1, 1000), pg_temp.compra(32, array[21], 1, 5000);
insert into recibido select 'de siempre', pg_temp.recibe(31, 1, 'de-siempre');
insert into recibido select 'de mañana', pg_temp.recibe(32, 1, 'de-mañana', -1);
select is(pg_temp.vuelve(32, 'draft', array[pg_temp.r('de mañana')])::jsonb ->> 'status', 'draft', 'una con fecha de mañana vuelve igual');
select is(array[pg_temp.stock(21), pg_temp.costo(21), pg_temp.bodega(), pg_temp.cuenta('1105')], array[1, 1000, 1000, 1000]::numeric[], 'queda la de siempre, a lo suyo');
select is(pg_temp.sin_explicar(), null, 'sin nada que explicar');
rollback to savepoint limpio;

-- 5c. Entre que entró y se anuló, una compra de las antiguas entró y se deshizo.
select pg_temp.compra(31, array[21], 1, 1000), pg_temp.compra(32, array[21], 1, 9000);
insert into recibido select 'de siempre', pg_temp.recibe(31, 1, 'de-siempre', 12);
insert into recibido select 'la que se anula', pg_temp.recibe(32, 1, 'la-que-se-anula', 11);
update public.purchase_receipt_control_settings set control_mode = 'disabled' where tenant_id = pg_temp.k(1);
select pg_temp.compra(33, array[21], 1, 5000);
select pg_temp.pasa(33, 'received');
-- Entró una hora antes de deshacerse: en una sola transacción las dos llevarían la misma hora y se ordenarían al azar.
update public.stock_movements set created_at = created_at - interval '1 hour' where reference = 'purchase_invoice:' || pg_temp.k(33);
select pg_temp.pasa(33, 'confirmed');
update public.purchase_receipt_control_settings set control_mode = 'enforce' where tenant_id = pg_temp.k(1);
select is(pg_temp.vuelve(32, 'draft', array[pg_temp.r('la que se anula')])::jsonb ->> 'status', 'draft', 'la cara vuelve a borrador');
select is(array[pg_temp.stock(21), pg_temp.costo(21)], array[1, 1000]::numeric[], 'la que queda sigue costando $1.000');
rollback to savepoint limpio;

-- 5d. Con una nota de crédito vigente ---------------------------------------------------------------
select pg_temp.compra(31, array[21], 4, 1000);
insert into recibido select 'con nota', pg_temp.recibe(31, 4, 'con-nota');
create temp table nota as select (public.create_purchase_credit_note(pg_temp.k(31), jsonb_build_array(jsonb_build_object('line_index', 0, 'net_amount', 400, 'tax_amount', 0,
  'disposition', 'financial_only', 'credited_quantity', 0)), now(), 'price_adjustment', 'Cobró de más', null, 'nota') ->> 'purchase_credit_note_id')::uuid as id;
select is(pg_temp.vuelve(31, 'draft', array[pg_temp.r('con nota')]), '23514 purchase_credit_note_still_posted Esta compra tiene una nota de crédito vigente ('
  || (select credit_note_number from public.purchase_credit_notes where id = (select id from nota)) || '): primero se anula.', 'primero se anula la nota');
select is(pg_temp.stock(21) || ' ' || pg_temp.estado(31), '4 confirmed', 'y su mercadería no se movió');
select public.void_purchase_credit_note((select id from nota), 'Se registró por error', 'anula-nota') is not null as nota_anulada;
select is(pg_temp.vuelve(31, 'draft', array[pg_temp.r('con nota')])::jsonb ->> 'status', 'draft', 'anulada la nota, vuelve');
select is(array[pg_temp.bodega(), pg_temp.cuenta('1105')], array[0, 0]::numeric[], 'sin dejar nada en la cuenta');
rollback to savepoint limpio;

-- 6. Con dos entregas: las dos o ninguna --------------------------------------------------------
select pg_temp.compra(32, array[23], 10, 1000);
insert into recibido select 'primera', pg_temp.recibe(32, 6, 'primera', 8);
insert into recibido select 'segunda', pg_temp.recibe(32, 4, 'segunda', 7);
select is(pg_temp.negativa(32, 'draft'), '23514 purchase_receipt_still_posted La mercadería de esta compra ya entró: primero se anulan sus recepciones ('
            || pg_temp.numero(pg_temp.r('primera')) || ', ' || pg_temp.numero(pg_temp.r('segunda')) || ').', 'nombra las dos, en el orden en que llegaron');
select is((select string_agg(item ->> 'number', ' ' order by n) from jsonb_array_elements(public.purchase_goods_inside_v1(pg_temp.k(32)) -> 'receipts') with ordinality x(item, n)),
  pg_temp.numero(pg_temp.r('segunda')) || ' ' || pg_temp.numero(pg_temp.r('primera')), 'la ventana las muestra desde la última');
select is(pg_temp.vuelve(32, 'draft', array[pg_temp.r('segunda')]), 'P0001 purchase_goods_changed Cambió lo que entró de esta compra.', 'si vio una sola, no saca ninguna');
savepoint devuelta;
select public.create_purchase_supplier_return(pg_temp.r('primera'), jsonb_build_array(jsonb_build_object('receipt_line_id', (select id from public.purchase_receipt_lines where receipt_id = pg_temp.r('primera')), 'returned_quantity', 1)),
  now(), 'Vino fallada', null, null, 'devuelta') is not null as devuelta;
select alike(pg_temp.vuelve(32, 'draft', array[pg_temp.r('primera'), pg_temp.r('segunda')]), '%Void posted supplier returns%', 'con una devolución anotada la base no deja');
select is(pg_temp.estado(32) || ' ' || (select count(*) from public.purchase_receipts where purchase_invoice_id = pg_temp.k(32) and status = 'posted') || ' ' || pg_temp.stock(23), 'confirmed 2 9', 'y ninguna de las dos se movió');
rollback to savepoint devuelta;
select is(pg_temp.vuelve(32, 'sent', array[pg_temp.r('primera'), pg_temp.r('segunda')])::jsonb, '{"status": "sent", "receipts": 2, "units": 10, "below_zero": 0, "payments": 0, "amount": 0, "replayed": false}'::jsonb, 'salen las dos y vuelve a enviada');
select is(pg_temp.estado(32) || ' ' || pg_temp.stock(23), 'sent 0', 'sin nada adentro');

-- 7. De a una, como la app que ya está instalada ------------------------------------------------------
select pg_temp.compra(33, array[24], 3, 1000);
insert into recibido select 'suelta', pg_temp.recibe(33, 3, 'suelta');
select pg_temp.vende(42, 24, 2);
select is((public.void_purchase_goods_receipt(pg_temp.r('suelta'), 'Era de otra factura', 'anula-suelta') ->> 'below_zero')::integer, 1, 'anularla sola también dice cuántos quedan bajo cero');
select is(pg_temp.negativa(33, 'draft'), 'pasó', 'y sin nada adentro la compra vuelve como siempre');
rollback to savepoint limpio;

-- 8. Una pagada, y la de otro taller ----------------------------------------------------------------
select pg_temp.compra(33, array[24], 2, 1000);
insert into public.payment_methods (id, tenant_id, code, name, account_id, is_active)
select pg_temp.k(60), pg_temp.k(1), 'transfer', 'Transferencia', public.ensure_account(pg_temp.k(1), '1110', 'Banco', 'asset', 'currentAsset', 'Banco', null), true
 where not exists (select 1 from public.payment_methods where tenant_id = pg_temp.k(1));
insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference)
select pg_temp.k(1), pg_temp.k(33), (select id from public.payment_methods where tenant_id = pg_temp.k(1) order by code limit 1), 2000, now(), 'MA-P-33';
insert into recibido select 'pagada', pg_temp.recibe(33, 2, 'pagada');
select is(pg_temp.estado(33), 'paid', 'pagada y recibida');
select alike(pg_temp.negativa(33, 'cancelled'), '23514 purchase_receipt_still_posted %', 'tampoco se anula con su mercadería adentro');
select is(pg_temp.vuelve(33, 'draft', array[pg_temp.r('pagada')]), '23514 purchase_step_back_status Esta compra está pagada: primero se deshace su pago.', 'primero se deshace el pago');
select is(pg_temp.stock(24), 2, 'y su mercadería sigue adentro');
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, status, subtotal, net_amount, tax, total, balance, items) values (pg_temp.k(39), pg_temp.k(2), 'AJENA', 'Otro', 'draft', 0, 0, 0, 0, 0, '[]');
select is(pg_temp.vuelve(39, 'draft', '{}'), 'P0002  Esta compra ya no está.', 'la de otro taller no se ve');
select is(pg_temp.vuelve(33, 'cancelled', array[pg_temp.r('pagada')]), '22023  purchase_step_back_unknown_status', 'sólo a borrador o a enviada');

-- 9. Lo que se unió a otra ficha ---------------------------------------------------------------
select pg_temp.compra(34, array[25], 5, 1000);
insert into recibido select 'unida', pg_temp.recibe(34, 5, 'unida');
update public.products set merged_into_product_id = pg_temp.k(26), is_active = false where id = pg_temp.k(25);
-- Lo que tenía pasa a la que quedó, como cuando se unen, y ahí se venden tres.
select private.product_merge_transfer_v1(pg_temp.k(1), pg_temp.k(25), pg_temp.k(26), (select operation_id from public.purchase_receipts where id = pg_temp.r('unida')), 'product_merge:prueba', pg_temp.k(9));
select pg_temp.vende(42, 26, 3);
select is(array[pg_temp.stock(25), pg_temp.stock(26)], array[0, 2], 'la ficha que quedó tiene lo de las dos');
select is(pg_temp.vuelve(34, 'draft', array[pg_temp.r('unida')])::jsonb ->> 'below_zero', '1', 'la que queda bajo cero es la que quedó');
set constraints all immediate;
select is(array[pg_temp.stock(25), pg_temp.stock(26)], array[0, -3], 'y lo que sale, sale de ella');
set constraints all deferred;
rollback to savepoint limpio;

-- 10. Lo que después se convirtió en juego ---------------------------------------------------------
-- Cuatro a $2.000 pasan a cuatro de cada pieza a $1.000. Después se compra otra izquierda a $3.000 y se vende una derecha.
select pg_temp.compra(37, array[21], 4, 2000);
insert into recibido select 'juego', pg_temp.recibe(37, 4, 'juego');
select public.convert_product_to_set_v1(pg_temp.k(21), 'build_here', null, 'leftRight',
  '[{"label":"Izquierdo","name":"Pieza izquierda inventada","sku":"MA-I","quantity_in_set":1,"cost_ratio":0.5,"price":3000},
    {"label":"Derecho","name":"Pieza derecha inventada","sku":"MA-D","quantity_in_set":1,"cost_ratio":0.5,"price":3000}]'::jsonb, null, 'convierte') is not null as convertido;
create function pg_temp.pieza(p_sku text) returns uuid language sql as $$ select id from public.products where tenant_id = pg_temp.k(1) and sku = p_sku $$;
create function pg_temp.con_pieza(p_n integer, p_sku text, p_cost numeric) returns void language sql as $$
  update public.purchase_invoices set items = jsonb_set(jsonb_set(items, '{0,product_id}', to_jsonb(pg_temp.pieza(p_sku))), '{0,unit_cost}', to_jsonb(p_cost)) where id = pg_temp.k(p_n) $$;
select pg_temp.compra(38, array[22], 1, 3000);
select pg_temp.pasa(38, 'draft'), pg_temp.con_pieza(38, 'MA-I', 3000), pg_temp.pasa(38, 'confirmed');
insert into recibido select 'otra izquierda', pg_temp.recibe(38, 1, 'otra-izquierda', 0);
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, status, date, subtotal, net_amount, iva_amount, total, balance, tax_treatment, items)
values (pg_temp.k(43), pg_temp.k(1), 'MA-FV-43', 'Cliente inventado', 'confirmed', now(), 3000, 3000, 0, 3000, 3000, 'no_tax',
  jsonb_build_array(jsonb_build_object('product_id', pg_temp.pieza('MA-D'), 'product_name', 'Pieza', 'product_sku', 'MA-D', 'quantity', 1, 'unit_price', 3000, 'line_total', 3000, 'cost', 1000, 'purchase_treatment', 'inventory', 'is_service', false)));
create function pg_temp.piezas() returns text language sql as $$
  select string_agg(sku || ' ' || inventory_qty || ' a ' || round(cost), ', ' order by sku) from public.products where tenant_id = pg_temp.k(1) and sku in ('MA-I', 'MA-D') $$;
select is(pg_temp.piezas(), 'MA-D 3 a 1000, MA-I 5 a 1400', 'tres derechas a $1.000 y cinco izquierdas al promedio');
select is(pg_temp.vuelve(37, 'draft', array[pg_temp.r('juego')])::jsonb ->> 'below_zero', '1', 'cuenta la pieza que queda bajo cero');
select is(pg_temp.piezas() || ', juego ' || pg_temp.stock(21), 'MA-D -1 a 1000, MA-I 1 a 3000, juego 0', 'sale de las piezas, a lo que entró: queda la izquierda de $3.000');
rollback to savepoint limpio;

-- 11. El interruptor ---------------------------------------------------------------------------
select pg_temp.compra(35, array[22], 1, 1800), pg_temp.compra(36, array[22], 1, 1800), pg_temp.compra(37, array[22], 1, 1800);
insert into recibido select 'apagada', pg_temp.recibe(35, 1, 'apagada');
insert into recibido select 'sombra', pg_temp.recibe(36, 1, 'sombra');
insert into recibido select 'sin lineas', pg_temp.recibe(37, 1, 'sin-lineas');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(2), 'purchase_step_back_guard', 'off');
select alike(pg_temp.negativa(35, 'draft'), '23514 %', 'lo que apagó otro taller no la apaga aquí');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'purchase_step_back_guard', 'off');
select is(public.purchase_goods_inside_v1(pg_temp.k(35)) ->> 'first', 'false', 'apagada, la app tampoco lo exige');
select is(pg_temp.negativa(35, 'draft'), 'pasó', 'y la base deja pasar');
select is((select count(*)::integer from public.inventory_accounting_operations where tenant_id = pg_temp.k(1) and document_id = pg_temp.k(35) and old_status = 'confirmed' and new_status = 'draft'), 1,
  'el paso atrás queda anotado igual');
update public.company_settings set value = 'shadow' where tenant_id = pg_temp.k(1) and key = 'purchase_step_back_guard';
select is(pg_temp.negativa(36, 'draft'), 'pasó', 'en sombra también');
delete from public.company_settings where tenant_id = pg_temp.k(1) and key = 'purchase_step_back_guard';
update public.purchase_receipt_control_settings set control_mode = 'disabled' where tenant_id = pg_temp.k(1);
select is(public.purchase_goods_inside_v1(pg_temp.k(37)) ->> 'first', 'false', 'donde no se recibe por líneas no hay cómo anular: la app no lo exige');
select is(pg_temp.negativa(37, 'draft'), 'pasó', 'ni la base frena');
update public.purchase_receipt_control_settings set control_mode = 'enforce' where tenant_id = pg_temp.k(1);

-- 12. Lo que no tiene mercadería adentro sigue como siempre -----------------------------------------
select pg_temp.compra(38, array[22], 1, 1800);
select is(pg_temp.negativa(38, 'sent') || ', ' || pg_temp.negativa(38, 'draft') || ', ' || pg_temp.negativa(38, 'cancelled'), 'pasó, pasó, pasó', 'sin recibir, se mueve libre');
select is(string_agg(fn, ' ' order by fn), null, 'nadie llama desde afuera lo que es de adentro')
  from unnest(array['public.purchase_step_back_guard()', 'public.purchase_receipt_goods_internal(uuid,uuid)', 'public.purchase_step_back_guard_on_internal(uuid)']) fn
 where has_function_privilege('authenticated', fn, 'execute') or has_function_privilege('anon', fn, 'execute');
select is(has_function_privilege('anon', 'public.purchase_step_back_v1(uuid,text,uuid[],uuid[])', 'execute') or has_function_privilege('anon', 'public.purchase_goods_inside_v1(uuid)', 'execute'), false, 'sin entrar no se puede');

select * from finish();
rollback;
