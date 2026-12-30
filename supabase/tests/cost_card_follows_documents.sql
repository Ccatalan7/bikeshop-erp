-- La tarjeta de costo y la cuenta Inventarios salen del mismo documento
-- (20261214130000). Datos sintéticos, con rollback. Compras, recepciones y
-- ventas por sus caminos de siempre, no con movimientos escritos a mano.
--   * Una compra con descuento global entra a lo que cobra el documento.
--   * El asiento de una venta usa el promedio con que salió, no el costo que
--     la línea guardó; un insumo sin stock no descuenta Inventarios aunque su
--     línea diga que es de inventario.
--   * La pieza de un juego comprado entero entra a su parte.
--   * Lo vendido sin stock y lo comprado con fecha anterior cambian el costo
--     de algo ya contabilizado: el cierre lo lleva al costo de ventas, una
--     vez, con su asiento.
--   * Una ficha que pasa a insumo no inventa diferencias.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(30);

insert into public.tenants(id, shop_name)
values ('c0570000-0000-4000-8000-000000000001', 'Costo y documentos');
insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'c0570000-0000-4000-8000-000000000099', 'authenticated', 'authenticated',
  'costo-documentos@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()
);
insert into public.user_profiles(user_id, tenant_id, role) values (
  'c0570000-0000-4000-8000-000000000099', 'c0570000-0000-4000-8000-000000000001', 'admin'
);
update auth.users
   set raw_user_meta_data = jsonb_build_object('tenant_id', 'c0570000-0000-4000-8000-000000000001')
 where id = 'c0570000-0000-4000-8000-000000000099';
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c0570000-0000-4000-8000-000000000099', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c0570000-0000-4000-8000-000000000099', true);

insert into public.suppliers(id, tenant_id, name) values (
  'c0570000-0000-4000-8000-a00000000001', 'c0570000-0000-4000-8000-000000000001',
  'Proveedor con descuento'
);
insert into public.purchase_receipt_control_settings(tenant_id, control_mode, activated_at, activated_by)
values ('c0570000-0000-4000-8000-000000000001', 'enforce', now(), 'c0570000-0000-4000-8000-000000000099')
on conflict (tenant_id) do update set control_mode = 'enforce';

