-- 20261231640000: what the public products of a category say they fit.
begin;

select plan(12);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Fixtures without triggers.
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('e64a0000-0000-4000-8000-000000000001', 'Tienda de medidas', 'medidas@example.invalid', 'America/Santiago', true),
  ('e64a0000-0000-4000-8000-000000000002', 'Otra tienda', 'otra-medidas@example.invalid', 'America/Santiago', true);

insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order)
values
  ('e64a3000-0000-4000-8000-000000000001', 'e64a0000-0000-4000-8000-000000000001', 'Cámaras', 'Cámaras', null, 0, true, true, 1),
  ('e64a3000-0000-4000-8000-000000000002', 'e64a0000-0000-4000-8000-000000000001', 'Neumáticos', 'Neumáticos', null, 0, true, true, 2),
  ('e64a3000-0000-4000-8000-000000000003', 'e64a0000-0000-4000-8000-000000000002', 'Cámaras', 'Cámaras', null, 0, true, true, 1);

insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, category_id
)
select ('e64a2000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid,
       tenant, name, 'E64-' || n, 4000, 1600, 19, 'product', false, true, 3, 3,
       active, published, shown, category
  from (values
    (1, 'e64a0000-0000-4000-8000-000000000001'::uuid, 'Cámara de dos aros', true, true, true, 'e64a3000-0000-4000-8000-000000000001'::uuid),
    (2, 'e64a0000-0000-4000-8000-000000000001', 'Cámara mal cargada', true, true, true, 'e64a3000-0000-4000-8000-000000000001'),
    (3, 'e64a0000-0000-4000-8000-000000000001', 'Cámara sin publicar', true, false, true, 'e64a3000-0000-4000-8000-000000000001'),
    (4, 'e64a0000-0000-4000-8000-000000000001', 'Cámara archivada', false, true, true, 'e64a3000-0000-4000-8000-000000000001'),
    (5, 'e64a0000-0000-4000-8000-000000000001', 'Cámara fuera del sitio', true, true, false, 'e64a3000-0000-4000-8000-000000000001'),
    (6, 'e64a0000-0000-4000-8000-000000000001', 'Cámara con dato de neumático', true, true, true, 'e64a3000-0000-4000-8000-000000000001'),
    (7, 'e64a0000-0000-4000-8000-000000000001', 'Neumático', true, true, true, 'e64a3000-0000-4000-8000-000000000002'),
    (8, 'e64a0000-0000-4000-8000-000000000001', 'Neumático sin ancho', true, true, true, 'e64a3000-0000-4000-8000-000000000002'),
    (9, 'e64a0000-0000-4000-8000-000000000002', 'Cámara de otra tienda', true, true, true, 'e64a3000-0000-4000-8000-000000000003'),
    (10, 'e64a0000-0000-4000-8000-000000000001', 'Cámara con la lista rota', true, true, true, 'e64a3000-0000-4000-8000-000000000001')
  ) fixture(n, tenant, name, active, published, shown, category);

insert into public.spec_definitions (id, tenant_id, key, label, data_type, is_filterable, is_customer_visible)
values
  ('e64a5000-0000-4000-8000-000000000001', 'e64a0000-0000-4000-8000-000000000001', 'bead_seat_diameter_mm', 'Aro (prueba)', 'number', true, true),
  ('e64a5000-0000-4000-8000-000000000002', 'e64a0000-0000-4000-8000-000000000001', 'tire_width_mm', 'Ancho (prueba)', 'number', true, true),
  ('e64a5000-0000-4000-8000-000000000003', 'e64a0000-0000-4000-8000-000000000001', 'tube_fit_rows', 'Medidas que cubre (prueba)', 'json', false, true),
  ('e64a5000-0000-4000-8000-000000000004', 'e64a0000-0000-4000-8000-000000000001', 'valve_standard', 'Válvula (prueba)', 'single_select', true, true),
  ('e64a5000-0000-4000-8000-000000000005', 'e64a0000-0000-4000-8000-000000000002', 'tube_fit_rows', 'Medidas que cubre (otra)', 'json', false, true);

insert into public.spec_definition_values (id, tenant_id, spec_definition_id, code, label, sort_order, is_active)
values
  ('e64a7000-0000-4000-8000-000000000001', 'e64a0000-0000-4000-8000-000000000001', 'e64a5000-0000-4000-8000-000000000004', 'presta', 'Francesa (Presta)', 1, true),
  ('e64a7000-0000-4000-8000-000000000002', 'e64a0000-0000-4000-8000-000000000001', 'e64a5000-0000-4000-8000-000000000004', 'schrader', 'Auto (Schrader / americana)', 2, true);

create function pg_temp.tube(p_product integer, p_rows jsonb, p_tenant integer default 1, p_definition integer default 3)
returns void language sql as $$
  insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_json)
  values (('e64a0000-0000-4000-8000-' || lpad(p_tenant::text, 12, '0'))::uuid, 'product',
          ('e64a2000-0000-4000-8000-' || lpad(p_product::text, 12, '0'))::uuid,
          ('e64a5000-0000-4000-8000-' || lpad(p_definition::text, 12, '0'))::uuid,
          jsonb_build_object('rows', p_rows));
$$;
create function pg_temp.one_row(p_rim text, p_min text, p_max text)
returns jsonb language sql as $$
  select jsonb_build_object('values', jsonb_build_object(
    'bead_seat_diameter_mm', p_rim, 'width_min_mm', p_min, 'width_max_mm', p_max));
$$;
create function pg_temp.measure(p_product integer, p_definition integer, p_value numeric, p_scope text default null)
returns void language sql as $$
  insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number, subject_scope)
  values ('e64a0000-0000-4000-8000-000000000001', 'product',
          ('e64a2000-0000-4000-8000-' || lpad(p_product::text, 12, '0'))::uuid,
          ('e64a5000-0000-4000-8000-' || lpad(p_definition::text, 12, '0'))::uuid, p_value, p_scope);
