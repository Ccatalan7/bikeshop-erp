-- R-132 (20261219044000 y 20261219044500): un documento del buscador no se queda con la ficha de antes.
--
-- El documento de un producto se borra cuando cambia su ficha y la pasada de cada minuto lo
-- rearma. Si el cambio cae mientras se arma uno que no existía, el borrado no encuentra fila:
-- sin una nota, lo que se arma con la ficha vieja queda como bueno hasta la noche. Y dos
-- constructores a la vez podían escribirse encima. Una transacción no ve lo que otra todavía no
-- confirma, así que «el documento no está» se prueba aquí mismo; el candado, con otra sesión.
-- Datos sintéticos, con rollback.
begin;
select no_plan();

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('13214400-0000-4000-8000-000000000001', 'Documentos al día', 'r132h@example.invalid', 'America/Santiago', true);
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service, track_stock, inventory_qty, stock_quantity, is_active, is_published, show_on_website) values
  ('13214400-0000-4000-8000-000000000011', '13214400-0000-4000-8000-000000000001', 'Cámara uno', 'R144-11', 3000, 1200, 19, 'product', false, true, 2, 2, true, true, true),
  ('13214400-0000-4000-8000-000000000012', '13214400-0000-4000-8000-000000000001', 'Cámara dos', 'R144-12', 3000, 1200, 19, 'product', false, true, 2, 2, true, true, true),
  ('13214400-0000-4000-8000-000000000013', '13214400-0000-4000-8000-000000000001', 'Fuera de la tienda', 'R144-13', 3000, 1200, 19, 'product', false, true, 2, 2, true, false, false);
insert into public.spec_definitions (id, tenant_id, key, label, data_type, is_filterable, is_customer_visible) values
  ('13214400-0000-4000-8000-000000000301', '13214400-0000-4000-8000-000000000001', 'r144_ancho', 'Ancho (prueba)', 'number', true, true),
  ('13214400-0000-4000-8000-000000000302', '13214400-0000-4000-8000-000000000001', 'r144_largo', 'Largo (prueba)', 'number', true, true);
insert into public.spec_facts (id, tenant_id, subject_type, subject_id, spec_definition_id, value_number) values
  ('13214400-0000-4000-8000-000000000401', '13214400-0000-4000-8000-000000000001', 'product', '13214400-0000-4000-8000-000000000011', '13214400-0000-4000-8000-000000000301', 25),
  ('13214400-0000-4000-8000-000000000402', '13214400-0000-4000-8000-000000000001', 'product', '13214400-0000-4000-8000-000000000011', '13214400-0000-4000-8000-000000000302', 700);
delete from public.catalog_search_documents;
delete from public.catalog_search_documents_pending;
insert into public.catalog_search_documents (tenant_id, product_id, version, source_md5, name_n) values
  ('13214400-0000-4000-8000-000000000001', '13214400-0000-4000-8000-000000000012', 1, 'r144', 'camara dos');
set local session_replication_role = origin;

create function pg_temp.notes(p_last text) returns integer language sql as $$
  select count(*)::integer from public.catalog_search_documents_pending
   where product_id = ('13214400-0000-4000-8000-0000000000' || p_last)::uuid
$$;

-- 1. La ficha cambia y no hay documento que borrar: se está armando, o todavía no existe.
select is(pg_temp.notes('11'), 0, 'nadie ha anotado el producto');
update public.spec_facts set value_number = 28 where id = '13214400-0000-4000-8000-000000000401';
select is(pg_temp.notes('11'), 1, 'un cambio de ficha sin documento que borrar queda anotado');
update public.spec_facts set value_number = 710 where id = '13214400-0000-4000-8000-000000000402';
select is(pg_temp.notes('11'), 1, 'una ficha se guarda dato por dato: una nota por transacción');
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number) values
  ('13214400-0000-4000-8000-000000000001', 'product', '13214400-0000-4000-8000-000000000012', '13214400-0000-4000-8000-000000000301', 32);
select is(pg_temp.notes('12'), 1, 'con documento, se borra y se anota una vez, como antes');
select is(
  (select count(*)::integer from public.catalog_search_documents where product_id = '13214400-0000-4000-8000-000000000012'),
  0, 'y el documento ya no está');
