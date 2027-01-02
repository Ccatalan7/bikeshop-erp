-- Qué le sirve a esta bici: lo que lee el equipo en su ficha y el asistente. Todo se deshace.
begin;
select no_plan();

create function pg_temp.i(n integer) returns uuid language sql immutable strict as $$ select ('9f270199-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.i(1), 'Taller Quillay', 'sirve1@example.invalid', 'America/Santiago'), (pg_temp.i(2), 'Taller Boldo', 'sirve2@example.invalid', 'America/Santiago');
set local session_replication_role = replica;
insert into auth.users (id, email) values (pg_temp.i(41), 'equipo@example.invalid'), (pg_temp.i(42), 'otro@example.invalid'), (pg_temp.i(43), 'cliente@example.invalid');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.i(41), pg_temp.i(1), 'mechanic', true), (pg_temp.i(42), pg_temp.i(2), 'admin', true);
set local session_replication_role = origin;
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.i(101), pg_temp.i(1), 'Cliente', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.i(301), pg_temp.i(1), pg_temp.i(101), 'Prueba', 'Veintinueve');
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.i(1), pg_temp.i(301), '{
  "values":{"frontWheelBsdMm":622,"rearWheelBsdMm":622,"valveType":"schrader","rearCogCount":7,"brakeType":"mechanical_disc","freehubType":"shimano_hg"},
  "sources":{"frontWheelBsdMm":"model","rearWheelBsdMm":"model","valveType":"mechanic","rearCogCount":"model","brakeType":"model","freehubType":"model"}}');

create function pg_temp.template(family text) returns uuid language sql as
$$ select id from public.spec_templates where technical_family = family and is_active and tenant_id is null order by key limit 1 $$;
insert into public.products (id, tenant_id, name, sku, price, spec_template_id, inventory_qty, is_active) values
  (pg_temp.i(601), pg_temp.i(1), 'Cámara 29 americana', 'SIR-1', 7000, pg_temp.template('tube'), 2, true),
  (pg_temp.i(602), pg_temp.i(1), 'Cámara de carretilla', 'SIR-2', 5000, pg_temp.template('tube'), 5, true),
  (pg_temp.i(603), pg_temp.i(1), 'Cámara 26 americana', 'SIR-3', 6000, pg_temp.template('tube'), 9, true),
  (pg_temp.i(604), pg_temp.i(1), 'Cadena de 8', 'SIR-4', 9000, pg_temp.template('chain'), 1, true),
  (pg_temp.i(605), pg_temp.i(1), 'Cadena de 11', 'SIR-5', 29000, pg_temp.template('chain'), 1, true),
  (pg_temp.i(606), pg_temp.i(1), 'Disco 160', 'SIR-6', 12000, pg_temp.template('rotor'), 1, true),
  (pg_temp.i(607), pg_temp.i(1), 'Patín de llanta', 'SIR-7', 3000, pg_temp.template('rim_brake'), 1, true);
create function pg_temp.sheet(product integer, field text, made jsonb) returns void language sql as $$
  insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_json, source)
  select pg_temp.i(1), 'product', pg_temp.i(product), d.id, made, 'supplier_text' from public.spec_definitions d where d.key = field and d.tenant_id is null limit 1
$$;
create function pg_temp.chosen(product integer, field text, options text[]) returns void language sql as $$
  with fact as (
    insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, source)
    select pg_temp.i(1), 'product', pg_temp.i(product), d.id, 'supplier_text' from public.spec_definitions d where d.key = field and d.tenant_id is null limit 1
    returning id, spec_definition_id)
  insert into public.spec_fact_values (fact_id, value_id, position)
  select fact.id, v.id, (o.n - 1)::integer from fact cross join unnest(options) with ordinality o(label, n)
    join public.spec_definition_values v on v.spec_definition_id = fact.spec_definition_id and v.label = o.label and v.tenant_id is null
$$;
select pg_temp.sheet(601, 'tube_fit_rows', '{"rows":[{"id":"a","values":{"bead_seat_diameter_mm":"622","width_min_mm":"44.4","width_max_mm":"61"},"sources":[]}],"schema_version":1}');
select pg_temp.sheet(603, 'tube_fit_rows', '{"rows":[{"id":"a","values":{"bead_seat_diameter_mm":"559","width_min_mm":"44.4","width_max_mm":"56"},"sources":[]}],"schema_version":1}');
select pg_temp.chosen(n, 'valve_standard', array['Auto (Schrader / americana)']) from unnest(array[601, 602, 603]) n;
select pg_temp.chosen(604, 'chain_speeds', array['6', '7', '8']);
select pg_temp.chosen(605, 'chain_speeds', array['11']);

