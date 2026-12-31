-- Unir dos fichas cuando la que se archiva tiene guardado su paquete de AliExpress (20261231620000). Datos sintéticos, con rollback.
--   * Antes la unión se caía: ese paquete no se edita. Ahora queda como se confirmó y quien lo lee sigue a la que quedó:
--     la compra que entra sola, la lista de lo que hay que pedir y el carrito.
--   * La compra que lo usó se puede seguir tocando, y separar las fichas deja todo como estaba.
--   * Convertir una ficha en juego hace lo mismo.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select '9ac50000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('9ac50000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, timezone, is_active) values (pg_temp.t(), 'Taller Une', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.i('91'), 'authenticated', 'authenticated', 'une@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.i('91');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.i('91'), pg_temp.t(), 'admin', '{}', true);
select pg_temp.entra(null);
insert into public.suppliers (id, tenant_id, name, website, default_tax_treatment, is_active) values (pg_temp.i('51'), pg_temp.t(), 'AliExpress', 'https://www.aliexpress.com', 'no_tax', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values (pg_temp.t(), 'enforce', now(), pg_temp.i('91'))
on conflict (tenant_id) do update set control_mode = 'enforce';
select set_config('app.product_set_composition_writer', 'migration', true);
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity) values
  (pg_temp.i('11'), pg_temp.t(), 'Rodamiento Nuevo', 'UN-NUEVO', 8000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('12'), pg_temp.t(), 'Rodamiento de Siempre', 'UN-SIEMPRE', 3000, 1200, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('13'), pg_temp.t(), 'Freno Suelto', 'UN-FRENO', 9000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('14'), pg_temp.t(), 'Juego de Frenos', 'UN-JUEGO', 20000, 0, 'product', 'inventory', false, true, true, true, 0, 0);
select set_config('app.product_set_composition_writer', '', true);
insert into public.stock_needs (tenant_id, need_key, label, family) values (pg_temp.t(), 'rodamiento:163110', 'Rodamiento 163110', 'Ruedas');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.t(), pg_temp.i('11'), 'rodamiento:163110', 1, '2026-11-13', 1865, pg_temp.i('51')), (pg_temp.t(), pg_temp.i('12'), 'rodamiento:163110', 1, null, 1200, pg_temp.i('51'));

-- La compra: 3 paquetes de 2 rodamientos y un freno, cada uno con su paquete guardado.
select pg_temp.entra(pg_temp.i('91'));
create temporary table origen (n integer primary key, producto uuid, listing text, variant text, trae integer, packs integer, pesos bigint, saved jsonb) on commit drop;
insert into origen values (0, pg_temp.i('11'), '1005000000000201', 'sku:90201', 2, 3, 11190, null), (1, pg_temp.i('13'), '1005000000000202', 'sku:90202', 1, 1, 6000, null);
create function pg_temp.guarda(p origen) returns jsonb language plpgsql as $$
declare
  v_hash text := public.supplier_option_evidence_v1_hash((p).variant, (p).trae, 'piece', false);
  v_key text := 'une-' || (p).n;
  v_rule jsonb;
begin
  v_rule := public.remember_supplier_variant_resolution(gen_random_uuid(), pg_temp.i('51'), (p).listing, null, (p).variant, v_hash, (p).trae, 'piece', false, 'activate',
    case when (p).trae = 1 then 'single' else 'homogeneous' end,
    jsonb_build_array(jsonb_build_object('edge_ordinal', 1, 'product_id', (p).producto, 'catalog_units_per_purchase', (p).trae, 'allocation_ratio', 1, 'component_role', 'catalog_product')),
    null, null, 'administrative_correction', '{"actor_note": "dato inventado"}');
  return public.prepare_purchase_invoice_source_resolution(gen_random_uuid(), (v_rule ->> 'id')::uuid, v_key, (p).n, (p).packs, (p).pesos, 'CLP', array['PEDIDO-2'], 'Título ' || (p).n, null, (p).trae, 'pcs', false,
    jsonb_build_object('listing_id', (p).listing, 'variant_key', (p).variant, 'option_evidence_hash', v_hash, 'source_row_index', (p).n, 'source_document_date', '2026-11-13', 'source_line_key', v_key,
      'source_order_numbers', jsonb_build_array('PEDIDO-2'), 'source_title', 'Título ' || (p).n, 'selected_option', null, 'raw_pack_count', (p).trae, 'raw_unit_code', 'pcs', 'option_unit_class', 'piece',
      'pack_evidence_conflict', false, 'source_purchase_quantity', (p).packs, 'source_line_total_minor', (p).pesos, 'currency_code', 'CLP'));
