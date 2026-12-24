-- Fichas que se pueden llenar (20261223520000): un campo por dato, sin opción
-- «desconocido», y nada de lo que estaba escrito se pierde.
begin;
select plan(24);

-- Las fichas de verdad --------------------------------------------------------
select is((select count(*)::integer from public.spec_templates where is_active and tenant_id is null
            and form_contract->'rules_version' is distinct from '2'::jsonb), 0, 'todas se leen con las mismas reglas');
select is((select count(*)::integer from public.spec_templates t cross join lateral jsonb_each_text(t.form_contract->'roles') r
            where t.is_active and r.value not in ('primary', 'measurement')), 0, 'ninguna guarda campos retirados');
select is((select count(*)::integer from public.spec_templates t cross join lateral jsonb_each(t.form_contract->'allowed_options') o
            cross join lateral jsonb_array_elements_text(o.value) v where v ~* 'desconocid'), 0, 'ninguna ofrece «desconocido» como respuesta');
select is((select count(*)::integer from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id
            join public.spec_definitions d on d.id = tf.spec_definition_id
            where t.is_active and (nullif(btrim(tf.store_label), '') is null or not t.form_contract->'roles' ? d.key)), 0,
  'cada campo tiene nombre y lugar');
select ok((select max(n) <= 9 from (select count(*) as n from public.spec_template_fields where store_highlight is not null group by template_id) x),
  'ninguna pide más de nueve datos');
select is((select count(*)::integer from public.spec_template_fields tf join public.spec_templates t on t.id = tf.template_id
            join public.spec_definitions d on d.id = tf.spec_definition_id
            where t.is_active and tf.store_highlight is not null and not d.is_customer_visible), 0, 'lo que decide se ve en la tienda');
select ok(exists (select from public.spec_templates t where t.key = 'brake_mount_adapter' and t.tenant_id is null
            and t.form_contract->'required_when' ?& array['frame_mount', 'caliper_mount', 'adapter_front_rotor_mm', 'adapter_rear_rotor_mm']),
  'a un adaptador de freno se le pide si es IS y con qué disco queda');
select is((select v.display_label from public.spec_definition_values v join public.spec_definitions d on d.id = v.spec_definition_id
            where d.key = 'frame_mount' and v.label = 'International Standard'), 'IS (International Standard)', 'y se lee como viene grabado');
select is((select count(*)::integer from public.spec_templates t cross join lateral jsonb_each(t.form_contract->'required_when') r
            where r.value->>'kind' = 'when' and r.value is distinct from t.form_contract->'allowed_when'->r.key), 0,
  'un dato que no corresponde no se pide');

-- Una ficha se escribe en una línea --------------------------------------------
select throws_like($$ select public.spec_sheets_publish_internal_v1('[{"s":"no_existe","f":[]}]') $$, '%No existe la ficha%', 'una ficha que no existe se dice');
select throws_like($$ select public.spec_sheets_publish_internal_v1('[{"s":"chain","f":[{"k":"no_es_campo","l":"Nada"}]}]') $$, '%no existen%', 'un campo que no existe, también');

insert into public.tenants (id, shop_name) values ('99c52000-0000-4000-8000-000000000001', 'Fichas cortas');
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, spec_template_id)
select ('99c52000-0000-4000-8000-0000000000' || n)::uuid, '99c52000-0000-4000-8000-000000000001', name, 'CORTA-' || n, 5000, 2000, true,
  (select id from public.spec_templates where key = family and tenant_id is null)
from (values ('20', 'Freno mecánico', 'brake_caliper'), ('21', 'Piñón fijo 15T', 'fixed_cog')) p(n, name, family);

create function pg_temp.said(product text, field text, option text default null, amount numeric default null, words text default null)
returns uuid language plpgsql as $$
declare fact uuid; definition uuid;
begin
  select id into definition from public.spec_definitions where key = field and tenant_id is null;
  insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, source, value_number, value_text)
  values ('99c52000-0000-4000-8000-000000000001', 'product', ('99c52000-0000-4000-8000-0000000000' || product)::uuid, definition, 'research', amount, words)
  returning id into fact;
  if option is not null then
    insert into public.spec_fact_values (fact_id, value_id, position)
    select fact, v.id, 0 from public.spec_definition_values v where v.spec_definition_id = definition and v.label = option;
  end if;
  return fact;
