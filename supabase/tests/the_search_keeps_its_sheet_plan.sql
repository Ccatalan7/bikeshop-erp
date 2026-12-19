-- R-136 · Las dos preguntas que la búsqueda del inventario le hace a cada ficha guardan su plan y
-- responden lo mismo que antes: la definición que usa ese producto, de su taller y de su plantilla.
-- Migración: 20261219053000_the_search_keeps_its_sheet_plan.sql.

begin;
\ir fixtures/product_spec_binding_prerequisites.sql
select no_plan();

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name) values
  ('99b81000-0000-4000-8000-000000000001', 'Plan A'),
  ('99b81000-0000-4000-8000-000000000002', 'Plan B');
insert into public.product_categories (id, tenant_id, name, full_path) values
  ('99b81000-0000-4000-8000-000000000010', '99b81000-0000-4000-8000-000000000001', 'Plan chains', 'Plan chains');
insert into public.category_tech_mappings (tenant_id, category_id, technical_family, template_id, status)
select '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000010', 'chain', id, 'active'
  from public.spec_templates where key = 'chain' and tenant_id is null;
insert into public.products (id, tenant_id, name, sku, category_id, price, cost, is_active) values
  ('99b81000-0000-4000-8000-000000000020', '99b81000-0000-4000-8000-000000000001', 'Plan chain', 'PLAN-CHAIN',
   '99b81000-0000-4000-8000-000000000010', 100, 50, true),
  ('99b81000-0000-4000-8000-000000000021', '99b81000-0000-4000-8000-000000000001', 'Plan without sheet', 'PLAN-NONE',
   null, 100, 50, true);

-- Lo que guarda el plan es el lenguaje: `sql` con `SET` se planifica en cada llamada.
select is(
  (select string_agg(distinct l.lanname::text, ',')
     from pg_proc p join pg_language l on l.oid = p.prolang
    where p.oid in (
      'public.spec_product_field_definition_internal_v1(uuid,uuid,text)'::regprocedure,
      'public.spec_product_field_is_active_internal_v1(uuid,uuid,text)'::regprocedure)),
  'plpgsql', 'las dos preguntas por ficha guardan su plan');

-- Cada campo vigente de la plantilla responde su definición, y sólo ésa.
select is(
  (select count(*)::integer
     from public.spec_templates t
     join public.spec_template_fields f on f.template_id = t.id
     join public.spec_definitions d on d.id = f.spec_definition_id
    where t.key = 'chain' and t.tenant_id is null and d.tenant_id is null
      and coalesce(t.form_contract -> 'roles' ->> d.key, 'primary') <> 'legacy'
      and public.spec_product_field_definition_internal_v1(
            '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000020', d.key)
          is distinct from d.id),
  0, 'cada campo de la ficha responde su propia definición');
select ok(
  public.spec_product_field_is_active_internal_v1(
    '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000020', 'link_count'),
  'un campo de la ficha está activo');

select is(
  public.spec_product_field_definition_internal_v1(
    '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000020', 'no_existe'),
  null::uuid, 'un campo que no existe no tiene definición');
select is(
  public.spec_product_field_is_active_internal_v1(
    '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000020', 'no_existe'),
  false, 'y no está activo: es falso, no nulo');
select is(
  public.spec_product_field_definition_internal_v1(
    '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000021', 'link_count'),
  null::uuid, 'un producto sin ficha no responde la de otro');
select is(
  public.spec_product_field_definition_internal_v1(
    '99b81000-0000-4000-8000-000000000002', '99b81000-0000-4000-8000-000000000020', 'link_count'),
  null::uuid, 'otro taller no lee la ficha de éste');

-- El plan guardado no se queda con la ficha de antes.
update public.category_tech_mappings
   set technical_family = 'tire',
       template_id = (select id from public.spec_templates where key = 'tire' and tenant_id is null)
 where tenant_id = '99b81000-0000-4000-8000-000000000001';
select is(
  public.spec_product_field_is_active_internal_v1(
    '99b81000-0000-4000-8000-000000000001', '99b81000-0000-4000-8000-000000000020', 'link_count'),
  false, 'al cambiar de plantilla, en la misma conexión, el campo anterior deja de estar activo');

select ok(
  not exists (
    select 1 from unnest(array['anon', 'authenticated']) role
     cross join unnest(array[
       'public.spec_product_field_definition_internal_v1(uuid,uuid,text)',
       'public.spec_product_field_is_active_internal_v1(uuid,uuid,text)']) fn
     where has_function_privilege(role, fn, 'execute')),
  'siguen siendo preguntas internas de la base');

select * from finish();
rollback;
