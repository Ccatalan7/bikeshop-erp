-- Comprobación de 20261230100000: cada línea se divide por cero si no se cumple.
select 1 / (not exists (select 1 from pg_policy p where p.polname = 'needs_mail' and pg_get_expr(p.polqual, p.polrelid) like '%cashier%')
            and (select count(*) from pg_policy p where p.polname = 'needs_mail') = 4)::integer as the_mail_asks;
select 1 / (not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
              and p.proname in ('mail_require_staff_internal', 'account_has_permission_internal', 'broadcast_erp_notification_change')
              and p.prosrc like '%cashier%'))::integer as and_so_do_its_functions;
select 1 / ((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('agent_today_v1', 'assistant_list_today_v1')
              and p.prosrc like '%v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))%') = 2)::integer as the_owner_rows_have_a_reader;
select 1 / ((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('cash_count_context_v1', 'cash_count_json_internal')
              and p.prosrc like '%cash_rows_for_the_register_internal%') = 2)::integer as the_cash_names_nobody;
select 1 / ((select p.prosrc like '%require_accounting_internal%' from pg_proc p where p.pronamespace = 'public'::regnamespace
              and p.proname = 'create_purchase_supplier_refund'))::integer as a_refund_asks;
select 1 / (not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r(role_name)
              where has_function_privilege(r.role_name, 'public.cash_rows_for_the_register_internal(uuid, jsonb)', 'execute')))::integer as the_piece_is_internal;
select 1 / (has_function_privilege('authenticated', 'public.mail_can_read_v1()', 'execute')
            and not has_function_privilege('anon', 'public.mail_can_read_v1()', 'execute'))::integer as the_server_can_ask;
