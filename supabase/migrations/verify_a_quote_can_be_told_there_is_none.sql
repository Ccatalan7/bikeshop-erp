-- 20261230050000: a una cotización se le puede contestar que no hay.
select 1 / (has_function_privilege('authenticated', 'public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)', 'execute')
        and not has_function_privilege('anon', 'public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)', 'execute')
        and not has_function_privilege('service_role', 'public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)', 'execute')
        and not has_function_privilege('authenticated', 'public.customer_quote_answered_none_internal(uuid)', 'execute')
        and not has_function_privilege('anon', 'public.customer_quote_answered_none_internal(uuid)', 'execute'))::integer as permisos;
select 1 / (pg_get_functiondef('public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)'::regprocedure) like '%customer_quote_assert_staff_internal(p_tenant_id)%'
        and pg_get_functiondef('public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)'::regprocedure) like '%q.tenant_id = p_tenant_id%')::integer as del_taller;
select 1 / (exists (select 1 from pg_constraint where conrelid = 'public.customer_quote_messages'::regclass and conname = 'customer_quote_messages_kind'
                     and convalidated and pg_get_constraintdef(oid) like '%unavailable%'))::integer as mensaje;
select 1 / (pg_get_functiondef('public.customer_quote_public_projection_internal'::regproc) like '%closedAs%'
        and pg_get_functiondef('public.list_my_customer_quotes_v1'::regproc) like '%closedAs%'
        and pg_get_functiondef('public.customer_quote_enqueue_message_internal'::regproc) like '%''offer'', ''reminder'', ''unavailable''%')::integer as lo_que_lee_el_cliente;
-- Nada se contestó solo.
select 1 / (not exists (select 1 from public.customer_quote_messages where kind = 'unavailable'))::integer as nadie_recibio_nada;
