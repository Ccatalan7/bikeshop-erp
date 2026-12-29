-- 20261230060000: una cotización que espera no está lista.
select 1 / (pg_get_functiondef('public.customer_quote_inbox_v1'::regproc) like '%waiting.suppliers as "openTasks"%'
        and pg_get_functiondef('public.customer_quote_inbox_v1'::regproc) like '%customer_quote_assert_staff_internal(p_tenant_id)%')::integer as cuenta_lo_que_falta;
select 1 / (has_function_privilege('authenticated', 'public.customer_quote_inbox_v1(uuid,text,integer,integer)', 'execute')
        and not has_function_privilege('anon', 'public.customer_quote_inbox_v1(uuid,text,integer,integer)', 'execute'))::integer as permisos;
