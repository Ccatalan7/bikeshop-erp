begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

-- La compatibilidad no frena ni avisa en el taller (dueño, 2026-11-30: «no
-- más chequeo de compatibilidad por ahora»). Con el interruptor apagado, el
-- cierre, la sincronización de lo instalado y la línea de un trabajo
-- terminado nunca se detienen por la ficha de la bici; con «on» vuelve el
-- freno de antes. Lo de «Configurar» está en save_mechanic_job_lines.sql.

select ok(
  not public.workshop_compatibility_checks_enabled(),
  'apagada mientras nadie la encienda');
select ok(
  not has_function_privilege('authenticated',
    'public.workshop_compatibility_checks_enabled()', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.workshop_compatibility_checks_enabled()', 'EXECUTE'),
  'el interruptor es interno');

-- ============================================================================
-- Fixture: una Marlin con la delantera de 32H sin confirmar y un Enrayado
-- trasero válido, uno mal tipeado y uno sin rueda; una Oxford con uno válido
-- ============================================================================

insert into public.tenants (id, shop_name) values
  ('e2c10000-0000-4000-8000-000000000001', 'Taller sin compatibilidad');

-- La siembra del taller nuevo deja su propia sesión: se limpia antes de las
-- filas que toman su autor de ella.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('e2c10000-0000-4000-8000-000000000099', 'authenticated', 'authenticated',
   'sin-compatibilidad@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb,
   now(), now());

insert into public.user_profiles (user_id, tenant_id, role) values
  ('e2c10000-0000-4000-8000-000000000099',
   'e2c10000-0000-4000-8000-000000000001', 'admin');

insert into public.customers (id, tenant_id, name) values
  ('e2c10000-0000-4000-8000-000000000010',
   'e2c10000-0000-4000-8000-000000000001', 'Cliente sin compatibilidad');

insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('e2c10000-0000-4000-8000-000000000031',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000010', 'Trek', 'Marlin 5'),
  ('e2c10000-0000-4000-8000-000000000032',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000010', 'Oxford', 'Uno');

insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (
  'e2c10000-0000-4000-8000-000000000001',
  'e2c10000-0000-4000-8000-000000000031',
  jsonb_build_object(
    'values', jsonb_build_object('frontSpokeHoles', 32),
    'sources', jsonb_build_object('frontSpokeHoles', 'intake'),
    'confirmed', jsonb_build_object('frontSpokeHoles', false)
  )
);

insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, created_by) values
  ('e2c10000-0000-4000-8000-000000000051',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000010',
   'e2c10000-0000-4000-8000-000000000031', 'PG-SC-1',
   'e2c10000-0000-4000-8000-000000000099'),
  ('e2c10000-0000-4000-8000-000000000052',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000010',
   'e2c10000-0000-4000-8000-000000000032', 'PG-SC-2',
   'e2c10000-0000-4000-8000-000000000099');

insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id) values
  ('e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000051',
   'e2c10000-0000-4000-8000-000000000031'),
  ('e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000052',
   'e2c10000-0000-4000-8000-000000000032')
on conflict (job_id, bike_id) do nothing;

insert into public.mechanic_job_items (
  id, tenant_id, job_id, job_bike_id, product_name, item_type, location_key,
  service_configuration_data
) values
  ('e2c10000-0000-4000-8000-000000000061',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000051',
   (select id from public.mechanic_job_bikes
     where job_id = 'e2c10000-0000-4000-8000-000000000051'),
   'Enrayado trasero', 'service', 'none',
   '{"which_wheel": "rear", "hole_count": "28"}'::jsonb),
  ('e2c10000-0000-4000-8000-000000000063',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000051',
   (select id from public.mechanic_job_bikes
     where job_id = 'e2c10000-0000-4000-8000-000000000051'),
   'Enrayado mal tipeado', 'service', 'front', '{"hole_count": "99"}'::jsonb),
  ('e2c10000-0000-4000-8000-000000000066',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000051',
   (select id from public.mechanic_job_bikes
     where job_id = 'e2c10000-0000-4000-8000-000000000051'),
   'Enrayado sin rueda', 'service', 'none', '{"hole_count": "28"}'::jsonb),
  ('e2c10000-0000-4000-8000-000000000065',
   'e2c10000-0000-4000-8000-000000000001',
   'e2c10000-0000-4000-8000-000000000052',
   (select id from public.mechanic_job_bikes
     where job_id = 'e2c10000-0000-4000-8000-000000000052'),
   'Enrayado Oxford', 'service', 'front', '{"hole_count": "36"}'::jsonb);

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'e2c10000-0000-4000-8000-000000000099', 'role', 'authenticated'
)::text, true);
select set_config('request.jwt.claim.sub',
  'e2c10000-0000-4000-8000-000000000099', true);

