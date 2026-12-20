-- Sólo lectura. Comprueba el contrato instalado y que siga siendo interno.
select 1 / case when (select risk || '/' || policy_decision || '/' || max_result_count
     from assistant_runtime.assistant_tool_receipt_contract_internal_v1('read_fitment_guide')) = 'read/allowed/3'
   and exists (select from pg_proc where oid = 'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)'::regprocedure
     and md5(prosrc) = '98eabb0ff7260a59166a9a1357c25204' and not prosecdef and provolatile = 'i'
     and proconfig = array['search_path=pg_catalog, pg_temp'])
   and not exists (select from unnest(array['anon','authenticated','service_role']) r
     where has_function_privilege(r, 'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)', 'execute'))
  then 1 else 0 end as guide_receipt_ready;
