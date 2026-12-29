begin;
select no_plan();

-- Quién trabaja una tarea (20261231083000): su responsable, quien la tiene en este turno y, si no es de nadie, cualquiera
-- del equipo. Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e830000-0000-4000-8000-000000000001', 'Taller Tareas', 'tareas@example.invalid', 'America/Santiago', true),
  ('5e830000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-tareas@example.invalid', 'America/Santiago', true);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select ('5e830000-0000-4000-8000-00000000008' || v.n)::uuid, ('5e830000-0000-4000-8000-00000000000' || v.shop)::uuid, v.name, 'Inventada', 'active', date '2025-01-01'
  from (values (1, 1, 'Ana'), (2, 1, 'Beto'), (3, 1, 'Dora'), (4, 1, 'Gil'), (5, 2, 'Fito')) v(n, shop, name);
-- Gil sólo tiene el portal del trabajador: su cuenta la arma el alta.
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('5e830000-0000-4000-8000-00000000009' || n)::uuid, 'authenticated', 'authenticated', 'tareas' || n || '@example.invalid', '', now(),
       case when n = 4 then jsonb_build_object('account_type', 'worker_portal', 'role', 'worker', 'tenant_id', '5e830000-0000-4000-8000-000000000001',
                                               'employee_id', '5e830000-0000-4000-8000-000000000084') else '{}' end, '{}', now(), now()
  from generate_series(1, 5) n;
delete from public.user_profiles where user_id::text like '5e830000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id)
select ('5e830000-0000-4000-8000-00000000009' || v.n)::uuid, ('5e830000-0000-4000-8000-00000000000' || v.shop)::uuid, v.role, '{}', true, ('5e830000-0000-4000-8000-00000000008' || v.n)::uuid
  from (values (1, 1, 'admin'), (2, 1, 'mechanic'), (3, 1, 'mechanic'), (5, 2, 'mechanic')) v(n, shop, role);

insert into public.employee_portal_accounts (tenant_id, employee_id, auth_user_id, username, login_email, is_active)
  values ('5e830000-0000-4000-8000-000000000001', '5e830000-0000-4000-8000-000000000084', '5e830000-0000-4000-8000-000000000094', 'gil', 'tareas4@example.invalid', true)
  on conflict do nothing;

create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', '5e830000-0000-4000-8000-00000000009' || p_n, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', '5e830000-0000-4000-8000-00000000009' || p_n, true) $$;
create function pg_temp.tarea(p_n integer) returns uuid language sql as $$ select ('5e830000-0000-4000-8000-00000000050' || p_n)::uuid $$;
create function pg_temp.manda(p_who integer, p_task integer, p_command text, p_payload jsonb default '{}') returns text language plpgsql as $$
begin
  perform pg_temp.soy(p_who);
  if p_who = 4 then
    return public.worker_task_command_v1(pg_temp.tarea(p_task), null, p_command, p_payload, gen_random_uuid()::text)#>>'{task,status}';
  end if;
  return public.smart_task_command_v1(pg_temp.tarea(p_task), null, p_command, p_payload, gen_random_uuid()::text)#>>'{task,status}';
exception when insufficient_privilege or foreign_key_violation then
  return 'no puede';
end $$;

select pg_temp.soy(1);
-- 1 es de Ana y de nadie más; 2 es de Beto; 3 no es de nadie; 4 es personal de Ana; 5 la creó el sistema.
insert into public.smart_tasks (id, tenant_id, title, status, priority, created_by, visibility, assigned_to, assigned_employee_id)
select pg_temp.tarea(v.n), '5e830000-0000-4000-8000-000000000001', v.title, 'pending', 'normal', v.author::uuid, v.seen, v.who::uuid, v.worker::uuid
  from (values (1, 'Ordenar el estante', '5e830000-0000-4000-8000-000000000091', 'team', '5e830000-0000-4000-8000-000000000091', '5e830000-0000-4000-8000-000000000081'),
               (2, 'Barrer la entrada', '5e830000-0000-4000-8000-000000000091', 'team', '5e830000-0000-4000-8000-000000000092', '5e830000-0000-4000-8000-000000000082'),
               (3, 'Botar los cartones', '5e830000-0000-4000-8000-000000000091', 'team', null, null),
               (4, 'Comprar un regalo', '5e830000-0000-4000-8000-000000000091', 'private', null, null),
               (5, 'Revisar el aire', null, 'team', null, null)) v(n, title, author, seen, who, worker);

