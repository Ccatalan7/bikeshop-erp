-- El computador del taller sabe quién lo está usando (20261231090000). Datos sintéticos, con rollback.
--
-- Lo primero son los casos en que NO se entra: otro taller, otro equipo, vencido, usado dos veces, otro número, otra
-- persona, sin llave, sin secreto. Cada uno por su cuenta.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e550000-0000-4000-8000-000000000001', 'Taller Turno', 'turno@example.invalid', 'America/Santiago', true),
  ('5e550000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-turno@example.invalid', 'America/Santiago', true);
-- Un feriado de verdad cierra el taller (el 2027-01-01 cayeron aquí): esta prueba pone su propio horario.
delete from public.workshop_calendar_days where tenant_id = '5e550000-0000-4000-8000-000000000001';
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('5e550000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'turno' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}'::jsonb, '{}', now(), now()
  from unnest(array['91', '92', '93', '94']) n;
delete from public.user_profiles where user_id::text like '5e550000-%';

create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('5e550000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.u(n text) returns uuid language sql immutable as $$ select ('5e550000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.e(n text) returns uuid language sql immutable as $$ select ('5e550000-0000-4000-8000-0000000002' || n)::uuid $$;
-- Una sesión: la cuenta y el número del ingreso.
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('5e550000-0000-4000-8000-0000000003' || n)::uuid $$;
-- El computador: su número. El secreto es el texto; aquí nunca hay uno de verdad.
create function pg_temp.k(n text default '1') returns uuid language sql immutable as $$ select ('5e550000-0000-4000-8000-00000000040' || n)::uuid $$;
create function pg_temp.h(p text) returns text language sql immutable as $$ select encode(sha256(convert_to(p, 'utf8')), 'hex') $$;
create function pg_temp.entra(p_user text, p_session text default null, p_amr jsonb default '[]'::jsonb) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{"role": "anon"}'
           else jsonb_build_object('sub', pg_temp.u(p_user), 'role', 'authenticated', 'session_id', pg_temp.s(coalesce(p_session, p_user)), 'amr', p_amr)::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.u(p_user)::text, ''), true);
$$;
create function pg_temp.servicio() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role": "service_role"}', true), set_config('request.jwt.claim.sub', '', true) $$;
create function pg_temp.con_clave(p_ago interval default '0') returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', floor(extract(epoch from now() - p_ago)))) $$;

set local session_replication_role = replica;
insert into public.employees (id, tenant_id, user_id, employee_number, first_name, last_name, job_title, status, hire_date) values
  (pg_temp.e('01'), pg_temp.t(), pg_temp.u('91'), 'T1', 'Encargada', 'Ejemplo', 'Administración', 'active', now()::date - 400),
  (pg_temp.e('02'), pg_temp.t(), pg_temp.u('92'), 'T2', 'Mecánica', 'Ejemplo', 'Mecánica', 'active', now()::date - 400),
  (pg_temp.e('03'), pg_temp.t(), null, 'T3', 'Sincuenta', 'Ejemplo', 'Ayudante', 'active', now()::date - 400),
  (pg_temp.e('04'), pg_temp.t('2'), pg_temp.u('93'), 'T4', 'Ajena', 'Ejemplo', 'Administración', 'active', now()::date - 400);
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.u('91'), pg_temp.t(), pg_temp.e('01'), 'admin', '{}', true),
  (pg_temp.u('92'), pg_temp.t(), pg_temp.e('02'), 'mechanic', '{}', true),
  (pg_temp.u('93'), pg_temp.t('2'), pg_temp.e('04'), 'admin', '{}', true);
insert into auth.sessions (id, user_id, created_at, updated_at, aal) values
  (pg_temp.s('91'), pg_temp.u('91'), now(), now(), 'aal1'), (pg_temp.s('92'), pg_temp.u('92'), now(), now(), 'aal1'),
  (pg_temp.s('81'), pg_temp.u('91'), now(), now(), 'aal1'), (pg_temp.s('82'), pg_temp.u('92'), now(), now(), 'aal1'),
  (pg_temp.s('83'), pg_temp.u('92'), now(), now(), 'aal1');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.e('01'), now() - interval '4 hours', null, 'ongoing'),
  (pg_temp.t(), pg_temp.e('02'), now() - interval '3 hours', null, 'ongoing');
-- Abierto a esta hora, sea la que sea: se abre como quedó sólo cerca del horario.
delete from public.website_settings where tenant_id = pg_temp.t() and key = 'business_hours_json';
create function pg_temp.horario(p_open text, p_close text) returns void language sql as $$
  insert into public.website_settings (tenant_id, key, value)
  select pg_temp.t(), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
           'open', jsonb_build_object('day', day, 'time', p_open), 'close', jsonb_build_object('day', day, 'time', p_close))))::text
    from generate_series(0, 6) day
  on conflict (tenant_id, key) do update set value = excluded.value $$;
select pg_temp.horario('0000', '2359');
set local session_replication_role = origin;
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

