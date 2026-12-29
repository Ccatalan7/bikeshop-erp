-- Verificación de 20261231040000: cada línea divide por cero si no es cierta.
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.supplier_advances'::regclass) then 1 else 0 end) as la_tabla_tiene_su_muro;
select 1/(case when not has_table_privilege('authenticated', 'public.supplier_advances', 'select') and not has_table_privilege('anon', 'public.supplier_advances', 'select')
                and not has_table_privilege('authenticated', 'public.supplier_money_out', 'select') and not has_table_privilege('anon', 'public.supplier_money_out', 'select') then 1 else 0 end) as nadie_la_lee_directo;
select 1/(case when (select count(*) from unnest(array[
    'public.supplier_transfer_sheet_v1(text)', 'public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean)',
    'public.supplier_transfer_proof_v1(uuid, uuid)', 'public.supplier_transfer_undo_v1(uuid)', 'public.supplier_transfer_use_v1(uuid, uuid)']) command(name)
  where has_function_privilege('authenticated', command.name, 'execute') and not has_function_privilege('anon', command.name, 'execute')) = 5 then 1 else 0 end) as los_comandos_son_del_equipo;
select 1/(case when (select count(*) from unnest(array[
    'public.supplier_advance_apply_internal(uuid, uuid, uuid, boolean)', 'public.supplier_advance_take_internal(uuid, uuid, uuid, uuid)',
    'public.supplier_advances_settle_internal(uuid, uuid)', 'public.supplier_advance_method_internal(uuid)', 'public.supplier_due_reserved_internal(uuid)']) command(name)
  where has_function_privilege('authenticated', command.name, 'execute') or has_function_privilege('anon', command.name, 'execute')) = 0 then 1 else 0 end) as lo_de_adentro_no_se_llama;
select 1/(case when (select bool_and(position(patched.mark in pg_get_functiondef(patched.name::regprocedure)) > 0) from (values
  ('public.validate_purchase_payment_integrity()', 'supplier_advances'),
  ('public.supplier_order_payment_internal(public.supplier_orders, numeric)', 'supplier_advances'),
  ('public.supplier_order_receive_v1(uuid, jsonb, jsonb)', 'supplier_advance_take_internal'),
  ('public.supplier_order_box_v1(uuid)', 'supplier_advance_pick_internal'),
  ('public.bank_reconciliation_candidate_identity(uuid, text, uuid)', 'supplier_advances'),
  ('public.cash_movements_since_internal(uuid, uuid, timestamptz, date)', 'supplier_advances'),
  ('public.supplier_dues_settle_internal(uuid, uuid)', 'supplier_due_reserved_internal'),
  ('public.supplier_credit_settle_internal(uuid, uuid)', 'supplier_due_reserved_internal'),
  ('public.supplier_due_close_internal(uuid, uuid, uuid, text)', 'app.supplier_due_purchase'),
  ('public.supplier_orders_settle_all_v1()', 'supplier_advances_settle_internal'),
  ('public.supplier_quotes_rows_internal(uuid, uuid)', 'supplier_advances'),
  ('public.agent_today_orders_internal(uuid, uuid, timestamptz)', 'supplier_advance_pick_internal'),
  ('public.supplier_dues_v1(uuid)', 'supplier_advance_json_internal'),
  ('public.get_income_statement_data_internal(timestamptz, timestamptz, boolean)', 'supplier_money_out'),
  ('public.get_income_expense_daily_timeseries_internal(timestamptz, timestamptz, boolean)', 'supplier_money_out'),
  ('public.get_income_expense_timeseries_internal(integer, boolean)', 'supplier_money_out'),
  ('public.get_expense_period_details(timestamptz, timestamptz, boolean)', 'supplier_money_out'),
  ('public.purchases_on_order_internal(uuid)', 'supplier_advances')) patched(name, mark)) then 1 else 0 end) as todo_quedo_enlazado;
select 1/(case when not exists (select 1 from public.tenants tenant where not exists (
  select 1 from public.company_settings setting where setting.tenant_id = tenant.id and setting.key = 'supplier_transfers_mode' and setting.value = 'off')) then 1 else 0 end) as parte_apagado;
select 1/(case when (select count(*) from public.supplier_advances) = 0 then 1 else 0 end) as sin_transferencias;
select 1/(case when (select count(*) from public.supplier_money_out) = (select count(*) from public.purchase_payments) then 1 else 0 end) as las_salidas_son_los_pagos;
select 1/(case when (select count(*) from public.tenants tenant cross join lateral public.agent_today_orders_internal(tenant.id, null, now())) >= 0 then 1 else 0 end) as hoy_responde;
select 1/(case when (select bool_and(public.purchases_on_order_internal(tenant.id) is not null) from public.tenants tenant) then 1 else 0 end) as el_presupuesto_responde;
select 1/(case when (select count(*) from public.workshop_backup_policy_internal() known where known::text like '%supplier_advances%') > 0 then 1 else 0 end) as el_respaldo_la_conoce;
