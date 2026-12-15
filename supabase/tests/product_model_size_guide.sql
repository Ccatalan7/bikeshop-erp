begin;

select no_plan();

-- Guía de tallas de un modelo (20261215201743). El equipo escribe una fila
-- por talla y queda en la ficha de cada variante de esa talla; la tienda la
-- recibe con el modelo. Sin estatura declarada no hay guía.
--
-- Corre contra la forma de producción (scripts/db/test_production_shape.sh),
-- o contra producción con la migración pegada en el marcador, sin su
-- begin/commit: todo se devuelve al final.

-- @migration

insert into public.tenants (id, shop_name, currency, timezone, is_active) values
  ('c2a00000-0000-4000-8000-000000000001', 'Taller tallas', 'CLP', 'America/Santiago', true),
  ('c2a00000-0000-4000-8000-000000000002', 'Otro taller tallas', 'CLP', 'America/Santiago', true);

-- Crear una tienda deja su id en la sesión: se limpia después, como en
-- product_models_variants.sql.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c2a00000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'admin-tallas@example.invalid', '', now(), '{}'::jsonb,
   '{"tenant_id":"c2a00000-0000-4000-8000-000000000001"}'::jsonb, now(), now()),
  ('c2a00000-0000-4000-8000-000000000092', 'authenticated', 'authenticated',
   'caja-tallas@example.invalid', '', now(), '{}'::jsonb,
   '{"tenant_id":"c2a00000-0000-4000-8000-000000000001"}'::jsonb, now(), now());
delete from public.user_profiles where user_id in (
  'c2a00000-0000-4000-8000-000000000091', 'c2a00000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c2a00000-0000-4000-8000-000000000091', 'c2a00000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true),
  ('c2a00000-0000-4000-8000-000000000092', 'c2a00000-0000-4000-8000-000000000001', 'cashier', '{}'::jsonb, true);

insert into public.website_settings (tenant_id, key, value) values
  ('c2a00000-0000-4000-8000-000000000001', 'product_visibility_stock_policy', 'available_only')
on conflict (tenant_id, key) do update set value = excluded.value;

insert into public.product_categories
  (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website)
values
  ('c2a00000-0000-4000-8000-000000000201', 'c2a00000-0000-4000-8000-000000000001',
   'Cuadros de prueba', 'Cuadros de prueba', null, 0, true, true),
  ('c2a00000-0000-4000-8000-000000000202', 'c2a00000-0000-4000-8000-000000000001',
   'Protecciones de prueba', 'Protecciones de prueba', null, 0, true, true);

-- El cuadro lleva su ficha técnica (la plantilla global «Cuadro»); la
-- rodillera no tiene plantilla: la guía sirve igual.
select set_config('request.jwt.claim.role', 'service_role', true);
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, website_price_mode, category_id, category_name, spec_template_id
)
select v.id::uuid, 'c2a00000-0000-4000-8000-000000000001', v.name, v.sku, v.price,
       30000, 19, 'product', false, true, 2, 2, true, true, v.on_website, 'exact',
       v.category::uuid, v.category_name,
       case when v.frame then (
         select t.id from public.spec_templates t
          where t.key = 'frame' and t.tenant_id is null) end
  from (values
    ('c2a00000-0000-4000-8000-000000000101', 'Cuadro Varia Negro S1', 'TAL-101', 890000, true,
     'c2a00000-0000-4000-8000-000000000201', 'Cuadros de prueba', true),
    ('c2a00000-0000-4000-8000-000000000102', 'Cuadro Varia Negro S2', 'TAL-102', 890000, true,
     'c2a00000-0000-4000-8000-000000000201', 'Cuadros de prueba', true),
    ('c2a00000-0000-4000-8000-000000000103', 'Cuadro Varia Azul S2', 'TAL-103', 890000, true,
     'c2a00000-0000-4000-8000-000000000201', 'Cuadros de prueba', true),
    ('c2a00000-0000-4000-8000-000000000104', 'Cuadro Varia Azul S3', 'TAL-104', 890000, true,
     'c2a00000-0000-4000-8000-000000000201', 'Cuadros de prueba', true),
    ('c2a00000-0000-4000-8000-000000000111', 'Rodillera Varia M', 'TAL-111', 65990, true,
     'c2a00000-0000-4000-8000-000000000202', 'Protecciones de prueba', false),
    ('c2a00000-0000-4000-8000-000000000112', 'Rodillera Varia L', 'TAL-112', 65990, true,
     'c2a00000-0000-4000-8000-000000000202', 'Protecciones de prueba', false)
  ) v(id, name, sku, price, on_website, category, category_name, frame);