delete from public.catalog_search_documents_pending;
delete from public.spec_facts where id = '13214400-0000-4000-8000-000000000402';
select is(pg_temp.notes('11'), 1, 'sacar un dato también se anota');
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number) values
  ('13214400-0000-4000-8000-000000000001', 'product', '13214400-0000-4000-8000-000000000013', '13214400-0000-4000-8000-000000000301', 40);
select is(pg_temp.notes('13'), 0, 'la ficha de lo que la tienda no muestra no anota nada');

-- 2026-12-19. Desde 20261219044500 el cambio de definición toma el mismo
-- candado hasta rollback. Ejercer antes la contención real y comprobar que
-- la segunda sesión sí lo tomó, sin dejar dos sesiones esperándose.
-- 2. Un constructor a la vez. Otra sesión tiene el candado: la pasada de cada minuto no arma
-- nada y deja sus notas para la próxima.
select inet_server_addr() is not null as two_sessions \gset
\if :two_sessions
create extension if not exists dblink;
select public.dblink_connect('r144', format('hostaddr=%s port=%s dbname=%s user=%s password=%s',
  inet_server_addr(), inet_server_port(), current_database(), current_user,
  coalesce(nullif(current_setting('app.pgtap_database_password', true), ''), 'postgres')));
select public.dblink_exec('r144', 'begin');
select ok(held, 'la segunda sesión tomó el candado del constructor')
  from public.dblink('r144', $$select pg_try_advisory_xact_lock(hashtextextended('catalog_search_documents_build', 0))$$) probe(held boolean);
select is(public.catalog_search_documents_refresh_v1(), 0, 'con otro constructor trabajando, la pasada no arma nada');
select ok(pg_temp.notes('11') >= 1, 'y no pierde sus notas');
select public.dblink_exec('r144', 'rollback');
select public.dblink_disconnect('r144');
\else
select skip('el candado requiere dos conexiones TCP en la copia local', 3);
\endif

-- 3. Una definición cambia: todos los documentos se borran, y lo que no tenía uno se anota igual.
delete from public.catalog_search_documents_pending;
set local session_replication_role = replica;
insert into public.catalog_search_documents (tenant_id, product_id, version, source_md5, name_n) values
  ('13214400-0000-4000-8000-000000000001', '13214400-0000-4000-8000-000000000012', 1, 'r144', 'camara dos');
set local session_replication_role = origin;
update public.spec_definitions set label = 'Ancho nuevo (prueba)' where id = '13214400-0000-4000-8000-000000000301';
select ok(pg_temp.notes('11') >= 1, 'una definición distinta anota también lo que no tenía documento');
select ok(pg_temp.notes('12') >= 1, 'y lo que sí tenía');
select is(pg_temp.notes('13'), 0, 'lo que la tienda no muestra no lleva documento ni nota');

select ok(
  (select bool_and(position('pg_try_advisory_xact_lock(hashtextextended(''catalog_search_documents_build'', 0))' in prosrc) between 1 and position('delete from public.catalog_search_documents_pending' in prosrc))
     from pg_proc where oid = 'public.catalog_search_documents_refresh_v1(integer)'::regprocedure),
  'la pasada de cada minuto toma el candado antes de leer sus notas, y no espera');
select ok(
  (select position('pg_advisory_xact_lock(hashtextextended(''catalog_search_documents_build'', 0))' in prosrc) between 1 and position('catalog_search_document_wanted_internal_v1(p)' in prosrc)
     from pg_proc where oid = 'public.catalog_search_documents_reconcile_v1(integer,interval)'::regprocedure),
  'la de la noche también, antes de leer los productos');
select ok(
  (select position('pg_advisory_xact_lock(hashtextextended(''catalog_search_documents_build'', 0))' in prosrc) between 1 and position('insert into public.catalog_search_documents_pending' in prosrc)
     from pg_proc where oid = 'public.catalog_search_documents_forget_all_internal_v1()'::regprocedure),
  'un cambio de definición retiene a los constructores antes de anotar nada');
select is(public.catalog_search_documents_refresh_v1(), 2, 'libre el candado, la pasada arma los dos');
select is(pg_temp.notes('11') + pg_temp.notes('12'), 0, 'y no quedan notas');
select is(
  (select count(*)::integer from public.catalog_search_documents where tenant_id = '13214400-0000-4000-8000-000000000001'),
  2, 'con sus documentos al día');

select * from finish();
rollback;
