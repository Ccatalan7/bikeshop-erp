-- Una compra que contó paquetes como unidades se corrige entera (20261231590000). Datos sintéticos, con rollback.
--   * Pastillas: 2 paquetes de 4 pares entraron como 2, en dos cajas. Rodamiento: 3 de 2 piezas entraron como 3.
--   * De las pastillas ya se vendieron 3: el stock quedó negativo y cada una salió a costo de paquete.
--   * Corregida: las unidades y el costo son los de verdad, lo pagado y el libro no se mueven, la próxima compra
--     ya lo sabe y ésta se puede seguir tocando. El cierre devuelve a la bodega lo cobrado de más.
--   * El origen guardado sigue cerrado para todo lo demás.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select '9ac40000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.otro() returns uuid language sql immutable as $$ select '9ac40000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.yo() returns uuid language sql immutable as $$ select '9ac40000-0000-4000-8000-000000000091'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('9ac40000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, is_active) values (pg_temp.t(), 'Taller Paquete', true), (pg_temp.otro(), 'Otro Taller', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.yo(), 'authenticated', 'authenticated', 'paquete@example.invalid', '', now(), '{}', '{}', now(), now()),
  (pg_temp.i('92'), 'authenticated', 'authenticated', 'otro-paquete@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in (pg_temp.yo(), pg_temp.i('92'));
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.yo(), pg_temp.t(), 'admin', true), (pg_temp.i('92'), pg_temp.otro(), 'admin', true);
select pg_temp.entra(null);
insert into public.suppliers (id, tenant_id, name, website, default_tax_treatment, is_active) values
  (pg_temp.i('51'), pg_temp.t(), 'AliExpress', 'https://www.aliexpress.com', 'no_tax', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.t(), 'enforce', now(), pg_temp.yo())
on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity) values
  (pg_temp.i('11'), pg_temp.t(), 'Pastillas Prueba', 'PQ-PAST', 12000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('12'), pg_temp.t(), 'Rodamiento Prueba', 'PQ-ROD', 8000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('13'), pg_temp.t(), 'Tee Prueba', 'PQ-TEE', 15000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('14'), pg_temp.t(), 'Caliper Delantero Prueba', 'PQ-CAL-D', 9000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('15'), pg_temp.t(), 'Caliper Trasero Prueba', 'PQ-CAL-T', 9000, 0, 'product', 'inventory', false, true, false, true, 0, 0);

-- Lo que dejó la revisión de la compra: cada paquete, una unidad.
select pg_temp.entra(pg_temp.yo());
create temporary table origen (n integer primary key, listing text, variant text, pack integer, unit text, clase text, packs numeric, pesos bigint, parts jsonb, saved jsonb) on commit drop;
insert into origen (n, listing, variant, pack, unit, clase, packs, pesos, parts) values
  (0, '1005000000000101', 'sku:90101', 4, 'pares', 'pair', 2, 8075, jsonb_build_array(jsonb_build_object('p', pg_temp.i('11'), 'r', 1, 'role', 'catalog_product'))),
  (1, '1005000000000102', 'sku:90102', 2, 'piezas', 'piece', 3, 11191, jsonb_build_array(jsonb_build_object('p', pg_temp.i('12'), 'r', 1, 'role', 'catalog_product'))),
  (3, '1005000000000103', 'sku:90103', null, null, 'unknown', 1, 9000, jsonb_build_array(jsonb_build_object('p', pg_temp.i('14'), 'r', 0.5, 'role', 'front'), jsonb_build_object('p', pg_temp.i('15'), 'r', 0.5, 'role', 'rear')));

create function pg_temp.huella(p origen) returns text language sql as $$
  select public.supplier_option_evidence_v1_hash((p).variant, (p).pack, (p).clase, false) $$;
create function pg_temp.guarda(p origen) returns jsonb language plpgsql as $$
declare
  v_rule jsonb;
  v_snapshot jsonb;
  v_key text := 'linea-' || (p).n;