-- ---------------------------------------------------------------- Apagado: nada contesta
select pg_temp.entra('91');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "off"}'::jsonb, 'apagado, la app no cambia nada');
select throws_ok($$ select public.shop_computer_add_v1(pg_temp.k(), 'Computador del taller', pg_temp.h('uno')) $$, '42501', 'shop_computer_forbidden', 'apagado no se marca un equipo');
select is(public.shop_sign_in_v1(), null::jsonb, 'ni hay nada que confirmar');
select is(public.shop_computers_v1(), '{"mode": "off", "manages": true}'::jsonb, 'en configuración, sólo encenderlo');
reset role;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'shift_session_mode', 'on'), (pg_temp.t('2'), 'shift_session_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;

-- ---------------------------------------------------------------- Marcar el equipo
select pg_temp.entra('92');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "on", "shop": false}'::jsonb, 'un equipo cualquiera no es del taller');
select throws_ok($$ select public.shop_computer_add_v1(pg_temp.k(), 'X', pg_temp.h('uno')) $$, '42501', 'shop_computer_forbidden', 'un mecánico no marca un equipo');
reset role;
select pg_temp.entra('91');
set local role authenticated;
select throws_ok($$ select public.shop_computer_add_v1(pg_temp.k(), 'X', 'uno') $$, '22023', 'shop_computer_secret', 'sólo recibe la huella del secreto');
reset role;
insert into public.shop_computers (tenant_id, computer_key, name) values (pg_temp.t(), pg_temp.k(), 'Anotado antes');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"new": true, "mode": "on", "shop": true, "known": false}'::jsonb, 'un equipo anotado que todavía no dice su secreto');
select is(public.shop_computer_v1(pg_temp.k(), 'uno') -> 'known', 'false'::jsonb, 'mientras no lo diga, ninguno sirve');
select is(public.shop_computer_add_v1(pg_temp.k(), 'Computador del taller', pg_temp.h('uno')) -> 'closed', '{}'::jsonb, 'recién marcado pide quién es');
select is(public.shop_computer_v1(pg_temp.k()), '{"new": false, "mode": "on", "shop": true, "known": false}'::jsonb, 'sin su secreto no se le reconoce');
select is(public.shop_computer_v1(pg_temp.k(), 'otro') -> 'known', 'false'::jsonb, 'con otro secreto tampoco');
select is(public.shop_computer_v1(pg_temp.k(), 'uno') -> 'known', 'true'::jsonb, 'con el suyo sí');
reset role;
select pg_temp.entra('93');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "on", "shop": false}'::jsonb, 'otro taller no sabe que ese equipo existe');
select public.shop_computer_add_v1(pg_temp.k('2'), 'Equipo ajeno', pg_temp.h('dos'));
reset role;
select pg_temp.entra(null);
set local role anon;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "off"}'::jsonb, 'sin sesión ni secreto no se dice nada');
select is(public.shop_computer_v1(pg_temp.k(), 'otro'), '{"mode": "off"}'::jsonb, 'con un secreto errado tampoco');
select is(public.shop_computer_v1(pg_temp.k(), 'uno') ->> 'name', 'Computador del taller', 'la pantalla de entrada funciona sin ninguna sesión');
select is((select string_agg(p ->> 'first_name' || case when p ? 'user_id' then '' else ' (sin cuenta)' end, ',' order by p ->> 'first_name')
             from jsonb_array_elements(public.shop_computer_v1(pg_temp.k(), 'uno') -> 'crew') p), 'Encargada,Mecánica,Sincuenta (sin cuenta)',
          'con la gente del taller, y quien no tiene cuenta dicho');
select is((select (c ->> 'opens')::timestamptz <= now() and (c ->> 'closes')::timestamptz >= now() - interval '2 minutes' from (select public.shop_computer_v1(pg_temp.k(), 'uno') as c) x), true, 'y cuándo abre y cierra hoy');
select is(public.shop_computer_email_v1(pg_temp.k(), 'uno', pg_temp.u('92')), 'turno92@example.invalid', 'el correo con que entra esa persona al poner su clave');
select is(public.shop_computer_email_v1(pg_temp.k(), 'uno', pg_temp.u('93')), null::text, 'no el de alguien de otro taller');
select is(public.shop_computer_email_v1(pg_temp.k(), 'uno', pg_temp.u('94')), null::text, 'ni el de una cuenta que no es del taller');
select throws_ok($$ select public.shop_computer_email_v1(pg_temp.k(), 'otro', pg_temp.u('92')) $$, '42501', 'shop_computer_unknown', 'ni sin el secreto');
select ok(public.shop_computer_v1(pg_temp.k(), 'uno')::text !~ '(@|salary|rut|hour)', 'sin correos, sueldos ni RUT');
select throws_ok($$ select public.shop_sign_in_ask_v1(pg_temp.k(), 'otro', pg_temp.u('92'), pg_temp.h('c')) $$, '42501', 'shop_computer_unknown', 'sin el secreto no se pide una entrada');
select throws_ok($$ select public.shop_sign_in_ask_v1(pg_temp.k(), null, pg_temp.u('92'), pg_temp.h('c')) $$, '42501', 'shop_computer_unknown', 'ni con un secreto vacío');
select throws_ok($$ select public.shop_sign_in_ask_v1(pg_temp.k('2'), 'uno', pg_temp.u('92'), pg_temp.h('c')) $$, '42501', 'shop_computer_unknown', 'ni con el de otro equipo');
select throws_ok($$ select public.shop_clock_v1(pg_temp.k(), 'otro', pg_temp.e('03'), 'in') $$, '42501', 'shop_computer_unknown', 'ni se marca una hora');
reset role;

-- ---------------------------------------------------------------- Pedir una entrada
create temp table pedido (n text primary key, id uuid, number integer);
grant all on pedido to anon, authenticated, service_role;
create function pg_temp.pide(p_n text, p_user text, p_claim text default 'cobro', p_kind text default 'enter') returns text language plpgsql as $$
declare answer jsonb := public.shop_sign_in_ask_v1(pg_temp.k(), 'uno', pg_temp.u(p_user), pg_temp.h(p_claim), p_kind);
begin
  if answer ? 'error' then return answer ->> 'error'; end if;
  insert into pedido values (p_n, (answer ->> 'id')::uuid, (answer ->> 'number')::integer);
  return 'pedido';
end $$;
create function pg_temp.id(p_n text) returns uuid language sql stable as $$ select id from pedido where n = p_n $$;
create function pg_temp.va(p_n text) returns text language sql as $$ select public.shop_sign_in_state_v1(pg_temp.k(), 'uno', pg_temp.id(p_n)) ->> 'state' $$;
create function pg_temp.llave(p_n text default 'a') returns jsonb language sql as $$
  select jsonb_build_object('kind', 'passkey', 'credential_id', 'credencial-de-prueba-' || p_n, 'public_key', encode(sha256(convert_to(p_n, 'utf8')), 'base64'), 'phone', 'iPhone') $$;
create function pg_temp.contesta(p_n text, p_user text, p_number integer, p_key uuid, p_new jsonb default null, p_fresh boolean default false) returns text language sql as $$
  select public.shop_sign_in_answer_v1(pg_temp.id(p_n), pg_temp.u(p_user), p_number, p_key, null, p_new, p_fresh) $$;
