begin;

select no_plan();

-- Los documentos de búsqueda siguen a las escrituras (20261204080000).
-- Hasta el 2026-12-04 la tarea de cada minuto comparaba la huella de los
-- 1.530 productos listados con su documento para saber, casi siempre, que
-- nada había cambiado: 76 ms y 2.220 bloques por pasada, el 2,5 % de todo el
-- tiempo de la base. Ahora la escritura que deja viejo un documento lo anota
-- y la pasada de cada minuto lee sólo esas anotaciones; la comparación de
-- todo quedó como defensa de cada noche.
--
-- pg_temp.old_refresh es la pasada de producción de ese día, tal cual: lo
-- que la pasada nueva deja hecho, la vieja no lo encuentra por hacer.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.old_refresh(p_limit integer default 2000)
returns integer
language plpgsql
as $old$
declare
  v_tenant uuid;
  v_ids uuid[];
  v_count integer;
  v_total integer := 0;
begin
  for v_tenant, v_ids in
    select p.tenant_id,
      (array_agg(p.id order by p.id))[1:greatest(coalesce(p_limit, 2000), 1)]
    from public.products p
    left join public.catalog_search_documents d
      on d.tenant_id = p.tenant_id
     and d.product_id = p.id
    where p.is_active = true
      and coalesce(p.is_published, false) = true
      and coalesce(p.show_on_website, false) = true
      and (
        d.product_id is null
        or d.version <> 1
        or d.source_md5 <> public.catalog_search_source_md5_v1(p)
        or d.built_at < now() - interval '1 day'
      )
    group by p.tenant_id
  loop
    insert into public.catalog_search_documents (
      tenant_id, product_id, version, source_md5, name_n, sku_n, barcode_n,
      gtin_n, category_n, brand_n, model_n, manufacturer_n,
      manufacturer_sku_n, description_n, spec_n, alias_head_n, alias_type_n,
      head_names, type_names, own_parts, alias_n, measures, built_at
    )
    select v_tenant, c.product_id, 1, c.source_md5, c.name_n, c.sku_n,
      c.barcode_n, c.gtin_n, c.category_n, c.brand_n, c.model_n,
      c.manufacturer_n, c.manufacturer_sku_n, c.description_n, c.spec_n,
      c.alias_head_n, c.alias_type_n, c.head_names, c.type_names,
      c.own_parts, c.alias_n, c.measures, now()
    from public.catalog_search_documents_compute_internal_v1(v_tenant, v_ids) c
    on conflict (tenant_id, product_id) do update set
      version = excluded.version,
      source_md5 = excluded.source_md5,
      name_n = excluded.name_n,
      sku_n = excluded.sku_n,
      barcode_n = excluded.barcode_n,
      gtin_n = excluded.gtin_n,
      category_n = excluded.category_n,
      brand_n = excluded.brand_n,
      model_n = excluded.model_n,
      manufacturer_n = excluded.manufacturer_n,
      manufacturer_sku_n = excluded.manufacturer_sku_n,
      description_n = excluded.description_n,
      spec_n = excluded.spec_n,
      alias_head_n = excluded.alias_head_n,
      alias_type_n = excluded.alias_type_n,
      head_names = excluded.head_names,
      type_names = excluded.type_names,
      own_parts = excluded.own_parts,
      alias_n = excluded.alias_n,
      measures = excluded.measures,
      built_at = excluded.built_at;
    get diagnostics v_count = row_count;
    v_total := v_total + v_count;
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  for v_tenant in
    select distinct d.tenant_id
    from public.catalog_search_documents d
    where not exists (
      select 1 from public.catalog_search_words w where w.tenant_id = d.tenant_id
    )
  loop
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$old$;

create function pg_temp.noted(p_tenant_id uuid default null)
returns text[]
language sql
as $$
  select coalesce(array_agg(p.sku order by p.sku), '{}')
    from public.catalog_search_documents_pending q
    join public.products p on p.id = q.product_id
   where p_tenant_id is null or q.tenant_id = p_tenant_id
$$;

-- Se pregunta por su llave, no por la fila entera: en SQL una fila con un campo nulo
-- no es «not null», y el documento tiene columnas nulas de verdad desde
-- 20261218230000 (talla y ancho que el nombre no dice). 2026-12-18.
create function pg_temp.doc(p_sku text)
returns public.catalog_search_documents
language sql
as $$
  select d.*
    from public.catalog_search_documents d
    join public.products p on p.id = d.product_id and p.tenant_id = d.tenant_id
   where p.sku = p_sku and p.sku like 'SIGUE-%'
