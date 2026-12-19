-- Comparar los cuerpos, los permisos y las opciones después de 20261219069000.
select 1 / (count(*)=2 and bool_and(
       md5(p.prosrc)=expected.body_hash
       and l.lanname='plpgsql' and p.provolatile='s' and not p.prosecdef
       and p.proretset and p.proconfig is not distinct from array['search_path=public, pg_temp']
       and has_function_privilege('authenticated',p.oid,'execute')
       and not has_function_privilege('anon',p.oid,'execute')
     ))::integer as lecturas_del_chat_con_plan
from (values
    ('public.conversation_jobs_v1(uuid)','8bf0ef0e1ebd3c5621a30928090a4354'),
    ('public.conversation_job_events_v1(uuid,timestamptz)','4c8b2c2910c3ccead6f5a75437826d58')
) expected(signature,body_hash)
join pg_proc p on p.oid=expected.signature::regprocedure
join pg_language l on l.oid=p.prolang;
