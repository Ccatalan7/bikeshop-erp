-- Read-back for 20261210063000_quote_inbox_closes_cancelled_jobs.sql.

-- La bandeja conoce el cancelado y sigue abierta al personal del ERP.
select 1 / count(*)::integer as inbox_knows_cancelled_jobs
from pg_proc
where oid = 'public.customer_quote_inbox_v1(uuid,text,integer,integer)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and pg_get_functiondef(oid) like '%when w.is_cancelled then ''cancelled''%'
  and pg_get_functiondef(oid) like '%upper(coalesce(j.status, '''')) = ''CANCELADO'' as is_cancelled%';
