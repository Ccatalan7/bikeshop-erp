-- Lectura después de aplicar 20261229020000_what_a_supplier_owes_is_not_forgotten.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon', 'service_role']) role_name, unnest(array[
      'public.purchase_credit_note_post_internal(uuid,uuid,uuid,jsonb,timestamptz,text,text,text,text,numeric)', 'public.purchase_credit_note_void_internal(uuid,uuid,uuid,text,text)',
      'public.supplier_due_note_internal(uuid)', 'public.supplier_credit_document_internal(uuid)', 'public.supplier_credit_settle_internal(uuid,uuid)',
      'public.supplier_dues_settle_internal(uuid,uuid)', 'public.supplier_due_close_internal(uuid,uuid,uuid,text)', 'public.supplier_dues_rows_internal(uuid,uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and not exists (
    select 1 from unnest(array['public.supplier_dues_v1(uuid)', 'public.supplier_due_close_v1(uuid,text)', 'public.create_purchase_credit_note(uuid,jsonb,timestamptz,text,text,text,text)',
                               'public.void_purchase_credit_note(uuid,text,text)']) signature
     where not has_function_privilege('authenticated', signature, 'execute') or has_function_privilege('anon', signature, 'execute'))
  and not has_table_privilege('authenticated', 'public.supplier_dues', 'select') and not has_table_privilege('authenticated', 'public.supplier_credit_applications', 'select')
  then 1 else 0 end) as cada_uno_lo_suyo;
select 1/(case when pg_get_functiondef('public.supplier_orders_settle_all_v1()'::regprocedure) like '%supplier_dues_settle_internal%'
  and pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure) like '%app.supplier_overpayment%'
  and pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%supplier_dues_rows_internal%'
  and pg_get_functiondef('public.supplier_order_payment_internal(public.supplier_orders,numeric)'::regprocedure) like '%credited%'
  and pg_get_functiondef('public.supplier_order_bill_internal(uuid)'::regprocedure) like '%ordered_total%'
  and pg_get_functiondef('public.validate_purchase_payment_integrity()'::regprocedure) like '%app.supplier_overpayment%'
  and pg_get_functiondef('public.complete_invoice_payment_trace()'::regprocedure) like '%supplier_credit_sums_internal%'
  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%supplier_dues%'
  then 1 else 0 end) as todos_lo_saben;
-- El saldo de cada compra sigue siendo su total menos lo pagado, lo acreditado y lo descontado.
select 1/(case when not exists (
    select 1 from public.purchase_invoices pi
     where pi.status in ('confirmed', 'received', 'paid')
       and (pi.balance <> greatest(greatest(pi.total - pi.credited_amount, 0) - greatest(pi.paid_amount - pi.supplier_refunded_amount, 0) - pi.supplier_credit_received, 0)
         or pi.supplier_credit_balance <> greatest(greatest(pi.paid_amount - pi.supplier_refunded_amount, 0) - greatest(pi.total - pi.credited_amount, 0) - pi.supplier_credit_used, 0)))
  then 1 else 0 end) as los_saldos_cuadran;
select 1/(case when jsonb_typeof(public.supplier_dues_rows_internal('5443b130-cc28-45af-a420-cd500b288890', null)) = 'array' then 1 else 0 end) as se_leen;