$$;

create function pg_temp.docs_of(p_tenant_id uuid)
returns text[]
language sql
as $$
  select coalesce(array_agg(p.sku order by p.sku), '{}')
    from public.catalog_search_documents d
    join public.products p on p.id = d.product_id and p.tenant_id = d.tenant_id
   where d.tenant_id = p_tenant_id
$$;

-- How many times this transaction went to a table, by any path.
create function pg_temp.visits(p_table text)
returns bigint
language sql
volatile
as $$
  select coalesce(sum(coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)), 0)::bigint
    from pg_stat_xact_all_tables t
   where t.schemaname = 'public' and t.relname = p_table
$$;

create function pg_temp.walks(p_table text)
returns bigint
language sql
volatile
as $$
  select coalesce(sum(coalesce(t.seq_scan, 0)), 0)::bigint
    from pg_stat_xact_all_tables t
   where t.schemaname = 'public' and t.relname = p_table
$$;

create function pg_temp.plan_of(p_sql text)
returns text
language plpgsql
as $$
declare
  v_line text;
  v_plan text := '';
begin
  for v_line in execute 'explain (verbose, costs off) ' || p_sql loop
    v_plan := v_plan || v_line || E'\n';
  end loop;
  return v_plan;
end;
$$;

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('51900000-0000-4000-8000-000000000001', 'Tienda que sigue las escrituras',
   'sigue@example.invalid', 'America/Santiago', true),
  ('51900000-0000-4000-8000-000000000002', 'Otra tienda',
   'otra@example.invalid', 'America/Santiago', true),
  ('51900000-0000-4000-8000-000000000003', 'Tienda de relleno',
   'relleno@example.invalid', 'America/Santiago', true);

insert into public.products (
  id, tenant_id, name, website_name, sku, price, cost, tax_rate, product_type,
  is_service, purchase_treatment, track_stock, inventory_qty, stock_quantity,
  is_active, is_published, show_on_website, website_price_mode, category_name,
  brand, description
) values
  ('51900000-0000-4000-8000-000000000101', '51900000-0000-4000-8000-000000000001',
   'Cámara Kenda 29 x 2.10', null, 'SIGUE-101', 6000, 2000, 19,
   'product', false, 'inventory', true, 3, 3, true, true, true, 'exact', 'Cámaras', 'Kenda', null),
  ('51900000-0000-4000-8000-000000000102', '51900000-0000-4000-8000-000000000001',
   'Cámara Maxxis Welter', null, 'SIGUE-102', 7000, 2500, 19,
   'product', false, 'inventory', true, 2, 2, true, true, true, 'exact', 'Cámaras', 'Maxxis', null),
  ('51900000-0000-4000-8000-000000000103', '51900000-0000-4000-8000-000000000001',
   'Cámara CST aro 20', null, 'SIGUE-103', 4000, 1000, 19,
   'product', false, 'inventory', true, 4, 4, true, true, true, 'exact', 'Cámaras', 'CST', null),
  ('51900000-0000-4000-8000-000000000104', '51900000-0000-4000-8000-000000000001',
   'Llanta doble pared Weinmann', null, 'SIGUE-104', 18000, 7000, 19,
   'product', false, 'inventory', true, 1, 1, true, true, true, 'exact', 'Llantas', 'Weinmann',
   'Para freno de disco, 32 hoyos.'),
  -- Not listed: it has no document.
  ('51900000-0000-4000-8000-000000000105', '51900000-0000-4000-8000-000000000001',
   'Cámara guardada aro 24', null, 'SIGUE-105', 4500, 1200, 19,
   'product', false, 'inventory', true, 1, 1, true, false, true, 'exact', 'Cámaras', 'CST', null),
  ('51900000-0000-4000-8000-000000000201', '51900000-0000-4000-8000-000000000002',
   'Cámara de la otra tienda 27.5', null, 'SIGUE-201', 5000, 1500, 19,
   'product', false, 'inventory', true, 1, 1, true, true, true, 'exact', 'Cámaras', 'Kenda', null);

