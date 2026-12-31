-- What tool/bank_engine/exam.dart needs, in one read: the movements with what
-- a person decided, the operations with when each was registered, the card
-- accounts and the rules. These are the real books: the output goes to a
-- private folder, never into the repository.
with c as (
  select tenant_id, erp_account_id from public.bank_statement_imports
   group by 1, 2 order by count(*) desc limit 1
), ops as (
  select 'sales_payment' as kind, p.id, p.created_at, p.deleted_at
    from c join public.sales_payments p on p.tenant_id = c.tenant_id
    join public.payment_methods m on m.tenant_id = p.tenant_id and m.id = p.payment_method_id
    left join public.payment_terminal_profiles t on t.tenant_id = m.tenant_id and t.id = m.terminal_profile_id
   where m.account_id = c.erp_account_id
      or (t.settlement_account_id = c.erp_account_id and m.account_id = t.clearing_account_id)
  union all
  select 'purchase_payment', p.id, p.created_at, p.deleted_at
    from c join public.purchase_payments p on p.tenant_id = c.tenant_id
    join public.payment_methods m on m.tenant_id = p.tenant_id and m.id = p.payment_method_id
   where m.account_id = c.erp_account_id
  union all
  select 'expense_payment', p.id, p.created_at, null
    from c join public.expense_payments p on p.tenant_id = c.tenant_id
    left join public.payment_methods m on m.tenant_id = p.tenant_id and m.id = p.payment_method_id
   where coalesce(p.payment_account_id, m.account_id) = c.erp_account_id
  union all
  select 'expense', e.id, e.created_at, null
    from c join public.expenses e on e.tenant_id = c.tenant_id
    left join public.payment_methods m on m.tenant_id = e.tenant_id and m.id = e.payment_method_id
   where e.posting_status = 'posted' and e.payment_status = 'paid' and e.total_amount > 0
     and coalesce(e.payment_account_id, m.account_id) = c.erp_account_id
     and not exists (select from public.expense_payments p
                      where p.tenant_id = e.tenant_id and p.expense_id = e.id and p.amount > 0)
  union all
  select 'journal_entry', j.id, j.created_at, null
    from c join public.journal_entries j on j.tenant_id = c.tenant_id
   where j.status = 'posted'
     and coalesce(j.source_module, '') not in ('sales', 'purchases', 'expenses', 'payroll')
     and exists (select from public.journal_lines l
                  where l.tenant_id = j.tenant_id and l.entry_id = j.id
                    and l.account_id = c.erp_account_id and l.debit_amount <> l.credit_amount)
), first_day as (
  select min(r.booking_date) - 50 as day
    from c join public.bank_statement_imports i
      on i.tenant_id = c.tenant_id and i.erp_account_id = c.erp_account_id
    join public.bank_statement_rows r on r.tenant_id = i.tenant_id and r.import_id = i.id
)
select jsonb_build_object(
  'read_at', now(),
  'rows', (select jsonb_agg(jsonb_build_object(
      'id', r.id, 'import_id', r.import_id, 'sha', i.file_sha256, 'ordinal', r.ordinal,
      'booking_date', r.booking_date, 'direction', r.direction, 'amount', r.amount,
      'description', r.description, 'normalized_description', r.normalized_description,
      'counterparty_observed', r.counterparty_observed, 'document_number', r.document_number,
      'balance', r.balance, 'warning_codes', to_jsonb(r.warning_codes), 'source_page', r.source_page,
      'source_line_start', r.source_line_start, 'source_line_end', r.source_line_end,
      'mail_at', m.received_at, 'import_at', i.created_at, 'action', d.action_kind,
      'disposition', d.disposition, 'decided_at', d.decided_at, 'snapshot', d.action_snapshot,
      'note', coalesce(d.note, d.action_snapshot->>'reason'),
      'allocations', (select jsonb_agg(jsonb_build_object('kind', a.target_kind, 'id', a.target_id,
            'match', a.match_kind) order by a.created_at, a.id)
         from public.bank_reconciliation_allocations a where a.tenant_id = r.tenant_id and a.row_id = r.id)
    ) order by r.booking_date, i.created_at, r.ordinal)
    from public.bank_statement_imports i
    join public.bank_statement_rows r on r.tenant_id = i.tenant_id and r.import_id = i.id
    left join public.mail_messages m
      on m.tenant_id = i.tenant_id and m.id::text = i.source_metadata->>'mail_message_id'
    -- What the engine closed by itself is not an answer to compare with.
    left join public.bank_reconciliation_row_decisions d
      on d.tenant_id = r.tenant_id and d.row_id = r.id and not d.automatic
   where i.tenant_id = c.tenant_id and i.erp_account_id = c.erp_account_id),
  'operations', (select jsonb_agg(
      coalesce(public.bank_reconciliation_target_snapshot(c.tenant_id, c.erp_account_id, ops.kind, ops.id), '{}'::jsonb)
      || public.bank_reconciliation_candidate_identity(c.tenant_id, ops.kind, ops.id)
      || jsonb_build_object('target_kind', ops.kind, 'target_id', ops.id, 'created_at', ops.created_at,
           'deleted_at', ops.deleted_at, 'source_module', j.source_module, 'source_reference', j.source_reference,
           'generated', exists (select from public.bank_reconciliation_row_decisions d
              where d.tenant_id = c.tenant_id and (d.generated_target_id = ops.id
                or d.action_snapshot->>'expense_payment_id' = ops.id::text
                or d.action_snapshot->>'terminal_settlement_journal_id' = ops.id::text
                or d.action_snapshot->>'journal_entry_id' = ops.id::text
                or d.action_snapshot->'remainder'->>'journal_entry_id' = ops.id::text
                or exists (select from jsonb_array_elements(coalesce(d.action_snapshot->'parts', '[]'::jsonb)) part
                            where part->>'expense_payment_id' = ops.id::text))))
      order by ops.created_at)
    from ops left join public.journal_entries j
      on ops.kind = 'journal_entry' and j.tenant_id = c.tenant_id and j.id = ops.id
   where ops.created_at >= (select day from first_day) - 120),
  'terminals', (select jsonb_agg(to_jsonb(t)) from public.payment_terminal_profiles t
                 where t.tenant_id = c.tenant_id),
  'terms', (select jsonb_agg(to_jsonb(t) || jsonb_build_object('method_code', m.code, 'method_active', m.is_active))
              from public.payment_terminal_terms t
              join public.payment_methods m on m.tenant_id = t.tenant_id and m.id = t.payment_method_id
             where t.tenant_id = c.tenant_id),
  'rules', (select jsonb_agg(to_jsonb(r)) from public.bank_reconciliation_rules r where r.tenant_id = c.tenant_id),
  'clearing_since', (select jsonb_object_agg(x.account_id, x.since) from (
      select l.account_id, min(j.entry_date)::date as since
        from public.journal_lines l
        join public.journal_entries j on j.tenant_id = l.tenant_id and j.id = l.entry_id
       where l.tenant_id = c.tenant_id and j.status = 'posted' and l.debit_amount > 0
         and l.account_id in (select t.clearing_account_id from public.payment_terminal_profiles t
                               where t.tenant_id = c.tenant_id)
       group by 1) x),
  'clearing', (select coalesce(jsonb_agg(jsonb_build_object('on', j.entry_date::date, 'account_id', l.account_id,
        'created_at', j.created_at, 'source', j.source_module, 'debit', l.debit_amount, 'credit', l.credit_amount)
        order by j.entry_date), '[]')
      from public.journal_lines l
      join public.journal_entries j on j.tenant_id = l.tenant_id and j.id = l.entry_id and j.status = 'posted'
     where l.tenant_id = c.tenant_id
       and l.account_id in (select t.clearing_account_id from public.payment_terminal_profiles t
                             where t.tenant_id = c.tenant_id)),
  'mails', (select coalesce(jsonb_agg(m.received_at order by m.received_at), '[]')
              from public.mail_messages m where m.tenant_id = c.tenant_id and m.kind = 'statement'),
  -- What the payers' banks said, as bank_facts_internal gives it to the engine.
  'notices', (select coalesce(jsonb_agg(jsonb_build_object('id', said.id, 'amount', said.amount, 'payer', said.payer, 'received_at', said.at,
        'bank_day', public.transfer_bank_day_internal(said.at at time zone coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago')))
        || case when paid.id is null then '{}' else jsonb_build_object('payment_id', paid.id) end order by said.at, said.id), '[]')
      from (
        select m.tenant_id, m.id, m.received_at as at, (m.facts->>'amount')::numeric as amount,
               coalesce(nullif(btrim(m.facts->>'payer'), ''), n.heard->>'payer') as payer, n.state, n.reason, n.payment_id
          from public.mail_messages m left join public.bank_notice_payments n on n.tenant_id = m.tenant_id and n.message_id = m.id
         where m.kind = 'transfer' and m.direction = 'in' and m.facts->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
        union all
        select n.tenant_id, n.id, n.received_at, (n.heard->>'amount')::numeric, n.heard->>'payer', n.state, n.reason, n.payment_id
          from public.bank_notice_payments n
         where n.message_id is null and n.heard->>'stop' is null and (n.heard->>'account' = 'ours' or n.state = 'noted')
      ) said
      join public.tenants t on t.id = said.tenant_id
      left join public.sales_payments paid on paid.tenant_id = said.tenant_id and paid.id = said.payment_id and paid.deleted_at is null and said.state = 'noted'
     where said.tenant_id = c.tenant_id and said.payer is not null and said.reason is distinct from 'not_a_sale')
) as facts
from c;
