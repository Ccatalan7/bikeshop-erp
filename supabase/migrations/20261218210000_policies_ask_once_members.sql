-- Las políticas preguntan una vez por consulta: miembros del taller (R-121, 2026-12-18).
--
-- Estas políticas llamaban una ayudante con el `tenant_id` de la fila
-- (`is_active_tenant_member(tenant_id)` y sus hermanas), y Postgres la evaluaba en cada
-- fila. La lista de clientes como la pide la app (1.843 filas) tardaba 43 ms en la base,
-- con 3.808 lecturas de bloques; con la lista de talleres calculada una vez, 3 ms y 50.
-- Supabase recomienda lo mismo: comparar la columna contra datos fijos calculados una vez
-- (https://supabase.com/docs/guides/troubleshooting/rls-performance-and-best-practices-Z5Jjwv).
--
-- Cada llamada `ayudante(x)` se reemplaza por `COALESCE((x = ANY ((SELECT public.rls_lista())::uuid[])), false)`
-- (o `= (SELECT public.rls_uno())` donde la ayudante sólo podía responder un taller). Nada más de
-- la política cambia: ni los OR, ni el `with check`, ni las restrictivas. Las ayudantes
-- viejas quedan, porque las llaman funciones.
--   - Generado desde `pg_policies` de producción; antes de cambiar nada se comprueba la
--     huella de cada definición y, si una cambió, no se aplica ninguna.
--   - La equivalencia está probada ayudante por ayudante para cada tipo de usuario
--     (supabase/tests/policies_ask_once.sql) y el texto, carácter por carácter, al generarlo.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218210000_policies_ask_once_members.sql

begin;

set local lock_timeout = '3s';

-- Las listas, calculadas una vez por consulta. Van en `public`, como las ayudantes que
-- reemplazan: los respaldos, la copia con forma de producción y la validación vuelcan
-- `public`, `private` y `assistant_runtime`, y una política que dependiera de otro esquema
-- rompería una restauración. Sólo las ejecuta `authenticated`, el único rol de estas
-- políticas; por la API devolverían los talleres del propio usuario.

-- Talleres activos donde el usuario tiene un perfil activo. Es lo que respondía
-- `is_active_tenant_member(t)` y `messaging_is_staff_in_tenant(t)` para cada t.
create or replace function public.rls_member_tenant_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(profile.tenant_id), '{}'::uuid[])
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
   where profile.user_id = auth.uid()
     and profile.is_active is true
$$;

-- `can_manage_tenant_accounting(t)`.
create or replace function public.rls_accounting_tenant_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(profile.tenant_id), '{}'::uuid[])
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
   where profile.user_id = auth.uid()
     and profile.is_active is true
     and (profile.role in ('admin', 'manager', 'accountant')
          or profile.permissions @> '{"access_accounting": true}'::jsonb)
$$;

-- `can_edit_tenant_settings(t)`.
create or replace function public.rls_settings_tenant_ids()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(profile.tenant_id), '{}'::uuid[])
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
   where profile.user_id = auth.uid()
     and profile.is_active is true
     and (profile.role = 'admin' or profile.permissions @> '{"edit_settings": true}'::jsonb)
$$;

-- `can_manage_tenant_hr(t)` era `t = erp_member_tenant_id() and can_manage_tenant_users(t)`:
-- el único taller posible es el del miembro del ERP.
create or replace function public.rls_hr_tenant_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.can_manage_tenant_users(public.erp_member_tenant_id()) then public.erp_member_tenant_id() end
$$;

-- `can_manage_tenant_payroll(t)`: lo mismo con `can_manage_tenant_accounting`.
create or replace function public.rls_payroll_tenant_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.can_manage_tenant_accounting(public.erp_member_tenant_id()) then public.erp_member_tenant_id() end
$$;

revoke all on function public.rls_member_tenant_ids() from public, anon, service_role;
revoke all on function public.rls_accounting_tenant_ids() from public, anon, service_role;
revoke all on function public.rls_settings_tenant_ids() from public, anon, service_role;
revoke all on function public.rls_hr_tenant_id() from public, anon, service_role;
revoke all on function public.rls_payroll_tenant_id() from public, anon, service_role;
grant execute on function public.rls_member_tenant_ids() to authenticated;
grant execute on function public.rls_accounting_tenant_ids() to authenticated;
grant execute on function public.rls_settings_tenant_ids() to authenticated;
grant execute on function public.rls_hr_tenant_id() to authenticated;
grant execute on function public.rls_payroll_tenant_id() to authenticated;

-- Las definiciones siguen siendo las que se leyeron al generar esto.
do $guard$
declare
  v record;