begin
  v_rule := public.remember_supplier_variant_resolution(
    gen_random_uuid(), pg_temp.i('51'), (p).listing, null, (p).variant, pg_temp.huella(p), (p).pack, (p).clase, false, 'activate',
    case when jsonb_array_length((p).parts) = 1 then 'single' else 'composite' end,
    (select jsonb_agg(jsonb_build_object('edge_ordinal', x.n, 'product_id', x.v ->> 'p', 'catalog_units_per_purchase', 1,
              'allocation_ratio', (x.v ->> 'r')::numeric, 'component_role', x.v ->> 'role') order by x.n)
       from jsonb_array_elements((p).parts) with ordinality x(v, n)),
    null, null, 'operator_confirmed',
    jsonb_build_object('source_line_key', v_key, 'source_document_date', '2026-11-13', 'supplier_order_numbers', jsonb_build_array('PEDIDO-1'),
      'source_purchase_quantity', (p).packs, 'persisted_quantity', (p).packs, 'source_total_minor', (p).pesos, 'persisted_total_minor', (p).pesos,
      'currency_code', 'CLP', 'confirmation_surface', 'prueba'));
  v_snapshot := jsonb_build_object('listing_id', (p).listing, 'variant_key', (p).variant, 'option_evidence_hash', pg_temp.huella(p), 'source_row_index', (p).n,
    'source_document_date', '2026-11-13', 'source_line_key', v_key, 'source_order_numbers', jsonb_build_array('PEDIDO-1'), 'source_title', 'Título ' || (p).n,
    'selected_option', null, 'raw_pack_count', (p).pack, 'raw_unit_code', (p).unit, 'option_unit_class', (p).clase, 'pack_evidence_conflict', false,
    'source_purchase_quantity', (p).packs, 'source_line_total_minor', (p).pesos, 'currency_code', 'CLP');
  return public.prepare_purchase_invoice_source_resolution(gen_random_uuid(), (v_rule ->> 'id')::uuid, v_key, (p).n, (p).packs, (p).pesos, 'CLP',
    array['PEDIDO-1'], 'Título ' || (p).n, null, (p).pack, (p).unit, false, v_snapshot);
end $$;
update origen set saved = pg_temp.guarda(origen);

insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, prepayment_model, subtotal, net_amount, tax, iva_amount, total,
  discount_value, discount_amount, additional_costs, paid_amount, balance, tax_treatment, items)
select pg_temp.i('f1'), pg_temp.t(), 'AE-PRUEBA', pg_temp.i('51'), 'AliExpress', '2026-11-13 03:00:00+00', 'draft', true, 33266, 33266, 0, 0, 33266, 0, 0, '[]', 0, 33266, 'no_tax',
  (select jsonb_agg(linea.item order by linea.orden) from (
     select origen.n * 10 + (c ->> 'edge_ordinal')::integer as orden, jsonb_build_object(
       'supplier_resolution_application_id', saved ->> 'id', 'supplier_resolution_revision_id', saved ->> 'supplier_resolution_revision_id',
       'source_line_key', saved ->> 'source_line_key', 'supplier_resolution_edge_ordinal', (c ->> 'edge_ordinal')::integer,
       'supplier_resolution_component_role', c ->> 'component_role', 'source_purchase_quantity', packs,
       'catalog_units_per_purchase', (c ->> 'catalog_units_per_purchase')::integer, 'allocation_ratio', (c ->> 'allocation_ratio')::numeric,
       'source_line_total_minor', pesos, 'allocated_line_total_minor', (c ->> 'allocated_line_total_minor')::bigint, 'source_row_index', n,
       'source_order_numbers', saved -> 'source_order_numbers', 'supplier_listing_id', listing, 'supplier_variant_key', variant,
       'option_evidence_hash', saved ->> 'option_evidence_hash', 'source_title', saved ->> 'source_title', 'selected_option', null,
       'raw_pack_count', origen.pack, 'raw_unit_code', origen.unit, 'pack_evidence_conflict', false, 'source_snapshot', saved -> 'source_snapshot',
       'product_id', c ->> 'product_id', 'product_name', product.name, 'product_sku', product.sku, 'quantity', packs,
       'unit_cost', (c ->> 'allocated_line_total_minor')::numeric / packs, 'discount', 0, 'purchase_treatment', 'inventory') as item
       from origen cross join lateral jsonb_array_elements(saved -> 'components') c join public.products product on product.id = (c ->> 'product_id')::uuid
     union all
     select 20, jsonb_build_object('product_id', pg_temp.i('13'), 'product_name', 'Tee Prueba', 'product_sku', 'PQ-TEE', 'quantity', 1, 'unit_cost', 5000, 'discount', 0,
       'purchase_treatment', 'inventory')) linea);