create function pg_temp.cobra(p_n text, p_claim text default 'cobro', p_key uuid default pg_temp.k(), p_secret text default 'uno') returns text language sql as $$
  select coalesce(right(public.shop_sign_in_claim_v1(p_key, p_secret, pg_temp.id(p_n), p_claim) ->> 'user_id', 2), 'nada') $$;
create function pg_temp.numero(p_n text) returns integer language sql stable as $$ select number from pedido where n = p_n $$;
create function pg_temp.otro_numero(p_n text) returns integer language sql stable security definer as $$
  select c::integer from public.shop_sign_ins s, unnest(s.choices) c where s.id = pg_temp.id(p_n) and c <> s.number limit 1 $$;
create function pg_temp.llaves(p_user text) returns integer language sql stable security definer as $$
  select count(*)::integer from public.person_phone_keys where user_id = pg_temp.u(p_user) and removed_at is null $$;
create function pg_temp.llave_de(p_user text) returns uuid language sql stable security definer as $$
  select id from public.person_phone_keys where user_id = pg_temp.u(p_user) and removed_at is null order by added_at limit 1 $$;
create function pg_temp.avisos(p_user text) returns text language sql stable security definer as $$
  select string_agg(title || ' (' || body || ')', '; ' order by title) from public.erp_notifications
   where tenant_id = pg_temp.t() and type = 'shop_phone_key_added' and recipient_user_id = pg_temp.u(p_user) $$;
create function pg_temp.equipo() returns uuid language sql stable security definer as $$ select id from public.shop_computers where computer_key = pg_temp.k() and ended_at is null $$;
create function pg_temp.sesion(p_n text) returns boolean language sql stable security definer as $$ select exists (select from auth.sessions where id = pg_temp.s(p_n)) $$;
create function pg_temp.sigue(p_user text) returns boolean language sql stable security definer as $$
  select exists (select from public.shop_computer_people where user_id = pg_temp.u(p_user) and ended_at is null) $$;
-- Corre el reloj de un pedido.
create function pg_temp.pasan(p_n text, p_how_long interval) returns void language sql as $$
  update public.shop_sign_ins set asked_at = asked_at - p_how_long, expires_at = expires_at - p_how_long, moved_at = moved_at - p_how_long where id = pg_temp.id(p_n) $$;
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

set local role anon;
select is(pg_temp.pide('p1', '92'), 'pedido', 'el computador pide la entrada de una persona');
select is(pg_temp.pide('x', '93'), 'no_account', 'no de alguien de otro taller');
select is(pg_temp.pide('x', '94'), 'no_account', 'ni de una cuenta sin perfil');
select is(pg_temp.pide('x', '92', 'cobro', 'confirm'), 'no_account', 'confirmar es sólo de quien está en la pantalla');
select is(pg_temp.va('p1'), 'asked', 'y pregunta en qué va');
select is(public.shop_sign_in_state_v1(pg_temp.k(), 'uno', gen_random_uuid()), null::jsonb, 'un pedido que no existe no contesta');
select throws_ok($$ select public.shop_sign_in_answer_v1(pg_temp.id('p1'), pg_temp.u('92'), pg_temp.numero('p1'), null, null, pg_temp.llave()) $$, '42501', null, 'el computador no puede contestarse solo');
select throws_ok($$ select public.shop_sign_in_claim_v1(pg_temp.k(), 'uno', pg_temp.id('p1'), 'cobro') $$, '42501', null, 'ni cobrar sin la función');
reset role;
select ok((select cardinality(choices) = 3 and number = any (choices) and (select count(distinct c) from unnest(choices) c) = 3
                  and 10 <= all (choices) and 99 >= all (choices) from public.shop_sign_ins where id = pg_temp.id('p1')), 'tres números distintos de dos cifras');

select pg_temp.entra('92');
set local role authenticated;
select is(public.shop_sign_in_v1() ->> 'id', pg_temp.id('p1')::text, 'en su teléfono la está esperando, sin aviso ni enlace');
select is(public.shop_sign_in_v1() ->> 'computer', 'Computador del taller', 'dice qué equipo');
select ok(not public.shop_sign_in_v1() ? 'number' and public.shop_sign_in_v1()::text !~ 'claim|secret', 'no dice cuál es el número');
select is(public.shop_sign_in_v1() -> 'keys', '[]'::jsonb, 'y que ese teléfono todavía no está activado');
select throws_ok($$ select public.shop_sign_in_answer_v1(pg_temp.id('p1'), pg_temp.u('92'), pg_temp.numero('p1'), null, null, pg_temp.llave()) $$, '42501', null, 'la app no puede decir que la firma estaba bien');
select throws_ok($$ select public.shop_sign_in_proof_v1(pg_temp.id('p1'), pg_temp.u('92')) $$, '42501', null, 'ni leer con qué se comprueba');
reset role;
select pg_temp.entra('91');
set local role authenticated;
select is(public.shop_sign_in_v1(pg_temp.id('p1')), null::jsonb, 'a otra persona no le sale, ni con el enlace');
select lives_ok($$ select public.shop_sign_in_refuse_v1(pg_temp.id('p1')) $$, 'ni puede rechazarla');
reset role;
select is((select state from public.shop_sign_ins where id = pg_temp.id('p1')), 'asked', 'sigue esperando');

-- ---------------------------------------------------------------- Contestar
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('p1', '91', pg_temp.numero('p1'), null, pg_temp.llave()), 'expired', 'otra persona no contesta por ella');
select is(pg_temp.cobra('p1'), 'nada', 'sin confirmar no se cobra');
select is(pg_temp.contesta('p1', '92', pg_temp.otro_numero('p1'), null, pg_temp.llave()), 'number', 'un número que no era bota el pedido');
select is(pg_temp.contesta('p1', '92', pg_temp.numero('p1'), null, pg_temp.llave()), 'expired', 'no hay segundo intento, ni con el correcto');
select is(pg_temp.cobra('p1'), 'nada', 'y no se cobra');
select is(pg_temp.llaves('92'), 0, 'un número errado no deja activado ese teléfono');
reset role;
select pg_temp.entra(null);
set local role anon;
select is(public.shop_sign_in_state_v1(pg_temp.k(), 'uno', pg_temp.id('p1')), '{"why": "number", "state": "refused"}'::jsonb, 'el computador dice por qué');

