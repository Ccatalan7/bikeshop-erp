-- 20261230070000: un celular también dice qué versión corre.
select 1 / (pg_get_functiondef('public.agent_today_apps_internal'::regproc) like '%k.platform = l.platform and k.build > l.build%'
        and pg_get_functiondef('public.agent_today_line_internal'::regproc) like '%El celular de %')::integer as el_celular_cuenta;
select 1 / (not has_function_privilege('authenticated', 'public.agent_today_apps_internal(uuid,uuid,timestamptz)', 'execute')
        and not has_function_privilege('anon', 'public.agent_today_apps_internal(uuid,uuid,timestamptz)', 'execute'))::integer as cerrada;
select 1 / (exists (select 1 from pg_proc where oid = 'public.agent_today_apps_internal'::regproc and prosecdef))::integer as como_estaba;