-- Llevaba una cadena de 8: sirve de pista, pero no cambia los 7 que dice el modelo.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, arrival_date, completed_at, created_at)
values (pg_temp.i(701), pg_temp.i(1), 'SIR-701', pg_temp.i(101), pg_temp.i(301), 'ENTREGADO', current_date - 9, current_date - 8, current_date - 9);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, quantity, unit_price, total_price, item_type, created_at, location_key)
values (pg_temp.i(801), pg_temp.i(1), pg_temp.i(701), pg_temp.i(604), 'Cadena de 8', 1, 9000, 9000, 'product', current_date - 9, 'none');
set local session_replication_role = origin;

create function pg_temp.entra(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.i(n), 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', pg_temp.i(n)::text, true);
$$;
create function pg_temp.pieza(tablero jsonb, familia text) returns jsonb language sql immutable as $$
  select p from jsonb_array_elements(tablero -> 'parts') p where p ->> 'family' = familia limit 1
$$;
select pg_temp.entra(41);
set local role authenticated;
create temporary table tablero as select public.bike_fit_board_v1(pg_temp.i(301)) as t;
create temporary table camaras as select pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), 'tube'), 'tube') as t;
reset role;

select is((select pg_temp.pieza(t, 'tube') ->> 'takes' from tablero), 'Aro 29 o 700C (622) · Auto', 'lo que lleva, en palabras del taller');
select is((select (p ->> 'total', p ->> 'matches', p ->> 'in_stock', p ->> 'undecided')::text from tablero, pg_temp.pieza(t, 'tube') p), '(3,1,1,1)',
  'coincide la de 29; la de carretilla, que sólo comparte la válvula, queda sin decidir, y la de 26 no va');
select is((select pg_temp.pieza(t, 'tube') ->> 'system' from tablero), 'wheels', 'cada pieza dice a qué parte de la bici pertenece');
select is((select pg_temp.pieza(t, 'chain') ->> 'takes' from tablero), '7 piñones', 'el modelo dice 7 y la cadena que llevaba no lo cambia');
select is((select pg_temp.pieza(t, 'chain') ->> 'matches' from tablero), '1', 'la de 6, 7 y 8 sirve, la de 11 no');
select is((select pg_temp.pieza(t, 'rotor') ->> 'name' from tablero), 'Disco de freno', 'el nombre es el del taller');
select is((select pg_temp.pieza(t, 'rim_brake') from tablero), null, 'en una bici de disco no se ofrecen frenos de llanta');
select ok((select not exists (select from jsonb_array_elements(t -> 'parts') p where p ? 'products') from tablero), 'la lista entera no trae productos');
select is((select string_agg(x ->> 'name' || ' ' || (x ->> 'verdict'), ', ' order by n) from camaras, jsonb_array_elements(t -> 'products') with ordinality y(x, n)),
  'Cámara 29 americana matches, Cámara de carretilla unknown', 'una pieza trae sus productos: primero la que coincide, y la que no va no sale');