select set_config('app.product_set_composition_writer', 'migration', true);
insert into public.products(
  id, tenant_id, name, sku, price, cost, product_type, purchase_treatment,
  is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity
) values
  ('c0570000-0000-4000-8000-0000000000a1', 'c0570000-0000-4000-8000-000000000001',
   'Cadena Prueba', 'CD-A', 5000, 1000, 'product', 'inventory', false, true, false, true, 0, 0),
  ('c0570000-0000-4000-8000-0000000000b1', 'c0570000-0000-4000-8000-000000000001',
   'Patín Insumo Prueba', 'CD-B', 3000, 550, 'product', 'workshop_consumable', false, false, false, true, 0, 0),
  ('c0570000-0000-4000-8000-0000000000c1', 'c0570000-0000-4000-8000-000000000001',
   'Cámara Sin Stock Prueba', 'CD-C', 4000, 1000, 'product', 'inventory', false, true, false, true, 0, 0),
  ('c0570000-0000-4000-8000-0000000000d0', 'c0570000-0000-4000-8000-000000000001',
   'Juego Manillas Prueba', 'CD-D', 20000, 8000, 'product', 'inventory', false, true, true, true, 0, 0),
  ('c0570000-0000-4000-8000-0000000000d1', 'c0570000-0000-4000-8000-000000000001',
   'Manilla Izquierda Prueba', 'CD-D-L', 10000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  ('c0570000-0000-4000-8000-0000000000d2', 'c0570000-0000-4000-8000-000000000001',
   'Manilla Derecha Prueba', 'CD-D-R', 10000, 0, 'product', 'inventory', false, true, false, true, 0, 0),
  ('c0570000-0000-4000-8000-0000000000e1', 'c0570000-0000-4000-8000-000000000001',
   'Tee Prueba', 'CD-E', 9000, 1000, 'product', 'inventory', false, true, false, true, 0, 0);
update public.products set parent_set_id = 'c0570000-0000-4000-8000-0000000000d0'
 where id in ('c0570000-0000-4000-8000-0000000000d1', 'c0570000-0000-4000-8000-0000000000d2');
insert into public.product_set_components(
  tenant_id, set_product_id, component_product_id, component_label,
  component_position, quantity_in_set, cost_ratio, price_ratio
) values
  ('c0570000-0000-4000-8000-000000000001', 'c0570000-0000-4000-8000-0000000000d0',
   'c0570000-0000-4000-8000-0000000000d1', 'Izquierda', 1, 1, 0.5, 0.5),
  ('c0570000-0000-4000-8000-000000000001', 'c0570000-0000-4000-8000-0000000000d0',
   'c0570000-0000-4000-8000-0000000000d2', 'Derecha', 2, 1, 0.5, 0.5);
select set_config('app.product_set_composition_writer', '', true);

-- Una compra confirmada y recibida entera, por sus comandos.
create function pg_temp.buy(
  p_id uuid, p_number text, p_product uuid, p_quantity numeric, p_unit_cost numeric,
  p_subtotal numeric, p_received_at timestamptz
) returns void language plpgsql as $$
begin
  insert into public.purchase_invoices(
    id, tenant_id, supplier_id, invoice_number, supplier_name, status, date,
    subtotal, net_amount, discount_amount, tax, iva_amount, total, balance,
    tax_treatment, items
  ) values (
    p_id, 'c0570000-0000-4000-8000-000000000001', 'c0570000-0000-4000-8000-a00000000001',
    p_number, 'Proveedor con descuento', 'draft', p_received_at,
    p_subtotal, p_subtotal, p_quantity * p_unit_cost - p_subtotal,
    round(p_subtotal * 0.19), round(p_subtotal * 0.19),
    p_subtotal + round(p_subtotal * 0.19), p_subtotal + round(p_subtotal * 0.19),
    'tax_included',
    jsonb_build_array(jsonb_build_object(
      'line_id', p_number || '-1', 'product_id', p_product,
      'product_name', (select name from public.products where id = p_product),
      'product_sku', (select sku from public.products where id = p_product),
      'quantity', p_quantity, 'unit_cost', p_unit_cost, 'discount', 0,
      'purchase_treatment', 'inventory', 'is_service', false
    ))
  );
  update public.purchase_invoices set status = 'confirmed', confirmed_date = p_received_at
   where id = p_id;
  perform public.create_purchase_goods_receipt(
    p_id, jsonb_build_array(jsonb_build_object('line_index', 0, 'accepted_quantity', p_quantity)),
    p_received_at, 'GUIA-' || p_number, 'Bodega', null, 'recibe-' || p_number
  );
end;
$$;

create function pg_temp.sell(p_id uuid, p_number text, p_items jsonb, p_total numeric, p_at timestamptz)
returns void language plpgsql as $$
begin
  insert into public.sales_invoices(
    id, tenant_id, invoice_number, customer_name, status, date, subtotal, net_amount,
    iva_amount, total, balance, tax_treatment, items
  ) values (
    p_id, 'c0570000-0000-4000-8000-000000000001', p_number, 'Cliente Prueba', 'confirmed',
    p_at, p_total, p_total, 0, p_total, p_total, 'no_tax', p_items
  );
end;
$$;

create function pg_temp.account(p_code text) returns numeric language sql as $$
  select coalesce(sum(line.debit_amount - line.credit_amount), 0)
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id
   where line.tenant_id = 'c0570000-0000-4000-8000-000000000001'
     and line.account_code = p_code and entry.status = 'posted'
$$;
create function pg_temp.warehouse() returns numeric language sql as $$
  select coalesce(sum(last_row.value_after), 0) from (
    select distinct on (ledger.root_product_id) ledger.value_after
      from public.product_cost_ledger ledger
     where ledger.tenant_id = 'c0570000-0000-4000-8000-000000000001'
     order by ledger.root_product_id, ledger.seq desc
  ) last_row
$$;
create function pg_temp.cost_of(p_number text) returns numeric language sql as $$
  select coalesce(sum(line.debit_amount), 0)
    from public.journal_entries entry
    join public.journal_lines line on line.entry_id = entry.id
   where entry.tenant_id = 'c0570000-0000-4000-8000-000000000001'
     and entry.source_module = 'sales_invoices' and entry.source_reference = p_number
     and line.account_code = '5100'
$$;

-- 1-4: compra de 10 a $1.000 con 10 % de descuento global.
select lives_ok(
  $$select pg_temp.buy('c0570000-0000-4000-8000-0000000f0001', 'FC-DESC', 'c0570000-0000-4000-8000-0000000000a1',
      10, 1000, 9000, now() - interval '20 days')$$,
  'la compra con descuento global se confirma y se recibe'
);
select is(
  (select unit_cost from public.product_cost_ledger
    where root_product_id = 'c0570000-0000-4000-8000-0000000000a1' and direction = 'in'),
  900.0000::numeric, 'cada unidad entra a $900: el precio menos su parte del descuento'
);
select is(
  (select cost from public.products where id = 'c0570000-0000-4000-8000-0000000000a1'),
  900.00::numeric, 'y ése es el costo de la ficha'
);
select is(
  array[pg_temp.account('1105'), pg_temp.warehouse()], array[9000.00, 9000.00]::numeric[],
  'la cuenta y la bodega suben lo mismo'
);

-- 5-8: venta de 2, con un costo viejo en la línea y un insumo mal rotulado.
select lives_ok(
  $$select pg_temp.sell('c0570000-0000-4000-8000-0000000a0001', 'FV-VIEJA', jsonb_build_array(
      jsonb_build_object('product_id', 'c0570000-0000-4000-8000-0000000000a1', 'product_name', 'Cadena Prueba',
        'product_sku', 'CD-A', 'quantity', 2, 'unit_price', 5000, 'line_total', 10000, 'cost', 1500,
        'purchase_treatment', 'inventory', 'is_service', false),
      jsonb_build_object('product_id', 'c0570000-0000-4000-8000-0000000000b1', 'product_name', 'Patín Insumo Prueba',
        'product_sku', 'CD-B', 'quantity', 2, 'unit_price', 3000, 'line_total', 6000, 'cost', 550,
        'purchase_treatment', 'inventory', 'is_service', false)
    ), 16000, now() - interval '10 days')$$,
  'la venta se confirma'
);
select is(pg_temp.cost_of('FV-VIEJA'), 1800.00::numeric,
  'su costo es 2 × $900: ni los $1.500 de la línea ni los $1.100 del insumo');
select is(
  array[pg_temp.account('1105'), pg_temp.warehouse()], array[7200.00, 7200.00]::numeric[],
  'la cuenta y la bodega bajan lo mismo'
);
update public.sales_invoices set notes = 'se vuelve a guardar', tax_treatment = 'no_tax'
 where id = 'c0570000-0000-4000-8000-0000000a0001';
select is(pg_temp.cost_of('FV-VIEJA'), 1800.00::numeric,
  'volver a guardar la factura rehace su asiento con el mismo costo');

-- 9-11: un juego comprado entero.
select lives_ok(
  $$select pg_temp.buy('c0570000-0000-4000-8000-0000000f0002', 'FC-JUEGO', 'c0570000-0000-4000-8000-0000000000d0',
      2, 8000, 16000, now() - interval '9 days')$$,
  'el juego se compra y se recibe'
);
select is(
  (select array_agg(unit_cost order by product_id) from public.product_cost_ledger
    where product_id in ('c0570000-0000-4000-8000-0000000000d1', 'c0570000-0000-4000-8000-0000000000d2')),
  array[4000.0000, 4000.0000]::numeric[], 'cada pieza entra a la mitad del juego, no al juego entero'
);
select is(
  array[pg_temp.account('1105'), pg_temp.warehouse()], array[23200.00, 23200.00]::numeric[],
  'la cuenta y la bodega suben los $16.000 del documento'
);

-- 12-17: vendido sin stock; la compra llega después a otro costo.
select lives_ok(
  $$select pg_temp.sell('c0570000-0000-4000-8000-0000000a0002', 'FV-SINSTOCK', jsonb_build_array(
      jsonb_build_object('product_id', 'c0570000-0000-4000-8000-0000000000c1', 'product_name', 'Cámara Sin Stock Prueba',
        'product_sku', 'CD-C', 'quantity', 1, 'unit_price', 4000, 'line_total', 4000, 'cost', 1000,
        'purchase_treatment', 'inventory', 'is_service', false)
    ), 4000, now() - interval '8 days')$$,
  'se vende una cámara que no está'
);
select lives_ok(
  $$select pg_temp.buy('c0570000-0000-4000-8000-0000000f0003', 'FC-LLEGA', 'c0570000-0000-4000-8000-0000000000c1',
      3, 1500, 4500, now() - interval '7 days')$$,
  'la compra llega después, a $1.500'
);
select is(
  (select jsonb_build_array(document_type, gap, settles_alone)
     from private.inventory_account_gaps_v1('c0570000-0000-4000-8000-000000000001')
    where abs(gap) >= 1),
  '["cost_change", -500.00, true]'::jsonb,
  'lo único abierto son los $500 que costó de más esa unidad'
);
create temp table cierre on commit drop as
  select private.settle_inventory_cost_v1('c0570000-0000-4000-8000-000000000001') as result;
select is(
  (select jsonb_build_array(result->'amount', result->'documents', result->'remainder') from cierre),
  '[-500.00, 1, 0]'::jsonb, 'el cierre lleva los $500 al costo de ventas'
);
select is(
  array[pg_temp.account('1105'), pg_temp.account('5100')],
  array[pg_temp.warehouse(), 1800.00 + 1000 + 500]::numeric[],
  'la cuenta queda igual a la bodega y el costo de ventas, con lo que costó de verdad'
);
select is(
  (select result->'amount' from (select private.settle_inventory_cost_v1('c0570000-0000-4000-8000-000000000001') as result) again),
  '0'::jsonb, 'un segundo cierre no anota nada'
);

-- 18-22: una compra que se registra con fecha anterior a una venta.
select lives_ok(
  $$select pg_temp.buy('c0570000-0000-4000-8000-0000000f0004', 'FC-PRIMERA', 'c0570000-0000-4000-8000-0000000000e1',
      1, 1000, 1000, now() - interval '6 days')$$, 'primera compra, a $1.000');
select lives_ok(
  $$select pg_temp.sell('c0570000-0000-4000-8000-0000000a0003', 'FV-ANTES', jsonb_build_array(
      jsonb_build_object('product_id', 'c0570000-0000-4000-8000-0000000000e1', 'product_name', 'Tee Prueba',
        'product_sku', 'CD-E', 'quantity', 1, 'unit_price', 9000, 'line_total', 9000, 'cost', 1000,
        'purchase_treatment', 'inventory', 'is_service', false)
    ), 9000, now() - interval '1 day')$$, 'se vende');
select lives_ok(
  $$select pg_temp.buy('c0570000-0000-4000-8000-0000000f0005', 'FC-ATRASADA', 'c0570000-0000-4000-8000-0000000000e1',
      1, 2000, 2000, now() - interval '3 days')$$, 'y aparece una compra anterior a la venta, a $2.000');
select is(
  (select jsonb_build_array(document_type, gap, settles_alone)
     from private.inventory_account_gaps_v1('c0570000-0000-4000-8000-000000000001')
    where abs(gap) >= 1),
  '["sales_invoice", -500.00, true]'::jsonb,
  'la venta salió a $1.500 de promedio: su asiento quedó $500 corto'
);
select is(
  (select jsonb_build_array(result->'amount', (pg_temp.account('1105') = pg_temp.warehouse()))
     from (select private.settle_inventory_cost_v1('c0570000-0000-4000-8000-000000000001') as result) closing),
  '[-500.00, true]'::jsonb, 'el cierre los anota y la cuenta vuelve a calzar'
);

-- 23-24: volver a guardar la venta conserva el costo con que se anotó: el
-- cierre ya lo había ajustado y no hay nada que devolver (20261231320000).
-- Antes se rehacía con el costo nuevo y la cuenta quedaba separada de la
-- bodega hasta el cierre siguiente, que lo devolvía en otro mes.
update public.sales_invoices set notes = 'otra vez'
 where id = 'c0570000-0000-4000-8000-0000000a0003';
select is(pg_temp.cost_of('FV-ANTES'), 1000.00::numeric, 'el asiento rehecho conserva sus $1.000');
select is(
  (select jsonb_build_array(result->'amount', (pg_temp.account('1105') = pg_temp.warehouse()))
     from (select private.settle_inventory_cost_v1('c0570000-0000-4000-8000-000000000001') as result) closing),
  '[0, true]'::jsonb, 'y el cierre siguiente no tiene nada que ajustar'
);

-- 25-26: anular una venta.
update public.sales_invoices set status = 'cancelled'
 where id = 'c0570000-0000-4000-8000-0000000a0001';
select is(
  (select jsonb_build_array(result->'amount', (pg_temp.account('1105') = pg_temp.warehouse()))
     from (select private.settle_inventory_cost_v1('c0570000-0000-4000-8000-000000000001') as result) closing),
  '[0, true]'::jsonb, 'anular devuelve a la cuenta lo mismo que a la bodega'
);
select is(
  (select stock_quantity::integer from public.products where id = 'c0570000-0000-4000-8000-0000000000a1'),
  10, 'y las unidades vuelven'
);

-- 27-28: la ficha pasa a insumo del taller.
select lives_ok(
  $$select public.convert_product_inventory_to_non_stock('c0570000-0000-4000-8000-0000000000a1', 'workshop_consumable')$$,
  'la cadena pasa a insumo del taller'
);
select is(
  (select jsonb_build_array(result->'amount', result->'remainder', (pg_temp.account('1105') = pg_temp.warehouse()))
     from (select private.settle_inventory_cost_v1('c0570000-0000-4000-8000-000000000001') as result) closing),
  '[0, 0.00, true]'::jsonb, 'sus documentos se compensan: no se anota nada y la cuenta calza'
);

-- 29-30: nadie de afuera lee ni corre esto.
select ok(
  not has_table_privilege('authenticated', 'public.inventory_cost_settlements', 'select')
  and not has_table_privilege('anon', 'public.inventory_cost_settlements', 'select'),
  'la tabla de lo resuelto no se lee desde la app'
);
select ok(
  not has_function_privilege('authenticated', 'public.settle_inventory_cost_all_v1()', 'execute')
  and not has_function_privilege('anon', 'public.settle_inventory_cost_all_v1()', 'execute'),
  'el cierre no se puede correr desde afuera'
);

select * from finish();
rollback;
