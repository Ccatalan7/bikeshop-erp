-- Lectura de control de 20261220140000.
select 1 / ((
  exists (select from pg_proc where oid='public.bank_commissions_internal(uuid)'::regprocedure
    and md5(prosrc)='c6328d49fcb6fa87fd3a981d9292f6aa' and not prosecdef)
  and not has_function_privilege('anon','public.bank_commissions_internal(uuid)','EXECUTE')
  and not has_function_privilege('authenticated','public.bank_commissions_internal(uuid)','EXECUTE')
  and not has_function_privilege('service_role','public.bank_commissions_internal(uuid)','EXECUTE')
)::integer) as a_quiet_weekend_is_covered;
