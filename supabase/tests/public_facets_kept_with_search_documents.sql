begin;

select no_plan();

-- Las facetas públicas de cada producto se guardan con su documento del
-- buscador (20261209203700, R-46). La tienda las calculaba en cada visita: la
-- mitad de los ~11.700 bloques de los relacionados de cada ficha. Ahora la
-- pasada de cada minuto las guarda al armar el documento, y la tienda lee lo
-- guardado de lo que muestra. Lo demás se calcula como antes: un producto que
-- no muestra, uno cuyo documento se borró y uno anotado como viejo. Cada
-- lectura responde lo mismo que calcular.
--
-- Los datos son los de public_catalog_facets.sql: tres cámaras con
-- plantilla, hechos confirmados, inferidos, privados y retirados.

select set_config('request.jwt.claims', '{}', true);

insert into public.tenants (id, shop_name, currency, timezone)
values
  (
    '7fac0000-0000-4000-8000-000000000001',
    'Public Catalog Facet Test',
    'CLP',
    'America/Santiago'
  ),
  (
    '7fac0000-0000-4000-8000-000000000002',
    'Public Catalog Facet Other Tenant',
    'CLP',
    'America/Santiago'
  ),
  (
    '7fac0000-0000-4000-8000-000000000003',
    'Public Catalog Global Brand Tenant',
    'CLP',
    'America/Santiago'
  );

-- Tenant bootstrap seeds dependent catalogs and temporarily impersonates each
-- new tenant. Product fixtures exercise public catalog selection, not the
-- unrelated manual-stock audit trigger.
select set_config('request.jwt.claim.sub', '', true);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);

insert into public.website_settings (tenant_id, key, value)
values (
  '7fac0000-0000-4000-8000-000000000001',
  'product_visibility_stock_policy',
  'all'
)
on conflict (tenant_id, key) do update
set value = excluded.value;

insert into public.product_categories (
  id, tenant_id, name, full_path, parent_id, level, is_active,
  show_on_website, sort_order
)
values
  (
    '7fac3000-0000-4000-8000-000000000001',
    '7fac0000-0000-4000-8000-000000000001',
    'Transmisión',
    'Componentes / Transmisión',
    null,
    0,
    true,
    true,
    10
  ),
  (
    '7fac3000-0000-4000-8000-000000000002',
    '7fac0000-0000-4000-8000-000000000001',
    'Cadenas',
    'Componentes / Transmisión / Cadenas',
    '7fac3000-0000-4000-8000-000000000001',
    1,
    true,
    false,
    20
  ),
  (
    '7fac3000-0000-4000-8000-000000000003',
    '7fac0000-0000-4000-8000-000000000001',
    'Ruedas',
    'Componentes / Ruedas',
    null,
    0,
    true,
    true,
    30
  ),
  (
    '7fac3000-0000-4000-8000-000000000004',
    '7fac0000-0000-4000-8000-000000000002',
    'Categoría de otro tenant',
    'Categoría de otro tenant',
    null,
    0,
    true,
    true,
    10
  );

insert into public.product_brands (id, tenant_id, name, is_active)
values
  (
    '7fac1000-0000-4000-8000-000000000001',
    '7fac0000-0000-4000-8000-000000000001',
    'Andes Components',
    true
  ),
  (
    '7fac1000-0000-4000-8000-000000000002',
    '7fac0000-0000-4000-8000-000000000001',
    'Pacífico Cycling',
    true
  ),
  (
    '7fac1000-0000-4000-8000-000000000003',
    '7fac0000-0000-4000-8000-000000000002',
    'Other Tenant Brand',
    true
  );

insert into public.product_brands (id, tenant_id, name, is_active)
values (
  '7fac1000-0000-4000-8000-000000000004',
  null,
  'Global Components',
  true
);

