-- Lectura de control de 20261220150700.
select 1 / ((
  exists (select from pg_proc where oid='public.get_bank_autopilot_v1(uuid[])'::regprocedure
    and prosecdef and provolatile='s'
    and strpos(prosrc,'undone_by_name')>0 and strpos(prosrc,'automatic_imports')>0
    and strpos(prosrc,'u.tenant_id=t and u.account_id=i.erp_account_id')>0)
  and exists (select from pg_proc where oid='public.list_bank_reconciliation_sessions_v1(uuid)'::regprocedure
    and prosecdef and provolatile='s'
    and strpos(prosrc,'automatic_count')>0 and strpos(prosrc,'bool_and(statement_import.automatic)')>0)
  and has_function_privilege('authenticated','public.get_bank_autopilot_v1(uuid[])','EXECUTE')
  and has_function_privilege('authenticated','public.list_bank_reconciliation_sessions_v1(uuid)','EXECUTE')
  and not has_function_privilege('anon','public.get_bank_autopilot_v1(uuid[])','EXECUTE')
  and not has_function_privilege('anon','public.list_bank_reconciliation_sessions_v1(uuid)','EXECUTE')
)::integer) as the_bank_says_who_undid_it;