update public.purchase_invoices set status = 'confirmed', confirmed_date = '2026-11-13 12:00:00+00' where id = pg_temp.i('f1');

-- Llegó en dos cajas: en la primera, un paquete de pastillas y todo lo demás.
create temporary table cajas on commit drop as
select public.create_purchase_goods_receipt(pg_temp.i('f1'), '[{"line_index":0,"accepted_quantity":1},{"line_index":1,"accepted_quantity":3},{"line_index":2,"accepted_quantity":1},{"line_index":3,"accepted_quantity":1},{"line_index":4,"accepted_quantity":1}]',
  '2026-11-26 15:00:00+00', null, 'Bodega', null, 'caja-1') as una,
  null::jsonb as dos;
update cajas set dos = public.create_purchase_goods_receipt(pg_temp.i('f1'), '[{"line_index":0,"accepted_quantity":1}]', '2026-12-02 15:00:00+00', null, 'Bodega', null, 'caja-2');
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, status, date, subtotal, net_amount, iva_amount, total, balance, tax_treatment, items) values
  (pg_temp.i('a1'), pg_temp.t(), 'FV-PAST', 'Cliente Prueba', 'confirmed', '2026-12-07 15:00:00+00', 30000, 30000, 0, 30000, 30000, 'no_tax',
   jsonb_build_array(jsonb_build_object('product_id', pg_temp.i('11'), 'product_name', 'Pastillas Prueba', 'product_sku', 'PQ-PAST', 'quantity', 3, 'unit_price', 10000, 'line_total', 30000,
     'cost', 4037.5, 'purchase_treatment', 'inventory', 'is_service', false)));
select private.settle_inventory_cost_v1(pg_temp.t()) is not null as cierre_de_la_noche_anterior;

create function pg_temp.stock() returns integer[] language sql as $$
  select array_agg(p.stock_quantity order by p.sku) from public.products p where p.tenant_id = pg_temp.t() and p.stock_quantity = p.inventory_qty $$;
create function pg_temp.costo(p_id uuid) returns numeric language sql as $$ select cost from public.products where id = p_id $$;
create function pg_temp.cuenta(p_code text) returns numeric language sql as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.tenant_id = pg_temp.t() and l.account_code = p_code and e.status = 'posted' $$;
create function pg_temp.libro() returns jsonb language sql as $$
  select jsonb_build_array((select count(*) from public.journal_entries where tenant_id = pg_temp.t()), sum(l.debit_amount), sum(l.credit_amount),
           (select jsonb_build_array(total, subtotal, paid_amount, balance, status) from public.purchase_invoices where id = pg_temp.i('f1')))
    from public.journal_lines l where l.tenant_id = pg_temp.t() $$;
create function pg_temp.corrige(p_lines jsonb, p_key text default 'corrige-1', p_tenant uuid default pg_temp.t(), p_who uuid default pg_temp.yo()) returns jsonb language sql as $$
  select private.correct_purchase_pack_v1(p_tenant, p_who, pg_temp.i('f1'), p_lines, 'Se ingresó contando los paquetes.', p_key) $$;

-- 1. Como quedó, contando paquetes ------------------------------------------------------------------------------