insert into public.products (
  id, tenant_id, name, sku, price, website_price, cost, tax_rate,
  category_id, category_name, brand_id, brand,
  inventory_qty, stock_quantity, min_stock_level, max_stock_level,
  product_type, is_service, purchase_treatment, track_stock,
  is_active, is_published, show_on_website
)
values
  (
    '7fac2000-0000-4000-8000-000000000001',
    '7fac0000-0000-4000-8000-000000000001',
    'Andes entry product',
    'FACET-ANDES-ENTRY',
    900, 1000, 400, 19,
    '7fac3000-0000-4000-8000-000000000001',
    'Stale transmission label',
    '7fac1000-0000-4000-8000-000000000001',
    'Andes Components',
    3, 3, 0, 100,
    'product', false, 'inventory', true,
    true, true, true
  ),
  (
    '7fac2000-0000-4000-8000-000000000002',
    '7fac0000-0000-4000-8000-000000000001',
    'Andes premium product',
    'FACET-ANDES-PREMIUM',
    5000, 1500, 600, 19,
    '7fac3000-0000-4000-8000-000000000002',
    'Stale chain label',
    '7fac1000-0000-4000-8000-000000000001',
    'Andes Components',
    2, 2, 0, 100,
    'product', false, 'inventory', true,
    true, true, true
  ),
  (
    '7fac2000-0000-4000-8000-000000000003',
    '7fac0000-0000-4000-8000-000000000001',
    'Pacific product',
    'FACET-PACIFIC',
    3000, null, 1200, 19,
    '7fac3000-0000-4000-8000-000000000003',
    'Stale wheel label',
    '7fac1000-0000-4000-8000-000000000002',
    'Pacífico Cycling',
    5, 5, 0, 100,
    'product', false, 'inventory', true,
    true, true, true
  ),
  (
    '7fac2000-0000-4000-8000-000000000004',
    '7fac0000-0000-4000-8000-000000000002',
    'Private tenant product',
    'FACET-OTHER-TENANT',
    1200, 1200, 500, 19,
    '7fac3000-0000-4000-8000-000000000004',
    'Stale other tenant label',
    '7fac1000-0000-4000-8000-000000000003',
    'Other Tenant Brand',
    5, 5, 0, 100,
    'product', false, 'inventory', true,
    true, true, true
  ),
  (
    '7fac2000-0000-4000-8000-000000000005',
    '7fac0000-0000-4000-8000-000000000001',
    'Pacific unavailable product',
    'FACET-PACIFIC-OUT',
    4000, null, 1200, 19,
    '7fac3000-0000-4000-8000-000000000003',
    'Stale wheel label',
    '7fac1000-0000-4000-8000-000000000002',
    'Pacífico Cycling',
    0, 0, 0, 100,
    'product', false, 'inventory', true,
    true, true, true
  ),
  (
    '7fac2000-0000-4000-8000-000000000007',
    '7fac0000-0000-4000-8000-000000000001',
    'Uncategorized public product',
    'FACET-UNCATEGORIZED',
    2500, 2500, 1000, 19,
    null,
    null,
    null,
    null,
    1, 1, 0, 100,
    'product', false, 'inventory', true,
    true, true, true
  );

-- Deliberately drift one denormalized product label. Facet labels must still
-- come from the canonical same-tenant category row identified by UUID.
update public.products
set category_name = 'Stale chain label'
where id = '7fac2000-0000-4000-8000-000000000002';

insert into public.products (
  id, tenant_id, name, sku, price, website_price, cost, tax_rate,
  brand_id, brand,
  inventory_qty, stock_quantity, min_stock_level, max_stock_level,
  product_type, is_service, purchase_treatment, track_stock,
  is_active, is_published, show_on_website
)
values (
  '7fac2000-0000-4000-8000-000000000006',
  '7fac0000-0000-4000-8000-000000000003',
  'Global branded product',
  'FACET-GLOBAL-BRAND',
  2500,
  2500,
  900,
  19,
  '7fac1000-0000-4000-8000-000000000004'::uuid,
  'Stale product brand label',
  2,
  2,
  0,
  100,
  'product',
  false,
  'inventory',
  true,
  true,
  true,
  true
);

