begin;
select no_plan();

-- Repartir lo de «Hoy» (20261231080000): qué cosa es, quién la tiene, cuándo se cierra sola, qué vuelve a la lista de
-- todos y quién sigue. Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Quién puede qué.
select is((select string_agg(t || ' ' || r || ' ' || p, ', ')
     from unnest(array['agent_today_handoffs', 'agent_today_assignments']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege(r, 'public.' || t, p)), null, 'las tablas no se tocan desde afuera');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['today_handoff_mode_internal(uuid)', 'agent_today_thing_internal(text, text, text, jsonb)',
       'agent_today_held_internal(uuid, timestamptz, jsonb)', 'agent_today_settle_held_internal(uuid, timestamptz, jsonb)',
       'agent_today_kind_reaches_internal(text, jsonb, text)', 'agent_today_team_internal(uuid, uuid, timestamptz)',
       'agent_today_assign_v1(uuid, uuid, date, jsonb, uuid, text, timestamptz)', 'agent_today_unassign_v1(uuid, uuid[])']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'agent_today_assign_v1(uuid, uuid, date, jsonb, uuid, text, timestamptz): authenticated, agent_today_unassign_v1(uuid, uuid[]): authenticated',
  'el equipo reparte y se arrepiente; lo demás es de la base');
select is((select count(*)::integer from public.workshop_backup_policy_internal() where table_name in ('agent_today_handoffs', 'agent_today_assignments')), 2,
  'las dos tablas tienen su política de respaldo');

-- 2. Qué cosa es. La llave de una bici cambia; la cosa, no.
create function pg_temp.cosa(p_key text, p_kind text, p_group text, p_data jsonb) returns text language sql as $$
  select concat_ws(' ', t->>'subject', t->>'work', '(' || (t->>'base') || ')', case when t ? 'turn' then 'hoy' end, case when t ? 'started' then 'a medias' end)
    from public.agent_today_thing_internal(p_key, p_kind, p_group, p_data) t $$;
select is(pg_temp.cosa('job:J:job_workshop', 'job_workshop', 'workshop', '{"job": {"id": "J", "stage": "taller", "step": "finish", "status": "EN_CURSO"}}'),
  'job:J fix hoy a medias', 'una bici en curso está a medias');
select is(pg_temp.cosa('job:J:reply:88', 'job_reply', 'first', '{"job": {"id": "J", "stage": "taller", "step": "finish", "status": "EN_CURSO"}}'),
  'job:J reply (fix) hoy', 'el cliente escribió: hay que contestarle, y la bici sigue por terminar');
select is(pg_temp.cosa('ask:A', 'job_reply', 'first', '{"job": {"id": "J", "stage": "con_cliente", "step": "approve"}, "said": {"step": "adjust_quote"}}'),
  'job:J quote (approve) hoy', 'le pareció caro: es el presupuesto');
select is(pg_temp.cosa('ask:A', 'job_lines', 'first', '{"job": {"id": "J", "stage": "recepcion", "step": "diagnose"}}'), 'job:J lines (diagnose) hoy', 'lo acordado en el chat');
select is(pg_temp.cosa('job:J:job_pickup', 'job_pickup', 'pickup', '{"job": {"id": "J", "stage": "para_retirar", "step": "deliver"}}'), 'job:J deliver', 'un retiro no es de un turno');
select is(pg_temp.cosa('job:J:job_quote', 'job_quote', 'first', '{"job": {"id": "J", "stage": "recepcion", "step": "send_quote"}}'), 'job:J quote hoy', 'preparar y enviar son lo mismo');
select is(pg_temp.cosa('job:J:job_diagnose', 'job_diagnose', 'workshop', '{"job": {"id": "J", "stage": "recepcion"}}'), 'job:J diagnose hoy', 'sin paso, manda la etapa');
select is(pg_temp.cosa('chat:C:41', 'chat_reply', 'first', '{"conversation_id": "C"}'), 'chat:C reply hoy', 'otro mensaje del mismo chat es la misma cosa');
select is(pg_temp.cosa('web:W:web_transfer', 'web_transfer', 'first', '{}'), 'web:W web_transfer', 'esperar una transferencia no se le deja a nadie');
select is(pg_temp.cosa('order:O:pay', 'order_pay', 'first', '{"job": {"id": "J"}}'), 'order:O pay hoy', 'un pedido, aunque nombre un trabajo');
select is(pg_temp.cosa('stock:buy:S:2026-W53', 'stock_buy', 'first', '{}'), 'stock:buy:S stock_buy hoy', 'el pedido a un proveedor no cambia con la semana');
select is(pg_temp.cosa('task:T', 'task', 'calm', '{"task": {}}'), 'task:T task', 'una tarea sin fecha no es de hoy');