-- Una de las variantes ya declara otra medida de su geometría, y su reach en
-- centímetros.
insert into public.spec_facts (
  tenant_id, subject_type, subject_id, spec_definition_id, value_json, source)
select 'c2a00000-0000-4000-8000-000000000001', 'product',
       'c2a00000-0000-4000-8000-000000000102', d.id,
       '{"schema_version":1,"rows":[
          {"id":"stack","values":{"measure":"Altura (stack)","value":"62","unit":"cm"},"sources":[]},
          {"id":"alcance","values":{"measure":"Alcance (reach)","value":"47","unit":"cm"},"sources":[]}]}'::jsonb,
       'research'
  from public.spec_definitions d
 where d.key = 'frame_geometry_measurements' and d.tenant_id is null;
select set_config('request.jwt.claim.role', '', true);

-- ---------------------------------------------------------------------------
-- Quién puede.
-- ---------------------------------------------------------------------------

select ok(
  has_function_privilege('authenticated', 'public.product_model_size_guide_save_v1(uuid, uuid, jsonb)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.product_model_size_guide_save_v1(uuid, uuid, jsonb)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.product_model_size_guide_save_v1(uuid, uuid, jsonb)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.product_size_fits_internal_v1(uuid, uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.product_size_fits_internal_v1(uuid, uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.product_sheet_number_put_internal_v1(uuid, uuid, uuid, numeric)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.product_sheet_reach_put_internal_v1(uuid, uuid, numeric)', 'EXECUTE'),
  'the team saves the guide; its parts are private');

select set_config('request.jwt.claims', '{"sub":"c2a00000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'c2a00000-0000-4000-8000-000000000091', true);
set local role authenticated;

create temp table the_frame on commit drop as
select public.product_model_save_v1('c2a00000-0000-4000-8000-000000000001',
  '{"name":"Cuadro Varia",
    "axes":[{"name":"Color","values":["Negro","Azul"]},
            {"name":"Talla","values":["S1","S2","S3"]}],
    "members":[
      {"product_id":"c2a00000-0000-4000-8000-000000000101","options":{"Color":"Negro","Talla":"S1"}},
      {"product_id":"c2a00000-0000-4000-8000-000000000102","options":{"Color":"Negro","Talla":"S2"}},
      {"product_id":"c2a00000-0000-4000-8000-000000000103","options":{"Color":"Azul","Talla":"S2"}},
      {"product_id":"c2a00000-0000-4000-8000-000000000104","options":{"Color":"Azul","Talla":"S3"}}]}'::jsonb) as doc;
create temp table the_pad on commit drop as
select public.product_model_save_v1('c2a00000-0000-4000-8000-000000000001',
  '{"name":"Rodillera Varia",
    "axes":[{"name":"Talla","values":["M","L"]}],
    "members":[
      {"product_id":"c2a00000-0000-4000-8000-000000000111","options":{"Talla":"M"}},
      {"product_id":"c2a00000-0000-4000-8000-000000000112","options":{"Talla":"L"}}]}'::jsonb) as doc;

select is(
  (select array_agg((m ->> 'sku') || ' ' || coalesce(m ->> 'fit', '-') order by m ->> 'sku')
     from the_frame, jsonb_array_elements(doc -> 'members') m),
  array['TAL-101 -', 'TAL-102 {"reach_mm": 470}', 'TAL-103 -', 'TAL-104 -'],
  'a variant brings what its sheet declares, the reach in millimetres');
select is(
  (select (select doc -> 'reach_applies' from the_frame)
       || (select doc -> 'reach_applies' from the_pad)),
  '[true, false]'::jsonb,
  'the reach belongs to what has frame geometry in its sheet');

-- Guarda una guía y dice el código del rechazo, con su detalle.
create function pg_temp.refused(p_model uuid, p_guide jsonb, p_tenant uuid default 'c2a00000-0000-4000-8000-000000000001')
returns text
language plpgsql
as $$
declare v_state text; v_message text; v_detail text;
begin
  perform public.product_model_size_guide_save_v1(p_tenant, p_model, p_guide);
  return 'guardó';
exception when others then
  get stacked diagnostics v_state = returned_sqlstate, v_message = message_text, v_detail = pg_exception_detail;
  return v_state || ' ' || v_message || case when v_detail <> '' then ' ' || v_detail else '' end;
end;
$$;
create function pg_temp.frame() returns uuid language sql as
  $$select (doc ->> 'id')::uuid from the_frame$$;

select is(
  pg_temp.refused('c2a00000-0000-4000-8000-000000000999',
    '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":160}]}'),
  'P0002 product_model_not_found',
  'a model that does not exist');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Tamaño","sizes":[{"value":"S1","height_min_cm":160}]}'),
  '22023 product_model_guide_invalid axis',
  'the axis is one of the model');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[]}'),
  '22023 product_model_guide_invalid sizes',
  'a guide has sizes');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"XL","height_min_cm":160}]}'),
  '22023 product_model_guide_invalid sizes',
  'a size the model does not have is refused');