select is((select t #> '{products,0,marks}' from camaras),
  '[{"says":"yes","label":"Aro"},{"who":"bike","says":"missing","label":"Ancho del neumático"},{"says":"yes","label":"Válvula"}]'::jsonb,
  'y dice en qué coincide y qué falta mirar');

-- Una bici que no está en el ERP: por su modelo, su aro o lo que cuenta quien pregunta.
insert into public.bike_brands (id, tenant_id, name) values (pg_temp.i(901), pg_temp.i(1), 'Quillay'), (pg_temp.i(902), pg_temp.i(1), '-----'), (pg_temp.i(903), pg_temp.i(2), 'Boldo');
insert into public.bike_models (id, tenant_id, brand_id, name) values
  (pg_temp.i(911), pg_temp.i(1), pg_temp.i(901), 'Cerro 5'), (pg_temp.i(912), pg_temp.i(1), pg_temp.i(901), 'Cerro 7'), (pg_temp.i(913), pg_temp.i(1), pg_temp.i(901), 'Cerro'),
  (pg_temp.i(914), pg_temp.i(1), pg_temp.i(902), '-----'), (pg_temp.i(915), pg_temp.i(2), pg_temp.i(903), 'Cerro 5');
insert into public.bike_model_sheets (model_id, wheel_size, facts, varies, question, versions) values
  (pg_temp.i(911), '', '{"bikeType":{"v":"mountain_hardtail"},"rearCogCount":{"v":8},"brakeType":{"v":"mechanical_disc"}}', '{}', '¿Cuántos platos tiene?', '2021 y 2022'),
  (pg_temp.i(911), '29"', '{"frontWheelBsdMm":{"v":622},"rearWheelBsdMm":{"v":622}}', '{}', null, null),
  (pg_temp.i(911), '27.5"', '{"frontWheelBsdMm":{"v":584},"rearWheelBsdMm":{"v":584}}', '{}', null, null);
create function pg_temp.nombre(dicho text) returns text language sql as $$
  select string_agg(name || case when sure then ' ✓' else '' end, ', ' order by name) from public.bike_models_named_internal(pg_temp.i(1), dicho) where name like 'Quillay%' or name like '%-' $$;
select is(pg_temp.nombre(x.dicho), x.es, x.dicho) from (values
  ('Quillay Cerro 5', 'Quillay Cerro 5 ✓'), ('quillay cerro 5 2022 aro 29', 'Quillay Cerro 5 ✓'), ('quillay cerro', 'Quillay Cerro ✓'), ('cerro 5', 'Quillay Cerro 5 ✓'),
  ('quillay cerro 950', 'Quillay Cerro'), ('quillay', 'Quillay Cerro, Quillay Cerro 5, Quillay Cerro 7'), ('una bici cualquiera', null)) x(dicho, es);

select pg_temp.entra(41);
create function pg_temp.describe(dicho jsonb, familia text default null) returns jsonb language sql as $$ select public.bike_fit_board_v1(null, familia, dicho) $$;
select is(pg_temp.pieza(pg_temp.describe('{"model":"quillay cerro 5","wheel":"29"}'), 'tube') ->> 'takes', 'Aro 29 o 700C (622) · 50 a 60 mm', 'el modelo y su aro');
select is((pg_temp.describe('{"model":"quillay cerro 5","wheel":"29"}') -> 'bike') - 'model_id',
  '{"ask":"¿Cuántos platos tiene?","name":"Quillay Cerro 5","wheels":["27.5\"","29\""],"versions":"2021 y 2022"}'::jsonb, 'dice qué modelo entendió y qué preguntar para distinguir su versión');
select is(pg_temp.pieza(pg_temp.describe('{"model":"quillay cerro 5"}'), 'tube') ->> 'matches', '0', 'sin el aro el modelo deja dos medidas, y ninguna cámara se da por buena');
select is(pg_temp.pieza(pg_temp.describe('{"model":"quillay cerro 5","wheel":"29","facts":{"drivetrainConfig":"2x11"}}'), 'chain') ->> 'takes', '11 piñones', 'lo que dice la persona va antes que el modelo');
select is(pg_temp.pieza(pg_temp.describe('{"tire":"26x1.95","facts":{"valveType":"schrader"}}'), 'tube') ->> 'matches', '1', 'con la medida del neumático basta');
select is(pg_temp.pieza(pg_temp.describe('{"wheel":"29","facts":{"rotorSizeMm":160}}'), 'rotor') ->> 'takes', '160 mm', 'una medida sin lado vale para las dos ruedas');
select is(pg_temp.describe('{"model":"quillay cerro 950"}') #>> '{bike,could_be,0,name}', 'Quillay Cerro', 'si no está seguro del modelo, lo propone y no lo usa');
select throws_ok($$select public.bike_fit_board_v1(null, null, '{"wheel":"29","facts":{"rotorSizeMm":161,"inventado":1}}')$$, '22023', 'bike_fact_not_valid: inventado, rotorSizeMm', 'una medida que no existe se devuelve con su nombre');
select throws_ok('select public.bike_fit_board_v1()', '22023', 'bike_not_described', 'sin bici ni descripción no hay respuesta');
select is((select string_agg((x ->> 'name') || ' ' || (x ->> 'verdict'), ', ' order by n)
    from jsonb_array_elements(pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), null, null, array[pg_temp.i(603), pg_temp.i(601)]), 'tube') -> 'products') with ordinality y(x, n)),
  'Cámara 29 americana matches, Cámara 26 americana differs', 'por un repuesto puntual contesta también cuando no va');