-- 3. Un taller: Ana atiende, Beto arregla, Carla manda y nunca marca, Dani no tiene cuenta, Eva entra la otra semana.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e800000-0000-4000-8000-000000000001', 'Taller Relevo', 'relevo@example.invalid', 'America/Santiago', true),
  ('5e800000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-relevo@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('5e800000-0000-4000-8000-00000000009' || n)::uuid, 'authenticated', 'authenticated', 'relevo' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from generate_series(1, 6) n;
delete from public.user_profiles where user_id::text like '5e800000-0000-4000-8000-00000000009%';
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select ('5e800000-0000-4000-8000-00000000008' || v.n)::uuid, ('5e800000-0000-4000-8000-00000000000' || v.shop)::uuid, v.name, 'Inventada', 'active', v.hired
  from (values (1, 1, 'Ana', date '2025-01-01'), (2, 1, 'Beto', date '2025-01-01'), (3, 1, 'Carla', null), (4, 1, 'Dani', date '2025-01-01'),
               (5, 1, 'Eva', date '2026-12-30'), (6, 2, 'Fito', date '2025-01-01')) v(n, shop, name, hired);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id)
select ('5e800000-0000-4000-8000-00000000009' || v.n)::uuid, ('5e800000-0000-4000-8000-00000000000' || v.shop)::uuid, v.role, v.can::jsonb, true,
       ('5e800000-0000-4000-8000-00000000008' || v.n)::uuid
  from (values (1, 1, 'admin', '{}'), (2, 1, 'mechanic', '{"access_pos": true}'), (3, 1, 'admin', '{}'), (5, 1, 'mechanic', '{}'), (6, 2, 'admin', '{}')) v(n, shop, role, can);
insert into public.website_settings (tenant_id, key, value)
select t.id, 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from public.tenants t cross join generate_series(1, 6) d where t.id::text like '5e800000-%' group by t.id on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id::text like '5e800000-%';
insert into public.company_settings (tenant_id, key, value) values
  ('5e800000-0000-4000-8000-000000000001', 'agent_today_owner', '5e800000-0000-4000-8000-000000000093'),
  ('5e800000-0000-4000-8000-000000000001', 'stock_count_daily', 'off');

create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', '5e800000-0000-4000-8000-00000000009' || p_n, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', '5e800000-0000-4000-8000-00000000009' || p_n, true) $$;
create function pg_temp.empleado(p_n integer) returns uuid language sql as $$ select ('5e800000-0000-4000-8000-00000000008' || p_n)::uuid $$;

-- La misma vara que la que mira cada uno en su lista.
create temp table vara (n integer, kind text, mine boolean) on commit drop;
do $$ declare n integer; begin
  foreach n in array array[1, 2, 5] loop
    perform pg_temp.soy(n);
    insert into vara select n, k, public.agent_today_kind_reaches_me_internal('5e800000-0000-4000-8000-000000000001', k)
      from unnest(array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'job_workshop']) k;
  end loop; end $$;
select is((select string_agg(vara.n || ' ' || vara.kind, ', ') from vara
    join public.user_profiles p on p.user_id = ('5e800000-0000-4000-8000-00000000009' || vara.n)::uuid
   where public.agent_today_kind_reaches_internal(p.role, p.permissions, vara.kind) is distinct from vara.mine), null, 'lo que puede otro se mira igual que lo que puedo yo');

-- 4. Quién está y quién sigue, un martes a las 14:00. Las marcas de seis semanas lo dicen.
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active) values
  ('5e800000-0000-4000-8000-000000000001', 'COMENZAR', 'COMENZAR', 'in_progress', 9, false, true);