-- La firma que no corresponde.
select is(pg_temp.pide('p2', '92'), 'pedido', 'se puede pedir de nuevo');
reset role;
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('p2', '92', pg_temp.numero('p2'), null), 'proof', 'una firma que no corresponde bota el pedido');
select is(pg_temp.contesta('p2', '92', pg_temp.numero('p2'), null, pg_temp.llave()), 'expired', 'también sin segundo intento');
reset role;

-- El camino bueno: el teléfono se activa y confirma en el mismo toque.
select pg_temp.entra(null);
set local role anon;
select is(pg_temp.pide('p3', '92'), 'pedido', 'otra vez');
reset role;
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('p3', '92', pg_temp.numero('p3'), null, pg_temp.llave()), 'approved', 'el teléfono confirma');
select is(pg_temp.llaves('92'), 1, 'y queda activado');
select is(pg_temp.avisos('92'), 'Tu teléfono quedó listo para entrar (iPhone)', 'a su dueña le llega que ese teléfono puede entrar');
select is(pg_temp.contesta('p3', '92', pg_temp.numero('p3'), pg_temp.llave_de('92')), 'expired', 'no se confirma dos veces');
select is(pg_temp.cobra('p3', 'otro cobro'), 'nada', 'no cobra quien no lo pidió');
select is(pg_temp.cobra('p3', 'cobro', pg_temp.k('2'), 'dos'), 'nada', 'no cobra otro computador');
select is(pg_temp.cobra('p3', 'cobro', pg_temp.k(), 'dos'), 'nada', 'ni uno que dice ser éste sin su secreto');
select is(pg_temp.cobra('p3'), '92', 'cobra el computador que lo pidió');
select is(pg_temp.cobra('p3'), 'nada', 'una sola vez');
reset role;
select is((select state from public.shop_sign_ins where id = pg_temp.id('p3')), 'used', 'queda usado');

-- Con un teléfono activado.
select pg_temp.entra(null);
set local role anon;
select is(pg_temp.pide('p4', '92'), 'pedido', 'al día siguiente');
reset role;
insert into public.person_phone_keys (tenant_id, user_id, kind, credential_id, public_key) values
  (pg_temp.t(), pg_temp.u('91'), 'android', 'credencial-de-la-encargada', sha256('x'::bytea));
select pg_temp.servicio();
set local role service_role;
select is(jsonb_array_length(public.shop_sign_in_proof_v1(pg_temp.id('p4'), pg_temp.u('92')) -> 'keys'), 1, 'la función lee sólo las llaves de esa persona');
select is(public.shop_sign_in_proof_v1(pg_temp.id('p4'), pg_temp.u('91')), null::jsonb, 'y nada si el pedido no es suyo');
select is(pg_temp.contesta('p4', '92', pg_temp.numero('p4'), pg_temp.llave_de('91')), 'no_key', 'el teléfono de otra persona no confirma');
select is(pg_temp.contesta('p4', '92', pg_temp.numero('p4'), null, pg_temp.llave('b')), 'no_key', 'un segundo teléfono no se activa con una sesión olvidada');
select is(pg_temp.llaves('92'), 1, 'sigue uno');
select is(pg_temp.contesta('p4', '92', pg_temp.numero('p4'), pg_temp.llave_de('92')), 'approved', 'el suyo sí confirma');
reset role;
select pg_temp.pasan('p4', '61 seconds');
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.cobra('p4'), 'nada', 'confirmado y sin cobrar, vence al minuto');
reset role;
select pg_temp.entra(null);
set local role anon;
select is(pg_temp.pide('p5', '92'), 'pedido', 'y se pide otra');
reset role;
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('p5', '92', pg_temp.numero('p5'), null, pg_temp.llave('b'), true), 'approved', 'el segundo teléfono se activa si acaba de entrar con su clave');
select is(pg_temp.llaves('92'), 2, 'y quedan los dos');
reset role;
select is(pg_temp.avisos('92'), 'Otro teléfono puede entrar con tu cuenta (iPhone); Tu teléfono quedó listo para entrar (iPhone)',
          'a su dueña le llega que otro teléfono puede entrar');
select is(pg_temp.avisos('91'), null::text, 'y a nadie más');

-- Vence al minuto de que la pantalla deja de esperar, y a los diez minutos en todo caso.
create function pg_temp.todo_pasa(p_how_long interval) returns void language sql as $$
  update public.shop_sign_ins set asked_at = asked_at - p_how_long, expires_at = expires_at - p_how_long, moved_at = moved_at - p_how_long $$;
create function pg_temp.le_quedan(p_n text) returns integer language sql as $$
  select round(extract(epoch from expires_at - clock_timestamp()))::integer from public.shop_sign_ins where id = pg_temp.id(p_n) $$;
select pg_temp.todo_pasa('30 minutes');
select pg_temp.entra(null);
set local role anon;
select is(pg_temp.pide('v1', '92'), 'pedido', 'pide');
reset role;
select pg_temp.pasan('v1', '45 seconds');
set local role anon;
select is(pg_temp.va('v1'), 'asked', 'a los 45 segundos la pantalla sigue esperando');
reset role;
select ok(pg_temp.le_quedan('v1') between 55 and 60, 'y por eso le queda otro minuto');
select pg_temp.pasan('v1', '61 seconds');
set local role anon;
select is(pg_temp.va('v1'), 'expired', 'si dejó de preguntar, venció');
reset role;
select is((select expires_at < clock_timestamp() from public.shop_sign_ins where id = pg_temp.id('v1')), true, 'y preguntar no lo revive');
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('v1', '92', pg_temp.numero('v1'), pg_temp.llave_de('92')), 'expired', 'vencido no se confirma');
reset role;
select pg_temp.entra(null);
set local role anon;
select is(pg_temp.pide('v2', '92'), 'pedido', 'pide');
reset role;
update public.shop_sign_ins set asked_at = clock_timestamp() - interval '9 minutes 40 seconds', expires_at = clock_timestamp() + interval '5 seconds' where id = pg_temp.id('v2');
set local role anon;
select is(pg_temp.va('v2'), 'asked', 'cerca de los diez minutos');
reset role;
select ok(pg_temp.le_quedan('v2') between 15 and 21, 'no pasa de los diez en total');

