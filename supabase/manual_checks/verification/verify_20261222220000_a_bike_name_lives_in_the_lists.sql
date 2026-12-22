-- Sólo lectura, después de 20261222220000.
with esperadas (firma, huella, quien) as (values
  ('public.bike_name_key_internal(text)', 'd505d5a73d1863e5049e31279e96d11f', null),
  ('public.bike_name_in_lists_internal()', 'ac47158dc9057e1e43a925c46f2e2f3e', null),
  ('public.bike_photo_read_finish_v2(uuid,uuid,text,text[],jsonb,text,jsonb)', '0c5e53ed9cec4f30937a4a0a8323de1e', 'service_role')
)
select 1 / (case when count(p.oid) = (select count(*) from esperadas)
    and bool_and(md5(p.prosrc) = e.huella)
    and bool_and(not exists (
      select from unnest(array['anon', 'authenticated', 'service_role']) rol
       where has_function_privilege(rol, p.oid, 'execute') is distinct from (rol = coalesce(e.quien, ''))))
    and (select count(*) from pg_trigger t where t.tgrelid = 'public.bikes'::regclass
          and t.tgname in ('trg_bike_name_in_lists_insert', 'trg_bike_name_in_lists_update') and t.tgenabled = 'O') = 2
    and has_column_privilege('authenticated', 'public.bike_photo_sets', 'reading_at', 'select')
    and not exists (select from public.workshop_backup_policy_issues_internal())
  then 1 else 0 end) as nombres_en_listas
from esperadas e left join pg_proc p on p.oid = to_regprocedure(e.firma);
