-- Un trabajo o una bicicleta se lee entero sólo siendo del taller (20261217231000).
select 1 / case when not exists (select 1 from pg_policies policy
          where policy.schemaname = 'public' and policy.tablename in ('mechanic_jobs', 'bikes')
            and policy.cmd in ('SELECT', 'ALL') and policy.permissive = 'PERMISSIVE'
            and policy.qual !~ 'is_active_tenant_member')
    and (select count(*) from pg_policies policy
          where policy.schemaname = 'public' and policy.policyname in ('mechanic_jobs_select', 'bikes_select')) = 2
    and (select bool_and(relrowsecurity) from pg_class where oid in ('public.mechanic_jobs'::regclass, 'public.bikes'::regclass))
  then 1 else 0 end as politicas;

-- Y la cuenta del cliente sigue teniendo por dónde ver lo suyo.
select 1 / case when has_function_privilege('authenticated', 'public.list_my_workshop_jobs_v1(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.list_my_bikes_v1(uuid)', 'execute')
  then 1 else 0 end as funciones;
