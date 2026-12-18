-- Las políticas preguntan una vez por consulta: personal y remuneraciones (R-121, 2026-12-18).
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
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218213000_policies_ask_once_people.sql

begin;

set local lock_timeout = '3s';

-- Las definiciones siguen siendo las que se leyeron al generar esto.
do $guard$
declare
  v record;
begin
  for v in select * from (values
      ('app_files', 'app_files_payroll_evidence_insert_guard', 'd41d8cd98f00b204e9800998ecf8427e', 'f23d03313bbbcf5772e440a7bbe20fc7'),
      ('app_files', 'app_files_payroll_evidence_update_guard', 'f23d03313bbbcf5772e440a7bbe20fc7', 'f23d03313bbbcf5772e440a7bbe20fc7'),
      ('attendance_records', 'attendance_records_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('attendance_records', 'attendance_records_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('attendance_records', 'attendance_records_read_authorized', 'a6ca56f067ae378206ada995ecc4fcef', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('attendance_records', 'attendance_records_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('attendances', 'attendances_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('attendances', 'attendances_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('attendances', 'attendances_read_authorized', 'a6ca56f067ae378206ada995ecc4fcef', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('attendances', 'attendances_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('departments', 'departments_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('departments', 'departments_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('departments', 'departments_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('employee_advance_allocations', 'employee_advance_allocations_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_advance_allocations', 'employee_advance_allocations_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('employee_advance_allocations', 'employee_advance_allocations_read_authorized', 'b7f966f0d06f6a659ae85acc787d0766', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_advance_allocations', 'employee_advance_allocations_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('employee_advance_evidence', 'employee_advance_evidence_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_advances', 'employee_advances_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_advances', 'employee_advances_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('employee_advances', 'employee_advances_read_authorized', 'db18ddd608ae5eee7227ea597326b67e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_advances', 'employee_advances_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('employee_contracts', 'employee_contracts_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_contracts', 'employee_contracts_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('employee_contracts', 'employee_contracts_read_authorized', 'a6ca56f067ae378206ada995ecc4fcef', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_contracts', 'employee_contracts_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('employee_default_shift_blocks', 'employee_default_shift_blocks_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_default_shift_blocks', 'employee_default_shift_blocks_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('employee_default_shift_blocks', 'employee_default_shift_blocks_read_authorized', '00f51a34a016c150bd30ed7d2640e21d', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_default_shift_blocks', 'employee_default_shift_blocks_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('employee_planning_roles', 'employee_planning_roles_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_planning_roles', 'employee_planning_roles_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('employee_planning_roles', 'employee_planning_roles_read_authorized', '00f51a34a016c150bd30ed7d2640e21d', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employee_planning_roles', 'employee_planning_roles_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('employees', 'employees_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('employees', 'employees_read_authorized', '87cc1770d28262a70aec7b49558d1a67', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employees', 'employees_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('employment_contracts', 'employment_contracts_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employment_contracts', 'employment_contracts_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('employment_contracts', 'employment_contracts_read_authorized', 'a6ca56f067ae378206ada995ecc4fcef', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('employment_contracts', 'employment_contracts_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('job_roles', 'job_roles_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('job_roles', 'job_roles_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('job_roles', 'job_roles_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('leave_requests', 'leave_requests_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('leave_requests', 'leave_requests_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('leave_requests', 'leave_requests_read_authorized', '67721925de3185163f0c13e1943f6049', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('leave_requests', 'leave_requests_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('medical_leaves', 'medical_leaves_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('medical_leaves', 'medical_leaves_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('medical_leaves', 'medical_leaves_read_authorized', '67721925de3185163f0c13e1943f6049', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('medical_leaves', 'medical_leaves_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('payroll_beneficiary_aliases', 'payroll_beneficiary_aliases_delete_payroll', '9d60fabf5e709179b38ca47d9a319970', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_beneficiary_aliases', 'payroll_beneficiary_aliases_insert_payroll', 'd41d8cd98f00b204e9800998ecf8427e', '504da386ceab6bd6bf353154927c664c'),
      ('payroll_beneficiary_aliases', 'payroll_beneficiary_aliases_read_payroll', '9d60fabf5e709179b38ca47d9a319970', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_beneficiary_aliases', 'payroll_beneficiary_aliases_update_payroll', '9d60fabf5e709179b38ca47d9a319970', '9d60fabf5e709179b38ca47d9a319970'),
      ('payroll_entries', 'payroll_entries_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_entries', 'payroll_entries_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_entries', 'payroll_entries_read_authorized', 'db18ddd608ae5eee7227ea597326b67e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_entries', 'payroll_entries_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_money_operation_movements', 'payroll_money_operation_movements_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_money_operations', 'payroll_money_operations_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_payment_statement_allocations', 'payroll_payment_statement_allocations_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_payment_workspace_concept_dispositions', 'payroll_workspace_concept_dispositions_read', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_payment_workspace_legs', 'payroll_payment_workspace_legs_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_payment_workspaces', 'payroll_payment_workspaces_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_records', 'payroll_records_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_records', 'payroll_records_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_records', 'payroll_records_read_authorized', 'db18ddd608ae5eee7227ea597326b67e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_records', 'payroll_records_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_runs', 'payroll_runs_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_runs', 'payroll_runs_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_runs', 'payroll_runs_read_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_runs', 'payroll_runs_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_statement_account_mappings', 'payroll_statement_account_mappings_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_statement_allocations', 'payroll_statement_allocations_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_statement_decisions', 'payroll_statement_decisions_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_statement_import_operations', 'payroll_statement_import_operations_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_statement_imports', 'payroll_statement_imports_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_statement_rows', 'payroll_statement_rows_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_voucher_draft_operations', 'payroll_voucher_draft_operations_read_payroll', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_voucher_lines', 'payroll_voucher_lines_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_voucher_lines', 'payroll_voucher_lines_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_voucher_lines', 'payroll_voucher_lines_read_authorized', 'db18ddd608ae5eee7227ea597326b67e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_voucher_lines', 'payroll_voucher_lines_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_vouchers', 'payroll_vouchers_delete_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_vouchers', 'payroll_vouchers_insert_accounting', 'd41d8cd98f00b204e9800998ecf8427e', '31243d0b950f25703b49c349b390a4a2'),
      ('payroll_vouchers', 'payroll_vouchers_read_accounting', '31243d0b950f25703b49c349b390a4a2', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('payroll_vouchers', 'payroll_vouchers_update_accounting', '31243d0b950f25703b49c349b390a4a2', '31243d0b950f25703b49c349b390a4a2'),
      ('planned_shifts', 'planned_shifts_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('planned_shifts', 'planned_shifts_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('planned_shifts', 'planned_shifts_read_authorized', '00f51a34a016c150bd30ed7d2640e21d', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('planned_shifts', 'planned_shifts_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('planning_roles', 'planning_roles_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('planning_roles', 'planning_roles_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('planning_roles', 'planning_roles_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('shift_change_requests', 'shift_change_requests_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('shift_change_requests', 'shift_change_requests_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('shift_change_requests', 'shift_change_requests_read_authorized', '00f51a34a016c150bd30ed7d2640e21d', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('shift_change_requests', 'shift_change_requests_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('shifts', 'shifts_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('shifts', 'shifts_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('shifts', 'shifts_read_authorized', '67721925de3185163f0c13e1943f6049', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('shifts', 'shifts_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e'),
      ('work_schedules', 'work_schedules_delete_managers', '961195b182de6de24fa75d67cd3c921e', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('work_schedules', 'work_schedules_insert_managers', 'd41d8cd98f00b204e9800998ecf8427e', '961195b182de6de24fa75d67cd3c921e'),
      ('work_schedules', 'work_schedules_update_managers', '961195b182de6de24fa75d67cd3c921e', '961195b182de6de24fa75d67cd3c921e')
    ) expected(tbl, pol, q_md5, w_md5)
  loop
    if not exists (
      select 1 from pg_policies p
       where p.schemaname = 'public' and p.tablename = v.tbl and p.policyname = v.pol
         and md5(coalesce(p.qual, '')) = v.q_md5 and md5(coalesce(p.with_check, '')) = v.w_md5) then
      raise exception '20261218213000_policies_ask_once_people: la política % de % cambió desde que se generó', v.pol, v.tbl;
    end if;
  end loop;
end
$guard$;

-- Los candados de todas las tablas del lote, de una vez y sin esperar. Con tráfico,
-- tomarlos uno a uno en cada ALTER POLICY chocó con una consulta de la app que leía dos
-- de estas tablas (deadlock en el ensayo del 2026-12-18). Si alguna está ocupada, esto
-- falla al tiro sin cambiar nada y se reintenta: nunca se espera con otra tabla tomada.
lock table public."app_files",
  public."attendance_records",
  public."attendances",
  public."departments",
  public."employee_advance_allocations",
  public."employee_advance_evidence",
  public."employee_advances",
  public."employee_contracts",
  public."employee_default_shift_blocks",
  public."employee_planning_roles",
  public."employees",
  public."employment_contracts",
  public."job_roles",
  public."leave_requests",
  public."medical_leaves",
  public."payroll_beneficiary_aliases",
  public."payroll_entries",
  public."payroll_money_operation_movements",
  public."payroll_money_operations",
  public."payroll_payment_statement_allocations",
  public."payroll_payment_workspace_concept_dispositions",
  public."payroll_payment_workspace_legs",
  public."payroll_payment_workspaces",
  public."payroll_records",
  public."payroll_runs",
  public."payroll_statement_account_mappings",
  public."payroll_statement_allocations",
  public."payroll_statement_decisions",
  public."payroll_statement_import_operations",
  public."payroll_statement_imports",
  public."payroll_statement_rows",
  public."payroll_voucher_draft_operations",
  public."payroll_voucher_lines",
  public."payroll_vouchers",
  public."planned_shifts",
  public."planning_roles",
  public."shift_change_requests",
  public."shifts",
  public."work_schedules" in access exclusive mode nowait;

alter policy "app_files_payroll_evidence_insert_guard" on public."app_files"
  with check (((NOT ((source_type = 'payroll_advance'::text) OR (NOT (context_type IS DISTINCT FROM 'payroll_advance_operation'::text)) OR ((storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text)))) OR ((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) AND (uploaded_by = ( SELECT auth.uid() AS uid)) AND (source_type = 'payroll_advance'::text) AND (context_type = 'payroll_advance_operation'::text) AND (context_id IS NOT NULL) AND (context_id ~ '^[A-Za-z0-9:_-]{8,200}$'::text) AND (source_id = context_id) AND ((metadata ->> 'operation_key'::text) = context_id) AND (lower(COALESCE((metadata ->> 'sha256'::text), ''::text)) ~ '^[0-9a-f]{64}$'::text) AND private.employee_advance_receipt_values_allowed(size_bytes, mime_type) AND (storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 1) = (tenant_id)::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text) AND (split_part(storage_path, '/'::text, 4) <> ''::text))));
alter policy "app_files_payroll_evidence_update_guard" on public."app_files"
  using (((NOT ((source_type = 'payroll_advance'::text) OR (NOT (context_type IS DISTINCT FROM 'payroll_advance_operation'::text)) OR ((storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text)))) OR ((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) AND (uploaded_by = ( SELECT auth.uid() AS uid)) AND (source_type = 'payroll_advance'::text) AND (context_type = 'payroll_advance_operation'::text) AND (context_id IS NOT NULL) AND (context_id ~ '^[A-Za-z0-9:_-]{8,200}$'::text) AND (source_id = context_id) AND ((metadata ->> 'operation_key'::text) = context_id) AND (lower(COALESCE((metadata ->> 'sha256'::text), ''::text)) ~ '^[0-9a-f]{64}$'::text) AND private.employee_advance_receipt_values_allowed(size_bytes, mime_type) AND (storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 1) = (tenant_id)::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text) AND (split_part(storage_path, '/'::text, 4) <> ''::text))))
  with check (((NOT ((source_type = 'payroll_advance'::text) OR (NOT (context_type IS DISTINCT FROM 'payroll_advance_operation'::text)) OR ((storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text)))) OR ((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) AND (uploaded_by = ( SELECT auth.uid() AS uid)) AND (source_type = 'payroll_advance'::text) AND (context_type = 'payroll_advance_operation'::text) AND (context_id IS NOT NULL) AND (context_id ~ '^[A-Za-z0-9:_-]{8,200}$'::text) AND (source_id = context_id) AND ((metadata ->> 'operation_key'::text) = context_id) AND (lower(COALESCE((metadata ->> 'sha256'::text), ''::text)) ~ '^[0-9a-f]{64}$'::text) AND private.employee_advance_receipt_values_allowed(size_bytes, mime_type) AND (storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 1) = (tenant_id)::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text) AND (split_part(storage_path, '/'::text, 4) <> ''::text))));
alter policy "attendance_records_delete_managers" on public."attendance_records"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "attendance_records_insert_managers" on public."attendance_records"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "attendance_records_read_authorized" on public."attendance_records"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "attendance_records_update_managers" on public."attendance_records"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "attendances_delete_managers" on public."attendances"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "attendances_insert_managers" on public."attendances"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "attendances_read_authorized" on public."attendances"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "attendances_update_managers" on public."attendances"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "departments_delete_managers" on public."departments"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "departments_insert_managers" on public."departments"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "departments_update_managers" on public."departments"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_advance_allocations_delete_accounting" on public."employee_advance_allocations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_advance_allocations_insert_accounting" on public."employee_advance_allocations"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_advance_allocations_read_authorized" on public."employee_advance_allocations"
  using ((COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND ((EXISTS ( SELECT 1
   FROM employee_advances advance
  WHERE ((advance.id = employee_advance_allocations.advance_id) AND (advance.tenant_id = employee_advance_allocations.tenant_id) AND (advance.employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))))) OR (EXISTS ( SELECT 1
   FROM payroll_voucher_lines voucher_line
  WHERE ((voucher_line.id = employee_advance_allocations.voucher_line_id) AND (voucher_line.tenant_id = employee_advance_allocations.tenant_id) AND (voucher_line.employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))))))));
alter policy "employee_advance_allocations_update_accounting" on public."employee_advance_allocations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_advance_evidence_read_payroll" on public."employee_advance_evidence"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_advances_delete_accounting" on public."employee_advances"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_advances_insert_accounting" on public."employee_advances"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_advances_read_authorized" on public."employee_advances"
  using ((COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employee_advances_update_accounting" on public."employee_advances"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "employee_contracts_delete_managers" on public."employee_contracts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_contracts_insert_managers" on public."employee_contracts"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_contracts_read_authorized" on public."employee_contracts"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employee_contracts_update_managers" on public."employee_contracts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_default_shift_blocks_delete_managers" on public."employee_default_shift_blocks"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_default_shift_blocks_insert_managers" on public."employee_default_shift_blocks"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_default_shift_blocks_read_authorized" on public."employee_default_shift_blocks"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "employee_default_shift_blocks_update_managers" on public."employee_default_shift_blocks"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_planning_roles_delete_managers" on public."employee_planning_roles"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_planning_roles_insert_managers" on public."employee_planning_roles"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employee_planning_roles_read_authorized" on public."employee_planning_roles"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "employee_planning_roles_update_managers" on public."employee_planning_roles"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employees_insert_managers" on public."employees"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employees_read_authorized" on public."employees"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employees_update_managers" on public."employees"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employment_contracts_delete_managers" on public."employment_contracts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employment_contracts_insert_managers" on public."employment_contracts"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "employment_contracts_read_authorized" on public."employment_contracts"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employment_contracts_update_managers" on public."employment_contracts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "job_roles_delete_managers" on public."job_roles"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "job_roles_insert_managers" on public."job_roles"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "job_roles_update_managers" on public."job_roles"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "leave_requests_delete_managers" on public."leave_requests"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "leave_requests_insert_managers" on public."leave_requests"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "leave_requests_read_authorized" on public."leave_requests"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "leave_requests_update_managers" on public."leave_requests"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "medical_leaves_delete_managers" on public."medical_leaves"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "medical_leaves_insert_managers" on public."medical_leaves"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "medical_leaves_read_authorized" on public."medical_leaves"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "medical_leaves_update_managers" on public."medical_leaves"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "payroll_beneficiary_aliases_delete_payroll" on public."payroll_beneficiary_aliases"
  using (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false)));
alter policy "payroll_beneficiary_aliases_insert_payroll" on public."payroll_beneficiary_aliases"
  with check (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) AND (created_by = ( SELECT auth.uid() AS uid))));
alter policy "payroll_beneficiary_aliases_read_payroll" on public."payroll_beneficiary_aliases"
  using (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false)));
alter policy "payroll_beneficiary_aliases_update_payroll" on public."payroll_beneficiary_aliases"
  using (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false)))
  with check (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false)));
alter policy "payroll_entries_delete_accounting" on public."payroll_entries"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_entries_insert_accounting" on public."payroll_entries"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_entries_read_authorized" on public."payroll_entries"
  using ((COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "payroll_entries_update_accounting" on public."payroll_entries"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_money_operation_movements_read_payroll" on public."payroll_money_operation_movements"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_money_operations_read_payroll" on public."payroll_money_operations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_payment_statement_allocations_read_payroll" on public."payroll_payment_statement_allocations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_workspace_concept_dispositions_read" on public."payroll_payment_workspace_concept_dispositions"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_payment_workspace_legs_read_payroll" on public."payroll_payment_workspace_legs"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_payment_workspaces_read_payroll" on public."payroll_payment_workspaces"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_records_delete_accounting" on public."payroll_records"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_records_insert_accounting" on public."payroll_records"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_records_read_authorized" on public."payroll_records"
  using ((COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "payroll_records_update_accounting" on public."payroll_records"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_runs_delete_accounting" on public."payroll_runs"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_runs_insert_accounting" on public."payroll_runs"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_runs_read_accounting" on public."payroll_runs"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_runs_update_accounting" on public."payroll_runs"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_statement_account_mappings_read_payroll" on public."payroll_statement_account_mappings"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_statement_allocations_read_payroll" on public."payroll_statement_allocations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_statement_decisions_read_payroll" on public."payroll_statement_decisions"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_statement_import_operations_read_payroll" on public."payroll_statement_import_operations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_statement_imports_read_payroll" on public."payroll_statement_imports"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_statement_rows_read_payroll" on public."payroll_statement_rows"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_voucher_draft_operations_read_payroll" on public."payroll_voucher_draft_operations"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_voucher_lines_delete_accounting" on public."payroll_voucher_lines"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_voucher_lines_insert_accounting" on public."payroll_voucher_lines"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_voucher_lines_read_authorized" on public."payroll_voucher_lines"
  using ((COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "payroll_voucher_lines_update_accounting" on public."payroll_voucher_lines"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_vouchers_delete_accounting" on public."payroll_vouchers"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_vouchers_insert_accounting" on public."payroll_vouchers"
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_vouchers_read_accounting" on public."payroll_vouchers"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "payroll_vouchers_update_accounting" on public."payroll_vouchers"
  using (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_payroll_tenant_id())), false));
alter policy "planned_shifts_delete_managers" on public."planned_shifts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "planned_shifts_insert_managers" on public."planned_shifts"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "planned_shifts_read_authorized" on public."planned_shifts"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "planned_shifts_update_managers" on public."planned_shifts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "planning_roles_delete_managers" on public."planning_roles"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "planning_roles_insert_managers" on public."planning_roles"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "planning_roles_update_managers" on public."planning_roles"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "shift_change_requests_delete_managers" on public."shift_change_requests"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "shift_change_requests_insert_managers" on public."shift_change_requests"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "shift_change_requests_read_authorized" on public."shift_change_requests"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "shift_change_requests_update_managers" on public."shift_change_requests"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "shifts_delete_managers" on public."shifts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "shifts_insert_managers" on public."shifts"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "shifts_read_authorized" on public."shifts"
  using ((COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "shifts_update_managers" on public."shifts"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "work_schedules_delete_managers" on public."work_schedules"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "work_schedules_insert_managers" on public."work_schedules"
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));
alter policy "work_schedules_update_managers" on public."work_schedules"
  using (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false))
  with check (COALESCE((tenant_id = (SELECT public.rls_hr_tenant_id())), false));

commit;
