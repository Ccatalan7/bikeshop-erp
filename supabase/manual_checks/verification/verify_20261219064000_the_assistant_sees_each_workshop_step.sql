-- Sólo catálogo. Ningún dato del taller.
with versions as (
  select unnest(array[
    'public.assistant_get_business_snapshot_v3(text)'::regprocedure,
    'public.assistant_business_result_v2(integer)'::regprocedure,
    'public.assistant_query_workshop_jobs_v5(text,text,text,text,integer)'::regprocedure,
    'public.assistant_get_workshop_job_context_v2(uuid)'::regprocedure,
    'public.assistant_list_today_v2(integer)'::regprocedure
  ]) as id
)
select 1 / (count(*) = 5 and bool_and(
  p.prosecdef and p.provolatile = 's'
  and strpos(p.prosrc, 'assistant_runtime.with_workshop_board_internal_v1(') > 0
  and has_function_privilege('authenticated', p.oid, 'execute')
  and not has_function_privilege('anon', p.oid, 'execute')
))::integer as assistant_board_readers
from versions v join pg_proc p on p.oid = v.id;

select 1 / (not prosecdef and provolatile = 's'
  and cardinality(string_to_array(prosrc, 'public.workshop_board_v1()')) = 2
  and strpos(prosrc, 'ai.read.operational') > 0
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute'))::integer as assistant_board
from pg_proc
where oid = 'assistant_runtime.with_workshop_board_internal_v1(jsonb,boolean)'::regprocedure;
