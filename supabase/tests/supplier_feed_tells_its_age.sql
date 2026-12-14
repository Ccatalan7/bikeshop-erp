begin;

select plan(25);

-- Un segundo formato de feed, la reserva propia de cada proveedor y la edad de
-- su archivo (20261214220000). Todo es sintético y se deshace al final.
--
-- Corre contra la forma de producción (scripts/db/test_production_shape.sh).

insert into public.tenants (id, shop_name, currency, timezone) values
  ('c7c00000-0000-4000-8000-000000000001', 'Taller variantes', 'CLP', 'America/Santiago');

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.suppliers (id, tenant_id, name, rut) values
  ('c7c00000-0000-4000-8000-000000000011', 'c7c00000-0000-4000-8000-000000000001', 'Con archivo de variantes', '76.555.668-3'),
  ('c7c00000-0000-4000-8000-000000000012', 'c7c00000-0000-4000-8000-000000000001', 'Con la regla de siempre', '76.555.669-1');

-- 1. El feed
insert into public.supplier_catalog_feeds (
  id, tenant_id, supplier_id, format, endpoint_template, account_discount_percent,
  reserve_units, max_source_age_hours
) values
  ('c7c00000-0000-4000-8000-0000000000a1', 'c7c00000-0000-4000-8000-000000000001',
   'c7c00000-0000-4000-8000-000000000011', 'variants_csv_v1', 'https://gist.githubusercontent.com/{token}', 0, 2, 30),
  ('c7c00000-0000-4000-8000-0000000000a2', 'c7c00000-0000-4000-8000-000000000001',
   'c7c00000-0000-4000-8000-000000000012', 'mkr_csv_v1', 'https://mkr.cl/api/endpoint?token={token}', 0, null, null);
select pass('un feed acepta el formato de variantes, con su reserva y su edad');
select throws_ok(
  $$update public.supplier_catalog_feeds set format = 'otro_v1' where id = 'c7c00000-0000-4000-8000-0000000000a1'$$,
  '23514', null, 'un formato que ningún lector conoce no entra'
);
select throws_ok(
  $$update public.supplier_catalog_feeds set reserve_units = -1 where id = 'c7c00000-0000-4000-8000-0000000000a1'$$,
  '23514', null, 'la reserva no es negativa'
);
select throws_ok(
  $$update public.supplier_catalog_feeds set max_source_age_hours = 0 where id = 'c7c00000-0000-4000-8000-0000000000a1'$$,
  '23514', null, 'la edad es de una hora o más'
);

insert into public.products (
  id, tenant_id, name, sku, supplier_code, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level,
  is_active, is_published, show_on_website, supplier_id
)
select ('c7c00000-0000-4000-8000-0000000001' || lpad(x.n::text, 2, '0'))::uuid, 'c7c00000-0000-4000-8000-000000000001',
       x.name, x.sku, x.sku, x.price, 1000, 19, 'product', false, true, 0, 0, 0, 0, true, true, true, x.supplier::uuid
  from (values
    (1, 'Rueda armada', 'V1', 193660, 'c7c00000-0000-4000-8000-000000000011'),
    (2, 'Cuadro caro', 'V2', 249990, 'c7c00000-0000-4000-8000-000000000011'),
    (3, 'Maza con dos', 'V3', 69990, 'c7c00000-0000-4000-8000-000000000011'),
    (4, 'Maza con tres', 'V4', 69990, 'c7c00000-0000-4000-8000-000000000011'),
    (5, 'Cadena con cinco', 'W1', 69990, 'c7c00000-0000-4000-8000-000000000012'),
    (6, 'Cadena con seis', 'W2', 69990, 'c7c00000-0000-4000-8000-000000000012')
  ) as x(n, name, sku, price, supplier);
