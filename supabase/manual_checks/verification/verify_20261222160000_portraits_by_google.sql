-- Sólo lectura, después de 20261222160000. Reemplaza las huellas de estas dos funciones
-- que traen las verificaciones de 20261222070000 y 20261222120000.
with esperadas (firma, huella, quien) as (values
  ('public.redeem_bike_portrait_v1(uuid,text)', 'eaa601de9430fbdda461c17d475fd095', 'service_role'),
  ('public.claude_model_notices_v1()', '702ae48c5c89da6ea81cdcba19315676', 'authenticated')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(has_function_privilege(e.quien, p.oid, 'execute'))
    and bool_and(not has_function_privilege('anon', p.oid, 'execute'))
  then 1 else 0 end) as imagen_y_su_aviso
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);
