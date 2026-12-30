-- 20261231211000 · Sólo lectura: divide por cero si algo falta. Apagado: la lista de cada persona sale igual, sin nada nuevo.
select 1 / (case when (select count(*) from unnest(array['today_return_mode_internal(uuid)', 'agent_today_wait_over_internal(uuid, timestamptz, jsonb, timestamptz, timestamptz)',
                        'agent_today_ways_internal(uuid, timestamptz, jsonb)']) f
                        cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')) = 0
                  and has_function_privilege('authenticated', 'public.agent_today_wait_v1(jsonb, jsonb)', 'execute')
                  and not has_function_privilege('anon', 'public.agent_today_wait_v1(jsonb, jsonb)', 'execute')
                  then 1 else 0 end) as permisos,
       1 / (case when (select p.prosrc from pg_proc p where p.oid = 'public.agent_today_rows_internal(uuid, uuid, timestamptz)'::regprocedure) like '%agent_today_wait_over_internal%'
                  and (select p.prosrc from pg_proc p where p.oid = 'public.agent_today_rows_internal(uuid, uuid, timestamptz)'::regprocedure) like '%agent_today_ways_internal%'
                  and (select p.prosrc from pg_proc p where p.oid = 'public.agent_today_v1()'::regprocedure) like '%''returns''%'
                  then 1 else 0 end) as la_lista,
       1 / (case when not exists (select 1 from public.tenants t where public.today_return_mode_internal(t.id) is distinct from exists (
                        select 1 from public.company_settings s where s.tenant_id = t.id and s.key = 'today_return_mode' and lower(btrim(s.value)) = 'on'))
                  and not exists (select 1 from public.agent_today_marks where waits_for is not null) then 1 else 0 end) as apagado;