select is(pg_temp.stock(), array[1, 1, -1, 3, 1], 'las pastillas dicen −1: se vendieron 3 y entraron 2');
select is(pg_temp.costo(pg_temp.i('11')), 4037.50, 'y cada par cuesta lo del paquete');
create temporary table antes on commit drop as select pg_temp.libro() as libro, pg_temp.cuenta('1105') as bodega, pg_temp.cuenta('5100') as vendido;
select throws_ok($$update public.purchase_invoices set items = jsonb_set(items, '{0,quantity}', '8') where id = pg_temp.i('f1')$$, '23514', null,
  'subir la cantidad sola no se puede: la línea guarda de qué paquete salió');

-- 2. Lo que no se puede -----------------------------------------------------------------------------------------

select pg_temp.entra(null);
select throws_ok($$select pg_temp.corrige('[{"line_index":2,"units_per_pack":4}]')$$, '22023', 'purchase_pack_unknown', 'una línea que no salió de un paquete no se adivina');
select throws_ok($$select pg_temp.corrige('[{"line_index":3,"units_per_pack":2}]')$$, '22023', 'purchase_pack_of_several', 'un juego de dos productos no se corrige así');
select throws_ok($$select pg_temp.corrige('[{"line_index":9,"units_per_pack":2}]')$$, '22023', 'purchase_pack_invalid', 'ni una línea que no existe');
select throws_ok($$select pg_temp.corrige('[{"line_index":0,"units_per_pack":0}]')$$, '22023', 'purchase_pack_invalid', 'ni un paquete vacío');
select throws_ok($$select pg_temp.corrige('[{"line_index":0,"units_per_pack":4}]', 'x', pg_temp.otro(), pg_temp.i('92'))$$, 'P0002', 'purchase_pack_not_found', 'otro taller no la ve');
select throws_ok($$select pg_temp.corrige('[{"line_index":0,"units_per_pack":4}]', 'x', pg_temp.t(), pg_temp.i('92'))$$, '42501', 'purchase_pack_not_allowed', 'ni con una cuenta que no es del taller');
select throws_ok($$select pg_temp.corrige('[{"line_index":0,"units_per_pack":4},{"line_index":3,"units_per_pack":2}]')$$, '22023', 'purchase_pack_of_several', 'si una no se puede, no queda ninguna');
select is(jsonb_build_array(pg_temp.libro(), pg_temp.stock()), jsonb_build_array((select libro from antes), array[1, 1, -1, 3, 1]), 'y todo sigue como estaba');
select is((select count(*)::integer from public.supplier_variant_resolution_corrections where tenant_id = pg_temp.t()), 0, 'sin corregir ninguna resolución');

-- 3. Corregida --------------------------------------------------------------------------------------------------

create temporary table hecha on commit drop as select pg_temp.corrige('[{"line_index":0,"units_per_pack":4},{"line_index":1,"units_per_pack":2}]') as r;
select is((select jsonb_agg(l - array['product_id', 'revision_id'] order by l -> 'line_index') from hecha, jsonb_array_elements(r -> 'lines') l),
  '[{"line_index":0,"packs":2,"units_per_pack_before":1,"units_per_pack":4,"quantity_before":2,"quantity":8},
    {"line_index":1,"packs":3,"units_per_pack_before":1,"units_per_pack":2,"quantity_before":3,"quantity":6}]'::jsonb, 'dice qué cambió');
select is(pg_temp.stock(), array[1, 1, 5, 6, 1], 'hay 5 pares y 6 rodamientos; lo demás no se movió');
select is(array[pg_temp.costo(pg_temp.i('11')), pg_temp.costo(pg_temp.i('12')), pg_temp.costo(pg_temp.i('13'))], array[1009.38, 1865.17, 5000.00], 'cada una cuesta lo suyo');
select is(pg_temp.libro(), (select libro from antes), 'lo pagado y los asientos son los mismos');
select is((select jsonb_agg(jsonb_build_array(quantity, net_amount) order by line_number) from public.purchase_invoice_lines where purchase_invoice_id = pg_temp.i('f1')),
  '[[8.0000, 8075.00], [6.0000, 11191.00], [1.0000, 5000.00], [1.0000, 4500.00], [1.0000, 4500.00]]'::jsonb, 'cada línea vale los mismos pesos');

