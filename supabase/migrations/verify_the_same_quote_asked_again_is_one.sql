-- Read-back de 20261230120000.
select 1 / (to_regprocedure('public.customer_quote_waiting_same_internal(uuid,uuid,jsonb)') is not null)::integer as busca_la_que_espera;
select 1 / (not has_function_privilege('authenticated', 'public.customer_quote_waiting_same_internal(uuid,uuid,jsonb)', 'execute')
        and not has_function_privilege('anon', 'public.customer_quote_waiting_same_internal(uuid,uuid,jsonb)', 'execute'))::integer as solo_el_servidor;
select 1 / ((select prosrc from pg_proc where oid = 'public.request_public_customer_quote_v1(uuid,jsonb)'::regprocedure)
            ~ 'customer_quote_waiting_same_internal\(p_tenant_id, v_customer.id, p_request -> ''items''\)')::integer as la_solicitud_la_usa;
select 1 / (has_function_privilege('authenticated', 'public.request_public_customer_quote_v1(uuid,jsonb)', 'execute')
        and not has_function_privilege('anon', 'public.request_public_customer_quote_v1(uuid,jsonb)', 'execute'))::integer as la_pide_quien_tiene_cuenta;
