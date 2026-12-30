-- Vuelta atrás de 20261231410000_a_purchase_knows_its_entry.sql: las funciones como estaban en producción el 2026-12-30.
-- Los pagos que quedaron con su documento se dejan así: no estorba a las de antes. Las seis que nadie llamaba no vuelven.

begin;

set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.correct_purchase_payment(p_payment_id uuid, p_expected_updated_at timestamp with time zone, p_operation_key text, p_payment_method_id uuid, p_amount numeric, p_date timestamp with time zone, p_reference text, p_notes text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid;
  v_role text;
  v_permissions jsonb := '{}'::jsonb;
  v_active_profile_count integer;
  v_key text := nullif(btrim(p_operation_key), '');
  v_reference text := nullif(btrim(coalesce(p_reference, '')), '');
  v_notes text := nullif(btrim(coalesce(p_notes, '')), '');
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_amount numeric := public.clp_round(p_amount);
  v_payload jsonb;
  v_payload_hash text;
  v_receipt public.purchase_payment_edit_events%rowtype;
  v_before public.purchase_payments%rowtype;
  v_saved public.purchase_payments%rowtype;
  v_invoice public.purchase_invoices%rowtype;
  v_invoice_after public.purchase_invoices%rowtype;
  v_new_method public.payment_methods%rowtype;
  v_old_method_account_id uuid;
  v_financial_changed boolean;
  v_reference_changed boolean;
  v_notes_changed boolean;
  v_existing_paid numeric;
  v_remaining numeric;
  v_uuid_journal_count integer;
  v_legacy_journal_count integer;
  v_matching_legacy_count integer;
  v_invoice_number_count integer;
  v_same_amount_payment_count integer;
  v_prior_is_legacy boolean := false;
  v_prior_journal public.journal_entries%rowtype;
  v_current_journal_count integer;
  v_current_journal public.journal_entries%rowtype;
  v_line_count integer;
  v_line_debit numeric;
  v_line_credit numeric;
  v_payable_debit_count integer;
  v_method_credit_count integer;
  v_trace_operation_count integer;
  v_trace_operation_id uuid;
  v_stock_movement_count integer;
  v_gross_paid numeric;
  v_credited numeric;
  v_refunded numeric;
  v_net_paid numeric;
  v_effective_total numeric;
  v_expected_balance numeric;
  v_expected_supplier_credit numeric;
  v_expected_status text;
  v_event_id uuid := gen_random_uuid();
  v_event_created_at timestamptz := clock_timestamp();
  v_event_snapshot jsonb;
  v_result jsonb;
begin
  select count(*)::integer
    into v_active_profile_count
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;

  if v_actor is null or v_active_profile_count <> 1 then
    raise exception 'Exactly one active employee tenant is required'
      using errcode = 'insufficient_privilege';
  end if;

  select profile.tenant_id, profile.role,
         coalesce(profile.permissions, '{}'::jsonb)
    into v_tenant, v_role, v_permissions
    from public.user_profiles profile
   where profile.user_id = v_actor
     and profile.is_active is true;

  perform public.assert_purchase_payment_access(v_tenant);

  if v_key is null or length(v_key) > 128 then
    raise exception
      'A valid purchase payment correction operation key is required';
  end if;
  if p_payment_id is null or p_expected_updated_at is null then
    raise exception
      'Purchase payment id and expected updated_at are required';
  end if;
  if p_payment_method_id is null then
    raise exception 'Purchase payment method is required';
  end if;
  if p_amount is null
     or p_amount <= 0
     or p_amount is distinct from public.clp_round(p_amount) then
    raise exception 'Purchase payment amount must be positive whole CLP';
  end if;
  if p_date is null then
    raise exception 'Purchase payment date is required';
  end if;
  if v_reason is null
     or length(v_reason) < 3
     or length(v_reason) > 1000 then
    raise exception
      'A purchase payment correction reason between 3 and 1000 characters is required';
  end if;
  if length(coalesce(v_reference, '')) > 512 then
    raise exception 'Purchase payment reference allows at most 512 characters';
  end if;
  if length(coalesce(v_notes, '')) > 4000 then
    raise exception 'Purchase payment notes allow at most 4000 characters';
  end if;

  v_payload := jsonb_build_object(
    'payment_id', p_payment_id,
    'expected_updated_at', p_expected_updated_at,
    'payment_method_id', p_payment_method_id,
    'amount_clp', v_amount,
    'date', p_date,
    'reference', v_reference,
    'notes', v_notes,
    'reason', v_reason
  );
  v_payload_hash := encode(
    extensions.digest(v_payload::text, 'sha256'),
    'hex'
  );

  perform pg_advisory_xact_lock(hashtextextended(
    v_tenant::text || ':purchase-payment-correction:' || v_key,
    0
  ));

  select * into v_receipt
    from public.purchase_payment_edit_events event
   where event.tenant_id = v_tenant
     and event.operation_key = v_key;
  if found then
    if v_receipt.request_hash is distinct from v_payload_hash then
      raise exception
        'Purchase payment correction key was already used with different content'
        using errcode = 'integrity_constraint_violation';
    end if;
    return v_receipt.response_snapshot
      || jsonb_build_object('replayed', true);
  end if;

  select * into v_before
    from public.purchase_payments payment
   where payment.id = p_payment_id
     and payment.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Purchase payment not found for the active tenant'
      using errcode = 'insufficient_privilege';
  end if;

  if v_before.updated_at is distinct from p_expected_updated_at then
    raise exception
      'Purchase payment was modified after this form was loaded'
      using errcode = 'serialization_failure';
  end if;
  if v_before.deleted_at is not null then
    raise exception 'Deleted purchase payments cannot be corrected'
      using errcode = 'check_violation';
  end if;

  select * into v_invoice
    from public.purchase_invoices invoice
   where invoice.id = v_before.invoice_id
     and invoice.tenant_id = v_tenant
   for update;
  if not found then
    raise exception
      'Purchase payment invoice is missing or belongs to another tenant'
      using errcode = 'foreign_key_violation';
  end if;
  if lower(coalesce(v_invoice.status, '')) in (
    'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada'
  ) then
    raise exception
      'Payments on cancelled purchase invoices cannot be corrected'
      using errcode = 'check_violation';
  end if;

  v_financial_changed :=
    p_payment_method_id is distinct from v_before.payment_method_id
    or v_amount is distinct from public.clp_round(v_before.amount)
    or p_date is distinct from v_before.date;
  v_reference_changed := v_reference is distinct from
    nullif(btrim(coalesce(v_before.reference, '')), '');
  v_notes_changed := v_notes is distinct from
    nullif(btrim(coalesce(v_before.notes, '')), '');

  if not v_financial_changed
     and not v_reference_changed
     and not v_notes_changed then
    raise exception 'Purchase payment correction contains no changes'
      using errcode = 'check_violation';
  end if;

  if v_financial_changed
     and v_role not in ('admin', 'manager', 'accountant')
     and coalesce(v_permissions->'access_accounting', 'false'::jsonb)
           is distinct from 'true'::jsonb then
    raise exception
      'Financial purchase payment corrections require accounting authorization'
      using errcode = 'insufficient_privilege';
  end if;

  select * into v_new_method
    from public.payment_methods method
   where method.id = p_payment_method_id
     and method.tenant_id = v_tenant
     and (
       p_payment_method_id = v_before.payment_method_id
       or method.is_active is true
     );
  if not found then
    raise exception
      'Purchase payment method is unavailable for the current tenant'
      using errcode = 'insufficient_privilege';
  end if;
  if v_new_method.requires_reference and v_reference is null then
    raise exception 'Payment method requires a reference'
      using errcode = 'check_violation';
  end if;

  select method.account_id
    into v_old_method_account_id
    from public.payment_methods method
   where method.id = v_before.payment_method_id
     and method.tenant_id = v_tenant;
  if not found then
    raise exception
      'Historical purchase payment method requires accounting review'
      using errcode = 'check_violation';
  end if;

  select public.clp_round(coalesce(sum(payment.amount), 0))
    into v_existing_paid
    from public.purchase_payments payment
   where payment.invoice_id = v_before.invoice_id
     and payment.tenant_id = v_tenant
     and payment.deleted_at is null
     and payment.id is distinct from v_before.id;
  v_remaining := public.clp_round(
    greatest(coalesce(v_invoice.total, 0) - v_existing_paid, 0)
  );
  if v_amount > v_remaining then
    raise exception
      'Purchase payment exceeds the invoice gross remaining balance: %, amount: %',
      v_remaining, v_amount
      using errcode = 'check_violation';
  end if;

  select count(*)::integer
    into v_uuid_journal_count
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_before.id::text;

  select
    count(*)::integer,
    count(*) filter (
      where public.clp_round(entry.total_debit)
              = public.clp_round(v_before.amount)
        and public.clp_round(entry.total_credit)
              = public.clp_round(v_before.amount)
        and lower(entry.status) = 'posted'
    )::integer
    into v_legacy_journal_count, v_matching_legacy_count
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice.invoice_number;

  if v_uuid_journal_count > 1
     or (v_uuid_journal_count = 1 and v_legacy_journal_count > 0) then
    raise exception
      'Purchase payment has mixed or duplicate settlement journals; correction stopped for accounting review'
      using errcode = 'check_violation';
  elsif v_uuid_journal_count = 1 then
    select * into v_prior_journal
      from public.journal_entries entry
     where entry.tenant_id = v_tenant
       and entry.source_module = 'purchase_payments'
       and entry.source_reference = v_before.id::text
     for update;
  elsif v_legacy_journal_count = 0 then
    raise exception
      'Purchase payment has no recognized settlement journal; correction stopped for accounting review'
      using errcode = 'check_violation';
  else
    select count(*)::integer
      into v_invoice_number_count
      from public.purchase_invoices invoice
     where invoice.tenant_id = v_tenant
       and invoice.invoice_number = v_invoice.invoice_number;
    select count(*)::integer
      into v_same_amount_payment_count
      from public.purchase_payments payment
     where payment.tenant_id = v_tenant
       and payment.invoice_id = v_invoice.id
       and payment.deleted_at is null
       and public.clp_round(payment.amount)
             = public.clp_round(v_before.amount);

    if v_legacy_journal_count <> 1
       or v_matching_legacy_count <> 1
       or v_invoice_number_count <> 1
       or v_same_amount_payment_count <> 1 then
      raise exception
        'Legacy purchase payment journal is ambiguous (journals %, matching %, invoice numbers %, same-amount payments %); correction stopped for accounting review',
        v_legacy_journal_count, v_matching_legacy_count,
        v_invoice_number_count, v_same_amount_payment_count
        using errcode = 'check_violation';
    end if;

    select * into v_prior_journal
      from public.journal_entries entry
     where entry.tenant_id = v_tenant
       and entry.source_module = 'purchase_payments'
       and entry.source_reference = v_invoice.invoice_number
     for update;
    v_prior_is_legacy := true;
  end if;

  if v_prior_journal.id is null
     or lower(v_prior_journal.status) <> 'posted'
     or public.clp_round(v_prior_journal.total_debit)
          is distinct from public.clp_round(v_before.amount)
     or public.clp_round(v_prior_journal.total_credit)
          is distinct from public.clp_round(v_before.amount) then
    raise exception
      'Purchase payment current journal requires accounting review before correction'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer,
         public.clp_round(coalesce(sum(line.debit_amount), 0)),
         public.clp_round(coalesce(sum(line.credit_amount), 0)),
         count(*) filter (
           where line.account_code = '2101'
             and public.clp_round(line.debit_amount)
                   = public.clp_round(v_before.amount)
             and public.clp_round(line.credit_amount) = 0
         )::integer,
         count(*) filter (
           where line.account_id = v_old_method_account_id
             and public.clp_round(line.credit_amount)
                   = public.clp_round(v_before.amount)
             and public.clp_round(line.debit_amount) = 0
         )::integer
    into v_line_count, v_line_debit, v_line_credit,
         v_payable_debit_count, v_method_credit_count
    from public.journal_lines line
   where line.entry_id = v_prior_journal.id
     and line.tenant_id = v_tenant;

  if v_line_count <> 2
     or v_line_debit is distinct from public.clp_round(v_before.amount)
     or v_line_credit is distinct from public.clp_round(v_before.amount)
     or v_payable_debit_count <> 1
     or v_method_credit_count <> 1 then
    raise exception
      'Purchase payment journal lines require accounting review before correction'
      using errcode = 'check_violation';
  end if;

  perform set_config(
    'app.purchase_payment_correction_command',
    'true',
    true
  );
  perform set_config('app.inventory_idempotency_key', v_key, true);
  perform set_config(
    'app.journal_supersession_reason',
    'purchase_payment_audited_correction',
    true
  );

  update public.purchase_payments payment
     set payment_method_id = p_payment_method_id,
         amount = v_amount,
         date = p_date,
         reference = v_reference,
         notes = v_notes,
         updated_at = clock_timestamp()
   where payment.id = v_before.id
     and payment.tenant_id = v_tenant
  returning * into v_saved;

  if v_saved.tenant_id is distinct from v_before.tenant_id
     or v_saved.invoice_id is distinct from v_before.invoice_id
     or v_saved.idempotency_key is distinct from v_before.idempotency_key
     or v_saved.created_at is distinct from v_before.created_at
     or v_saved.deleted_at is distinct from v_before.deleted_at
     or v_saved.deleted_by is distinct from v_before.deleted_by then
    raise exception 'Purchase payment identity changed during correction'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer
    into v_current_journal_count
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_saved.id::text;
  if v_current_journal_count <> 1 then
    raise exception
      'Purchase payment correction did not leave exactly one current journal'
      using errcode = 'check_violation';
  end if;

  select * into v_current_journal
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_saved.id::text;

  if lower(v_current_journal.status) <> 'posted'
     or public.clp_round(v_current_journal.total_debit)
          is distinct from public.clp_round(v_saved.amount)
     or public.clp_round(v_current_journal.total_credit)
          is distinct from public.clp_round(v_saved.amount) then
    raise exception
      'Purchase payment correction did not leave one balanced posted journal'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer,
         public.clp_round(coalesce(sum(line.debit_amount), 0)),
         public.clp_round(coalesce(sum(line.credit_amount), 0)),
         count(*) filter (
           where line.account_code = '2101'
             and public.clp_round(line.debit_amount)
                   = public.clp_round(v_saved.amount)
             and public.clp_round(line.credit_amount) = 0
         )::integer,
         count(*) filter (
           where line.account_id = v_new_method.account_id
             and public.clp_round(line.credit_amount)
                   = public.clp_round(v_saved.amount)
             and public.clp_round(line.debit_amount) = 0
         )::integer
    into v_line_count, v_line_debit, v_line_credit,
         v_payable_debit_count, v_method_credit_count
    from public.journal_lines line
   where line.entry_id = v_current_journal.id
     and line.tenant_id = v_tenant;

  if v_line_count <> 2
     or v_line_debit is distinct from public.clp_round(v_saved.amount)
     or v_line_credit is distinct from public.clp_round(v_saved.amount)
     or v_payable_debit_count <> 1
     or v_method_credit_count <> 1 then
    raise exception
      'Purchase payment journal lines do not reconcile to accounts payable and the selected settlement account'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer,
         (array_agg(operation.id order by operation.started_at, operation.id))[1]
    into v_trace_operation_count, v_trace_operation_id
    from public.inventory_accounting_operations operation
   where operation.tenant_id = v_tenant
     and operation.operation_key = format(
       'purchase_payment:%s:update:%s',
       v_saved.id,
       v_key
     )
     and operation.document_type = 'purchase_payment'
     and operation.document_id = v_saved.id
     and operation.action = 'update'
     and operation.outcome = 'completed';
  if v_trace_operation_count <> 1 then
    raise exception
      'Completed purchase payment correction trace was not recorded exactly once'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer
    into v_stock_movement_count
    from public.stock_movements movement
   where movement.tenant_id = v_tenant
     and movement.operation_id = v_trace_operation_id;
  if v_stock_movement_count <> 0 then
    raise exception
      'Purchase payment correction created an inventory movement'
      using errcode = 'check_violation';
  end if;

  if v_financial_changed or v_prior_is_legacy then
    if v_current_journal.id = v_prior_journal.id then
      raise exception
        'Purchase payment correction did not supersede the required journal'
        using errcode = 'check_violation';
    end if;
    if not exists (
      select 1
        from public.journal_supersession_evidence evidence
       where evidence.tenant_id = v_tenant
         and evidence.journal_entry_id = v_prior_journal.id
         and evidence.operation_id = v_trace_operation_id
         and evidence.source_module = 'purchase_payments'
         and evidence.source_reference = case
           when v_prior_is_legacy then v_invoice.invoice_number
           else v_saved.id::text
         end
         and evidence.captured_reason
               = 'purchase_payment_audited_correction'
    ) then
      raise exception
        'Superseded purchase payment journal evidence was not preserved'
        using errcode = 'check_violation';
    end if;
  elsif v_current_journal.id is distinct from v_prior_journal.id then
    raise exception
      'Metadata-only purchase payment correction replaced its canonical journal'
      using errcode = 'check_violation';
  end if;

  if v_prior_is_legacy and exists (
    select 1
      from public.journal_entries entry
     where entry.tenant_id = v_tenant
       and entry.source_module = 'purchase_payments'
       and entry.source_reference = v_invoice.invoice_number
  ) then
    raise exception
      'Legacy purchase payment journal remained active after canonical relink'
      using errcode = 'check_violation';
  end if;

  if (v_financial_changed or v_prior_is_legacy)
     and (
       v_current_journal.operation_id is distinct from v_trace_operation_id
       or v_current_journal.source_document_type
            is distinct from 'purchase_payment'
       or v_current_journal.source_document_id is distinct from v_saved.id
     ) then
    raise exception
      'Replacement purchase payment journal is not linked to its correction trace'
      using errcode = 'check_violation';
  end if;

  select * into v_invoice_after
    from public.purchase_invoices invoice
   where invoice.id = v_saved.invoice_id
     and invoice.tenant_id = v_tenant;

  select public.clp_round(coalesce(sum(payment.amount), 0))
    into v_gross_paid
    from public.purchase_payments payment
   where payment.invoice_id = v_saved.invoice_id
     and payment.tenant_id = v_tenant
     and payment.deleted_at is null;
  select public.clp_round(coalesce(sum(note.total_amount), 0))
    into v_credited
    from public.purchase_credit_notes note
   where note.purchase_invoice_id = v_saved.invoice_id
     and note.tenant_id = v_tenant
     and note.status = 'posted';
  select public.clp_round(coalesce(sum(refund.amount), 0))
    into v_refunded
    from public.purchase_supplier_refunds refund
   where refund.purchase_invoice_id = v_saved.invoice_id
     and refund.tenant_id = v_tenant
     and refund.status = 'posted';

  v_net_paid := greatest(v_gross_paid - v_refunded, 0);
  v_effective_total := greatest(
    public.clp_round(v_invoice_after.total) - v_credited,
    0
  );
  v_expected_balance := greatest(v_effective_total - v_net_paid
    - (select sums.received from public.supplier_credit_sums_internal(v_saved.invoice_id) sums), 0);
  v_expected_supplier_credit := greatest(v_net_paid - v_effective_total
    - (select sums.used from public.supplier_credit_sums_internal(v_saved.invoice_id) sums), 0);

  if v_invoice.status = 'received'
     or v_invoice.received_date is not null then
    v_expected_status := 'received';
  elsif v_invoice.status in ('draft', 'sent') then
    v_expected_status := v_invoice.status;
  elsif v_expected_balance = 0
     and (
       v_gross_paid > 0
       or v_credited >= public.clp_round(v_invoice.total)
     ) then
    v_expected_status := 'paid';
  elsif v_net_paid > 0 and v_expected_balance > 0 then
    v_expected_status := 'confirmed';
  else
    v_expected_status := case
      when v_invoice.status = 'paid' then 'confirmed'
      else v_invoice.status
    end;
  end if;

  if public.clp_round(v_invoice_after.paid_amount)
       is distinct from v_gross_paid
     or public.clp_round(v_invoice_after.credited_amount)
       is distinct from v_credited
     or public.clp_round(v_invoice_after.supplier_refunded_amount)
       is distinct from v_refunded
     or public.clp_round(v_invoice_after.balance)
       is distinct from v_expected_balance
     or public.clp_round(v_invoice_after.supplier_credit_balance)
       is distinct from v_expected_supplier_credit
     or v_invoice_after.status is distinct from v_expected_status then
    raise exception
      'Purchase invoice settlement does not reconcile after payment correction'
      using errcode = 'check_violation';
  end if;

  v_event_snapshot := jsonb_build_object(
    'id', v_event_id,
    'tenant_id', v_tenant,
    'payment_id', v_saved.id,
    'invoice_id', v_saved.invoice_id,
    'operation_key', v_key,
    'reason', v_reason,
    'financial_fields_changed', v_financial_changed,
    'legacy_journal_relinked', v_prior_is_legacy,
    'before_snapshot', to_jsonb(v_before),
    'after_snapshot', to_jsonb(v_saved),
    'trace_operation_id', v_trace_operation_id,
    'prior_journal_entry_id', v_prior_journal.id,
    'current_journal_entry_id', v_current_journal.id,
    'created_by', v_actor,
    'created_at', v_event_created_at
  );
  v_result := jsonb_build_object(
    'payment', to_jsonb(v_saved),
    'event', v_event_snapshot,
    'financial_fields_changed', v_financial_changed,
    'legacy_journal_relinked', v_prior_is_legacy,
    'replayed', false
  );

  insert into public.purchase_payment_edit_events (
    id, tenant_id, payment_id, invoice_id, operation_key,
    request_hash, request_snapshot, reason, financial_fields_changed,
    legacy_journal_relinked, before_snapshot, after_snapshot,
    trace_operation_id, prior_journal_entry_id, current_journal_entry_id,
    response_snapshot, created_by, created_at
  ) values (
    v_event_id, v_tenant, v_saved.id, v_saved.invoice_id, v_key,
    v_payload_hash, v_payload, v_reason, v_financial_changed,
    v_prior_is_legacy, to_jsonb(v_before), to_jsonb(v_saved),
    v_trace_operation_id, v_prior_journal.id, v_current_journal.id,
    v_result, v_actor, v_event_created_at
  );

  perform set_config(
    'app.purchase_payment_correction_command',
    '',
    true
  );
  perform set_config('app.inventory_idempotency_key', '', true);
  perform set_config('app.journal_supersession_reason', '', true);
  return v_result;
exception
  when others then
    perform set_config(
      'app.purchase_payment_correction_command',
      '',
      true
    );
    perform set_config('app.inventory_idempotency_key', '', true);
    perform set_config('app.journal_supersession_reason', '', true);
    raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_invoice_journal_entry(p_invoice purchase_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_exists boolean;
  v_entry_id uuid := gen_random_uuid();
  v_inventory_account_id uuid;
  v_workshop_consumables_account_id uuid;
  v_iva_account_id uuid;
  v_payable_account_id uuid;
  v_description text;
  v_items jsonb := '[]'::jsonb;
  v_item record;
  v_inventory_subtotal numeric(12,2) := 0;
  v_workshop_subtotal numeric(12,2) := 0;
  v_total_item_subtotal numeric(12,2) := 0;
  v_scaled_subtotal numeric(12,2) := 0;
  v_subtotal_delta numeric(12,2) := 0;
begin
  raise notice '🔵 START create_purchase_invoice_journal_entry for invoice %', p_invoice.id;

  if p_invoice.id is null then
    raise notice '❌ Invoice ID is null, returning';
    return;
  end if;

  raise notice '✅ Invoice ID: %, tenant_id: %', p_invoice.id, p_invoice.tenant_id;

  select exists (
    select 1
    from public.journal_entries
    where source_module = 'purchase_invoices'
      and source_reference = p_invoice.invoice_number
      and tenant_id = p_invoice.tenant_id
  ) into v_exists;

  if v_exists then
    raise notice '⚠️ Entry already exists for invoice %, skipping', p_invoice.id;
    return;
  end if;

  raise notice '✅ No existing entry found, proceeding...';

  v_inventory_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '1105',
    'Inventarios',
    'asset',
    'currentAsset',
    'Valor del inventario de productos',
    null
  );

  v_workshop_consumables_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '5101',
    'Consumibles de Taller',
    'expense',
    'costOfGoodsSold',
    'Materiales y consumibles de uso rápido aplicados directamente en el taller',
    null
  );

  v_iva_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '2120',
    'IVA Crédito Fiscal',
    'asset',
    'currentAsset',
    'IVA pagado en compras, recuperable',
    null
  );

  v_payable_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '2101',
    'Cuentas por Pagar Proveedores',
    'liability',
    'currentLiability',
    'Obligaciones con proveedores',
    null
  );

  v_description := format('Factura compra %s - %s',
    p_invoice.invoice_number,
    coalesce(p_invoice.supplier_name, 'Proveedor')
  );

  v_items := coalesce(p_invoice.items, '[]'::jsonb);

  for v_item in
    select
      coalesce(nullif(item->>'purchase_treatment', ''), 'inventory')::text as purchase_treatment,
      greatest(
        (coalesce((item->>'quantity')::numeric, 0) *
         coalesce((item->>'unit_cost')::numeric, 0)) -
        coalesce((item->>'discount')::numeric, 0),
        0
      )::numeric(12,2) as line_subtotal
    from jsonb_array_elements(v_items) as item
  loop
    if coalesce(v_item.line_subtotal, 0) <= 0 then
      continue;
    end if;

    v_total_item_subtotal := v_total_item_subtotal + v_item.line_subtotal;

    if v_item.purchase_treatment = 'workshop_consumable' then
      v_workshop_subtotal := v_workshop_subtotal + v_item.line_subtotal;
    else
      v_inventory_subtotal := v_inventory_subtotal + v_item.line_subtotal;
    end if;
  end loop;

  v_scaled_subtotal := coalesce(p_invoice.subtotal, 0);

  if v_total_item_subtotal <= 0 then
    v_inventory_subtotal := v_scaled_subtotal;
    v_workshop_subtotal := 0;
  elsif abs(v_total_item_subtotal - v_scaled_subtotal) > 0.01 then
    v_inventory_subtotal := round(
      (v_inventory_subtotal / v_total_item_subtotal) * v_scaled_subtotal,
      2
    );
    v_workshop_subtotal := round(
      (v_workshop_subtotal / v_total_item_subtotal) * v_scaled_subtotal,
      2
    );

    v_subtotal_delta := round(
      v_scaled_subtotal - v_inventory_subtotal - v_workshop_subtotal,
      2
    );

    if v_subtotal_delta <> 0 then
      if v_inventory_subtotal >= v_workshop_subtotal then
        v_inventory_subtotal := v_inventory_subtotal + v_subtotal_delta;
      else
        v_workshop_subtotal := v_workshop_subtotal + v_subtotal_delta;
      end if;
    end if;
  end if;

  insert into public.journal_entries (
    id,
    tenant_id,
    entry_number,
    entry_date,
    description,
    type,
    source_module,
    source_reference,
    status,
    total_debit,
    total_credit,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    p_invoice.tenant_id,
    public.get_next_document_number(p_invoice.tenant_id, 'journal_entry'),
    public.accounting_day_internal(p_invoice.tenant_id, coalesce(p_invoice.date, now())),
    v_description,
    'purchase',
    'purchase_invoices',
    p_invoice.invoice_number,
    'posted',
    p_invoice.total,
    p_invoice.total,
    now(),
    now()
  );

  if v_inventory_subtotal > 0 then
    insert into public.journal_lines (
      id,
      entry_id,
      account_id,
      tenant_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_entry_id,
      v_inventory_account_id,
      p_invoice.tenant_id,
      '1105',
      'Inventarios',
      v_description,
      v_inventory_subtotal,
      0,
      now(),
      now()
    );
  end if;

  if v_workshop_subtotal > 0 then
    insert into public.journal_lines (
      id,
      entry_id,
      account_id,
      tenant_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_entry_id,
      v_workshop_consumables_account_id,
      p_invoice.tenant_id,
      '5101',
      'Consumibles de Taller',
      v_description,
      v_workshop_subtotal,
      0,
      now(),
      now()
    );
  end if;

  insert into public.journal_lines (
    id,
    entry_id,
    account_id,
    tenant_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_entry_id,
    v_iva_account_id,
    p_invoice.tenant_id,
    '2120',
    'IVA Crédito Fiscal',
    v_description,
    p_invoice.tax,
    0,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    entry_id,
    account_id,
    tenant_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_entry_id,
    v_payable_account_id,
    p_invoice.tenant_id,
    '2101',
    'Cuentas por Pagar Proveedores',
    v_description,
    0,
    p_invoice.total,
    now(),
    now()
  );

  raise notice '✅ Journal entry created successfully for invoice %', p_invoice.id;
  raise notice '🎉 DONE - Entry ID: %, Total: %', v_entry_id, p_invoice.total;
