-- Convertir una ficha en juego (20261212200000). Datos sintéticos, con
-- rollback.
--   * build_here: la ficha pasa a ser el juego, sus piezas nacen con sus
--     unidades a su parte del costo promedio y el valor de la bodega no cambia;
--     repetir la misma operación no convierte dos veces.
--   * El reparto suma exacto también con una pieza de 2 por juego.
--   * join_existing: las unidades pasan a las piezas de un juego que ya existe
--     y la ficha queda unida a él (archivada, códigos y dirección web).
--   * La anulación de una venta o de una compra de antes de convertir, y lo
--     que llega después a una ficha unida a un juego, van a las piezas.
--   * Lo que no se puede: convertir un juego, una pieza, unir a algo que no es
--     juego, repetir un código.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(33);

insert into public.tenants(id, shop_name) values (
  'c1212200-0000-4000-8000-000000000001', 'Juegos convertidos'
);
insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'c1212200-0000-4000-8000-000000000099', 'authenticated', 'authenticated',
  'juegos-convertidos@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb,
  now(), now()
);
insert into public.user_profiles(user_id, tenant_id, role) values (
  'c1212200-0000-4000-8000-000000000099',
  'c1212200-0000-4000-8000-000000000001',
  'admin'
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', 'c1212200-0000-4000-8000-000000000099',
    'role', 'authenticated'
  )::text,
  true
);
select set_config(
  'request.jwt.claim.sub', 'c1212200-0000-4000-8000-000000000099', true
);

-- A: 4 juegos a $8.990 que nunca se armaron. B: 3 a $9.999. C: 3 a $6.000,
-- el mismo producto que el juego D (sin stock, se arma primero). E: vendida y
-- comprada antes de convertirla.
insert into public.products (
  id, tenant_id, name, sku, price, cost, inventory_qty, stock_quantity,
  product_type, purchase_treatment, is_service, track_stock, is_set, is_active
) values
  ('c1212200-0000-4000-8000-0000000000a1', 'c1212200-0000-4000-8000-000000000001',
   'Juego Manillas Prueba Siete', 'PGTAP-CJ-A', 24000, 8990, 0, 0,
   'product', 'inventory', false, true, false, true),
  ('c1212200-0000-4000-8000-0000000000b1', 'c1212200-0000-4000-8000-000000000001',
   'Juego Pastillas Prueba', 'PGTAP-CJ-B', 20000, 9999, 0, 0,
   'product', 'inventory', false, true, false, true),
  ('c1212200-0000-4000-8000-0000000000c1', 'c1212200-0000-4000-8000-000000000001',
   'Juego Herraduras Prueba Ocho', 'PGTAP-CJ-C3', 15000, 6000, 0, 0,
   'product', 'inventory', false, true, false, true),
  ('c1212200-0000-4000-8000-0000000000d1', 'c1212200-0000-4000-8000-000000000001',
   'Juego Herraduras Prueba Ocho', 'PGTAP-CJ-D', 15000, 6000, 0, 0,
   'product', 'inventory', false, true, false, true),
  ('c1212200-0000-4000-8000-0000000000e1', 'c1212200-0000-4000-8000-000000000001',
   'Juego Tapabarros Prueba', 'PGTAP-CJ-E', 12000, 5000, 0, 0,
   'product', 'inventory', false, true, false, true),
  ('c1212200-0000-4000-8000-0000000000f1', 'c1212200-0000-4000-8000-000000000001',
   'Cadena Prueba', 'PGTAP-CJ-F', 9000, 3000, 0, 0,
   'product', 'inventory', false, true, false, true);

-- Las unidades de partida, con su movimiento: la tarjeta toma el costo anotado.
-- C trae un código de barras tecleado a medias, como la ficha vieja del TX50.
update public.products set barcode = 'man'
 where id = 'c1212200-0000-4000-8000-0000000000c1';

select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products p
   set stock_quantity = v.qty, inventory_qty = v.qty
  from (values
    ('c1212200-0000-4000-8000-0000000000a1'::uuid, 4),
    ('c1212200-0000-4000-8000-0000000000b1'::uuid, 3),
    ('c1212200-0000-4000-8000-0000000000c1'::uuid, 3),
    ('c1212200-0000-4000-8000-0000000000e1'::uuid, 6)
  ) as v(id, qty)
 where p.id = v.id;