begin
  for v in select * from (values
      ('bikes', 'bikes_delete', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bikes', 'bikes_insert', 'd41d8cd98f00b204e9800998ecf8427e', 'a48b533643548757afbb47e75790cc71'),
      ('bikes', 'bikes_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bikes', 'bikes_update', 'a48b533643548757afbb47e75790cc71', 'a48b533643548757afbb47e75790cc71'),
      ('business_sites', 'business_sites_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('customer_addresses', 'customer_addresses_delete', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('customer_addresses', 'customer_addresses_insert', 'd41d8cd98f00b204e9800998ecf8427e', 'a48b533643548757afbb47e75790cc71'),
      ('customer_addresses', 'customer_addresses_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('customer_addresses', 'customer_addresses_update', 'a48b533643548757afbb47e75790cc71', 'a48b533643548757afbb47e75790cc71'),
      ('customers', 'customers_delete_staff_tenant', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('customers', 'customers_insert_staff_tenant', 'd41d8cd98f00b204e9800998ecf8427e', 'a48b533643548757afbb47e75790cc71'),
      ('customers', 'customers_read_staff_or_self', '44566f381f1d4f478f1cf7858bca0dbe', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('customers', 'customers_update_staff_or_self', '44566f381f1d4f478f1cf7858bca0dbe', '44566f381f1d4f478f1cf7858bca0dbe'),
      ('external_parties', 'external_parties_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('external_party_identifiers', 'external_party_identifiers_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('journal_entries', 'journal_entries_read_tenant', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('journal_lines', 'journal_lines_read_tenant', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mechanic_job_delivery_documents', 'mechanic_job_delivery_documents_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mechanic_jobs', 'mechanic_jobs_delete', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mechanic_jobs', 'mechanic_jobs_insert', 'd41d8cd98f00b204e9800998ecf8427e', 'a48b533643548757afbb47e75790cc71'),
      ('mechanic_jobs', 'mechanic_jobs_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mechanic_jobs', 'mechanic_jobs_update', 'a48b533643548757afbb47e75790cc71', 'a48b533643548757afbb47e75790cc71'),
      ('online_order_items', 'online_order_items_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('online_order_shipments', 'online_order_shipments_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('online_orders', 'online_orders_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('operational_nature_definitions', 'operational_nature_definitions_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('purchase_invoice_lines', 'purchase_invoice_lines_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('received_tax_documents', 'received_tax_documents_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_accounting_evidence', 'supplier_accounting_evidence_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_accounting_policies', 'supplier_accounting_policies_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_accounting_policy_versions', 'supplier_accounting_policy_versions_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_accounting_rules', 'supplier_accounting_rules_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_brands', 'supplier_brands_tenant_read', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_capability_definitions', 'supplier_capability_definitions_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_classification_candidates', 'supplier_classification_candidates_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_data_quality_candidates', 'supplier_data_quality_candidates_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_engagement_versions', 'supplier_engagement_versions_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_engagements', 'supplier_engagements_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_relationship_capabilities', 'supplier_relationship_capabilities_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_relationship_roles', 'supplier_relationship_roles_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_relationship_tags', 'supplier_relationship_tags_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_role_definitions', 'supplier_role_definitions_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('supplier_tag_definitions', 'supplier_tag_definitions_select', 'a48b533643548757afbb47e75790cc71', 'd41d8cd98f00b204e9800998ecf8427e')
    ) expected(tbl, pol, q_md5, w_md5)
  loop
    if not exists (
      select 1 from pg_policies p
       where p.schemaname = 'public' and p.tablename = v.tbl and p.policyname = v.pol
         and md5(coalesce(p.qual, '')) = v.q_md5 and md5(coalesce(p.with_check, '')) = v.w_md5) then
      raise exception '20261218210000_policies_ask_once_members: la política % de % cambió desde que se generó', v.pol, v.tbl;
    end if;
  end loop;
end
$guard$;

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
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "bikes_insert" on public."bikes"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "bikes_select" on public."bikes"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "bikes_update" on public."bikes"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "business_sites_select" on public."business_sites"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customer_addresses_delete" on public."customer_addresses"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customer_addresses_insert" on public."customer_addresses"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customer_addresses_select" on public."customer_addresses"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customer_addresses_update" on public."customer_addresses"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customers_delete_staff_tenant" on public."customers"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customers_insert_staff_tenant" on public."customers"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "customers_read_staff_or_self" on public."customers"
  using ((COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) OR ((auth_user_id = ( SELECT auth.uid() AS uid)) AND (is_active IS TRUE) AND is_tenant_active(tenant_id))));
alter policy "customers_update_staff_or_self" on public."customers"
  using ((COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) OR ((auth_user_id = ( SELECT auth.uid() AS uid)) AND (is_active IS TRUE) AND is_tenant_active(tenant_id))))
  with check ((COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) OR ((auth_user_id = ( SELECT auth.uid() AS uid)) AND (is_active IS TRUE) AND is_tenant_active(tenant_id))));
alter policy "external_parties_select" on public."external_parties"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "external_party_identifiers_select" on public."external_party_identifiers"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "journal_entries_read_tenant" on public."journal_entries"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "journal_lines_read_tenant" on public."journal_lines"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mechanic_job_delivery_documents_select" on public."mechanic_job_delivery_documents"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mechanic_jobs_delete" on public."mechanic_jobs"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mechanic_jobs_insert" on public."mechanic_jobs"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mechanic_jobs_select" on public."mechanic_jobs"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mechanic_jobs_update" on public."mechanic_jobs"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "online_order_items_select" on public."online_order_items"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "online_order_shipments_select" on public."online_order_shipments"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "online_orders_select" on public."online_orders"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "operational_nature_definitions_select" on public."operational_nature_definitions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "purchase_invoice_lines_select" on public."purchase_invoice_lines"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "received_tax_documents_select" on public."received_tax_documents"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_accounting_evidence_select" on public."supplier_accounting_evidence"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_accounting_policies_select" on public."supplier_accounting_policies"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_accounting_policy_versions_select" on public."supplier_accounting_policy_versions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_accounting_rules_select" on public."supplier_accounting_rules"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_brands_tenant_read" on public."supplier_brands"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_capability_definitions_select" on public."supplier_capability_definitions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_classification_candidates_select" on public."supplier_classification_candidates"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_data_quality_candidates_select" on public."supplier_data_quality_candidates"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_engagement_versions_select" on public."supplier_engagement_versions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_engagements_select" on public."supplier_engagements"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_relationship_capabilities_select" on public."supplier_relationship_capabilities"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_relationship_roles_select" on public."supplier_relationship_roles"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_relationship_tags_select" on public."supplier_relationship_tags"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_role_definitions_select" on public."supplier_role_definitions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "supplier_tag_definitions_select" on public."supplier_tag_definitions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));

commit;
