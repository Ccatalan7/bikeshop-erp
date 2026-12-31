select 1/(case when
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'api_request_gate' and not p.prosecdef) = 1
  and has_function_privilege('anon', 'public.api_request_gate()', 'execute')
  and has_function_privilege('authenticated', 'public.api_request_gate()', 'execute')
  and has_function_privilege('service_role', 'public.api_request_gate()', 'execute')
  and exists (select 1 from pg_db_role_setting s, unnest(s.setconfig) c where s.setrole = 'authenticator'::regrole and c = 'pgrst.db_pre_request=public.api_request_gate')
  then 1 else 0 end) as ok;
