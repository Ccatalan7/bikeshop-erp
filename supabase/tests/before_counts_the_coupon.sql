begin;
select plan(6);

-- «Antes», en AliExpress, cuenta el cupón que se usó al pie de esa compra (20261231237000). Todo inventado.

create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0d070000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name) values (pg_temp.k(1), 'Cupones');
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.k(31), pg_temp.k(1), 'AliExpress', 'https://www.aliexpress.com/', true), (pg_temp.k(32), pg_temp.k(1), 'Otro proveedor', 'https://otro.test/', true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_active)
select pg_temp.k(100 + n), pg_temp.k(1), 'Pieza ' || n, 'CUP-' || n, 8000, 1000, true from generate_series(1, 4) n;
insert into public.stock_needs (tenant_id, need_key, label, family) select pg_temp.k(1), 'pieza:' || n, 'Pieza ' || n, 'Frenos' from generate_series(1, 4) n;
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
select pg_temp.k(1), pg_temp.k(100 + v.n), 'pieza:' || v.n, 5, current_date - v.days, v.cost, pg_temp.k(31) from (values (1, 40, 1000), (2, 200, 4000), (3, 40, 2000), (4, 200, 3000)) v(n, days, cost);
set local session_replication_role = replica;
insert into public.supplier_variant_resolution_revisions (id, tenant_id, supplier_id, listing_id, variant_key, revision_number, state, resolution_kind, option_evidence_hash,
  option_pack_count, option_unit_class, pack_evidence_conflict, edge_set_hash, operation_id, request_fingerprint, decision_source, decision_evidence, decision_evidence_hash)
select pg_temp.k(200 + n), pg_temp.k(1), pg_temp.k(31), '100500000000010' || n, 'sku:' || n || n || n, 1, 'active', 'homogeneous', repeat('a', 64), 1, 'piece', false, repeat('b', 64),
       gen_random_uuid(), repeat('c', 64), 'operator_confirmed', '{}', repeat('d', 64) from generate_series(1, 4) n;
insert into public.supplier_variant_resolution_edges (tenant_id, revision_id, edge_ordinal, product_id, catalog_units_per_purchase, allocation_ratio, component_role)
select pg_temp.k(1), pg_temp.k(200 + n), 1, pg_temp.k(100 + n), case when n = 3 then 2 else 1 end, 1, 'homogeneous' from generate_series(1, 4) n;
-- La primera, con la publicación en su línea y 10 % de cupón al pie. La segunda, antigua: sólo la conoce la lista, con 20 %. La
-- tercera, con el cupón ya repartido en sus líneas. La cuarta, del mismo día que otra factura sin cupón.
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, items, subtotal, total, tax_treatment) values
  (pg_temp.k(41), pg_temp.k(1), 'AE-1', pg_temp.k(31), 'AliExpress', (current_date - 40)::timestamptz + interval '12 hours', 'paid', '[]', 900, 900, 'no_tax'),
  (pg_temp.k(42), pg_temp.k(1), 'AE-2', pg_temp.k(31), 'AliExpress', (current_date - 200)::timestamptz + interval '12 hours', 'received', '[]', 3200, 3200, 'no_tax'),
  (pg_temp.k(43), pg_temp.k(1), 'AE-3', pg_temp.k(31), 'AliExpress', (current_date - 40)::timestamptz + interval '12 hours', 'paid', '[]', 4000, 4000, 'no_tax'),
  (pg_temp.k(44), pg_temp.k(1), 'AE-4', pg_temp.k(31), 'AliExpress', (current_date - 200)::timestamptz + interval '12 hours', 'received', '[]', 1500, 1500, 'no_tax'),
  (pg_temp.k(45), pg_temp.k(1), 'AE-5', pg_temp.k(31), 'AliExpress', (current_date - 200)::timestamptz + interval '13 hours', 'received', '[]', 5000, 5000, 'no_tax');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, source_line_index, line_kind, product_id, line_nature, classification_status,
  description, quantity, unit_cost, discount_amount, net_amount, tax_rate, tax_amount, total_amount, currency_code, source_kind, source_item)
select pg_temp.k(1), pg_temp.k(v.f), 1, 0, 'item', pg_temp.k(v.p), 'inventory', 'classified', 'Pieza', v.q, v.unit, 0, v.q * v.unit, 0, 0, v.q * v.unit, 'CLP', 'legacy_json', v.item::jsonb
  from (values (41, 101, 1, 1000, '{"supplier_listing_id": "1005000000000101", "supplier_variant_key": "sku:111"}'), (42, 102, 1, 4000, '{}'),
               (43, 103, 2, 2000, '{"supplier_listing_id": "1005000000000103", "supplier_variant_key": "sku:333"}'), (44, 104, 1, 3000, '{}'), (45, 104, 1, 5000, '{}')) v(f, p, q, unit, item);
set local session_replication_role = origin;

create function pg_temp.antes(n integer) returns numeric language sql as $$
  select paid_unit from public.aliexpress_variants_internal(pg_temp.k(1)) where need_key = 'pieza:' || n $$;
select is(pg_temp.antes(1), 900.00, 'lo pagado por la línea, con el cupón del pie de su factura');
select is(pg_temp.antes(2), 3200.00, 'también lo que se compró antes de guardar la publicación');
select is(pg_temp.antes(3), 2000.00, 'un cupón ya repartido en las líneas no se resta otra vez');
select is(pg_temp.antes(4), 1500.00, 'con dos facturas el mismo día, la que tiene el precio que tomó la lista');
update public.purchase_invoices set subtotal = 899.96 where id = pg_temp.k(41);
select is(pg_temp.antes(1), 900.00, 'un redondeo al pie no es un cupón');
select is((select count(*)::integer from public.aliexpress_variants_internal(pg_temp.k(1))), 4, 'y siguen siendo las mismas variantes');

select * from finish();
rollback;
