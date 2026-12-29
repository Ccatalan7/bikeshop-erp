-- Una nota de crédito de compra baja lo que costó lo comprado (20261229230000, R-237).
--   * Un precio mal cobrado baja lo que costó cada unidad.
--   * Unidades que nunca llegaron: las que quedan cuestan lo mismo.
--   * Lo ya vendido lo lleva al costo de ventas el cierre, y la bodega calza con su cuenta.
--   * Anulada la nota, todo vuelve.
-- Por los comandos de siempre: comprar, recibir, vender, acreditar, anular. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ac0d0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name) values (pg_temp.k(1), 'Taller inventado');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.k(9), 'authenticated', 'authenticated', 'nota-costo@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role) values (pg_temp.k(9), pg_temp.k(1), 'admin');
update auth.users set raw_user_meta_data = jsonb_build_object('tenant_id', pg_temp.k(1)) where id = pg_temp.k(9);
select pg_temp.soy(9);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.k(10), pg_temp.k(1), 'Proveedor inventado');
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.k(1), 'enforce', now(), pg_temp.k(9))
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.purchase_credit_note_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.k(1), 'enforce', now(), pg_temp.k(9))
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity)
select pg_temp.k(20 + i), pg_temp.k(1), 'Pieza inventada ' || i, 'NC-' || i, 5000, 1000, 'product', 'inventory', false, true, false, true, 0, 0 from generate_series(1, 3) i;

-- Compra confirmada y recibida; pueden llegar menos de las que cobra.
create function pg_temp.compra(p_n integer, p_product integer, p_quantity numeric, p_cost numeric, p_days integer, p_arrive numeric default null) returns void language plpgsql as $$
declare v_net numeric := p_quantity * p_cost; v_at timestamptz := now() - make_interval(days => p_days);
begin
  insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, supplier_name, status, date, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, items)
  values (pg_temp.k(p_n), pg_temp.k(1), pg_temp.k(10), 'FC-' || p_n, 'Proveedor inventado', 'draft', v_at, v_net, v_net, round(v_net * 0.19), round(v_net * 0.19),
          v_net + round(v_net * 0.19), v_net + round(v_net * 0.19), 'tax_included',
          jsonb_build_array(jsonb_build_object('line_id', p_n || '-1', 'product_id', pg_temp.k(p_product), 'product_name', 'Pieza', 'product_sku', 'NC', 'quantity', p_quantity,
            'unit_cost', p_cost, 'discount', 0, 'purchase_treatment', 'inventory', 'is_service', false)));
  update public.purchase_invoices set status = 'confirmed', confirmed_date = v_at where id = pg_temp.k(p_n);
  perform public.create_purchase_goods_receipt(pg_temp.k(p_n), jsonb_build_array(jsonb_build_object('line_index', 0, 'accepted_quantity', coalesce(p_arrive, p_quantity))),
    v_at, 'GUIA-' || p_n, 'Bodega', null, 'recibe-' || p_n);
end $$;
create function pg_temp.vende(p_n integer, p_product integer, p_quantity integer, p_days integer) returns void language sql as $$
  insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, status, date, subtotal, net_amount, iva_amount, total, balance, tax_treatment, items)
  values (pg_temp.k(p_n), pg_temp.k(1), 'FV-' || p_n, 'Cliente inventado', 'confirmed', now() - make_interval(days => p_days), 5000 * p_quantity, 5000 * p_quantity, 0, 5000 * p_quantity, 5000 * p_quantity, 'no_tax',
          jsonb_build_array(jsonb_build_object('product_id', pg_temp.k(p_product), 'product_name', 'Pieza', 'product_sku', 'NC', 'quantity', p_quantity, 'unit_price', 5000, 'line_total', 5000 * p_quantity,
            'cost', 1000, 'purchase_treatment', 'inventory', 'is_service', false))) $$;
create function pg_temp.nota(p_n integer, p_net numeric, p_units integer, p_key text) returns uuid language sql as $$
  select (public.create_purchase_credit_note(pg_temp.k(p_n), jsonb_build_array(jsonb_build_object('line_index', 0, 'net_amount', p_net, 'tax_amount', round(p_net * 0.19),
    'disposition', 'financial_only', 'credited_quantity', p_units)), now(), 'price_adjustment', 'Lo dijo el proveedor', null, p_key) ->> 'purchase_credit_note_id')::uuid $$;
create function pg_temp.cuenta(p_code text) returns numeric language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.tenant_id = pg_temp.k(1) and l.account_code = p_code and e.status = 'posted' $$;
create function pg_temp.bodega() returns numeric language sql as $$
  select coalesce(sum(x.value_after), 0) from (select distinct on (l.root_product_id) l.value_after from public.product_cost_ledger l where l.tenant_id = pg_temp.k(1) order by l.root_product_id, l.seq desc) x $$;
create function pg_temp.costo(p_product integer) returns numeric language sql as $$ select p.cost from public.products p where p.id = pg_temp.k(p_product) $$;
-- Lo que separa a la bodega de su cuenta y nadie resuelve solo.
create function pg_temp.sin_explicar() returns text language sql as $$
  select string_agg(g.document_type || ' ' || round(g.gap), ', ' order by g.document_type) from private.inventory_account_gaps_v1(pg_temp.k(1)) g where not g.settles_alone and abs(g.gap) >= 1 $$;