$$;
create function pg_temp.valve(p_product integer, variadic p_options integer[])
returns void language sql as $$
  with fact as (
    insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id)
    values ('e64a0000-0000-4000-8000-000000000001', 'product',
            ('e64a2000-0000-4000-8000-' || lpad(p_product::text, 12, '0'))::uuid,
            'e64a5000-0000-4000-8000-000000000004')
    returning id
  )
  insert into public.spec_fact_values (fact_id, value_id)
  select fact.id, ('e64a7000-0000-4000-8000-' || lpad(option::text, 12, '0'))::uuid
    from fact cross join unnest(p_options) option;
$$;

select pg_temp.tube(1, jsonb_build_array(
  pg_temp.one_row('622', '28', '45'), pg_temp.one_row('584', '50.8', '60')));
select pg_temp.valve(1, 1);
select pg_temp.tube(2, jsonb_build_array(
  pg_temp.one_row('622mm', '28', '45'), pg_temp.one_row('622', 'x', '45'),
  pg_temp.one_row('622', '45', '28'), pg_temp.one_row('0', '28', '45'),
  pg_temp.one_row('559', '47', '57')));
-- Two options on the sheet: it does not say which.
select pg_temp.valve(2, 1, 2);
select pg_temp.tube(n, jsonb_build_array(pg_temp.one_row('622', '28', '45'))) from generate_series(3, 5) n;
select pg_temp.tube(6, jsonb_build_array(pg_temp.one_row('622', '28', '45')));
select pg_temp.measure(6, 1, 622);
select pg_temp.measure(6, 2, 32);
select pg_temp.valve(6, 2);
select pg_temp.measure(7, 1, 622);
select pg_temp.measure(7, 2, 57);
select pg_temp.measure(7, 2, 99, 'rear');
select pg_temp.measure(8, 1, 559);
select pg_temp.tube(9, jsonb_build_array(pg_temp.one_row('622', '28', '45')), 2, 5);
-- A tube whose list says nothing is no tyre, though its sheet has a rim and a
-- width.
select pg_temp.tube(10, '"no"'::jsonb);
select pg_temp.measure(10, 1, 622);
select pg_temp.measure(10, 2, 32);

set local session_replication_role = origin;

create function pg_temp.sizes(p_tenant integer, variadic p_categories integer[])
returns text language sql as $$
  select string_agg(
           right(read.product_id::text, 1) || ': ' || read.rim_mm || ' '
             || read.width_min_mm || '-' || read.width_max_mm
             || coalesce(' ' || read.valve, ''),
           ' | ' order by read.product_id, read.rim_mm)
    from public.get_public_product_size_fits_v1(
           ('e64a0000-0000-4000-8000-' || lpad(p_tenant::text, 12, '0'))::uuid,
           array(select ('e64a3000-0000-4000-8000-' || lpad(c::text, 12, '0'))::uuid from unnest(p_categories) c)
         ) read;
$$;

set local role anon;

select is(
  pg_temp.sizes(1, 1),
  '1: 584 50.8-60 Francesa (Presta) | 1: 622 28-45 Francesa (Presta) | 2: 559 47-57 | 6: 622 28-45 Auto (Schrader / americana)',
  'a visitor reads the tubes on show: a row for each rim, and the valve when the sheet says one'
);
select is(
  pg_temp.sizes(1, 2),
  '7: 622 57-57',
  'a tyre is its rim and its one width; one without a width is left out'
);
select is(
  pg_temp.sizes(1, 1, 2),
  pg_temp.sizes(1, 1) || ' | ' || pg_temp.sizes(1, 2),
  'two categories at once are the two together'
);
select is(pg_temp.sizes(1, 3), null, 'another shop''s category answers nothing');
select is(pg_temp.sizes(2, 1), null, 'nor does this one''s for another shop');
select is(pg_temp.sizes(2, 3), '9: 622 28-45', 'each shop reads its own');

select is(
  (select count(*) from public.get_public_product_size_fits_v1('e64a0000-0000-4000-8000-000000000001', '{}')),
  0::bigint, 'no category is not the whole shop');
select is(
  (select count(*) from public.get_public_product_size_fits_v1('e64a0000-0000-4000-8000-000000000001', null)),
  0::bigint, 'nor is an unknown one');
select is(
  (select count(*) from public.get_public_product_size_fits_v1(
     'e64a0000-0000-4000-8000-000000000001',
     array_fill('e64a3000-0000-4000-8000-000000000001'::uuid, array[13]))),
  0::bigint, 'a page asks for a category or two, never for every one');

reset role;

-- A fact the shop keeps for itself is not told.
update public.spec_definitions set is_customer_visible = false
 where id = 'e64a5000-0000-4000-8000-000000000004';
select is(
  pg_temp.sizes(1, 1),
  '1: 584 50.8-60 | 1: 622 28-45 | 2: 559 47-57 | 6: 622 28-45',
  'a valve kept from customers is not told'
);
update public.spec_definitions set is_customer_visible = false
 where id = 'e64a5000-0000-4000-8000-000000000003';
select is(
  pg_temp.sizes(1, 1), '6: 622 32-32 | 0: 622 32-32',
  'nor are the sizes of a tube: what is left is what else its sheet says');

select ok(
  not exists (
    select 1 from pg_proc p, aclexplode(p.proacl) entry
     where p.oid = 'public.get_public_product_size_fits_v1(uuid,uuid[])'::regprocedure
       and entry.grantee = 0),
  'only the store''s own roles may ask');

select * from finish();
rollback;