end;
$function$;

CREATE OR REPLACE FUNCTION public.delete_purchase_invoice_journal_entry(p_tenant_id uuid, p_invoice_number text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_tenant_id is null or p_invoice_number is null then
    return;
  end if;

  delete from public.journal_entries
   where tenant_id = p_tenant_id
     and source_module = 'purchase_invoices'
     and source_reference = p_invoice_number;

  -- Legacy payment entries referenced the invoice number instead of the
  -- payment id.
  delete from public.journal_entries
   where tenant_id = p_tenant_id
     and source_module = 'purchase_payments'
     and source_reference = p_invoice_number;
end;
$function$;

CREATE OR REPLACE FUNCTION public.delete_purchase_payment_journal_entry(p_payment_id uuid, p_invoice_id uuid, p_tenant_id uuid, p_expected_amount numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_invoice_number text;
  v_id_journal_count integer;
  v_legacy_journal_count integer;
  v_matching_legacy_count integer;
begin
  if p_payment_id is null then
    return;
  end if;

  select invoice.invoice_number
    into v_invoice_number
    from public.purchase_invoices invoice
   where invoice.id = p_invoice_id
     and invoice.tenant_id = p_tenant_id;

  select count(*)::integer
    into v_id_journal_count
    from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = p_payment_id::text;

  select
    count(*)::integer,
    count(*) filter (
      where public.clp_round(entry.total_debit)
              = public.clp_round(p_expected_amount)
        and public.clp_round(entry.total_credit)
              = public.clp_round(p_expected_amount)
        and lower(entry.status) = 'posted'
    )::integer
    into v_legacy_journal_count, v_matching_legacy_count
    from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and v_invoice_number is not null
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);

  if v_id_journal_count > 1
     or (v_id_journal_count = 1 and v_legacy_journal_count > 0) then
    raise exception
      'Purchase payment % has mixed or duplicate current journals; correction stopped for accounting review',
      p_payment_id
      using errcode = 'check_violation';
  elsif v_id_journal_count = 1 then
    delete from public.journal_entries entry
     where entry.tenant_id = p_tenant_id
       and entry.source_module = 'purchase_payments'
       and entry.source_reference = p_payment_id::text;
    return;
  end if;

  if v_legacy_journal_count = 0 then
    raise exception
      'Purchase payment % has no recognized settlement journal; correction stopped for accounting review',
      p_payment_id
      using errcode = 'check_violation';
  end if;

  if v_legacy_journal_count <> 1 or v_matching_legacy_count <> 1 then
    raise exception
      'Legacy purchase payment journals for invoice % are ambiguous (journals %, matching amount %); correction stopped for accounting review',
      v_invoice_number, v_legacy_journal_count, v_matching_legacy_count
      using errcode = 'check_violation';
  end if;

  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_purchase_invoice_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_old_status text;
  v_new_status text;
  v_timezone text;
  v_new_day date;
begin
  raise notice 'handle_purchase_invoice_change: TG_OP=%', TG_OP;

  if TG_OP = 'INSERT' then
    v_new_status := NEW.status;
    raise notice 'handle_purchase_invoice_change: INSERT invoice %, status %', NEW.id, v_new_status;

    -- Inventory: ONLY if inserted directly as 'received' (rare case)
    if v_new_status = 'received' then
      raise notice 'handle_purchase_invoice_change: INSERT at received, consuming inventory';
      perform public.consume_purchase_invoice_inventory(NEW);
    end if;

    -- Journal: If inserted at 'confirmed' or later
    if v_new_status IN ('confirmed', 'received', 'paid') then
      raise notice 'handle_purchase_invoice_change: INSERT at confirmed/received/paid, creating journal entry';
      perform public.create_purchase_invoice_journal_entry(NEW);
    end if;

    perform public.recalculate_purchase_invoice_payments(NEW.id);
    return NEW;

  elsif TG_OP = 'UPDATE' then
    v_old_status := OLD.status;
    v_new_status := NEW.status;

    raise notice 'handle_purchase_invoice_change: UPDATE invoice %, old status %, new status %', NEW.id, v_old_status, v_new_status;

    -- INVENTORY HANDLING: ONLY at 'received' status
    -- Different logic for standard vs prepayment models:
    --
    -- STANDARD MODEL: Draft→Confirmed→RECEIVED→Paid
    --   Inventory added at 'received', stays through 'paid'
    --   So: received<->paid transitions do NOT change inventory
    --
    -- PREPAYMENT MODEL: Draft→Confirmed→Paid→RECEIVED
    --   Inventory added at 'received' (after payment)
    --   So: received<->paid transitions DO change inventory

    if NEW.prepayment_model then
      -- PREPAYMENT MODEL: Inventory changes whenever entering/leaving 'received'
      if v_old_status != 'received' AND v_new_status = 'received' then
        -- Transitioning TO received (from any status): add inventory
        raise notice 'handle_purchase_invoice_change: [PREPAYMENT] transitioning TO received from %, consuming inventory', v_old_status;
        perform public.consume_purchase_invoice_inventory(NEW);

      elsif v_old_status = 'received' AND v_new_status != 'received' then
        -- Transitioning FROM received (to any status): remove inventory
        raise notice 'handle_purchase_invoice_change: [PREPAYMENT] transitioning FROM received to %, restoring inventory', v_new_status;
        perform public.restore_purchase_invoice_inventory(OLD);

      elsif v_old_status = 'received' AND v_new_status = 'received' then
        -- Only physical item changes may replace the received stock snapshot.
        if public.invoice_inventory_signature(OLD.items)
             is distinct from public.invoice_inventory_signature(NEW.items) then
          raise notice 'handle_purchase_invoice_change: [PREPAYMENT] received items changed, updating inventory';
          perform public.restore_purchase_invoice_inventory(OLD);
          perform public.consume_purchase_invoice_inventory(NEW);
        else
          raise notice 'handle_purchase_invoice_change: [PREPAYMENT] received without item changes, no inventory change';
        end if;
      end if;

    else
      -- STANDARD MODEL: Inventory changes only when entering/leaving 'received' from/to non-paid statuses
      if v_old_status <> 'received' AND v_new_status = 'received' then
        -- Transitioning TO received from confirmed/sent/draft: add inventory
        raise notice 'handle_purchase_invoice_change: [STANDARD] transitioning TO received from %, consuming inventory', v_old_status;
        perform public.consume_purchase_invoice_inventory(NEW);

      elsif v_old_status = 'received' AND v_new_status NOT IN ('received', 'paid') then
        -- Transitioning FROM received to confirmed/sent/draft: remove inventory
        -- Note: received→paid does NOT remove (goods stay in standard flow)
        raise notice 'handle_purchase_invoice_change: [STANDARD] transitioning FROM received to %, restoring inventory', v_new_status;
        perform public.restore_purchase_invoice_inventory(OLD);

      elsif v_old_status = 'received' AND v_new_status = 'received' then
        -- Only physical item changes may replace the received stock snapshot.
        if public.invoice_inventory_signature(OLD.items)
             is distinct from public.invoice_inventory_signature(NEW.items) then
          raise notice 'handle_purchase_invoice_change: [STANDARD] received items changed, updating inventory';
          perform public.restore_purchase_invoice_inventory(OLD);
          perform public.consume_purchase_invoice_inventory(NEW);
        else
          raise notice 'handle_purchase_invoice_change: [STANDARD] received without item changes, no inventory change';
        end if;
      end if;
    end if;

    -- JOURNAL ENTRY HANDLING: Create ONCE at 'confirmed', delete when reverting
    -- The journal entry represents the purchase transaction (Dr Inventory / Cr Accounts Payable)
    -- It should NOT be recreated when moving between confirmed→received→paid
    -- It should ONLY be recreated if staying at same status but amounts changed

    if v_old_status IN ('draft', 'sent', 'cancelled') AND v_new_status IN ('confirmed', 'received', 'paid') then
      -- Transitioning TO confirmed/received/paid: create journal entry
      raise notice 'handle_purchase_invoice_change: transitioning TO confirmed/received/paid, creating journal entry';
      perform public.create_purchase_invoice_journal_entry(NEW);

    elsif v_old_status IN ('confirmed', 'received', 'paid') AND v_new_status IN ('draft', 'sent', 'cancelled') then
      -- Transitioning FROM confirmed/received/paid to draft/sent/cancelled: delete journal entry
      raise notice 'handle_purchase_invoice_change: transitioning FROM confirmed/received/paid, deleting journal entry';
      perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.invoice_number);

    elsif v_old_status = v_new_status AND v_old_status IN ('confirmed', 'received', 'paid') then
      -- Staying at same confirmed+ status but invoice data might have changed
      -- Only recreate journal if amounts changed (not just status transition)
      if OLD.subtotal IS DISTINCT FROM NEW.subtotal OR
         OLD.tax IS DISTINCT FROM NEW.tax OR
         OLD.total IS DISTINCT FROM NEW.total OR
         OLD.supplier_id IS DISTINCT FROM NEW.supplier_id then
        raise notice 'handle_purchase_invoice_change: amounts changed at same status, recreating journal entry';
        perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.invoice_number);
        perform public.create_purchase_invoice_journal_entry(NEW);
      elsif OLD.date IS DISTINCT FROM NEW.date then
        -- The entry belongs to the document: a corrected emission date moves
        -- it to that day, keeping its number and lines (2026-10-30).
        select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
          into v_timezone
          from public.tenants tenant
         where tenant.id = NEW.tenant_id;
        v_new_day := (NEW.date at time zone coalesce(v_timezone, 'America/Santiago'))::date;

        update public.journal_entries entry
           set entry_date = v_new_day
         where entry.tenant_id = NEW.tenant_id
           and entry.source_module = 'purchase_invoices'
           and (
             entry.source_document_id = NEW.id
             or (
               entry.source_document_id is null
               and entry.source_reference = OLD.invoice_number
             )
           )
           and entry.entry_date is distinct from v_new_day;
      end if;
    end if;

    -- Only recalculate if this is NOT a payment-only update (prevents infinite recursion)
    -- If only paid_amount, balance, or status changed → skip recalculate (it's from recalculate itself)
    -- If items, total, subtotal, tax, or other fields changed → call recalculate
    if OLD.items IS DISTINCT FROM NEW.items OR
       OLD.subtotal IS DISTINCT FROM NEW.subtotal OR
       OLD.tax IS DISTINCT FROM NEW.tax OR
       OLD.total IS DISTINCT FROM NEW.total OR
       OLD.supplier_id IS DISTINCT FROM NEW.supplier_id OR
       OLD.prepayment_model IS DISTINCT FROM NEW.prepayment_model then
      raise notice 'handle_purchase_invoice_change: invoice data changed, recalculating payments';
      perform public.recalculate_purchase_invoice_payments(NEW.id);
    else
      raise notice 'handle_purchase_invoice_change: only payment fields changed, skipping recalculate to avoid recursion';
    end if;

    return NEW;

  elsif TG_OP = 'DELETE' then
    v_old_status := OLD.status;
    raise notice 'handle_purchase_invoice_change: DELETE invoice %, status %', OLD.id, v_old_status;

    -- Restore inventory if was received
    if v_old_status = 'received' then
      raise notice 'handle_purchase_invoice_change: deleting received invoice, restoring inventory';
      perform public.restore_purchase_invoice_inventory(OLD);
    end if;

    -- Delete journal entry if was confirmed or later
    if v_old_status IN ('confirmed', 'received', 'paid') then
      raise notice 'handle_purchase_invoice_change: deleting confirmed/received/paid invoice, deleting journal entry';
      perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.invoice_number);
    end if;

    return OLD;
  end if;

  return NULL;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_purchase_payment_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_invoice_number text;
  v_uuid_journal_count integer := 0;
  v_legacy_journal_count integer := 0;
