-- Sólo lectura, después de 20261228200000. Reemplaza las huellas de estas dos funciones que
-- trae la verificación de 20261222110000.
with esperadas (firma, huella) as (values
  ('public.bike_photo_read_begin_v1(uuid,uuid,text)', 'bc3dcf7ba1fee4be41f810d46ed78909'),
  ('public.bike_photo_read_finish_v1(uuid,uuid,text,text[],jsonb,text)', '8965f1456450bd2e480edd8ce1d4a37c')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(has_function_privilege('service_role', p.oid, 'execute'))
    and bool_and(not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute'))
  then 1 else 0 end) as la_busqueda_se_aparta
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);

select 1 / (case when count(*) = 1 and bool_and(is_nullable = 'YES') then 1 else 0 end) as desde_cuando_se_busca
from information_schema.columns
where table_schema = 'public' and table_name = 'bike_photo_sets' and column_name = 'searching_since';
