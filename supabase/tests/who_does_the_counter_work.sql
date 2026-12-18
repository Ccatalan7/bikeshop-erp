-- Quién hace el trabajo del mesón (20261218100000). Datos sintéticos, con rollback.
--   * Con la cuenta de quien más sabe: lo hizo él si estaba marcado; si no, quien
--     estaba de turno; si no había nadie, fuera de turno.
--   * Con la cuenta propia de otra persona: lo hizo esa persona.
--   * Sin quien más sabe configurado, nada se le atribuye.
--   * Sólo lo lee quien lleva la contabilidad.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c0a7e000-0000-4000-8000-000000000001', 'Taller Mesón', 'meson@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c0a7e000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-meson@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('c0a7e000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'experto-meson@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('c0a7e000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'otro-meson@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'c0a7e000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c0a7e000-0000-4000-8000-000000000091', 'c0a7e000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('c0a7e000-0000-4000-8000-000000000092', 'c0a7e000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('c0a7e000-0000-4000-8000-000000000093', 'c0a7e000-0000-4000-8000-000000000001', 'admin', '{}', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'c0a7e000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.u(n text) returns uuid language sql immutable as $$ select ('c0a7e000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.e(n text) returns uuid language sql immutable as $$ select ('c0a7e000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', pg_temp.u(p_user), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.u(p_user)::text, ''), true);
$$;
-- Lunes a las 12:00 de la semana pasada, como base de las horas.
create function pg_temp.h(p_hours numeric) returns timestamptz language sql stable as $$
  select date_trunc('week', now() - interval '7 days') + interval '12 hours' + make_interval(secs => p_hours * 3600) $$;
create function pg_temp.lee() returns jsonb language sql as $$
  select public.counter_work_share_internal(pg_temp.t(), now() - interval '30 days', now()) $$;
create function pg_temp.tarea(p_task text, p_who text) returns integer language sql as $$
  select (task->>p_who)::integer from jsonb_array_elements(pg_temp.lee()->'tasks') task where task->>'task' = p_task $$;

set local session_replication_role = replica;
-- 01 sabe más (usa su cuenta, la 92); 02 lo cubre (tiene la 93); 03 nunca usa el ERP.
insert into public.employees (id, tenant_id, first_name, last_name, user_id) values
  (pg_temp.e('01'), pg_temp.t(), 'Experto', 'Ejemplo', pg_temp.u('92')),
  (pg_temp.e('02'), pg_temp.t(), 'Cubre', 'Ejemplo', pg_temp.u('93')),
  (pg_temp.e('03'), pg_temp.t(), 'Mecánico', 'Ejemplo', null);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'shop_manual_teacher', pg_temp.e('01')::text)
on conflict (tenant_id, key) do update set value = excluded.value;
-- 01 marcó de 0 a 4 h; 02 de 3 a 9 h; nadie después.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.e('01'), pg_temp.h(0), pg_temp.h(4), 'approved'),
  (pg_temp.t(), pg_temp.e('02'), pg_temp.h(3), pg_temp.h(9), 'approved');
insert into public.customers (id, tenant_id, name, is_active) values ('c0a7e000-0000-4000-8000-000000000301', pg_temp.t(), 'Ana Ejemplo', true);
-- Ventas: dos con la cuenta de 01 en su turno; una con la de 01 cuando sólo está 02;
-- una con la cuenta propia de 02 en el turno de 01; una a las 12 h, sin nadie.
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, subtotal, net_amount, iva_amount, total, created_by, created_at)
select ('c0a7e000-0000-4000-8000-0000000004' || v.n)::uuid, pg_temp.t(), 'MESON-' || v.n, 'c0a7e000-0000-4000-8000-000000000301'::uuid, 'confirmed', 1000, 1000, 190, 1190,
       pg_temp.u(v.who), pg_temp.h(v.at)
  from (values ('01', '92', 1), ('02', '92', 2), ('03', '92', 6), ('04', '93', 1), ('05', '92', 12)) v(n, who, at);
set local session_replication_role = origin;

select is(pg_temp.tarea('sales', 'total'), 5, 'cuenta las cinco ventas');
select is(pg_temp.tarea('sales', 'expert'), 2, 'con su cuenta y en su turno, las hizo quien más sabe');
select is(pg_temp.tarea('sales', 'others'), 2, 'con su cuenta sin él marcado, o con la cuenta propia de otro, las hizo otro');
select is(pg_temp.tarea('sales', 'off_shift'), 1, 'sin nadie marcado, fuera de turno');
select is(pg_temp.lee()#>>'{expert,name}', 'Experto', 'dice quién es quien más sabe');

-- Sin quien más sabe configurado, nada se le atribuye.
delete from public.company_settings where tenant_id = pg_temp.t() and key = 'shop_manual_teacher';
select is(pg_temp.tarea('sales', 'expert'), 0, 'sin configurar, nada es de él');

-- Quién puede leerlo.
select ok(has_function_privilege('authenticated', 'public.counter_work_share_v1(date, date)', 'execute'), 'una sesión puede pedirlo');
select ok(not has_function_privilege('authenticated', 'public.counter_work_share_internal(uuid, timestamptz, timestamptz)', 'execute'), 'la lectura interna está cerrada');
select throws_ok($$ select public.counter_work_share_v1() $$, '42501', 'counter_work_share_forbidden', 'sin sesión no se lee');

select * from finish();
rollback;