-- Enough rows for the planner to prefer a key over walking the table, as it
-- does on the real catalog. Not listed, so they never get a document.
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_price_mode
)
select gen_random_uuid(), '51900000-0000-4000-8000-000000000003',
       'Relleno ' || n, 'RELLENO-' || n, 1000, 500, 19, 'product', false,
       'inventory', true, 1, 1, true, false, false, 'exact'
  from generate_series(1, 2000) as n;

insert into public.spec_definitions (
  id, tenant_id, key, label, data_type, unit, allowed_values,
  is_filterable, is_customer_visible
) values
  ('51955000-0000-4000-8000-000000000001', '51900000-0000-4000-8000-000000000001',
   'sigue_test_valve', 'Válvula (prueba)', 'single_select', null,
   '["Francesa (Presta)", "Auto (Schrader)"]'::jsonb, true, true),
  ('51955000-0000-4000-8000-000000000002', '51900000-0000-4000-8000-000000000001',
   'bead_seat_diameter_mm', 'Aro (prueba)', 'number', 'mm', '[]'::jsonb, true, true);

insert into public.spec_definition_values (
  id, spec_definition_id, code, label, sort_order, is_active
) values
  ('51955100-0000-4000-8000-000000000001', '51955000-0000-4000-8000-000000000001',
   'presta', 'Francesa (Presta)', 1, true),
  ('51955100-0000-4000-8000-000000000002', '51955000-0000-4000-8000-000000000001',
   'schrader', 'Auto (Schrader)', 2, true);

insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
values ('51956000-0000-4000-8000-000000000001', '51900000-0000-4000-8000-000000000001',
  'sigue_test_tube', 'Cámara (prueba)', 'tube', '{}'::jsonb);

insert into public.spec_template_fields (template_id, spec_definition_id, section_key, sort_order)
values
  ('51956000-0000-4000-8000-000000000001', '51955000-0000-4000-8000-000000000001', 'primary', 1),
  ('51956000-0000-4000-8000-000000000001', '51955000-0000-4000-8000-000000000002', 'measurement', 2);

update public.products
set spec_template_id = '51956000-0000-4000-8000-000000000001'
where id in (
  '51900000-0000-4000-8000-000000000101',
  '51900000-0000-4000-8000-000000000102'
);

insert into public.spec_facts (
  id, tenant_id, subject_type, subject_id, spec_definition_id,
  value_number, source, confirmed
) values
  ('51957000-0000-4000-8000-000000000001', '51900000-0000-4000-8000-000000000001', 'product',
   '51900000-0000-4000-8000-000000000101', '51955000-0000-4000-8000-000000000001', null, 'catalog', true),
  ('51957000-0000-4000-8000-000000000002', '51900000-0000-4000-8000-000000000001', 'product',
   '51900000-0000-4000-8000-000000000101', '51955000-0000-4000-8000-000000000002', 622, 'catalog', true),
  ('51957000-0000-4000-8000-000000000004', '51900000-0000-4000-8000-000000000001', 'product',
   '51900000-0000-4000-8000-000000000102', '51955000-0000-4000-8000-000000000002', 559, 'catalog', true);

insert into public.spec_fact_values (fact_id, value_id, position) values
  ('51957000-0000-4000-8000-000000000001', '51955100-0000-4000-8000-000000000001', 0);

set local session_replication_role = origin;

analyze public.products;

-- ── Cada cosa tiene una dueña ───────────────────────────────────────────────

select ok(
  (select c.relrowsecurity from pg_class c
    where c.oid = 'public.catalog_search_documents_pending'::regclass)
  and not has_table_privilege('anon', 'public.catalog_search_documents_pending', 'select')
  and not has_table_privilege('authenticated', 'public.catalog_search_documents_pending', 'select')
  and not has_table_privilege('authenticated', 'public.catalog_search_documents_pending', 'insert'),
  'the notes are closed to the public key and to the staff');

select is(
  (select count(*)::integer from pg_index i
    where i.indrelid = 'public.catalog_search_documents_pending'::regclass
      and i.indisunique and not i.indisprimary),
  0, 'a note is only ever appended: no unique key a writer could wait on');

select ok(
  (select l.lanname = 'sql' and p.provolatile = 'i' and p.proconfig is null
          and not p.prosecdef and not p.proisstrict
     from pg_proc p join pg_language l on l.oid = p.prolang
    where p.oid = 'public.catalog_search_document_wanted_internal_v1(public.products)'::regprocedure),
  'which products carry a document is one rule the planner can merge');