insert into public.product_on_order_terms (product_id, tenant_id, supplier_id, lead_days_min, lead_days_max, is_active)
select p.id, p.tenant_id, p.supplier_id, 3, 7, true
  from public.products p where p.tenant_id = 'c7c00000-0000-4000-8000-000000000001';

create function pg_temp.read_feed(p_feed uuid, p_rows jsonb, p_written text default null) returns uuid
language plpgsql as $$
declare
  v_run uuid;
begin
  insert into public.supplier_catalog_feed_runs (tenant_id, feed_id, status, lease_until)
  values ('c7c00000-0000-4000-8000-000000000001', p_feed, 'running', clock_timestamp() + interval '3 minutes')
  returning id into v_run;
  perform public.apply_supplier_catalog_feed_rows_v1(v_run, p_rows);
  perform public.finish_supplier_catalog_feed_run_v1(
    v_run, (select array_agg(r.value->>0) from jsonb_array_elements(p_rows) r),
    jsonb_strip_nulls(jsonb_build_object('http_status', 200, 'written_at_local', p_written)));
  return v_run;
end;
$$;
create function pg_temp.chile(p_at timestamptz) returns text
language sql stable as $$ select to_char(p_at at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') $$;
create function pg_temp.offer(p_sku text) returns integer
language sql stable as $$
  select o.max_quantity
    from public.products p
    cross join lateral public.product_on_order_offer_internal_v1(p.tenant_id, array[p.id]) o
   where p.tenant_id = 'c7c00000-0000-4000-8000-000000000001' and p.sku = p_sku
$$;

-- 2. La reserva propia y la de siempre
create temp table filas as select '[
  ["V1","rueda",null,5,"130000.00",null,null,"162739.50","a"],
  ["V2","cuadro",null,10,"147053.00",null,null,"210075.63","b"],
  ["V3","maza",null,2,"41170.00",null,null,"58815.13","c"],
  ["V4","maza",null,3,"41170.00",null,null,"58815.13","d"]
]'::jsonb as v, '[
  ["W1",null,null,5,"30000.00",null,null,"58815.13","a"],
  ["W2",null,null,6,"30000.00",null,null,"58815.13","b"]
]'::jsonb as w;
select isnt(
  pg_temp.read_feed('c7c00000-0000-4000-8000-0000000000a1', (select v from filas), pg_temp.chile(now() - interval '3 hours')),
  null, 'la lectura del archivo de variantes cierra'
);
select isnt(
  pg_temp.read_feed('c7c00000-0000-4000-8000-0000000000a2', (select w from filas)),
  null, 'la del formato de siempre, que no dice su hora, también'
);
select is(pg_temp.offer('V1'), 3, 'una rueda que el proveedor corta en 5 se vende: se le dejan 2');
select is(pg_temp.offer('V2'), 2, 'el tope por compra de lo caro no cambia');
select is(pg_temp.offer('V3'), null, 'con 2 no se vende');
select is(pg_temp.offer('V4'), 1, 'con 3, de a una');
select is(pg_temp.offer('W1'), null, 'el otro proveedor sigue con su reserva de 5: con 5 no se vende');
select is(pg_temp.offer('W2'), 1, 'y con 6, de a una');

