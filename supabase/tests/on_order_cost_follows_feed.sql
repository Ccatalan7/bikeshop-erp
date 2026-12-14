begin;

select plan(15);

-- El costo de lo que se vende a pedido sigue al del proveedor
-- (20261214100000). Un producto a pedido guardaba el costo del día que se
-- publicó: con la oferta terminada se vendía bajo el costo y la regla que lo
-- impide comparaba con un costo viejo. Todo es sintético y se deshace al final.
--
-- Corre contra la forma de producción (scripts/db/test_production_shape.sh).

insert into public.tenants (id, shop_name, currency, timezone) values
  ('c7b00000-0000-4000-8000-000000000001', 'Taller costos', 'CLP', 'America/Santiago'),
  ('c7b00000-0000-4000-8000-000000000002', 'Otro taller', 'CLP', 'America/Santiago');

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.suppliers (id, tenant_id, name, rut) values
  ('c7b00000-0000-4000-8000-000000000011', 'c7b00000-0000-4000-8000-000000000001',
   'Distribuidor con lector', '76.555.666-7'),
  ('c7b00000-0000-4000-8000-000000000012', 'c7b00000-0000-4000-8000-000000000002',
   'Distribuidor del otro taller', '76.555.667-5');

insert into public.supplier_catalog_feeds (
  id, tenant_id, supplier_id, format, endpoint_template, account_discount_percent
) values
  ('c7b00000-0000-4000-8000-0000000000a1', 'c7b00000-0000-4000-8000-000000000001',
   'c7b00000-0000-4000-8000-000000000011', 'mkr_csv_v1',
   'https://proveedor.example.cl/api/endpoint?token={token}', 5);

insert into public.products (
  id, tenant_id, name, sku, supplier_code, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level,
  is_active, is_published, show_on_website, supplier_id
)
select ('c7b00000-0000-4000-8000-0000000001' || lpad(x.n::text, 2, '0'))::uuid, x.tenant::uuid,
       x.name, x.sku, x.code, x.price, x.cost, 19, 'product', false, true, x.stock, x.stock, 0, 0,
       true, true, true, x.supplier::uuid
  from (values
    (1, 'c7b00000-0000-4000-8000-000000000001', 'Motor sin oferta', 'M1', 'S1', 1300, 1000, 0,
     'c7b00000-0000-4000-8000-000000000011'),
    (2, 'c7b00000-0000-4000-8000-000000000001', 'Casco con oferta', 'M2', 'S2', 5000, 1000, 0,
     'c7b00000-0000-4000-8000-000000000011'),
    (3, 'c7b00000-0000-4000-8000-000000000001', 'Cadena con tarjeta de costo', 'M3', 'S3', 5000, 1000, 0,
     'c7b00000-0000-4000-8000-000000000011'),
    (4, 'c7b00000-0000-4000-8000-000000000001', 'Cadena con stock', 'M4', 'S4', 5000, 1000, 2,
     'c7b00000-0000-4000-8000-000000000011'),
    (5, 'c7b00000-0000-4000-8000-000000000001', 'Ya no se vende a pedido', 'M5', 'S5', 5000, 1000, 0,
     'c7b00000-0000-4000-8000-000000000011'),
    (6, 'c7b00000-0000-4000-8000-000000000001', 'Candado por código de barras', '7800000000066', null, 5000, 1000, 0,
     'c7b00000-0000-4000-8000-000000000011'),
    (7, 'c7b00000-0000-4000-8000-000000000001', 'Sin precio en el archivo', 'M7', 'S7', 5000, 1000, 0,
     'c7b00000-0000-4000-8000-000000000011'),
    (8, 'c7b00000-0000-4000-8000-000000000002', 'El mismo código en otro taller', 'M8', 'S1', 5000, 1000, 0,
     'c7b00000-0000-4000-8000-000000000012')
  ) as x(n, tenant, name, sku, code, price, cost, stock, supplier);

insert into public.product_on_order_terms (product_id, tenant_id, supplier_id, lead_days_min, lead_days_max, is_active)
select p.id, p.tenant_id, p.supplier_id, 3, 5, p.sku <> 'M5'
  from public.products p
 where p.tenant_id in ('c7b00000-0000-4000-8000-000000000001', 'c7b00000-0000-4000-8000-000000000002');

-- M3 ya entró a la bodega: su promedio lo lleva la tarjeta de costo.
set local session_replication_role = replica;
insert into public.product_cost_ledger (
  movement_id, tenant_id, root_product_id, product_id, seq, occurred_at, direction, quantity,
  unit_cost, cost_source, average_cost_after, stock_after, value_after
) values (
  'c7b00000-0000-4000-8000-0000000000e1', 'c7b00000-0000-4000-8000-000000000001',
  'c7b00000-0000-4000-8000-000000000103', 'c7b00000-0000-4000-8000-000000000103',
  1, now(), 'in', 1, 1000, 'purchase', 1000, 0, 0
);
set local session_replication_role = origin;

create function pg_temp.read_feed(p_rows jsonb, p_skus text[]) returns jsonb
language plpgsql as $$
declare
  v_run uuid;
