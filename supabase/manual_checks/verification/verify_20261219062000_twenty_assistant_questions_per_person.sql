-- Sólo lectura. Comprueba cada tope junto al rechazo que le corresponde.
select 1 / (
  cardinality(string_to_array(prosrc, 'retry_at=')) = 3
  and cardinality(string_to_array(prosrc, 'assistant_quota_buckets.request_count < ')) = 3
  and strpos(prosrc, $user$where public.assistant_quota_buckets.request_count < 20
  returning true into v_admitted;
  if coalesce(v_admitted, false) is not true then
    raise exception 'Assistant request quota exceeded'$user$) > 0
  and strpos(prosrc, $tenant$where public.assistant_quota_buckets.request_count < 30
  returning true into v_admitted;
  if coalesce(v_admitted, false) is not true then
    raise exception 'Assistant tenant quota exceeded'$tenant$) > 0
  and strpos(prosrc, 'if v_live_count >= 2 then') > 0
  and strpos(prosrc, 'if v_live_count >= 4 then') > 0
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
)::integer as twenty_assistant_questions_per_person
from pg_proc
where oid = 'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure;
