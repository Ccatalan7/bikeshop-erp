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
select ok(not has_function_privilege('anon', 'public.bike_fit_board_v1(uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_fit_board_internal(uuid,uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_fact_label_internal(text)', 'execute'), 'el cálculo sigue cerrado');
select * from finish();
rollback;
