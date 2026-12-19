-- Las listas que busca el servidor encuentran sin tildes (2026-12-19).
--
-- Mientras el catálogo no está cargado —en un teléfono, casi siempre— la app le pedía a la base
-- `name ilike '%pinon%' or sku ilike …`, y ahí «pinon» no es «piñón»: de 47 productos activos
-- volvían 2; de 34 con «hidráulico», 2; de 27 con «puños», ninguno. Como algo volvía, la pantalla
-- lo mostraba como si fuera todo. A los clientes se los buscaba por nombre, RUT y correo en tres
-- consultas seguidas, con la tilde exacta y nunca por teléfono.
--
-- `search_text(fila)` es el texto buscable de una fila, en minúsculas y sin tildes, con un dato por
-- línea. PostgREST lo filtra como si fuera una columna, con los permisos y los filtros de la misma
-- lista y en una sola consulta. El patrón de cada palabra lo arma `RowSearch.patterns`: la regla
-- con que la app busca en lo que ya tiene cargado.
--
-- Sin índice a propósito: bajo RLS, Postgres no usa uno con una función que no es «leakproof».
-- Recorrer el taller entero costó 44 ms en 1.900 productos y 13 ms en 1.844 clientes.
--
-- Prueba: supabase/tests/server_lists_search_without_accents.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219110000_server_lists_search_without_accents.sql

begin;
set local lock_timeout = '5s';

-- Las letras de `foldSearchText` en la app (`lib/shared/utils/row_search.dart`); las dos listas se
-- comparan en `test/unit/row_search_test.dart`. No es `global_search_fold`: ésa pliega menos letras
-- y tiene índices encima.
create or replace function public.search_text_fold(p_text text)
returns text
language sql
immutable
parallel safe
as $$
  select pg_catalog.translate(
    pg_catalog.lower(pg_catalog.normalize(coalesce(p_text, ''), 'NFC')),
    'áàäâãåāéèëêēíìïîīóòöôõøōúùüûūñçýÿ',
    'aaaaaaaeeeeeiiiiiooooooouuuuuncyy')
$$;

create or replace function public.search_text(p_row public.products)
returns text
language sql
stable
parallel safe
as $$
  select public.search_text_fold(pg_catalog.concat_ws(E'\n',
    p_row.name, p_row.sku, p_row.brand, p_row.model, p_row.barcode, p_row.category_name,
    p_row.supplier_code,
    pg_catalog.array_to_string(p_row.tags, E'\n'),
    -- Los códigos de las fichas unidas encuentran la que quedó.
    pg_catalog.array_to_string(p_row.alternate_codes, E'\n')))
$$;

create or replace function public.search_text(p_row public.customers)
returns text
language sql
stable
parallel safe
as $$
  select public.search_text_fold(
    pg_catalog.concat_ws(E'\n', p_row.name, p_row.rut, p_row.phone, p_row.email))
$$;

create or replace function public.search_text(p_row public.app_files)
returns text
language sql
stable
parallel safe
as $$
  select public.search_text_fold(pg_catalog.concat_ws(E'\n',
    p_row.file_name, p_row.context_title, p_row.context_subtitle, p_row.source_provider))
$$;

revoke all on function public.search_text_fold(text) from public, anon;
revoke all on function public.search_text(public.products) from public, anon;
revoke all on function public.search_text(public.customers) from public, anon;
revoke all on function public.search_text(public.app_files) from public, anon;
grant execute on function public.search_text_fold(text) to authenticated, service_role;
grant execute on function public.search_text(public.products) to authenticated, service_role;
grant execute on function public.search_text(public.customers) to authenticated, service_role;
grant execute on function public.search_text(public.app_files) to authenticated, service_role;

comment on function public.search_text(public.products) is
  'Texto buscable de un producto, en minúsculas y sin tildes, un dato por línea. La app lo filtra como columna (DatabaseService.searchRows) con los patrones de RowSearch.';
comment on function public.search_text(public.customers) is
  'Texto buscable de un cliente: nombre, RUT, teléfono y correo. Ver search_text(products).';
comment on function public.search_text(public.app_files) is
  'Texto buscable de un archivo guardado. Ver search_text(products).';

commit;

notify pgrst, 'reload schema';
