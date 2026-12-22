-- 20261222231000. Lo que «Sigue» dejó pendiente no queda como instalado en la memoria.
begin;
select plan(8);
create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('9e0d0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone) values (pg_temp.id(1), 'Pendiente', 'pendiente@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(11), 'authenticated', 'authenticated', 'pendiente@example.invalid', '', now(), '{}', '{}', now(), now());
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = pg_temp.id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(101), pg_temp.id(1), 'Persona', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(301), pg_temp.id(1), pg_temp.id(101), 'Oxford', 'Merak');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, client_request, total_cost, created_by)
values (pg_temp.id(201), pg_temp.id(1), 'PG-PEND-1', pg_temp.id(101), pg_temp.id(301), 'work_order', 'PENDIENTE',
  (select id from public.job_statuses where tenant_id = pg_temp.id(1) and code = 'PENDIENTE'), 'NORMAL', 'Cadena y neumático', 0, pg_temp.id(11));
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id) values (pg_temp.id(401), pg_temp.id(1), pg_temp.id(201), pg_temp.id(301))
  on conflict do nothing;
select set_config('prueba.jb', (select id::text from public.mechanic_job_bikes where job_id = pg_temp.id(201) limit 1), true);
insert into public.products (id, tenant_id, name, sku, price) values
  (pg_temp.id(601), pg_temp.id(1), 'Cadena 9v', 'PEND-CAD', 9000), (pg_temp.id(602), pg_temp.id(1), 'Neumático 29', 'PEND-NEU', 19000);
insert into public.supply_needs (id, tenant_id, origin_kind, original_description, quantity, mechanic_job_id, product_id, identity_state, usage_state, supply_state, job_move_left_open)
values (pg_temp.id(701), pg_temp.id(1), 'mechanic_job', 'Neumático 29', 1, pg_temp.id(201), pg_temp.id(602), 'confirmed', 'pending', 'open', true);

create function pg_temp.sync() returns void language sql as $$
  select public.apply_job_bike_memory_v1(pg_temp.id(201), jsonb_build_object('job_number', 'PG-PEND-1', 'performed_at', now(), 'bikes', jsonb_build_array(
    jsonb_build_object('job_bike_id', current_setting('prueba.jb'), 'bike_id', pg_temp.id(301), 'observations', '[]'::jsonb, 'states', '[]'::jsonb,
      'items', (select jsonb_agg(jsonb_build_object('id', null, 'product_id', p.id, 'product_name', p.name, 'summary', p.name, 'payload', '{}'::jsonb, 'lifecycle_payload', '{}'::jsonb,
        'targets', jsonb_build_array(jsonb_build_object('system_key', x.system, 'component_slot_key', x.slot, 'location_key', x.place,
          'intervention_type', 'replacement', 'creates_lifecycle', true, 'title', 'Reemplazo: ' || p.name, 'state_note', p.name))))
        from public.products p join (values (pg_temp.id(601), 'drivetrain', 'chain', 'none'), (pg_temp.id(602), 'rear_wheel', 'tire', 'rear')) x (product, system, slot, place) on x.product = p.id)))), false);
$$;
create function pg_temp.puesto() returns text language sql as $$
  select coalesce(string_agg(l.component_label, ', ' order by l.component_label), '-') from public.bike_component_lifecycles l
   where l.bike_id = pg_temp.id(301) and l.status = 'installed'
$$;
set local role authenticated;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true),
       set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select ok(public.job_part_left_pending_v1(pg_temp.id(1), pg_temp.id(201), current_setting('prueba.jb')::uuid, pg_temp.id(602)), 'el neumático quedó pendiente');
select ok(not public.job_part_left_pending_v1(pg_temp.id(1), pg_temp.id(201), current_setting('prueba.jb')::uuid, pg_temp.id(601)), 'la cadena no');
select pg_temp.sync();
select is(pg_temp.puesto(), 'Cadena 9v', 'sólo lo que se puso queda en la bici');
select is((select count(*)::integer from public.bike_interventions where bike_id = pg_temp.id(301)), 1, 'y en su historia');

reset role;
update public.supply_needs set usage_state = 'installed', supply_state = 'covered', job_move_left_open = false where id = pg_temp.id(701);
set local role authenticated;
select pg_temp.sync();
select is(pg_temp.puesto(), 'Cadena 9v, Neumático 29', 'cuando se instala, aparece');
reset role;
select ok(strpos(pg_get_functiondef('public.apply_job_installed_bike_facts_internal(uuid,uuid,boolean)'::regprocedure), 'job_part_left_pending_v1') > 0,
  'la ficha técnica pregunta lo mismo');
select ok(not has_function_privilege('anon', 'public.job_part_left_pending_v1(uuid,uuid,uuid,uuid)', 'execute'), 'nadie sin cuenta');
select is((select prosecdef::text || (select prosecdef::text from pg_proc where oid = 'public.apply_job_bike_memory_v1(uuid,jsonb,boolean)'::regprocedure)
  from pg_proc where oid = 'public.job_part_left_pending_v1(uuid,uuid,uuid,uuid)'::regprocedure), 'falsefalse', 'con los permisos de quien pregunta');
select * from finish();
rollback;
