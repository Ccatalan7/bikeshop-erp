-- Quién aprueba un precio propuesto (20261216235500).
select 1 / case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('service_prices_v1', 'service_prices_apply_v1', 'service_price_keep_v1')
      and position('service_prices_decides_internal' in pg_get_functiondef(p.oid)) > 0
      and position('can_edit_tenant_settings' in pg_get_functiondef(p.oid)) = 0) = 3
    and not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
      where has_function_privilege(r, 'public.service_prices_decides_internal(uuid)', 'execute'))
    and has_function_privilege('authenticated', 'public.service_prices_v1()', 'execute')
    and has_function_privilege('authenticated', 'public.service_prices_apply_v1(jsonb, boolean)', 'execute')
    and has_function_privilege('authenticated', 'public.service_price_keep_v1(uuid, boolean)', 'execute')
    and not has_function_privilege('anon', 'public.service_prices_apply_v1(jsonb, boolean)', 'execute')
  then 1 else 0 end as one_person_decides;