select is(
  pg_temp.refused(pg_temp.frame(),
    '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":160},{"value":"S1","height_min_cm":161}]}'),
  '22023 product_model_guide_invalid sizes',
  'a size comes once');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S1","peso_kg":60}]}'),
  '22023 product_model_guide_invalid sizes',
  'an unknown column is not swallowed');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":"160"}]}'),
  '22023 product_model_guide_invalid S1',
  'a height is a number');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":1.6}]}'),
  '22023 product_model_guide_invalid S1',
  'a height in metres is refused with its size');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S2","reach_mm":47}]}'),
  '22023 product_model_guide_invalid S2',
  'a reach in centimetres is refused with its size');
select is(
  pg_temp.refused(pg_temp.frame(),
    '{"axis":"Talla","sizes":[{"value":"S2","height_min_cm":185,"height_max_cm":165}]}'),
  '22023 product_model_guide_invalid S2',
  'a range the wrong way round is refused');
select is(
  (select count(*)::integer from jsonb_array_elements(
     public.product_model_for_product_v1('c2a00000-0000-4000-8000-000000000001',
       'c2a00000-0000-4000-8000-000000000101') -> 'members') m
    where m -> 'fit' ? 'height_min_cm'),
  0,
  'nothing of a refused guide stays');

-- ---------------------------------------------------------------------------
-- Guardar.
-- ---------------------------------------------------------------------------

create temp table saved on commit drop as
select public.product_model_size_guide_save_v1('c2a00000-0000-4000-8000-000000000001',
  pg_temp.frame(),
  jsonb_build_object(
    'updated_at', (select doc ->> 'updated_at' from the_frame),
    'axis', 'Talla',
    'sizes', '[{"value":"S1","height_min_cm":160,"height_max_cm":165,"reach_mm":440},
               {"value":"S2","height_min_cm":165,"height_max_cm":185,"reach_mm":470},
               {"value":"S3","height_min_cm":180,"height_max_cm":190,"reach_mm":490}]'::jsonb)) as doc;

select is(
  (select jsonb_object_agg(m ->> 'sku', m -> 'fit')
     from saved, jsonb_array_elements(doc -> 'members') m),
  '{"TAL-101":{"height_min_cm":160,"height_max_cm":165,"reach_mm":440},
    "TAL-102":{"height_min_cm":165,"height_max_cm":185,"reach_mm":470},
    "TAL-103":{"height_min_cm":165,"height_max_cm":185,"reach_mm":470},
    "TAL-104":{"height_min_cm":180,"height_max_cm":190,"reach_mm":490}}'::jsonb,
  'one row per size reaches every colour of that size');
select isnt(
  (select doc ->> 'updated_at' from saved),
  (select doc ->> 'updated_at' from the_frame),
  'the model says it changed');
