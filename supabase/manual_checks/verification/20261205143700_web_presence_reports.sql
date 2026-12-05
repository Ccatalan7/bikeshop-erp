-- Read-back de 20261205143700_web_presence_reports.
select 1 / (case when to_regclass('public.web_presence_funnel') is not null
  and to_regclass('public.web_presence_landing_daily') is not null
  and to_regclass('public.web_presence_readings') is not null
  and (select bool_and(c.relrowsecurity) from pg_class c
        where c.oid in ('public.web_presence_funnel'::regclass,
                        'public.web_presence_landing_daily'::regclass,
                        'public.web_presence_readings'::regclass))
  and (select count(*) from pg_policies p
        where p.schemaname = 'public'
          and p.policyname in ('web_presence_funnel_tenant_read',
                               'web_presence_landing_daily_tenant_read',
                               'web_presence_readings_tenant_read')) = 3
  and not has_table_privilege('anon', 'public.web_presence_readings', 'SELECT')
  and not has_table_privilege('authenticated', 'public.web_presence_readings', 'INSERT')
then 1 else 0 end) as tablas_con_lectura_por_tienda;

select 1 / (case when to_regprocedure('public.web_presence_record_readings_v1(text,date,jsonb)') is not null
  and not has_function_privilege('authenticated', 'public.web_presence_record_readings_v1(text,date,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.web_presence_record_readings_v1(text,date,jsonb)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.web_presence_record_readings_v1(text,date,jsonb)', 'EXECUTE')
then 1 else 0 end) as lecturas_solo_las_guarda_la_base;
