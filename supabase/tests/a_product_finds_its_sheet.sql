-- Un producto pasa solo a la ficha de lo que es (20261223570000), y cada manilla pide lo de su lado.
begin;
select plan(14);

insert into public.tenants (id, shop_name) values ('99c57000-0000-4000-8000-000000000001', 'Cada uno su ficha');
insert into public.product_categories (id, tenant_id, name, full_path) values ('99c57000-0000-4000-8000-000000000010', '99c57000-0000-4000-8000-000000000001', 'Shifters', 'Shifters');
insert into public.category_tech_mappings (tenant_id, category_id, technical_family, template_id, status)
select '99c57000-0000-4000-8000-000000000001', '99c57000-0000-4000-8000-000000000010', technical_family, id, 'active' from public.spec_templates where key = 'shifter' and tenant_id is null;
insert into public.company_settings (tenant_id, key, value) values ('99c57000-0000-4000-8000-000000000001', 'product_sheet_reader', 'on');

create function pg_temp.p(n text) returns uuid language sql as $$ select ('99c57000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.product(n text, p_name text, p_sheet text default null) returns void language sql as $$
  insert into public.products (id, tenant_id, name, sku, price, cost, is_active, category_id, spec_template_id)
  values (pg_temp.p(n), '99c57000-0000-4000-8000-000000000001', p_name, 'FICHA-' || n, 100, 50, true, '99c57000-0000-4000-8000-000000000010',
    (select id from public.spec_templates where key = p_sheet and tenant_id is null)) $$;
create function pg_temp.sheet(n text) returns text language sql as $$
  select t.key from public.product_spec_bindings_internal_v1 b join public.spec_templates t on t.id = b.template_id where b.product_id = pg_temp.p(n) $$;
create function pg_temp.said(n text) returns jsonb language sql as $$
  select public.spec_active_product_values_internal_v1(pg_temp.p(n), b.template_id) from public.product_spec_bindings_internal_v1 b where b.product_id = pg_temp.p(n) $$;
create function pg_temp.read(n text, p_family text, p_facts jsonb default '[]') returns jsonb language plpgsql as $$
declare v_id uuid;
begin
  update public.product_sheet_reads set state = 'reading', attempts = 1 where product_id = pg_temp.p(n) and mode = 'fill' returning id into v_id;
  return public.product_sheet_read_finish_v1(v_id, 'claude-opus-5-6', jsonb_build_object('family', p_family, 'facts', p_facts, 'doubts', '["Trae también la manilla de freno"]'::jsonb), null);
end $$;

-- 1. Cada lado, lo suyo.
select pg_temp.product('20', 'Manilla de cambio izquierda 3v');
select is(pg_temp.read('20', 'shifter', '[{"field":"shifter_position","value":"Izquierdo (delantero)","from":"nombre","sure":true},
  {"field":"shifter_front_positions","value":"3","from":"nombre","sure":true},{"field":"shifter_indexed_positions","value":"3","from":"nombre","sure":true}]')->>'written', '2', 'una izquierda anota sus platos y no piñones');
select is(pg_temp.said('20')->>'shifter_front_positions', '3', 'los platos');
select is(pg_temp.said('20')->>'shifter_indexed_positions', null, 'piñones no lleva');

-- 2. Lo que también trae el freno pasa a su ficha.
select pg_temp.product('21', 'Manilla de cambio y freno ST-EF500');
select pg_temp.read('21', 'shifter', '[{"field":"shifter_position","value":"Derecho (trasero)","from":"nombre","sure":true},{"field":"shifter_control_style","value":"Gatillo (trigger)","from":"foto","sure":true}]');
select is(pg_temp.sheet('21'), 'shifter', 'parte en la ficha de su categoría');
select is(pg_temp.read('21', 'brake_shift_combined_control')->>'moved', 'true', 'la lectura dice que es otra cosa');
select is(pg_temp.sheet('21'), 'brake_shift_combined_control', 'y pasa a su ficha');
select is(pg_temp.said('21'), '{"shifter_position":"Derecho (trasero)"}'::jsonb, 'conserva lo que sirve en las dos');
select is((select string_agg(field_key, ',') from public.spec_facts_archive where product_id = pg_temp.p('21')), 'shifter_control_style', 'y lo otro queda archivado');
select is((select state || ' ' || asked_by from public.product_sheet_reads where product_id = pg_temp.p('21') and mode = 'fill'), 'queued change', 'se vuelve a leer con la ficha nueva');

-- 3. Una vez que tiene la suya, no salta de nuevo.
select is(pg_temp.read('21', 'shifter')->>'moved', null, 'otra lectura no la cambia');
select is(pg_temp.sheet('21'), 'brake_shift_combined_control', 'sigue en la suya');

-- 4. Si una persona eligió la ficha o escribió en ella, sólo se le avisa.
select pg_temp.product('22', 'Manilla elegida a mano', 'shifter');
select is(pg_temp.read('22', 'brake_shift_combined_control')->>'doubts', '1', 'con la ficha elegida, queda el aviso');
select is(pg_temp.sheet('22'), 'shifter', 'y la ficha elegida');
select pg_temp.product('23', 'Manilla con un dato de una persona');
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, source, value_number, confirmed)
select '99c57000-0000-4000-8000-000000000001', 'product', pg_temp.p('23'), d.id, 'mechanic', 22.2, true from public.spec_definitions d where d.key = 'handlebar_clamp_mm' and d.tenant_id is null;
select pg_temp.read('23', 'brake_shift_combined_control');
select is(pg_temp.sheet('23'), 'shifter', 'si alguien escribió en ella, tampoco');

select * from finish();
rollback;