select is(pg_temp.manda(2, 1, 'complete'), 'no puede', 'la de Ana no la termina Beto');
-- Se la deja por su turno.
insert into public.agent_today_handoffs (id, tenant_id, to_employee_id, for_day, given_by, source)
  values ('5e830000-0000-4000-8000-000000000901', '5e830000-0000-4000-8000-000000000001', '5e830000-0000-4000-8000-000000000082', (now() at time zone 'America/Santiago')::date,
          '5e830000-0000-4000-8000-000000000091', 'sheet');
insert into public.agent_today_assignments (id, tenant_id, handoff_id, employee_id, for_day, subject, work, item_key, kind, title)
  values ('5e830000-0000-4000-8000-000000000951', '5e830000-0000-4000-8000-000000000001', '5e830000-0000-4000-8000-000000000901', '5e830000-0000-4000-8000-000000000082',
          (now() at time zone 'America/Santiago')::date, 'task:' || pg_temp.tarea(1), 'task', 'task:' || pg_temp.tarea(1), 'task', 'Ordenar el estante');
select is(pg_temp.manda(3, 1, 'start'), 'no puede', 'Dora no: no se la dejaron');
select is(pg_temp.manda(2, 1, 'return', '{"reason": "No alcanzo"}'), 'no puede', 'Beto no la devuelve: su responsable de siempre es Ana');
select is(pg_temp.manda(2, 1, 'acknowledge'), 'no puede', 'ni la acepta por ella');
select is(pg_temp.manda(2, 1, 'start'), 'in_progress', 'pero la inicia');
select is(pg_temp.manda(2, 1, 'set_handoff_note', '{"note": "Falta la repisa de arriba"}'), 'in_progress', 'deja dicho dónde quedó');
select is(pg_temp.manda(2, 1, 'complete'), 'completed', 'y la termina');
select is(pg_temp.manda(3, 1, 'reopen'), 'no puede', 'otra persona no la reabre');
select is(pg_temp.manda(2, 1, 'reopen'), 'pending', 'quien la terminó, sí');
select is((select t.assigned_to from public.smart_tasks t where t.id = pg_temp.tarea(1)), '5e830000-0000-4000-8000-000000000091'::uuid, 'y sigue siendo de Ana');
update public.agent_today_assignments set ended_at = now(), outcome = 'unfinished' where id = '5e830000-0000-4000-8000-000000000951';
select is(pg_temp.manda(2, 1, 'complete'), 'no puede', 'terminado el turno, vuelve a ser sólo de Ana');

-- La que no es de nadie es de todos los que usan el ERP.
select is(pg_temp.manda(3, 3, 'complete'), 'completed', 'cualquiera termina la que no es de nadie');
select is(pg_temp.manda(3, 3, 'reopen'), 'pending', 'y se arrepiente');
select is(pg_temp.manda(2, 3, 'cancel'), 'no puede', 'cancelarla es de quien la creó o administra');
select is(pg_temp.manda(4, 3, 'complete'), 'no puede', 'desde el portal, sólo las suyas');
select is(pg_temp.manda(4, 5, 'complete'), 'no puede', 'tampoco la que creó el sistema');
select is(pg_temp.manda(5, 3, 'complete'), 'no puede', 'ni alguien de otro taller');
select is(pg_temp.manda(2, 4, 'complete'), 'no puede', 'una personal es de su dueña');
select is(pg_temp.manda(1, 4, 'complete'), 'completed', 'que sí la termina');
select is(pg_temp.manda(2, 5, 'update_details', '{"title": "Revisar el compresor"}'), 'pending', 'la que creó el sistema la edita cualquiera del equipo');

-- Lo de siempre.
select is(pg_temp.manda(2, 2, 'acknowledge'), 'pending', 'Beto acepta la suya');
select is(pg_temp.manda(3, 2, 'complete'), 'no puede', 'Dora no termina la de Beto');
select is(pg_temp.manda(1, 2, 'complete'), 'completed', 'Ana, que administra, sí');
select is((select string_agg(r, ', ') from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, 'public.smart_task_reach_internal(uuid, uuid, public.smart_tasks)', 'execute')), null, 'la regla es de la base');

select * from finish();
rollback;
