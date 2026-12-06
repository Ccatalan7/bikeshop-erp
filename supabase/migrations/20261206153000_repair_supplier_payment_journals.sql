-- Arregla tres pagos a proveedores cuyo asiento no calza con el pago guardado.
-- Explican, peso a peso, por qué los asientos de pago a proveedores sumaban
-- CLP 176.960 más que los pagos vivos (leído el 2026-12-06):
--
-- * Compra 138518 (CLP 144.725) y compra AE010625 (CLP 47.135): un pago y dos
--   asientos de pago. El guardado de antes escribía el asiento y después el
--   pago, en pedidos separados. Un primer intento dejó su asiento (AS-00147,
--   AC-01320) sin pago, unos 22 segundos antes del intento que sí guardó el
--   pago con su propio asiento (AS-00148, AC-01321, 0,1 s después del pago).
--   El libro mostraba esas compras pagadas dos veces: el proveedor con saldo a
--   favor y el banco o la caja con plata de menos. Se reversa el asiento sin
--   pago, con su misma fecha.
-- * Compra FC-00015 (CLP 14.900): el pago con tarjeta del 2025-12-30 existe,
--   pero nunca tuvo asiento. El proveedor seguía apareciendo con la deuda. Se
--   anota el asiento con la forma que usa hoy el ERP: proveedores (2101) al
--   debe y la cuenta del medio de pago al haber, con la fecha del pago.
--
-- Lo contable se corrige con reverso, no borrando (CLAUDE.md, «Claude es el
-- único agente»). Idempotente, y no escribe nada si lo leído cambió.
begin;

do $$
declare
  v_pair record;
  v_reversal_id uuid;
  v_payment record;
  v_entry_id uuid;
  v_ap record;
  v_bank record;
  v_live_jes integer;