begin
  if TG_OP = 'INSERT' then
    perform public.create_purchase_payment_journal_entry(NEW.id);
    perform public.recalculate_purchase_invoice_payments(NEW.invoice_id);
  elsif TG_OP = 'UPDATE' then
    if NEW.tenant_id is not distinct from OLD.tenant_id
       and NEW.invoice_id is not distinct from OLD.invoice_id
       and NEW.payment_method_id is not distinct from OLD.payment_method_id
       and NEW.amount is not distinct from OLD.amount
       and NEW.date is not distinct from OLD.date
       and NEW.deleted_at is not distinct from OLD.deleted_at then
      select invoice.invoice_number
        into v_invoice_number
        from public.purchase_invoices invoice
       where invoice.id = OLD.invoice_id
         and invoice.tenant_id = OLD.tenant_id;

      select count(*)::integer
        into v_uuid_journal_count
        from public.journal_entries entry
       where entry.tenant_id = OLD.tenant_id
         and entry.source_module = 'purchase_payments'
         and entry.source_reference = OLD.id::text;

      select count(*)::integer
        into v_legacy_journal_count
        from public.journal_entries entry
       where entry.tenant_id = OLD.tenant_id
         and entry.source_module = 'purchase_payments'
         and v_invoice_number is not null
         and entry.source_reference = v_invoice_number;

      if v_uuid_journal_count = 1 and v_legacy_journal_count = 0 then
        return NEW;
      end if;
    end if;

    if NEW.invoice_id is distinct from OLD.invoice_id then
      perform public.recalculate_purchase_invoice_payments(OLD.invoice_id);
    end if;
    perform public.delete_purchase_payment_journal_entry(
      OLD.id, OLD.invoice_id, OLD.tenant_id, OLD.amount
    );
    perform public.create_purchase_payment_journal_entry(NEW.id);
    perform public.recalculate_purchase_invoice_payments(NEW.invoice_id);
  elsif TG_OP = 'DELETE' then
    perform public.delete_purchase_payment_journal_entry(
      OLD.id, OLD.invoice_id, OLD.tenant_id, OLD.amount
    );
    perform public.recalculate_purchase_invoice_payments(OLD.invoice_id);
  end if;
  return null;
end;
$function$;

revoke all on function public.delete_purchase_invoice_journal_entry(uuid, text) from public, anon, authenticated;
drop function if exists public.delete_purchase_invoice_journal_entry(uuid, uuid, text);
drop function if exists public.purchase_payment_old_entry_internal(uuid, uuid, text);

commit;
