-- Template for test/unit/catalog_page_parity_test.dart. The generated file is
-- a pgTAP suite for the offline shape test. Only synthetic rows, no deployment.
begin;
set local statement_timeout = '240s';
select plan(2);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temporary table parity_fixture(f jsonb);
insert into parity_fixture values ($fixture$
-- @fixture
$fixture$);

-- Keep the requests and the expected results separate. The overwhelming
-- majority of filter combinations reuse a small number of answers.
create temporary table parity_answers(n int primary key, answer jsonb not null);
copy parity_answers from stdin with (format csv, delimiter E'\t', quote E'\x01');
-- @answers
\.
create temporary table parity_queries(n int not null, query jsonb not null);
copy parity_queries from stdin with (format csv, delimiter E'\t', quote E'\x01');
-- @requests
\.
grant select on parity_answers, parity_queries to authenticated;

create function pg_temp.key(p_number int) returns uuid language sql immutable
as $$ select ('c47a1000-0000-4000-8000-' || lpad(p_number::text, 12, '0'))::uuid $$;

-- Only fixture setup bypasses triggers. In particular a stale brand name and
-- an empty denormalized category must survive until the read.
set local session_replication_role = replica;
insert into public.tenants(id, shop_name, owner_email, timezone, is_active)
values (pg_temp.key(1), 'Catálogo de prueba', 'catalog@example.invalid', 'America/Santiago', true),
       (pg_temp.key(2), 'Catálogo aislado', 'other-catalog@example.invalid', 'America/Santiago', true);
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.key(91), 'authenticated', 'authenticated', 'page@example.invalid',
        '', now(), '{"account_type":"erp_staff"}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions, is_active)
values (pg_temp.key(91), pg_temp.key(1), 'admin', '{}', true);

insert into public.product_categories(id, tenant_id, name, full_path, parent_id, level, is_active)
select c.id, pg_temp.key(1), c.name, c.name, c.parent_id,
       case when c.id = pg_temp.key(12) then 2 when c.parent_id is null then 0 else 1 end, true
from parity_fixture, jsonb_to_recordset(f->'categories') c(id uuid, parent_id uuid, name text);

insert into public.product_brands(id, tenant_id, name, is_active)
select b.key::uuid, pg_temp.key(1), b.value, true
from parity_fixture, jsonb_each_text(f->'brand') b;

insert into public.products(
  id, tenant_id, name, sku, category_id, category_name, brand_id, brand,
  supplier_id, supplier_code, barcode, model, alternate_codes, tags,
  is_active, is_published, is_google_merchant, product_type, purchase_treatment,
  is_service, track_stock, stock_quantity, inventory_qty, min_stock_level,
  cost, price, created_at, is_set, parent_set_id, component_position
)
select p.id, pg_temp.key(1), p.name, p.sku, p.category_id, p.category_name, p.brand_id, p.brand,
  p.supplier_id, p.supplier_code, p.barcode, p.model, p.alternate_codes, p.tags,
  p.is_active, p.is_published, p.is_google_merchant, p.product_type, p.purchase_treatment,
  p.product_type = 'service', p.product_type = 'product' and p.purchase_treatment = 'inventory',
  p.stock_quantity, p.stock_quantity, p.min_stock_level, p.cost, p.price, p.created_at,
  p.is_set, p.parent_set_id, p.component_position
from parity_fixture, jsonb_to_recordset(f->'products') p(
  id uuid, name text, sku text, category_id uuid, category_name text, brand_id uuid, brand text,
  supplier_id uuid, supplier_code text, barcode text, model text, alternate_codes text[], tags text[],
  is_active boolean, is_published boolean, is_google_merchant boolean,
  product_type text, purchase_treatment text, stock_quantity int, min_stock_level int,
  cost numeric, price numeric, created_at timestamptz, is_set boolean,
  parent_set_id uuid, component_position int
);
-- No second-tenant row appears in the Dart catalogue or its counters.
insert into public.products(id, tenant_id, name, sku, stock_quantity, price, cost)
values (pg_temp.key(201), pg_temp.key(2), 'Piñón', 'Q-201', 1, 100, 100);

insert into public.product_set_components(
  tenant_id, set_product_id, component_product_id, component_label, component_position, quantity_in_set
)
select p.tenant_id, p.parent_set_id, p.id, p.name, p.component_position, (f->'quantities'->>p.id::text)::int
from parity_fixture, public.products p
where p.tenant_id = pg_temp.key(1) and p.parent_set_id is not null;

insert into public.service_product_profile_mappings(tenant_id, product_id, service_profile_id, status)
select pg_temp.key(1), m.value::uuid, pg_temp.key(90), 'active'
from parity_fixture, jsonb_array_elements_text(f->'mapped') m
union all
select pg_temp.key(1), (f->>'pending')::uuid, pg_temp.key(92), 'pending'
from parity_fixture;
set local session_replication_role = origin;

-- Project the actual response only. The page, sequence, quantities, totals,
-- component membership and complete selection all come from the Dart side.
create function pg_temp.check_catalog_pages() returns int language plpgsql as $$
declare
  v_case record;
  v_count int := 0;
  v_actual jsonb;
  v_check jsonb;
begin
  for v_case in
    select q.query, a.answer from parity_queries q join parity_answers a using(n)
  loop
    v_actual := public.inventory_catalog_page_v1(v_case.query);
    if v_case.query->>'ids_only' = 'true' then
      v_check := jsonb_build_object('ids', (
        select coalesce(jsonb_agg(i.value order by i.value), '[]'::jsonb)
        from jsonb_array_elements_text(v_actual->'ids') i
      ));
    else
      v_check := jsonb_build_object(
        'page', v_actual->'page', 'total', v_actual->'total',
        'published', v_actual->'published', 'missing_profile', v_actual->'missing_profile',
        'services_total', v_actual->'services_total', 'services_missing', v_actual->'services_missing',
        'inventory_cost', v_actual->'inventory_cost', 'low_stock', v_actual->'low_stock',
        'out_of_stock', v_actual->'out_of_stock',
        'rows', (select coalesce(jsonb_agg(jsonb_build_array(
                     r.value->'id', r.value->'sku', r.value->'name', r.value->'effective_qty'
                   ) order by r.ordinality), '[]'::jsonb)
                 from jsonb_array_elements(v_actual->'rows') with ordinality r),
        'components', (select coalesce(jsonb_agg(jsonb_build_array(
                          c.value->'id', c.value->'quantity_in_set'
                        ) order by c.value->>'id'), '[]'::jsonb)
                       from jsonb_array_elements(v_actual->'components') c)
      );
    end if;
    if v_check is distinct from v_case.answer then
      raise exception 'Diferencia en la petición %: %', v_count + 1, v_case.query
        using detail = format('Dart %s · SQL %s', v_case.answer, v_check);
    end if;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

select set_config('request.jwt.claims',
  jsonb_build_object('sub', pg_temp.key(91), 'role', 'authenticated')::text, true),
  set_config('request.jwt.claim.sub', pg_temp.key(91)::text, true);
set local role authenticated;
select is(public.user_tenant_id(), pg_temp.key(1), 'la prueba lee como el usuario del taller');
select is(pg_temp.check_catalog_pages(),
-- @count
, 'todas las peticiones distintas de Dart coinciden fila por fila con PostgreSQL');
reset role;
select * from finish();
rollback;