select ok(
  (select bool_and(not has_function_privilege(r.role, f.fn, 'execute'))
     from (values ('anon'), ('authenticated')) r(role)
    cross join (values
      ('public.catalog_search_document_wanted_internal_v1(public.products)'),
      ('public.catalog_search_documents_build_internal_v1(uuid, uuid[])'),
      ('public.catalog_search_documents_note_product_internal_v1()'),
      ('public.catalog_search_documents_note_forgotten_internal_v1()'),
      ('public.catalog_search_documents_refresh_v1(integer)'),
      ('public.catalog_search_documents_reconcile_v1(integer, interval)')
    ) f(fn)),
  'none of it can be called with the public key or by the staff');

select ok(
  exists (select 1 from pg_trigger t
           where t.tgrelid = 'public.products'::regclass
             and t.tgname = 'catalog_search_documents_note'
             and t.tgenabled = 'O'
             and t.tgtype & 1 = 1 and t.tgtype & 2 = 0
             and t.tgtype & 4 = 4 and t.tgtype & 16 = 16)
  and exists (select 1 from pg_trigger t
               where t.tgrelid = 'public.catalog_search_documents'::regclass
                 and t.tgname = 'catalog_search_documents_note_forgotten'
                 and t.tgenabled = 'O'
                 and t.tgtype & 1 = 0 and t.tgtype & 8 = 8),
  'a product notes its change and a forgotten document is noted');

select ok(
  position('catalog_search_document_wanted_internal_v1' in pg_temp.plan_of($q$
    select p.id from public.products p
     where public.catalog_search_document_wanted_internal_v1(p)
  $q$)) = 0,
  'the rule is merged into the statement that uses it');

-- ── Lo escrito con los disparadores apagados es de la defensa ───────────────

select is(pg_temp.noted(), '{}'::text[],
  'a write made with triggers off notes nothing');
select is(public.catalog_search_documents_refresh_v1(), 0,
  'so the every-minute pass has nothing to build');
select is(pg_temp.docs_of('51900000-0000-4000-8000-000000000001'), '{}'::text[],
  'and builds nothing');
select is(public.catalog_search_documents_reconcile_v1(), 5,
  'the nightly defense finds every listed product without a document');
select is(pg_temp.docs_of('51900000-0000-4000-8000-000000000001'),
  array['SIGUE-101', 'SIGUE-102', 'SIGUE-103', 'SIGUE-104'],
  'one document per listed product, none for the one kept out of the store');
select is(pg_temp.docs_of('51900000-0000-4000-8000-000000000002'), array['SIGUE-201'],
  'in every shop');
select is(pg_temp.old_refresh(), 0,
  'what it leaves, the old pass finds nothing to rebuild in');

-- ── Sin anotaciones, la pasada de cada minuto no lee el catálogo ────────────

create temp table before_idle as
select pg_temp.visits('products') as products,
       pg_temp.visits('catalog_search_documents') as documents,
       pg_temp.visits('catalog_search_words') as words;
select is(public.catalog_search_documents_refresh_v1(), 0, 'with no notes it rebuilds nothing');
select is(
  (select array[pg_temp.visits('products') - b.products,
                pg_temp.visits('catalog_search_documents') - b.documents,
                pg_temp.visits('catalog_search_words') - b.words]
     from before_idle b),
  array[0, 0, 0]::bigint[],
  'and goes zero times to the products, to the documents or to the words (it went to all 1,530 products and 1,637 documents every minute)');

-- The counter is not blind: the pass of 2026-12-04, with the same nothing to
-- do, went to both tables.
create temp table before_old as
select pg_temp.visits('products') as products,
       pg_temp.visits('catalog_search_documents') as documents;
select is(pg_temp.old_refresh(), 0, 'the old pass also had nothing to rebuild');
select ok(
  (select pg_temp.visits('products') - b.products >= 1
      and pg_temp.visits('catalog_search_documents') - b.documents >= 1
     from before_old b),
  'but read the products and the documents to learn it');

-- ── Qué anota un producto ───────────────────────────────────────────────────

update public.products set price = price + 100, cost = cost + 10
 where id = '51900000-0000-4000-8000-000000000101';