set local session_replication_role = replica;
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select '5e800000-0000-4000-8000-000000000001', pg_temp.empleado(v.n), (d.day + v.came) at time zone 'America/Santiago', (d.day + v.went) at time zone 'America/Santiago', 'completed'
  from generate_series(date '2026-11-10', date '2026-12-28', interval '1 day') g(at) cross join lateral (select g.at::date as day) d
  join (values (1, 1, time '10:32', time '18:50'), (1, 2, '11:01', '14:02'), (1, 3, '10:44', '18:52'), (1, 4, '11:00', '14:20'), (1, 5, '10:40', '19:20'),
               (2, 2, '10:46', '19:06'), (2, 4, '10:44', '19:04'), (2, 6, '10:50', '19:01'), (4, 1, '10:30', '19:00'), (4, 2, '10:30', '19:00')) v(n, dow, came, went)
    on v.dow = extract(dow from d.day);
-- Una sola vez vino un domingo, y un martes se fue tarde: no cambian la costumbre.
update public.attendances set check_out = check_out + interval '3 hours' where employee_id = pg_temp.empleado(1) and (check_in at time zone 'America/Santiago')::date = '2026-12-15';
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('5e800000-0000-4000-8000-000000000001', pg_temp.empleado(1), '2026-12-29 14:01+00', null, 'ongoing'),
  ('5e800000-0000-4000-8000-000000000001', pg_temp.empleado(2), '2026-12-29 13:47+00', null, 'ongoing');
