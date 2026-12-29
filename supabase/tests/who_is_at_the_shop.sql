-- Quién está en el taller y quién está frente a la pantalla (20261231160000). Datos sintéticos, con rollback.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('e0a11000-0000-4000-8000-000000000001', 'Taller Presente', 'presente@example.invalid', 'America/Santiago', true),
  ('e0a11000-0000-4000-8000-000000000002', 'Otro Taller', 'otro@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('e0a11000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'p' || n || '@example.invalid', '', now(),
       case when n = '94' then '{}'::jsonb else '{"account_type": "erp_staff"}'::jsonb end, '{}', now(), now()
  from unnest(array['91', '92', '93', '94', '95']) n;
delete from public.user_profiles where user_id::text like 'e0a11000-%';

create function pg_temp.t() returns uuid language sql immutable as $$ select 'e0a11000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.u(n text) returns uuid language sql immutable as $$ select ('e0a11000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.e(n text) returns uuid language sql immutable as $$ select ('e0a11000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', pg_temp.u(p_user), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.u(p_user)::text, ''), true);
$$;

set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.e('01'), pg_temp.t(), 'Uno', 'Ejemplo'), (pg_temp.e('02'), pg_temp.t(), 'Dos', 'Ejemplo'),
  (pg_temp.e('03'), pg_temp.t(), 'Dueño', 'Ejemplo'), (pg_temp.e('04'), pg_temp.t(), 'Tres', 'Ejemplo'),
  (pg_temp.e('05'), 'e0a11000-0000-4000-8000-000000000002', 'Ajeno', 'Ejemplo'),
  (pg_temp.e('06'), pg_temp.t(), 'Mecánico', 'Ejemplo');
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.u('91'), pg_temp.t(), pg_temp.e('01'), 'admin', '{}', true),
  (pg_temp.u('92'), pg_temp.t(), pg_temp.e('02'), 'admin', '{}', true),
  (pg_temp.u('93'), pg_temp.t(), pg_temp.e('03'), 'admin', '{}', true),
  (pg_temp.u('95'), 'e0a11000-0000-4000-8000-000000000002', pg_temp.e('05'), 'admin', '{}', true);
-- «Tres» sólo entra por el portal de trabajadores.
insert into public.employee_portal_accounts (tenant_id, employee_id, auth_user_id, username, login_email, is_active) values
  (pg_temp.t(), pg_temp.e('04'), pg_temp.u('94'), 'tres', 'tres@example.invalid', true);
-- Hace dos días: Uno de 0 a 4 h, Dos de 3 a 9 h. Nadie entre las 9 y las 20.
create function pg_temp.h(p_hours numeric) returns timestamptz language sql stable as $$
  select date_trunc('day', now() - interval '3 days') + make_interval(secs => p_hours * 3600) $$;
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.e('01'), pg_temp.h(0), pg_temp.h(4), 'completed'),
  (pg_temp.t(), pg_temp.e('02'), pg_temp.h(3), pg_temp.h(9), 'completed'),
  -- «Mecánico» no usa el ERP: de 7 a 9,5 h.
  (pg_temp.t(), pg_temp.e('06'), pg_temp.h(7), pg_temp.h(9.5), 'completed'),
  -- Se le olvidó marcar la salida: vale 16 horas y no más.
  (pg_temp.t(), pg_temp.e('04'), pg_temp.h(20), null, 'ongoing'),
  ('e0a11000-0000-4000-8000-000000000002', pg_temp.e('05'), pg_temp.h(0), null, 'ongoing');
set local session_replication_role = origin;

create function pg_temp.en(p_hours numeric) returns text language sql stable as $$
  select coalesce(string_agg(split_part(name, ' ', 1), ',' order by since), '-') from public.shop_people_here_internal(pg_temp.t(), pg_temp.h(p_hours)) $$;
create function pg_temp.quien(p_user text, p_hours numeric, p_phone boolean default false) returns text language sql stable as $$
  select coalesce(split_part(p->'person'->>'name', ' ', 1), '?') || case when (p->>'sure')::boolean then '' else '~' end
         || case when (p->>'away')::boolean then ' fuera' else '' end
    from (select public.shop_person_at_internal(pg_temp.t(), pg_temp.u(p_user), pg_temp.h(p_hours), p_phone) as p) x $$;

select is(pg_temp.en(1), 'Uno', 'a la una sólo está Uno, y nadie de otro taller');
select is(pg_temp.en(3.5), 'Uno,Dos', 'en el cambio de turno están los dos');
select is(pg_temp.en(4), 'Dos', 'marcada la salida ya no está');
select is(pg_temp.en(12), '-', 'entre medio no hay nadie');
select is(pg_temp.en(30), 'Tres', 'sin salida marcada sigue dentro de su turno');
select is(pg_temp.en(37), '-', 'una salida olvidada no lo deja adentro para siempre');
select is((select user_id from public.shop_people_here_internal(pg_temp.t(), pg_temp.h(30))), pg_temp.u('94'), 'quien sólo tiene portal también tiene su cuenta');

select is(pg_temp.quien('91', 1), 'Uno', 'su dueño está solo: es él');
select is(pg_temp.quien('91', 3.5), 'Uno~', 'con otro adentro es él, sin seguridad');
select is(pg_temp.quien('91', 6), 'Dos~ fuera', 'su dueño salió y queda uno: probablemente ese, y se dice que no estaba');
select is(pg_temp.quien('91', 8), 'Dos~ fuera', 'con el mecánico que nunca abre el ERP al lado, sigue siendo quien sí lo usa');
select is(pg_temp.quien('91', 9.2), 'Mecánico~ fuera', 'si sólo queda el mecánico, es él');
select is(pg_temp.quien('91', 6, true), 'Uno fuera', 'desde su teléfono es él, aunque no esté');
select is(pg_temp.quien('91', 12), 'Uno', 'sin nadie adentro, la cuenta');
select is(pg_temp.quien('93', 6), 'Dueño', 'quien nunca marca es quien dice su cuenta');
select is(public.shop_person_at_internal(null, pg_temp.u('91')), null::jsonb, 'sin taller no hay respuesta');

-- Quién la puede llamar.
select pg_temp.entra('91');
set local role authenticated;
select is(public.shop_person_here_v1()->'account'->>'name', 'Uno Ejemplo', 'el equipo pregunta por sí mismo');
select ok(position('since' in public.shop_person_here_v1()::text) = 0, 'sin la hora en que entró cada uno');
select throws_ok($$ select * from public.shop_people_here_internal('e0a11000-0000-4000-8000-000000000001', now()) $$, '42501', null, 'la lista no se publica');
reset role;
select pg_temp.entra('94');
select throws_ok($$ select public.shop_person_here_v1() $$, '42501', 'No autorizado', 'una cuenta sin ficha en el ERP no la lee');
select pg_temp.entra(null);
select throws_ok($$ select public.shop_person_here_v1() $$, '42501', 'No autorizado', 'sin cuenta tampoco');

select * from finish();
rollback;
