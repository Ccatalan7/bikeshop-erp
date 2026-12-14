-- El detalle de un movimiento de la bodega (20261214140000). Datos sintéticos,
-- con rollback: una compra con descuento y una venta con IVA, por sus caminos.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(17);

insert into public.tenants(id, shop_name) values
  ('de7a1000-0000-4000-8000-000000000001', 'Detalle de movimientos'),
  ('de7a1000-0000-4000-8000-000000000002', 'Otro taller');
insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('de7a1000-0000-4000-8000-000000000099', 'authenticated', 'authenticated',
   'detalle@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('de7a1000-0000-4000-8000-000000000098', 'authenticated', 'authenticated',
   'detalle-otro@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles(user_id, tenant_id, role) values
  ('de7a1000-0000-4000-8000-000000000099', 'de7a1000-0000-4000-8000-000000000001', 'admin'),
  ('de7a1000-0000-4000-8000-000000000098', 'de7a1000-0000-4000-8000-000000000002', 'admin');
update auth.users u set raw_user_meta_data = jsonb_build_object('tenant_id', profile.tenant_id)
  from public.user_profiles profile
 where profile.user_id = u.id
   and u.id in ('de7a1000-0000-4000-8000-000000000099', 'de7a1000-0000-4000-8000-000000000098');
create function pg_temp.login(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  select set_config('request.jwt.claim.sub', p_user::text, true);
$$;
select pg_temp.login('de7a1000-0000-4000-8000-000000000099');

insert into public.suppliers(id, tenant_id, name) values (
  'de7a1000-0000-4000-8000-a00000000001', 'de7a1000-0000-4000-8000-000000000001', 'Proveedor Detalle');
insert into public.products(
  id, tenant_id, name, sku, price, cost, product_type, purchase_treatment,
  is_service, track_stock, is_set, is_active, inventory_qty, stock_quantity
) values
  ('de7a1000-0000-4000-8000-0000000000a1', 'de7a1000-0000-4000-8000-000000000001',
   'Cadena Detalle', 'DET-A', 11900, 1000, 'product', 'inventory', false, true, false, true, 0, 0),
  ('de7a1000-0000-4000-8000-0000000000b1', 'de7a1000-0000-4000-8000-000000000001',
   'Cámara Detalle', 'DET-B', 5000, 1000, 'product', 'inventory', false, true, false, true, 0, 0);

insert into public.purchase_invoices(
  id, tenant_id, supplier_id, invoice_number, supplier_name, status, date,
  subtotal, net_amount, discount_amount, tax, iva_amount, total, balance, tax_treatment, items
) values (
  'de7a1000-0000-4000-8000-0000000f0001', 'de7a1000-0000-4000-8000-000000000001',
  'de7a1000-0000-4000-8000-a00000000001', 'FC-DET', 'Proveedor Detalle', 'draft', now() - interval '5 days',
  18000, 18000, 2000, 3420, 3420, 21420, 21420, 'tax_included',
  '[{"line_id":"l1","product_id":"de7a1000-0000-4000-8000-0000000000a1","product_name":"Cadena Detalle","product_sku":"DET-A","quantity":2,"unit_cost":5000,"discount":0,"purchase_treatment":"inventory","is_service":false},
    {"line_id":"l2","product_id":"de7a1000-0000-4000-8000-0000000000b1","product_name":"Cámara Detalle","product_sku":"DET-B","quantity":10,"unit_cost":1000,"discount":0,"purchase_treatment":"inventory","is_service":false}]'::jsonb
);
update public.purchase_invoices set status = 'confirmed', confirmed_date = now() - interval '5 days'
 where id = 'de7a1000-0000-4000-8000-0000000f0001';
insert into public.purchase_receipt_control_settings(tenant_id, control_mode, activated_at, activated_by)
values ('de7a1000-0000-4000-8000-000000000001', 'enforce', now(), 'de7a1000-0000-4000-8000-000000000099')
on conflict (tenant_id) do update set control_mode = 'enforce';
select lives_ok($$select public.create_purchase_goods_receipt(
  'de7a1000-0000-4000-8000-0000000f0001',
  '[{"line_index":0,"accepted_quantity":2},{"line_index":1,"accepted_quantity":10}]'::jsonb,
  now() - interval '4 days', 'GUIA', 'Bodega', null, 'recibe-detalle')$$, 'la compra se recibe');

insert into public.sales_invoices(
  id, tenant_id, invoice_number, customer_name, status, date, subtotal, net_amount,
  iva_amount, total, balance, tax_treatment, items
) values (
  'de7a1000-0000-4000-8000-0000000a0001', 'de7a1000-0000-4000-8000-000000000001', 'FV-DET',
  'Cliente Detalle', 'confirmed', now() - interval '1 day', 11900, 10000, 1900, 11900, 11900, 'tax_included',
  '[{"product_id":"de7a1000-0000-4000-8000-0000000000a1","product_name":"Cadena Detalle","product_sku":"DET-A","quantity":1,"unit_price":11900,"line_total":11900,"cost":1,"purchase_treatment":"inventory","is_service":false}]'::jsonb
);

create function pg_temp.movement(p_product uuid, p_direction text) returns uuid language sql as $$
  select ledger.movement_id from public.product_cost_ledger ledger
   where ledger.product_id = p_product and ledger.direction = p_direction
   order by ledger.seq limit 1
$$;
create temp table lectura on commit drop as select
  public.stock_movement_detail_v1(pg_temp.movement('de7a1000-0000-4000-8000-0000000000a1', 'in')) as compra,
  public.stock_movement_detail_v1(pg_temp.movement('de7a1000-0000-4000-8000-0000000000a1', 'out')) as venta;

select is((select compra#>>'{document,kind}' from lectura), 'purchase', 'la entrada trae su compra');
select is((select compra#>>'{document,number}' from lectura), 'FC-DET', 'con su número');
select is((select jsonb_array_length(compra#>'{document,lines}') from lectura), 2, 'y sus dos líneas, sin los ajustes');
select is(
  (select jsonb_agg(line->>'sku') from lectura, jsonb_array_elements(compra#>'{document,lines}') line
    where (line->>'is_current')::boolean), '["DET-A"]'::jsonb, 'marcada la del producto');
select is((select (compra#>>'{document,discount}')::numeric from lectura), 2000::numeric, 'el descuento del documento');
select is((select (compra#>>'{card,unit_cost}')::numeric from lectura), 4500::numeric, 'y el costo que quedó: $5.000 menos 10 %');
select is((select compra#>>'{document,receipt,number}' is not null from lectura), true, 'la recepción que la trajo');
select is((select (compra#>>'{card,stock_before}')::numeric from lectura), 0::numeric, 'el stock que había antes');

select is((select venta#>>'{document,number}' from lectura), 'FV-DET', 'la salida trae su venta');
select is((select round((venta#>>'{document,net_ratio}')::numeric * 11900) from lectura), 10000::numeric,
  'cuánto de la línea queda sin IVA');
select is((select (venta#>>'{card,unit_cost}')::numeric from lectura), 4500::numeric, 'con el costo que salió');
select is((select (venta#>>'{document,total}')::numeric from lectura), 11900::numeric, 'y el total de la venta');

update public.stock_movements set reference = null, source_document_id = null, source_document_type = null
 where id = pg_temp.movement('de7a1000-0000-4000-8000-0000000000b1', 'in');
select is(
  (select jsonb_typeof(public.stock_movement_detail_v1(
     (select id from public.stock_movements where product_id = 'de7a1000-0000-4000-8000-0000000000b1'))->'document')),
  'null', 'un movimiento sin su documento responde igual, sin documento');

create temp table ajeno on commit drop as
  select pg_temp.movement('de7a1000-0000-4000-8000-0000000000a1', 'in') as id;
select pg_temp.login('de7a1000-0000-4000-8000-000000000098');
select throws_ok(
  format('select public.stock_movement_detail_v1(%L)', (select id from ajeno)),
  'P0002', 'Stock movement not found or not accessible', 'otro taller no lo lee');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select throws_ok(
  format('select public.stock_movement_detail_v1(%L)', (select id from ajeno)),
  '42501', 'Authenticated tenant context is required', 'sin sesión no responde');
select ok(
  not has_function_privilege('anon', 'public.stock_movement_detail_v1(uuid)', 'execute'),
  'la tienda pública no la puede llamar');

select * from finish();
rollback;