-- 3. La edad del archivo
select is(
  (select date_trunc('minute', source_written_at) from public.supplier_catalog_feeds where id = 'c7c00000-0000-4000-8000-0000000000a1'),
  date_trunc('minute', now() - interval '3 hours'), 'la hora del archivo se guarda en la hora del taller'
);
select is(
  (select source_written_at from public.supplier_catalog_feeds where id = 'c7c00000-0000-4000-8000-0000000000a2'),
  null, 'un formato que no dice su hora la deja vacía'
);
-- Lo que contesta el asistente: de cuándo es el stock (20261214223000).
select is(
  (select date_trunc('minute', (feed.value ->> 'readAt')::timestamptz)
     from jsonb_array_elements(private.supplier_feed_stock_v1('c7c00000-0000-4000-8000-000000000001', array['rueda'], null, 5)) feed
    where feed.value ->> 'entityId' = 'c7c00000-0000-4000-8000-000000000011'),
  date_trunc('minute', now() - interval '3 hours'), 'el asistente recibe la hora del archivo y no la de la lectura'
);
select is(
  (select (feed.value ->> 'readAt')::timestamptz
     from jsonb_array_elements(private.supplier_feed_stock_v1('c7c00000-0000-4000-8000-000000000001', array['rueda'], null, 5)) feed
    where feed.value ->> 'entityId' = 'c7c00000-0000-4000-8000-000000000012'),
  (select last_ok_at from public.supplier_catalog_feeds where id = 'c7c00000-0000-4000-8000-0000000000a2'),
  'y si el archivo no la dice, la de la lectura'
);
select lives_ok(
  $$select pg_temp.read_feed('c7c00000-0000-4000-8000-0000000000a1', (select v from filas), pg_temp.chile(now() - interval '29 hours'))$$,
  'se lee un archivo de hace 29 horas'
);
select is(pg_temp.offer('V1'), 3, 'con 29 horas todavía se vende');
select lives_ok(
  $$select pg_temp.read_feed('c7c00000-0000-4000-8000-0000000000a1', (select v from filas), pg_temp.chile(now() - interval '31 hours'))$$,
  'la dirección contesta con uno de hace 31 horas'
);
select is(pg_temp.offer('V1'), null, 'recién leído, pero escrito hace 31 horas: no se vende');
select lives_ok(
  $$select pg_temp.read_feed('c7c00000-0000-4000-8000-0000000000a1', (select v from filas), 'ayer')$$,
  'una hora que no se entiende no bota la lectura'
);
select is(pg_temp.offer('V1'), null, 'sin saber la edad de un archivo que debe decirla, no se vende');
select is(
  (select count(*) from (select pg_temp.read_feed('c7c00000-0000-4000-8000-0000000000a1', (select v from filas), pg_temp.chile(now() + interval '5 hours'))) r
    cross join lateral (select 1 from public.supplier_catalog_feeds f where f.id = 'c7c00000-0000-4000-8000-0000000000a1' and f.source_written_at > clock_timestamp()) x),
  0::bigint, 'un reloj adelantado no deja el archivo en el futuro'
);

-- 4. Lo que describe la fila
do $$
declare v_run uuid;
begin
  insert into public.supplier_catalog_feed_runs (tenant_id, feed_id, status, lease_until)
  values ('c7c00000-0000-4000-8000-000000000001', 'c7c00000-0000-4000-8000-0000000000a1', 'running', clock_timestamp() + interval '3 minutes')
  returning id into v_run;
  perform public.apply_supplier_catalog_feed_rows_v1(v_run, '[["V2","cuadro",null,10,"147053.00",null,null,"210075.63","b2"],["V4","maza",null,3,"41170.00",null,null,"58815.13","d2"]]');
  perform public.apply_supplier_catalog_feed_content_v1(v_run, '[
    ["V2","Cuadro Trail · S1","Marca Uno","<p>Aluminio</p>",["https://fotos.example/a.jpg"],"b2",{"model":"cuadro-trail","options":[["Talla","S1"]]}],
    ["V4","Maza · 32H","Marca Uno",null,[],"d2"]
  ]');
end;
$$;
select is(
  (select attributes #>> '{options,0,1}' from public.supplier_catalog_feed_items where feed_id = 'c7c00000-0000-4000-8000-0000000000a1' and supplier_sku = 'V2'),
  'S1', 'la talla queda con su fila'
);
select is(
  (select attributes from public.supplier_catalog_feed_items where feed_id = 'c7c00000-0000-4000-8000-0000000000a1' and supplier_sku = 'V4'),
  null, 'una fila sin atributos, como las del otro formato, se guarda igual'
);

select * from finish();
rollback;