select is(pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), null, null, array[pg_temp.i(607)]), 'rim_brake') ->> 'not_worn', 'true', 'y avisa si esa bici no lleva esa pieza');

-- El neumático se parece al que usa: con 29 van los de cerro, y uno de calle del mismo diámetro queda al final.
insert into public.products (id, tenant_id, name, sku, price, spec_template_id, inventory_qty, is_active) values
  (pg_temp.i(611), pg_temp.i(1), 'Neumático 29x2.25', 'SIR-11', 25000, pg_temp.template('tire'), 2, true), (pg_temp.i(612), pg_temp.i(1), 'Neumático 700x25', 'SIR-12', 12000, pg_temp.template('tire'), 1, true),
  (pg_temp.i(613), pg_temp.i(1), 'Neumático 622 sin ancho', 'SIR-13', 9000, pg_temp.template('tire'), 1, true);
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number, source)
select pg_temp.i(1), 'product', pg_temp.i(x.n), d.id, x.v, 'supplier_text' from (values (611, 'bead_seat_diameter_mm', 622), (611, 'tire_width_mm', 57), (612, 'bead_seat_diameter_mm', 622),
  (612, 'tire_width_mm', 25), (613, 'bead_seat_diameter_mm', 622)) x(n, k, v) join public.spec_definitions d on d.key = x.k and d.tenant_id is null;
select is((select string_agg((x ->> 'name') || ' ' || (x ->> 'verdict'), ', ' order by n) from jsonb_array_elements(pg_temp.pieza(public.bike_fit_board_v1(null, null, '{"wheel":"29"}',
    array[pg_temp.i(611), pg_temp.i(612), pg_temp.i(613)]), 'tire') -> 'products') with ordinality y(x, n)),
  'Neumático 622 sin ancho matches, Neumático 29x2.25 matches, Neumático 700x25 differs', 'un ancho lejano va al final; uno que no se sabe no se castiga');
select is(pg_temp.pieza(pg_temp.describe('{"wheel":"29"}', 'tire') , 'tire') #> '{missing}', null, 'y el ancho no se pide');
select is((select jsonb_agg(k - 'sure') from jsonb_array_elements(pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), 'tube'), 'tube') -> 'knows') k),
  '[{"from":"Modelo","says":"Aro 29 o 700C (622)","label":"Aro"},{"from":"Taller","says":"Auto","label":"Válvula"}]'::jsonb, 'cada dato dice de dónde salió');

-- Lo que distingue a cada repuesto, y adelante y atrás en una fila si es lo mismo.
insert into public.products (id, tenant_id, name, sku, price, spec_template_id, inventory_qty, is_active) values (pg_temp.i(614), pg_temp.i(1), 'Cámara 29 francesa', 'SIR-14', 7000, pg_temp.template('tube'), 1, true);
select pg_temp.sheet(614, 'tube_fit_rows', '{"rows":[{"id":"a","values":{"bead_seat_diameter_mm":"622","width_min_mm":"44.4","width_max_mm":"61"},"sources":[]}],"schema_version":1}');
select pg_temp.chosen(614, 'valve_standard', array['Francesa (Presta)']);
select is((select m ->> 'has' from jsonb_array_elements(pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), null, null, array[pg_temp.i(614)]), 'tube') #> '{products,0,marks}') m where m ->> 'label' = 'Válvula'),
  'Francesa', 'si no es lo mismo, dice qué trae el repuesto');
select is((select jsonb_agg(coalesce(p ->> 'side', 'las dos')) from jsonb_array_elements(public.bike_fit_board_v1(pg_temp.i(301)) -> 'parts') p where p ->> 'family' = 'rotor'), '["las dos"]'::jsonb,
  'el disco de adelante y el de atrás piden lo mismo: una fila');
