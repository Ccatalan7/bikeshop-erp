-- Los dos bloques mantienen sus topes. La hora sólo acompaña a esas cuotas.
select 1 / (cardinality(string_to_array(prosrc, 'retry_at=')) = 3
  and strpos(prosrc, 'assistant_quota_buckets.request_count < 10') > 0
  and strpos(prosrc, 'assistant_quota_buckets.request_count < 30') > 0
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute'))::integer as assistant_quota_reset
from pg_proc
where oid = 'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure;
