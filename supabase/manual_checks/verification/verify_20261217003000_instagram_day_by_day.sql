-- El registro diario de Instagram (20261217003000).
select 1 / case when (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace
      and c.relname in ('web_presence_instagram_daily', 'web_presence_instagram_media') and c.relrowsecurity) = 2
    and (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename in ('web_presence_instagram_daily', 'web_presence_instagram_media')
      and p.cmd = 'SELECT' and p.qual like '%user_tenant_id%') = 2
    and not exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['insert', 'update', 'delete']) a,
        unnest(array['public.web_presence_instagram_daily', 'public.web_presence_instagram_media']) t where has_table_privilege(r, t, a))
    and has_function_privilege('service_role', 'public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer)', 'execute')
    and not has_function_privilege('authenticated', 'public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer)', 'execute')
    and not has_function_privilege('anon', 'public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer)', 'execute')
  then 1 else 0 end as instagram_day_by_day;
