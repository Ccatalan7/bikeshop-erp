-- 20261222210000. La ficha que se encuentra al ingresar una bici queda en el catálogo de
-- modelos. Un taller inventado; nada sale a la red.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('ca7a0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.page(p_name text, p_year text, p_exact boolean, p_facts jsonb, p_link text default 'https://marca.example/ficha')
returns jsonb language sql as $$
  select jsonb_build_object('name', p_name, 'exact', p_exact, 'source', p_link, 'facts',
    (select jsonb_object_agg(f.key, jsonb_build_object('value', f.value, 'evidence', 'en la ficha'))
       from jsonb_each_text(jsonb_build_object('brand', 'Montaraz', 'years', p_year) || p_facts) f))
$$;
create function pg_temp.model(p_name text, p_year integer) returns public.bike_catalog language sql as $$
  select c from public.bike_catalog c where c.brand = 'Montaraz' and c.model_name = p_name and c.model_year = p_year
$$;

select is((select string_agg(routine.proname || ':' || role_name, ', ' order by routine.proname, role_name)
             from pg_proc routine cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
            where routine.pronamespace = 'public'::regnamespace
              and routine.proname in ('bike_catalog_learn_internal', 'bike_photo_read_finish_v2')
              and has_function_privilege(role_name, routine.oid, 'execute')),
  'bike_photo_read_finish_v2:service_role', 'sólo el servidor enseña');
select ok(not has_table_privilege('authenticated', 'public.bike_catalog', 'insert')
      and not has_table_privilege('authenticated', 'public.bike_catalog', 'update'), 'nadie más escribe el catálogo');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal() issue where issue::text like '%bike_%'), 0,
          'el respaldo del taller sigue sabiendo qué hacer');

-- ---------------------------------------------------------------------------
-- Una ficha nueva
-- ---------------------------------------------------------------------------
select isnt(public.bike_catalog_learn_internal(pg_temp.page('Cumbre 5 Gen 3', '2026-2027', true,
  '{"type":"mountain_hardtail","material":"Aluminio","wheel":"29\"","speeds":"2x9","cassette":"Shimano CS-HG200-12 11-36T","brakes":"hydraulic_disc",
    "brake_levers":"Tektro HD-M275","rear_derailleur":"Shimano Altus","crankset":"Shimano MT210","tires":"Maxxis Ardent 29x2.25","seatpost_diameter_mm":"31","fork":"RST Gila"}')),
  null, 'se guarda');
select is(to_jsonb(pg_temp.model('Cumbre 5 Gen 3', 2026)) - array['id', 'created_at', 'updated_at', 'last_verified_at', 'full_specs_json'] - array(
    select key from jsonb_each(to_jsonb(pg_temp.model('Cumbre 5 Gen 3', 2026))) where value = 'null'::jsonb),
  '{"brand":"Montaraz","model_name":"Cumbre 5 Gen 3","model_year":2026,"bike_type":"mountain_hardtail","frame_material":"Aluminio","wheel_size":"29\"",
    "drivetrain_config":"2x9","drivetrain_speeds":18,"cassette_range":"11-36","cassette_max_teeth":36,"brake_type":"hydraulic_disc","brake_model":"Tektro HD-M275",
    "rear_derailleur_model":"Shimano Altus","crankset_model":"Shimano MT210","tire_size_front":"29x2.25","tire_size_rear":"29x2.25","seatpost_diameter_mm":31.0,
    "data_source":"web","data_confidence":0.80,"manufacturer_url":"https://marca.example/ficha"}'::jsonb, 'cada dato en su columna');
select is((pg_temp.model('Cumbre 5 Gen 3', 2026)).full_specs_json #>> '{facts,fork,value}', 'RST Gila', 'lo que no tiene columna también queda');
select is((pg_temp.model('Cumbre 5 Gen 3', 2026)).full_specs_json -> 'sources', '["https://marca.example/ficha"]', 'con su enlace');

select is((select count(public.bike_catalog_learn_internal(page))::integer from (values
    (pg_temp.page('Sin año', 'hace poco', true, '{}')), (pg_temp.page(' ', '2026', true, '{}')),
    (pg_temp.page('Sin marca', '2026', true, '{"brand":" "}')), (pg_temp.page('Sin enlace', '2026', true, '{}', ''))) v (page)),
  0, 'sin marca, nombre, año o enlace no se sabe de qué es la ficha');

-- ---------------------------------------------------------------------------
-- Otra lectura de la misma
-- ---------------------------------------------------------------------------
select is(public.bike_catalog_learn_internal(pg_temp.page('CUMBRE 5 gen 3', '2026', true,
    '{"brand":"montaraz","wheel":"29\"","speeds":"1x10","crankset":"Shimano MT210-2","groupset":"Shimano Altus","seatpost_diameter_mm":"31"}', 'https://tienda.example/cumbre')),
  (pg_temp.model('Cumbre 5 Gen 3', 2026)).id, 'con otras mayúsculas es la misma ficha');
select results_eq($$ select wheel_size, drivetrain_config, drivetrain_speeds, crankset_model, brake_type, seatpost_diameter_mm
                       from pg_temp.model('Cumbre 5 Gen 3', 2026) $$,
  $$ values ('29"', null::text, null::integer, 'Shimano MT210', 'hydraulic_disc', 31.0) $$,
  'una medida que se contradice no se sugiere; un nombre escrito distinto no borra el primero');
select is((pg_temp.model('Cumbre 5 Gen 3', 2026)).full_specs_json -> 'disputed',
  '{"drivetrain_config":["2x9","1x10"],"drivetrain_speeds":[18,10]}', 'y queda qué dijo cada una');
select is((pg_temp.model('Cumbre 5 Gen 3', 2026)).full_specs_json #>> '{facts,groupset,value}', 'Shimano Altus', 'lo que faltaba se suma');
select is(jsonb_array_length((pg_temp.model('Cumbre 5 Gen 3', 2026)).full_specs_json -> 'sources'), 2, 'con los dos enlaces');
select public.bike_catalog_learn_internal(pg_temp.page('Cumbre 5 Gen 3', '2026', true, '{"speeds":"2x9"}'));
select is((pg_temp.model('Cumbre 5 Gen 3', 2026)).drivetrain_config, null, 'una tercera no decide por su cuenta');

-- Lo que salió de un aviso de Bike Index se reemplaza, con su mismo número.
insert into public.bike_catalog (id, brand, model_name, model_year, brake_type, freehub_type, data_source, data_confidence)
values (pg_temp.id(1), 'Montaraz', 'Cumbre 4', 2024, 'rim', 'shimano_hg', 'bike_index', 0.6);
select is(public.bike_catalog_learn_internal(pg_temp.page('Cumbre 4', '2024', true, '{"brakes":"mechanical_disc"}')), pg_temp.id(1), 'la misma fila');
select results_eq($$ select brake_type, freehub_type, data_source, full_specs_json #>> '{before,brake_type}', full_specs_json ? 'disputed' from pg_temp.model('Cumbre 4', 2024) $$,
  $$ values ('mechanical_disc', 'shimano_hg', 'web', 'rim', false) $$, 'con lo de la página, y lo de antes anotado');

-- ---------------------------------------------------------------------------
-- Al terminar de leer las fotos
-- ---------------------------------------------------------------------------
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.id(10), 'Taller que aprende', 'aprende@example.invalid', 'America/Santiago', true);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(10), 'bike_camera_mode', 'test')
  on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.bike_photo_sets (id, tenant_id, created_by, files, portrait_status)
select pg_temp.id(n), pg_temp.id(10), pg_temp.id(99), '{full}', 'failed' from generate_series(41, 43) n;

select throws_ok($$ select public.bike_photo_read_finish_v2(pg_temp.id(10), pg_temp.id(41), 'lookup', '{full}', '{"clear":true}', null, null) $$,
  '42501', 'bike_photo_read_service_only', 'una persona no enseña');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.bike_photo_read_finish_v2(pg_temp.id(10), pg_temp.id(41), 'lookup', '{full}', '{"clear":true,"facts":{}}', null,
    pg_temp.page('Cumbre 5 Gen 3', '2026', true, '{}')),
  jsonb_build_object('clear', true, 'facts', '{}'::jsonb, 'modelSheet', jsonb_build_object('id', (pg_temp.model('Cumbre 5 Gen 3', 2026)).id,
    'brand', 'Montaraz', 'name', 'Cumbre 5 Gen 3', 'year', 2026, 'exact', true)), 'contesta la lectura con su ficha');
