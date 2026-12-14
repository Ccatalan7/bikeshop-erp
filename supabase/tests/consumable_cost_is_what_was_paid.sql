-- El costo de un insumo sigue a su última compra (20261214210000). Datos
-- sintéticos, con rollback.
--   * El que se copió de la compra queda en lo pagado, con su descuento.
--   * Una compra nueva a otro precio lo mueve; una en borrador o anulada, no.
--   * Lo que se compra por paquete y la ficha guarda por unidad no se toca.
--   * Lo que una persona escribió a mano no se toca.
--   * Un producto con stock tiene su tarjeta: esta pasada no lo mira.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(13);

insert into public.tenants(id, shop_name) values
  ('c0580000-0000-4000-8000-000000000001', 'Costo de insumos'),
  ('c0580000-0000-4000-8000-000000000002', 'Otro taller');
insert into public.suppliers(id, tenant_id, name) values
  ('c0580000-0000-4000-8000-a00000000001', 'c0580000-0000-4000-8000-000000000001', 'Proveedor'),
  ('c0580000-0000-4000-8000-a00000000002', 'c0580000-0000-4000-8000-000000000002', 'Proveedor');

insert into public.products(
  id, tenant_id, name, sku, price, cost, product_type, purchase_treatment,
  is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity
) values
  ('c0580000-0000-4000-8000-0000000000a1', 'c0580000-0000-4000-8000-000000000001',
   'Patín Prueba', 'CI-A', 4000, 1674, 'product', 'workshop_consumable', false, false, false, true, 0, 0),
  ('c0580000-0000-4000-8000-0000000000b1', 'c0580000-0000-4000-8000-000000000001',
   'Cinta Prueba', 'CI-B', 10600, 4457, 'product', 'workshop_consumable', false, false, false, true, 0, 0),
  ('c0580000-0000-4000-8000-0000000000c1', 'c0580000-0000-4000-8000-000000000001',
   'Rayo Prueba (gruesa)', 'CI-C', 150, 32, 'product', 'workshop_consumable', false, false, false, true, 0, 0),
  ('c0580000-0000-4000-8000-0000000000d1', 'c0580000-0000-4000-8000-000000000001',
   'Patines Juego Prueba', 'CI-D', 12600, 5300, 'product', 'workshop_consumable', false, false, false, true, 0, 0),
  ('c0580000-0000-4000-8000-0000000000e1', 'c0580000-0000-4000-8000-000000000001',
   'Cadena Con Stock Prueba', 'CI-E', 9000, 2000, 'product', 'inventory', false, true, false, true, 0, 0),
  ('c0580000-0000-4000-8000-0000000000f1', 'c0580000-0000-4000-8000-000000000002',
   'Patín Ajeno', 'CI-F', 4000, 1674, 'product', 'workshop_consumable', false, false, false, true, 0, 0);

-- Una compra con su descuento global, en el estado pedido.
create function pg_temp.buy(
  p_id uuid, p_tenant uuid, p_number text, p_product uuid, p_quantity numeric,
  p_unit_cost numeric, p_subtotal numeric, p_date timestamptz, p_status text
) returns void language plpgsql as $$
begin
  insert into public.purchase_invoices(
    id, tenant_id, supplier_id, invoice_number, supplier_name, status, date,
    subtotal, net_amount, discount_amount, tax, iva_amount, total, balance,
    tax_treatment, items
  ) values (
    p_id, p_tenant,
    (select id from public.suppliers where tenant_id = p_tenant),
    p_number, 'Proveedor', 'draft', p_date,
    p_subtotal, p_subtotal, p_quantity * p_unit_cost - p_subtotal, 0, 0,
    p_subtotal, p_subtotal, 'no_tax',
    jsonb_build_array(jsonb_build_object(
      'line_id', p_number || '-1', 'product_id', p_product,
      'product_name', (select name from public.products where id = p_product),
      'product_sku', (select sku from public.products where id = p_product),
      'quantity', p_quantity, 'unit_cost', p_unit_cost, 'discount', 0,
      'purchase_treatment', 'workshop_consumable', 'is_service', false
    ))
  );
  if p_status <> 'draft' then
    update public.purchase_invoices
       set status = p_status,
           confirmed_date = case when p_status = 'confirmed' then p_date end
     where id = p_id;
  end if;
end;
$$;
create function pg_temp.cost(p_sku text) returns numeric language sql as $$
  select cost from public.products where sku = p_sku
