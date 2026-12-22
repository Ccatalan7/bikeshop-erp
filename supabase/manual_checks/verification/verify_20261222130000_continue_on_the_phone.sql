-- Sólo lectura, después de 20261222130000. Una firma ausente, una definición
-- distinta o un permiso de más debe fallar.
with esperadas (firma, huella, quien) as (values
  ('public.phone_handoff_targets_v1()', '337ade116331ba2081bdfe1cb075a082', 'authenticated'),
  ('public.phone_handoff_json_internal(public.phone_handoffs)', '0ae6985709db330a3badaced856b0d7e', null),
  ('public.phone_handoff_ring_internal(uuid,uuid)', 'b7e79de9f2bdf4ee4a3c772c9f014a46', null),
  ('public.phone_handoff_start_v1(uuid,uuid,uuid,uuid,boolean,uuid)', 'c46e9ea01901db212e853d6c3e2de703', 'authenticated'),
  ('public.phone_handoff_v1(uuid)', '346a514eb727d9f892852425b5b9c6ec', 'authenticated'),
  ('public.phone_handoff_move_v1(uuid,text,uuid,uuid)', 'b2ac922579ec79f05fc5f50e0b26a2a0', 'authenticated')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
  then 1 else 0 end) as ordenes_del_traspaso
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);

-- Nadie la toca por fuera; el aviso la lee con la llave de servicio, y las dos pantallas
-- se enteran de cada cambio.
select 1 / (case when c.relrowsecurity
    and has_table_privilege('service_role', c.oid, 'select')
    and not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol, unnest(array['select', 'insert', 'update', 'delete']) permiso
       where has_table_privilege(rol, c.oid, permiso) and (rol, permiso) <> ('service_role', 'select'))
    and (select count(*) from pg_trigger t where t.tgrelid = c.oid and t.tgname like 'table_changes_broadcast%' and t.tgenabled = 'O') = 2
  then 1 else 0 end) as tabla_cerrada
from pg_class c where c.oid = to_regclass('public.phone_handoffs');

select 1 / (case when not exists (
    select from public.workshop_backup_policy_issues_internal() i where i::text like '%phone_handoffs%')
  then 1 else 0 end) as respaldo_clasificado;

-- La app escribe el nombre de su teléfono en su propia fila.
select 1 / (case when has_column_privilege('authenticated', 'public.user_fcm_tokens', 'device_name', 'update')
  then 1 else 0 end) as nombre_del_telefono;