-- Cada caja recibió lo suyo, con su fecha.
select is((select jsonb_agg(jsonb_build_array(x -> 'completes', x -> 'receipt') order by x ->> 'completes') from hecha, jsonb_array_elements(r -> 'receipts') x),
  (select jsonb_build_array(jsonb_build_array(una -> 'receipt_number', (select receipt_number from public.purchase_receipts where idempotency_key = 'corrige-1:' || (una ->> 'receipt_number'))),
                            jsonb_build_array(dos -> 'receipt_number', (select receipt_number from public.purchase_receipts where idempotency_key = 'corrige-1:' || (dos ->> 'receipt_number')))) from cajas),
  'una recepción completa a cada una');
select is((select jsonb_agg(jsonb_build_array(to_char(r.received_at at time zone 'UTC', 'MM-DD'), l.source_line_index, l.accepted_quantity, l.remaining_quantity) order by r.received_at, l.source_line_index)
             from public.purchase_receipts r join public.purchase_receipt_lines l on l.receipt_id = r.id where r.idempotency_key like 'corrige-1:%'),
  '[["11-26", 0, 3, 3], ["11-26", 1, 3, 0], ["12-02", 0, 3, 0]]'::jsonb, 'con la fecha en que llegó y lo que faltaba');

-- La próxima compra, y ésta.
select is((select jsonb_agg(jsonb_build_array(r.revision_number, r.state, r.resolution_kind, e.catalog_units_per_purchase, r.decision_source) order by r.listing_id, r.revision_number)
             from public.supplier_variant_resolution_revisions r join public.supplier_variant_resolution_edges e on e.revision_id = r.id where r.tenant_id = pg_temp.t() and r.listing_id <> '1005000000000103'),
  '[[1,"superseded","single",1,"operator_confirmed"],[2,"active","homogeneous",4,"administrative_correction"],
    [1,"superseded","single",1,"operator_confirmed"],[2,"active","homogeneous",2,"administrative_correction"]]'::jsonb, 'la de antes queda reemplazada, con lo que decía');
select is((select array_agg(c.reason || ' ' || c.correction_action) from public.supplier_variant_resolution_corrections c where c.tenant_id = pg_temp.t()),
  array['Se ingresó contando los paquetes. correction', 'Se ingresó contando los paquetes. correction'], 'con su motivo');
