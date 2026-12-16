-- Qué versión usa cada equipo (20261217013000).
select 1 / case when (select bool_and(c.relrowsecurity) and count(*) = 2 from pg_class c where c.oid in ('public.app_installations'::regclass, 'public.app_versions_seen'::regclass))
    and not exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) a,
          unnest(array['public.app_installations', 'public.app_versions_seen']) t where has_table_privilege(r, t, a))
    and has_function_privilege('authenticated', 'public.app_installation_checkin_v1(uuid, text, text, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.app_installation_checkin_v1(uuid, text, text, text, text)', 'execute')
    and not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.agent_today_apps_internal(uuid, uuid, timestamptz)', 'execute'))
    and position('''apps''' in pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure)) > 0
    and position('app_behind' in pg_get_functiondef('public.agent_today_line_internal(text, jsonb, timestamptz, text)'::regprocedure)) > 0
    -- Nadie puede estar atrasado respecto de una versión igual o más vieja.
    and not exists (select 1 from public.tenants t cross join lateral public.agent_today_apps_internal(t.id, null, now()) a
          where a.data#>>'{app,version}' = a.data#>>'{app,latest}' or a.audience <> 'owner')
  then 1 else 0 end as app_installations;