-- One filterable option field, one filterable number whose template contract
-- renames it, one number the shop keeps private (not filterable) and one
-- retired (`legacy`) option field that must never reach a visitor.
insert into public.spec_definitions (
  id, tenant_id, key, label, data_type, unit, allowed_values,
  is_filterable, is_customer_visible
)
values
  (
    '7fac5000-0000-4000-8000-000000000001', null, 'facet_test_valve',
    'Tipo de válvula (prueba)', 'single_select', null,
    '["Francesa (Presta)", "Auto (Schrader / americana)"]'::jsonb, true, true
  ),
  (
    '7fac5000-0000-4000-8000-000000000002', null, 'facet_test_valve_len',
    'Largo de la válvula (prueba)', 'number', 'mm', '[]'::jsonb, true, true
  ),
  (
    '7fac5000-0000-4000-8000-000000000003', null, 'facet_test_private',
    'Ancho interno (prueba)', 'number', 'mm', '[]'::jsonb, false, true
  ),
  (
    '7fac5000-0000-4000-8000-000000000004', null, 'facet_test_retired',
    'Válvula antigua (prueba)', 'single_select', null,
    '["Presta"]'::jsonb, true, true
  );

-- A rows field («Aro y ancho» of a tube) whose numeric cell carries the key of
-- the filterable number field: the visitor filters it as that field.
insert into public.spec_definitions (
  id, tenant_id, key, label, data_type, unit, allowed_values, validation_rules,
  is_filterable, is_customer_visible
)
values (
  '7fac5000-0000-4000-8000-000000000005', null, 'facet_test_fit_rows',
  'Aro y largo (prueba)', 'json', 'mm', '[]'::jsonb,
  '{"rows_schema": {"version": 1, "columns": [{"key": "facet_test_valve_len", "type": "integer", "unit": "mm", "label": "Largo", "required": true, "validation": {"positive": true}}], "unique_by": [["facet_test_valve_len"]]}}'::jsonb,
  false, true
);

insert into public.spec_definition_values (
  id, spec_definition_id, code, label, sort_order, is_active
)
values
  (
    '7fac5100-0000-4000-8000-000000000001',
    '7fac5000-0000-4000-8000-000000000001', 'presta', 'Francesa (Presta)', 1, true
  ),
  (
    '7fac5100-0000-4000-8000-000000000002',
    '7fac5000-0000-4000-8000-000000000001', 'schrader',
    'Auto (Schrader / americana)', 2, true
  ),
  (
    '7fac5100-0000-4000-8000-000000000003',
    '7fac5000-0000-4000-8000-000000000004', 'presta', 'Presta', 1, true
  );

insert into public.spec_templates (
  id, tenant_id, key, name, technical_family, form_contract
)
values (
  '7fac6000-0000-4000-8000-000000000001', null, 'facet_test_tube',
  'Cámara (prueba)', 'tube',
  '{"roles": {"facet_test_retired": "legacy"}, "labels": {"facet_test_valve_len": "Largo de válvula (contrato)"}}'::jsonb
);

insert into public.spec_template_fields (
  template_id, spec_definition_id, section_key, sort_order
)
values
  ('7fac6000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000001', 'primary', 1),
  ('7fac6000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000002', 'measurement', 2),
  ('7fac6000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000003', 'measurement', 3),
  ('7fac6000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000004', 'legacy', 4),
  ('7fac6000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000005', 'measurement', 5);

update public.products
set spec_template_id = '7fac6000-0000-4000-8000-000000000001'
where id in (
  '7fac2000-0000-4000-8000-000000000001',
  '7fac2000-0000-4000-8000-000000000002',
  '7fac2000-0000-4000-8000-000000000003'
);

