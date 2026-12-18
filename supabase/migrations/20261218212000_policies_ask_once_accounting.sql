-- Las políticas preguntan una vez por consulta: contabilidad y ajustes (R-121, 2026-12-18).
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
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218212000_policies_ask_once_accounting.sql

begin;

set local lock_timeout = '3s';

-- Las definiciones siguen siendo las que se leyeron al generar esto.
do $guard$
declare
  v record;
begin
  for v in select * from (values
      ('bank_reconciliation_allocations', 'bank_reconciliation_allocations_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bank_reconciliation_operations', 'bank_reconciliation_operations_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bank_reconciliation_row_decisions', 'bank_reconciliation_decisions_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bank_reconciliation_rules', 'bank_reconciliation_rules_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bank_reconciliation_sessions', 'bank_reconciliation_sessions_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bank_statement_imports', 'bank_statement_imports_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bank_statement_rows', 'bank_statement_rows_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('bill_settlements', 'bill_settlements_read', 'e9d84ab0941215c39b048b0f0f5366b7', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('business_sites', 'business_sites_delete', '134608e98e75a3de17083b007fab5abf', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('business_sites', 'business_sites_insert', 'd41d8cd98f00b204e9800998ecf8427e', '134608e98e75a3de17083b007fab5abf'),
      ('business_sites', 'business_sites_update', '134608e98e75a3de17083b007fab5abf', '134608e98e75a3de17083b007fab5abf'),
      ('journal_entries', 'journal_entries_delete_accounting', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('journal_entries', 'journal_entries_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', 'e2e5079ef1763a1c5ec96e47869f8c26'),
      ('journal_entries', 'journal_entries_update_accounting', 'e2e5079ef1763a1c5ec96e47869f8c26', 'e2e5079ef1763a1c5ec96e47869f8c26'),
      ('journal_lines', 'journal_lines_delete_accounting', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('journal_lines', 'journal_lines_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', 'bfb3e6b565e2a4569c3c5c6f76889669'),
      ('journal_lines', 'journal_lines_update_accounting', 'e2e5079ef1763a1c5ec96e47869f8c26', 'bfb3e6b565e2a4569c3c5c6f76889669'),
      ('month_closings', 'month_closings_read', 'c19eab3d6ba5a2d8b11444d49984a76e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payment_terminal_profile_operations', 'payment_terminal_operations_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payment_terminal_profiles', 'payment_terminal_profiles_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payment_terminal_settlements', 'payment_terminal_settlements_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payment_terminal_terms', 'payment_terminal_terms_accounting_read', 'e2e5079ef1763a1c5ec96e47869f8c26', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('planned_bills', 'planned_bills_read', '65302eed36debb850c1c49de5dde11f7', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_blocks', 'website_blocks_delete', '134608e98e75a3de17083b007fab5abf', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_blocks', 'website_blocks_insert', 'd41d8cd98f00b204e9800998ecf8427e', '134608e98e75a3de17083b007fab5abf'),
      ('website_blocks', 'website_blocks_select', '134608e98e75a3de17083b007fab5abf', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_blocks', 'website_blocks_update', '134608e98e75a3de17083b007fab5abf', '134608e98e75a3de17083b007fab5abf'),
      ('website_navigation', 'website_navigation_delete', '134608e98e75a3de17083b007fab5abf', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_navigation', 'website_navigation_insert', 'd41d8cd98f00b204e9800998ecf8427e', '134608e98e75a3de17083b007fab5abf'),
      ('website_navigation', 'website_navigation_update', '134608e98e75a3de17083b007fab5abf', '134608e98e75a3de17083b007fab5abf'),
      ('website_pages', 'website_pages_delete', '6df5ead6d0aa978b159f41fc35c84248', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_pages', 'website_pages_insert', 'd41d8cd98f00b204e9800998ecf8427e', '134608e98e75a3de17083b007fab5abf'),
      ('website_pages', 'website_pages_select', 'ff0d9c69d9c64750c7fed1a02e3df079', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_pages', 'website_pages_update', '134608e98e75a3de17083b007fab5abf', '134608e98e75a3de17083b007fab5abf'),
      ('website_settings', 'website_settings_authorized_delete', '134608e98e75a3de17083b007fab5abf', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('website_settings', 'website_settings_authorized_insert', 'd41d8cd98f00b204e9800998ecf8427e', '134608e98e75a3de17083b007fab5abf'),
      ('website_settings', 'website_settings_authorized_update', '134608e98e75a3de17083b007fab5abf', '134608e98e75a3de17083b007fab5abf')
    ) expected(tbl, pol, q_md5, w_md5)
  loop
    if not exists (
      select 1 from pg_policies p
       where p.schemaname = 'public' and p.tablename = v.tbl and p.policyname = v.pol
         and md5(coalesce(p.qual, '')) = v.q_md5 and md5(coalesce(p.with_check, '')) = v.w_md5) then
      raise exception '20261218212000_policies_ask_once_accounting: la política % de % cambió desde que se generó', v.pol, v.tbl;
    end if;
  end loop;
end
$guard$;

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
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bank_reconciliation_operations_accounting_read" on public."bank_reconciliation_operations"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bank_reconciliation_decisions_accounting_read" on public."bank_reconciliation_row_decisions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bank_reconciliation_rules_accounting_read" on public."bank_reconciliation_rules"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bank_reconciliation_sessions_accounting_read" on public."bank_reconciliation_sessions"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bank_statement_imports_accounting_read" on public."bank_statement_imports"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bank_statement_rows_accounting_read" on public."bank_statement_rows"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "bill_settlements_read" on public."bill_settlements"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT COALESCE((bill_settlements.tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false) AS can_manage_tenant_accounting)));
alter policy "business_sites_delete" on public."business_sites"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "business_sites_insert" on public."business_sites"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "business_sites_update" on public."business_sites"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "journal_entries_delete_accounting" on public."journal_entries"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "journal_entries_insert_accounting" on public."journal_entries"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "journal_entries_update_accounting" on public."journal_entries"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "journal_lines_delete_accounting" on public."journal_lines"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "journal_lines_insert_accounting" on public."journal_lines"
  with check ((COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false) AND (EXISTS ( SELECT 1
   FROM journal_entries entry
  WHERE ((entry.id = journal_lines.entry_id) AND (entry.tenant_id = journal_lines.tenant_id))))));
alter policy "journal_lines_update_accounting" on public."journal_lines"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false))
  with check ((COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false) AND (EXISTS ( SELECT 1
   FROM journal_entries entry
  WHERE ((entry.id = journal_lines.entry_id) AND (entry.tenant_id = journal_lines.tenant_id))))));
alter policy "month_closings_read" on public."month_closings"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT COALESCE((month_closings.tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false) AS can_manage_tenant_accounting)));
alter policy "payment_terminal_operations_accounting_read" on public."payment_terminal_profile_operations"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "payment_terminal_profiles_accounting_read" on public."payment_terminal_profiles"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "payment_terminal_settlements_accounting_read" on public."payment_terminal_settlements"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "payment_terminal_terms_accounting_read" on public."payment_terminal_terms"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false));
alter policy "planned_bills_read" on public."planned_bills"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT COALESCE((planned_bills.tenant_id = ANY ((SELECT public.rls_accounting_tenant_ids())::uuid[])), false) AS can_manage_tenant_accounting)));
alter policy "website_blocks_delete" on public."website_blocks"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_blocks_insert" on public."website_blocks"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_blocks_select" on public."website_blocks"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_blocks_update" on public."website_blocks"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_navigation_delete" on public."website_navigation"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_navigation_insert" on public."website_navigation"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_navigation_update" on public."website_navigation"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_pages_delete" on public."website_pages"
  using ((COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false) AND (is_system = false)));
alter policy "website_pages_insert" on public."website_pages"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_pages_select" on public."website_pages"
  using (((is_published IS TRUE) OR COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false)));
alter policy "website_pages_update" on public."website_pages"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_settings_authorized_delete" on public."website_settings"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_settings_authorized_insert" on public."website_settings"
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));
alter policy "website_settings_authorized_update" on public."website_settings"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false))
  with check (COALESCE((tenant_id = ANY ((SELECT public.rls_settings_tenant_ids())::uuid[])), false));

commit;
