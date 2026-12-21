begin;
select no_plan();

-- 20261221030000: el stock parado se decide en un solo lugar. Todo sintético, mirado desde el
-- 16 de octubre de 2026.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b7b00000-0000-4000-8000-000000000001', 'Parado A', 'parado-a@example.invalid', 'America/Santiago', true),
  ('b7b00000-0000-4000-8000-000000000002', 'Parado B', 'parado-b@example.invalid', 'America/Santiago', true);

-- Los disparadores escriben stock y libro; aquí sólo importa lo que se lee.
set local session_replication_role = replica;

insert into public.product_categories (id, tenant_id, name, full_path, is_active) values
  ('b7b00000-0000-4000-8000-000000000101', 'b7b00000-0000-4000-8000-000000000001', 'Cadenas', 'Cadenas', true);

insert into public.products (id, tenant_id, name, sku, category, category_id, cost, inventory_qty, stock_quantity, track_stock, is_service,
  purchase_treatment, is_active, is_set, created_at, merged_into_product_id) values
  ('b7b00000-0000-4000-8000-000000000701', 'b7b00000-0000-4000-8000-000000000001', 'Parado', 'PAR-A', 'parts', 'b7b00000-0000-4000-8000-000000000101', 1000, 3, 3, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000702', 'b7b00000-0000-4000-8000-000000000001', 'Se vende', 'PAR-B', 'parts', null, 5000, 2, 2, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000703', 'b7b00000-0000-4000-8000-000000000001', 'Recién llegado', 'PAR-C', 'parts', null, 7000, 2, 2, true, false, 'inventory', true, false, '2026-09-20', null),
  ('b7b00000-0000-4000-8000-000000000704', 'b7b00000-0000-4000-8000-000000000001', 'Quedó de dos', 'PAR-D', 'parts', null, 9000, 1, 1, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000705', 'b7b00000-0000-4000-8000-000000000001', 'La que se unió', 'PAR-E', 'parts', null, 9000, 0, 0, true, false, 'inventory', false, false, '2024-10-01', 'b7b00000-0000-4000-8000-000000000704'),
  -- Salió del estante este año, pero nadie lo compró: se devolvió al proveedor, se ajustó contra
  -- el libro y se traspasó al unir dos fichas.
  ('b7b00000-0000-4000-8000-000000000706', 'b7b00000-0000-4000-8000-000000000001', 'Devuelto al proveedor', 'PAR-F', 'parts', null, 2000, 4, 4, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000707', 'b7b00000-0000-4000-8000-000000000001', 'Ajustado', 'PAR-G', 'parts', null, 500, 2, 2, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000708', 'b7b00000-0000-4000-8000-000000000001', 'Sin stock', 'PAR-H', 'parts', null, 500, 0, 0, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000709', 'b7b00000-0000-4000-8000-000000000001', 'Archivado', 'PAR-I', 'parts', null, 500, 5, 5, true, false, 'inventory', false, false, '2024-10-01', null),
  ('b7b00000-0000-4000-8000-000000000710', 'b7b00000-0000-4000-8000-000000000002', 'De otro taller', 'PAR-Z', 'parts', null, 100, 9, 9, true, false, 'inventory', true, false, '2024-10-01', null);
insert into public.stock_movements (tenant_id, product_id, movement_type, type, quantity, date, created_at) values
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000701', 'sale', 'OUT', -1, '2025-06-01', '2025-06-01'),
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000701', 'count_gain', 'IN', 1, '2026-10-01', '2026-10-01'),
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000702', 'sale', 'OUT', -1, '2026-07-01', '2026-07-01'),
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000705', 'sale', 'OUT', -1, '2026-09-01', '2026-09-01'),
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000706', 'purchase_invoice_reversal', 'OUT', -2, '2026-08-01', '2026-08-01'),
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000707', 'ledger_reconciliation', 'OUT', -1, '2026-09-01', '2026-09-01'),
  ('b7b00000-0000-4000-8000-000000000001', 'b7b00000-0000-4000-8000-000000000707', 'product_merge_transfer', 'OUT', -1, '2026-09-02', '2026-09-02');

select results_eq(
  $$select product_id, category_id, quantity, cost_value
      from public.idle_stock_internal('b7b00000-0000-4000-8000-000000000001', '2026-10-16 15:00-03') order by 1$$,
  $$values ('b7b00000-0000-4000-8000-000000000701'::uuid, 'b7b00000-0000-4000-8000-000000000101'::uuid, 3, 3000::numeric),
           ('b7b00000-0000-4000-8000-000000000706'::uuid, null::uuid, 4, 8000::numeric),
           ('b7b00000-0000-4000-8000-000000000707'::uuid, null::uuid, 2, 1000::numeric)$$,
  'parado es lo que no se vendió en un año: una devolución al proveedor, un ajuste o un traspaso no son una venta');

select is(
  (select count(*)::integer from public.idle_stock_internal('b7b00000-0000-4000-8000-000000000002', '2026-10-16 15:00-03')), 1,
  'cada taller ve sólo lo suyo');

-- El resultado y la memoria del negocio dan lo mismo, porque leen la misma regla.
select is(
  (select jsonb_build_object('n', result->'idleStockProducts', 'cost', result->'idleStockCost')
     from (select public.business_result_internal('b7b00000-0000-4000-8000-000000000001', 3, '2026-10-16 15:00-03') -> 'books' as result) r),
  '{"n": 3, "cost": 12000}'::jsonb,
  'el resultado del negocio cuenta las tres');

select is(
  (select body from public.shop_manual_facts_internal('b7b00000-0000-4000-8000-000000000001', '2026-10-16 15:00-03') where fact_key = 'parado'),
  null,
  'con menos de tres categorías la memoria no lo dice');

insert into public.product_categories (id, tenant_id, name, full_path, is_active) values
  ('b7b00000-0000-4000-8000-000000000102', 'b7b00000-0000-4000-8000-000000000001', 'Frenos', 'Frenos', true),
  ('b7b00000-0000-4000-8000-000000000103', 'b7b00000-0000-4000-8000-000000000001', 'Luces', 'Luces', true);
update public.products set category_id = 'b7b00000-0000-4000-8000-000000000102' where id = 'b7b00000-0000-4000-8000-000000000706';
update public.products set category_id = 'b7b00000-0000-4000-8000-000000000103' where id = 'b7b00000-0000-4000-8000-000000000707';

select is(
  (select body from public.shop_manual_facts_internal('b7b00000-0000-4000-8000-000000000001', '2026-10-16 15:00-03') where fact_key = 'parado'),
  E'Frenos: 1 producto, $8.000\nCadenas: 1 producto, $3.000\nLuces: 1 producto, $1.000',
  'la memoria del negocio nombra las mismas tres, con la misma plata');

select is(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosrc like '%public.idle_stock_internal(%'),
  array['business_result_internal', 'shop_manual_facts_internal'],
  'las dos leen la regla');

select is(
  (select count(*)::integer from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, 'public.idle_stock_internal(uuid, timestamptz)'::regprocedure, 'execute')),
  0, 'la regla es interna');

select * from finish();
rollback;
