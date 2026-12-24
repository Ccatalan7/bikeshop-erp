-- Un producto lee su ficha (20261223530000): se anota solo al crearlo, llena lo que es seguro, no pisa a
-- una persona, y con el interruptor apagado no pasa nada.
begin;
select plan(43);

insert into public.tenants (id, shop_name) values
  ('99c53000-0000-4000-8000-000000000001', 'Ficha leída'), ('99c53000-0000-4000-8000-000000000002', 'Otro taller');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('99c53000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'lee@example.invalid', '', now(), '{"account_type":"erp_owner"}', '{}', now(), now()),
  ('99c53000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'lee-otro@example.invalid', '', now(), '{"account_type":"erp_owner"}', '{}', now(), now());
delete from public.user_profiles where user_id in ('99c53000-0000-4000-8000-000000000091', '99c53000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values
  ('99c53000-0000-4000-8000-000000000091', '99c53000-0000-4000-8000-000000000001', 'admin', true),
  ('99c53000-0000-4000-8000-000000000092', '99c53000-0000-4000-8000-000000000002', 'admin', true);

create temporary table sheet as select id from public.spec_templates where key = 'brake_mount_adapter' and tenant_id is null;
grant select on sheet to authenticated;
create function pg_temp.def(p_key text) returns uuid language sql as $$ select id from public.spec_definitions where key = p_key and tenant_id is null $$;
create function pg_temp.p(n text) returns uuid language sql as $$ select ('99c53000-0000-4000-8000-0000000000' || n)::uuid $$;

-- El interruptor ---------------------------------------------------------------
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, spec_template_id)
values (pg_temp.p('20'), '99c53000-0000-4000-8000-000000000001', 'Adaptador con el interruptor apagado', 'LEE-20', 5000, 2000, true, (select id from sheet));
select is((select count(*)::integer from public.product_sheet_reads where product_id = pg_temp.p('20')), 0, 'apagado, crear un producto no pide nada');

insert into public.company_settings (tenant_id, key, value) values ('99c53000-0000-4000-8000-000000000001', 'product_sheet_reader', 'on');
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, spec_template_id, brand, description)
values (pg_temp.p('21'), '99c53000-0000-4000-8000-000000000001', 'Adaptador caliper IS F180/R160', 'LEE-21', 5000, 2000, true, (select id from sheet), 'Meroca', 'Aluminio. Trae pernos.');
select is((select state || ' ' || asked_by || ' ' || mode from public.product_sheet_reads where product_id = pg_temp.p('21')), 'queued new fill', 'prendido, el producto nuevo queda en la fila');
select ok((select next_at > clock_timestamp() from public.product_sheet_reads where product_id = pg_temp.p('21')), 'y espera a que el formulario termine de guardar');
select ok('product_sheets' = any(public.work_workers_internal()), 'la lee la pasada única de cada minuto');
select ok(exists (select from public.work_wakeups where worker = 'product_sheets' and source <> 'install'), 'y la despierta la fila que se anotó');
insert into public.products (id, tenant_id, name, sku, price, cost, is_active) values
  (pg_temp.p('22'), '99c53000-0000-4000-8000-000000000001', 'Cosa sin ficha', 'LEE-22', 5000, 2000, true);
select is((select count(*)::integer from public.product_sheet_reads where product_id = pg_temp.p('22')), 0, 'lo que no tiene ficha no se lee');

update public.product_sheet_reads set state = 'done' where product_id = pg_temp.p('21');
update public.products set price = 5990 where id = pg_temp.p('21');
select is((select state from public.product_sheet_reads where product_id = pg_temp.p('21')), 'done', 'cambiar el precio no la vuelve a leer');
update public.products set name = 'Adaptador caliper Meroca IS F180/R160' where id = pg_temp.p('21');
select is((select state || ' ' || asked_by from public.product_sheet_reads where product_id = pg_temp.p('21')), 'queued change', 'cambiar el nombre, sí');

-- Qué se manda ---------------------------------------------------------------------
create temporary table sent as select public.product_sheet_read_input_internal(pg_temp.p('21'), false) as j;
select ok((select j->'fields' @> '[{"field":"frame_mount"},{"field":"adapter_front_rotor_mm"}]' from sent), 'van los campos de su ficha');
select ok((select f->'options' ? 'IS (International Standard)' from sent, jsonb_array_elements(j->'fields') f where f->>'field' = 'frame_mount'), 'con las opciones como se leen');
select ok((select not (j::text ~* 'cost|LEE-21|5990') from sent), 'ni el costo, ni el código de la tienda, ni el precio');
select ok((select f->'only_when' is not null from sent, jsonb_array_elements(j->'fields') f where f->>'field' = 'rotor_from_mm'), 'y cuándo existe un campo');

-- El boleto ---------------------------------------------------------------------------
create function pg_temp.reading(n text, p_mode text default 'fill') returns uuid language sql as $$
  update public.product_sheet_reads set state = 'reading', attempts = 1, lease_until = clock_timestamp() + interval '4 minutes',
    token_hash = encode(extensions.digest('boleto-' || n, 'sha256'), 'hex')
   where product_id = pg_temp.p(n) and mode = p_mode returning id $$;
create temporary table ticket as select pg_temp.reading('21') as id;
select is(public.product_sheet_read_take_v1((select id from ticket), 'otro'), null, 'un boleto ajeno no abre nada');
select is(public.product_sheet_read_take_v1((select id from ticket), 'boleto-21')->'product'->>'brand', 'Meroca', 'el suyo entrega el producto');
select is(public.product_sheet_read_take_v1((select id from ticket), 'boleto-21'), null, 'y sirve una sola vez');

-- Lo que se guarda ----------------------------------------------------------------------
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, source, value_number, confirmed)
values ('99c53000-0000-4000-8000-000000000001', 'product', pg_temp.p('21'), pg_temp.def('adapter_rear_rotor_mm'), 'mechanic', 140, true);
select is(public.product_sheet_read_finish_v1((select id from ticket), 'claude-opus-5-6', '{"family":"brake_mount_adapter","brand":"Meroca","model":"","doubts":["El nombre dice 160 atrás y la ficha 140."],"facts":[
  {"field":"frame_mount","value":"IS (International Standard)","from":"nombre","sure":true},
  {"field":"caliper_mount","value":"Post Mount (PM)","from":"norma","sure":false},
  {"field":"adapter_front_rotor_mm","value":"180 mm","from":"nombre","sure":true},
  {"field":"adapter_rear_rotor_mm","value":"160","from":"nombre","sure":true},
  {"field":"rotor_from_mm","value":"160","from":"norma","sure":true},
  {"field":"bolts_included","value":"quizás","from":"foto","sure":true}]}', null),
  '{"written":2,"doubts":1}'::jsonb, 'guarda lo seguro');
