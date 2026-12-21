-- Sólo lectura. Debe fallar antes de la migración y pasar después.
with esperado(firma,huella,comando) as (values
  ('public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)',
   '1ca42f066d9f129222c923e23090b47b',true),
  ('public.job_move_decisions_internal_v1(uuid,uuid,text,text,jsonb)',
   'b9924cb140793706e2c4313bc750ee09',false),
  ('public.job_move_restore_source_internal_v1(uuid,uuid,jsonb)',
   '4092d5c77d9ae46717b7390c47e5da55',false),
  ('public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text)',
   '2e8502a77b1d9f5fcbf15c6db0d5e639',false)
)
select 1 / (case when count(*)=4 and bool_and(
  md5(p.prosrc)=e.huella and p.prosecdef=e.comando
  and p.proconfig @> array['search_path=pg_catalog, public, pg_temp']
  and not has_function_privilege('anon',p.oid,'EXECUTE')
  and has_function_privilege('authenticated',p.oid,'EXECUTE')=e.comando
  and has_function_privilege('service_role',p.oid,'EXECUTE')=e.comando)
  then 1 else 0 end) as deshacer_verificado
from esperado e join pg_proc p on p.oid=to_regprocedure(e.firma);