end $$;
update origen set saved = pg_temp.guarda(origen);
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, prepayment_model, subtotal, net_amount, tax, iva_amount, total, discount_value, discount_amount,
  additional_costs, paid_amount, balance, tax_treatment, items)
select pg_temp.i('f1'), pg_temp.t(), 'AE-UNE', pg_temp.i('51'), 'AliExpress', '2026-11-13 03:00:00+00', 'draft', true, 17190, 17190, 0, 0, 17190, 0, 0, '[]', 0, 17190, 'no_tax',
  (select jsonb_agg(jsonb_build_object('supplier_resolution_application_id', saved ->> 'id', 'supplier_resolution_revision_id', saved ->> 'supplier_resolution_revision_id', 'source_line_key', saved ->> 'source_line_key',
     'supplier_resolution_edge_ordinal', 1, 'supplier_resolution_component_role', 'catalog_product', 'source_purchase_quantity', packs, 'catalog_units_per_purchase', trae, 'allocation_ratio', 1,
     'source_line_total_minor', pesos, 'allocated_line_total_minor', pesos, 'source_row_index', n, 'source_order_numbers', saved -> 'source_order_numbers', 'supplier_listing_id', listing,
     'supplier_variant_key', variant, 'option_evidence_hash', saved ->> 'option_evidence_hash', 'source_title', saved ->> 'source_title', 'selected_option', null, 'raw_pack_count', trae, 'raw_unit_code', 'pcs',
     'pack_evidence_conflict', false, 'source_snapshot', saved -> 'source_snapshot', 'product_id', producto, 'product_name', p.name, 'product_sku', p.sku, 'quantity', packs * trae,
     'unit_cost', pesos::numeric / (packs * trae), 'discount', 0, 'purchase_treatment', 'inventory') order by n)
     from origen join public.products p on p.id = origen.producto);
update public.purchase_invoices set status = 'confirmed', confirmed_date = '2026-11-13 12:00:00+00' where id = pg_temp.i('f1');
select public.create_purchase_goods_receipt(pg_temp.i('f1'), '[{"line_index":0,"accepted_quantity":6},{"line_index":1,"accepted_quantity":1}]', '2026-11-26 15:00:00+00', null, 'Bodega', null, 'une-1') is not null as recibida;
insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference)
select pg_temp.t(), pg_temp.i('f1'), m.id, 17190, '2026-11-13 12:00:00+00', 'AE-UNE' from public.payment_methods m
 where m.tenant_id = pg_temp.t() and m.is_active and m.usage_scope is distinct from 'inbound' order by (m.code = 'transfer') desc, m.code limit 1;
select is((select status from public.purchase_invoices where id = pg_temp.i('f1')), 'paid', 'la compra queda pagada');

create function pg_temp.paquete() returns text language sql as $$
  select md5(string_agg(e.id::text || e.product_id || e.catalog_units_per_purchase || r.edge_set_hash || r.state, ',' order by e.id))
    from public.supplier_variant_resolution_edges e join public.supplier_variant_resolution_revisions r on r.id = e.revision_id where e.tenant_id = pg_temp.t() $$;
create function pg_temp.carrito() returns jsonb language sql as $$
  select jsonb_build_object('product_id', c -> 'product_id', 'match', c -> 'match', 'pack_size', c -> 'pack_size', 'need_key', c -> 'need_key')
    from public.stock_cart_identify_v1('1005000000000201', 'sku:90201', 'Título cualquiera') c $$;
create function pg_temp.lista() returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_array(v.sku_id, v.units, v.product_id, v.paid_unit)) from public.aliexpress_variants_internal(pg_temp.t()) v where v.item_id = '1005000000000201' $$;
create temporary table antes on commit drop as select pg_temp.paquete() as paquete;