-- «No fui yo», y pedir sin parar.
select pg_temp.todo_pasa('30 minutes');
select pg_temp.entra(null);
set local role anon;
select is(pg_temp.pide('n1', '92'), 'pedido', 'pide');
select is(pg_temp.pide('n2', '92'), 'pedido', 'pedir de nuevo');
select is(pg_temp.va('n1'), 'expired', 'reemplaza al anterior');
reset role;
select pg_temp.entra('92');
set local role authenticated;
select lives_ok($$ select public.shop_sign_in_refuse_v1(pg_temp.id('n2')) $$, '«No fui yo»');
reset role;
select pg_temp.entra(null);
set local role anon;
select is(public.shop_sign_in_state_v1(pg_temp.k(), 'uno', pg_temp.id('n2')), '{"why": "person", "state": "refused"}'::jsonb, 'el computador lo sabe');
select is(pg_temp.pide('n3', '92'), 'refused', 'y no le vuelve a pedir por un rato');
select is(pg_temp.pide('n3', '91'), 'pedido', 'a otra persona sí');
reset role;
select pg_temp.todo_pasa('6 minutes');
set local role anon;
select is(pg_temp.pide('n4', '92'), 'pedido', 'después de cinco minutos, sí');
select is((select string_agg(pg_temp.pide('r' || n, '92'), ',') from generate_series(1, 4) n), 'pedido,pedido,pedido,too_many', 'no más de seis veces en diez minutos');
reset role;
select pg_temp.todo_pasa('30 minutes');

-- ---------------------------------------------------------------- Quedar en la pantalla
-- Pide, confirma y cobra, todo junto.
create function pg_temp.entrada(p_n text, p_user text) returns uuid language plpgsql as $$
begin
  perform pg_temp.pide(p_n, p_user);
  update public.shop_sign_ins set state = 'approved', moved_at = clock_timestamp() where id = pg_temp.id(p_n);
  update public.shop_sign_ins set state = 'used' where id = pg_temp.id(p_n);
  return pg_temp.id(p_n);
end $$;
create function pg_temp.queda(p_how text, p_n text default null) returns jsonb language sql as $$ select public.shop_computer_entered_v1(pg_temp.k(), 'uno', p_how, pg_temp.id(p_n)) $$;
create function pg_temp.se_abre() returns boolean language sql as $$ select (public.shop_computer_v1(pg_temp.k(), 'uno') ->> 'keeps')::boolean $$;
create function pg_temp.pantalla() returns text language sql as $$
  select coalesce(c -> 'person' ->> 'name', '-') || case when (c ->> 'mine')::boolean then '' else ' (otra sesión)' end
         || case when jsonb_typeof(c -> 'closed') = 'object' then ' cerrado' else '' end || ' [' || coalesce((select string_agg(p ->> 'name', ',' order by p ->> 'name') from jsonb_array_elements(c -> 'people') p), '') || ']'
    from (select public.shop_computer_v1(pg_temp.k(), 'uno') as c) x $$;
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

select pg_temp.entra('92', '82');
set local role authenticated;
select throws_ok($$ select pg_temp.queda('phone', 'p1') $$, '42501', 'shop_computer_not_confirmed', 'sin haberse confirmado no queda en la pantalla');
select throws_ok($$ select pg_temp.queda('phone') $$, '42501', 'shop_computer_not_confirmed', 'ni diciendo que sí');
select throws_ok($$ select pg_temp.queda('touch') $$, '42501', 'shop_computer_not_confirmed', 'un toque no sirve a quien no ha entrado hoy');
select throws_ok($$ select pg_temp.queda('password') $$, '42501', 'shop_computer_not_confirmed', 'ni decir que fue con clave');
select throws_ok($$ select pg_temp.queda('porque sí') $$, '42501', 'shop_computer_not_confirmed', 'ni otra cosa');
select throws_ok($$ select public.shop_computer_entered_v1(pg_temp.k(), 'otro', 'phone', pg_temp.id('p3')) $$, '42501', 'shop_computer_unknown', 'ni desde un equipo sin el secreto');
reset role;
select pg_temp.entra('92', '82', pg_temp.con_clave('11 minutes'));
set local role authenticated;
select throws_ok($$ select pg_temp.queda('password') $$, '42501', 'shop_computer_not_confirmed', 'una clave de hace rato tampoco');
reset role;
select pg_temp.entrada('e1', '92');
select pg_temp.entra('91', '81');
set local role authenticated;
select throws_ok($$ select pg_temp.queda('phone', 'e1') $$, '42501', 'shop_computer_not_confirmed', 'la entrada de una persona no le sirve a otra');
reset role;
select pg_temp.entra('92', '82');
set local role authenticated;
select is(pg_temp.queda('phone', 'e1') -> 'person' ->> 'how', 'phone', 'con la suya, queda');
select is(pg_temp.pantalla(), 'Mecánica [Mecánica]', 'el computador está con su cuenta');
reset role;
select pg_temp.entra('92');
set local role authenticated;
select is(pg_temp.pantalla(), 'Mecánica (otra sesión) [Mecánica]', 'la sesión de su teléfono no es la del computador');
select throws_ok($$ select pg_temp.queda('touch') $$, '42501', 'shop_computer_not_confirmed', 'ni sirve para volver con un toque');
reset role;
update public.shop_sign_ins set moved_at = moved_at - interval '4 minutes' where id = pg_temp.id('e1');
select pg_temp.entra('92', '83');
set local role authenticated;
select throws_ok($$ select pg_temp.queda('phone', 'e1') $$, '42501', 'shop_computer_not_confirmed', 'una entrada vieja no abre otra sesión');
reset role;