begin
  -- 1. Reversar el asiento sin pago de cada par.
  for v_pair in
    select *
    from (values
      ('10329be3-5de8-4e3f-b8e8-9a60f79af23a'::uuid, '06644329-143c-4a4e-9422-1e2e72a1f891'::uuid,
       'bebaa30b-445c-46e0-8fa4-23a47b02db2a'::uuid, '138518'::text, 144725::numeric),
      ('706777b9-ae20-4629-ae90-e179272402ed'::uuid, '9a82af48-e764-4c6a-b800-0769a531b575'::uuid,
       '65c143a5-c990-452c-b5d6-e0103d5bdb87'::uuid, 'AE010625'::text, 47135::numeric)
    ) as pair(orphan_id, kept_id, payment_id, invoice_number, amount)
  loop
    if exists (
      select 1 from public.journal_entries reversal
      where reversal.reversal_of_id = v_pair.orphan_id
    ) then
      continue;
    end if;

    -- El asiento a reversar y el que se queda son de la misma compra y monto,
    -- y la compra tiene un solo pago vivo por ese monto.
    if not exists (
      select 1
      from public.journal_entries orphan
      join public.journal_entries kept
        on kept.id = v_pair.kept_id
       and kept.tenant_id = orphan.tenant_id
       and kept.source_module = 'purchase_payments'
       and kept.source_reference = v_pair.invoice_number
       and public.clp_round(kept.total_debit) = v_pair.amount
       and lower(kept.status) = 'posted'
      join public.purchase_invoices invoice
        on invoice.tenant_id = orphan.tenant_id
       and invoice.invoice_number = v_pair.invoice_number
       and public.clp_round(invoice.paid_amount) = v_pair.amount
      join public.purchase_payments payment
        on payment.id = v_pair.payment_id
       and payment.tenant_id = orphan.tenant_id
       and payment.invoice_id = invoice.id
       and payment.deleted_at is null
       and public.clp_round(payment.amount) = v_pair.amount
      where orphan.id = v_pair.orphan_id
        and orphan.source_module = 'purchase_payments'
        and orphan.source_document_id is null
        and orphan.source_reference = v_pair.invoice_number
        and public.clp_round(orphan.total_debit) = v_pair.amount
        and lower(orphan.status) = 'posted'
        and (
          select count(*) from public.purchase_payments live
          where live.tenant_id = orphan.tenant_id
            and live.invoice_id = invoice.id
            and live.deleted_at is null
        ) = 1
    ) then
      raise exception 'El par de la compra % ya no calza con lo leído el 2026-12-06.',
        v_pair.invoice_number;
    end if;

    v_reversal_id := gen_random_uuid();
    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type,
      entry_type, source_module, source_reference, status, reversal_of_id,
      notes
    )
    select
      v_reversal_id, orphan.tenant_id,
      public.get_next_document_number(orphan.tenant_id, 'journal_entry'),
      orphan.entry_date,
      'Reversa de ' || orphan.entry_number || ' · pago de la compra '
        || v_pair.invoice_number || ' anotado dos veces',
      'payment_reversal', 'adjustment', 'purchase_payments',
      orphan.source_reference, 'posted', orphan.id,
      'Corrección 2026-12-06 (20261206153000): asiento de un intento de pago '
        || 'que no guardó el pago; el pago real tiene su propio asiento.'
    from public.journal_entries orphan
    where orphan.id = v_pair.orphan_id;

    insert into public.journal_lines (
      tenant_id, entry_id, account_id, account_code, account_name,
      description, debit_amount, credit_amount, counterparty_party_id,
      counterparty_context
    )
    select
      line.tenant_id, v_reversal_id, line.account_id, line.account_code,
      line.account_name, 'Reversa de ' || entry.entry_number,
      line.credit_amount, line.debit_amount, line.counterparty_party_id,
      line.counterparty_context
    from public.journal_lines line
    join public.journal_entries entry
      on entry.id = line.entry_id
     and entry.tenant_id = line.tenant_id
    where line.entry_id = v_pair.orphan_id;
  end loop;

  -- 2. El asiento que le faltaba al pago de FC-00015.
  select payment.*, invoice.invoice_number, method.name as method_name,
         method.account_id as method_account_id
    into v_payment
  from public.purchase_payments payment
  join public.purchase_invoices invoice
    on invoice.id = payment.invoice_id
   and invoice.tenant_id = payment.tenant_id
  join public.payment_methods method
    on method.id = payment.payment_method_id
   and method.tenant_id = payment.tenant_id
  where payment.id = 'c9eb167e-b19f-4f58-ac50-7ca596df8d8d'::uuid
    and payment.deleted_at is null
    and invoice.invoice_number = 'FC-00015'
    and public.clp_round(payment.amount) = 14900;

  if v_payment.id is null then
    raise exception 'El pago de FC-00015 ya no calza con lo leído el 2026-12-06.';
  end if;

  select count(*)
    into v_live_jes
  from public.journal_entries entry
  where entry.tenant_id = v_payment.tenant_id
    and entry.source_module = 'purchase_payments'
    and (
      entry.source_document_id = v_payment.id
      or entry.source_reference in (v_payment.id::text, 'FC-00015')
    );

  if v_live_jes = 0 then
    select account.id, account.code, account.name into v_ap
    from public.accounts account
    where account.tenant_id = v_payment.tenant_id and account.code = '2101';
    select account.id, account.code, account.name into v_bank
    from public.accounts account
    where account.tenant_id = v_payment.tenant_id
      and account.id = v_payment.method_account_id;
    if v_ap.id is null or v_bank.id is null then
      raise exception 'Faltan las cuentas 2101 o la del medio de pago de FC-00015.';
    end if;

    v_entry_id := gen_random_uuid();
    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type,
      source_module, source_document_type, source_document_id,
      source_reference, status, notes
    ) values (
      v_entry_id, v_payment.tenant_id,
      public.get_next_document_number(v_payment.tenant_id, 'journal_entry'),
      v_payment.date::date,
      'Pago factura compra FC-00015 - ' || v_payment.method_name,
      'payment', 'purchase_payments', 'purchase_payment', v_payment.id,
      v_payment.id::text, 'posted',
      'Corrección 2026-12-06 (20261206153000): el pago existía sin asiento.'
    );

    insert into public.journal_lines (
      tenant_id, entry_id, account_id, account_code, account_name,
      description, debit_amount, credit_amount
    ) values
      (v_payment.tenant_id, v_entry_id, v_ap.id, v_ap.code, v_ap.name,
       'Pago factura compra FC-00015', v_payment.amount, 0),
      (v_payment.tenant_id, v_entry_id, v_bank.id, v_bank.code, v_bank.name,
       'Pago factura compra FC-00015', 0, v_payment.amount);
  end if;
end;
$$;

commit;
