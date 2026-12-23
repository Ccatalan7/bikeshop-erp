-- El pedido, el diagnóstico escrito, lo hecho y las notas del trabajo son los de su bici
-- (20261223200000, R-184). Todo inventado.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(17);

insert into public.tenants (id, shop_name) values ('e2990000-0000-4000-8000-000000000001', 'Taller de un solo pedido');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('e2990000-0000-4000-8000-000000000099', 'authenticated', 'authenticated', 'un-pedido@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role) values ('e2990000-0000-4000-8000-000000000099', 'e2990000-0000-4000-8000-000000000001', 'admin');
insert into public.customers (id, tenant_id, name) values ('e2990000-0000-4000-8000-000000000010', 'e2990000-0000-4000-8000-000000000001', 'Cliente');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('e2990000-0000-4000-8000-000000000031', 'e2990000-0000-4000-8000-000000000001', 'e2990000-0000-4000-8000-000000000010', 'Trek', 'Marlin 5'),
  ('e2990000-0000-4000-8000-000000000032', 'e2990000-0000-4000-8000-000000000001', 'e2990000-0000-4000-8000-000000000010', 'Giant', 'Talon 3');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, created_by, client_request, diagnosis, work_performed, notes)
select ('e2990000-0000-4000-8000-00000000005' || n)::uuid, 'e2990000-0000-4000-8000-000000000001', 'e2990000-0000-4000-8000-000000000010',
       'e2990000-0000-4000-8000-000000000031', 'PG-UNO-' || n, 'e2990000-0000-4000-8000-000000000099', 'Cambio de cámara', 'Pinchada', null, 'Llamar antes'
  from generate_series(1, 4) n;

create function pg_temp.bike(p_job integer, p_bike integer) returns public.mechanic_job_bikes language sql as $$
  select b from public.mechanic_job_bikes b
   where b.job_id = ('e2990000-0000-4000-8000-00000000005' || p_job)::uuid and b.bike_id = ('e2990000-0000-4000-8000-00000000003' || p_bike)::uuid $$;
create function pg_temp.put(p_job integer, p_bike integer, p_order integer, p_request text default null) returns void language sql as $$
  insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id, order_index, work_requested)
  values ('e2990000-0000-4000-8000-000000000001', ('e2990000-0000-4000-8000-00000000005' || p_job)::uuid, ('e2990000-0000-4000-8000-00000000003' || p_bike)::uuid, p_order, p_request) $$;

-- «Recibir»: el pedido queda en el trabajo y la bici llega sin él.
select pg_temp.put(1, 1, 0);
select is((pg_temp.bike(1, 1)).work_requested, 'Cambio de cámara', 'la primera bici toma el pedido del trabajo');
select is((pg_temp.bike(1, 1)).diagnosis, 'Pinchada', 'y su diagnóstico');
select is((pg_temp.bike(1, 1)).technician_notes, 'Llamar antes', 'y sus notas');
select pg_temp.put(2, 1, 0, 'Regular frenos');
select is((pg_temp.bike(2, 1)).work_requested, 'Regular frenos', 'la que trae el suyo lo conserva');
select pg_temp.put(1, 2, 1);
select is((pg_temp.bike(1, 2)).work_requested, null, 'la segunda no toma el de la primera');

-- La tabla de trabajos: cambia sólo el trabajo.
select pg_temp.put(3, 1, 0);
update public.mechanic_jobs set client_request = 'Cambio de cámara y cadena', notes = null where id = 'e2990000-0000-4000-8000-000000000053';
select is((pg_temp.bike(3, 1)).work_requested, 'Cambio de cámara', 'hasta terminar, la bici sigue como estaba');
set constraints all immediate;
select is((pg_temp.bike(3, 1)).work_requested, 'Cambio de cámara y cadena', 'al terminar, el cambio le llega');
select is((pg_temp.bike(3, 1)).technician_notes, null, 'también si se borró');
select is((pg_temp.bike(3, 1)).diagnosis, 'Pinchada', 'y lo que no cambió queda igual');
set constraints all deferred;

-- Con una sola bici no hay dos verdades: aunque dijera otra cosa.
update public.mechanic_jobs set client_request = 'Mantención completa' where id = 'e2990000-0000-4000-8000-000000000052';
set constraints all immediate;
select is((pg_temp.bike(2, 1)).work_requested, 'Mantención completa', 'una sola bici sigue al trabajo aunque dijera otra cosa');
set constraints all deferred;

-- Con dos, lo del trabajo es copia de la primera mientras lo sea.
update public.mechanic_job_bikes set work_requested = 'Centrar rueda' where job_id = 'e2990000-0000-4000-8000-000000000051' and bike_id = 'e2990000-0000-4000-8000-000000000032';
update public.mechanic_jobs set client_request = 'Cambio de dos cámaras' where id = 'e2990000-0000-4000-8000-000000000051';
set constraints all immediate;
select is((pg_temp.bike(1, 1)).work_requested, 'Cambio de dos cámaras', 'con dos bicis, la primera lo sigue');
select is((pg_temp.bike(1, 2)).work_requested, 'Centrar rueda', 'y la otra conserva el suyo');
update public.mechanic_job_bikes set work_requested = 'Cambio de neumático' where job_id = 'e2990000-0000-4000-8000-000000000051' and bike_id = 'e2990000-0000-4000-8000-000000000031';
update public.mechanic_jobs set client_request = 'Otra cosa' where id = 'e2990000-0000-4000-8000-000000000051';
select is((pg_temp.bike(1, 1)).work_requested, 'Cambio de neumático', 'si la primera ya dice lo suyo, no se le pisa');
set constraints all deferred;

-- El formulario guarda el trabajo y después la bici, y compara la bici con lo que vio.
select pg_temp.put(4, 1, 0);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"e2990000-0000-4000-8000-000000000099"}', true);
select set_config('request.jwt.claim.sub', 'e2990000-0000-4000-8000-000000000099', true);
select lives_ok(format($$select public.save_mechanic_job_lines_v1('un-pedido:1', 'e2990000-0000-4000-8000-000000000054', null, null, '[]'::jsonb,
  p_header => '{"client_request": {"expected": "Cambio de cámara", "value": "Cambio de las dos cámaras"}}'::jsonb,
  p_job_bikes => jsonb_build_array(jsonb_build_object('client_key', 'bici-31', 'id', %L, 'bike_id', 'e2990000-0000-4000-8000-000000000031',
    'work_requested', 'Cambio de las dos cámaras', 'expected', jsonb_build_object('work_requested', 'Cambio de cámara'))))$$, (pg_temp.bike(4, 1)).id),
  'guardar los dos a la vez no parece un cambio de otra persona');
set constraints all immediate;
select is((pg_temp.bike(4, 1)).work_requested, 'Cambio de las dos cámaras', 'y quedan iguales');
set constraints all deferred;

-- Una cotización rechazada no se cambia, y su trabajo se puede seguir corrigiendo.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select ok(pg_get_functiondef('public.job_texts_reach_the_bike_internal()'::regprocedure) ~ '''rejected'', ''expired''', 'la bici de una cotización rechazada o vencida no se toca');
select ok(not has_function_privilege('authenticated', 'public.job_texts_reach_the_bike_internal()', 'EXECUTE')
      and not has_function_privilege('anon', 'public.first_bike_takes_the_job_texts_internal()', 'EXECUTE'), 'nadie las llama desde afuera');

select * from finish();
rollback;
