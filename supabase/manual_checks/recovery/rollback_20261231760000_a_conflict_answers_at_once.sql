-- Vuelta atrás de 20261231760000_a_conflict_answers_at_once.sql: cada una vuelve a contestar lo que contestaba.
-- Sólo si la app no entendiera PT409; mientras tanto, un choque vuelve a dejarla esperando.

begin;

set local lock_timeout = '3s';

do $rollback$
declare
  v_function record;
begin
  for v_function in
    select signature::regprocedure as signature, answered
      from (values
    ('private.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,uuid,uuid,bigint,text,jsonb)', '40001'),
    ('private.convert_product_to_set_internal_v1(uuid,uuid,uuid,text,uuid,text,jsonb,timestamp with time zone,text)', '40001'),
    ('public.accept_public_customer_quote_v1(text,jsonb)', '40001'),
    ('public.apply_bank_reconciliation_actions_v2(uuid,bigint,text,jsonb)', '40001'),
    ('public.apply_bank_reconciliation_actions_v3(uuid,bigint,text,jsonb)', '40001'),
    ('public.apply_bank_reconciliation_v1(uuid,bigint,text,jsonb,jsonb)', '40001'),
    ('public.apply_payroll_payment_workspace_v1(uuid,text,bigint,jsonb)', '40001'),
    ('public.apply_payroll_payment_workspace_v2(uuid,text,bigint,jsonb)', '40001'),
    ('public.apply_payroll_statement_reconciliation(uuid,text,jsonb,jsonb,jsonb)', '40001'),
    ('public.apply_product_spec_research_v1(uuid)', '40001'),
    ('public.assert_workshop_payment_snapshot_current(uuid)', '40001'),
    ('public.assign_product_spec_template_v1(uuid,uuid,bigint,timestamp with time zone,text,text)', '40001'),
    ('public.assign_supply_need_from_stock_v1(uuid,bigint,text)', '40001'),
    ('public.bind_purchase_invoice_supplier_resolution()', '40001'),
    ('public.cancel_supply_need_v1(uuid,bigint,text,text)', '40001'),
    ('public.complete_mercadopago_preference_expiration(uuid,uuid,text,text,text,text,integer)', '40001'),
    ('public.complete_transactional_email_attempt(uuid,text,uuid,text,text,text,text,text,integer,text,text,text)', 'serialization_failure'),
    ('public.confirm_payroll_voucher_v2(uuid,text,bigint)', '40001'),
    ('public.confirm_payroll_vouchers_v1(text,jsonb)', '40001'),
    ('public.confirm_supply_need_family_choice_v1(uuid,bigint,bigint,uuid,text)', '40001'),
    ('public.correct_purchase_payment(uuid,timestamp with time zone,text,uuid,numeric,timestamp with time zone,text,text,text)', 'serialization_failure'),
    ('public.correct_sales_payment(uuid,timestamp with time zone,text,uuid,numeric,timestamp with time zone,text,text,text)', 'serialization_failure'),
    ('public.create_payroll_statement_import(text,text,jsonb,jsonb)', '40001'),
    ('public.create_public_online_order_unkeyed(jsonb,jsonb)', '40001'),
    ('public.decline_mechanic_job_line_internal(uuid,text,text,text,uuid,text)', '40001'),
    ('public.delete_payroll_voucher_draft_v2(uuid,text,bigint)', '40001'),
    ('public.delete_supplier_credential_v2_without_secret_status_internal(uuid,uuid,text,text,uuid,timestamp with time zone)', '40001'),
    ('public.finalize_legacy_messaging_attachment_backfill(uuid,uuid,text,text,text,text,bigint,text,text)', '40001'),
    ('public.finalize_mercadopago_preference_creation(uuid,uuid,text,text,text,timestamp with time zone,timestamp with time zone)', '40001'),
    ('public.finish_worker_password_credential_issue(uuid,uuid,timestamp with time zone)', '40001'),
    ('public.finish_worker_transition_credential(uuid,uuid,timestamp with time zone)', '40001'),
    ('public.online_transfer_not_arrived_v1(uuid,bigint,text)', '40001'),
    ('public.pay_payroll_voucher_v2(uuid,text,bigint,jsonb)', '40001'),
    ('public.prepare_purchase_plan_line_v1(uuid,bigint,uuid,uuid,numeric,text,text)', '40001'),
    ('public.prepare_purchase_plan_product_v1(uuid,bigint,uuid,uuid,numeric,text,text)', '40001'),
    ('public.preview_product_spec_research_v1(uuid,text,jsonb,jsonb,text)', '40001'),
    ('public.record_mercadopago_preference_create_failure(uuid,uuid,text,text,text,integer)', '40001'),
    ('public.refine_supply_need_v1(uuid,bigint,bigint,uuid,text,jsonb,text)', '40001'),
    ('public.reject_supply_need_internal_stock_v1(uuid,bigint,text,text)', '40001'),
    ('public.reject_supply_need_internal_stock_v2(uuid,bigint,bigint,text,text)', '40001'),
    ('public.release_supply_need_stock_v1(uuid,bigint,text,text)', '40001'),
    ('public.remember_supplier_variant_resolution(uuid,uuid,text,text,text,text,integer,text,boolean,text,text,jsonb,uuid,text,text,jsonb)', '40001'),
    ('public.remove_purchase_plan_line_v1(uuid,bigint,uuid,text)', '40001'),
    ('public.replace_supply_need_v1(uuid,bigint,text,numeric,text,text)', '40001'),
    ('public.request_online_order_correction(uuid,bigint,jsonb,text,text,text)', '40001'),
    ('public.respond_public_customer_quote_v1(text,jsonb)', '40001'),
    ('public.reverse_payroll_settlement_v1(uuid,text,uuid,text,text,bigint)', '40001'),
    ('public.save_bank_reconciliation_session_draft_v1(uuid,bigint,jsonb)', '40001'),
    ('public.save_expense_aggregate_internal(text,uuid,timestamp with time zone,jsonb)', 'serialization_failure'),
    ('public.save_payment_terminal_profile_v1(text,jsonb,jsonb)', '40001'),
    ('public.save_payroll_voucher_draft(uuid,text,bigint,jsonb,jsonb)', '40001'),
    ('public.save_product_set_aggregate(jsonb,jsonb,text)', '40001'),
    ('public.save_supplier_contact(uuid,uuid,uuid,timestamp with time zone,uuid,jsonb)', '40001'),
    ('public.save_supplier_relationship_profile_v1_internal(uuid,uuid,timestamp with time zone,jsonb,jsonb,jsonb,jsonb)', '40001'),
    ('public.set_employee_payroll_payment_method(uuid,timestamp with time zone,uuid,text,text,text)', '40001'),
    ('public.set_online_order_test_flag(uuid,boolean,bigint,text)', '40001'),
    ('public.set_purchase_plan_line_note_v1(uuid,bigint,uuid,text,text)', '40001'),
    ('public.set_supplier_contact_status(uuid,uuid,uuid,timestamp with time zone,uuid,boolean)', '40001'),
    ('public.set_supply_need_commercial_target_v1(uuid,bigint,bigint,jsonb,text)', '40001'),
    ('public.set_supply_need_quantity_v1(uuid,bigint,numeric,text,text)', '40001'),
    ('public.smart_task_apply_command(uuid,uuid,boolean,text[],uuid,integer,text,jsonb)', '40001'),
    ('public.stock_cart_ask_v1(uuid,jsonb,uuid)', '40001'),
    ('public.stock_cart_remove_v1(jsonb)', '40001'),
    ('public.take_purchase_priority_batch_v1(jsonb,integer,text)', '40001'),
    ('public.transition_online_order_status(uuid,text,bigint,text,text,text,text,text)', '40001'),
    ('public.update_online_order_internal_notes(uuid,text,bigint,text)', '40001'),
    ('public.update_purchase_plan_line_quantity_v1(uuid,bigint,uuid,numeric,text)', '40001'),
    ('public.update_supplier_accounting_policy_shell(uuid,uuid,timestamp with time zone,jsonb)', '40001'),
    ('public.update_supplier_credential_origin_v1(uuid,uuid,text,text,uuid,timestamp with time zone,text,boolean)', '40001'),
    ('public.update_supplier_engagement_shell(uuid,uuid,timestamp with time zone,jsonb)', '40001'),
    ('public.update_supplier_ocr_template(uuid,uuid,timestamp with time zone,uuid,jsonb)', '40001'),
    ('public.update_supplier_sales_rep(uuid,uuid,timestamp with time zone,uuid,jsonb)', '40001'),
    ('public.update_supply_need_v1(uuid,bigint,text,uuid,numeric,text,text)', '40001'),
    ('public.update_workshop_supply_need_v1(uuid,bigint,text,uuid,numeric,text,uuid,text)', '40001'),
    ('public.upsert_supplier_classification_definition_v2(uuid,text,jsonb,uuid,timestamp with time zone)', '40001'),
    ('public.upsert_supplier_credential_v2(uuid,uuid,text,text,uuid,timestamp with time zone,uuid,text,text,text,text,boolean,boolean)', '40001'),
    ('public.upsert_supplier_credential_v2_secret_required_internal(uuid,uuid,text,text,uuid,timestamp with time zone,uuid,text,text,text,text,boolean,boolean)', '40001')
      ) as functions(signature, answered)
  loop
    execute regexp_replace(
      pg_get_functiondef(v_function.signature),
      $re$(errcode\s*=\s*)'PT409'$re$,
      '\1' || quote_literal(v_function.answered), 'gi');
  end loop;
end
$rollback$;

commit;