set local session_replication_role = origin;
create function pg_temp.equipo(p_now timestamptz) returns table (name text, quien text) language sql as $$
  select p->>'name', concat_ws(' ', case when (p->>'here')::boolean then 'aquí' end, case when p ? 'remote' then 'a distancia' end, p->>'day',
           'hasta ' || to_char((p->>'until')::timestamptz at time zone 'America/Santiago', 'HH24:MI'),
           'vuelve ' || to_char((p#>>'{days,0,from}')::timestamptz at time zone 'America/Santiago', 'DD HH24:MI'),
           'le sigue ' || (select o->>'name' || ' ' || (p#>>'{next,day}') from jsonb_array_elements(t->'people') o where o->>'employee_id' = p#>>'{next,employee_id}'))
    from public.agent_today_team_internal('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000091', p_now) t
   cross join jsonb_array_elements(t->'people') p $$;
select is((select quien from pg_temp.equipo('2026-12-29 16:40+00') where name = 'Ana'), 'aquí 2026-12-30 hasta 14:00 vuelve 30 10:45 le sigue Beto 2026-12-29',
  'a las 13:40 a Ana le quedan veinte minutos y le sigue Beto, que está');
select is((select quien from pg_temp.equipo('2026-12-29 16:40+00') where name = 'Beto'), 'aquí 2026-12-29 hasta 19:00 vuelve 31 10:45 le sigue Ana 2026-12-30',
  'Beto se queda hasta el cierre; después vuelve Ana antes que él');
select is((select quien from pg_temp.equipo('2026-12-29 16:40+00') where name = 'Carla'), 'a distancia 2026-12-29 le sigue Beto 2026-12-29', 'quien nunca marca recibe a distancia y no se propone');
select is((select quien from pg_temp.equipo('2026-12-29 16:40+00') where name = 'Eva'), '2026-12-30 vuelve 30 10:30 le sigue Beto 2026-12-29', 'a quien entra mañana se le espera cuando abre');
select is((select count(*)::integer from pg_temp.equipo('2026-12-29 16:40+00') where name = 'Dani'), 0, 'sin cuenta no se le puede dejar nada');
select is((select quien from pg_temp.equipo('2026-12-29 21:30+00') where name = 'Ana'), 'aquí 2026-12-30 hasta 19:00 vuelve 30 10:45',
  'a las 18:30 ya se pasó de su hora: queda hasta el cierre, y como mañana vuelve ella primero no hay a quién dejarle');
select is((select p->'cannot' from public.agent_today_team_internal('5e800000-0000-4000-8000-000000000001', null, '2026-12-29 16:40+00') t, jsonb_array_elements(t->'people') p
    where p->>'name' = 'Beto'), '["owner", "stock_buy", "web_transfer"]', 'y dice qué no puede abrir');
-- A qué hora suele irse, también después de que pasó; y quién está frente al computador, aunque la cuenta sea de otra.
create function pg_temp.dato(p_now timestamptz, p_actor integer, p_what text) returns text language sql as $$
  select case p_what when 'persona' then (t->'person')::text else (select to_char((p->>'leaves')::timestamptz at time zone 'America/Santiago', 'HH24:MI') from jsonb_array_elements(t->'people') p where p->>'name' = p_what) end
    from public.agent_today_team_internal('5e800000-0000-4000-8000-000000000001', ('5e800000-0000-4000-8000-00000000009' || p_actor)::uuid, p_now) t $$;
select is(pg_temp.dato('2026-12-29 21:30+00', 1, 'Ana'), '14:00', 'su hora de siempre se sabe aunque se quede');
select is(pg_temp.dato('2026-12-29 21:30+00', 1, 'Carla'), null, 'de quien no está, no');
select is(pg_temp.dato('2026-12-29 16:40+00', 1, 'persona'), jsonb_build_object('employee_id', pg_temp.empleado(1), 'sure', false, 'away', false)::text, 'está la dueña de la cuenta');
update public.attendances set check_out = '2026-12-29 17:00+00' where employee_id = pg_temp.empleado(1) and check_out is null;
select is(pg_temp.dato('2026-12-29 17:30+00', 1, 'persona'), jsonb_build_object('employee_id', pg_temp.empleado(2), 'sure', false, 'away', true)::text, 'se fue y queda Beto: mira Beto');
insert into public.attendances (tenant_id, employee_id, check_in, status) values ('5e800000-0000-4000-8000-000000000001', pg_temp.empleado(5), '2026-12-29 17:05+00', 'ongoing');
select is(pg_temp.dato('2026-12-29 17:30+00', 1, 'persona'), '{"away": true, "sure": false}', 'con dos personas y ninguna la de la cuenta, no se adivina');
select is(pg_temp.dato('2026-12-29 17:30+00', 3, 'persona'), jsonb_build_object('employee_id', pg_temp.empleado(3), 'sure', true, 'away', false)::text, 'quien nunca marca es quien dice su cuenta');
delete from public.attendances where employee_id = pg_temp.empleado(5);
update public.attendances set check_out = null, status = 'ongoing' where employee_id = pg_temp.empleado(1) and check_out = '2026-12-29 17:00+00';
insert into public.leave_requests (tenant_id, employee_id, start_date, end_date, status) values
  ('5e800000-0000-4000-8000-000000000001', pg_temp.empleado(1), '2026-12-30', '2026-12-31', 'approved');
select is((select quien from pg_temp.equipo('2026-12-29 16:40+00') where name = 'Beto'), 'aquí 2026-12-29 hasta 19:00 vuelve 31 10:45 le sigue Eva 2026-12-30', 'con Ana de vacaciones, le sigue otra');
delete from public.leave_requests where employee_id = pg_temp.empleado(1);

-- 5. Dos bicis y dos tareas de hoy.
insert into public.customers (id, tenant_id, name, phone, is_active)
select ('5e800000-0000-4000-8000-00000000010' || n)::uuid, '5e800000-0000-4000-8000-000000000001', 'Persona ' || n, '+56 9 1000 000' || n, true from generate_series(1, 2) n;
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select ('5e800000-0000-4000-8000-00000000030' || n)::uuid, '5e800000-0000-4000-8000-000000000001', ('5e800000-0000-4000-8000-00000000010' || n)::uuid, 'Marca', 'Modelo ' || n
  from generate_series(1, 2) n;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status, quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
select ('5e800000-0000-4000-8000-00000000020' || v.n)::uuid, '5e800000-0000-4000-8000-000000000001', 'PG-R-' || v.n, ('5e800000-0000-4000-8000-00000000010' || v.n)::uuid,
       ('5e800000-0000-4000-8000-00000000030' || v.n)::uuid, v.kind, case when v.kind = 'quotation' then 'pending' end, case when v.kind = 'quotation' then now() + interval '10 days' end, v.code,
       (select id from public.job_statuses s where s.tenant_id = '5e800000-0000-4000-8000-000000000001' and upper(s.code) = v.code limit 1), 'NORMAL', 'Mantención', v.total,
       '5e800000-0000-4000-8000-000000000091'
  from (values (1, 'service', 'EN_CURSO', 20000::numeric), (2, 'quotation', 'PENDIENTE', 0)) v(n, kind, code, total);
insert into public.smart_tasks (id, tenant_id, title, status, priority, due_date, created_by, visibility, created_at, assigned_to, assigned_employee_id) values
  ('5e800000-0000-4000-8000-000000000501', '5e800000-0000-4000-8000-000000000001', 'Ordenar el estante', 'pending', 'normal', now(), '5e800000-0000-4000-8000-000000000091', 'team', now(), null, null),
  ('5e800000-0000-4000-8000-000000000502', '5e800000-0000-4000-8000-000000000001', 'Comprar un regalo', 'pending', 'normal', now(), '5e800000-0000-4000-8000-000000000091', 'private', now(), null, null),
  ('5e800000-0000-4000-8000-000000000503', '5e800000-0000-4000-8000-000000000001', 'Barrer la entrada', 'pending', 'normal', now(), '5e800000-0000-4000-8000-000000000091', 'team', now(),
   '5e800000-0000-4000-8000-000000000095', pg_temp.empleado(5));

create function pg_temp.fila(p_what text) returns jsonb language sql as $$
  select i.value from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value#>>'{thing,subject}' = 'job:5e800000-0000-4000-8000-00000000020' || p_what $$;
create function pg_temp.tarea(p_what text) returns jsonb language sql as $$
  select i.value from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'key' = 'task:5e800000-0000-4000-8000-00000000050' || p_what $$;
create function pg_temp.dejar(p_handoff integer, p_to integer, p_items jsonb, p_from integer default null) returns jsonb language sql as $$
  select public.agent_today_assign_v1(('5e800000-0000-4000-8000-0000000009' || lpad(p_handoff::text, 2, '0'))::uuid, pg_temp.empleado(p_to),
    (clock_timestamp() at time zone 'America/Santiago')::date, p_items, pg_temp.empleado(p_from), 'sheet', now()) $$;
create function pg_temp.cosas(p_kinds text[]) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('key', i.value->'key', 'thing', i.value->'thing') order by i.n)
    from jsonb_array_elements(public.agent_today_v1()->'items') with ordinality i(value, n) where i.value->>'kind' = any (p_kinds) $$;

-- Apagado: la lista es la de siempre y no se reparte.
select pg_temp.soy(1);
select ok(not (public.agent_today_v1() ? 'team'), 'apagado no dice quién está');
select is((select string_agg(coalesce(i.value->>'assignee', 'nadie'), ' ') from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'kind' = 'task'), 'nadie nadie nadie',
  'ni de quién es cada cosa');
select throws_ok($$ select pg_temp.dejar(1, 2, pg_temp.cosas(array['job_workshop'])) $$, '55000', 'today_handoff_off', 'ni deja repartir');
insert into public.company_settings (tenant_id, key, value) values ('5e800000-0000-4000-8000-000000000001', 'today_handoff_mode', 'on');

-- 6. Ana le deja cuatro cosas a Beto. Una es privada y otra ya no está.
select is((select r->>'to' || ' · ' || jsonb_array_length(r->'left') || ' · ' || (r->>'skipped') from pg_temp.dejar(1, 2, jsonb_build_array(
      pg_temp.fila('1') || '{"note": "  El adaptador llega a las 16:00 "}', pg_temp.fila('2'),
      jsonb_build_object('key', 'task:5e800000-0000-4000-8000-000000000501'), jsonb_build_object('key', 'task:5e800000-0000-4000-8000-000000000502'),
      jsonb_build_object('key', 'job:no-existe:job_workshop', 'thing', '{"subject": "job:x", "work": "fix"}'::jsonb)), 1) r),
  '{"name": "Beto", "user_id": "5e800000-0000-4000-8000-000000000092", "employee_id": "5e800000-0000-4000-8000-000000000082"} · 3 · '
    || '[{"key": "task:5e800000-0000-4000-8000-000000000502", "reason": "private"}, {"key": "job:no-existe:job_workshop", "reason": "gone"}]',
  'quedan tres; lo que no se pudo se dice y por qué');
select is(pg_temp.dejar(1, 2, pg_temp.cosas(array['job_workshop']), 1)->'skipped', (select h.skipped from public.agent_today_handoffs h where h.id = '5e800000-0000-4000-8000-000000000901'),
  'mandarlo dos veces contesta lo mismo');
select is((select count(*)::integer from public.agent_today_assignments), 3, 'y no reparte dos veces');

select pg_temp.soy(2);
select is((select f#>>'{assignee,name}' || ' de ' || (f#>>'{assignee,by_name}') || ': ' || (f#>>'{assignee,note}') from pg_temp.fila('1') f), 'Beto de Ana: El adaptador llega a las 16:00', 'Beto ve quién se la dejó y la nota');
select is(pg_temp.tarea('1')#>>'{assignee,name}', 'Beto', 'una tarea se reparte igual');
select is((select t.assigned_to from public.smart_tasks t where t.id = '5e800000-0000-4000-8000-000000000501'), null, 'sin cambiar su responsable de siempre');
select is((pg_temp.tarea('3')->'assignee') - array['at', 'by', 'by_name'],
  '{"name": "Eva", "work": "task", "always": true, "user_id": "5e800000-0000-4000-8000-000000000095", "employee_id": "5e800000-0000-4000-8000-000000000085"}'::jsonb,
  'la que tiene responsable de siempre lo muestra');
select is((select p->'given' from jsonb_array_elements(public.agent_today_v1()#>'{team,people}') p where p->>'name' = 'Beto'), '{"all": 3, "open": 3}'::jsonb, 'y cuántas le dejaron');

-- 7. Nadie pisa a nadie en silencio.
select pg_temp.soy(3);
select is((select r#>>'{skipped,0,reason}' || ' ' || (r#>>'{skipped,0,name}') from pg_temp.dejar(2, 5, jsonb_build_array(pg_temp.fila('1'))) r), 'taken Beto', 'Carla no sabía que ya la tenía Beto');
select is((select jsonb_array_length(r->'left') from pg_temp.dejar(3, 5, jsonb_build_array(pg_temp.fila('1') || jsonb_build_object('was', pg_temp.fila('1')#>>'{assignee,id}'))) r), 1, 'sabiéndolo, sí se la pasa a Eva');
select is(pg_temp.fila('1')#>>'{assignee,name}', 'Eva', 'y es de Eva');
select is(public.agent_today_unassign_v1('5e800000-0000-4000-8000-000000000903'), '{"ended": 1}'::jsonb, 'se arrepiente');
select is(pg_temp.fila('1')#>>'{assignee,name}' || ': ' || (pg_temp.fila('1')#>>'{assignee,note}'), 'Beto: El adaptador llega a las 16:00', 'y vuelve a Beto con su nota');
select is(pg_temp.dejar(4, 2, jsonb_build_array(pg_temp.fila('1') || '{"note": "Está en la caja azul"}'))#>>'{left,0,id}', pg_temp.fila('1')#>>'{assignee,id}', 'dejarle lo mismo a la misma persona sólo cambia la nota');
select is(pg_temp.fila('1')#>>'{assignee,note}', 'Está en la caja azul', 'y la nota es la nueva');

-- Lo que esa persona no puede abrir.
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot)
select '5e800000-0000-4000-8000-000000000001', public.tenant_business_date('5e800000-0000-4000-8000-000000000001'), v.k, v.kind, v.audience, jsonb_build_object('title', v.k, 'thing', jsonb_build_object('subject', v.k, 'work', v.kind))
  from (values ('stock:buy:s', 'stock_buy', 'shop'), ('bill:1', 'bill_due', 'owner')) v(k, kind, audience);
select is((select string_agg(s->>'reason', ' ') from jsonb_array_elements(pg_temp.dejar(5, 2, '[{"key": "stock:buy:s"}, {"key": "bill:1"}]')->'skipped') s), 'no_access no_access', 'a Beto no se le dejan compras ni pagos');
select is(jsonb_array_length(pg_temp.dejar(6, 1, '[{"key": "stock:buy:s"}, {"key": "bill:1"}]')->'left'), 2, 'a Ana sí');

-- 8. Se cierra sola. El cliente escribe: la bici sigue siendo de Beto, contestar es de cualquiera.
set local session_replication_role = replica;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at) values
  ('5e800000-0000-4000-8000-000000000401', '5e800000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'Chat 1', 'active', '5e800000-0000-4000-8000-000000000091', 'customer', now());
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name, last_inbound_at) values
  ('5e800000-0000-4000-8000-000000000001', '5e800000-0000-4000-8000-000000000401', gen_random_uuid(), '5e800000-0000-4000-8000-000000000101', '569100001', '569100001', 'Persona 1', now());
insert into public.messages (conversation_id, tenant_id, content, type, message_direction, metadata, created_at) values
  ('5e800000-0000-4000-8000-000000000401', '5e800000-0000-4000-8000-000000000001', '¿Puedo pagar en cuotas?', 'text', 'inbound', '{}', now() - interval '20 minutes');
set local session_replication_role = origin;
select is((select f->>'kind' || ' ' || (f#>>'{thing,work}') || ' ' || (f#>>'{thing,base}') || ' ' || (f#>>'{assignee,name}') || ' ' || (f#>>'{assignee,work}') from pg_temp.fila('1') f),
  'job_reply reply fix Beto fix', 'la fila pide contestar y dice que la bici la tiene Beto');
select is((select jsonb_array_length(r->'left') from pg_temp.dejar(7, 1, jsonb_build_array(pg_temp.fila('1'))) r), 1, 'Ana se queda con contestar');
select is(pg_temp.fila('1')#>>'{assignee,name}', 'Ana', 'y ahí la fila es suya');
select is((select count(*)::integer from public.agent_today_assignments a where a.subject = 'job:5e800000-0000-4000-8000-000000000201' and a.ended_at is null), 2, 'la misma bici, con dos');
set local session_replication_role = replica;
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at) values
  ('5e800000-0000-4000-8000-000000000401', '5e800000-0000-4000-8000-000000000091', '5e800000-0000-4000-8000-000000000001', 'Sí, con tarjeta', 'text', 'outbound', '{"client_message_id": "temp-wa-1"}', now());
set local session_replication_role = origin;
select is((select f->>'kind' || ' ' || (f#>>'{assignee,name}') from pg_temp.fila('1') f), 'job_workshop Beto', 'contestado, vuelve a ser la bici de Beto');
select is((select a.outcome from public.agent_today_assignments a where a.subject = 'job:5e800000-0000-4000-8000-000000000201' and a.work = 'reply'), 'advanced', 'y contestar quedó cerrado');
update public.smart_tasks set status = 'completed' where id = '5e800000-0000-4000-8000-000000000501';
do $$ begin perform public.agent_today_v1(); end $$;
select is((select a.outcome from public.agent_today_assignments a where a.subject = 'task:5e800000-0000-4000-8000-000000000501'), 'cleared', 'una tarea terminada se cierra');
-- La tarea privada de Ana no se cierra porque otra persona no la vea.
select pg_temp.soy(1);
select is(jsonb_array_length(pg_temp.dejar(8, 1, '[{"key": "task:5e800000-0000-4000-8000-000000000502"}]')->'left'), 1, 'Ana se deja la suya');
select pg_temp.soy(3);
do $$ begin perform public.agent_today_v1(); end $$;
select is((select a.outcome from public.agent_today_assignments a where a.subject = 'task:5e800000-0000-4000-8000-000000000502'), null, 'aunque Carla no la vea, sigue');

-- 9. Lo que no alcanzó vuelve a todos, con su nota.
update public.agent_today_assignments set for_day = for_day - 1 where work = 'fix' and ended_at is null;
select is((select coalesce(f->>'assignee', 'de nadie') || ' · quedó de ' || (f#>>'{left,name}') || ': ' || (f#>>'{left,note}') from pg_temp.fila('1') f), 'de nadie · quedó de Beto: Está en la caja azul', 'dice de quién quedó');
do $$ begin perform public.agent_today_v1(); end $$;
select is((select a.outcome from public.agent_today_assignments a where a.work = 'fix' and a.employee_id = pg_temp.empleado(2)), 'unfinished', 'y el turno quedó cerrado sin terminarla');
select is((select f#>>'{left,name}' from pg_temp.fila('1') f), 'Beto', 'sigue diciéndolo mientras nadie la tome');
select is(jsonb_array_length(pg_temp.dejar(9, 1, jsonb_build_array(pg_temp.fila('1')))->'left'), 1, 'Ana la toma');
select is((select (f#>>'{assignee,name}') || ' ' || coalesce(f->>'left', 'sin más') from pg_temp.fila('1') f), 'Ana sin más', 'y ya no quedó de nadie');
select is(public.agent_today_unassign_v1(null, array[(pg_temp.fila('1')#>>'{assignee,id}')::uuid]), '{"ended": 1}'::jsonb, 'la devuelve a todos');
select is((select coalesce(f->>'assignee', 'de nadie') || ' ' || coalesce(f->>'left', 'sin más') from pg_temp.fila('1') f), 'de nadie sin más', 'y queda de nadie');

-- 10. Terminada la bici, lo que sigue es de todos.
select is(jsonb_array_length(pg_temp.dejar(10, 2, jsonb_build_array(pg_temp.fila('1')))->'left'), 1, 'otra vez de Beto');
set local session_replication_role = replica;
update public.mechanic_jobs set status = 'FINALIZADO', status_updated_at = now(), completed_at = now(),
       status_id = (select id from public.job_statuses s where s.tenant_id = '5e800000-0000-4000-8000-000000000001' and upper(s.code) = 'FINALIZADO' limit 1) where job_number = 'PG-R-1' and tenant_id = '5e800000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is((select (f#>>'{thing,work}') || ' ' || coalesce(f->>'assignee', 'de nadie') from pg_temp.fila('1') f), 'deliver de nadie', 'entregarla es de cualquiera');
do $$ begin perform public.agent_today_v1(); end $$;
select is((select a.outcome from public.agent_today_assignments a where a.handoff_id = '5e800000-0000-4000-8000-000000000910'), 'advanced', 'y lo de Beto se cerró solo');

-- 11. Lo que sólo ve quien manda le sale a quien se lo dejaron.
select is((select count(*)::integer from public.agent_today_assignments where subject = 'bill:1' and employee_id = pg_temp.empleado(1)), 1, 'el pago es de Ana');

-- 12. Si algo falla, la lista sale igual; y el cierre del día la lee desde el reloj, sin nadie conectado.
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select isnt((select count(*) from jsonb_array_elements(public.agent_today_rows_internal('5e800000-0000-4000-8000-000000000001', null, now())) r where r.value#>'{data,thing}' is not null),
  0::bigint, 'desde el reloj también dice qué cosa es');
select is(public.agent_today_settle_held_internal('5e800000-0000-4000-8000-000000000001', now(), '[{"kind": "source_down", "item_key": "down:work", "data": {}}]'), 0, 'ni ahí se da por hecho lo que no se pudo leer');
select pg_temp.soy(3);
select is(public.agent_today_held_internal('5e800000-0000-4000-8000-000000000001', now(), '{"no": "es una lista"}'), '{"no": "es una lista"}'::jsonb, 'sin romper «Hoy»');

-- 13. El vecino no llega.
select pg_temp.soy(6);
insert into public.company_settings (tenant_id, key, value) values ('5e800000-0000-4000-8000-000000000002', 'today_handoff_mode', 'on');
select throws_ok($$ select pg_temp.dejar(20, 2, '[{"key": "bill:1"}]') $$, '22023', 'today_handoff_no_account', 'no le deja cosas a gente de otro taller');
select throws_ok($$ select pg_temp.dejar(8, 6, '[{"key": "bill:1"}]') $$, '42501', 'agent_today_forbidden', 'ni toma un traspaso ajeno');
select is(public.agent_today_unassign_v1('5e800000-0000-4000-8000-000000000908'), '{"ended": 0}'::jsonb, 'ni lo deshace');
select pg_temp.soy(4);
select throws_ok($$ select pg_temp.dejar(21, 2, '[{"key": "bill:1"}]') $$, '42501', 'agent_today_forbidden', 'ni quien no es del equipo');

select * from finish();
rollback;
