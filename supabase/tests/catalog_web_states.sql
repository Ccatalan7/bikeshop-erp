begin;

select plan(9);

-- El Catálogo del ERP dice «En venta» de lo que la tienda vende (20261226060000).

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c5a70000-0000-4000-8000-000000000001', 'Tienda con plazo', 'plazo@example.invalid', 'America/Santiago', true),
  ('c5a70000-0000-4000-8000-000000000002', 'Tienda ajena', 'ajena-plazo@example.invalid', 'America/Santiago', true);
insert into public.website_settings (tenant_id, key, value) values
  ('c5a70000-0000-4000-8000-000000000001', 'product_visibility_require_image', 'true'),
  ('c5a70000-0000-4000-8000-000000000001', 'product_visibility_stock_policy', 'available_only');
insert into public.suppliers (id, tenant_id, name) values
  ('c5a70000-0000-4000-8000-000000000301', 'c5a70000-0000-4000-8000-000000000001', 'Proveedor Plazo');
insert into public.product_categories (id, tenant_id, name, full_path, level, is_active, show_on_website) values
  ('c5a70000-0000-4000-8000-000000000201', 'c5a70000-0000-4000-8000-000000000001', 'Cascos', 'Cascos', 0, true, true);

insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service, purchase_treatment,
  track_stock, inventory_qty, stock_quantity, is_active, is_published, show_on_website, category_id, image_url
)
select ('c5a70000-0000-4000-8000-0000000001' || x.n)::uuid, 'c5a70000-0000-4000-8000-000000000001',
       'Casco ' || x.n, 'C5A7-' || x.n, x.price, 5000, 19, 'product', false, 'inventory',
       true, x.stock, x.stock, true, x.web, x.web, 'c5a70000-0000-4000-8000-000000000201', x.photo
  from (values
    ('01', 20000, 2, true, 'https://example.invalid/1.jpg'),   -- con stock
    ('02', 20000, 0, true, 'https://example.invalid/2.jpg'),   -- con el plazo del proveedor
    ('03', 20000, 0, true, 'https://example.invalid/3.jpg'),   -- agotado
    ('04', 20000, 0, true, null),                              -- con plazo, sin foto
    ('05', 20000, 0, false, 'https://example.invalid/5.jpg'),  -- con plazo, fuera de la web
    ('06', 4000, 3, true, 'https://example.invalid/6.jpg'),    -- bajo el costo
    ('07', 20000, 0, true, 'https://example.invalid/7.jpg')    -- plazo apagado
  ) as x(n, price, stock, web, photo);

insert into public.product_on_order_terms
  (product_id, tenant_id, supplier_id, lead_days_min, lead_days_max, is_active)
select ('c5a70000-0000-4000-8000-0000000001' || x.n)::uuid, 'c5a70000-0000-4000-8000-000000000001',
       'c5a70000-0000-4000-8000-000000000301', 3, 5, x.active
  from (values ('02', true), ('04', true), ('05', true), ('07', false)) as x(n, active);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c5a70000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'plazo-admin@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'c5a70000-0000-4000-8000-000000000001'), now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c5a70000-0000-4000-8000-000000000091', 'c5a70000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true);

set local session_replication_role = origin;

create function pg_temp.asked() returns uuid[] language sql as $$
  select array_agg(('c5a70000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid)
    from generate_series(1, 7) n
$$;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5a70000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5a70000-0000-4000-8000-000000000091', true);
set local role authenticated;

select results_eq($$
  select right(product_id::text, 2), state, block
    from public.catalog_web_states_v1('c5a70000-0000-4000-8000-000000000001', pg_temp.asked())
   order by 1
$$, $$ values
  ('01'::text, 'venta'::text, null::text),
  ('02', 'venta', null),
  ('03', 'agotado', null),
  ('04', 'falta', 'missing_image'),
  ('05', 'oculto', 'web_off'),
  ('06', 'falta', 'below_cost'),
  ('07', 'agotado', null)
$$, 'lo que trae el proveedor está a la venta, y el plazo no salta la regla');

select results_eq($$
  select right(id::text, 2), state, block, available
    from public.catalog_web_items_v1('c5a70000-0000-4000-8000-000000000001') order by 1
$$, $$ values
  ('01'::text, 'venta'::text, null::text, 2),
  ('02', 'venta', null, 0),
  ('03', 'agotado', null, 0),
  ('04', 'falta', 'missing_image', 0),
  ('05', 'oculto', 'web_off', 0),
  ('06', 'falta', 'below_cost', 3),
  ('07', 'agotado', null, 0)
$$, 'el Catálogo dice lo mismo, y el stock sigue siendo el del estante');

select results_eq($$
  select selling, out_of_stock, needs_attention
    from public.catalog_category_counts_v1('c5a70000-0000-4000-8000-000000000001')
$$, $$ values (2, 2, 2) $$, 'la categoría cuenta lo que se compra');

select is((select count(*)::integer from public.catalog_web_states_v1(
  'c5a70000-0000-4000-8000-000000000001', null)), 0, 'sin pedir ninguno, ninguno');

select throws_ok($$
  select * from public.catalog_web_states_v1('c5a70000-0000-4000-8000-000000000002', pg_temp.asked())
$$, '42501', 'catalog_tenant_forbidden', 'no lee la tienda de al lado');

select throws_ok($$
  select * from public.catalog_web_states_v1('c5a70000-0000-4000-8000-000000000001',
    (select array_agg(gen_random_uuid()) from generate_series(1, 201)))
$$, '22023', 'catalog_too_many_products', 'a lo más 200 por vez');

select throws_ok($$
  select * from public.catalog_web_states_internal_v1('c5a70000-0000-4000-8000-000000000001', null)
$$, '42501', null, 'la regla interna no se llama desde la app');

reset role;

select ok(not has_function_privilege('anon', 'public.catalog_web_states_v1(uuid,uuid[])', 'execute'),
  'un visitante no la llama');

-- La tienda lista lo mismo que el Catálogo da por vendido.
select results_eq($$
  select right(l.id::text, 2)
    from public.get_public_products_faceted_v2(
         p_tenant_id := 'c5a70000-0000-4000-8000-000000000001', p_only_in_stock := false) l order by 1
$$, $$ values ('01'::text), ('02') $$, 'y es lo que la tienda lista');

select * from finish();
rollback;
