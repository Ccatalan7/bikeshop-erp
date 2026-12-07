-- Read-back for 20261206234500_attention_items_count_like_the_table.sql.

-- Lo atrasado o por entregar sale de la regla de la tabla, no de una propia.
select 1 / count(*)::integer as attention_counts_like_the_table
from pg_proc
where oid = 'public.assistant_list_attention_items_v1(text)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('service_role', oid, 'execute')
  and pg_get_functiondef(oid) like '%workshop_active_jobs_internal_v1(v_authority.tenant_id)%'
  and pg_get_functiondef(oid) not like '%job.completed_at is null%';
