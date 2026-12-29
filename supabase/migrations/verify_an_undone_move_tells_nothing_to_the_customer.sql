-- Sólo lectura, después de 20261230210000.
select
  1 / (case when p.prosrc !~ 'mechanic_job_status_transitions\M' and p.prosrc ~ 'mechanic_job_standing_moves' then 1 else 0 end) as lee_lo_que_quedo_en_pie,
  1 / (case when not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute') then 1 else 0 end) as sigue_siendo_de_adentro
from pg_proc p where p.oid = 'public.job_progress_for_customer_internal(uuid,uuid,timestamptz)'::regprocedure;