select is(pg_temp.noted(), '{}'::text[], 'a price change notes nothing: no document reads the price');

update public.products set name = 'Cámara guardada aro 26'
 where id = '51900000-0000-4000-8000-000000000105';
select is(pg_temp.noted(), '{}'::text[], 'nor a rename of a product the store does not list');

update public.products set name = 'Cámara CST aro 16'
 where id = '51900000-0000-4000-8000-000000000103';
select is(pg_temp.noted(), array['SIGUE-103'], 'a renamed product notes itself');
select ok((pg_temp.doc('SIGUE-103')).name_n like '%20%',
  'its old document stays until the pass (the search computes it meanwhile)');

create temp table before_one as
select pg_temp.walks('catalog_search_documents') as documents;
select is(public.catalog_search_documents_refresh_v1(), 1, 'the pass rebuilds that one');
select ok((pg_temp.doc('SIGUE-103')).name_n like '%16%', 'with the new name');
select is(pg_temp.noted(), '{}'::text[], 'and the note is gone');
select is(
  (select pg_temp.walks('catalog_search_documents') - b.documents from before_one b),
  0::bigint, 'without walking the documents');
-- The pass's own read of the noted products goes by their key. (Building a
-- document walks the products once inside the spec-sheet reader, as it did
-- before this change: that is the builder's cost, paid only on a change.)
select ok(
  pg_temp.plan_of($q$
    select p.id from public.products p
     where p.tenant_id = '51900000-0000-4000-8000-000000000001'
       and p.id = any (array['51900000-0000-4000-8000-000000000103']::uuid[])
       and public.catalog_search_document_wanted_internal_v1(p)
  $q$) !~ 'Seq Scan',
  'and reading the noted products by their key');

update public.products set is_published = true
 where id = '51900000-0000-4000-8000-000000000105';
select is(pg_temp.noted(), array['SIGUE-105'], 'a product that enters the store notes itself');
select is(public.catalog_search_documents_refresh_v1(), 1, 'and gets its document');
select ok((pg_temp.doc('SIGUE-105')).name_n like '%26%', 'as it is now');

update public.products set is_published = false
 where id = '51900000-0000-4000-8000-000000000104';
select is(pg_temp.noted(), '{}'::text[], 'a product that leaves the store notes nothing');
select ok((pg_temp.doc('SIGUE-104')).product_id is not null, 'its document stays, as before');

update public.products set name = 'Cámara Kenda 29 x 2.20'
 where id = '51900000-0000-4000-8000-000000000101';
update public.products set name = 'Cámara Kenda 29 x 2.30'
 where id = '51900000-0000-4000-8000-000000000101';
select is(pg_temp.noted(), array['SIGUE-101', 'SIGUE-101'], 'two changes are two notes');
select is(public.catalog_search_documents_refresh_v1(), 1, 'and one rebuild');
select ok((pg_temp.doc('SIGUE-101')).name_n like '%2 30%' or (pg_temp.doc('SIGUE-101')).name_n like '%2.30%',
  'of the product as it ended');

-- ── Un documento olvidado se anota, lo olvide quien lo olvide ───────────────

update public.spec_facts set value_number = 584
 where id = '51957000-0000-4000-8000-000000000004';
select ok((pg_temp.doc('SIGUE-102')).product_id is null, 'a changed spec fact forgets its product''s document');
select is(pg_temp.noted(), array['SIGUE-102'], 'and the forgotten document is noted');
select is(public.catalog_search_documents_refresh_v1(), 1, 'the pass rebuilds it');
select ok('bead:584' = any ((pg_temp.doc('SIGUE-102')).measures), 'from the new sheet');

delete from public.spec_fact_values
 where fact_id = '51957000-0000-4000-8000-000000000001';
select is(pg_temp.noted(), array['SIGUE-101'], 'removing an option value notes its product too');
select is(public.catalog_search_documents_refresh_v1(), 1, 'and it is rebuilt');
select ok((pg_temp.doc('SIGUE-101')).spec_n not like '%presta%', 'without the option');

delete from public.catalog_search_documents
 where tenant_id = '51900000-0000-4000-8000-000000000002';
select is(pg_temp.noted(), array['SIGUE-201'], 'a document deleted by hand, as a migration does, is noted');
select is(public.catalog_search_documents_refresh_v1(), 1, 'and rebuilt');