create function pg_temp.said(n text, p_key text) returns text language sql as $$
  select coalesce(f.value_number::float8::text, f.value_text, f.value_boolean::text,
           (select string_agg(v.label, ';' order by fv.position) from public.spec_fact_values fv join public.spec_definition_values v on v.id = fv.value_id where fv.fact_id = f.id))
    from public.spec_facts f where f.subject_id = pg_temp.p(n) and f.spec_definition_id = pg_temp.def(p_key) $$;
select is(pg_temp.said('21', 'frame_mount'), 'International Standard', 'la opción queda con su valor de siempre');
select is(pg_temp.said('21', 'adapter_front_rotor_mm'), '180', 'un número con su unidad se entiende');
select is(pg_temp.said('21', 'caliper_mount'), null, 'lo que no es seguro no se escribe');
select is(pg_temp.said('21', 'adapter_rear_rotor_mm'), '140', 'lo que anotó una persona no se toca');
select is(pg_temp.said('21', 'rotor_from_mm'), null, 'un dato que no corresponde a un IS se rechaza');
select is((select jsonb_object_agg(f->>'field', f->>'verdict') from public.product_sheet_reads r, jsonb_array_elements(r.found->'facts') f where r.product_id = pg_temp.p('21')),
  '{"frame_mount":"recorded","caliper_mount":"unsure","adapter_front_rotor_mm":"recorded","adapter_rear_rotor_mm":"kept_existing","rotor_from_mm":"rejected","bolts_included":"unreadable"}'::jsonb,
  'y queda dicho qué pasó con cada uno');
select is((select f.source || ' ' || f.confirmed::text || ' ' || e.batch from public.spec_facts f join public.spec_fact_expert_fills e on e.fact_id = f.id
            where f.subject_id = pg_temp.p('21') and f.spec_definition_id = pg_temp.def('frame_mount')), 'inferred false lectura', 'se sabe que lo leyó el sistema');

-- Otra lectura corrige a la anterior, y sólo a ella.
select pg_temp.reading('21');
select is((public.product_sheet_read_finish_v1((select id from ticket), 'claude-opus-5-6', '{"facts":[{"field":"adapter_front_rotor_mm","value":"160","from":"foto","sure":true}],"doubts":[]}', null))->>'written', '1', 'una lectura nueva corrige a la anterior');
select is(pg_temp.said('21', 'adapter_front_rotor_mm'), '160', 'con lo que vio');

-- Una medición contesta sin escribir ----------------------------------------------------------
insert into public.product_sheet_reads (tenant_id, product_id, mode, asked_by, model) values ('99c53000-0000-4000-8000-000000000001', pg_temp.p('21'), 'try', 'batch', 'claude-haiku-5-5');
create temporary table trial as select pg_temp.reading('21', 'try') as id;
create temporary table asked as select public.product_sheet_read_take_v1((select id from trial), 'boleto-21') as j;
select is((select j->'written' from asked), '{}'::jsonb, 'una medición no ve lo anotado');
select is((select j->>'model' from asked), 'claude-haiku-5-5', 'y usa el modelo que se mide');
select public.product_sheet_read_finish_v1((select id from trial), 'claude-haiku-5-5', '{"facts":[{"field":"adapter_front_rotor_mm","value":"203","from":"foto","sure":true}],"doubts":[]}', null);
select is(pg_temp.said('21', 'adapter_front_rotor_mm'), '160', 'lo que contesta no llega a la ficha');

