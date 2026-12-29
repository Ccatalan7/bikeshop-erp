select 1/(case when pg_get_functiondef('public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)'::regprocedure)
                    like '%expense_supplier_account_internal(v_tenant, p_supplier_id, p_supplier_name)%' then 1 else 0 end) as pregunta_al_proveedor;
select 1/(case when has_function_privilege('authenticated', 'public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)', 'execute')
                and not has_function_privilege('anon', 'public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.expense_supplier_account_internal(uuid, uuid, text)', 'execute')
           then 1 else 0 end) as solo_con_sesion;
