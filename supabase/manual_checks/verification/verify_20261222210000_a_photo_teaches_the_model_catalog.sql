-- Sólo lectura, después de 20261222210000.
with esperadas (firma, huella, quien) as (values
  ('public.bike_catalog_learn_internal(jsonb)', 'be52a603275e19f80a1adf3f0a207940', null),
  ('public.bike_photo_read_finish_v2(uuid,uuid,text,text[],jsonb,text,jsonb)', 'e19c98d546c81937ab3728ceab84a947', 'service_role')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(p.prosecdef and md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
    and has_column_privilege('authenticated', 'public.bike_photo_sets', 'catalog_bike_id', 'select')
    and not has_column_privilege('authenticated', 'public.bike_photo_sets', 'catalog_bike_id', 'update')
    and not has_table_privilege('authenticated', 'public.bike_catalog', 'insert')
    and exists (select from pg_index i where i.indexrelid = 'public.bike_catalog_one_per_model_year'::regclass and i.indisunique and i.indisvalid)
    and not exists (select from public.workshop_backup_policy_issues_internal())
  then 1 else 0 end) as aprende
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);