-- Cuando falla ------------------------------------------------------------------------------------
select pg_temp.reading('21');
select public.product_sheet_read_finish_v1((select id from ticket), 'claude-opus-5-6', null, 'sin_saldo');
select ok((select state = 'queued' and attempts = 0 and next_at > clock_timestamp() + interval '5 hours' from public.product_sheet_reads where id = (select id from ticket)), 'sin saldo espera, sin gastar intentos');
update public.product_sheet_reads set state = 'reading', attempts = 3 where id = (select id from ticket);
select public.product_sheet_read_finish_v1((select id from ticket), 'claude-opus-5-6', null, 'servicio');
select is((select state from public.product_sheet_reads where id = (select id from ticket)), 'failed', 'a la tercera falla se deja');

-- Las palabras -------------------------------------------------------------------------------------
select is(public.spec_value_from_words_internal(pg_temp.def('brake_actuation'), 'Mecánico (piola)'), '"Mecánico (cable)"'::jsonb, 'se responde con la palabra del taller');
select is(public.spec_value_from_words_internal(pg_temp.def('chain_speeds'), '6; 7; 8'), '["6", "7", "8"]'::jsonb, 'varias opciones van con punto y coma');
select is(public.spec_value_from_words_internal(pg_temp.def('chain_speeds'), '6; 77'), null, 'media respuesta no vale');
select is(public.spec_value_from_words_internal(pg_temp.def('tube_fit_rows'), '622: 25-32')->'rows'->0->'values'->>'width_max_mm', '32', 'una cámara dice su aro y sus anchos');

-- Lo que ve cada uno -----------------------------------------------------------------------------------
update public.product_sheet_reads set doubts = array['Mirar la foto.'], doubts_seen_at = null where id = (select id from ticket);
select set_config('request.jwt.claims', '{"sub":"99c53000-0000-4000-8000-000000000091","role":"authenticated"}', true);
set local role authenticated;
select is(public.product_sheet_v1(pg_temp.p('21'))->'reading'->'doubts', '["Mirar la foto."]'::jsonb, 'la ficha trae lo que no calzó');
select public.product_sheet_doubts_seen_v1(pg_temp.p('21'));
select is(public.product_sheet_v1(pg_temp.p('21'))->'reading'->'doubts', '[]'::jsonb, 'visto, no se repite');
select ok(public.product_sheet_v1(pg_temp.p('22'))->'reading' = 'null'::jsonb, 'sin ficha no hay lectura que ofrecer');
reset role;

-- Lo que hay que mirar en la mano (20261223580000).
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, spec_template_id, inventory_qty) values
  (pg_temp.p('30'), '99c53000-0000-4000-8000-000000000001', 'Adaptador que no calza con su foto', 'LEE-30', 5000, 2000, true, (select id from sheet), 2),
  (pg_temp.p('31'), '99c53000-0000-4000-8000-000000000001', 'Adaptador que no queda', 'LEE-31', 5000, 2000, true, (select id from sheet), 0);
update public.product_sheet_reads set state = 'done', doubts = array['La foto es de otro.'] where product_id in (pg_temp.p('30'), pg_temp.p('31'));
set local role authenticated;
select is((select jsonb_agg((x - 'id' - 'image')) from jsonb_array_elements(public.product_sheet_doubts_v1()) x),
  '[{"name":"Adaptador que no calza con su foto","sku":"LEE-30","stock":2,"place":"Otros","doubts":["La foto es de otro."]}]'::jsonb, 'la lista trae los que están en la bodega');
select public.product_sheet_doubts_seen_v1(pg_temp.p('30'));
select is(public.product_sheet_doubts_v1(), '[]'::jsonb, 'listo, sale de la lista');
select public.product_sheet_doubts_seen_v1(pg_temp.p('30'), false);
select is(jsonb_array_length(public.product_sheet_doubts_v1()), 1, 'y se puede deshacer');
reset role;
select set_config('request.jwt.claims', '{"sub":"99c53000-0000-4000-8000-000000000092","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$ select public.product_sheet_read_ask_v1('99c53000-0000-4000-8000-000000000021') $$, '42501', null, 'otro taller no la puede pedir');
select is(public.product_sheet_doubts_v1(), '[]'::jsonb, 'ni ve lo que hay que mirar en éste');
reset role;
select ok(not has_table_privilege('authenticated', 'public.product_sheet_reads', 'SELECT')
  and not has_function_privilege('authenticated', 'public.product_sheet_read_take_v1(uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.record_product_spec_value_internal(uuid,uuid,text,uuid,text,jsonb,text,text,text)', 'EXECUTE'),
  'la fila y las puertas de adentro son del servidor');

select * from finish();
rollback;
