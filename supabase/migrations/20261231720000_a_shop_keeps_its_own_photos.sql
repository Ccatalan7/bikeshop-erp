-- Las fotos de un taller las guarda, cambia y ordena su propio equipo (R-377).
--
-- `vinabike-assets` (productos, proveedores, sitio) y `bug-screenshots` son los dos espacios de octubre de 2025,
-- de cuando sólo entraba el taller: sus reglas miraban el espacio y no a la persona. Los que vinieron después
-- (`bike-images`, `vinabike-files`) parten por el taller en la ruta. Aquí la ruta no siempre lo dice:
--
--   - con el número de un taller en la ruta, es de ese taller;
--   - sin el de ninguno (las de productos y del sitio, hasta hoy), son de Viñabike, que es quien las subió.
--
-- Verlas no cambia: el espacio es público y la tienda las muestra por su dirección, sin pasar por estas reglas.
-- Las funciones del servidor tampoco pasan por ellas.
--
-- El taller de la persona se pregunta una vez por lectura (va en su propio `select`) y casi todas se deciden con
-- mirar la ruta: son 11.000 y una lista las recorre enteras.
--
-- Prueba: supabase/tests/a_shop_keeps_its_own_photos.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231720000_a_shop_keeps_its_own_photos.sql

begin;

set local lock_timeout = '3s';

create function private.photo_names_no_shop(p_name text)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select not exists (select 1 from public.tenants shop where position(shop.id::text in p_name) > 0)
$function$;
comment on function private.photo_names_no_shop(text) is
  'Si la ruta de una foto no lleva el número de ningún taller: son las antiguas, de Viñabike (20261231720000).';
revoke all on function private.photo_names_no_shop(text) from public, anon, authenticated, service_role;
grant execute on function private.photo_names_no_shop(text) to authenticated;

do $rules$
declare
  v_ours constant text := $rule$(position((select public.user_tenant_id())::text in name) > 0
    or ((select public.user_tenant_id()) = '5443b130-cc28-45af-a420-cd500b288890' and private.photo_names_no_shop(name)))$rule$;
  v_rule record;
begin
  for v_rule in select * from (values
      ('vinabike-assets read', 'vinabike-assets', 'select'), ('vinabike-assets insert', 'vinabike-assets', 'insert'),
      ('vinabike-assets update', 'vinabike-assets', 'update'), ('vinabike-assets delete', 'vinabike-assets', 'delete'),
      -- Las capturas de fallas: cinco, y nadie las sube hoy desde la app.
      ('bug_screenshots_select', 'bug-screenshots', 'select'), ('bug_screenshots_insert', 'bug-screenshots', 'insert'),
      ('bug_screenshots_delete', 'bug-screenshots', 'delete')) as known(name, bucket, action)
  loop
    execute format('drop policy if exists %I on storage.objects', v_rule.name);
    execute format('create policy %I on storage.objects for %s to authenticated %s%s', v_rule.name, v_rule.action,
      case when v_rule.action <> 'insert' then format('using (bucket_id = %L and %s) ', v_rule.bucket, v_ours) else '' end,
      case when v_rule.action in ('insert', 'update') then format('with check (bucket_id = %L and %s)', v_rule.bucket, v_ours) else '' end);
  end loop;
end;
$rules$;

commit;
