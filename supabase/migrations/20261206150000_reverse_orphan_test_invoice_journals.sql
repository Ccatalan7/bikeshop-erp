-- Reversa los dos asientos de venta que quedaron sin factura cuando se
-- borraron dos facturas de prueba: FV-00186 (2025-12-24, CLP 29.990) y
-- FV-00491 (2026-03-29, CLP 1.000).
--
-- 20260715200000 los dejó escritos «para revisión manual» y nadie los revisó.
-- Cada uno sumaba ingreso (4100) y cuentas por cobrar (1130) de una venta que
-- nunca existió: CLP 30.990 entre los dos, sin IVA.
--
-- Se corrigen con su reverso, no borrándolos: el libro conserva la historia
-- (CLAUDE.md, «Claude es el único agente»). Cada reverso lleva la fecha del
-- original, como las nóminas desde 20260919180000, para que diciembre y marzo
-- muestren lo que de verdad pasó.
--
-- Idempotente: un asiento que ya tiene su reverso no se vuelve a reversar.
-- Si las condiciones no calzan con lo leído el 2026-12-06, no escribe nada.
begin;

do $$
declare
  v_orphan record;
  v_reversal_id uuid;
  v_pending integer;
  v_done integer := 0;
begin
  select count(*)
    into v_pending
  from public.journal_entries entry
  where entry.id in (
      '683967e3-a123-4915-b78c-1b257356bb44'::uuid,
      'b11bcea5-0598-4aa1-8d51-0c70ada893bd'::uuid
    )
    and not exists (
      select 1 from public.journal_entries reversal
      where reversal.tenant_id = entry.tenant_id
        and reversal.reversal_of_id = entry.id
    );

  if v_pending = 0 then
    raise notice 'Los dos asientos ya tienen su reverso; no se escribe nada.';
    return;
  end if;

  for v_orphan in
    select entry.*
    from public.journal_entries entry
    where entry.id in (
        '683967e3-a123-4915-b78c-1b257356bb44'::uuid,
        'b11bcea5-0598-4aa1-8d51-0c70ada893bd'::uuid
      )
      and entry.source_module = 'sales_invoices'
      and entry.source_document_type is null
      and entry.source_document_id is null
      and entry.source_reference in ('FV-00186', 'FV-00491')
      and lower(coalesce(entry.status, '')) = 'posted'
      and not exists (
        select 1 from public.sales_invoices invoice
        where invoice.tenant_id = entry.tenant_id
          and regexp_replace(invoice.invoice_number, '^FV-0*', '', 'i')
            = regexp_replace(entry.source_reference, '^FV-0*', '', 'i')
      )
      and not exists (
        select 1 from public.journal_entries reversal
        where reversal.tenant_id = entry.tenant_id
          and reversal.reversal_of_id = entry.id
      )
    order by entry.entry_date
  loop
    v_reversal_id := gen_random_uuid();

    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type, entry_type,
      source_module, source_reference, status, total_debit, total_credit,
      reversal_of_id, notes
    ) values (
      v_reversal_id,
      v_orphan.tenant_id,
      public.get_next_document_number(v_orphan.tenant_id, 'journal_entry'),
      v_orphan.entry_date,
      'Reversa de ' || v_orphan.entry_number || ' · la factura de prueba '
        || v_orphan.source_reference || ' se borró y su asiento quedó vivo',
      'reversal',
      'adjustment',
      'sales_invoices',
      v_orphan.source_reference,
      'posted',
      v_orphan.total_credit,
      v_orphan.total_debit,
      v_orphan.id,
      'Corrección 2026-12-06 (20261206150000): venta de prueba que nunca existió.'
    );

    insert into public.journal_lines (
      tenant_id, entry_id, account_id, account_code, account_name, description,
      debit_amount, credit_amount, counterparty_party_id, counterparty_context
    )
    select
      line.tenant_id, v_reversal_id, line.account_id, line.account_code,
      line.account_name, 'Reversa de ' || v_orphan.entry_number,
      line.credit_amount, line.debit_amount, line.counterparty_party_id,
      line.counterparty_context
    from public.journal_lines line
    where line.entry_id = v_orphan.id
      and line.tenant_id = v_orphan.tenant_id;

    v_done := v_done + 1;
  end loop;

  if v_done <> v_pending or v_done <> 2 then
    raise exception
      'Se esperaban 2 asientos huérfanos de prueba sin reverso; calzaron % de %.',
      v_done, v_pending;
  end if;
end;
$$;

commit;