-- La otra persona, con su clave. Los dos quedan a un toque.
select pg_temp.entra('91', '81', pg_temp.con_clave());
set local role authenticated;
select is(pg_temp.queda('password') -> 'person' ->> 'name', 'Encargada', 'con la clave se entra siempre');
select is(pg_temp.pantalla(), 'Encargada [Encargada,Mecánica]', 'quedan los dos');
reset role;
select pg_temp.entra('92', '82');
set local role authenticated;
select ok(not (pg_temp.queda('touch') -> 'person') ? 'confirmed_at', 'volver con un toque no confirma quién es');
select is(pg_temp.pantalla(), 'Mecánica [Encargada,Mecánica]', 'y cambia');
reset role;
select is((select string_agg(what || coalesce(' ' || how, ''), ',' order by id) from public.shop_computer_events where what = 'entered' and tenant_id = pg_temp.t()),
          'entered phone,entered password,entered touch', 'queda anotado quién entró y cómo');

-- Confirmar para lo delicado.
set local role authenticated;
select is(pg_temp.pide('c1', '92', 'cobro', 'confirm'), 'pedido', 'quien está en la pantalla pide confirmar');
reset role;
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('c1', '92', pg_temp.numero('c1'), pg_temp.llave_de('92')), 'approved', 'su teléfono confirma');
select is(pg_temp.cobra('c1'), 'nada', 'confirmar no abre una sesión');
reset role;
select pg_temp.entra('92', '82');
set local role authenticated;
select throws_ok($$ select public.shop_computer_confirmed_v1(pg_temp.k(), 'uno', pg_temp.id('c1'), 'otro cobro') $$, '42501', 'shop_computer_not_confirmed', 'sólo el equipo que lo pidió');
select ok(public.shop_computer_confirmed_v1(pg_temp.k(), 'uno', pg_temp.id('c1'), 'cobro') -> 'person' ? 'confirmed_at', 'y queda confirmada');
select throws_ok($$ select public.shop_computer_confirmed_v1(pg_temp.k(), 'uno', pg_temp.id('c1'), 'cobro') $$, '42501', 'shop_computer_not_confirmed', 'una vez');
reset role;

-- ---------------------------------------------------------------- Marcar la salida
-- Quien no está en la pantalla: deja de estar a un toque, y su sesión en este equipo se cierra. La de su teléfono, no.
select pg_temp.entra(null);
set local role anon;
select ok((public.shop_clock_v1(pg_temp.k(), 'uno', pg_temp.e('01'), 'out') ->> 'new')::boolean, 'el reloj de este equipo marca con la cuenta que esté, o sin ninguna');
select throws_ok($$ select public.shop_clock_v1(pg_temp.k(), 'uno', pg_temp.e('04'), 'in') $$, '42501', 'staff_clock_forbidden', 'no a alguien de otro taller');
select is((public.shop_clock_v1(pg_temp.k(), 'uno', pg_temp.e('03'), 'in') ->> 'way'), 'in', 'y a quien no tiene cuenta');
reset role;
select ok(not pg_temp.sigue('91'), 'quien marcó su salida ya no está a un toque');
select ok(not pg_temp.sesion('81'), 'su sesión en este computador se cerró');
select ok(pg_temp.sesion('91'), 'la de su teléfono sigue');
select pg_temp.entra('91', '81');
set local role authenticated;
select throws_ok($$ select pg_temp.queda('touch') $$, '42501', 'shop_computer_not_confirmed', 'y un toque ya no la abre');
reset role;

-- Quien sí está en la pantalla: el computador termina primero, y se cierra cuando entra otra persona.
select pg_temp.entra('92', '82');
set local role authenticated;
select ok(public.shop_clock_v1(pg_temp.k(), 'uno', pg_temp.e('02'), 'out') -> 'computer' -> 'person' ? 'left', 'marca su salida y el computador lo sabe');
select throws_ok($$ select pg_temp.queda('touch') $$, '42501', 'shop_computer_not_confirmed', 'y con un toque no se queda, aunque siga en la pantalla');
reset role;
select ok(pg_temp.sesion('82'), 'mientras tanto puede dejar lo pendiente');
select pg_temp.entrada('e2', '91');
insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (pg_temp.s('84'), pg_temp.u('91'), now(), now(), 'aal1');
select pg_temp.entra('91', '84');
set local role authenticated;
select is(pg_temp.queda('phone', 'e2') -> 'person' ->> 'name', 'Encargada', 'entra quien sigue');
select is(pg_temp.pantalla(), 'Encargada [Encargada]', 'y queda sola');
reset role;
select ok(not pg_temp.sesion('82'), 'la sesión de quien se fue se cerró al entrar otra');
select ok(pg_temp.sesion('92'), 'la de su teléfono no');

-- ---------------------------------------------------------------- Cerrar, y abrir como quedó
set local role authenticated;
select throws_ok($$ select pg_temp.queda('kept') $$, '42501', 'shop_computer_not_confirmed', 'abierto no hay nada que abrir como quedó');
select is(jsonb_typeof(public.shop_computer_close_v1(pg_temp.k(), 'uno') -> 'closed'), 'object', 'se cierra');
reset role;
delete from public.shop_sign_ins where tenant_id = pg_temp.t();
set local role authenticated;
select throws_ok($$ select pg_temp.queda('kept') $$, '42501', 'shop_computer_not_confirmed', 'sin haber intentado con el teléfono, no');
select is(pg_temp.se_abre(), false, 'ni se ofrece');
select is(pg_temp.pide('k1', '91'), 'pedido', 'se intenta');
select is(pg_temp.se_abre(), true, 'y ahí se ofrece');
reset role;
-- Abre dentro de diez horas, o cerró hace diez: a esta hora no hay nadie.
select pg_temp.horario(to_char(z.h, 'HH24MI'), to_char(z.h + interval '30 minutes', 'HH24MI'))
  from (select case when extract(hour from now() at time zone 'America/Santiago') < 12 then time '22:00' else time '02:00' end as h) z;
