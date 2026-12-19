-- Sólo lectura. El control falla si falta la función, cambió el cuerpo o se abrió su ejecución.
select 1 / coalesce(count(*) = 1 and bool_and(
    l.lanname = 'plpgsql' and md5(p.prosrc) = '9ab28211b41d4e9eb98ce60550ab50bf'
    and p.prorettype = 'jsonb'::regtype and p.prosecdef and p.provolatile = 's'
    and not p.proisstrict and p.proconfig = array['search_path=pg_catalog, public']
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute')
    and not has_function_privilege('service_role', p.oid, 'execute')
  ), false)::int as mail_links_keep_their_plan
from pg_proc p join pg_language l on l.oid = p.prolang
where p.oid = to_regprocedure('public.mail_links_json_internal(uuid)');
