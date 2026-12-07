-- Read-back for 20261206234000_workshop_active_jobs_for_the_assistant.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.

-- La regla recibe un taller por parámetro: nadie de afuera la llama.
select 1 / count(*)::integer as active_rule_is_internal
from pg_proc
where oid = 'public.workshop_active_jobs_internal_v1(uuid)'::regprocedure
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('service_role', oid, 'execute');

-- El resumen cuenta con la regla de la tabla y no trae «esperando aprobación».
select 1 / count(*)::integer as snapshot_counts_like_the_table
from pg_proc
where oid = 'public.assistant_get_business_snapshot_v2(text)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('service_role', oid, 'execute')
  and pg_get_functiondef(oid) like '%workshop_active_jobs_internal_v1(v_authority.tenant_id)%'
  and pg_get_functiondef(oid) like '%''outstandingAmount''%'
  and pg_get_functiondef(oid) not like '%awaitingApprovalCount%';

-- La búsqueda de trabajos sabe pedir exactamente la tabla.
select 1 / count(*)::integer as job_search_knows_the_table
from pg_proc
where oid = 'public.assistant_query_workshop_jobs_v3(text,text,text,text,integer)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and pg_get_functiondef(oid) like '%''any'', ''active'', ''open''%'
  and pg_get_functiondef(oid) like '%(p_status = ''active'' and is_active)%';

-- La regla sólo devuelve trabajos vivos de su propio taller.
select 1 / (count(*) = 0)::integer as active_rule_stays_in_its_tenant
from public.tenants tenant
cross join lateral public.workshop_active_jobs_internal_v1(tenant.id) active
left join public.mechanic_jobs job on job.id = active.job_id
where job.id is null
   or job.tenant_id <> tenant.id
   or job.deleted_at is not null;