select is((select jsonb_agg(p -> 'units') from jsonb_array_elements(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000101', '90101')) p), '[4]'::jsonb, 'la próxima compra ya sabe que trae 4');
select pg_temp.entra(pg_temp.yo());
select is((public.resolve_supplier_variant_resolution(pg_temp.i('51'), '1005000000000101', null, 'sku:90101', pg_temp.huella((select o from origen o where n = 0)), 4, 'pair', false)) ->> 'status',
  'resolved', 'y su huella calza');
select is((select count(*)::integer from public.purchase_invoice_source_resolutions s join public.purchase_invoice_source_components c on c.source_resolution_id = s.id
             join public.supplier_variant_resolution_edges e on e.id = c.revision_edge_id and e.revision_id = s.supplier_resolution_revision_id
             join public.supplier_variant_resolution_revisions r on r.id = s.supplier_resolution_revision_id and r.edge_set_hash = s.edge_set_hash
            where s.purchase_invoice_id = pg_temp.i('f1') and c.catalog_units_per_purchase = e.catalog_units_per_purchase
              and c.resolved_quantity = s.source_purchase_quantity * e.catalog_units_per_purchase), 4, 'el origen de cada línea calza con su resolución');
select lives_ok($$update public.purchase_invoices set items = jsonb_set(items, '{0,description}', '"Se puede seguir editando"'), notes = 'ok' where id = pg_temp.i('f1')$$, 'la compra se puede seguir tocando');
select is(pg_temp.stock(), array[1, 1, 5, 6, 1], 'y tocarla no mueve el stock');

-- El cierre devuelve a la bodega lo que se cobró de más: 3 pares a 4.037,5 eran a 1.009,375.
select pg_temp.entra(null);
create temporary table cierre on commit drop as select private.settle_inventory_cost_v1(pg_temp.t()) as r;
select is((select round((r ->> 'amount')::numeric) from cierre), 9084::numeric, 'el cierre lleva la diferencia de lo ya vendido');
select is(array[round(pg_temp.cuenta('1105') - bodega), round(pg_temp.cuenta('5100') - vendido)], array[9084, -9084]::numeric[], 'de costo de ventas a la bodega') from antes;
select is((select count(*)::integer from private.inventory_account_gaps_v1(pg_temp.t()) where abs(gap) >= 1), 0, 'y no queda ninguna diferencia');
select is((select count(*)::integer from public.product_cost_ledger_failures where tenant_id = pg_temp.t()), 0, 'sin tarjetas de costo caídas');

-- 4. Otra vez, y hacia abajo ------------------------------------------------------------------------------------

select is(pg_temp.corrige('[{"line_index":0,"units_per_pack":4},{"line_index":1,"units_per_pack":2}]', 'corrige-2') - 'purchase_invoice_id', '{"lines": [], "receipts": []}'::jsonb, 'repetirla no hace nada');
select is(pg_temp.stock(), array[1, 1, 5, 6, 1], 'ni suma stock');
select throws_ok($$select pg_temp.corrige('[{"line_index":0,"units_per_pack":2}]', 'corrige-3')$$, '22023', 'purchase_pack_brings_less', 'a menos no: eso se corrige anulando la recepción');

-- 5. El origen guardado sigue cerrado ---------------------------------------------------------------------------

select throws_ok($$update public.purchase_invoice_source_components set catalog_units_per_purchase = 10, resolved_quantity = 20 where tenant_id = pg_temp.t()$$, '55000', null, 'nadie lo edita por su lado');
select throws_ok($$delete from public.purchase_invoice_source_resolutions where tenant_id = pg_temp.t()$$, '55000', null, 'ni lo borra');
select set_config('app.supplier_resolution_write_guard', txid_current()::text, true);
select throws_ok($$update public.purchase_invoice_source_components set catalog_units_per_purchase = 10, resolved_quantity = 20 where tenant_id = pg_temp.t()$$, '55000', null, 'ni diciendo algo que su resolución no dice');
select throws_ok($$update public.purchase_invoice_source_resolutions s set supplier_resolution_revision_id = r.id, edge_set_hash = r.edge_set_hash
    from public.supplier_variant_resolution_revisions r where s.tenant_id = pg_temp.t() and s.supplier_listing_id = '1005000000000101'
     and r.tenant_id = pg_temp.t() and r.listing_id = '1005000000000102' and r.state = 'active'$$, '55000', null, 'ni pasando a la de otra variante');
select throws_ok($$update public.purchase_invoice_source_resolutions s set supplier_resolution_revision_id = r.id, edge_set_hash = r.edge_set_hash
    from public.supplier_variant_resolution_revisions r where s.tenant_id = pg_temp.t() and s.supplier_listing_id = '1005000000000101'
     and r.tenant_id = pg_temp.t() and r.listing_id = '1005000000000101' and r.state = 'superseded'$$, '55000', null, 'ni volviendo a la reemplazada');
select throws_ok($$update public.purchase_invoice_source_resolutions set source_title = 'Otro título' where tenant_id = pg_temp.t()$$, '55000', null, 'ni cambiando lo que dijo el proveedor');
select set_config('app.supplier_resolution_write_guard', '', true);
select ok(not has_function_privilege('authenticated', 'private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text)', 'execute')
      and not has_function_privilege('service_role', 'private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text)', 'execute')
      and not has_function_privilege('anon', 'private.correct_purchase_pack_v1(uuid, uuid, uuid, jsonb, text, text)', 'execute'), 'y la corrección no se llama desde afuera');

select * from finish();
rollback;
