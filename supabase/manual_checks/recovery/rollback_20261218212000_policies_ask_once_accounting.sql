-- Vuelta atrás de 20261218212000_policies_ask_once_accounting.sql: cada política vuelve a su definición de antes.
-- Si esta migración no fue la última aplicada de su serie, se deshacen primero las siguientes.
begin;

set local lock_timeout = '3s';

-- Los candados de todas las tablas del lote, de una vez y sin esperar. Con tráfico,
-- tomarlos uno a uno en cada ALTER POLICY chocó con una consulta de la app que leía dos
-- de estas tablas (deadlock en el ensayo del 2026-12-18). Si alguna está ocupada, esto
-- falla al tiro sin cambiar nada y se reintenta: nunca se espera con otra tabla tomada.
lock table public."bank_reconciliation_allocations",
  public."bank_reconciliation_operations",
  public."bank_reconciliation_row_decisions",
  public."bank_reconciliation_rules",
  public."bank_reconciliation_sessions",
  public."bank_statement_imports",
  public."bank_statement_rows",
  public."bill_settlements",
  public."business_sites",
  public."journal_entries",
  public."journal_lines",
  public."month_closings",
  public."payment_terminal_profile_operations",
  public."payment_terminal_profiles",
  public."payment_terminal_settlements",
  public."payment_terminal_terms",
  public."planned_bills",
  public."website_blocks",
  public."website_navigation",
  public."website_pages",
  public."website_settings" in access exclusive mode nowait;

alter policy "bank_reconciliation_allocations_accounting_read" on public."bank_reconciliation_allocations"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bank_reconciliation_operations_accounting_read" on public."bank_reconciliation_operations"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bank_reconciliation_decisions_accounting_read" on public."bank_reconciliation_row_decisions"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bank_reconciliation_rules_accounting_read" on public."bank_reconciliation_rules"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bank_reconciliation_sessions_accounting_read" on public."bank_reconciliation_sessions"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bank_statement_imports_accounting_read" on public."bank_statement_imports"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bank_statement_rows_accounting_read" on public."bank_statement_rows"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "bill_settlements_read" on public."bill_settlements"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT can_manage_tenant_accounting(bill_settlements.tenant_id) AS can_manage_tenant_accounting)));
alter policy "business_sites_delete" on public."business_sites"
  using (can_edit_tenant_settings(tenant_id));
alter policy "business_sites_insert" on public."business_sites"
  with check (can_edit_tenant_settings(tenant_id));
alter policy "business_sites_update" on public."business_sites"
  using (can_edit_tenant_settings(tenant_id))
  with check (can_edit_tenant_settings(tenant_id));
alter policy "journal_entries_delete_accounting" on public."journal_entries"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "journal_entries_insert_accounting" on public."journal_entries"
  with check (can_manage_tenant_accounting(tenant_id));
alter policy "journal_entries_update_accounting" on public."journal_entries"
  using (can_manage_tenant_accounting(tenant_id))
  with check (can_manage_tenant_accounting(tenant_id));
alter policy "journal_lines_delete_accounting" on public."journal_lines"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "journal_lines_insert_accounting" on public."journal_lines"
  with check ((can_manage_tenant_accounting(tenant_id) AND (EXISTS ( SELECT 1
   FROM journal_entries entry
  WHERE ((entry.id = journal_lines.entry_id) AND (entry.tenant_id = journal_lines.tenant_id))))));
alter policy "journal_lines_update_accounting" on public."journal_lines"
  using (can_manage_tenant_accounting(tenant_id))
  with check ((can_manage_tenant_accounting(tenant_id) AND (EXISTS ( SELECT 1
   FROM journal_entries entry
  WHERE ((entry.id = journal_lines.entry_id) AND (entry.tenant_id = journal_lines.tenant_id))))));
alter policy "month_closings_read" on public."month_closings"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT can_manage_tenant_accounting(month_closings.tenant_id) AS can_manage_tenant_accounting)));
alter policy "payment_terminal_operations_accounting_read" on public."payment_terminal_profile_operations"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "payment_terminal_profiles_accounting_read" on public."payment_terminal_profiles"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "payment_terminal_settlements_accounting_read" on public."payment_terminal_settlements"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "payment_terminal_terms_accounting_read" on public."payment_terminal_terms"
  using (can_manage_tenant_accounting(tenant_id));
alter policy "planned_bills_read" on public."planned_bills"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT can_manage_tenant_accounting(planned_bills.tenant_id) AS can_manage_tenant_accounting)));
alter policy "website_blocks_delete" on public."website_blocks"
  using (can_edit_tenant_settings(tenant_id));
alter policy "website_blocks_insert" on public."website_blocks"
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_blocks_select" on public."website_blocks"
  using (can_edit_tenant_settings(tenant_id));
alter policy "website_blocks_update" on public."website_blocks"
  using (can_edit_tenant_settings(tenant_id))
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_navigation_delete" on public."website_navigation"
  using (can_edit_tenant_settings(tenant_id));
alter policy "website_navigation_insert" on public."website_navigation"
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_navigation_update" on public."website_navigation"
  using (can_edit_tenant_settings(tenant_id))
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_pages_delete" on public."website_pages"
  using ((can_edit_tenant_settings(tenant_id) AND (is_system = false)));
alter policy "website_pages_insert" on public."website_pages"
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_pages_select" on public."website_pages"
  using (((is_published IS TRUE) OR can_edit_tenant_settings(tenant_id)));
alter policy "website_pages_update" on public."website_pages"
  using (can_edit_tenant_settings(tenant_id))
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_settings_authorized_delete" on public."website_settings"
  using (can_edit_tenant_settings(tenant_id));
alter policy "website_settings_authorized_insert" on public."website_settings"
  with check (can_edit_tenant_settings(tenant_id));
alter policy "website_settings_authorized_update" on public."website_settings"
  using (can_edit_tenant_settings(tenant_id))
  with check (can_edit_tenant_settings(tenant_id));

commit;