-- Entry: Presta, 48 mm. Premium: Schrader, 48 mm, plus the private width and
-- the retired field. Third product: an unconfirmed inference of Presta (never
-- shown), a confirmed inference of 60 mm (shown) and a fit row declaring 48
-- (projected onto the length facet: the product counts under 48 and 60).
insert into public.spec_facts (
  id, tenant_id, subject_type, subject_id, spec_definition_id,
  value_number, source, confirmed
)
values
  (
    '7fac7000-0000-4000-8000-000000000001', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000001',
    null, 'catalog', true
  ),
  (
    '7fac7000-0000-4000-8000-000000000002', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000001', '7fac5000-0000-4000-8000-000000000002',
    48, 'catalog', true
  ),
  (
    '7fac7000-0000-4000-8000-000000000003', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000002', '7fac5000-0000-4000-8000-000000000001',
    null, 'mechanic', false
  ),
  (
    '7fac7000-0000-4000-8000-000000000004', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000002', '7fac5000-0000-4000-8000-000000000002',
    48.0, 'mechanic', false
  ),
  (
    '7fac7000-0000-4000-8000-000000000005', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000002', '7fac5000-0000-4000-8000-000000000003',
    19, 'mechanic', false
  ),
  (
    '7fac7000-0000-4000-8000-000000000006', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000002', '7fac5000-0000-4000-8000-000000000004',
    null, 'import', false
  ),
  (
    '7fac7000-0000-4000-8000-000000000007', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000003', '7fac5000-0000-4000-8000-000000000001',
    null, 'inferred', false
  ),
  (
    '7fac7000-0000-4000-8000-000000000008', '7fac0000-0000-4000-8000-000000000001', 'product',
    '7fac2000-0000-4000-8000-000000000003', '7fac5000-0000-4000-8000-000000000002',
    60, 'inferred', true
  );

insert into public.spec_facts (
  id, tenant_id, subject_type, subject_id, spec_definition_id,
  value_json, source, confirmed
)
values (
  '7fac7000-0000-4000-8000-000000000009', '7fac0000-0000-4000-8000-000000000001', 'product',
  '7fac2000-0000-4000-8000-000000000003', '7fac5000-0000-4000-8000-000000000005',
  '{"rows": [{"id": "len-48", "values": {"facet_test_valve_len": "48"}, "sources": []}], "schema_version": 1}'::jsonb,
  'catalog', true
);

insert into public.spec_fact_values (fact_id, value_id, position)
values
  ('7fac7000-0000-4000-8000-000000000001', '7fac5100-0000-4000-8000-000000000001', 0),
  ('7fac7000-0000-4000-8000-000000000003', '7fac5100-0000-4000-8000-000000000002', 0),
  ('7fac7000-0000-4000-8000-000000000006', '7fac5100-0000-4000-8000-000000000003', 0),
  ('7fac7000-0000-4000-8000-000000000007', '7fac5100-0000-4000-8000-000000000001', 0);

-- What the store's filters answer before anything is kept.
create temp table before_facets on commit drop as
  select facet.facet_key, facet.value_id, facet.value_label, facet.item_count,
         facet.range_min
    from public.get_public_product_facets_v2(
      p_tenant_id := '7fac0000-0000-4000-8000-000000000001',
      p_only_in_stock := false
    ) facet;

-- The reader's answer and computing's answer, as one ordered text.
create function pg_temp.read(p_ids uuid[])
returns text
language sql
volatile
as $$
  select coalesce(string_agg(
           concat_ws('|', r.product_id, r.spec_key, r.spec_label, r.data_type,
                     coalesce(r.unit, '-'), r.value_text),
           E'\n' order by r.product_id, r.spec_key, r.value_text, r.spec_label,
           r.data_type, r.unit), '')
    from public.spec_public_facet_values_stored_internal_v1(
           '7fac0000-0000-4000-8000-000000000001', p_ids) r
$$;

