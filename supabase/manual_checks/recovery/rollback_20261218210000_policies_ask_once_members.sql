-- Vuelta atrás de 20261218210000_policies_ask_once_members.sql: cada política vuelve a su definición de antes.
-- Si esta migración no fue la última aplicada de su serie, se deshacen primero las siguientes.
begin;

set local lock_timeout = '3s';

-- Los candados de todas las tablas del lote, de una vez y sin esperar. Con tráfico,
-- tomarlos uno a uno en cada ALTER POLICY chocó con una consulta de la app que leía dos
-- de estas tablas (deadlock en el ensayo del 2026-12-18). Si alguna está ocupada, esto
-- falla al tiro sin cambiar nada y se reintenta: nunca se espera con otra tabla tomada.
lock table public."bikes",
  public."business_sites",
  public."customer_addresses",
  public."customers",
  public."external_parties",
  public."external_party_identifiers",
  public."journal_entries",
  public."journal_lines",
  public."mechanic_job_delivery_documents",
  public."mechanic_jobs",
  public."online_order_items",
  public."online_order_shipments",
  public."online_orders",
  public."operational_nature_definitions",
  public."purchase_invoice_lines",
  public."received_tax_documents",
  public."supplier_accounting_evidence",
  public."supplier_accounting_policies",
  public."supplier_accounting_policy_versions",
  public."supplier_accounting_rules",
  public."supplier_brands",
  public."supplier_capability_definitions",
  public."supplier_classification_candidates",
  public."supplier_data_quality_candidates",
  public."supplier_engagement_versions",
  public."supplier_engagements",
  public."supplier_relationship_capabilities",
  public."supplier_relationship_roles",
  public."supplier_relationship_tags",
  public."supplier_role_definitions",
  public."supplier_tag_definitions" in access exclusive mode nowait;

alter policy "bikes_delete" on public."bikes"
  using (is_active_tenant_member(tenant_id));
alter policy "bikes_insert" on public."bikes"
  with check (is_active_tenant_member(tenant_id));
alter policy "bikes_select" on public."bikes"
  using (is_active_tenant_member(tenant_id));
alter policy "bikes_update" on public."bikes"
  using (is_active_tenant_member(tenant_id))
  with check (is_active_tenant_member(tenant_id));
alter policy "business_sites_select" on public."business_sites"
  using (is_active_tenant_member(tenant_id));
alter policy "customer_addresses_delete" on public."customer_addresses"
  using (is_active_tenant_member(tenant_id));
alter policy "customer_addresses_insert" on public."customer_addresses"
  with check (is_active_tenant_member(tenant_id));
alter policy "customer_addresses_select" on public."customer_addresses"
  using (is_active_tenant_member(tenant_id));
alter policy "customer_addresses_update" on public."customer_addresses"
  using (is_active_tenant_member(tenant_id))
  with check (is_active_tenant_member(tenant_id));
alter policy "customers_delete_staff_tenant" on public."customers"
  using (is_active_tenant_member(tenant_id));
alter policy "customers_insert_staff_tenant" on public."customers"
  with check (is_active_tenant_member(tenant_id));
alter policy "customers_read_staff_or_self" on public."customers"
  using ((is_active_tenant_member(tenant_id) OR ((auth_user_id = ( SELECT auth.uid() AS uid)) AND (is_active IS TRUE) AND is_tenant_active(tenant_id))));
alter policy "customers_update_staff_or_self" on public."customers"
  using ((is_active_tenant_member(tenant_id) OR ((auth_user_id = ( SELECT auth.uid() AS uid)) AND (is_active IS TRUE) AND is_tenant_active(tenant_id))))
  with check ((is_active_tenant_member(tenant_id) OR ((auth_user_id = ( SELECT auth.uid() AS uid)) AND (is_active IS TRUE) AND is_tenant_active(tenant_id))));
alter policy "external_parties_select" on public."external_parties"
  using (is_active_tenant_member(tenant_id));
alter policy "external_party_identifiers_select" on public."external_party_identifiers"
  using (is_active_tenant_member(tenant_id));
alter policy "journal_entries_read_tenant" on public."journal_entries"
  using (is_active_tenant_member(tenant_id));
alter policy "journal_lines_read_tenant" on public."journal_lines"
  using (is_active_tenant_member(tenant_id));
alter policy "mechanic_job_delivery_documents_select" on public."mechanic_job_delivery_documents"
  using (is_active_tenant_member(tenant_id));
alter policy "mechanic_jobs_delete" on public."mechanic_jobs"
  using (is_active_tenant_member(tenant_id));
alter policy "mechanic_jobs_insert" on public."mechanic_jobs"
  with check (is_active_tenant_member(tenant_id));
alter policy "mechanic_jobs_select" on public."mechanic_jobs"
  using (is_active_tenant_member(tenant_id));
alter policy "mechanic_jobs_update" on public."mechanic_jobs"
  using (is_active_tenant_member(tenant_id))
  with check (is_active_tenant_member(tenant_id));
alter policy "online_order_items_select" on public."online_order_items"
  using (is_active_tenant_member(tenant_id));
alter policy "online_order_shipments_select" on public."online_order_shipments"
  using (is_active_tenant_member(tenant_id));
alter policy "online_orders_select" on public."online_orders"
  using (is_active_tenant_member(tenant_id));
alter policy "operational_nature_definitions_select" on public."operational_nature_definitions"
  using (is_active_tenant_member(tenant_id));
alter policy "purchase_invoice_lines_select" on public."purchase_invoice_lines"
  using (is_active_tenant_member(tenant_id));
alter policy "received_tax_documents_select" on public."received_tax_documents"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_accounting_evidence_select" on public."supplier_accounting_evidence"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_accounting_policies_select" on public."supplier_accounting_policies"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_accounting_policy_versions_select" on public."supplier_accounting_policy_versions"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_accounting_rules_select" on public."supplier_accounting_rules"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_brands_tenant_read" on public."supplier_brands"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_capability_definitions_select" on public."supplier_capability_definitions"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_classification_candidates_select" on public."supplier_classification_candidates"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_data_quality_candidates_select" on public."supplier_data_quality_candidates"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_engagement_versions_select" on public."supplier_engagement_versions"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_engagements_select" on public."supplier_engagements"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_relationship_capabilities_select" on public."supplier_relationship_capabilities"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_relationship_roles_select" on public."supplier_relationship_roles"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_relationship_tags_select" on public."supplier_relationship_tags"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_role_definitions_select" on public."supplier_role_definitions"
  using (is_active_tenant_member(tenant_id));
alter policy "supplier_tag_definitions_select" on public."supplier_tag_definitions"
  using (is_active_tenant_member(tenant_id));

-- Las listas se van sólo si ninguna política las usa.
do $$
begin
  if exists (select 1 from pg_policies where coalesce(qual, '') || coalesce(with_check, '') ~ '\mrls_(member|accounting|settings|hr|payroll)_') then
    raise exception 'todavía hay políticas que usan las listas: deshacer primero 211000 a 213000';
  end if;
end
$$;
drop function if exists public.rls_member_tenant_ids();
drop function if exists public.rls_accounting_tenant_ids();
drop function if exists public.rls_settings_tenant_ids();
drop function if exists public.rls_hr_tenant_id();
drop function if exists public.rls_payroll_tenant_id();

commit;