insert into public.stock_movements (
  tenant_id, product_id, type, movement_type, quantity, reference, notes,
  date, created_at, updated_at, stock_before, stock_after
)
select 'c1212200-0000-4000-8000-000000000001', v.id, 'IN', 'initial', v.qty,
       'pgtap:initial', 'Saldo inicial', now() - interval '3 days',
       now() - interval '3 days', now() - interval '3 days', 0, v.qty
  from (values
    ('c1212200-0000-4000-8000-0000000000a1'::uuid, 4),
    ('c1212200-0000-4000-8000-0000000000b1'::uuid, 3),
    ('c1212200-0000-4000-8000-0000000000c1'::uuid, 3),
    ('c1212200-0000-4000-8000-0000000000e1'::uuid, 6)
  ) as v(id, qty);
-- E: una venta de 2 y una compra de 2, de antes de convertirla (6 → 4 → 6).
insert into public.stock_movements (
  tenant_id, product_id, type, movement_type, quantity, reference, notes,
  date, created_at, updated_at, stock_before, stock_after
) values
  ('c1212200-0000-4000-8000-000000000001', 'c1212200-0000-4000-8000-0000000000e1',
   'OUT', 'sale', -2, 'sales_invoice:c1212200-0000-4000-8000-0000000005a1',
   'Venta', now() - interval '2 days', now() - interval '2 days',
   now() - interval '2 days', 6, 4),
  ('c1212200-0000-4000-8000-000000000001', 'c1212200-0000-4000-8000-0000000000e1',
   'IN', 'purchase_invoice', 2, 'purchase_invoice:c1212200-0000-4000-8000-0000000005b1',
   'Compra', now() - interval '1 day', now() - interval '1 day',
   now() - interval '1 day', 4, 6);
select set_config('app.skip_stock_adjustment_trigger', '', true);

-- 1-9: armar el juego en la ficha A.
select lives_ok(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000a1', 'build_here', null, 'leftRight',
      '[{"label":"Izquierdo","name":"Shifter Izquierdo Prueba","sku":"PGTAP-CJ-A-L","quantity_in_set":1,"cost_ratio":0.5,"price":12000},
        {"label":"Derecho","name":"Shifter Derecho Prueba","sku":"PGTAP-CJ-A-R","quantity_in_set":1,"cost_ratio":0.5,"price":12000}]'::jsonb,
      null, 'pgtap-convert-a')$$,
  'armar el juego en la ficha A pasa'
);

select is(
  (select row(is_set, stock_quantity::integer, set_type)::text from public.products
    where id = 'c1212200-0000-4000-8000-0000000000a1'),
  row(true, 0, 'leftRight')::text,
  'A es el juego, sin stock propio'
);

select is(
  (select jsonb_agg(jsonb_build_array(p.sku, p.stock_quantity::integer, p.cost, p.price) order by p.sku)
     from public.products p
    where p.parent_set_id = 'c1212200-0000-4000-8000-0000000000a1'),
  '[["PGTAP-CJ-A-L", 4, 4495.00, 12000.00], ["PGTAP-CJ-A-R", 4, 4495.00, 12000.00]]'::jsonb,
  'sus dos piezas tienen las 4 unidades a $4.495'
);

select is(
  (select count(*)::integer from public.product_set_components c
    where c.set_product_id = 'c1212200-0000-4000-8000-0000000000a1'
      and c.quantity_in_set = 1),
  2,
  'la composición del juego tiene sus dos piezas'
);

select is(
  (select jsonb_agg(jsonb_build_array(l.cost_source, l.unit_cost, l.stock_after::integer) order by p.sku)
     from public.product_cost_ledger l
     join public.products p on p.id = l.product_id
    where p.parent_set_id = 'c1212200-0000-4000-8000-0000000000a1'),
  '[["conversion", 4495.0000, 4], ["conversion", 4495.0000, 4]]'::jsonb,
  'la tarjeta de cada pieza entra a su parte del costo'
);