set local role authenticated;
select throws_ok($$ select pg_temp.queda('kept') $$, '42501', 'shop_computer_not_confirmed', 'con el taller cerrado, no');
select is(pg_temp.se_abre(), false, 'ni se ofrece');
reset role;
select pg_temp.horario('0000', '2359');
select pg_temp.entra('92', '83');
set local role authenticated;
select throws_ok($$ select pg_temp.queda('kept') $$, '42501', 'shop_computer_not_confirmed', 'otra persona no puede abrir la que quedó');
select is(pg_temp.se_abre(), false, 'ni se le ofrece');
reset role;
select pg_temp.entra('91', '84');
set local role authenticated;
select is(pg_temp.queda('kept') -> 'person' ->> 'how', 'kept', 'en horario y después de intentar, se abre como quedó');
reset role;
select is((select count(*)::integer from public.erp_notifications where tenant_id = pg_temp.t() and type = 'shop_computer_kept' and recipient_user_id = pg_temp.u('91')), 1,
          'y a su dueña le llega un aviso');

-- Termina el día: a la mañana siguiente pide quién es, y nadie vuelve con un toque.
update public.shop_computer_people set until = now() - interval '1 hour' where ended_at is null;
set local role authenticated;
select is(pg_temp.pantalla(), 'Encargada cerrado []', 'con la sesión de ayer, la pantalla de entrada');
select throws_ok($$ select pg_temp.queda('touch') $$, '42501', 'shop_computer_not_confirmed', 'la de ayer no vuelve con un toque');
reset role;

-- Irse sin marcar: su sesión aquí se cierra y el computador queda cerrado.
select pg_temp.entra('91', '84', pg_temp.con_clave());
set local role authenticated;
select is(pg_temp.queda('password') ->> 'mine', 'true', 'entra con su clave');
select is(public.shop_computer_out_v1(pg_temp.k(), 'uno', pg_temp.u('91')) -> 'person', 'null'::jsonb, 'y se va');
select throws_ok($$ select pg_temp.queda('kept') $$, '42501', 'shop_computer_not_confirmed', 'después de irse nadie abre como quedó');
reset role;
select ok(not pg_temp.sesion('84'), 'su sesión aquí se cerró');

-- ---------------------------------------------------------------- Quién está frente al computador (20261231160000)
select is(public.shop_day_ends_internal(pg_temp.t(), '2026-12-29 23:30-03'), '2026-12-30 04:00-03'::timestamptz, 'el día termina a las cuatro de la mañana');
select is(public.shop_day_ends_internal(pg_temp.t(), '2026-12-30 01:30-03'), '2026-12-30 04:00-03'::timestamptz, 'también si se trabaja pasada la medianoche');
delete from public.attendances where tenant_id = pg_temp.t();
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.e('01'), now() - interval '2 days', now() - interval '47 hours', 'completed'),
  (pg_temp.t(), pg_temp.e('02'), now() - interval '2 days', now() - interval '47 hours', 'completed'),
  (pg_temp.t(), pg_temp.e('02'), now() - interval '1 hour', null, 'ongoing');
create function pg_temp.frente(p_user text) returns text language sql as $$
  select coalesce(p -> 'person' ->> 'name', '?') || case when (p ->> 'sure')::boolean then ' seguro' else '' end || case when (p ->> 'away')::boolean then ' fuera' else '' end
    from (select public.shop_person_at_internal(pg_temp.t(), pg_temp.u(p_user), clock_timestamp()) as p) x $$;
select is(pg_temp.frente('91'), 'Mecánica Ejemplo fuera', 'sin entrar por aquí, se supone por la asistencia, como antes');
select pg_temp.entrada('f1', '91');
insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (pg_temp.s('85'), pg_temp.u('91'), now(), now(), 'aal1');
select pg_temp.entra('91', '85');
select ok(not (pg_temp.queda('phone', 'f1') -> 'person') ? 'away', 'entra con su teléfono y se le olvida marcar la entrada');
select is(pg_temp.frente('91'), 'Encargada Ejemplo seguro', 'es ella, y es seguro');
select ok(not (public.shop_computer_v1(pg_temp.k(), 'uno') -> 'person') ? 'away', 'y no se le dice que esa cuenta es de otra persona');
select ok(pg_temp.queda('touch') is not null, 'vuelve con un toque');
select is(pg_temp.frente('91'), 'Encargada Ejemplo seguro', 'con una sola persona adentro sigue seguro');
insert into public.attendances (tenant_id, employee_id, check_in, status) values (pg_temp.t(), pg_temp.e('01'), now() - interval '30 minutes', 'ongoing');
select is(pg_temp.frente('91'), 'Encargada Ejemplo', 'con un toque y dos adentro, es ella sin seguridad');
select ok(public.shop_computer_close_v1(pg_temp.k(), 'uno') is not null, 'se cierra el computador');
select is(public.shop_account_entered_internal(pg_temp.t(), pg_temp.u('91'), pg_temp.e('01'), now() + interval '1 minute'), null::text, 'cerrado ya no hay nadie');

