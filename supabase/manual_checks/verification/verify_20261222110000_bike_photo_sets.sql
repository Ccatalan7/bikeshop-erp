-- Sólo lectura, después de 20261222110000. Una firma ausente, una definición
-- distinta o un permiso de más debe fallar.
with esperadas (firma, huella, quien) as (values
  ('public.bike_camera_mode_internal(uuid)', '185c38ca5c4af54c160175ddb6e15581', null),
  ('public.bike_photo_set_json_internal(public.bike_photo_sets)', '93a18c7da965e44dd1bdd8e79a71de7d', null),
  ('public.bike_photo_shop_internal()', 'efc0f7f3dbbf8265c9aa2c74a096d9c1', null),
  ('public.bike_photo_set_start_v1(uuid,text[])', '7819a97049ac7f29b0d55bfbc8f1458e', 'authenticated'),
  ('public.bike_photo_set_attach_v1(uuid,uuid)', '6a6652e999b0b67d5cae6c558d553815', 'authenticated'),
  ('public.bike_photo_set_v1(uuid)', 'b56f0cf5c3107eb163960bb17304d5cb', 'authenticated'),
  ('public.bike_photo_read_begin_v1(uuid,uuid,text)', '3f08017126c0b575235e630cbbc01ef8', 'service_role'),
  ('public.bike_photo_read_finish_v1(uuid,uuid,text,text[],jsonb,text)', '2ca3b43e0f376107a704e0ec5ecfcd95', 'service_role')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
  then 1 else 0 end) as ordenes_de_las_fotos
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);

-- El taller lee el juego sin el boleto; nadie lo escribe por fuera.
select 1 / (case when c.relrowsecurity
    and has_column_privilege('authenticated', c.oid, 'reading', 'select')
    and not has_column_privilege('authenticated', c.oid, 'portrait_token_hash', 'select')
    and not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol, unnest(array['select', 'insert', 'update', 'delete']) permiso
       where has_table_privilege(rol, c.oid, permiso))
    and (select count(*) from pg_policy p where p.polrelid = c.oid and p.polcmd = 'r') = 1
  then 1 else 0 end) as tabla_cerrada
from pg_class c where c.oid = to_regclass('public.bike_photo_sets');

-- El respaldo la tiene clasificada, su modelo está en la base y no hay taller encendido.
select 1 / (case when not exists (
    select from public.workshop_backup_policy_issues_internal() i where i::text like '%bike_photo_sets%')
  then 1 else 0 end) as respaldo_clasificado;
select 1 / (case when (select count(*) from public.claude_model_routes r
    where r.route = 'bike_photo_read' and r.model like 'claude-' || r.line || '-%') = 1
  then 1 else 0 end) as modelo_en_la_base;