select is(
  (select count(*)::integer from public.product_cost_ledger l
    where l.root_product_id = 'c1212200-0000-4000-8000-0000000000a1'),
  0,
  'el juego no lleva tarjeta propia'
);

select is(
  (select sum(last.value_after) from (
     select distinct on (l.root_product_id) l.value_after
       from public.product_cost_ledger l
       join public.products p on p.id = l.root_product_id
      where p.parent_set_id = 'c1212200-0000-4000-8000-0000000000a1'
      order by l.root_product_id, l.seq desc
   ) last),
  35960.00::numeric,
  'el valor en bodega es el mismo: $35.960'
);

select is(
  (select jsonb_build_array(c.sets_moved, c.result->'value_out', c.result->'value_in', c.result->'full_sets_available')
     from public.product_set_conversions c where c.operation_key = 'pgtap-convert-a'),
  '[4, 35960.00, 35960.00, 4]'::jsonb,
  'la conversión anota 4 juegos, el mismo valor que sale y entra, y 4 juegos completos'
);

select is(
  (public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000a1', 'build_here', null, 'leftRight',
      '[{"label":"Izquierdo","name":"Shifter Izquierdo Prueba","sku":"PGTAP-CJ-A-L","quantity_in_set":1,"cost_ratio":0.5,"price":12000},
        {"label":"Derecho","name":"Shifter Derecho Prueba","sku":"PGTAP-CJ-A-R","quantity_in_set":1,"cost_ratio":0.5,"price":12000}]'::jsonb,
      null, 'pgtap-convert-a')->>'replayed')
  || ':' || (select sum(stock_quantity)::integer from public.products
              where parent_set_id = 'c1212200-0000-4000-8000-0000000000a1'),
  'true:8',
  'repetir la misma operación devuelve la misma conversión sin mover nada'
);

-- 10-12: una pieza de 2 por juego; el resto va a la de 1.
select lives_ok(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000b1', 'build_here', null, 'custom',
      '[{"label":"Pinza","name":"Pinza Prueba","sku":"PGTAP-CJ-B-1","quantity_in_set":1,"cost_ratio":0.5,"price":10000},
        {"label":"Pastilla","name":"Pastilla Prueba","sku":"PGTAP-CJ-B-2","quantity_in_set":2,"cost_ratio":0.5,"price":5000}]'::jsonb,
      null, 'pgtap-convert-b')$$,
  'armar un juego con una pieza de 2 por juego pasa'
);

select is(
  (select jsonb_agg(jsonb_build_array(p.sku, p.stock_quantity::integer, l.unit_cost) order by p.sku)
     from public.product_set_conversion_lines l
     join public.products p on p.id = l.piece_product_id
     join public.product_set_conversions c on c.id = l.conversion_id
    where c.operation_key = 'pgtap-convert-b'),
  '[["PGTAP-CJ-B-1", 3, 4999.5000], ["PGTAP-CJ-B-2", 6, 2499.7500]]'::jsonb,
  '3 juegos son 3 pinzas y 6 pastillas, a $4.999,5 y $2.499,75'
);

select is(
  (select sum(l.quantity_in_set * l.unit_cost)
     from public.product_set_conversion_lines l
     join public.product_set_conversions c on c.id = l.conversion_id
    where c.operation_key = 'pgtap-convert-b'),
  9999.0000::numeric,
  'el reparto suma exacto el costo del juego'
);

-- 13-20: D se arma sin stock; C se une a D.
select lives_ok(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000d1', 'build_here', null, 'frontRear',
      '[{"label":"Delantero","name":"Herradura Delantera Prueba","sku":"PGTAP-CJ-D-F","quantity_in_set":1,"cost_ratio":0.6,"price":9000},
        {"label":"Trasero","name":"Herradura Trasera Prueba","sku":"PGTAP-CJ-D-R","quantity_in_set":1,"cost_ratio":0.4,"price":6000}]'::jsonb,
      null, 'pgtap-convert-d')$$,
  'una ficha sin stock también se arma como juego'
);

