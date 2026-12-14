-- Archivar una ficha no deja unidades debiendo (20261214190000, R-88).
begin;
select no_plan();

insert into public.tenants(id, shop_name, owner_email) values
('a2149000-0000-4000-8000-000000000001', 'Archivo A', 'owner-archivo@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('a2149000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
  'archivo@example.invalid', '', now(), '{}'::jsonb,
  jsonb_build_object('tenant_id', 'a2149000-0000-4000-8000-000000000001'), now(), now());
insert into public.user_profiles(user_id, tenant_id, role)
values ('a2149000-0000-4000-8000-000000000011', 'a2149000-0000-4000-8000-000000000001', 'admin')
on conflict (user_id, tenant_id) do update set role = excluded.role;

select ok(not has_function_privilege('authenticated',
  'private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamptz,text)', 'EXECUTE'),
  'the count that takes a taller is internal');
select ok(has_function_privilege('authenticated',
  'public.apply_inventory_stock_adjustment(uuid,integer,text,text,text,timestamptz,text)', 'EXECUTE')
  and not has_function_privilege('anon',
  'public.apply_inventory_stock_adjustment(uuid,integer,text,text,text,timestamptz,text)', 'EXECUTE'),
  'and the one the app calls keeps its signature and its door');

-- Cinco fichas: dos bajo cero, una con unidades, una en cero y un servicio.
insert into public.products(id, tenant_id, name, sku, price, cost, product_type, is_service,
  track_stock, inventory_qty, stock_quantity)
values
('a2149000-0000-4000-8000-000000000101', 'a2149000-0000-4000-8000-000000000001',
 'Pastilla vendida sin compra', 'ARCH-1', 5500, 4900, 'product', false, true, 0, 0),
('a2149000-0000-4000-8000-000000000102', 'a2149000-0000-4000-8000-000000000001',
 'Puño vendido sin compra', 'ARCH-2', 7000, 6500, 'product', false, true, 0, 0),
('a2149000-0000-4000-8000-000000000103', 'a2149000-0000-4000-8000-000000000001',
 'Con unidades', 'ARCH-3', 7000, 3000, 'product', false, true, 0, 0),
('a2149000-0000-4000-8000-000000000104', 'a2149000-0000-4000-8000-000000000001',
 'La que se une', 'ARCH-4', 7000, 3000, 'product', false, true, 0, 0);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = qty.value, stock_quantity = qty.value
from (values ('ARCH-1', -4), ('ARCH-2', -2), ('ARCH-3', 3), ('ARCH-4', -5)) qty(sku, value)
where products.tenant_id = 'a2149000-0000-4000-8000-000000000001' and products.sku = qty.sku;
select set_config('app.skip_stock_adjustment_trigger', '', true);
-- Una venta deja historia: con ella «Eliminar» archiva y no borra.
insert into public.stock_movements(tenant_id, product_id, type, movement_type, quantity,
  stock_before, stock_after, notes)
select tenant_id, id, 'OUT', 'sale', inventory_qty, 0, inventory_qty, 'Salida por venta'
from public.products
where tenant_id = 'a2149000-0000-4000-8000-000000000001' and inventory_qty < 0;

select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a2149000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a2149000-0000-4000-8000-000000000011', true);

create temp view ficha as
select product.sku, product.is_active, product.inventory_qty, product.stock_quantity,
  (select count(*)::integer from public.stock_adjustments adjustment
    where adjustment.tenant_id = product.tenant_id and adjustment.product_id = product.id) as conteos,
  (select coalesce(sum(entry.total_debit), 0) from public.journal_entries entry
    join public.stock_adjustments adjustment on adjustment.id::text = entry.source_reference
    where entry.tenant_id = product.tenant_id and entry.source_module = 'stock_adjustment'
      and adjustment.product_id = product.id) as asentado
from public.products product
where product.tenant_id = 'a2149000-0000-4000-8000-000000000001';
grant select on ficha to authenticated;