create temporary table status_ids as
select code, id
  from public.job_statuses
 where tenant_id = 'e2c10000-0000-4000-8000-000000000001';

create temporary table results (label text primary key, result jsonb);

create function pg_temp.status(p_job uuid) returns text language sql as $$
  select status from public.mechanic_jobs where id = p_job
$$;
create function pg_temp.holes(p_bike uuid, p_key text) returns jsonb
language sql as $$
  select technical_profile->'values'->p_key
    from public.bike_profiles where bike_id = p_bike
$$;

insert into results
select 'en-curso-1', public.transition_mechanic_job_status(
  'e2c10000-0000-4000-8000-000000000051',
  (select id from status_ids where code = 'EN_CURSO'),
  'sc-en-curso-1');
insert into results
select 'en-curso-2', public.transition_mechanic_job_status(
  'e2c10000-0000-4000-8000-000000000052',
  (select id from status_ids where code = 'EN_CURSO'),
  'sc-en-curso-2');

-- ============================================================================
-- Encendida, el freno de antes sigue ahí
-- ============================================================================

select set_config('app.workshop_compatibility_checks', 'on', true);
select ok(public.workshop_compatibility_checks_enabled(),
  'sólo «on» la enciende');
select throws_ok(
  $$select public.transition_mechanic_job_status(
    'e2c10000-0000-4000-8000-000000000051',
    (select id from status_ids where code = 'FINALIZADO'),
    'sc-cierre-encendida')$$,
  '23514', null,
  'encendida, 99H y la rueda que falta impiden cerrar');
select is(pg_temp.status('e2c10000-0000-4000-8000-000000000051'), 'EN_CURSO',
  'y el trabajo sigue abierto');
select set_config('app.workshop_compatibility_checks', 'off', true);

-- ============================================================================
-- Apagada: el cierre no espera a la ficha
-- ============================================================================

insert into results
select 'cierre', public.transition_mechanic_job_status(
  'e2c10000-0000-4000-8000-000000000051',
  (select id from status_ids where code = 'FINALIZADO'),
  'sc-cierre');

select is(pg_temp.status('e2c10000-0000-4000-8000-000000000051'), 'FINALIZADO',
  'la compatibilidad no frena el cierre');
select is(
  (select result->'installed_bike_facts'->'problems' from results
    where label = 'cierre'),
  '[]'::jsonb,
  'la app no recibe la compatibilidad como aviso');
select is(
  (select jsonb_agg(problem->>'reason' order by problem->>'reason')
     from results,
          jsonb_array_elements(result->'bike_facts_not_applied') problem
    where label = 'cierre'),
  '["no_wheel", "out_of_range"]'::jsonb,
  'lo que la ficha no tomó queda aparte en la respuesta');
select is(
  (select jsonb_array_length(result->'installed_bike_facts'->'applied')
     from results where label = 'cierre'),
  1,
  'y lo que sí tomó se dice como siempre');
select is(
  pg_temp.holes('e2c10000-0000-4000-8000-000000000031', 'rearSpokeHoles'),
  '28'::jsonb,
  'la ficha toma lo que calza limpio');
select is(
  pg_temp.holes('e2c10000-0000-4000-8000-000000000031', 'frontSpokeHoles'),
  '32'::jsonb,
  'y no escribe lo mal tipeado');
select is(
  (select response_snapshot->'bike_facts_not_applied'
     from public.mechanic_job_status_transition_events
    where operation_key = 'sc-cierre'),
  (select result->'bike_facts_not_applied' from results where label = 'cierre'),
  'el recibo del cierre lo guarda igual');
select is(
  (public.transition_mechanic_job_status(
     'e2c10000-0000-4000-8000-000000000051',
     (select id from status_ids where code = 'FINALIZADO'),
     'sc-cierre')->'bike_facts_not_applied'),
  (select result->'bike_facts_not_applied' from results where label = 'cierre'),
  'repetir la llave devuelve el mismo cierre');

-- ============================================================================
-- Apagada: reaplicar lo instalado tampoco avisa
-- ============================================================================

