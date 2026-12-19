-- Verifica 20261219053000_the_search_keeps_its_sheet_plan.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (count(*) = 2 and bool_and(l.lanname = 'plpgsql' and p.provolatile = 's' and not p.prosecdef
            and p.proconfig is not null))::integer as guardan_su_plan
  from (values
    ('public.spec_product_field_definition_internal_v1(uuid,uuid,text)'),
    ('public.spec_product_field_is_active_internal_v1(uuid,uuid,text)')
  ) expected(fn)
  join pg_proc p on p.oid = expected.fn::regprocedure
  join pg_language l on l.oid = p.prolang;

select 1 / (bool_and(not has_function_privilege(r, f, 'execute')))::integer as siguen_siendo_de_la_base
  from unnest(array['anon', 'authenticated']) r
  cross join unnest(array[
    'public.spec_product_field_definition_internal_v1(uuid,uuid,text)',
    'public.spec_product_field_is_active_internal_v1(uuid,uuid,text)']) f;

-- Una ficha con definición responde la suya, y un campo que no existe, nada.
select 1 / (count(*) > 0 and bool_and(
         public.spec_product_field_definition_internal_v1(s.tenant_id, s.product_id, s.key) = s.definition_id
         and public.spec_product_field_is_active_internal_v1(s.tenant_id, s.product_id, s.key)
         and public.spec_product_field_definition_internal_v1(s.tenant_id, s.product_id, 'no_existe') is null))::integer
       as responden_la_ficha
  from (
    select b.tenant_id, b.product_id, d.key, (array_agg(distinct d.id))[1] as definition_id
      from (select tenant_id, product_id, template_id from public.product_spec_bindings_internal_v1
             where template_id is not null order by product_id limit 20) b
      join public.spec_template_fields f on f.template_id = b.template_id
      join public.spec_templates t on t.id = b.template_id
      join public.spec_definitions d on d.id = f.spec_definition_id
     where (d.tenant_id is null or d.tenant_id = b.tenant_id)
       and coalesce(t.form_contract->'roles'->>d.key, 'primary') <> 'legacy'
     group by b.tenant_id, b.product_id, d.key
    having count(distinct d.id) = 1
  ) s;
