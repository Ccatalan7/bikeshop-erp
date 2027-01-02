select 1 / (case when to_regprocedure('public.bike_version_internal(uuid,uuid[])') is not null
                  and pg_get_functiondef('public.bike_signs_internal(uuid,uuid[])'::regprocedure) like '%bike_version_internal%' then 1 else 0 end) as reconoce_la_version;
select 1 / (case when not has_function_privilege('authenticated', 'public.bike_version_internal(uuid,uuid[])', 'execute') then 1 else 0 end) as es_del_servidor;
