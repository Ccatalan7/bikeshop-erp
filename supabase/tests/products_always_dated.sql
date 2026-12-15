begin;

select no_plan();

-- Todo producto dice cuándo cambió por última vez (20261215213512). Sin esa
-- fecha la ficha del ERP no abría ni dejaba guardar: 127 productos creados
-- por SQL estaban así el 2026-12-15.

insert into public.tenants (id, shop_name, currency, timezone, is_active) values
  ('c3a00000-0000-4000-8000-000000000001', 'Taller fechas', 'CLP', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claim.role', 'service_role', true);

insert into public.products (id, tenant_id, name, sku, price, cost, product_type) values
  ('c3a00000-0000-4000-8000-000000000011', 'c3a00000-0000-4000-8000-000000000001',
   'Sin fecha', 'FEC-1', 1000, 500, 'product');
-- Un respaldo viejo trae la fecha vacía: se restaura igual.
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, updated_at) values
  ('c3a00000-0000-4000-8000-000000000012', 'c3a00000-0000-4000-8000-000000000001',
   'Fecha vacía', 'FEC-2', 1000, 500, 'product', null),
  ('c3a00000-0000-4000-8000-000000000013', 'c3a00000-0000-4000-8000-000000000001',
   'Con su fecha', 'FEC-3', 1000, 500, 'product', '2020-01-02T03:04:05+00');

select is(
  (select array_agg(sku || ' ' || (updated_at = now()) order by sku)
     from public.products where tenant_id = 'c3a00000-0000-4000-8000-000000000001'),
  array['FEC-1 true', 'FEC-2 true', 'FEC-3 false'],
  'a product without a date, or with an empty one, is dated now; its own date is kept');
select is(
  (select updated_at from public.products where sku = 'FEC-3'
      and tenant_id = 'c3a00000-0000-4000-8000-000000000001'),
  '2020-01-02T03:04:05+00'::timestamptz,
  'the date a write brings is the one that stays');

update public.products set updated_at = null
 where id = 'c3a00000-0000-4000-8000-000000000013';
select is(
  (select updated_at from public.products where id = 'c3a00000-0000-4000-8000-000000000013'),
  now(),
  'nobody can empty it');

select ok(
  not has_function_privilege('authenticated', 'public.products_always_dated_v1()', 'EXECUTE')
  and not has_function_privilege('anon', 'public.products_always_dated_v1()', 'EXECUTE'),
  'its trigger is nobody''s command');

select * from finish();
rollback;
