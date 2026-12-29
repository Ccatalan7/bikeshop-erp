-- Comprobación de 20261230110000: cada línea se divide por cero si no se cumple.
select 1 / ((select count(*) from pg_policy p where p.polname = 'needs_purchases' and not p.polpermissive) = 22)::integer as purchases_and_expenses_ask;
select 1 / (not exists (select 1 from pg_policy p join pg_class c on c.oid = p.polrelid
              where p.polname = 'needs_accounting' and c.relname ~ '^(purchase_|expense|accounts$|received_tax|external_part)'
                and c.relname <> 'expense_aggregate_save_operations'))::integer as none_was_left_behind;
select 1 / ((select count(*) from pg_policy p join pg_class c on c.oid = p.polrelid
              where p.polname = 'needs_accounting' and c.relname in ('journal_entries', 'journal_lines', 'cash_counts', 'f29_declarations')) = 4)::integer as the_books_stay_closed;
select 1 / ((select count(*) from pg_policy p where p.polname in ('delete_needs_own', 'delete_needs_accounting')) = 8)::integer as deleting_asks_too;
select 1 / ((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
              and p.proname in ('save_expense_aggregate', 'rebuild_expense_journal_entry') and p.prosrc like '%require_expense_internal(p_expense_id)%') = 2)::integer as an_expense_is_of_who_wrote_it;
select 1 / ((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
              and p.proname in ('create_purchase_credit_note', 'resolve_purchase_receipt_with_credit_note', 'resolve_purchase_receipt_with_documented_loss',
                                'create_purchase_supplier_refund') and p.prosrc like '%require_accounting_internal()%') = 4)::integer as money_back_is_for_the_books;
select 1 / (public.erp_notice_permission_internal('/purchases/cart/x') = 'purchases'
            and public.erp_notice_permission_internal('/purchases/box/x') is null
            and public.erp_notice_permission_internal('/website/orders?order=x') is null
            and public.erp_notice_permission_internal('/website') = 'settings'
            and public.erp_notice_permission_internal('/accounting/expenses/x') = 'accounting')::integer as each_screen_says_its_permission;
select 1 / (has_function_privilege('authenticated', 'public.purchase_budget_v1()', 'execute')
            and not has_function_privilege('anon', 'public.purchase_budget_v1()', 'execute')
            and not has_function_privilege('authenticated', 'public.require_expense_internal(uuid)', 'execute')
            and not has_function_privilege('authenticated', 'public.require_purchases_internal()', 'execute'))::integer as grants;