insert into public.catalog_search_terms (tenant_id, concept, kind, terms, broader, phrases)
values ('51900000-0000-4000-8000-000000000001', 'sigue_test_concept', 'attribute',
  array['siguetest'], array[]::text[], array[]::text[]);
select is(
  (select count(*)::integer from public.catalog_search_documents
    where tenant_id in ('51900000-0000-4000-8000-000000000001', '51900000-0000-4000-8000-000000000002')),
  0, 'a change to the vocabulary forgets every document');
select is(pg_temp.noted(),
  array['SIGUE-101', 'SIGUE-102', 'SIGUE-103', 'SIGUE-104', 'SIGUE-105', 'SIGUE-201'],
  'and every one of them is noted');
select is(public.catalog_search_documents_refresh_v1(), 5, 'the pass rebuilds the listed ones');
select is(pg_temp.docs_of('51900000-0000-4000-8000-000000000001'),
  array['SIGUE-101', 'SIGUE-102', 'SIGUE-103', 'SIGUE-105'],
  'and not the one that left the store');
select is(pg_temp.noted(), '{}'::text[], 'nothing is left noted');
select ok(
  exists (select 1 from public.catalog_search_words w
           where w.tenant_id = '51900000-0000-4000-8000-000000000001' and w.word = 'siguetest'),
  'the shop''s words are rebuilt with its documents');

-- ── Límite, productos que ya no están ───────────────────────────────────────

update public.products set brand = brand || ' Pro'
 where id in ('51900000-0000-4000-8000-000000000101',
              '51900000-0000-4000-8000-000000000102',
              '51900000-0000-4000-8000-000000000103');
select is(public.catalog_search_documents_refresh_v1(2), 2, 'a pass rebuilds at most its limit per shop');
select is(cardinality(pg_temp.noted()), 1, 'the rest stays noted');
select is(public.catalog_search_documents_refresh_v1(2), 1, 'for the next pass');
select is(pg_temp.noted(), '{}'::text[], 'until nothing is left');

insert into public.catalog_search_documents_pending (tenant_id, product_id)
values ('51900000-0000-4000-8000-000000000001', '51900000-0000-4000-8000-0000000009ff');
select is(public.catalog_search_documents_refresh_v1(), 0, 'a note of a product that no longer exists rebuilds nothing');
select is(
  (select count(*)::integer from public.catalog_search_documents_pending), 0,
  'and does not stay in the list');

-- ── Lo que deja la pasada nueva es lo que dejaba la vieja ───────────────────

select is(pg_temp.old_refresh(), 0,
  'after all of it, the old comparison of everything finds nothing to rebuild');

select results_eq(
  $q$
    select p.sku, d.source_md5, d.name_n, d.brand_n, d.spec_n, d.alias_n, d.measures
      from public.catalog_search_documents d
      join public.products p on p.id = d.product_id
     where d.tenant_id = '51900000-0000-4000-8000-000000000001'
       and public.catalog_search_document_wanted_internal_v1(p)
     order by p.sku
  $q$,
  $q$
    select p.sku, c.source_md5, c.name_n, c.brand_n, c.spec_n, c.alias_n, c.measures
      from public.products p
      join public.catalog_search_documents_compute_internal_v1(
             '51900000-0000-4000-8000-000000000001',
             array(select x.id from public.products x
                    where x.tenant_id = '51900000-0000-4000-8000-000000000001')) c
        on c.product_id = p.id
     where public.catalog_search_document_wanted_internal_v1(p)
     order by p.sku
  $q$,
  'every listed product''s document is what building it now gives');

-- ── La defensa de cada noche rehace todo ────────────────────────────────────

select is(public.catalog_search_documents_reconcile_v1(2000, interval '1 hour'), 0,
  'the nightly pass leaves what was just built');
update public.catalog_search_documents set built_at = now() - interval '2 hours'
 where tenant_id in ('51900000-0000-4000-8000-000000000001', '51900000-0000-4000-8000-000000000002');
select is(public.catalog_search_documents_reconcile_v1(2000, interval '1 hour'), 5,
  'and rebuilds every listed document older than what it is asked');
select is(pg_temp.noted(), '{}'::text[], 'without noting anything: nothing was forgotten');

select * from finish();

rollback;
