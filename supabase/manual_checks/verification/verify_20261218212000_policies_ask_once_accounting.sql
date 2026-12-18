-- Verifica 20261218212000_policies_ask_once_accounting.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Ninguna política del lote llama ya una ayudante con una columna de la fila.
select 1 / (not exists (
  select 1 from pg_policies p
   where p.schemaname = 'public'
     and (p.tablename, p.policyname) in (values
       ('bank_reconciliation_allocations', 'bank_reconciliation_allocations_accounting_read'),
       ('bank_reconciliation_operations', 'bank_reconciliation_operations_accounting_read'),
       ('bank_reconciliation_row_decisions', 'bank_reconciliation_decisions_accounting_read'),
       ('bank_reconciliation_rules', 'bank_reconciliation_rules_accounting_read'),
       ('bank_reconciliation_sessions', 'bank_reconciliation_sessions_accounting_read'),
       ('bank_statement_imports', 'bank_statement_imports_accounting_read'),
       ('bank_statement_rows', 'bank_statement_rows_accounting_read'),
       ('bill_settlements', 'bill_settlements_read'),
       ('business_sites', 'business_sites_delete'),
       ('business_sites', 'business_sites_insert'),
       ('business_sites', 'business_sites_update'),
       ('journal_entries', 'journal_entries_delete_accounting'),
       ('journal_entries', 'journal_entries_insert_accounting'),
       ('journal_entries', 'journal_entries_update_accounting'),
       ('journal_lines', 'journal_lines_delete_accounting'),
       ('journal_lines', 'journal_lines_insert_accounting'),
       ('journal_lines', 'journal_lines_update_accounting'),
       ('month_closings', 'month_closings_read'),
       ('payment_terminal_profile_operations', 'payment_terminal_operations_accounting_read'),
       ('payment_terminal_profiles', 'payment_terminal_profiles_accounting_read'),
       ('payment_terminal_settlements', 'payment_terminal_settlements_accounting_read'),
       ('payment_terminal_terms', 'payment_terminal_terms_accounting_read'),
       ('planned_bills', 'planned_bills_read'),
       ('website_blocks', 'website_blocks_delete'),
       ('website_blocks', 'website_blocks_insert'),
       ('website_blocks', 'website_blocks_select'),
       ('website_blocks', 'website_blocks_update'),
       ('website_navigation', 'website_navigation_delete'),
       ('website_navigation', 'website_navigation_insert'),
       ('website_navigation', 'website_navigation_update'),
       ('website_pages', 'website_pages_delete'),
       ('website_pages', 'website_pages_insert'),
       ('website_pages', 'website_pages_select'),
       ('website_pages', 'website_pages_update'),
       ('website_settings', 'website_settings_authorized_delete'),
       ('website_settings', 'website_settings_authorized_insert'),
       ('website_settings', 'website_settings_authorized_update'))
     and coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') ~
         '(is_active_tenant_member|messaging_is_staff_in_tenant|can_manage_tenant_accounting|can_edit_tenant_settings|can_manage_tenant_hr|can_manage_tenant_payroll)\([a-z_.]*tenant_id\)'))::integer
       as sin_llamadas_por_fila;

-- Las 37 siguen ahí, con las listas.
select 1 / (count(*) = 37)::integer as todas_con_lista
  from pg_policies p
 where p.schemaname = 'public'
   and (p.tablename, p.policyname) in (values
     ('bank_reconciliation_allocations', 'bank_reconciliation_allocations_accounting_read'),
     ('bank_reconciliation_operations', 'bank_reconciliation_operations_accounting_read'),
     ('bank_reconciliation_row_decisions', 'bank_reconciliation_decisions_accounting_read'),
     ('bank_reconciliation_rules', 'bank_reconciliation_rules_accounting_read'),
     ('bank_reconciliation_sessions', 'bank_reconciliation_sessions_accounting_read'),
     ('bank_statement_imports', 'bank_statement_imports_accounting_read'),
     ('bank_statement_rows', 'bank_statement_rows_accounting_read'),
     ('bill_settlements', 'bill_settlements_read'),
     ('business_sites', 'business_sites_delete'),
     ('business_sites', 'business_sites_insert'),
     ('business_sites', 'business_sites_update'),
     ('journal_entries', 'journal_entries_delete_accounting'),
     ('journal_entries', 'journal_entries_insert_accounting'),
     ('journal_entries', 'journal_entries_update_accounting'),
     ('journal_lines', 'journal_lines_delete_accounting'),
     ('journal_lines', 'journal_lines_insert_accounting'),
     ('journal_lines', 'journal_lines_update_accounting'),
     ('month_closings', 'month_closings_read'),
     ('payment_terminal_profile_operations', 'payment_terminal_operations_accounting_read'),
     ('payment_terminal_profiles', 'payment_terminal_profiles_accounting_read'),
     ('payment_terminal_settlements', 'payment_terminal_settlements_accounting_read'),
     ('payment_terminal_terms', 'payment_terminal_terms_accounting_read'),
     ('planned_bills', 'planned_bills_read'),
     ('website_blocks', 'website_blocks_delete'),
     ('website_blocks', 'website_blocks_insert'),
     ('website_blocks', 'website_blocks_select'),
     ('website_blocks', 'website_blocks_update'),
     ('website_navigation', 'website_navigation_delete'),
     ('website_navigation', 'website_navigation_insert'),
     ('website_navigation', 'website_navigation_update'),
     ('website_pages', 'website_pages_delete'),
     ('website_pages', 'website_pages_insert'),
     ('website_pages', 'website_pages_select'),
     ('website_pages', 'website_pages_update'),
     ('website_settings', 'website_settings_authorized_delete'),
     ('website_settings', 'website_settings_authorized_insert'),
     ('website_settings', 'website_settings_authorized_update'))
   and coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') ~ '\mrls_(member|accounting|settings|hr|payroll)_';

-- Las listas existen y sólo las ejecuta authenticated.
select 1 / (count(*) = 5 and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
            and not bool_or(has_function_privilege('anon', p.oid, 'execute')))::integer as listas
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('rls_member_tenant_ids', 'rls_accounting_tenant_ids',
                                              'rls_settings_tenant_ids', 'rls_hr_tenant_id', 'rls_payroll_tenant_id');