-- ---------------------------------------------------------------- Configuración
select pg_temp.entra('92');
set local role authenticated;
select is(public.shop_computers_v1() -> 'computers', '[]'::jsonb, 'un mecánico no ve los equipos');
select is((select count(*)::integer from jsonb_array_elements(public.shop_computers_v1() -> 'phones') p where not (p ->> 'mine')::boolean), 0, 'y sólo sus teléfonos');
select throws_ok(format($$ select public.person_phone_key_remove_v1(%L) $$, pg_temp.llave_de('91')), 'P0002', 'phone_key_not_found', 'no saca el de otra persona');
select throws_ok($$ select public.shop_computer_remove_v1(gen_random_uuid()) $$, '42501', 'shop_computer_forbidden', 'ni un equipo');
select throws_ok(format($$ select public.shop_computer_name_v1(%L, 'Otro') $$, pg_temp.equipo()), '42501', 'shop_computer_forbidden', 'ni le cambia el nombre');
select lives_ok($$ select public.person_phone_key_remove_v1(pg_temp.llave_de('92')) $$, 'saca el suyo');
reset role;
select is(pg_temp.llaves('92'), 1, 'y le queda el otro');
select pg_temp.entra('93');
set local role authenticated;
select throws_ok(format($$ select public.person_phone_key_remove_v1(%L) $$, pg_temp.llave_de('92')), 'P0002', 'phone_key_not_found', 'otro taller no saca nada de éste');
select throws_ok(format($$ select public.shop_computer_remove_v1(%L) $$, pg_temp.equipo()), 'P0002', 'shop_computer_unknown', 'ni un equipo');
select throws_ok(format($$ select public.shop_computer_name_v1(%L, 'Otro') $$, pg_temp.equipo()), 'P0002', 'shop_computer_unknown', 'ni lo nombra');
reset role;
select pg_temp.entrada('z1', '92');
insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (pg_temp.s('86'), pg_temp.u('92'), now(), now(), 'aal1');
select pg_temp.entra('92', '86');
select ok(pg_temp.queda('phone', 'z1') is not null, 'queda la mecánica en la pantalla');
select pg_temp.entra('91');
set local role authenticated;
select is(public.shop_computers_v1() -> 'computers' -> 0 ->> 'person', 'Mecánica', 'quien maneja al equipo ve quién está en cada computador');
select is((select count(*)::integer from jsonb_array_elements(public.shop_computers_v1() -> 'phones')), 2, 'y los teléfonos de todos');
select ok(public.shop_computers_v1()::text !~ 'credencial-de-prueba', 'sin la llave de otra persona');
select lives_ok($$ select public.person_phone_key_remove_v1(pg_temp.llave_de('92')) $$, 'saca el teléfono de otra persona');
select lives_ok($$ select public.shop_computer_name_v1(pg_temp.equipo(), '  Mac   del mesón ') $$, 'le pone nombre al equipo');
select is(public.shop_computers_v1() -> 'computers' -> 0 ->> 'name', 'Mac del mesón', 'y queda');
select throws_ok(format($$ select public.shop_computer_name_v1(%L, ' ') $$, pg_temp.equipo()), '22023', 'shop_computer_name', 'no lo deja sin nombre');
select lives_ok($$ select public.shop_computer_remove_v1(pg_temp.equipo()) $$, 'y lo saca');
select is(public.shop_computer_v1(pg_temp.k(), 'uno'), '{"mode": "on", "shop": false}'::jsonb, 'que vuelve a funcionar como siempre');
select throws_ok($$ select public.shop_sign_in_ask_v1(pg_temp.k(), 'uno', pg_temp.u('92'), pg_temp.h('c')) $$, '42501', 'shop_computer_unknown', 'y ya no pide entradas');
select ok(public.shop_computer_add_v1(pg_temp.k(), null, pg_temp.h('nuevo')) is not null, 'se puede marcar de nuevo, con otro secreto');
reset role;

-- Una cuenta que se cierra entre que confirma y se cobra.
create function pg_temp.pide_nuevo(p_n text, p_user text) returns void language plpgsql as $$
declare answer jsonb := public.shop_sign_in_ask_v1(pg_temp.k(), 'nuevo', pg_temp.u(p_user), pg_temp.h('cobro'));
begin insert into pedido values (p_n, (answer ->> 'id')::uuid, (answer ->> 'number')::integer); end $$;
select pg_temp.pide_nuevo('i1', '92');
select pg_temp.servicio();
set local role service_role;
select is(pg_temp.contesta('i1', '92', pg_temp.numero('i1'), null, pg_temp.llave('c')), 'approved', 'confirma');
reset role;
update public.user_profiles set is_active = false where user_id = pg_temp.u('92');
set local role service_role;
select is(pg_temp.cobra('i1', 'cobro', pg_temp.k(), 'nuevo'), 'nada', 'y si su cuenta se cerró en ese momento, no entra');
reset role;
update public.user_profiles set is_active = true where user_id = pg_temp.u('92');
update public.company_settings set value = 'off' where tenant_id = pg_temp.t() and key = 'shift_session_mode';
set local role service_role;
select is(pg_temp.cobra('i1', 'cobro', pg_temp.k(), 'nuevo'), 'nada', 'ni con el interruptor recién apagado');
reset role;
select pg_temp.entra('91');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k(), 'nuevo'), '{"mode": "off"}'::jsonb, 'apagado, todo vuelve a como era');
reset role;

-- Marcar la salida sin el computador del taller sigue siendo sólo eso.
select lives_ok($$ update public.attendances set check_out = now() where employee_id = pg_temp.e('02') and check_out is null $$, 'una salida se marca igual');

-- ---------------------------------------------------------------- Quién puede llamar qué
select is((select string_agg(proname, ',' order by proname) from pg_proc
            where pronamespace = 'public'::regnamespace and proname ~ '^(shop_(computer|sign_in|clock|crew|account|person_left|day_ends|first_name|open_around)|person_phone|shift_session)' and has_function_privilege('anon', oid, 'execute')),
          'shop_clock_v1,shop_computer_close_v1,shop_computer_email_v1,shop_computer_out_v1,shop_computer_v1,shop_sign_in_ask_v1,shop_sign_in_state_v1', 'sin sesión, sólo las que piden el secreto del equipo');
select is((select string_agg(proname, ',' order by proname) from pg_proc
            where pronamespace = 'public'::regnamespace and proname ~ '^(shop_(computer|sign_in|clock|crew|account|person_left|day_ends|first_name|open_around)|person_phone|shift_session)' and proname !~ '_v1$'
              and (has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('service_role', oid, 'execute'))), null, 'ninguna de adentro se llama desde afuera');
select is((select string_agg(proname, ',' order by proname) from pg_proc
            where pronamespace = 'public'::regnamespace and proname in ('shop_sign_in_proof_v1', 'shop_sign_in_answer_v1', 'shop_sign_in_claim_v1', 'shop_sign_in_push_v1', 'shop_sign_in_rang_v1')
              and has_function_privilege('authenticated', oid, 'execute')), null, 'las de la función del servidor, sólo ella');
select is((select count(*)::integer from unnest(array['shop_computers', 'person_phone_keys', 'shop_sign_ins', 'shop_computer_people', 'shop_computer_events']) t, unnest(array['anon', 'authenticated', 'service_role']) r
            where has_table_privilege(r, 'public.' || t, 'select, insert, update, delete')), 0, 'las tablas no se leen ni se escriben desde la app');

select * from finish();
rollback;
