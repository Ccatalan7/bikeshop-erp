-- La semana que terminó, en «Hoy» (20261217010000).
select 1 / case when (select c.relrowsecurity from pg_class c where c.oid = 'public.week_reviews'::regclass)
    and not exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) a where has_table_privilege(r, 'public.week_reviews', a))
    and not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.refresh_week_review_internal(uuid, integer, timestamptz)',
          'public.refresh_week_reviews_all_internal()', 'public.agent_today_week_internal(uuid, uuid, timestamptz)']) f where has_function_privilege(r, f, 'execute'))
    and position('''week''' in pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure)) > 0
    and (select count(*) from cron.job where jobname = 'vinabike_week_review' and active) = 1
    and not exists (select 1 from public.company_settings s where s.key = 'agent_today_owner'
          and not exists (select 1 from public.week_reviews r where r.tenant_id = s.tenant_id))
  then 1 else 0 end as week_review;