end $$;

select lives_ok($$ select public.spec_sheets_publish_internal_v1('[{"s":"brake_caliper","f":[
  {"k":"brake_actuation","l":"Sistema","m":true,"p":true},
  {"k":"fluid_type","l":"Líquido","m":true,"p":true,"w":["brake_actuation","Hidráulico"]},
  {"k":"cable_pull_required","l":"Para manilla de","m":true,"p":true,"w":["brake_actuation","Mecánico (cable)","Híbrido (cable a hidráulico)"]},
  {"k":"piston_count_value","l":"Pistones"}]}]') $$, 'una ficha se escribe desde su línea');
create temporary table caliper as select id, form_contract as c from public.spec_templates where key = 'brake_caliper' and tenant_id is null;
select is((select c->'allowed_when'->'fluid_type' from caliper),
  '{"kind":"when","rows":[[{"field":"brake_actuation","value_type":"token","operator":"eq","value":"Hidráulico"}]]}'::jsonb, 'su condición queda escrita');
select is((select c->'allowed_when'->'cable_pull_required'->'rows'->0->0->'value' from caliper),
  '["Mecánico (cable)","Híbrido (cable a hidráulico)"]'::jsonb, 'también la que vale para varios');
select ok((select not c->'required_when' ? 'piston_count_value' and c->'roles'->>'piston_count_value' = 'measurement' from caliper),
  'lo que no decide se puede anotar y no se pide');
select is((select string_agg(d.key, ',' order by tf.sort_order) from public.spec_template_fields tf
            join public.spec_definitions d on d.id = tf.spec_definition_id where tf.template_id = (select id from caliper)),
  'brake_actuation,fluid_type,cable_pull_required,piston_count_value', 'y quedan sólo esos campos, en ese orden');

-- Lo que sale se guarda -----------------------------------------------------------
select pg_temp.said('20', 'brake_actuation', 'Mecánico (cable)');
create temporary table leaves as select pg_temp.said('20', 'fluid_type', 'DOT 4') as fact union all select pg_temp.said('20', 'piston_count_value', null, 2);
select ok(exists (select from jsonb_array_elements(public.spec_validate_draft_internal_v1((select id from caliper),
    public.spec_active_product_values_internal_v1('99c52000-0000-4000-8000-000000000020', (select id from caliper)))) i
    where i->>'field' = 'fluid_type' and (i->>'blocking')::boolean), 'un líquido no corresponde en un freno de piola');
select is(public.spec_archive_facts_internal_v1(array(select fact from leaves), 'prueba'), 2, 'los datos salen de la ficha');
select is((select count(*)::integer from public.spec_facts where subject_id = '99c52000-0000-4000-8000-000000000020'), 1, 'y lo demás sigue');
select is((select value from public.spec_facts_archive where product_id = '99c52000-0000-4000-8000-000000000020' and field_key = 'fluid_type'),
  '["DOT 4"]'::jsonb, 'la opción se guarda como se leía');
select is((select value from public.spec_facts_archive where product_id = '99c52000-0000-4000-8000-000000000020' and field_key = 'piston_count_value'),
  '2'::jsonb, 'y el número como número');
select ok(not has_table_privilege('authenticated', 'public.spec_facts_archive', 'SELECT')
  and not has_function_privilege('authenticated', 'public.spec_sheets_publish_internal_v1(jsonb)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.spec_archive_facts_internal_v1(uuid[],text)', 'EXECUTE'),
  'una persona con cuenta no reescribe las fichas ni lee el archivo');
select ok((select prosrc from pg_proc where oid = 'public.workshop_backup_policy_internal()'::regprocedure) like '%spec_facts_archive%',
  'el respaldo sabe que esa tabla existe');

-- El motor cuenta los piñones donde están --------------------------------------------
select pg_temp.said('21', 'single_cog_teeth', null, 15);
select ok((select prosrc from pg_proc where proname = 'fit_drive_internal') like '%sprocket_count%'
  and (select prosrc from pg_proc where proname = 'fit_drive_internal') not like '%drivetrain_speeds%', 'la cadena se compara con los piñones del cassette');

select * from finish();
rollback;
