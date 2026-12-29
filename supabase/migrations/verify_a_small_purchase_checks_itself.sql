select 1/(case when public.expense_names_a_part_internal('x1 cadena 10v')
                and not public.expense_names_a_part_internal('llave allen 14mm') then 1 else 0 end) as reconoce_un_repuesto;
select 1/(case when has_function_privilege('authenticated', 'public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)', 'execute')
                and not has_function_privilege('anon', 'public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.expense_already_noted_internal(uuid, uuid, text, numeric, date, text, uuid)', 'execute')
           then 1 else 0 end) as solo_con_sesion;
select 1/(case when not exists (
    select 1 from public.accounts account
     where account.code = '5102' and account.type = 'expense' and account.is_active
       and not exists (select 1 from public.expense_categories category
                        where category.tenant_id = account.tenant_id and category.default_account_id = account.id)) then 1 else 0 end) as cada_cuenta_con_su_categoria;