begin
  insert into public.supplier_catalog_feed_runs (tenant_id, feed_id, status, lease_until)
  values ('c7b00000-0000-4000-8000-000000000001', 'c7b00000-0000-4000-8000-0000000000a1',
          'running', clock_timestamp() + interval '3 minutes')
  returning id into v_run;
  perform public.apply_supplier_catalog_feed_rows_v1(v_run, p_rows);
  return public.finish_supplier_catalog_feed_run_v1(v_run, p_skus);
end;
$$;
create function pg_temp.cost_of(p_sku text) returns numeric
language sql stable as $$
  select p.cost from public.products p
   where p.tenant_id = 'c7b00000-0000-4000-8000-000000000001' and p.sku = p_sku
$$;

-- ["código","producto","barras",stock,neto,antes,oferta,sugerido,"huella"]
create temp table lectura as select '[
  ["S1",null,null,50,"1000.00","1000.00","1000.00","2000.00","a"],
  ["S2",null,null,50,"2000.00","2000.00","1400.00","3000.00","b"],
  ["S3",null,null,50,"2000.00","2000.00","2000.00","3000.00","c"],
  ["S4",null,null,50,"2000.00","2000.00","2000.00","3000.00","d"],
  ["S5",null,null,50,"2000.00","2000.00","2000.00","3000.00","e"],
  ["S6",null,"7800000000066",50,"3000.00",null,null,"4000.00","f"],
  ["S7",null,null,50,"0",null,null,"4000.00","g"]
]'::jsonb as filas;

select is(
  pg_temp.read_feed((select filas from lectura), array['S1','S2','S3','S4','S5','S6','S7']) ->> 'status',
  'ok', 'la lectura se cierra bien'
);
select is(pg_temp.cost_of('M1'), 950::numeric, 'sin oferta real, el costo es la lista menos el descuento de la cuenta');
select is(pg_temp.cost_of('M2'), 1400::numeric, 'con oferta real, el costo es la oferta, sin sumar los descuentos');
select is(pg_temp.cost_of('M3'), 1000::numeric, 'un producto con tarjeta de costo conserva su promedio');
select is(pg_temp.cost_of('M4'), 1000::numeric, 'uno con stock tampoco se toca');
select is(pg_temp.cost_of('M5'), 1000::numeric, 'uno que ya no se vende a pedido tampoco');
select is(pg_temp.cost_of('7800000000066'), 2850::numeric, 'cruza también por código de barras');
select is(pg_temp.cost_of('M7'), 1000::numeric, 'un precio en cero del archivo no borra el costo');
select is(
  (select cost from public.products where id = 'c7b00000-0000-4000-8000-000000000108'),
  1000::numeric, 'el mismo código en otro taller no cambia'
);

-- M1 se vende a $1.300 y cuesta $950 + IVA: se puede vender.
select is(
  (select public.catalog_product_web_block_v1(p, '{}'::jsonb) from public.products p
    where p.id = 'c7b00000-0000-4000-8000-000000000101'),
  null, 'con el costo al día y el precio sobre él, se vende'
);

-- Sin cambios, la segunda lectura no reescribe ningún producto.
create temp table antes as
select p.id, p.xmin::text as version from public.products p
 where p.tenant_id = 'c7b00000-0000-4000-8000-000000000001';
select pg_temp.read_feed((select filas from lectura), array['S1','S2','S3','S4','S5','S6','S7']);
select is(
  (select count(*) from public.products p join antes a on a.id = p.id where p.xmin::text <> a.version),
  0::bigint, 'una lectura sin cambios de precio no reescribe productos'
);

-- Al proveedor se le acaba la oferta: M1 pasa a costar $1.900 + IVA.
select pg_temp.read_feed(
  jsonb_set((select filas from lectura), '{0}', '["S1",null,null,50,"2000.00","2000.00","2000.00","3000.00","a2"]'),
  array['S1','S2','S3','S4','S5','S6','S7']
);
select is(pg_temp.cost_of('M1'), 1900::numeric, 'el costo sube con el del proveedor');
select is(
  (select public.catalog_product_web_block_v1(p, '{}'::jsonb) from public.products p
    where p.id = 'c7b00000-0000-4000-8000-000000000101'),
  'below_cost', 'y el producto deja de venderse hasta que su precio lo cubra'
);

-- Si el paso del costo falla, la lectura queda cerrada igual.
create function pg_temp.no_dejar() returns trigger language plpgsql as $$
begin
  raise exception 'alguien tiene tomado el producto';
end;
$$;
create trigger aaa_no_dejar before update of cost on public.products
  for each row execute function pg_temp.no_dejar();
select is(
  pg_temp.read_feed(
    jsonb_set((select filas from lectura), '{0}', '["S1",null,null,7,"4000.00","4000.00","4000.00","6000.00","a3"]'),
    array['S1','S2','S3','S4','S5','S6','S7']
  ) ->> 'status',
  'ok', 'un costo que no se pudo guardar no detiene la lectura del stock'
);
select is(
  (select stock from public.supplier_catalog_feed_items
    where feed_id = 'c7b00000-0000-4000-8000-0000000000a1' and supplier_sku = 'S1'),
  7, 'y el stock de esa lectura queda guardado'
);

select * from finish();
rollback;