insert into results
select 'sync', public.sync_job_installed_bike_facts_v1(
  'e2c10000-0000-4000-8000-000000000051');
select is(
  (select jsonb_build_object(
     'finished', result->'finished',
     'problems', result->'problems',
     'not_applied', jsonb_array_length(result->'bike_facts_not_applied'))
     from results where label = 'sync'),
  jsonb_build_object('finished', true, 'problems', '[]'::jsonb,
    'not_applied', 2),
  'la sincronización de un trabajo terminado no devuelve avisos');

select set_config('app.workshop_compatibility_checks', 'on', true);
select is(
  jsonb_array_length(public.sync_job_installed_bike_facts_v1(
    'e2c10000-0000-4000-8000-000000000051')->'problems'),
  2,
  'encendida, los vuelve a devolver');

-- ============================================================================
-- La línea de un trabajo terminado se guarda aunque la ficha no la tome
-- ============================================================================

select throws_ok(
  $$update public.mechanic_job_items
       set service_configuration_data = '{"hole_count": "98"}'::jsonb
     where id = 'e2c10000-0000-4000-8000-000000000063'$$,
  '23514', null,
  'encendida, la línea mal tipeada de un trabajo terminado se rechaza');
select set_config('app.workshop_compatibility_checks', 'off', true);
select lives_ok(
  $$update public.mechanic_job_items
       set service_configuration_data = '{"hole_count": "98"}'::jsonb
     where id = 'e2c10000-0000-4000-8000-000000000063'$$,
  'apagada, la misma línea se guarda');
select is(
  (select service_configuration_data from public.mechanic_job_items
    where id = 'e2c10000-0000-4000-8000-000000000063'),
  '{"hole_count": "98"}'::jsonb,
  'con lo que se escribió');
select is(
  pg_temp.holes('e2c10000-0000-4000-8000-000000000031', 'frontSpokeHoles'),
  '32'::jsonb,
  'y la ficha sigue sin tomarlo');

-- ============================================================================
-- Un corte al escribir la ficha tampoco detiene el cierre
-- ============================================================================

create function public.test_sc_sheet_busy()
returns trigger language plpgsql as $$
begin
  raise exception 'ficha ocupada de prueba' using errcode = '55P03';
end;
$$;
create trigger zz_test_sc_sheet_busy
  before insert on public.bike_technical_fact_patches
  for each row execute function public.test_sc_sheet_busy();

select set_config('app.workshop_compatibility_checks', 'on', true);
select throws_ok(
  $$select public.transition_mechanic_job_status(
    'e2c10000-0000-4000-8000-000000000052',
    (select id from status_ids where code = 'FINALIZADO'),
    'sc-cierre-ocupada-encendida')$$,
  '55P03', null,
  'encendida, una ficha ocupada hace reintentar el cierre');
select set_config('app.workshop_compatibility_checks', 'off', true);

insert into results
select 'ocupada', public.transition_mechanic_job_status(
  'e2c10000-0000-4000-8000-000000000052',
  (select id from status_ids where code = 'FINALIZADO'),
  'sc-cierre-ocupada');
select is(pg_temp.status('e2c10000-0000-4000-8000-000000000052'), 'FINALIZADO',
  'apagada, el trabajo se cierra igual');
select is(
  (select jsonb_build_object(
     'reason', result->'bike_facts_not_applied'->0->>'reason',
     'code', result->'bike_facts_not_applied'->0->>'code')
     from results where label = 'ocupada'),
  jsonb_build_object('reason', 'rejected', 'code', '55P03'),
  'lo que no entró queda dicho en la respuesta');
select ok(
  exists (select 1 from public.bike_events
           where bike_id = 'e2c10000-0000-4000-8000-000000000032'
             and source = 'installed_fact_notice'
             and event_type = 'installed_fact_pending'),
  'y en la historia de la bici, que lo reintenta al guardar');
drop trigger zz_test_sc_sheet_busy on public.bike_technical_fact_patches;

insert into results
select 'ocupada-sync', public.sync_job_installed_bike_facts_v1(
  'e2c10000-0000-4000-8000-000000000052');
select is(
  pg_temp.holes('e2c10000-0000-4000-8000-000000000032', 'frontSpokeHoles'),
  '36'::jsonb,
  'guardar el trabajo después escribe lo que faltaba');

select * from finish();
rollback;
