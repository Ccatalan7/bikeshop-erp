-- Sólo lectura, después de 20261228190000.
select 1 / (case when count(*) = 1
    and bool_and(p.prosecdef and p.provolatile = 's' and md5(p.prosrc) = '6a29be491f425922df0c2643b0d33629')
    and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
    and bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('service_role', p.oid, 'execute'))
  then 1 else 0 end) as lo_que_espera_en_el_celular
from pg_proc p where p.oid = to_regprocedure('public.phone_handoff_waiting_v1(uuid)');
