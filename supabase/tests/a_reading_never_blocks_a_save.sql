-- La lectura de una ficha nunca frena un guardado (20261223540000) y anota el modelo que nadie había escrito
-- (20261223550000): lo leído se suma y manda la persona.
begin;
select plan(17);

insert into public.tenants (id, shop_name) values ('99c54000-0000-4000-8000-000000000001', 'Guardado y lectura');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('99c54000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'guarda@example.invalid', '', now(), '{"account_type":"erp_owner"}', '{}', now(), now());
delete from public.user_profiles where user_id = '99c54000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, is_active) values ('99c54000-0000-4000-8000-000000000091', '99c54000-0000-4000-8000-000000000001', 'admin', true);
insert into public.product_categories (id, tenant_id, name, full_path) values ('99c54000-0000-4000-8000-000000000010', '99c54000-0000-4000-8000-000000000001', 'Cálipers', 'Cálipers');
insert into public.category_tech_mappings (tenant_id, category_id, technical_family, template_id, status)
select '99c54000-0000-4000-8000-000000000001', '99c54000-0000-4000-8000-000000000010', technical_family, id, 'active' from public.spec_templates where key = 'brake_caliper' and tenant_id is null;
insert into public.company_settings (tenant_id, key, value) values ('99c54000-0000-4000-8000-000000000001', 'product_sheet_reader', 'on');
select set_config('request.jwt.claims', '{"sub":"99c54000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '99c54000-0000-4000-8000-000000000091', true);

create function pg_temp.p(n text) returns uuid language sql as $$ select ('99c54000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.opt(p_key text, p_label text) returns jsonb language sql as $$
  select jsonb_build_object(d.id, jsonb_build_object('value_ids', jsonb_build_array(v.id))) from public.spec_definitions d
    join public.spec_definition_values v on v.spec_definition_id = d.id and v.label = p_label and v.tenant_id is null where d.key = p_key and d.tenant_id is null $$;
create function pg_temp.save(n text, p_values jsonb, p_revision bigint, p_updated timestamptz, p_new boolean default false, p_price integer default 100) returns jsonb language sql as $$
  select public.save_product_with_specs_v1(jsonb_build_object('id', pg_temp.p(n), 'name', 'Cáliper ' || n, 'sku', 'GUARDA-' || n, 'price', p_price, 'cost', 50,
      'category_id', '99c54000-0000-4000-8000-000000000010'), p_new, t.id, t.contract_version, p_values, p_revision, null, 'guarda-' || n || '-' || p_price || '-' || md5(p_values::text), p_updated, null)
    from public.spec_templates t where t.key = 'brake_caliper' and t.tenant_id is null $$;
create function pg_temp.read(n text, p_facts jsonb) returns jsonb language plpgsql as $$
declare v_id uuid;
begin
  update public.product_sheet_reads set state = 'reading', attempts = 1 where product_id = pg_temp.p(n) and mode = 'fill' returning id into v_id;
  return public.product_sheet_read_finish_v1(v_id, 'claude-opus-5-6', jsonb_build_object('facts', p_facts, 'doubts', '[]'::jsonb), null);
end $$;
create function pg_temp.sheet(n text) returns jsonb language sql as $$ select public.get_product_spec_snapshot_v1(pg_temp.p(n))->'values' $$;

-- Una persona tiene abierto el producto; la lectura termina; la persona guarda.
select lives_ok($$ select pg_temp.save('20', '{}', null, null, true) $$, 'se crea el producto');
create temporary table opened as select spec_revision, updated_at from public.products where id = pg_temp.p('20');
select is(pg_temp.read('20', '[{"field":"brake_actuation","value":"Hidráulico","from":"foto","sure":true},{"field":"fluid_type","value":"Aceite Mineral","from":"modelo","sure":true}]')->>'written', '2', 'la lectura llena dos datos');
select lives_ok($$ select pg_temp.save('20', pg_temp.opt('brake_position', 'Delantero'), (select spec_revision from opened), (select updated_at from opened), false, 200) $$,
  'el guardado de quien lo tenía abierto entra igual');
select is(pg_temp.sheet('20'), '{"brake_actuation":"Hidráulico","fluid_type":"Aceite Mineral","brake_position":"Delantero"}'::jsonb, 'con lo suyo y lo leído');

-- Si lo leído choca con lo que escribió la persona, manda la persona.
select pg_temp.save('21', '{}', null, null, true);
create temporary table opened_b as select spec_revision, updated_at from public.products where id = pg_temp.p('21');
select pg_temp.read('21', '[{"field":"brake_actuation","value":"Hidráulico","from":"foto","sure":true},{"field":"fluid_type","value":"DOT 4","from":"modelo","sure":true}]');
select lives_ok($$ select pg_temp.save('21', pg_temp.opt('brake_actuation', 'Mecánico (cable)'), (select spec_revision from opened_b), (select updated_at from opened_b), false, 200) $$,
  'aunque lo leído diga otra cosa');
select is(pg_temp.sheet('21'), '{"brake_actuation":"Mecánico (cable)"}'::jsonb, 'queda lo que escribió la persona');

-- El cambio de otra persona se sigue avisando.
create temporary table opened_c as select spec_revision, updated_at from public.products where id = pg_temp.p('21');
select pg_temp.save('21', pg_temp.opt('brake_actuation', 'Hidráulico'), (select spec_revision from opened_c), (select updated_at from opened_c), false, 300);
select throws_ok($$ select pg_temp.save('21', pg_temp.opt('brake_position', 'Trasero'), (select spec_revision from opened_c), (select updated_at from opened_c), false, 400) $$, 'PT409', null, 'lo que cambió otra persona no se pisa');

-- También cuando la lectura vino después de ese cambio.
select pg_temp.read('21', '[{"field":"fluid_type","value":"DOT 4","from":"modelo","sure":true}]');
select throws_ok($$ select pg_temp.save('21', pg_temp.opt('brake_position', 'Trasero'), (select spec_revision from opened_c), (select updated_at from opened_c), false, 500) $$, 'PT409', null, 'ni aunque después haya habido una lectura');
select ok(not has_function_privilege('authenticated', 'public.product_sheet_only_read_since_internal(uuid,jsonb,jsonb)', 'EXECUTE'), 'esa revisión queda adentro');

-- El modelo: se anota donde no había, y quien estaba editando no lo borra.
create function pg_temp.save_model(n text, p_model text, p_revision bigint, p_updated timestamptz, p_price integer, p_new boolean default false) returns jsonb language sql as $$
  select public.save_product_with_specs_v1(jsonb_build_object('id', pg_temp.p(n), 'name', 'Cáliper ' || n, 'sku', 'GUARDA-' || n, 'price', p_price, 'cost', 50,
      'model', p_model, 'category_id', '99c54000-0000-4000-8000-000000000010'), p_new, t.id, t.contract_version, '{}', p_revision, null, 'modelo-' || n || '-' || p_price, p_updated, null)
    from public.spec_templates t where t.key = 'brake_caliper' and t.tenant_id is null $$;
create function pg_temp.read_model(n text, p_model text) returns jsonb language plpgsql as $$
declare v_id uuid;
begin
  update public.product_sheet_reads set state = 'reading', attempts = 1 where product_id = pg_temp.p(n) and mode = 'fill' returning id into v_id;
  return public.product_sheet_read_finish_v1(v_id, 'claude-opus-5-6', jsonb_build_object('facts', '[]'::jsonb, 'doubts', '[]'::jsonb, 'model', p_model), null);
end $$;
create function pg_temp.model(n text) returns text language sql as $$ select model from public.products where id = pg_temp.p(n) $$;

select pg_temp.save_model('22', '', null, null, 100, true);
create temporary table opened_d as select spec_revision, updated_at from public.products where id = pg_temp.p('22');
select is(pg_temp.read_model('22', 'BR-MT200')->>'written', '1', 'el modelo leído es un dato más');
select is(pg_temp.model('22') || ' ' || (public.product_sheet_read_status_v1(pg_temp.p('22'))->>'model'), 'BR-MT200 BR-MT200', 'queda en el producto y la ficha lo dice');
select pg_temp.save_model('22', '', (select spec_revision from opened_d), (select updated_at from opened_d), 200);
select is(pg_temp.model('22'), 'BR-MT200', 'guardar sin modelo no borra el que se leyó mientras tanto');
select is(pg_temp.read_model('22', 'BR-M446')->>'written', '0', 'una lectura no cambia un modelo que ya está');
select is(pg_temp.model('22'), 'BR-MT200', 'y sigue el mismo');

select pg_temp.save_model('23', '', null, null, 100, true);
create temporary table opened_e as select spec_revision, updated_at from public.products where id = pg_temp.p('23');
select pg_temp.read_model('23', 'BR-MT200');
select pg_temp.save_model('23', 'BR-M446', (select spec_revision from opened_e), (select updated_at from opened_e), 200);
select is(pg_temp.model('23'), 'BR-M446', 'si la persona escribió otro, manda el suyo');

-- Si la lectura lo pasó a otra ficha (20261223570000), quien lo tenía abierto la recarga y guarda igual.
select pg_temp.save('24', '{}', null, null, true);
create temporary table opened_f as select spec_revision, updated_at from public.products where id = pg_temp.p('24');
create function pg_temp.moves(n text, p_family text) returns jsonb language plpgsql as $$
declare v_id uuid;
begin
  update public.product_sheet_reads set state = 'reading', attempts = 1 where product_id = pg_temp.p(n) and mode = 'fill' returning id into v_id;
  return public.product_sheet_read_finish_v1(v_id, 'claude-opus-5-6', jsonb_build_object('family', p_family, 'facts', '[]'::jsonb, 'doubts', '[]'::jsonb), null);
end $$;
select is(pg_temp.moves('24', 'brake_lever')->>'moved', 'true', 'era una manilla: pasa a su ficha');
select lives_ok($$ select public.save_product_with_specs_v1(jsonb_build_object('id', pg_temp.p('24'), 'name', 'Manilla 24', 'sku', 'GUARDA-24', 'price', 300, 'cost', 50,
      'category_id', '99c54000-0000-4000-8000-000000000010'), false, t.id, t.contract_version, '{}', o.spec_revision, null, 'mueve-24', o.updated_at, null)
    from public.spec_templates t, opened_f o where t.key = 'brake_lever' and t.tenant_id is null $$, 'y guardar con la ficha nueva entra');

select * from finish();
rollback;
