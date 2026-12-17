-- El medio de pago de una venta rápida se puede corregir (2026-12-18).
--
-- Una venta de mostrador anotada con el medio equivocado no la podía corregir
-- nadie: la ficha del pago decía «corrige el cobro en su flujo de origen», y
-- ese flujo no existe. La venta rápida y el punto de venta no guardan el cobro
-- en otra parte, así que su pago se corrige como el de cualquier venta, con
-- motivo, permiso de contabilidad y rastro.
--
-- Siguen cerrados los cobros que sí tienen otro dueño: los de la tienda en
-- línea y los que confirma un recaudador.

CREATE OR REPLACE FUNCTION public.correct_sales_payment(p_payment_id uuid, p_expected_updated_at timestamp with time zone, p_operation_key text, p_payment_method_id uuid, p_amount numeric, p_date timestamp with time zone, p_reference text, p_notes text, p_reason text)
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
  v_receipt public.sales_payment_edit_events%rowtype;
  v_before public.sales_payments%rowtype;
  v_saved public.sales_payments%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_source text;
  v_source_managed boolean;
  v_financial_changed boolean;
  v_reference_changed boolean;
  v_notes_changed boolean;
  v_prior_journal_count integer;
  v_prior_journal_id uuid;
  v_prior_journal_balanced boolean;
  v_current_journal_count integer;
  v_current_journal_id uuid;
  v_current_journal_balanced boolean;
  v_line_debit numeric;
  v_line_credit numeric;
  v_method_debit_count integer;
  v_receivable_credit_count integer;
  v_trace_operation_id uuid;
  v_stock_movement_count integer;
  v_expected_net numeric;
  v_expected_iva numeric;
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

  perform public.assert_sales_payment_access(v_tenant);

  if v_key is null or length(v_key) > 128 then
    raise exception 'A valid payment correction operation key is required';
  end if;
  if p_payment_id is null or p_expected_updated_at is null then
    raise exception 'Payment id and expected updated_at are required';
  end if;
  if p_payment_method_id is null then
    raise exception 'Payment method is required';
  end if;
  if p_amount is null or v_amount <= 0 then
    raise exception 'Payment amount must be greater than zero';
  end if;
  if p_date is null then
    raise exception 'Payment date is required';
  end if;
  if v_reason is null or length(v_reason) < 3 or length(v_reason) > 1000 then
    raise exception 'A correction reason between 3 and 1000 characters is required';
  end if;
  if length(coalesce(v_reference, '')) > 512 then
    raise exception 'Payment reference allows at most 512 characters';
  end if;
  if length(coalesce(v_notes, '')) > 4000 then
    raise exception 'Payment notes allow at most 4000 characters';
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
    v_tenant::text || ':sales-payment-correction:' || v_key,
    0
  ));

  select * into v_receipt
    from public.sales_payment_edit_events event
   where event.tenant_id = v_tenant
     and event.operation_key = v_key;
  if found then
    if v_receipt.request_hash is distinct from v_payload_hash then
      raise exception 'Payment correction key was already used with different content'
        using errcode = 'integrity_constraint_violation';
    end if;
    return v_receipt.response_snapshot || jsonb_build_object('replayed', true);
  end if;

  select * into v_before
    from public.sales_payments payment
   where payment.id = p_payment_id
     and payment.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Payment not found for the active tenant'
      using errcode = 'insufficient_privilege';
  end if;

  if v_before.updated_at is distinct from p_expected_updated_at then
    raise exception 'Payment was modified after this form was loaded'
      using errcode = 'serialization_failure';
  end if;
  if v_before.deleted_at is not null then
    raise exception 'Deleted payments cannot be corrected'
      using errcode = 'check_violation';
  end if;

  select * into v_invoice
    from public.sales_invoices invoice
   where invoice.id = v_before.invoice_id
     and invoice.tenant_id = v_tenant
   for update;
  if not found then
    raise exception 'Payment invoice is missing or belongs to another tenant'
      using errcode = 'foreign_key_violation';
  end if;
  if lower(coalesce(v_invoice.status, '')) in (
    'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada'
  ) then
    raise exception 'Payments on cancelled invoices cannot be corrected'
      using errcode = 'check_violation';
  end if;
  if v_before.tax_treatment not in ('no_tax', 'tax_included') then
    raise exception 'Payment tax classification requires accounting review before correction'
      using errcode = 'check_violation';
  end if;

  v_source := coalesce(nullif(btrim(v_invoice.source), ''), 'manual_sale');
  v_source_managed := v_source = 'ecommerce'
    or exists (
      select 1
        from public.online_orders orders
       where orders.tenant_id = v_tenant
         and (
           orders.manual_payment_id = v_before.id
           or orders.sales_invoice_id = v_before.invoice_id
         )
    )
    or lower(coalesce(v_before.idempotency_key, ''))
         ~ '^(mercadopago|online_order|provider)[_:]';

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
    raise exception 'Payment correction contains no changes'
      using errcode = 'check_violation';
  end if;

  if v_source_managed
     and (v_financial_changed or v_reference_changed) then
    raise exception 'Source-managed payments allow notes-only corrections; use the source correction workflow for financial or reference changes'
      using errcode = 'check_violation';
  end if;

  if v_financial_changed
     and v_role not in ('admin', 'manager', 'accountant')
     and coalesce(v_permissions->'access_accounting', 'false'::jsonb)
           is distinct from 'true'::jsonb then
    raise exception 'Financial payment corrections require accounting authorization'
      using errcode = 'insufficient_privilege';
  end if;

  if not exists (
    select 1
      from public.payment_methods method
     where method.id = p_payment_method_id
       and method.tenant_id = v_tenant
       and (
         p_payment_method_id = v_before.payment_method_id
         or method.is_active is true
       )
  ) then
    raise exception 'Payment method is unavailable for the current tenant'
      using errcode = 'insufficient_privilege';
  end if;

  select count(*)::integer,
         (array_agg(entry.id order by entry.created_at, entry.id))[1],
         coalesce(bool_and(
           public.clp_round(entry.total_debit)
             = public.clp_round(v_before.amount)
           and public.clp_round(entry.total_credit)
             = public.clp_round(v_before.amount)
           and lower(entry.status) = 'posted'
         ), false)
    into v_prior_journal_count, v_prior_journal_id,
         v_prior_journal_balanced
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'sales_payments'
     and entry.source_reference = v_before.id::text;

  if v_prior_journal_count <> 1 or not v_prior_journal_balanced then
    raise exception 'Payment current journal requires accounting review before correction'
      using errcode = 'check_violation';
  end if;

  perform set_config('app.sales_payment_correction_command', 'true', true);
  perform set_config('app.inventory_idempotency_key', v_key, true);
  perform set_config(
    'app.journal_supersession_reason',
    'sales_payment_audited_correction',
    true
  );

  update public.sales_payments payment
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
     or v_saved.deleted_by is distinct from v_before.deleted_by
     or v_saved.invoice_reference is distinct from coalesce(
       v_before.invoice_reference,
       v_invoice.invoice_number
     )
     or v_saved.tax_treatment is distinct from v_before.tax_treatment then
    raise exception 'Payment identity changed during correction'
      using errcode = 'check_violation';
  end if;

  if v_before.tax_treatment = 'tax_included' then
    v_expected_net := public.clp_round(v_saved.amount / 1.19);
    v_expected_iva := public.clp_round(v_saved.amount) - v_expected_net;
  else
    v_expected_net := public.clp_round(v_saved.amount);
    v_expected_iva := 0;
  end if;
  if public.clp_round(v_saved.net_amount) is distinct from v_expected_net
     or public.clp_round(v_saved.iva_amount) is distinct from v_expected_iva then
    raise exception 'Payment tax mirrors do not reconcile after correction'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer,
         (array_agg(entry.id order by entry.created_at, entry.id))[1],
         coalesce(bool_and(
           public.clp_round(entry.total_debit)
             = public.clp_round(v_saved.amount)
           and public.clp_round(entry.total_credit)
             = public.clp_round(v_saved.amount)
           and lower(entry.status) = 'posted'
         ), false)
    into v_current_journal_count, v_current_journal_id,
         v_current_journal_balanced
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'sales_payments'
     and entry.source_reference = v_saved.id::text;

  if v_current_journal_count <> 1 or not v_current_journal_balanced then
    raise exception 'Payment correction did not leave exactly one balanced current journal'
      using errcode = 'check_violation';
  end if;

  select public.clp_round(coalesce(sum(line.debit_amount), 0)),
         public.clp_round(coalesce(sum(line.credit_amount), 0)),
         count(*) filter (
           where line.account_id = method.account_id
             and public.clp_round(line.debit_amount)
                   = public.clp_round(v_saved.amount)
             and public.clp_round(line.credit_amount) = 0
         )::integer,
         count(*) filter (
           -- Un abono (la factura del trabajo sin confirmar) va a anticipos.
           where line.account_code in ('1130', '2140')
             and public.clp_round(line.credit_amount)
                   = public.clp_round(v_saved.amount)
             and public.clp_round(line.debit_amount) = 0
         )::integer
    into v_line_debit, v_line_credit, v_method_debit_count,
         v_receivable_credit_count
    from public.journal_lines line
    cross join public.payment_methods method
   where line.entry_id = v_current_journal_id
     and line.tenant_id = v_tenant
     and method.id = v_saved.payment_method_id
     and method.tenant_id = v_tenant;

  if v_line_debit is distinct from public.clp_round(v_saved.amount)
     or v_line_credit is distinct from public.clp_round(v_saved.amount)
     or v_method_debit_count <> 1
     or v_receivable_credit_count <> 1 then
    raise exception 'Payment journal lines do not reconcile to cash and accounts receivable'
      using errcode = 'check_violation';
  end if;

  select operation.id into v_trace_operation_id
    from public.inventory_accounting_operations operation
   where operation.tenant_id = v_tenant
     and operation.operation_key = format(
       'sales_payment:%s:update:%s',
       v_saved.id,
       v_key
     )
     and operation.document_type = 'sales_payment'
     and operation.document_id = v_saved.id
     and operation.action = 'update'
     and operation.outcome = 'completed';
  if not found then
    raise exception 'Completed payment correction trace was not recorded'
      using errcode = 'check_violation';
  end if;

  select count(*)::integer into v_stock_movement_count
    from public.stock_movements movement
   where movement.tenant_id = v_tenant
     and movement.operation_id = v_trace_operation_id;
  if v_stock_movement_count <> 0 then
    raise exception 'Payment correction created an inventory movement'
      using errcode = 'check_violation';
  end if;

  if v_financial_changed then
    if v_current_journal_id = v_prior_journal_id then
      raise exception 'Financial payment correction did not supersede its journal'
        using errcode = 'check_violation';
    end if;
    if not exists (
      select 1
        from public.journal_supersession_evidence evidence
       where evidence.tenant_id = v_tenant
         and evidence.journal_entry_id = v_prior_journal_id
         and evidence.operation_id = v_trace_operation_id
         and evidence.source_module = 'sales_payments'
         and evidence.source_reference = v_saved.id::text
         and evidence.captured_reason = 'sales_payment_audited_correction'
    ) then
      raise exception 'Superseded payment journal evidence was not preserved'
        using errcode = 'check_violation';
    end if;
  elsif v_current_journal_id is distinct from v_prior_journal_id then
    raise exception 'Metadata-only payment correction replaced its journal'
      using errcode = 'check_violation';
  end if;

  v_event_snapshot := jsonb_build_object(
    'id', v_event_id,
    'tenant_id', v_tenant,
    'payment_id', v_saved.id,
    'invoice_id', v_saved.invoice_id,
    'operation_key', v_key,
    'reason', v_reason,
    'source', v_source,
    'source_managed', v_source_managed,
    'financial_fields_changed', v_financial_changed,
    'trace_operation_id', v_trace_operation_id,
    'prior_journal_entry_id', v_prior_journal_id,
    'current_journal_entry_id', v_current_journal_id,
    'created_by', v_actor,
    'created_at', v_event_created_at
  );
  v_result := jsonb_build_object(
    'payment', to_jsonb(v_saved),
    'event', v_event_snapshot,
    'replayed', false
  );

  insert into public.sales_payment_edit_events (
    id, tenant_id, payment_id, invoice_id, operation_key,
    request_hash, request_snapshot, reason, source, source_managed,
    financial_fields_changed, before_snapshot, after_snapshot,
    trace_operation_id, prior_journal_entry_id, current_journal_entry_id,
    response_snapshot, created_by, created_at
  ) values (
    v_event_id, v_tenant, v_saved.id, v_saved.invoice_id, v_key,
    v_payload_hash, v_payload, v_reason, v_source, v_source_managed,
    v_financial_changed, to_jsonb(v_before), to_jsonb(v_saved),
    v_trace_operation_id, v_prior_journal_id, v_current_journal_id,
    v_result, v_actor, v_event_created_at
  );

  perform set_config('app.sales_payment_correction_command', '', true);
  perform set_config('app.inventory_idempotency_key', '', true);
  perform set_config('app.journal_supersession_reason', '', true);
  return v_result;
exception
  when others then
    perform set_config('app.sales_payment_correction_command', '', true);
    perform set_config('app.inventory_idempotency_key', '', true);
    perform set_config('app.journal_supersession_reason', '', true);
    raise;
end;
$function$
;

notify pgrst, 'reload schema';