-- 1. Antes de unir ----------------------------------------------------------------------------------------------

select is(pg_temp.carrito(), jsonb_build_object('product_id', pg_temp.i('11'), 'match', 'purchase', 'pack_size', 2, 'need_key', 'rodamiento:163110'), 'el carrito reconoce la que se compró');
select is(pg_temp.lista(), jsonb_build_array(jsonb_build_array('90201', 2, pg_temp.i('11'), 1865.00)), 'y la lista sabe a cuánto salió cada una');

-- 2. Unida, y la que se archiva es la que tiene el paquete ------------------------------------------------------

select pg_temp.entra(null);
create temporary table unida (r jsonb) on commit drop;
select lives_ok($$insert into unida select private.merge_products_internal_v1(pg_temp.t(), null, pg_temp.i('12'), array[pg_temp.i('11')], 8000, null, 'une-rodamientos')$$, 'se unen');
select is((select jsonb_agg(jsonb_build_array(sku, stock_quantity, is_active) order by sku) from public.products where id in (pg_temp.i('11'), pg_temp.i('12'))),
  '[["UN-NUEVO", 0, false], ["UN-SIEMPRE", 6, true]]'::jsonb, 'los 6 pasan a la que queda');
select is(pg_temp.paquete(), (select paquete from antes), 'y el paquete guardado queda como se confirmó');
-- La lista de lo que hay que pedir se rehace sola y deja sólo la ficha viva.
delete from public.stock_need_products where tenant_id = pg_temp.t() and product_id = pg_temp.i('11');
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000201', '90201') -> 0 ->> 'product', pg_temp.i('12')::text, 'la compra que entra sola va a la que quedó');
select is(pg_temp.lista(), jsonb_build_array(jsonb_build_array('90201', 2, pg_temp.i('12'), 1865.00)), 'la lista también, con lo que se pagó entonces');
select pg_temp.entra(pg_temp.i('91'));
select is(pg_temp.carrito(), jsonb_build_object('product_id', pg_temp.i('12'), 'match', 'purchase', 'pack_size', 2, 'need_key', 'rodamiento:163110'), 'y el carrito');
select lives_ok($$update public.purchase_invoices set items = jsonb_set(items, '{0,description}', '"Se puede editar"') where id = pg_temp.i('f1')$$, 'la compra se puede seguir tocando');

-- 3. Separadas --------------------------------------------------------------------------------------------------

select pg_temp.entra(null);
select lives_ok($$select private.unmerge_products_internal_v1(pg_temp.t(), null, (select (r ->> 'merge_id')::uuid from unida), array[pg_temp.i('11')], 'dismiss', null, 'prueba', 'une-separa')$$, 'se separan');
select is((select jsonb_agg(jsonb_build_array(sku, stock_quantity, is_active) order by sku) from public.products where id in (pg_temp.i('11'), pg_temp.i('12'))),
  '[["UN-NUEVO", 6, true], ["UN-SIEMPRE", 0, true]]'::jsonb, 'cada una con lo suyo');
select is(pg_temp.paquete(), (select paquete from antes), 'el paquete, igual');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values (pg_temp.t(), pg_temp.i('11'), 'rodamiento:163110', 1, '2026-11-13', 1865, pg_temp.i('51'));
select pg_temp.entra(pg_temp.i('91'));
select is(pg_temp.carrito() ->> 'product_id', pg_temp.i('11')::text, 'y el carrito vuelve a la que se compró');

-- 4. Convertida en juego ----------------------------------------------------------------------------------------

select pg_temp.entra(null);
select is(private.product_set_join_identity_v1(pg_temp.t(), null, pg_temp.i('14'), pg_temp.i('13')) -> 'variant_edge_moves', '[]'::jsonb, 'una ficha con paquete pasa a ser un juego');
select is(pg_temp.paquete(), (select paquete from antes), 'sin tocar el paquete');
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000202', '90202') -> 0 ->> 'product', pg_temp.i('14')::text, 'y la próxima compra entra al juego');

select * from finish();
rollback;
