-- Sólo lee, con los permisos de quien pregunta, y no se abre a anónimos.
select 1 / ((
  exists (select from pg_proc where oid = 'public.bike_job_parts_v1()'::regprocedure
      and not prosecdef and provolatile = 's' and prorettype = 'jsonb'::regtype
      and strpos(prosrc, 'i.tenant_id = shop') > 0
      and strpos(prosrc, 'j.tenant_id = shop') > 0
      and strpos(prosrc, 'b.tenant_id = shop') > 0)
  and has_function_privilege('authenticated', 'public.bike_job_parts_v1()', 'EXECUTE')
  and not has_function_privilege('anon', 'public.bike_job_parts_v1()', 'EXECUTE')
) is true)::integer as bike_job_parts_installed;