-- 1. Con el comando de la app.
select is(public.delete_or_archive_product_v1('a2149000-0000-4000-8000-000000000001',
  'a2149000-0000-4000-8000-000000000101') ->> 'outcome', 'archived',
  'a product with sales is archived');
select is((select inventory_qty from ficha where sku = 'ARCH-1'), -4,
  'nothing moves until the transaction closes');
set constraints all immediate;
select results_eq(
  $$select is_active, inventory_qty, stock_quantity, conteos, asentado from ficha where sku = 'ARCH-1'$$,
  $$values (false, 0, 0, 1, 19600::numeric)$$,
  'and it closes owing nothing: a count of four and its entry at cost');
select is((select string_agg(line.account_code || ':' || line.debit_amount || ':' || line.credit_amount,
    ' ' order by line.account_code)
  from public.journal_lines line
  join public.journal_entries entry on entry.id = line.entry_id
  where line.tenant_id = 'a2149000-0000-4000-8000-000000000001'
    and entry.source_module = 'stock_adjustment'),
  '1105:19600.00:0.00 4203:0.00:19600.00',
  'inventory recovers what it was owing, against the positive adjustments');
set constraints all deferred;

-- 2. Con el interruptor de la ficha o la edición masiva, que sólo escriben la
-- columna.
update public.products set is_active = false
where id = 'a2149000-0000-4000-8000-000000000102';
set constraints all immediate;
select results_eq(
  $$select is_active, inventory_qty, conteos, asentado from ficha where sku = 'ARCH-2'$$,
  $$values (false, 0, 1, 13000::numeric)$$,
  'the rule is in the base: any path that archives settles it');
set constraints all deferred;
update public.products set is_active = true
where id = 'a2149000-0000-4000-8000-000000000102';
set constraints all immediate;
select is((select conteos from ficha where sku = 'ARCH-2'), 1, 'bringing it back counts nothing');
set constraints all deferred;

-- 3. Lo que tiene unidades no se toca: nadie las perdió.
update public.products set is_active = false
where id = 'a2149000-0000-4000-8000-000000000103';
set constraints all immediate;
select results_eq(
  $$select is_active, inventory_qty, conteos from ficha where sku = 'ARCH-3'$$,
  $$values (false, 3, 0)$$, 'units that exist stay where they are');
set constraints all deferred;

-- 4. Unir dos fichas archiva una y le pasa su stock a la otra en el mismo
-- paso: cuenta cómo quedó, no cómo estaba a la mitad.
update public.products set is_active = false
where id = 'a2149000-0000-4000-8000-000000000104';
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 0, stock_quantity = 0
where id = 'a2149000-0000-4000-8000-000000000104';
select set_config('app.skip_stock_adjustment_trigger', '', true);
set constraints all immediate;
select is((select conteos from ficha where sku = 'ARCH-4'), 0,
  'a merge that moved the stock has nothing to count');
set constraints all deferred;

-- 5. Nunca frena el archivado.
update public.products set is_active = true
where id = 'a2149000-0000-4000-8000-000000000104';
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = -1, stock_quantity = -1
where id = 'a2149000-0000-4000-8000-000000000104';
select set_config('app.skip_stock_adjustment_trigger', '', true);
set constraints all immediate;
set constraints all deferred;
create or replace function private.apply_inventory_stock_adjustment_v1(
  p_tenant_id uuid, p_product_id uuid, p_quantity integer, p_type text, p_reason_type text,
  p_note text, p_effective_at timestamptz, p_adjustment_origin text)
returns jsonb language plpgsql as $$ begin raise exception 'sin asiento'; end; $$;
update public.products set is_active = false
where id = 'a2149000-0000-4000-8000-000000000104';
select lives_ok('set constraints all immediate', 'a count that fails does not stop the archive');
select results_eq(
  $$select is_active, inventory_qty from ficha where sku = 'ARCH-4'$$,
  $$values (false, -1)$$, 'it stays archived, and below zero for the nightly check to show');

select * from finish();
rollback;
