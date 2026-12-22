-- Sólo lectura, después de 20261222180000. Reemplaza la huella de `phone_handoff_json_internal`
-- que trae la verificación de 20261222130000.
with esperadas (firma, huella, quien) as (values
  ('public.phone_handoff_json_internal(public.phone_handoffs)', '84a9b8a53d7150b05d43193f3f0aa6f4', null),
  ('public.phone_handoff_rang_v1(uuid,integer)', 'e016ad303efb65c65cf335b818e69b48', 'service_role')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
    and exists (select from information_schema.columns c
                 where c.table_schema = 'public' and c.table_name = 'phone_handoffs' and c.column_name = 'rang')
  then 1 else 0 end) as sabe_si_sono
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);