create function pg_temp.computed(p_ids uuid[])
returns text
language sql
volatile
as $$
  select coalesce(string_agg(
           concat_ws('|', c.product_id, c.spec_key, c.spec_label, c.data_type,
                     coalesce(c.unit, '-'), c.value_text),
           E'\n' order by c.product_id, c.spec_key, c.value_text, c.spec_label,
           c.data_type, c.unit), '')
    from public.spec_public_facet_values_compute_internal_v1(
           '7fac0000-0000-4000-8000-000000000001', p_ids) c
$$;

create function pg_temp.kept(p_id uuid)
returns jsonb
language sql
volatile
as $$
  select d.facet_values
    from public.catalog_search_documents d
   where d.tenant_id = '7fac0000-0000-4000-8000-000000000001' and d.product_id = p_id
$$;

create function pg_temp.sentinel()
returns jsonb
language sql
as $$
  select '[{"spec_key": "kept_sentinel", "spec_label": "Guardado", "data_type": "text", "unit": null, "value_text": "guardado"}]'::jsonb
$$;

-- 1. The pass of each minute builds the noted documents and keeps their
--    facets with them.
select ok(
  public.catalog_search_documents_refresh_v1() >= 3,
  'the pass of each minute builds the documents of the noted products'
);

select ok(
  not exists (
    select 1
      from public.catalog_search_documents d
      join public.products p on p.tenant_id = d.tenant_id and p.id = d.product_id
     where d.tenant_id = '7fac0000-0000-4000-8000-000000000001'
       and p.is_active and coalesce(p.is_published, false)
       and coalesce(p.show_on_website, false)
       and d.facet_values is null
  ),
  'each document of what the store shows keeps its facets'
);

select ok(
  pg_temp.kept('7fac2000-0000-4000-8000-000000000001') @> '[{"spec_key": "facet_test_valve_len", "value_text": "48"}]'::jsonb,
  'what is kept is the product''s facets'
);

select is(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000001', '7fac2000-0000-4000-8000-000000000002', '7fac2000-0000-4000-8000-000000000003']::uuid[]),
  pg_temp.computed(array['7fac2000-0000-4000-8000-000000000001', '7fac2000-0000-4000-8000-000000000002', '7fac2000-0000-4000-8000-000000000003']::uuid[]),
  'the kept facets answer what computing answers'
);

select is(
  public.catalog_public_facets_store_internal_v1(
    '7fac0000-0000-4000-8000-000000000001', array['7fac2000-0000-4000-8000-000000000001', '7fac2000-0000-4000-8000-000000000002', '7fac2000-0000-4000-8000-000000000003']::uuid[]),
  0,
  'keeping facets that did not change writes nothing (the documents feed the store''s change stamp)'
);

-- 2. The reader reads what is kept: a planted value comes back.
update public.catalog_search_documents
   set facet_values = pg_temp.sentinel()
 where tenant_id = '7fac0000-0000-4000-8000-000000000001' and product_id = '7fac2000-0000-4000-8000-000000000001';

select ok(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000001']::uuid[]) like '%kept_sentinel%',
  'the reader answers what is kept, without computing it again'
);

-- 3. A document a write noted as old is computed as before.
insert into public.catalog_search_documents_pending (tenant_id, product_id)
values ('7fac0000-0000-4000-8000-000000000001', '7fac2000-0000-4000-8000-000000000001');

