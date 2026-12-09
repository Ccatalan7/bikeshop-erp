-- R-30: creating a shop does not leave the rest of the transaction acting as
-- the shop. Transactional; rolled back at the end.
begin;
select plan(3);

select set_config('request.jwt.claim.sub', '5e370000-0000-4000-8000-000000000099', true);

insert into public.tenants (id, shop_name)
values ('5e370000-0000-4000-8000-000000000001', 'Seed caller probe');

select is(
  auth.uid(),
  '5e370000-0000-4000-8000-000000000099'::uuid,
  'after creating a shop, whoever was acting is still the one acting'
);

select is(
  (select array_agg(code order by code) from public.payment_methods
    where tenant_id = '5e370000-0000-4000-8000-000000000001'
      and code in ('cash', 'transfer', 'check', 'card', 'mercadopago')),
  array['card', 'cash', 'check', 'mercadopago', 'transfer']::text[],
  'the seed still writes its five payment methods for the new shop'
);

select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name)
values ('5e370000-0000-4000-8000-000000000002', 'Seed caller probe 2');

select is(
  auth.uid(),
  null::uuid,
  'with nobody acting, nobody is acting after the seed either'
);

select * from finish();
rollback;
