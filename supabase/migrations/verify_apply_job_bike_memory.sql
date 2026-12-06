-- Read-back for 20261206093000_apply_job_bike_memory.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.

-- The command exists, runs as the caller (RLS still applies), and only a
-- signed-in member may call it.
select 1 / count(*)::integer as apply_job_bike_memory_runs_as_the_caller
from pg_proc p
where p.oid = to_regprocedure('public.apply_job_bike_memory_v1(uuid,jsonb,boolean)')
  and not p.prosecdef
  and has_function_privilege('authenticated', p.oid, 'execute')
  and not has_function_privilege('anon', p.oid, 'execute')
  and not has_function_privilege('service_role', p.oid, 'execute');

-- It scopes the job to the caller's shop, keeps the installed facts in their
-- own savepoint, and writes every system state through the one-per-system key.
select 1 / count(*)::integer as apply_job_bike_memory_keeps_its_rules
from pg_proc p
where p.oid = to_regprocedure('public.apply_job_bike_memory_v1(uuid,jsonb,boolean)')
  and pg_get_functiondef(p.oid) like '%j.tenant_id = public.user_tenant_id()%'
  and pg_get_functiondef(p.oid) like '%v_installed := public.sync_job_installed_bike_facts_v1(p_job_id);%exception when others then%'
  and pg_get_functiondef(p.oid) like '%on conflict (tenant_id, bike_id, system_key, location_key) do update%'
  and pg_get_functiondef(p.oid) like '%order by o.observed_at desc, o.created_at desc%';
