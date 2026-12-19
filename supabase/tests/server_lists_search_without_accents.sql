-- Las listas que busca el servidor encuentran sin tildes (20261219110000). Datos
-- sintéticos, con rollback.
--   * «pinon» encuentra «Piñón», también escrito con la tilde aparte.
--   * Cada palabra puede estar en otro dato de la fila; ninguna se arma con el
--     final de un dato y el principio del siguiente.
--   * Un cliente aparece por su teléfono y su RUT, con o sin separadores.
--   * Filtra como columna, con los permisos de la tabla: cada taller, lo suyo.
--   * Los patrones son los que arma `RowSearch.patterns` en la app
--     (test/unit/row_search_test.dart).
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('7e570000-0000-4000-8000-000000000001', 'Taller Tildes', 'tildes@example.invalid', 'America/Santiago', true),
  ('7e570000-0000-4000-8000-000000000002', 'Otro Tildes', 'otro-tildes@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('7e570000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-tildes@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now());
delete from public.user_profiles where user_id = '7e570000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('7e570000-0000-4000-8000-000000000091', '7e570000-0000-4000-8000-000000000001', 'admin', '{}', true);

create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('7e570000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.id(n text) returns uuid language sql immutable as $$ select ('7e570000-0000-4000-8000-0000000010' || n)::uuid $$;

set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, brand, supplier_code, alternate_codes, is_service, is_active, stock_quantity) values
  (pg_temp.id('01'), pg_temp.t(), 'Piñón Ejemplo 11-34', 'PI-0001', 'Ejemplo', null, '{}', false, true, 1),
  -- La eñe y la tilde como letras aparte, como las guarda un Mac.
  (pg_temp.id('02'), pg_temp.t(), U&'Pun\0303o\0301n decorado', 'PU-0002', null, null, '{}', false, true, 1),
  (pg_temp.id('03'), pg_temp.t(), 'Neumático 29x2.4', 'NE-0003', 'Súper', 'PROV-7788', '{ABC-9900}', false, true, 1),
  (pg_temp.id('04'), pg_temp.t(), 'Cámara 16x1.75', 'CA16', null, null, '{}', false, true, 1),
  (pg_temp.id('05'), pg_temp.t('2'), 'Piñón Ajeno', 'PI-0005', null, null, '{}', false, true, 1);
insert into public.customers (id, tenant_id, name, rut, phone, email, is_active) values
  (pg_temp.id('11'), pg_temp.t(), 'Zoé Prueba Ñandú', '11.111.111-K', '+56 9 1111 2222', 'uno@example.invalid', true),
  (pg_temp.id('12'), pg_temp.t(), 'Íñigo Prueba', '22.222.222-2', null, null, true),
  (pg_temp.id('13'), pg_temp.t('2'), 'Zoé Ajena', '33.333.333-3', '+56 9 1111 2222', null, true);
insert into public.app_files (id, tenant_id, file_name, storage_bucket, storage_path, source_type, context_title) values
  (pg_temp.id('21'), pg_temp.t(), 'cotización.pdf', 'app-files', 'prueba/1', 'chat', 'Señalética del local');
set local session_replication_role = origin;

create function pg_temp.productos(variadic patrones text[]) returns text language sql as $$
  select coalesce(string_agg(p.sku, ' ' order by p.sku), '') from public.products p
   where p.id::text like '7e570000-%' and (select bool_and(p.search_text ~ patron) from unnest(patrones) patron) $$;
create function pg_temp.clientes(variadic patrones text[]) returns text language sql as $$
  select coalesce(string_agg(c.name, ', ' order by c.name), '') from public.customers c
   where c.id::text like '7e570000-%' and (select bool_and(c.search_text ~ patron) from unnest(patrones) patron) $$;

-- 1. Quién puede ----------------------------------------------------------------------

select ok(has_function_privilege('authenticated', format('public.search_text(public.%I)', tabla), 'execute')
      and not has_function_privilege('anon', format('public.search_text(public.%I)', tabla), 'execute'),
  tabla || ': sólo con sesión') from unnest(array['products', 'customers', 'app_files']) tabla;
select is((select count(*)::int from pg_proc where proname like 'search_text%' and pronamespace = 'public'::regnamespace
            and (prosecdef or proconfig is not null)), 0,
  'corren con los permisos de quien pregunta y se incorporan a la consulta');

select set_config('request.jwt.claims', '{"sub": "7e570000-0000-4000-8000-000000000091", "role": "authenticated"}', true),
       set_config('request.jwt.claim.sub', '7e570000-0000-4000-8000-000000000091', true);
set local role authenticated;

-- 2. Productos ------------------------------------------------------------------------

select is(pg_temp.productos('pinon'), 'PI-0001', '«pinon» encuentra «Piñón» y no el de otro taller');
select is(pg_temp.productos('punon'), 'PU-0002', 'la tilde escrita como letra aparte también se pliega');
select is(pg_temp.productos('super', 'neumatico'), 'NE-0003', 'cada palabra puede estar en otro dato');
select is(pg_temp.productos('ejemplopi'), '', 'un dato no se pega con el siguiente');
select is(pg_temp.productos('(?:^|[^0-9])16(?![0-9])', 'camara'), 'CA16', 'una medida entera');
select is(pg_temp.productos('(?:^|[^0-9])24(?![0-9])'), '', '24 no es 2.4');
select is(pg_temp.productos('p[ \t().+$,/:–-]*r[ \t().+$,/:–-]*o[ \t().+$,/:–-]*v[ \t().+$,/:–-]*7[ \t().+$,/:–-]*7[ \t().+$,/:–-]*8[ \t().+$,/:–-]*8'),
  'NE-0003', 'el código del proveedor, sin su guion');
select is(pg_temp.productos('abc-9900'), 'NE-0003', 'el código de una ficha unida encuentra la que quedó');

-- 3. Clientes y archivos --------------------------------------------------------------

select is(pg_temp.clientes('nandu', 'zoe'), 'Zoé Prueba Ñandú', 'sin tildes y en otro orden');
select is(pg_temp.clientes('9[ \t().+$,/:–-]*1[ \t().+$,/:–-]*1[ \t().+$,/:–-]*1[ \t().+$,/:–-]*1[ \t().+$,/:–-]*2'),
  'Zoé Prueba Ñandú', 'por teléfono, sin espacios, sólo en su taller');
select is(pg_temp.clientes('1[ \t().+$,/:–-]*1[ \t().+$,/:–-]*1[ \t().+$,/:–-]*1[ \t().+$,/:–-]*k'),
  'Zoé Prueba Ñandú', 'por RUT, sin puntos ni guion');
select is((select count(*)::int from public.app_files f where f.id = pg_temp.id('21')
            and f.search_text ~ 'cotizacion' and f.search_text ~ 'senaletica'), 1,
  'un archivo, por su nombre y por lo que acompaña');

reset role;
select * from finish();
rollback;