update public.bike_profiles set technical_profile = jsonb_set(technical_profile, '{values,rearRotorSizeMm}', '160') where bike_id = pg_temp.i(301);
select is((select jsonb_agg(p ->> 'side' order by n) from jsonb_array_elements(public.bike_fit_board_v1(pg_temp.i(301)) -> 'parts') with ordinality y(p, n) where p ->> 'family' = 'rotor'), '["front", "rear"]'::jsonb,
  'si sólo se sabe la de atrás, son dos');

-- Lo que falta dice cómo se llama en la ficha: uno por lado, o los dos si van en la misma fila.
select is((select pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), 'rotor'), 'rotor') -> 'missing_facts'), '[{"keys":["frontRotorMount"],"label":"Anclaje del disco"},{"keys":["frontRotorSizeMm"],"label":"Medida del disco"}]'::jsonb,
  'sólo adelante falta la medida del disco');
update public.bike_profiles set technical_profile = technical_profile #- '{values,rearRotorSizeMm}' where bike_id = pg_temp.i(301);
select is((select pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), 'rotor'), 'rotor') #> '{missing_facts,1,keys}'), '["frontRotorSizeMm","rearRotorSizeMm"]'::jsonb, 'si falta en las dos, se anotan juntas');

-- La pregunta es la que separa a los que hay: entre tres motores iguales salvo el largo, el largo.
insert into public.products (id, tenant_id, name, sku, price, spec_template_id, inventory_qty, is_active)
select pg_temp.i(620 + n), pg_temp.i(1), 'Motor ' || n, 'SIR-2' || n, 9000, pg_temp.template('bottom_bracket'), 1, true from generate_series(1, 2) n;
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number, value_boolean, source)
select pg_temp.i(1), 'product', pg_temp.i(x.n), d.id, x.v, x.b, 'supplier_text' from (values (621, 'bb_shell_width_mm', 73, null), (622, 'bb_shell_width_mm', 73, null), (621, 'spindle_length_mm', 118, null), (622, 'spindle_length_mm', 122.5, null),
  (621, 'includes_spindle', null, true), (622, 'includes_spindle', null, true)) x(n, k, v, b) join public.spec_definitions d on d.key = x.k and d.tenant_id is null;
select pg_temp.chosen(n, 'spindle_interface', array['Cuadrado JIS']) from unnest(array[621, 622]) n;
select is(pg_temp.pieza(pg_temp.describe('{"facts":{"bbShellWidthMm":73,"spindleInterface":"square_jis"}}', 'bottom_bracket'), 'bottom_bracket') ->> 'ask',
  (select asks from public.fit_unions where key = 'motor-largo-eje'), 'pregunta el largo del eje, que es lo único en que se diferencian');
select is((select m ->> 'solve' from jsonb_array_elements(pg_temp.pieza(public.bike_fit_board_v1(pg_temp.i(301), null, null, array[pg_temp.i(614)]), 'tube') #> '{products,0,marks}') m where m ->> 'label' = 'Válvula'),
  'Lleva un reductor en el agujero de la llanta.', 'y dice el reductor que lleva una válvula fina');

-- Cada dato que compara una unión tiene nombre: si nace uno sin palabra, aquí se sabe cuál.
select is((select string_agg(distinct u.fact, ', ') from public.fit_unions u where u.is_active and public.fit_fact_label_internal(u.fact) is null), null,
  'todos los datos de las uniones se dicen en palabras');
select is(public.fit_fact_label_internal(x.fact), x.says, x.fact)
  from (values ('rearCogCount', 'Piñones atrás'), ('frontTireWidthMm', 'Ancho del neumático'), ('{side}HubSpacingMm', 'Ancho de la maza'), ('side', 'Lado')) x(fact, says);

-- Quién lo lee.
select pg_temp.entra(42);
select throws_ok(format('select public.bike_fit_board_v1(%L)', pg_temp.i(301)), 'P0002', 'bike_not_found', 'otro taller no ve la bici');
select pg_temp.entra(43);
select throws_ok(format('select public.bike_fit_board_v1(%L)', pg_temp.i(301)), '42501', 'bike_fit_forbidden', 'la cuenta de un cliente no entra');
select ok(not has_function_privilege('anon', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_fit_board_internal(uuid,uuid,text,jsonb,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_fact_label_internal(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_told_internal(uuid,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_part_says_internal(text,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_models_named_internal(uuid,text)', 'execute'), 'el cálculo sigue cerrado');
select * from finish();
rollback;
