-- 20261220094105: entera se arma sólo la fila que falta; de las demás se sigue revisando la identidad.
select 1 / (case when
  position('v_existing bigint;' in pg_get_functiondef(motor.fn)) > 0
  and position('where r.ord = any($3)' in pg_get_functiondef(motor.fn)) > 0
  and position('v_identity' in pg_get_functiondef(motor.fn)) > 0
  and not has_function_privilege('authenticated', motor.fn, 'EXECUTE')
  and not has_function_privilege('anon', motor.fn, 'EXECUTE')
  and not has_function_privilege('service_role', motor.fn, 'EXECUTE')
then 1 else 0 end) as el_motor
from (select 'public.workshop_restore_table_internal(uuid,uuid,text,text,text,text,jsonb,jsonb)'::regprocedure::oid as fn) motor;