select is(
  pg_temp.refused(pg_temp.frame(), jsonb_build_object(
    'updated_at', (select doc ->> 'updated_at' from the_frame),
    'axis', 'Talla', 'sizes', '[{"value":"S1","height_min_cm":161}]'::jsonb)),
  'PT409 product_model_stale',
  'a guide based on an old read is refused, with a code the app receives once');
select throws_ok(
  format($$select public.product_model_save_v1('c2a00000-0000-4000-8000-000000000001',
    (select doc from the_frame) || jsonb_build_object('updated_at', %L))$$,
    '2020-01-01T00:00:00+00:00'),
  'PT409', 'product_model_stale',
  'and so is the model itself');
reset role;

-- Lo escribió una persona, en su ficha, sin tocar lo que ya decía.
select is(
  (select array_agg(distinct f.source || ' ' || f.confirmed order by f.source || ' ' || f.confirmed)
     from public.spec_facts f
     join public.spec_definitions d on d.id = f.spec_definition_id
    where f.tenant_id = 'c2a00000-0000-4000-8000-000000000001'
      and d.key in ('rider_height_min_cm', 'rider_height_max_cm')),
  array['mechanic false'],
  'the heights are an answer of the team');
select is(
  (select f.value_json -> 'rows' from public.spec_facts f
     join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'frame_geometry_measurements'
    where f.subject_id = 'c2a00000-0000-4000-8000-000000000102') -> 1 -> 'values',
  '{"measure":"Alcance (reach)","value":"47","unit":"cm"}'::jsonb,
  'a reach that says the same in centimetres is left as it was written');
select is(
  (select f.source from public.spec_facts f
     join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'frame_geometry_measurements'
    where f.subject_id = 'c2a00000-0000-4000-8000-000000000102'),
  'research',
  'and keeps where it came from');
select ok(
  (select bool_and((c ->> 'revision_after')::bigint = p.spec_revision
                   and (c ->> 'revision_after')::bigint > (c ->> 'revision_before')::bigint)
     from saved, jsonb_array_elements(doc -> 'sheet_changes') c
     join public.products p on p.id = (c ->> 'product_id')::uuid),
  'each sheet says its version before and after, so an open form follows it');
select is(
  (select c -> 'geometry' -> 'rows' -> 0 -> 'values' ->> 'value'
     from saved, jsonb_array_elements(doc -> 'sheet_changes') c
    where c ->> 'product_id' = 'c2a00000-0000-4000-8000-000000000101'),
  '440',
  'and the geometry that is now in it');

-- Guardar lo mismo otra vez no escribe nada en las fichas.
set local role authenticated;
create temp table again on commit drop as
select public.product_model_size_guide_save_v1('c2a00000-0000-4000-8000-000000000001',
  pg_temp.frame(),
  '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":160,"height_max_cm":165,"reach_mm":440},
                            {"value":"S2","height_min_cm":165.0,"height_max_cm":185,"reach_mm":470}]}') as doc;
select is(
  (select count(*)::integer from again, jsonb_array_elements(doc -> 'sheet_changes') c
    where c ->> 'revision_after' is distinct from c ->> 'revision_before'),
  0,
  'saying the same again writes nothing');

-- Sólo lo que viene: cambiar el reach conserva la otra medida y la estatura.
create temp table only_reach on commit drop as
select public.product_model_size_guide_save_v1('c2a00000-0000-4000-8000-000000000001',
  pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S2","reach_mm":472.5}]}') as doc;
select is(
  (select m -> 'fit' from only_reach, jsonb_array_elements(doc -> 'members') m where m ->> 'sku' = 'TAL-102'),
  '{"height_min_cm":165,"height_max_cm":185,"reach_mm":472.5}'::jsonb,
  'what does not come stays as it was');
select is(
  (select jsonb_agg(r -> 'values' ->> 'value' || ' ' || (r -> 'values' ->> 'unit') order by r ->> 'id')
     from only_reach, jsonb_array_elements(doc -> 'sheet_changes') c,
          jsonb_array_elements(c -> 'geometry' -> 'rows') r
    where c ->> 'product_id' = 'c2a00000-0000-4000-8000-000000000102'),
  '["472.5 mm", "62 cm"]'::jsonb,
  'the other measures of the frame are not touched');
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S2","height_max_cm":160}]}'),
  '22023 product_model_guide_invalid S2',
  'one end alone cannot turn the stored range around');