select is(
  (select jsonb_build_array(
            (x->'candidates'->0->>'id'),
            (x->'candidates'->0->>'same_name')::boolean,
            (x->'selected_set'->'split'->0->>'unit_cost')::numeric,
            (x->'selected_set'->'split'->1->>'unit_cost')::numeric,
            x->'selected_set'->'blocker',
            (x->'selected_set'->>'same_name')::boolean)
     from public.product_set_conversion_preview_v1(
            'c1212200-0000-4000-8000-0000000000c1',
            'c1212200-0000-4000-8000-0000000000d1') x),
  '["c1212200-0000-4000-8000-0000000000d1", true, 3600.0000, 2400.0000, null, true]'::jsonb,
  'la vista previa de C propone el juego D, del mismo nombre, y reparte $6.000 en $3.600 y $2.400'
);

select is(
  (select jsonb_build_array(
            x->'candidates'->0->>'sku',
            (x->'candidates'->0->>'same_name')::boolean,
            (x->'candidates'->0->>'similarity')::numeric < 0.8)
     from public.product_set_conversion_preview_v1(
            'c1212200-0000-4000-8000-0000000000c1', null, null, 'Pastillas') x),
  '["PGTAP-CJ-B", false, true]'::jsonb,
  'una búsqueda encuentra otro juego sin decir que es el mismo producto'
);

select lives_ok(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000c1', 'join_existing',
      'c1212200-0000-4000-8000-0000000000d1', null, null, null, 'pgtap-join-c')$$,
  'unir C al juego D pasa'
);

select is(
  (select jsonb_agg(jsonb_build_array(p.sku, p.stock_quantity::integer, p.cost) order by c.component_position)
     from public.product_set_components c
     join public.products p on p.id = c.component_product_id
    where c.set_product_id = 'c1212200-0000-4000-8000-0000000000d1'),
  '[["PGTAP-CJ-D-F", 3, 3600.00], ["PGTAP-CJ-D-R", 3, 2400.00]]'::jsonb,
  'las piezas de D reciben 3 cada una a $3.600 y $2.400'
);

select is(
  (select row(stock_quantity::integer, is_active, merged_into_product_id)::text
     from public.products where id = 'c1212200-0000-4000-8000-0000000000c1'),
  row(0, false, 'c1212200-0000-4000-8000-0000000000d1'::uuid)::text,
  'C queda sin stock, archivada y unida al juego D'
);

select ok(
  exists (select 1 from public.products
           where id = 'c1212200-0000-4000-8000-0000000000d1'
             and 'PGTAP-CJ-C3'::text = any(alternate_codes)),
  'el código de C encuentra el juego D'
);

select ok(
  not exists (select 1 from public.products
               where id = 'c1212200-0000-4000-8000-0000000000d1'
                 and 'man'::text = any(alternate_codes)),
  'un código de barras sin dígitos no pasa al juego'
);

select is(
  (select count(*)::integer from public.product_url_aliases a
    where a.product_id = 'c1212200-0000-4000-8000-0000000000d1'
      and a.source = 'merged_product'),
  1,
  'la dirección web de C lleva al juego D'
);

select is(
  public.get_full_sets_count('c1212200-0000-4000-8000-0000000000d1'),
  3,
  'el juego D vende 3'
);

-- 21-23: lo que llega después a C pasa a las piezas de D.
set constraints zzz_product_merge_sweep immediate;
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set stock_quantity = 1, inventory_qty = 1
 where id = 'c1212200-0000-4000-8000-0000000000c1';
insert into public.stock_movements (
  tenant_id, product_id, type, movement_type, quantity, reference, notes,
  date, created_at, updated_at, stock_before, stock_after
) values (
  'c1212200-0000-4000-8000-000000000001', 'c1212200-0000-4000-8000-0000000000c1',
  'IN', 'sales_invoice_reversal', 1,
  'sales_invoice:c1212200-0000-4000-8000-0000000005c1', 'Venta anulada',
  now(), now(), now(), 0, 1
);
select set_config('app.skip_stock_adjustment_trigger', '', true);

select is(
  (select stock_quantity::integer from public.products
    where id = 'c1212200-0000-4000-8000-0000000000c1'),
  0,
  'lo que volvió a C sale de C'
);

