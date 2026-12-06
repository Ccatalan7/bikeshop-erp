-- Reversa tres asientos de gastos borrados que se volvieron a crear.
--
-- GTO-00087 (Starken, 2026-05-09, CLP 21.320 con IVA), GTO-00134 y GTO-00135
-- (2026-07-05, CLP 20.000 y 94.500) se borraron y se crearon de nuevo como
-- GTO-00097, GTO-00152 y GTO-00153. Cada gasto nuevo tiene su asiento
-- (AC-01397, AC-02967, AC-02968), pero el asiento del borrado quedó vivo
-- (AC-01293, AC-02079, AC-02080). Son idénticos línea por línea al del gasto
-- que quedó: el libro contaba esos gastos dos veces, incluido el IVA crédito
-- de GTO-00087 (CLP 3.404 en mayo de 2026).
--
-- Lo encontró `scripts/db/accounting_integrity.sql` el 2026-12-06. Se corrige
-- con su reverso y la misma fecha del original, no borrándolo. Idempotente;
-- si un par ya no es idéntico, no escribe nada.
begin;

do $$
declare
  v_pair record;
  v_reversal_id uuid;
begin
  for v_pair in
    select *
    from (values
      ('c48b70e1-38a1-48ed-bdf2-caac11d21ad5'::uuid, '897d1434-a999-4ee0-bd5e-915649a11a9e'::uuid,
       'GTO-00087'::text, 'GTO-00097'::text),
      ('718926db-081c-4ac0-a77f-0024c500c9a1'::uuid, 'c3d1f5d5-e5de-4dc8-a11d-b25116302726'::uuid,
       'GTO-00134'::text, 'GTO-00152'::text),
      ('ef57a49b-6ae5-4bfc-8423-ebc5e8be8250'::uuid, 'b59c77f9-5bcf-4b3f-843e-ee1608d844c1'::uuid,
       'GTO-00135'::text, 'GTO-00153'::text)
    ) as pair(orphan_id, kept_id, deleted_number, kept_number)
  loop
    if exists (
      select 1 from public.journal_entries reversal
      where reversal.reversal_of_id = v_pair.orphan_id
    ) then
      continue;
    end if;

    -- El borrado no existe, el que quedó sí y su asiento es idéntico al otro.
    if not exists (
      select 1
      from public.journal_entries orphan
      join public.journal_entries kept
        on kept.id = v_pair.kept_id
       and kept.tenant_id = orphan.tenant_id
       and lower(kept.status) = 'posted'
       and kept.entry_date = orphan.entry_date
      join public.expenses kept_expense
        on kept_expense.tenant_id = orphan.tenant_id
       and kept_expense.expense_number = v_pair.kept_number
       and (kept.source_document_id = kept_expense.id
            or kept.source_reference in (kept_expense.expense_number, kept_expense.id::text))
      where orphan.id = v_pair.orphan_id
        and orphan.source_module = 'expenses'
        and orphan.source_document_id is null
        and orphan.source_reference = v_pair.deleted_number
        and lower(orphan.status) = 'posted'
        and not exists (
          select 1 from public.expenses gone
          where gone.tenant_id = orphan.tenant_id
            and gone.expense_number = v_pair.deleted_number
        )
        and (
          select string_agg(l.account_code || ':' || l.debit_amount || '/' || l.credit_amount,
                            ' ' order by l.account_code, l.debit_amount, l.credit_amount)
          from public.journal_lines l
          where l.entry_id = orphan.id and l.tenant_id = orphan.tenant_id
        ) = (
          select string_agg(l.account_code || ':' || l.debit_amount || '/' || l.credit_amount,
                            ' ' order by l.account_code, l.debit_amount, l.credit_amount)
          from public.journal_lines l
          where l.entry_id = kept.id and l.tenant_id = kept.tenant_id
        )
    ) then
      raise exception 'El par % / % ya no calza con lo leído el 2026-12-06.',
        v_pair.deleted_number, v_pair.kept_number;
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
      'Reversa de ' || orphan.entry_number || ' · el gasto '
        || v_pair.deleted_number || ' se borró y se creó de nuevo como '
        || v_pair.kept_number,
      'reversal', 'adjustment', 'expenses', orphan.source_reference, 'posted',
      orphan.id,
      'Corrección 2026-12-06 (20261206160000): gasto contado dos veces.'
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
      on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
    where line.entry_id = v_pair.orphan_id;
  end loop;
end;
$$;

commit;