-- La rodillera, sin plantilla: estatura sí, y un solo lado vale.
create temp table pad_saved on commit drop as
select public.product_model_size_guide_save_v1('c2a00000-0000-4000-8000-000000000001',
  (select (doc ->> 'id')::uuid from the_pad),
  '{"axis":"Talla","sizes":[{"value":"M","height_min_cm":null,"height_max_cm":175},
                            {"value":"L","height_min_cm":170}]}') as doc;
select is(
  (select jsonb_agg(m -> 'fit' order by m ->> 'sku') from pad_saved, jsonb_array_elements(doc -> 'members') m),
  '[{"height_max_cm":175},{"height_min_cm":170}]'::jsonb,
  'a model without a technical template has its guide too, one-sided if that is what is known');
reset role;

-- ---------------------------------------------------------------------------
-- Lo que ve un visitante.
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local role anon;
select is(
  (select jsonb_object_agg(v ->> 'sku', v -> 'fit')
     from jsonb_array_elements(public.get_public_product_page_v2(
       'c2a00000-0000-4000-8000-000000000001', 'TAL-104', null, true) -> 'model' -> 'variants') v),
  '{"TAL-101":{"height_min_cm":160,"height_max_cm":165,"reach_mm":440},
    "TAL-102":{"height_min_cm":165,"height_max_cm":185,"reach_mm":472.5},
    "TAL-103":{"height_min_cm":165,"height_max_cm":185,"reach_mm":472.5},
    "TAL-104":{"height_min_cm":180,"height_max_cm":190,"reach_mm":490}}'::jsonb,
  'the product page carries who each variant is for');
reset role;

-- Quitar un dato lo saca de la ficha y de la tienda.
select set_config('request.jwt.claims', '{"sub":"c2a00000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'c2a00000-0000-4000-8000-000000000091', true);
set local role authenticated;
select lives_ok(
  $$select public.product_model_size_guide_save_v1('c2a00000-0000-4000-8000-000000000001',
    pg_temp.frame(),
    '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":null,"height_max_cm":null,"reach_mm":null},
                              {"value":"S2","reach_mm":null}]}')$$,
  'a value can be taken away');
reset role;
select is(
  (select count(*)::integer from public.spec_facts f
    where f.tenant_id = 'c2a00000-0000-4000-8000-000000000001'
      and f.subject_id = 'c2a00000-0000-4000-8000-000000000101'),
  0,
  'the sheet keeps no empty answers');
select is(
  (select f.value_json -> 'rows' from public.spec_facts f
     join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'frame_geometry_measurements'
    where f.subject_id = 'c2a00000-0000-4000-8000-000000000102') -> 0 -> 'values',
  '{"measure":"Altura (stack)","value":"62","unit":"cm"}'::jsonb,
  'taking the reach away leaves the rest of the geometry');
set local role anon;
select is(
  (select array_agg(v ->> 'sku' order by v ->> 'sku')
     from jsonb_array_elements(public.get_public_product_model_v1(
       'c2a00000-0000-4000-8000-000000000001',
       'c2a00000-0000-4000-8000-000000000101') -> 'variants') v
    where v ? 'fit'),
  array['TAL-102', 'TAL-103', 'TAL-104'],
  'a variant without data says nothing');
reset role;

-- ---------------------------------------------------------------------------
-- Quién no puede.
-- ---------------------------------------------------------------------------

set local role authenticated;
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":160}]}',
    'c2a00000-0000-4000-8000-000000000002'),
  '42501 catalog_tenant_forbidden',
  'nobody writes another shop''s guide');
reset role;
select set_config('request.jwt.claims', '{"sub":"c2a00000-0000-4000-8000-000000000092","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'c2a00000-0000-4000-8000-000000000092', true);
set local role authenticated;
select is(
  pg_temp.refused(pg_temp.frame(), '{"axis":"Talla","sizes":[{"value":"S1","height_min_cm":160}]}'),
  '42501 catalog_edit_forbidden',
  'the cashier does not write it either');
reset role;

-- Las reglas diferidas de la ficha se cumplen al cerrar.
select lives_ok('set constraints all immediate', 'every sheet is valid at commit');

select * from finish();
rollback;