select is(
  (select jsonb_agg(p.stock_quantity::integer order by c.component_position)
     from public.product_set_components c
     join public.products p on p.id = c.component_product_id
    where c.set_product_id = 'c1212200-0000-4000-8000-0000000000d1'),
  '[4, 4]'::jsonb,
  'y entra a las piezas del juego D'
);

select is(
  (select count(*)::integer from public.product_merge_sweep_failures f
    where f.product_id = 'c1212200-0000-4000-8000-0000000000c1'),
  0,
  'sin fallos anotados'
);

-- 24-26: E se convierte después de una venta y una compra; anularlas va a
-- sus piezas.
select lives_ok(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000e1', 'build_here', null, 'frontRear',
      '[{"label":"Delantero","name":"Tapabarro Delantero Prueba","sku":"PGTAP-CJ-E-F","quantity_in_set":1,"cost_ratio":0.5,"price":6000},
        {"label":"Trasero","name":"Tapabarro Trasero Prueba","sku":"PGTAP-CJ-E-R","quantity_in_set":1,"cost_ratio":0.5,"price":6000}]'::jsonb,
      null, 'pgtap-convert-e')$$,
  'E se arma como juego con sus 6 unidades'
);

select lives_ok(
  $$select public.restore_sales_invoice_inventory(jsonb_populate_record(
      null::public.sales_invoices,
      jsonb_build_object(
        'id', 'c1212200-0000-4000-8000-0000000005a1',
        'tenant_id', 'c1212200-0000-4000-8000-000000000001',
        'invoice_number', 'PGTAP-V1')))$$,
  'anular la venta de antes no choca con el juego'
);

select lives_ok(
  $$select public.restore_purchase_invoice_inventory(jsonb_populate_record(
      null::public.purchase_invoices,
      jsonb_build_object(
        'id', 'c1212200-0000-4000-8000-0000000005b1',
        'tenant_id', 'c1212200-0000-4000-8000-000000000001',
        'invoice_number', 'PGTAP-C1')))$$,
  'anular la compra de antes tampoco'
);

select is(
  (select jsonb_build_object(
            'e', (select stock_quantity::integer from public.products
                   where id = 'c1212200-0000-4000-8000-0000000000e1'),
            'pieces', (select jsonb_agg(p.stock_quantity::integer order by p.sku)
                         from public.products p
                        where p.parent_set_id = 'c1212200-0000-4000-8000-0000000000e1'))),
  '{"e": 0, "pieces": [6, 6]}'::jsonb,
  'la venta vuelve 2 a cada pieza y la compra saca 2: el juego sigue en 0 y las piezas en 6'
);

-- 27-30: lo que no se puede.
select throws_like(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000a1', 'build_here', null, null,
      '[{"label":"Uno","name":"Uno","sku":"PGTAP-CJ-A-X","quantity_in_set":1}]'::jsonb,
      null, 'pgtap-again')$$,
  'Ya es un juego',
  'un juego no se vuelve a convertir'
);

select throws_like(
  $$select public.convert_product_to_set_v1(
      (select id from public.products where sku = 'PGTAP-CJ-A-L'), 'build_here', null, null,
      '[{"label":"Uno","name":"Uno","sku":"PGTAP-CJ-A-L-X","quantity_in_set":1}]'::jsonb,
      null, 'pgtap-piece')$$,
  'Es pieza del juego PGTAP-CJ-A',
  'una pieza no se convierte'
);

select throws_like(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000f1', 'join_existing',
      'c1212200-0000-4000-8000-0000000000f1', null, null, null, 'pgtap-self')$$,
  'Elija otro juego',
  'una ficha no se une a sí misma'
);

select throws_like(
  $$select public.convert_product_to_set_v1(
      'c1212200-0000-4000-8000-0000000000f1', 'build_here', null, null,
      '[{"label":"Uno","name":"Cadena Uno","sku":"PGTAP-CJ-A-L","quantity_in_set":1}]'::jsonb,
      null, 'pgtap-sku')$$,
  'El código PGTAP-CJ-A-L ya está en uso',
  'un código que ya existe no se repite'
);

select * from finish();
rollback;