-- 1. Un precio mal cobrado, con todo en la bodega -------------------------------------------
select pg_temp.compra(31, 21, 4, 1000, 20);
select is(array[pg_temp.costo(21), pg_temp.cuenta('1105'), pg_temp.bodega()], array[1000, 4000, 4000]::numeric[], 'cuatro a $1.000');
create temp table notas (n integer, id uuid);
insert into notas select 1, pg_temp.nota(31, 400, 0, 'una');
select is(array[pg_temp.costo(21), pg_temp.cuenta('1105'), pg_temp.bodega()], array[900, 3600, 3600]::numeric[], 'el proveedor devolvió $400: cada una costó $900, en la bodega y en su cuenta');
select is(pg_temp.sin_explicar(), null, 'y no queda nada sin explicar');

-- 2. La mitad ya se había vendido -------------------------------------------------------------
savepoint vendidas;
select pg_temp.vende(41, 21, 2, 5);
select is(array[pg_temp.cuenta('5100'), pg_temp.cuenta('1105')], array[1800, 1800]::numeric[], 'dos salen a $900');
insert into notas select 2, pg_temp.nota(31, 200, 0, 'dos');
select is(array[pg_temp.costo(21), pg_temp.bodega(), pg_temp.cuenta('1105')], array[850, 1700, 1600]::numeric[], 'otros $200: las que quedan bajan a $850, y la cuenta bajó por las cuatro');
select is(pg_temp.sin_explicar(), null, 'lo de las vendidas es sólo costo');
select private.settle_inventory_cost_v1(pg_temp.k(1));
select is(array[pg_temp.bodega(), pg_temp.cuenta('1105'), pg_temp.cuenta('5100')], array[1700, 1700, 1700]::numeric[], 'el cierre lo lleva al costo de ventas: dos a $850');
select is((private.settle_inventory_cost_v1(pg_temp.k(1)) ->> 'amount')::numeric, 0::numeric, 'una sola vez');
rollback to savepoint vendidas;

-- 3. Anular la nota ---------------------------------------------------------------------------
savepoint anular;
select public.void_purchase_credit_note((select id from notas where n = 1), 'Se registró por error', 'anula');
select is(array[pg_temp.costo(21), pg_temp.cuenta('1105'), pg_temp.bodega()], array[1000, 4000, 4000]::numeric[], 'vuelve a $1.000 cada una');
select is(pg_temp.sin_explicar(), null, 'sin restos');
rollback to savepoint anular;

-- 4. Unidades que nunca llegaron ------------------------------------------------------------------
select pg_temp.compra(32, 22, 8, 1000, 15, 6);
select is(array[pg_temp.costo(22), pg_temp.bodega() - 3600], array[1000, 6000]::numeric[], 'cobró ocho y llegaron seis');
insert into notas select 3, pg_temp.nota(32, 2000, 2, 'faltaron');
select is(array[pg_temp.costo(22), pg_temp.bodega() - 3600], array[1000, 6000]::numeric[], 'acreditó las dos: las seis siguen costando $1.000');

-- 5. La puesta en marcha ----------------------------------------------------------------------------
-- Lo que ese día se igualó entró al promedio: si cambia una compra anterior, cambia su costo.
select pg_temp.compra(33, 23, 2, 1000, 10);
set local session_replication_role = replica;
update public.products set inventory_qty = 4, stock_quantity = 4 where id = pg_temp.k(23);
set local session_replication_role = origin;
insert into public.stock_movements (tenant_id, product_id, type, movement_type, quantity, reference, notes, date, created_at, updated_at, source_document_type, source_document_id, stock_before, stock_after)
values (pg_temp.k(1), pg_temp.k(23), 'IN', 'ledger_reconciliation', 2, 'inventory_regularization:' || pg_temp.k(50), 'La tarjeta termina en el stock de la ficha', now(), now(), now(),
        'inventory_regularization', pg_temp.k(50), 2, 4);
insert into public.inventory_cost_settlements (tenant_id, document_type, document_id, settled_value) values (pg_temp.k(1), 'inventory_regularization', pg_temp.k(50), 2000);
select is((select string_agg(round(g.card_value) || ' ' || round(g.gap), '') from private.inventory_account_gaps_v1(pg_temp.k(1)) g where g.document_id = pg_temp.k(50)), '2000 0', 'dos unidades igualadas a $1.000, ya resueltas');
insert into notas select 4, pg_temp.nota(33, 200, 0, 'tras la puesta en marcha');
select is((select string_agg(round(g.card_value) || ' ' || round(g.gap) || ' ' || g.settles_alone, '') from private.inventory_account_gaps_v1(pg_temp.k(1)) g where g.document_id = pg_temp.k(50)), '1800 -200 true',
  'la nota las deja a $900: lo cierra la madrugada');
select is(pg_temp.sin_explicar(), null, 'y no queda como una diferencia sin explicar');
select is((select count(*)::integer from public.product_cost_ledger_failures f where f.tenant_id = pg_temp.k(1)), 0, 'ninguna tarjeta falló');

select * from finish();
rollback;
