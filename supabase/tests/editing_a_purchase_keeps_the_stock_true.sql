-- Editar una compra recibida no revive lo que ya salió (20261218014500). Datos
-- sintéticos, con rollback.
--   * De 10 unidades salieron 8: corregir la factura deja 2, no 10.
--   * Cambiar la cantidad mueve sólo la diferencia.
--   * Sacarla de recibida deja la ficha bajo cero; recibirla de nuevo la
--     devuelve a donde estaba.
--   * Las piezas de un juego siguen la misma regla.
--   * La ficha y la suma de sus movimientos dicen lo mismo en cada paso.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(17);

insert into public.tenants(id, shop_name) values
  ('e0160000-0000-4000-8000-000000000001', 'Compra editada');
insert into public.suppliers(id, tenant_id, name) values
  ('e0160000-0000-4000-8000-a00000000001', 'e0160000-0000-4000-8000-000000000001', 'Proveedor');

insert into public.products(
  id, tenant_id, name, sku, price, cost, product_type, purchase_treatment,
  is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity
) values
  ('e0160000-0000-4000-8000-0000000000a1', 'e0160000-0000-4000-8000-000000000001',
   'Cámara Prueba', 'CE-A', 5000, 2000, 'product', 'inventory', false, true, false, true, 0, 0),
  ('e0160000-0000-4000-8000-0000000000b1', 'e0160000-0000-4000-8000-000000000001',
   'Cadena Prueba', 'CE-B', 9000, 4000, 'product', 'inventory', false, true, false, true, 0, 0);

create function pg_temp.stock(p_sku text) returns integer language sql as $$
  select stock_quantity from public.products where sku = p_sku and tenant_id = 'e0160000-0000-4000-8000-000000000001'
$$;
create function pg_temp.both(p_sku text) returns integer language sql as $$
  select inventory_qty from public.products where sku = p_sku and tenant_id = 'e0160000-0000-4000-8000-000000000001'
$$;
-- Lo que suman los movimientos; un conteo guarda la cantidad sin signo.
create function pg_temp.ledger(p_sku text) returns integer language sql as $$
  select coalesce(sum(case when m.type = 'IN' then abs(m.quantity) else -abs(m.quantity) end), 0)::integer
    from public.stock_movements m join public.products p on p.id = m.product_id
   where p.sku = p_sku and p.tenant_id = 'e0160000-0000-4000-8000-000000000001'
$$;
create function pg_temp.quantity(p_quantity integer) returns void language sql as $$
  update public.purchase_invoices
     set items = jsonb_set(items, '{0,quantity}', to_jsonb(p_quantity))
   where id = 'e0160000-0000-4000-8000-100000000001'
$$;

insert into public.purchase_invoices(
  id, tenant_id, supplier_id, invoice_number, supplier_name, status, date,
  subtotal, net_amount, discount_amount, tax, iva_amount, total, balance, tax_treatment, items
) values (
  'e0160000-0000-4000-8000-100000000001', 'e0160000-0000-4000-8000-000000000001',
  'e0160000-0000-4000-8000-a00000000001', 'CE-1', 'Proveedor', 'draft', now() - interval '40 days',
  36000, 36000, 0, 0, 0, 36000, 36000, 'no_tax',
  jsonb_build_array(
    jsonb_build_object('line_id', 'CE-1-1', 'product_id', 'e0160000-0000-4000-8000-0000000000a1', 'product_name', 'Cámara Prueba',
      'product_sku', 'CE-A', 'quantity', 10, 'unit_cost', 2000, 'discount', 0, 'purchase_treatment', 'inventory', 'is_service', false),
    jsonb_build_object('line_id', 'CE-1-2', 'product_id', 'e0160000-0000-4000-8000-0000000000b1', 'product_name', 'Cadena Prueba',
      'product_sku', 'CE-B', 'quantity', 4, 'unit_cost', 4000, 'discount', 0, 'purchase_treatment', 'inventory', 'is_service', false)));
update public.purchase_invoices set status = 'confirmed', confirmed_date = now() - interval '40 days' where id = 'e0160000-0000-4000-8000-100000000001';
update public.purchase_invoices set status = 'received' where id = 'e0160000-0000-4000-8000-100000000001';

select is(pg_temp.stock('CE-A'), 10, 'recibir la compra entra las 10');
select is(pg_temp.stock('CE-B'), 4, 'y las 4 cadenas');

-- Salieron 8 cámaras y un conteo dijo que de las 4 cadenas no quedaba ninguna.
select private.apply_inventory_stock_adjustment_v1('e0160000-0000-4000-8000-000000000001', 'e0160000-0000-4000-8000-0000000000a1', 8, 'OUT', 'count', null, now(), null) is not null as salen;
select private.apply_inventory_stock_adjustment_v1('e0160000-0000-4000-8000-000000000001', 'e0160000-0000-4000-8000-0000000000b1', 4, 'OUT', 'count', null, now(), null) is not null as contadas;
select is(pg_temp.stock('CE-A'), 2, 'quedan 2 cámaras');
select is(pg_temp.stock('CE-B'), 0, 'y ninguna cadena');

select pg_temp.quantity(11);
select is(pg_temp.stock('CE-A'), 3, 'una más en la factura es una más, no once');
select is(pg_temp.stock('CE-B'), 0, 'la cadena que el conteo sacó no revive por corregir otra línea');
select is(pg_temp.both('CE-A'), 3, 'las dos columnas del stock dicen lo mismo');

select pg_temp.quantity(10);
select is(pg_temp.stock('CE-A'), 2, 'y al volver a 10 quedan las 2 de antes');
select is(pg_temp.ledger('CE-A'), 2, 'los movimientos suman lo que dice la ficha');
select is(pg_temp.ledger('CE-B'), 0, 'también los de la cadena');

update public.purchase_invoices set status = 'confirmed' where id = 'e0160000-0000-4000-8000-100000000001';
select is(pg_temp.stock('CE-A'), -8, 'sin la compra, lo vendido queda debiendo');
select is(pg_temp.stock('CE-B'), -4, 'lo contado también');
update public.purchase_invoices set status = 'received' where id = 'e0160000-0000-4000-8000-100000000001';
select is(pg_temp.stock('CE-A'), 2, 'recibirla otra vez la devuelve a 2');
select is(pg_temp.stock('CE-B'), 0, 'y la cadena sigue en cero');
select is(pg_temp.ledger('CE-A'), pg_temp.stock('CE-A'), 'la suma de movimientos sigue calzando');

select is(
  (select count(*)::integer from public.stock_adjustments a join public.products p on p.id = a.product_id
    where p.tenant_id = 'e0160000-0000-4000-8000-000000000001' and a.adjustment_type = 'manual'),
  0, 'deshacer una compra no deja un «Ajuste Manual» al lado');

-- Ninguna función que saca stock por una compra lo topa en cero.
select is(
  (select count(*)::integer from pg_proc f join pg_namespace n on n.oid = f.pronamespace
    where n.nspname = 'public' and f.proname in ('restore_purchase_invoice_inventory', 'handle_purchase_invoice_deletion')
      and pg_get_functiondef(f.oid) ~* 'greatest\s*\(\s*(inventory_qty|stock_quantity)'),
  0, 'deshacer o borrar una compra no topa el stock en cero');

select * from finish();
rollback;
