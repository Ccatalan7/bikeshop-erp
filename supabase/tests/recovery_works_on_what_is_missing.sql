-- R-146 (20261220094105): la recuperación arma entera sólo la fila que falta, y de todas sigue
-- revisando lo mismo. Pasa igual con el motor de antes. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.
begin;
select no_plan();

create function pg_temp.k(n integer) returns uuid language sql immutable as
$$ select ('ffbd0147-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, is_active) values
  (pg_temp.k(1), 'Taller Que Recupera', true), (pg_temp.k(2), 'Taller Vecino', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.k(11), 'authenticated', 'authenticated', 'recupera@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.k(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.k(11), pg_temp.k(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name) values
  (pg_temp.k(31), pg_temp.k(1), 'Persona Uno'), (pg_temp.k(32), pg_temp.k(1), 'Persona Dos'),
  (pg_temp.k(33), pg_temp.k(1), 'Persona Tres'), (pg_temp.k(39), pg_temp.k(2), 'Persona Vecina');

create temp table guardado as
  select jsonb_agg(to_jsonb(c) order by c.id) as filas from public.customers c where c.tenant_id = pg_temp.k(1);
create function pg_temp.respaldo(n integer, p_customers jsonb) returns void language sql as $$
  insert into public.database_backups (id, tenant_id, backup_name, backup_type, status, backup_data)
  values (pg_temp.k(n), pg_temp.k(1), 'Caso ' || n, 'manual', 'completed', jsonb_build_object('customers', p_customers));
$$;
create function pg_temp.una(n integer) returns jsonb language sql as $$ select filas -> n from guardado $$;
select pg_temp.respaldo(70, filas) from guardado;
select pg_temp.respaldo(71, filas || jsonb_build_array(pg_temp.una(0))) from guardado;
select pg_temp.respaldo(72, filas || jsonb_build_array(pg_temp.una(0) || jsonb_build_object('id', pg_temp.k(39), 'tenant_id', pg_temp.k(2)))) from guardado;
select pg_temp.respaldo(73, filas || jsonb_build_array(pg_temp.una(0) || jsonb_build_object('id', pg_temp.k(39)))) from guardado;
select pg_temp.respaldo(74, jsonb_build_array(pg_temp.una(0) || '{"campo_que_no_existe": 1}'));
select pg_temp.respaldo(75, filas || '["una fila que no es una fila"]') from guardado;
select pg_temp.respaldo(76, jsonb_build_array(pg_temp.una(0) - 'id'));
select pg_temp.respaldo(77, jsonb_build_array(pg_temp.una(0) - 'tenant_id'));

-- Después del respaldo: uno se corrige y otro se borra.
update public.customers set name = 'Persona Uno Corregida' where id = pg_temp.k(31);
delete from public.customers where id = pg_temp.k(32);

select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.k(11), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.k(11)::text, true);
select set_config('request.jwt.claim.role', 'authenticated', true);
create temp table salida (n integer primary key, r jsonb);
grant all on salida to authenticated;
set local role authenticated;
insert into salida select n, public.restore_backup_merge_preflight(pg_temp.k(n), pg_temp.k(1)) from generate_series(70, 77) n;
insert into salida values (80, public.restore_backup_merge(pg_temp.k(70), pg_temp.k(1)));
insert into salida values (81, public.restore_backup_merge(pg_temp.k(70), pg_temp.k(1)));
reset role;

select is((select concat_ws(' / ', r ->> 'can_restore', r ->> 'changed_rows', r ->> 'existing_rows') from salida where n = 70),
  'true / 1 / 2', 'cuenta la que falta y las dos que ya están');
select is((select string_agg(n || ' ' || (r #>> '{refusal,code}'), ', ' order by n) from salida where n between 71 and 77),
  '71 duplicate_identity, 72 other_tenant_row, 73 other_tenant_identity, 74 unknown_column, 75 invalid_data, 76 invalid_data, 77 invalid_data',
  'una fila dañada, repetida o de otro taller frena todo aunque exista hoy');
select is((select concat_ws(' / ', r ->> 'success', r ->> 'changed_rows', r ->> 'existing_rows') from salida where n = 80), 'true / 1 / 2', 'recupera sólo la que falta');
select is((select to_jsonb(c) from public.customers c where c.id = pg_temp.k(32)), pg_temp.una(1), 'vuelve campo por campo como se guardó');
select is((select string_agg(c.name, ', ' order by c.id) from public.customers c where c.tenant_id = pg_temp.k(1)),
  'Persona Uno Corregida, Persona Dos, Persona Tres', 'y la corregida después del respaldo queda como está');
select is((select concat_ws(' / ', r ->> 'success', r ->> 'changed_rows', r ->> 'existing_rows') from salida where n = 81), 'true / 0 / 3', 'otra vez no cambia nada');
select * from finish();
rollback;
