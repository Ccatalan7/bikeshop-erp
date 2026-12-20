-- R-146 (20261220092417): un respaldo se guarda una tabla por fila, para que la base nunca tenga
-- el taller entero en memoria. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.
begin;
select no_plan();

create function pg_temp.k(n integer) returns uuid language sql immutable as
$$ select ('ffbd0146-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', pg_temp.k(n)::text, true),
         set_config('request.jwt.claim.role', 'authenticated', true);
$$;
create temp table salida (que text primary key, r jsonb);
grant all on salida to authenticated;
create function pg_temp.r(text) returns jsonb language sql as $$ select r from salida where que = $1 $$;
create function pg_temp.respaldo(text) returns uuid language sql as $$ select (pg_temp.r($1) ->> 'backup_id')::uuid $$;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, is_active) values
  (pg_temp.k(1), 'Taller Por Partes', true), (pg_temp.k(2), 'Taller Vecino', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'partes-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12, 21]) n;
delete from public.user_profiles where user_id in (pg_temp.k(11), pg_temp.k(12), pg_temp.k(21));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.k(11), pg_temp.k(1), 'admin', '{}', true),
  (pg_temp.k(12), pg_temp.k(1), 'mechanic', '{}', true),
  (pg_temp.k(21), pg_temp.k(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name) values
  (pg_temp.k(31), pg_temp.k(1), 'Persona Uno'), (pg_temp.k(32), pg_temp.k(1), 'Persona Dos'), (pg_temp.k(33), pg_temp.k(2), 'Persona Vecina');
insert into public.suppliers (id, tenant_id, name) values (pg_temp.k(41), pg_temp.k(1), 'Proveedor Inventado');

select pg_temp.soy(11);
set local role authenticated;
insert into salida select 'nuevo', public.create_backup(pg_temp.k(1), 'Por partes', 'manual', null);
reset role;

-- 1. Una fila por tabla, y nada del taller en el dato único.
select is((select string_agg(x.table_name, ', ' order by x.table_name) from (
    (select s.table_name from public.workshop_backup_scope_internal() s
     except select part.table_name from public.database_backup_parts part where part.backup_id = pg_temp.respaldo('nuevo'))
    union all
    (select part.table_name from public.database_backup_parts part where part.backup_id = pg_temp.respaldo('nuevo')
     except select s.table_name from public.workshop_backup_scope_internal() s)) x), null, 'cada tabla del respaldo tiene su parte, y ninguna otra');
select is((select b.backup_data from public.database_backups b where b.id = pg_temp.respaldo('nuevo')),
  '{"por_partes": "database_backup_parts"}'::jsonb, 'el dato único sólo dice dónde está el contenido');
select ok((select (b.summary ->> 'customers')::integer = 2 and (b.summary ->> 'suppliers')::integer = 1 and (b.summary ->> 'bikes')::integer = 0
      and b.backup_size_bytes = (select sum(octet_length(part.content::text)) from public.database_backup_parts part where part.backup_id = b.id)
    from public.database_backups b where b.id = pg_temp.respaldo('nuevo')), 'el resumen cuenta las filas y el tamaño suma las partes');
select ok(to_regprocedure('public.capture_workshop_backup_internal(uuid)') is null
    and to_regprocedure('public.workshop_restore_run_internal(jsonb,uuid)') is null
    and (select p.provolatile = 's' from pg_proc p where p.oid = 'public.workshop_backup_rows_internal(uuid,text)'::regprocedure),
  'nadie junta el taller entero, y todas las tablas salen de la misma foto');

-- 2. Las claves del portal de un proveedor nunca entran.
select ok(not exists (select from public.database_backup_parts part cross join lateral jsonb_array_elements(part.content) fila
    where part.table_name = 'suppliers' and fila ?| array['portal_username', 'portal_password']), 'sin claves de proveedores');

-- 3. Lo lee quien administra el taller, de a una tabla, y nadie lo escribe desde la app.
set local role authenticated;
select is((select jsonb_array_length(part.content) from public.database_backup_parts part
    where part.backup_id = pg_temp.respaldo('nuevo') and part.table_name = 'customers'), 2, 'quien administra descarga una tabla');
select throws_ok(format('update public.database_backup_parts set content = ''[]'' where backup_id = %L', pg_temp.respaldo('nuevo')), '42501', null, 'la app no reescribe una parte');
select throws_ok(format('insert into public.database_backup_parts values (%L, %L, ''x'', ''[]'')', pg_temp.respaldo('nuevo'), pg_temp.k(1)), '42501', null, 'ni agrega una');
select pg_temp.soy(12);
select is((select count(*)::integer from public.database_backup_parts), 0, 'quien no administra no ve ninguna');
select pg_temp.soy(21);
select is((select count(*)::integer from public.database_backup_parts), 0, 'el otro taller tampoco');
reset role;
set local role anon;
select throws_ok('select count(*) from public.database_backup_parts', '42501', null, 'sin cuenta no se puede ni preguntar');
reset role;
select throws_ok(format('insert into public.database_backup_parts values (%L, %L, ''x'', ''[]'')', pg_temp.respaldo('nuevo'), pg_temp.k(2)), '23503', null,
  'una parte no puede ser de un taller distinto al de su respaldo');

-- 4. Recupera desde las partes, y lee igual un respaldo de antes.
insert into public.database_backups (id, tenant_id, backup_name, backup_type, status, backup_data)
select pg_temp.k(71), pg_temp.k(1), 'Como antes', 'manual', 'completed', jsonb_object_agg(part.table_name, part.content)
  from public.database_backup_parts part where part.backup_id = pg_temp.respaldo('nuevo');
insert into public.database_backups (id, tenant_id, backup_name, backup_type, status, backup_data) values
  (pg_temp.k(72), pg_temp.k(1), 'Sin sus partes', 'manual', 'completed', '{"por_partes": "database_backup_parts"}');
delete from public.customers where id = pg_temp.k(32);
select pg_temp.soy(11);
set local role authenticated;
insert into salida values
  ('antes', public.restore_backup_merge_preflight(pg_temp.k(71), pg_temp.k(1))),
  ('vacio', public.restore_backup_merge_preflight(pg_temp.k(72), pg_temp.k(1))),
  ('previa', public.restore_backup_merge_preflight(pg_temp.respaldo('nuevo'), pg_temp.k(1)));
insert into salida values ('aplicada', public.restore_backup_merge(pg_temp.respaldo('nuevo'), pg_temp.k(1)));
reset role;
select ok((pg_temp.r('previa') ->> 'can_restore')::boolean and pg_temp.r('previa') -> 'restored' = pg_temp.r('antes') -> 'restored'
    and pg_temp.r('previa') -> 'restored' @> '[{"table": "customers", "rows": 1}]', 'por partes y como antes anuncian lo mismo');
select ok(not (pg_temp.r('vacio') ->> 'can_restore')::boolean and pg_temp.r('vacio') #>> '{refusal,code}' = 'unknown_table',
  'un respaldo al que le faltan sus partes se niega: no contesta que no faltaba nada');
select ok((pg_temp.r('aplicada') ->> 'success')::boolean and exists (select from public.customers where id = pg_temp.k(32)), 'y el cliente borrado vuelve');

-- 5. Borrar el respaldo borra sus partes; uno que falla no deja ninguna.
set local role authenticated;
delete from public.database_backups where id = pg_temp.respaldo('nuevo');
reset role;
select is((select count(*)::integer from public.database_backup_parts), 0, 'sin respaldo no quedan partes');
create or replace function public.workshop_backup_scope_internal() returns table (ord integer, table_name text, predicate text) language sql stable as
$$ values (1, 'customers', 'tenant_id = p_tenant_id'), (2, 'no_existe_esta_tabla', 'true') $$;
set local role authenticated;
insert into salida select 'falla', public.create_backup(pg_temp.k(1), 'A medias', 'manual', null);
reset role;
select ok(not (pg_temp.r('falla') ->> 'success')::boolean
    and (select count(*) from public.database_backup_parts) = 0
    and (select b.status from public.database_backups b where b.backup_name = 'A medias') = 'failed', 'a medias no queda nada guardado, y se dice');

select * from finish();
rollback;
