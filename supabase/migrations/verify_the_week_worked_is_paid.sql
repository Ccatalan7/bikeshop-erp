-- Lectura después de aplicar 20261225140000_the_week_worked_is_paid.sql.
select 1/(case when not has_function_privilege('authenticated', 'public.payroll_week_includes_internal(public.employees,timestamptz,timestamptz)', 'execute')
  and has_function_privilege('authenticated', 'public.prepare_payroll_voucher_draft_v2(date,date,text,text)', 'execute')
  and not has_function_privilege('anon', 'public.prepare_payroll_voucher_draft_v2(date,date,text,text)', 'execute') then 1 else 0 end) as mismos_permisos;
select 1/(case when (select bool_and(pg_get_functiondef(fn) like '%payroll_week_includes_internal%' and pg_get_functiondef(fn) not like '%employee.status = ''active''%')
  from unnest(array['public.prepare_payroll_voucher_draft_v2(date,date,text,text)', 'public.get_payroll_attendance_summary_for_period_v2(date,date)']::regprocedure[]) fn) then 1 else 0 end) as las_dos_miran_lo_mismo;