$$;

select pg_temp.buy('c0580000-0000-4000-8000-100000000001', 'c0580000-0000-4000-8000-000000000001',
  'CI-1', 'c0580000-0000-4000-8000-0000000000a1', 30, 1674, 15060, now() - interval '60 days', 'confirmed');
select pg_temp.buy('c0580000-0000-4000-8000-100000000002', 'c0580000-0000-4000-8000-000000000001',
  'CI-2', 'c0580000-0000-4000-8000-0000000000b1', 1, 4457, 3544, now() - interval '50 days', 'confirmed');
select pg_temp.buy('c0580000-0000-4000-8000-100000000003', 'c0580000-0000-4000-8000-000000000001',
  'CI-3', 'c0580000-0000-4000-8000-0000000000b1', 2, 6221, 12442, now() - interval '10 days', 'confirmed');
select pg_temp.buy('c0580000-0000-4000-8000-100000000004', 'c0580000-0000-4000-8000-000000000001',
  'CI-4', 'c0580000-0000-4000-8000-0000000000b1', 2, 9000, 18000, now() - interval '1 day', 'draft');
select pg_temp.buy('c0580000-0000-4000-8000-100000000005', 'c0580000-0000-4000-8000-000000000001',
  'CI-5', 'c0580000-0000-4000-8000-0000000000c1', 1, 4590, 4361, now() - interval '20 days', 'confirmed');
select pg_temp.buy('c0580000-0000-4000-8000-100000000006', 'c0580000-0000-4000-8000-000000000001',
  'CI-6', 'c0580000-0000-4000-8000-0000000000d1', 8, 2650, 19200, now() - interval '20 days', 'confirmed');
select pg_temp.buy('c0580000-0000-4000-8000-100000000007', 'c0580000-0000-4000-8000-000000000001',
  'CI-7', 'c0580000-0000-4000-8000-0000000000e1', 4, 2000, 6000, now() - interval '20 days', 'confirmed');
select pg_temp.buy('c0580000-0000-4000-8000-100000000008', 'c0580000-0000-4000-8000-000000000002',
  'CI-8', 'c0580000-0000-4000-8000-0000000000f1', 30, 1674, 15060, now() - interval '60 days', 'confirmed');

select is(pg_temp.cost('CI-A'), 1674::numeric, 'al guardar la compra la ficha sigue igual: no se toca el guardado');
select is(
  private.consumable_cost_follows_purchase_v1('c0580000-0000-4000-8000-000000000001'), 2,
  'la pasada cambia sólo los dos que salieron de una compra');
select is(pg_temp.cost('CI-A'), 502::numeric, 'queda en lo pagado, con el descuento de la compra');
select is(pg_temp.cost('CI-B'), 6221::numeric, 'sigue a la última compra; la que está en borrador no cuenta');
select is(pg_temp.cost('CI-C'), 32::numeric, 'una gruesa comprada entera no pisa el costo de un rayo');
select is(pg_temp.cost('CI-D'), 5300::numeric, 'lo escrito a mano, que no es el de ninguna compra, se respeta');
select is(pg_temp.cost('CI-E'), 2000::numeric, 'un producto con stock no es de esta pasada');
select is(pg_temp.cost('CI-F'), 1674::numeric, 'otro taller no se toca');
select is(
  private.consumable_cost_follows_purchase_v1('c0580000-0000-4000-8000-000000000001'), 0,
  'una segunda pasada no cambia nada');

update public.products set cost = 600 where sku = 'CI-A';
select private.consumable_cost_follows_purchase_v1('c0580000-0000-4000-8000-000000000001');
select is(pg_temp.cost('CI-A'), 600::numeric, 'una corrección a mano queda');

update public.purchase_invoices set status = 'confirmed', confirmed_date = now()
 where id = 'c0580000-0000-4000-8000-100000000004';
select private.consumable_cost_follows_purchase_v1();
select is(pg_temp.cost('CI-B'), 9000::numeric, 'al confirmar la compra, la pasada siguiente la sigue');
select is(pg_temp.cost('CI-F'), 502::numeric, 'sin taller, pasa por todos');

select ok(
  not has_function_privilege('authenticated', 'private.consumable_cost_follows_purchase_v1(uuid)', 'execute')
  and not has_function_privilege('anon', 'private.consumable_cost_follows_purchase_v1(uuid)', 'execute'),
  'nadie la llama desde la app');

select * from finish();
rollback;
