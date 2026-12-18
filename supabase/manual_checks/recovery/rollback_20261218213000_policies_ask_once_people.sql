-- Vuelta atrás de 20261218213000_policies_ask_once_people.sql: cada política vuelve a su definición de antes.
-- Si esta migración no fue la última aplicada de su serie, se deshacen primero las siguientes.
begin;

set local lock_timeout = '3s';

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
  with check (((NOT ((source_type = 'payroll_advance'::text) OR (NOT (context_type IS DISTINCT FROM 'payroll_advance_operation'::text)) OR ((storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text)))) OR ((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND can_manage_tenant_payroll(tenant_id) AND (uploaded_by = ( SELECT auth.uid() AS uid)) AND (source_type = 'payroll_advance'::text) AND (context_type = 'payroll_advance_operation'::text) AND (context_id IS NOT NULL) AND (context_id ~ '^[A-Za-z0-9:_-]{8,200}$'::text) AND (source_id = context_id) AND ((metadata ->> 'operation_key'::text) = context_id) AND (lower(COALESCE((metadata ->> 'sha256'::text), ''::text)) ~ '^[0-9a-f]{64}$'::text) AND private.employee_advance_receipt_values_allowed(size_bytes, mime_type) AND (storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 1) = (tenant_id)::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text) AND (split_part(storage_path, '/'::text, 4) <> ''::text))));
