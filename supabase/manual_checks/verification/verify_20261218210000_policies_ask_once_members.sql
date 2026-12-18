-- Verifica 20261218210000_policies_ask_once_members.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Ninguna política del lote llama ya una ayudante con una columna de la fila.
select 1 / (not exists (
  select 1 from pg_policies p
   where p.schemaname = 'public'
     and (p.tablename, p.policyname) in (values
       ('bikes', 'bikes_delete'),
       ('bikes', 'bikes_insert'),
       ('bikes', 'bikes_select'),
       ('bikes', 'bikes_update'),
       ('business_sites', 'business_sites_select'),
       ('customer_addresses', 'customer_addresses_delete'),
       ('customer_addresses', 'customer_addresses_insert'),
       ('customer_addresses', 'customer_addresses_select'),
       ('customer_addresses', 'customer_addresses_update'),
       ('customers', 'customers_delete_staff_tenant'),
       ('customers', 'customers_insert_staff_tenant'),
       ('customers', 'customers_read_staff_or_self'),
       ('customers', 'customers_update_staff_or_self'),
       ('external_parties', 'external_parties_select'),
       ('external_party_identifiers', 'external_party_identifiers_select'),
       ('journal_entries', 'journal_entries_read_tenant'),
       ('journal_lines', 'journal_lines_read_tenant'),
       ('mechanic_job_delivery_documents', 'mechanic_job_delivery_documents_select'),
       ('mechanic_jobs', 'mechanic_jobs_delete'),
       ('mechanic_jobs', 'mechanic_jobs_insert'),
       ('mechanic_jobs', 'mechanic_jobs_select'),
       ('mechanic_jobs', 'mechanic_jobs_update'),
       ('online_order_items', 'online_order_items_select'),
       ('online_order_shipments', 'online_order_shipments_select'),
       ('online_orders', 'online_orders_select'),
       ('operational_nature_definitions', 'operational_nature_definitions_select'),
       ('purchase_invoice_lines', 'purchase_invoice_lines_select'),
       ('received_tax_documents', 'received_tax_documents_select'),
       ('supplier_accounting_evidence', 'supplier_accounting_evidence_select'),
       ('supplier_accounting_policies', 'supplier_accounting_policies_select'),
       ('supplier_accounting_policy_versions', 'supplier_accounting_policy_versions_select'),
       ('supplier_accounting_rules', 'supplier_accounting_rules_select'),
       ('supplier_brands', 'supplier_brands_tenant_read'),
       ('supplier_capability_definitions', 'supplier_capability_definitions_select'),
       ('supplier_classification_candidates', 'supplier_classification_candidates_select'),
       ('supplier_data_quality_candidates', 'supplier_data_quality_candidates_select'),
       ('supplier_engagement_versions', 'supplier_engagement_versions_select'),
       ('supplier_engagements', 'supplier_engagements_select'),
       ('supplier_relationship_capabilities', 'supplier_relationship_capabilities_select'),
       ('supplier_relationship_roles', 'supplier_relationship_roles_select'),
       ('supplier_relationship_tags', 'supplier_relationship_tags_select'),
       ('supplier_role_definitions', 'supplier_role_definitions_select'),
       ('supplier_tag_definitions', 'supplier_tag_definitions_select'))
     and coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') ~
         '(is_active_tenant_member|messaging_is_staff_in_tenant|can_manage_tenant_accounting|can_edit_tenant_settings|can_manage_tenant_hr|can_manage_tenant_payroll)\([a-z_.]*tenant_id\)'))::integer
       as sin_llamadas_por_fila;

-- Las 43 siguen ahí, con las listas.
select 1 / (count(*) = 43)::integer as todas_con_lista
  from pg_policies p
 where p.schemaname = 'public'
   and (p.tablename, p.policyname) in (values
     ('bikes', 'bikes_delete'),
     ('bikes', 'bikes_insert'),
     ('bikes', 'bikes_select'),
     ('bikes', 'bikes_update'),
     ('business_sites', 'business_sites_select'),
     ('customer_addresses', 'customer_addresses_delete'),
     ('customer_addresses', 'customer_addresses_insert'),
     ('customer_addresses', 'customer_addresses_select'),
     ('customer_addresses', 'customer_addresses_update'),
     ('customers', 'customers_delete_staff_tenant'),
     ('customers', 'customers_insert_staff_tenant'),
     ('customers', 'customers_read_staff_or_self'),
     ('customers', 'customers_update_staff_or_self'),
     ('external_parties', 'external_parties_select'),
     ('external_party_identifiers', 'external_party_identifiers_select'),
     ('journal_entries', 'journal_entries_read_tenant'),
     ('journal_lines', 'journal_lines_read_tenant'),
     ('mechanic_job_delivery_documents', 'mechanic_job_delivery_documents_select'),
     ('mechanic_jobs', 'mechanic_jobs_delete'),
     ('mechanic_jobs', 'mechanic_jobs_insert'),
     ('mechanic_jobs', 'mechanic_jobs_select'),
     ('mechanic_jobs', 'mechanic_jobs_update'),
     ('online_order_items', 'online_order_items_select'),
     ('online_order_shipments', 'online_order_shipments_select'),
     ('online_orders', 'online_orders_select'),
     ('operational_nature_definitions', 'operational_nature_definitions_select'),
     ('purchase_invoice_lines', 'purchase_invoice_lines_select'),
     ('received_tax_documents', 'received_tax_documents_select'),
     ('supplier_accounting_evidence', 'supplier_accounting_evidence_select'),
     ('supplier_accounting_policies', 'supplier_accounting_policies_select'),
     ('supplier_accounting_policy_versions', 'supplier_accounting_policy_versions_select'),
     ('supplier_accounting_rules', 'supplier_accounting_rules_select'),
     ('supplier_brands', 'supplier_brands_tenant_read'),
     ('supplier_capability_definitions', 'supplier_capability_definitions_select'),
     ('supplier_classification_candidates', 'supplier_classification_candidates_select'),
     ('supplier_data_quality_candidates', 'supplier_data_quality_candidates_select'),
     ('supplier_engagement_versions', 'supplier_engagement_versions_select'),
     ('supplier_engagements', 'supplier_engagements_select'),
     ('supplier_relationship_capabilities', 'supplier_relationship_capabilities_select'),
     ('supplier_relationship_roles', 'supplier_relationship_roles_select'),
     ('supplier_relationship_tags', 'supplier_relationship_tags_select'),
     ('supplier_role_definitions', 'supplier_role_definitions_select'),
     ('supplier_tag_definitions', 'supplier_tag_definitions_select'))
   and coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') ~ '\mrls_(member|accounting|settings|hr|payroll)_';

-- Las listas existen y sólo las ejecuta authenticated.
select 1 / (count(*) = 5 and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
            and not bool_or(has_function_privilege('anon', p.oid, 'execute')))::integer as listas
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('rls_member_tenant_ids', 'rls_accounting_tenant_ids',
                                              'rls_settings_tenant_ids', 'rls_hr_tenant_id', 'rls_payroll_tenant_id');