select results_eq($$ select reading_status, catalog_bike_id, reading #>> '{modelSheet,name}' from public.bike_photo_sets where id = pg_temp.id(41) $$,
  $$ select 'done', (pg_temp.model('Cumbre 5 Gen 3', 2026)).id, 'Cumbre 5 Gen 3' $$, 'y el juego queda enlazado');

select public.bike_photo_read_finish_v2(pg_temp.id(10), pg_temp.id(42), 'lookup', '{full}', '{"clear":true,"facts":{}}', null,
  pg_temp.page('Cumbre 6 Gen 1', '2019', false, '{"wheel":"27.5\""}'));
select is((pg_temp.model('Cumbre 6 Gen 1', 2019)).wheel_size, '27.5"', 'con dudas también se aprende la ficha');
select results_eq($$ select catalog_bike_id, reading #>> '{modelSheet,exact}' from public.bike_photo_sets where id = pg_temp.id(42) $$,
  $$ values (null::uuid, 'false') $$, 'pero la bici no se enlaza a ella');

-- Una ficha que no se puede guardar no bota lo leído.
alter table public.bike_catalog add constraint ca7a_nadie check (model_name <> 'Cumbre rota') not valid;
select is(public.bike_photo_read_finish_v2(pg_temp.id(10), pg_temp.id(43), 'lookup', '{full}', '{"clear":true,"n":1}', null,
    pg_temp.page('Cumbre rota', '2020', true, '{}')), '{"clear":true,"n":1}', 'lo leído se contesta igual');
select is((select reading_status || ' ' || (reading ->> 'n') from public.bike_photo_sets where id = pg_temp.id(43)), 'done 1', 'y queda guardado');
select is(public.bike_photo_read_finish_v2(pg_temp.id(10), pg_temp.id(43), 'see', '{full}', '{"clear":true,"n":2}', null, null), null,
  'una respuesta atrasada no se guarda');

select * from finish();
rollback;
