begin;
select no_plan();

-- Un solo aviso por traspaso (20261231082000): a quién, cuándo, con qué palabras y quién lo despierta. Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['today_handoff_plan_internal(timestamptz)', 'today_handoff_next_due_internal(timestamptz)', 'today_handoff_words_internal(uuid, uuid[])',
       'today_handoff_run_internal(timestamptz)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), null, 'todo es de la base');
select ok('today_handoff' = any (public.work_workers_internal()), 'corre en la pasada única de cada minuto');

-- Ana atiende, Beto arregla, Carla manda y nunca marca, Eva entra mañana y Fito es del vecino.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e820000-0000-4000-8000-000000000001', 'Taller Aviso', 'aviso@example.invalid', 'America/Santiago', true),
  ('5e820000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-aviso@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('5e820000-0000-4000-8000-00000000009' || n)::uuid, 'authenticated', 'authenticated', 'aviso' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from generate_series(1, 5) n;
delete from public.user_profiles where user_id::text like '5e820000-0000-4000-8000-00000000009%';
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select ('5e820000-0000-4000-8000-00000000008' || v.n)::uuid, ('5e820000-0000-4000-8000-00000000000' || v.shop)::uuid, v.name, 'Inventada', 'active', v.hired
  from (values (1, 1, 'Ana', date '2025-01-01'), (2, 1, 'Beto', date '2025-01-01'), (3, 1, 'Carla', null), (4, 1, 'Eva', date '2026-12-30'), (5, 2, 'Fito', date '2025-01-01')) v(n, shop, name, hired);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id)
select ('5e820000-0000-4000-8000-00000000009' || v.n)::uuid, ('5e820000-0000-4000-8000-00000000000' || v.shop)::uuid, v.role, '{}', true, ('5e820000-0000-4000-8000-00000000008' || v.n)::uuid
  from (values (1, 1, 'admin'), (2, 1, 'mechanic'), (3, 1, 'admin'), (4, 1, 'mechanic'), (5, 2, 'admin')) v(n, shop, role);
insert into public.website_settings (tenant_id, key, value)
select t.id, 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from public.tenants t cross join generate_series(1, 6) d where t.id::text like '5e820000-%' group by t.id on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id::text like '5e820000-%';
create function pg_temp.empleado(p_n integer) returns uuid language sql as $$ select ('5e820000-0000-4000-8000-00000000008' || p_n)::uuid $$;
create function pg_temp.cuenta(p_n integer) returns uuid language sql as $$ select ('5e820000-0000-4000-8000-00000000009' || p_n)::uuid $$;

set local session_replication_role = replica;
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('5e820000-0000-4000-8000-000000000001', pg_temp.empleado(1), '2026-12-28 13:40+00', '2026-12-28 22:00+00', 'completed'),
  ('5e820000-0000-4000-8000-000000000001', pg_temp.empleado(2), '2026-12-28 13:40+00', '2026-12-28 22:00+00', 'completed'),
  ('5e820000-0000-4000-8000-000000000001', pg_temp.empleado(2), '2026-12-29 13:40+00', null, 'ongoing');
set local session_replication_role = origin;

-- Ana le deja `p_things` cosas a alguien, a una hora de Chile.
create function pg_temp.deja(p_n integer, p_to integer, p_at timestamptz, p_things text[], p_from integer default 1, p_day date default '2026-12-29', p_note text default null, p_shop integer default 1)
returns void language sql as $$
  insert into public.agent_today_handoffs (id, tenant_id, to_employee_id, for_day, given_by, from_employee_id, source, created_at)
  values (('5e820000-0000-4000-8000-0000000009' || lpad(p_n::text, 2, '0'))::uuid, ('5e820000-0000-4000-8000-00000000000' || p_shop)::uuid, pg_temp.empleado(p_to), p_day,
          pg_temp.cuenta(coalesce(p_from, 1)), pg_temp.empleado(p_from), 'strip', p_at);
  insert into public.agent_today_assignments (tenant_id, handoff_id, employee_id, for_day, subject, work, item_key, kind, title, note, created_at)
  select ('5e820000-0000-4000-8000-00000000000' || p_shop)::uuid, ('5e820000-0000-4000-8000-0000000009' || lpad(p_n::text, 2, '0'))::uuid, pg_temp.empleado(p_to), p_day,
         'job:' || p_n || t.title, 'fix', 'job:' || p_n || t.title, 'job_workshop', t.title, case when t.n = cardinality(p_things) then p_note end, p_at
    from unnest(p_things) with ordinality t(title, n) $$;
create function pg_temp.toca(p_now timestamptz) returns text language sql as $$
  select string_agg(worker.first_name || ' ' || plan.for_day || ' ' || coalesce(to_char(plan.due_at at time zone 'America/Santiago', 'DD HH24:MI'), 'al entrar'), ', ' order by worker.first_name, plan.for_day)
    from public.today_handoff_plan_internal(p_now) plan join public.employees worker on worker.id = plan.employee_id
   where plan.tenant_id::text like '5e820000-%' $$;
create function pg_temp.avisos(p_n integer) returns text language sql as $$
  select string_agg(n.title || ' | ' || n.body, ' || ' order by n.created_at, n.title) from public.erp_notifications n
   where n.type = 'today_handoff' and n.recipient_user_id = pg_temp.cuenta(p_n) $$;

-- Apagado no avisa.
delete from public.work_wakeups;
select pg_temp.deja(1, 2, '2026-12-29 17:00+00', array['Trek azul', 'Giant negra', 'Oxford roja', 'Estante']);
select is((select count(*)::integer from public.work_wakeups where worker = 'today_handoff' and source = 'write'), 1, 'un traspaso despierta la pasada una vez, tenga las cosas que tenga');
select is(pg_temp.toca('2026-12-29 17:05+00'), null, 'apagado no hay aviso');
insert into public.company_settings (tenant_id, key, value) values
  ('5e820000-0000-4000-8000-000000000001', 'today_handoff_mode', 'on'), ('5e820000-0000-4000-8000-000000000002', 'today_handoff_mode', 'on');
select is((select count(*)::integer from public.work_wakeups where worker = 'today_handoff'), 3, 'prenderlo también la despierta');

-- Quien está: dos minutos después de lo último, y todo junto.
select is(pg_temp.toca('2026-12-29 17:00:30+00'), 'Beto 2026-12-29 29 14:02', 'Beto está: a los dos minutos');
select is(public.today_handoff_run_internal('2026-12-29 17:01+00'), '{"told": 0}'::jsonb, 'antes no');
select pg_temp.deja(2, 2, '2026-12-29 17:01:30+00', array['Bianchi'], 1, '2026-12-29', 'Falta la cadena');
select is(pg_temp.toca('2026-12-29 17:01:40+00'), 'Beto 2026-12-29 29 14:03', 'le pasaron otra: se espera a que termine');
select is(public.today_handoff_run_internal('2026-12-29 17:03:40+00'), '{"told": 1}'::jsonb, 'un aviso por los dos traspasos');
select is(pg_temp.avisos(2), 'De Ana · 5 para hoy | Bianchi, Estante, Giant negra y 2 más', 'dice de quién, cuántas y las primeras: antes la que trae nota');
select is((select n.route || ' ' || (n.data->>'things') || ' ' || n.severity from public.erp_notifications n where n.type = 'today_handoff' and n.recipient_user_id = pg_temp.cuenta(2)),
  '/dashboard?abrir=hoy 5 info', 'y abre «Hoy»');
select is((select count(*)::integer from public.agent_today_handoffs h where h.told_at = '2026-12-29 17:03:40+00'), 2, 'los dos quedan avisados');
select is(public.today_handoff_run_internal('2026-12-29 17:04+00'), '{"told": 0}'::jsonb, 'otra pasada no repite');
select is(pg_temp.toca('2026-12-29 17:04+00'), null, 'y no queda nada por avisar');

-- De a una, sin parar: no espera más de diez minutos desde la primera.
select pg_temp.deja(3 + n, 2, timestamptz '2026-12-29 18:00+00' + n * interval '100 seconds', array['Cosa ' || n]) from generate_series(0, 6) n;
select is(pg_temp.toca('2026-12-29 18:09+00'), 'Beto 2026-12-29 29 15:10', 'repartiendo de a una llega a los diez');
update public.agent_today_handoffs set undone_at = '2026-12-29 18:09+00' where id between '5e820000-0000-4000-8000-000000000904' and '5e820000-0000-4000-8000-000000000909';
update public.agent_today_assignments set ended_at = '2026-12-29 18:09+00', outcome = 'undone' where handoff_id between '5e820000-0000-4000-8000-000000000904' and '5e820000-0000-4000-8000-000000000909';
select is(pg_temp.toca('2026-12-29 18:09+00'), 'Beto 2026-12-29 29 15:02', 'lo deshecho no cuenta');
update public.agent_today_assignments set ended_at = '2026-12-29 18:09+00', outcome = 'advanced' where handoff_id = '5e820000-0000-4000-8000-000000000903';
select is(pg_temp.toca('2026-12-29 18:10+00'), null, 'lo que ya se hizo no se avisa');

-- Lo que uno toma para sí, tampoco. En el computador del taller manda quién lo dejó, no la cuenta.
select pg_temp.deja(20, 2, '2026-12-29 18:20+00', array['Mía'], 2);
select is(pg_temp.toca('2026-12-29 18:25+00'), null, 'Beto tomó algo para sí');

-- Quien viene mañana: al marcar la entrada.
select pg_temp.deja(21, 1, '2026-12-29 21:50+00', array['Trek azul'], 2, '2026-12-30', 'Lista, falta probarla');
select pg_temp.deja(22, 1, '2026-12-29 21:58+00', array['Cotizar un cassette'], 3, '2026-12-30');
select pg_temp.deja(23, 4, '2026-12-29 21:58+00', array['Ordenar'], 2, '2026-12-30');
select is(pg_temp.toca('2026-12-29 22:10+00'), 'Ana 2026-12-30 al entrar, Eva 2026-12-30 al entrar', 'hoy no se le avisa a nadie');
select is(public.today_handoff_next_due_internal('2026-12-29 22:10+00') is null or public.today_handoff_next_due_internal('2026-12-29 22:10+00') > '2026-12-29 22:10+00', true, 'ni queda la pasada preguntando');
select is(pg_temp.toca('2026-12-30 13:30+00'), null, 'mañana, antes de que llegue, tampoco');
delete from public.work_wakeups;
insert into public.attendances (tenant_id, employee_id, check_in, status) values ('5e820000-0000-4000-8000-000000000001', pg_temp.empleado(1), '2026-12-30 13:41+00', 'ongoing');
select is((select count(*)::integer from public.work_wakeups where worker = 'today_handoff' and source = 'write'), 1, 'marcar la entrada despierta la pasada');
select is(pg_temp.toca('2026-12-30 13:41:20+00'), 'Ana 2026-12-30 30 10:41', 'y le toca al tiro');
select is(public.today_handoff_run_internal('2026-12-30 13:42+00'), '{"told": 1}'::jsonb, 'un solo aviso');
select is(pg_temp.avisos(1), 'De Beto y Carla · 2 para hoy | Trek azul, Cotizar un cassette', 'aunque se lo dejaron dos personas');
delete from public.work_wakeups;
update public.attendances set check_out = '2026-12-30 17:00+00', status = 'completed' where employee_id = pg_temp.empleado(1) and check_out is null;
select is((select count(*)::integer from public.work_wakeups where worker = 'today_handoff'), 0, 'la salida no la despierta');
select is(pg_temp.toca('2026-12-31 13:30+00'), null, 'Eva no vino: no hay aviso y lo suyo vuelve a todos');

-- Una sola cosa va con su nota. Quien nunca marca lo recibe al tiro; para otro día, cuando abre el taller.
select pg_temp.deja(30, 3, '2026-12-29 18:30+00', array['Pagar el flete'], 1, '2026-12-29', 'Son 4 bultos');
select pg_temp.deja(31, 3, '2026-12-29 18:30+00', array['Revisar precios'], 1, '2026-12-30');
select is(pg_temp.toca('2026-12-29 18:30:10+00'), 'Carla 2026-12-29 29 15:32, Carla 2026-12-30 30 10:30, Eva 2026-12-30 al entrar', 'a quien manda, a los dos minutos; lo de mañana, cuando abre');
select is(public.today_handoff_run_internal('2026-12-29 18:33+00'), '{"told": 1}'::jsonb, 'el de hoy sale');
select is(pg_temp.avisos(3), 'De Ana | Pagar el flete: Son 4 bultos', 'una sola cosa va con su nota');

-- Quién lo dejó sin ficha de trabajador: su nombre de la cuenta. Y el vecino va por su lado.
select pg_temp.deja(40, 5, '2026-12-29 19:00+00', array['Cosa del vecino'], null, '2026-12-29', null, 2);
update public.agent_today_handoffs set given_by = pg_temp.cuenta(3) where id = '5e820000-0000-4000-8000-000000000940';
update public.employees set hire_date = '2025-01-01' where id = pg_temp.empleado(5);
select is(public.today_handoff_run_internal('2026-12-29 19:03+00'), '{"told": 1}'::jsonb, 'Fito nunca marcó: le llega');
select is((select string_agg(n.tenant_id::text, ',') from public.erp_notifications n where n.type = 'today_handoff' and n.recipient_user_id = pg_temp.cuenta(5)),
  '5e820000-0000-4000-8000-000000000002', 'y queda en su taller');

-- La pasada de verdad lo hace sola y no deja el reloj preguntando.
delete from public.work_wakeups;
select pg_temp.deja(50, 3, clock_timestamp() - interval '3 minutes', array['Ahora'], 1, (clock_timestamp() at time zone 'America/Santiago')::date);
update public.work_wakeups set due_at = clock_timestamp() - interval '1 second' where worker = 'today_handoff';
select ok(public.run_due_work_v1() >= 1, 'la pasada lo atiende');
select ok((select h.told_at is not null from public.agent_today_handoffs h where h.id = '5e820000-0000-4000-8000-000000000950'), 'y queda avisado');
select is((select r.outcome->>'told' from public.work_runs r where r.worker = 'today_handoff' order by r.id desc limit 1), '1', 'con su cuenta en el registro');

-- La entrada y la salida se avisan en vivo a los otros equipos.
select is((select count(*)::integer from pg_trigger t where t.tgrelid = 'public.attendances'::regclass and t.tgname like 'table_changes_broadcast_%'), 2, 'los otros equipos se enteran de quién entró y quién salió');

select * from finish();
rollback;