select is(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  pg_temp.computed(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  'a document noted as old (a change of category or template) is computed as before'
);

delete from public.catalog_search_documents_pending
 where tenant_id = '7fac0000-0000-4000-8000-000000000001' and product_id = '7fac2000-0000-4000-8000-000000000001';

-- 4. A forgotten document is computed as before, and the pass rebuilds it
--    with its facets.
delete from public.catalog_search_documents
 where tenant_id = '7fac0000-0000-4000-8000-000000000001' and product_id = '7fac2000-0000-4000-8000-000000000001';

select is(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  pg_temp.computed(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  'a forgotten document is computed as before'
);

select ok(
  public.catalog_search_documents_refresh_v1() >= 1
    and pg_temp.kept('7fac2000-0000-4000-8000-000000000001') is not null
    and pg_temp.read(array['7fac2000-0000-4000-8000-000000000001']::uuid[]) = pg_temp.computed(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  'the pass rebuilds a forgotten document with its facets'
);

-- 5. A product the store does not show is computed, whatever its document
--    still keeps.
update public.catalog_search_documents
   set facet_values = pg_temp.sentinel()
 where tenant_id = '7fac0000-0000-4000-8000-000000000001' and product_id = '7fac2000-0000-4000-8000-000000000002';
update public.products set show_on_website = false where id = '7fac2000-0000-4000-8000-000000000002';

select is(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000002']::uuid[]),
  pg_temp.computed(array['7fac2000-0000-4000-8000-000000000002']::uuid[]),
  'a product the store does not show is computed as before'
);

update public.products set show_on_website = true where id = '7fac2000-0000-4000-8000-000000000002';
delete from public.catalog_search_documents_pending
 where tenant_id = '7fac0000-0000-4000-8000-000000000001' and product_id = '7fac2000-0000-4000-8000-000000000002';
update public.catalog_search_documents
   set facet_values = null
 where tenant_id = '7fac0000-0000-4000-8000-000000000001' and product_id = '7fac2000-0000-4000-8000-000000000002';

select is(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000002']::uuid[]),
  pg_temp.computed(array['7fac2000-0000-4000-8000-000000000002']::uuid[]),
  'a document without kept facets is computed as before'
);

do $$
begin
  perform public.catalog_public_facets_store_internal_v1(
    '7fac0000-0000-4000-8000-000000000001', array['7fac2000-0000-4000-8000-000000000002']::uuid[]);
end
$$;

-- 6. A changed fact reads at once, and the pass keeps the new value.
update public.spec_facts set value_number = 52
 where id = '7fac7000-0000-4000-8000-000000000002';

select is(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  pg_temp.computed(array['7fac2000-0000-4000-8000-000000000001']::uuid[]),
  'a changed fact reads at once'
);

select ok(
  pg_temp.read(array['7fac2000-0000-4000-8000-000000000001']::uuid[]) like '%facet_test_valve_len%52%',
  'the changed fact is the new value'
);

do $$ begin perform public.catalog_search_documents_refresh_v1(); end $$;

select ok(
  pg_temp.kept('7fac2000-0000-4000-8000-000000000001') @> '[{"spec_key": "facet_test_valve_len", "value_text": "52"}]'::jsonb,
  'the pass keeps the new value with the document'
);

update public.spec_facts set value_number = 48
 where id = '7fac7000-0000-4000-8000-000000000002';
do $$ begin perform public.catalog_search_documents_refresh_v1(); end $$;

-- 7. The store's filters answer what they answered before anything was kept.
select results_eq(
  $$
    select facet.facet_key, facet.value_id, facet.value_label, facet.item_count,
           facet.range_min
      from public.get_public_product_facets_v2(
        p_tenant_id := '7fac0000-0000-4000-8000-000000000001',
        p_only_in_stock := false
      ) facet
     order by facet.facet_key collate "C", facet.value_id collate "C"
  $$,
  $$
    select facet_key, value_id, value_label, item_count, range_min
      from before_facets
     order by facet_key collate "C", value_id collate "C"
  $$,
  'the store''s filters answer what they answered before the facets were kept'
);

-- 8. The two new functions stay private to the readers that call them.
select ok(
  not has_function_privilege('anon', 'public.spec_public_facet_values_stored_internal_v1(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.spec_public_facet_values_stored_internal_v1(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.spec_public_facet_values_stored_internal_v1(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('anon', 'public.catalog_public_facets_store_internal_v1(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.catalog_public_facets_store_internal_v1(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.catalog_public_facets_store_internal_v1(uuid,uuid[])', 'EXECUTE'),
  'the kept facets are read and written only by the store''s own functions'
);

select * from finish();

rollback;