alter policy "app_files_payroll_evidence_update_guard" on public."app_files"
  using (((NOT ((source_type = 'payroll_advance'::text) OR (NOT (context_type IS DISTINCT FROM 'payroll_advance_operation'::text)) OR ((storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text)))) OR ((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND can_manage_tenant_payroll(tenant_id) AND (uploaded_by = ( SELECT auth.uid() AS uid)) AND (source_type = 'payroll_advance'::text) AND (context_type = 'payroll_advance_operation'::text) AND (context_id IS NOT NULL) AND (context_id ~ '^[A-Za-z0-9:_-]{8,200}$'::text) AND (source_id = context_id) AND ((metadata ->> 'operation_key'::text) = context_id) AND (lower(COALESCE((metadata ->> 'sha256'::text), ''::text)) ~ '^[0-9a-f]{64}$'::text) AND private.employee_advance_receipt_values_allowed(size_bytes, mime_type) AND (storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 1) = (tenant_id)::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text) AND (split_part(storage_path, '/'::text, 4) <> ''::text))))
  with check (((NOT ((source_type = 'payroll_advance'::text) OR (NOT (context_type IS DISTINCT FROM 'payroll_advance_operation'::text)) OR ((storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text)))) OR ((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND can_manage_tenant_payroll(tenant_id) AND (uploaded_by = ( SELECT auth.uid() AS uid)) AND (source_type = 'payroll_advance'::text) AND (context_type = 'payroll_advance_operation'::text) AND (context_id IS NOT NULL) AND (context_id ~ '^[A-Za-z0-9:_-]{8,200}$'::text) AND (source_id = context_id) AND ((metadata ->> 'operation_key'::text) = context_id) AND (lower(COALESCE((metadata ->> 'sha256'::text), ''::text)) ~ '^[0-9a-f]{64}$'::text) AND private.employee_advance_receipt_values_allowed(size_bytes, mime_type) AND (storage_bucket = 'vinabike-files'::text) AND (split_part(storage_path, '/'::text, 1) = (tenant_id)::text) AND (split_part(storage_path, '/'::text, 2) = 'evidence'::text) AND (split_part(storage_path, '/'::text, 3) = 'payroll_advance'::text) AND (split_part(storage_path, '/'::text, 4) <> ''::text))));
alter policy "attendance_records_delete_managers" on public."attendance_records"
  using (can_manage_tenant_hr(tenant_id));
alter policy "attendance_records_insert_managers" on public."attendance_records"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "attendance_records_read_authorized" on public."attendance_records"
  using ((can_manage_tenant_hr(tenant_id) OR can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "attendance_records_update_managers" on public."attendance_records"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "attendances_delete_managers" on public."attendances"
  using (can_manage_tenant_hr(tenant_id));
alter policy "attendances_insert_managers" on public."attendances"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "attendances_read_authorized" on public."attendances"
  using ((can_manage_tenant_hr(tenant_id) OR can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "attendances_update_managers" on public."attendances"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "departments_delete_managers" on public."departments"
  using (can_manage_tenant_hr(tenant_id));
alter policy "departments_insert_managers" on public."departments"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "departments_update_managers" on public."departments"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employee_advance_allocations_delete_accounting" on public."employee_advance_allocations"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "employee_advance_allocations_insert_accounting" on public."employee_advance_allocations"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "employee_advance_allocations_read_authorized" on public."employee_advance_allocations"
  using ((can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND ((EXISTS ( SELECT 1
   FROM employee_advances advance
  WHERE ((advance.id = employee_advance_allocations.advance_id) AND (advance.tenant_id = employee_advance_allocations.tenant_id) AND (advance.employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))))) OR (EXISTS ( SELECT 1
   FROM payroll_voucher_lines voucher_line
  WHERE ((voucher_line.id = employee_advance_allocations.voucher_line_id) AND (voucher_line.tenant_id = employee_advance_allocations.tenant_id) AND (voucher_line.employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))))))));
alter policy "employee_advance_allocations_update_accounting" on public."employee_advance_allocations"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "employee_advance_evidence_read_payroll" on public."employee_advance_evidence"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "employee_advances_delete_accounting" on public."employee_advances"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "employee_advances_insert_accounting" on public."employee_advances"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "employee_advances_read_authorized" on public."employee_advances"
  using ((can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employee_advances_update_accounting" on public."employee_advances"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "employee_contracts_delete_managers" on public."employee_contracts"
  using (can_manage_tenant_hr(tenant_id));
alter policy "employee_contracts_insert_managers" on public."employee_contracts"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employee_contracts_read_authorized" on public."employee_contracts"
  using ((can_manage_tenant_hr(tenant_id) OR can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employee_contracts_update_managers" on public."employee_contracts"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employee_default_shift_blocks_delete_managers" on public."employee_default_shift_blocks"
  using (can_manage_tenant_hr(tenant_id));
alter policy "employee_default_shift_blocks_insert_managers" on public."employee_default_shift_blocks"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employee_default_shift_blocks_read_authorized" on public."employee_default_shift_blocks"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "employee_default_shift_blocks_update_managers" on public."employee_default_shift_blocks"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employee_planning_roles_delete_managers" on public."employee_planning_roles"
  using (can_manage_tenant_hr(tenant_id));
alter policy "employee_planning_roles_insert_managers" on public."employee_planning_roles"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employee_planning_roles_read_authorized" on public."employee_planning_roles"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "employee_planning_roles_update_managers" on public."employee_planning_roles"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employees_insert_managers" on public."employees"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employees_read_authorized" on public."employees"
  using ((can_manage_tenant_hr(tenant_id) OR can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employees_update_managers" on public."employees"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employment_contracts_delete_managers" on public."employment_contracts"
  using (can_manage_tenant_hr(tenant_id));
alter policy "employment_contracts_insert_managers" on public."employment_contracts"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "employment_contracts_read_authorized" on public."employment_contracts"
  using ((can_manage_tenant_hr(tenant_id) OR can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "employment_contracts_update_managers" on public."employment_contracts"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "job_roles_delete_managers" on public."job_roles"
  using (can_manage_tenant_hr(tenant_id));
alter policy "job_roles_insert_managers" on public."job_roles"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "job_roles_update_managers" on public."job_roles"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "leave_requests_delete_managers" on public."leave_requests"
  using (can_manage_tenant_hr(tenant_id));
alter policy "leave_requests_insert_managers" on public."leave_requests"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "leave_requests_read_authorized" on public."leave_requests"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "leave_requests_update_managers" on public."leave_requests"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "medical_leaves_delete_managers" on public."medical_leaves"
  using (can_manage_tenant_hr(tenant_id));
alter policy "medical_leaves_insert_managers" on public."medical_leaves"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "medical_leaves_read_authorized" on public."medical_leaves"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "medical_leaves_update_managers" on public."medical_leaves"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "payroll_beneficiary_aliases_delete_payroll" on public."payroll_beneficiary_aliases"
  using (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND can_manage_tenant_payroll(tenant_id)));
alter policy "payroll_beneficiary_aliases_insert_payroll" on public."payroll_beneficiary_aliases"
  with check (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND can_manage_tenant_payroll(tenant_id) AND (created_by = ( SELECT auth.uid() AS uid))));
alter policy "payroll_beneficiary_aliases_read_payroll" on public."payroll_beneficiary_aliases"
  using (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND can_manage_tenant_payroll(tenant_id)));
alter policy "payroll_beneficiary_aliases_update_payroll" on public."payroll_beneficiary_aliases"
  using (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND can_manage_tenant_payroll(tenant_id)))
  with check (((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND can_manage_tenant_payroll(tenant_id)));
alter policy "payroll_entries_delete_accounting" on public."payroll_entries"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_entries_insert_accounting" on public."payroll_entries"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_entries_read_authorized" on public."payroll_entries"
  using ((can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "payroll_entries_update_accounting" on public."payroll_entries"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_money_operation_movements_read_payroll" on public."payroll_money_operation_movements"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_money_operations_read_payroll" on public."payroll_money_operations"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_payment_statement_allocations_read_payroll" on public."payroll_payment_statement_allocations"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_workspace_concept_dispositions_read" on public."payroll_payment_workspace_concept_dispositions"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_payment_workspace_legs_read_payroll" on public."payroll_payment_workspace_legs"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_payment_workspaces_read_payroll" on public."payroll_payment_workspaces"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_records_delete_accounting" on public."payroll_records"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_records_insert_accounting" on public."payroll_records"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_records_read_authorized" on public."payroll_records"
  using ((can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "payroll_records_update_accounting" on public."payroll_records"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_runs_delete_accounting" on public."payroll_runs"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_runs_insert_accounting" on public."payroll_runs"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_runs_read_accounting" on public."payroll_runs"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_runs_update_accounting" on public."payroll_runs"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_statement_account_mappings_read_payroll" on public."payroll_statement_account_mappings"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_statement_allocations_read_payroll" on public."payroll_statement_allocations"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_statement_decisions_read_payroll" on public."payroll_statement_decisions"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_statement_import_operations_read_payroll" on public."payroll_statement_import_operations"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_statement_imports_read_payroll" on public."payroll_statement_imports"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_statement_rows_read_payroll" on public."payroll_statement_rows"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_voucher_draft_operations_read_payroll" on public."payroll_voucher_draft_operations"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_voucher_lines_delete_accounting" on public."payroll_voucher_lines"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_voucher_lines_insert_accounting" on public."payroll_voucher_lines"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_voucher_lines_read_authorized" on public."payroll_voucher_lines"
  using ((can_manage_tenant_payroll(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "payroll_voucher_lines_update_accounting" on public."payroll_voucher_lines"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_vouchers_delete_accounting" on public."payroll_vouchers"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_vouchers_insert_accounting" on public."payroll_vouchers"
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_vouchers_read_accounting" on public."payroll_vouchers"
  using (can_manage_tenant_payroll(tenant_id));
alter policy "payroll_vouchers_update_accounting" on public."payroll_vouchers"
  using (can_manage_tenant_payroll(tenant_id))
  with check (can_manage_tenant_payroll(tenant_id));
alter policy "planned_shifts_delete_managers" on public."planned_shifts"
  using (can_manage_tenant_hr(tenant_id));
alter policy "planned_shifts_insert_managers" on public."planned_shifts"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "planned_shifts_read_authorized" on public."planned_shifts"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "planned_shifts_update_managers" on public."planned_shifts"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "planning_roles_delete_managers" on public."planning_roles"
  using (can_manage_tenant_hr(tenant_id));
alter policy "planning_roles_insert_managers" on public."planning_roles"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "planning_roles_update_managers" on public."planning_roles"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "shift_change_requests_delete_managers" on public."shift_change_requests"
  using (can_manage_tenant_hr(tenant_id));
alter policy "shift_change_requests_insert_managers" on public."shift_change_requests"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "shift_change_requests_read_authorized" on public."shift_change_requests"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id))) OR ((tenant_id = ( SELECT worker_portal_tenant_id() AS worker_portal_tenant_id)) AND (employee_id = ( SELECT worker_portal_employee_id() AS worker_portal_employee_id)))));
alter policy "shift_change_requests_update_managers" on public."shift_change_requests"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "shifts_delete_managers" on public."shifts"
  using (can_manage_tenant_hr(tenant_id));
alter policy "shifts_insert_managers" on public."shifts"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "shifts_read_authorized" on public."shifts"
  using ((can_manage_tenant_hr(tenant_id) OR ((tenant_id = ( SELECT erp_member_tenant_id() AS erp_member_tenant_id)) AND (employee_id = ( SELECT current_erp_employee_id() AS current_erp_employee_id)))));
alter policy "shifts_update_managers" on public."shifts"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));
alter policy "work_schedules_delete_managers" on public."work_schedules"
  using (can_manage_tenant_hr(tenant_id));
alter policy "work_schedules_insert_managers" on public."work_schedules"
  with check (can_manage_tenant_hr(tenant_id));
alter policy "work_schedules_update_managers" on public."work_schedules"
  using (can_manage_tenant_hr(tenant_id))
  with check (can_manage_tenant_hr(tenant_id));

commit;
