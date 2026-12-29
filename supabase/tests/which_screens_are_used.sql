-- Qué pantallas se abren (20261231300000). Datos sintéticos, con rollback.
--   * Suma lo del día por cuenta y pantalla; lo que no calza se ignora sin fallar.
--   * Un cliente del portal, alguien de otro taller o nadie no cuentan nada.
--   * La tabla no la lee nadie desde afuera.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'b3000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('b3000000-0000-4000-8000-0000000' || lpad(n, 5, '0'))::uuid $$;
create function pg_temp.cuenta(p_user uuid, p_opens jsonb) returns integer language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
          set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
  return public.note_screen_opens_v1(p_opens);
end $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.t(), 'Taller Pantallas', 'pantallas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i(n), 'authenticated', 'authenticated', 'persona-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array['91', '92']) n;
delete from public.user_profiles where user_id in (pg_temp.i('91'), pg_temp.i('92'));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.i('91'), pg_temp.t(), 'admin', '{}', true);

select is(pg_temp.cuenta(pg_temp.i('91'), '{"/taller/pegas": 3, "/taller/pegas/:id": 2, "panel:quicksale": 1}'), 3, 'cuenta tres pantallas');
select is(pg_temp.cuenta(pg_temp.i('91'), '{"/taller/pegas": 4}'), 1, 'y suma lo que llega después');
select is((select opens from public.screen_opens where tenant_id = pg_temp.t() and screen = '/taller/pegas'), 7, 'en la misma línea del día');
select is(pg_temp.cuenta(pg_temp.i('91'), '{"/Clientes?q=marta": 1, "/x y": 1, "/ventas": -2, "/gastos": "muchas", "/caja": 0}'), 0,
          'una dirección con consulta o una cuenta que no es cuenta no entran');
select is(pg_temp.cuenta(pg_temp.i('91'), '{"/pos": 99999}'), 1, 'una cuenta disparatada entra');
select is((select opens from public.screen_opens where tenant_id = pg_temp.t() and screen = '/pos'), 500, 'recortada');
select is(pg_temp.cuenta(pg_temp.i('91'), '[1, 2]'), 0, 'algo que no es una cuenta por pantalla no falla');
select is(pg_temp.cuenta(pg_temp.i('91'), null), 0, 'ni la nada');
select is(pg_temp.cuenta(pg_temp.i('92'), '{"/taller/pegas": 1}'), 0, 'quien no es del equipo no cuenta');
select is(pg_temp.cuenta(null, '{"/taller/pegas": 1}'), 0, 'ni quien no ha entrado');
select is((select count(distinct user_id)::integer from public.screen_opens where tenant_id = pg_temp.t()), 1, 'queda sólo lo de la persona del taller');
select ok(not has_table_privilege('authenticated', 'public.screen_opens', 'select, insert, update, delete')
          and not has_table_privilege('anon', 'public.screen_opens', 'select'), 'la tabla no se lee ni se escribe desde afuera');
select * from finish();
rollback;
