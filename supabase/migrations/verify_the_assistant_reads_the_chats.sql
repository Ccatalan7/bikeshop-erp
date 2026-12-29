select 1 / (has_function_privilege('authenticated', 'public.assistant_read_chats_v1(text, text[], integer, integer)', 'execute')
    and not has_function_privilege('anon', 'public.assistant_read_chats_v1(text, text[], integer, integer)', 'execute'))::integer
  as only_who_signs_in;
select 1 / ((select md5(prosrc) from pg_proc
    where oid = 'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)'::regprocedure) = '24cd860e4e6000ea506cdb3196bdb07b')::integer
  as its_receipt_is_expected;
select 1 / ((select count(*) from assistant_runtime.assistant_tool_receipt_contract_internal_v1('read_chats')
    where risk = 'read' and policy_decision = 'allowed' and max_result_count = 5) = 1)::integer as with_its_limit;
