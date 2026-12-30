-- What tool/transfer_receipt/exam.dart needs: every transfer the bank already
-- showed, with what the books held at eight that evening and what it turned out
-- to be. These are the real books: the output goes to a private folder, never
-- into the repository. It builds temporary functions and writes nothing, so it
-- runs inside a transaction that is rolled back.
create function pg_temp.zona() returns text language sql immutable as $$ select 'America/Santiago'::text $$;

-- `wages_people_internal` (20261231126000) with only what was written by then.
create function pg_temp.owed_then(p_tenant uuid, p_at timestamptz)
returns table (voucher uuid, line uuid, employee uuid, name text, period_start date, period_end date, due numeric, to_pay numeric)
language plpgsql stable as $$
declare
  p record; w record; ids uuid[]; rest numeric[]; days date[]; room numeric; take numeric; i integer;
begin
  for p in select distinct l.employee_id from public.payroll_voucher_lines l join public.payroll_vouchers v on v.id = l.voucher_id
            where l.tenant_id = p_tenant and v.created_at <= p_at and v.status <> 'voided' and l.is_included and l.total_amount > 0
  loop
    select coalesce(array_agg(a.id order by a.day, a.id), '{}'), coalesce(array_agg(a.free order by a.day, a.id), '{}'), coalesce(array_agg(a.day order by a.day, a.id), '{}') into ids, rest, days
      from (select a.id, (a.paid_at at time zone pg_temp.zona())::date as day,
                   round(a.amount - coalesce((select sum(x.amount) from public.employee_advance_allocations x where x.advance_id = a.id and x.created_at <= p_at), 0)) as free
              from public.employee_advances a where a.tenant_id = p_tenant and a.employee_id = p.employee_id and a.created_at <= p_at and a.status <> 'voided') a where a.free > 0;
    for w in select v.id as voucher_id, v.period_start as p_start, v.period_end as p_end, l.id as line_id, l.employee_name,
                    greatest(round(l.total_amount)
                      - coalesce((select sum(e.amount) from public.expense_payments e where e.tenant_id = p_tenant and e.expense_id = l.expense_id and e.created_at <= p_at), 0)
                      - coalesce((select sum(x.amount) from public.employee_advance_allocations x where x.tenant_id = p_tenant and x.voucher_line_id = l.id and x.created_at <= p_at), 0), 0) as owed
               from public.payroll_vouchers v join public.payroll_voucher_lines l on l.voucher_id = v.id
              where v.tenant_id = p_tenant and v.created_at <= p_at and v.status <> 'voided' and l.employee_id = p.employee_id and l.is_included and l.total_amount > 0
              order by v.period_end, v.period_start, v.id, l.id
    loop
      room := round(w.owed);
      for i in 1 .. cardinality(ids) loop
        exit when room <= 0 or days[i] > w.p_end;
        take := least(rest[i], room);
        if take <= 0 then continue; end if;
        rest[i] := rest[i] - take; room := room - take;
      end loop;
      if room > 0 then
        voucher := w.voucher_id; line := w.line_id; employee := p.employee_id; name := w.employee_name; period_start := w.p_start; period_end := w.p_end; due := w.owed; to_pay := room;
        return next;
      end if;
    end loop;
  end loop;
end $$;

-- `learned_monthly_bills_internal` the same way.
create function pg_temp.bills_then(p_tenant uuid, p_at timestamptz)
returns table (payee text, name text, label text, amount numeric, due_day integer, last_on date, account_id uuid, supplier_id uuid)
language sql stable as $$
  with place as (select (p_at at time zone pg_temp.zona())::date as today), paid as (
    select lower(btrim(e.supplier_name)) as payee, btrim(e.supplier_name) as name, e.supplier_id, e.total_amount as amount,
           coalesce(settled.day, (e.issue_date at time zone pg_temp.zona())::date) as day, main.account_id, main.name as label
      from place join public.expenses e on e.tenant_id = p_tenant
      left join lateral (select min(x.payment_date)::date as day from public.expense_payments x where x.expense_id = e.id and x.reversal_of_id is null and x.created_at <= p_at) settled on true
      left join lateral (select l.account_id, a.name from public.expense_lines l join public.accounts a on a.id = l.account_id where l.expense_id = e.id order by l.total desc limit 1) main on true
     where e.posting_status <> 'void' and e.created_at <= p_at and nullif(btrim(e.supplier_name), '') is not null and e.total_amount > 0 and e.issue_date <= p_at
       and e.issue_date > (place.today - 215)::timestamp at time zone pg_temp.zona()
       and not exists (select 1 from public.payroll_voucher_lines l where l.expense_id = e.id)
  ), months as (
    select payee, date_trunc('month', day::timestamp)::date as month, count(*) as times, sum(amount) as amount, min(day) as day from paid group by 1, 2
  ), steady as (
    select months.payee, (array_agg(months.amount order by months.month desc))[1] as amount, percentile_cont(0.5) within group (order by extract(day from months.day)) as due_day, max(months.day) as last_on
      from months cross join place group by months.payee, place.today
    having count(*) filter (where months.month >= date_trunc('month', place.today::timestamp) - interval '5 months') >= 4 and max(months.times) = 1 and max(months.amount) <= min(months.amount) * 1.15
       and max(months.day) > place.today - 62 and (array_agg(months.amount order by months.month desc))[1] >= 20000
  )
  select steady.payee, last.name, last.label, steady.amount, round(steady.due_day)::integer, steady.last_on, last.account_id, last.supplier_id
    from steady join lateral (select * from paid where paid.payee = steady.payee order by paid.day desc limit 1) last on true
$$;

with c as (
  select tenant_id, erp_account_id from public.bank_statement_imports group by 1, 2 order by count(*) desc limit 1
), moved as (
  select r.id, r.tenant_id, c.erp_account_id, r.booking_date as day, round(r.amount)::bigint as amount,
         coalesce(nullif(btrim(r.counterparty_observed), ''), btrim(regexp_replace(r.description, '^.*?\m[Aa]\s*:\s*', ''))) as payee,
         (r.booking_date + time '20:00') at time zone pg_temp.zona() as at
    from c join public.bank_statement_imports i on i.tenant_id = c.tenant_id and i.erp_account_id = c.erp_account_id
    join public.bank_statement_rows r on r.import_id = i.id and r.tenant_id = i.tenant_id
    left join public.bank_reconciliation_row_decisions d on d.row_id = r.id and d.tenant_id = r.tenant_id
   where r.direction = 'debit' and r.normalized_description ~* '(traspaso|transferencia)' and r.booking_date >= '2026-08-01'
     and coalesce(d.action_snapshot->>'settled_elsewhere', 'false') <> 'true'
), people as (
  select 'employee' as kind, e.id, concat_ws(' ', e.first_name, e.last_name) as name, public.bank_reconciliation_employee_names(c.tenant_id, e.id, '{}') as names, false as sells
    from c join public.employees e on e.tenant_id = c.tenant_id
  union all
  select 'supplier', s.id, s.name, public.bank_reconciliation_name_list(array[s.name, s.legal_name, s.trade_name, s.owner_name] || coalesce(s.aliases, '{}')),
         exists (select 1 from public.purchase_invoices p where p.tenant_id = c.tenant_id and p.supplier_id = s.id)
    from c join public.suppliers s on s.tenant_id = c.tenant_id and s.is_active
  union all
  select 'payee', null, (array_agg(btrim(e.supplier_name) order by e.issue_date desc, e.id))[1], public.bank_reconciliation_name_list(array_agg(distinct e.supplier_name)), false
    from c join public.expenses e on e.tenant_id = c.tenant_id and e.posting_status = 'posted' and e.supplier_id is null and nullif(btrim(e.supplier_name), '') is not null
   where not exists (select 1 from public.payroll_voucher_lines l where l.expense_id = e.id)
   group by public.expense_supplier_name_key_internal(e.supplier_name)
), paid as (
  select m.id as row_id, 'expense_payment' as kind, p.id, p.payment_date as day_at, p.expense_id, null::uuid as invoice_id, 'expense' as what
    from moved m join public.expense_payments p on p.tenant_id = m.tenant_id and p.created_at <= m.at and abs(p.amount - m.amount) <= 1 and p.reversal_of_id is null
    left join public.payment_methods x on x.id = p.payment_method_id where coalesce(p.payment_account_id, x.account_id) = m.erp_account_id
  union all
  select m.id, 'expense', e.id, coalesce(e.paid_at, e.issue_date), e.id, null, 'expense'
    from moved m join public.expenses e on e.tenant_id = m.tenant_id and e.created_at <= m.at and e.posting_status = 'posted' and e.payment_status = 'paid' and abs(e.total_amount - m.amount) <= 1 and e.payment_account_id = m.erp_account_id
   where not exists (select 1 from public.expense_payments p where p.expense_id = e.id and p.amount > 0)
  union all
  select m.id, 'purchase_payment', p.id, p.date, null, p.invoice_id, 'purchase'
    from moved m join public.purchase_payments p on p.tenant_id = m.tenant_id and p.created_at <= m.at and p.deleted_at is null and abs(p.amount - m.amount) <= 1
    join public.payment_methods x on x.id = p.payment_method_id and x.account_id = m.erp_account_id
  union all
  select m.id, 'journal_entry', j.id, a.paid_at, null, null, 'advance'
    from moved m join public.employee_advances a on a.tenant_id = m.tenant_id and a.created_at <= m.at and a.status <> 'voided' and a.payment_account_id = m.erp_account_id and abs(a.amount - m.amount) <= 1
    join public.journal_entries j on j.tenant_id = m.tenant_id and j.source_module = 'employee_advances' and j.source_reference = a.id::text
)
select jsonb_build_object('read_at', now(), 'cases', (select jsonb_agg(jsonb_build_object(
  'id', m.id,
  'reading', jsonb_build_object('amount', m.amount, 'on', m.day, 'payee', m.payee, 'reference', m.id),
  'truth', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', a.target_kind, 'id', a.target_id,
                'line', (select l.id from public.expense_payments p join public.payroll_voucher_lines l on l.expense_id = p.expense_id where p.id = a.target_id limit 1),
                'supplier', coalesce((select i.supplier_id from public.purchase_payments p join public.purchase_invoices i on i.id = p.invoice_id where p.id = a.target_id),
                                     (select s.supplier_id from public.supplier_advances s where s.journal_entry_id = a.target_id)),
                'purchase', (select p.invoice_id from public.purchase_payments p where p.id = a.target_id),
                'payee', (select lower(btrim(e.supplier_name)) from public.expenses e where e.id = coalesce((select p.expense_id from public.expense_payments p where p.id = a.target_id), a.target_id)),
                'account', (select l.account_id from public.expense_lines l where l.expense_id = coalesce((select p.expense_id from public.expense_payments p where p.id = a.target_id), a.target_id) order by l.total desc limit 1),
                'employee', (select v.employee_id from public.journal_entries j join public.employee_advances v on v.id::text = j.source_reference and j.source_module = 'employee_advances' where j.id = a.target_id),
                'made_at', coalesce((select p.created_at from public.expense_payments p where p.id = a.target_id), (select p.created_at from public.purchase_payments p where p.id = a.target_id),
                                    (select e.created_at from public.expenses e where e.id = a.target_id), (select j.created_at from public.journal_entries j where j.id = a.target_id)))) order by a.created_at, a.id)
              from public.bank_reconciliation_allocations a where a.row_id = m.id),
  'sheet', jsonb_build_object(
    'today', m.day,
    'registered', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', p.kind, 'id', p.id, 'on', d.day, 'what', case when w.id is not null then 'wages' else p.what end,
          'from', w.period_start, 'to', w.period_end, 'party', jsonb_build_object('kind', who.j->'counterparty_kind', 'id', who.j->'counterparty_id'), 'names', who.j->'counterparty_names')))
        from paid p cross join lateral (select public.accounting_day_internal(m.tenant_id, p.day_at) as day) d
        cross join lateral (select public.bank_reconciliation_candidate_identity(m.tenant_id, p.kind, p.id) as j) who
        left join lateral (select v.id, v.period_start, v.period_end from public.payroll_voucher_lines l join public.payroll_vouchers v on v.id = l.voucher_id where l.expense_id = p.expense_id limit 1) w on true
       where p.row_id = m.id and d.day between m.day - 10 and m.day + 10), '[]'),
    'weeks', coalesce((select jsonb_agg(jsonb_build_object('voucher', o.voucher, 'version', 1, 'line', o.line, 'employee', o.employee, 'name', o.name, 'from', o.period_start, 'to', o.period_end, 'closes', k.day,
          'due', o.due, 'advanced', o.due - o.to_pay, 'to_pay', o.to_pay))
        from pg_temp.owed_then(m.tenant_id, m.at) o cross join lateral (select public.payroll_period_operational_close_date(m.tenant_id, o.period_start, o.period_end) as day) k
       where k.day <= m.day and o.period_end between m.day - 200 and m.day + 7), '[]'),
    'supplies', coalesce((select jsonb_agg(jsonb_build_object('key', s.key, 'supplier', s.supplier_id, 'ref', s.ref, 'total', round(s.total), 'on', s.day)) from (
          select 'order:' || o.id as key, o.supplier_id, o.order_ref as ref, o.total_amount as total, public.accounting_day_internal(m.tenant_id, o.ordered_at) as day
            from public.supplier_orders o where o.tenant_id = m.tenant_id and o.created_at <= m.at and o.ordered_at <= m.at and o.ordered_at > m.at - interval '60 days' and o.total_amount > 0 and o.paid_at is null
             and (o.closed_at is null or o.closed_at > m.at)
             and not exists (select 1 from public.purchase_invoices i where i.id = public.supplier_order_purchase_internal(o) and i.created_at <= m.at)
             and not exists (select 1 from public.supplier_advances a where a.tenant_id = m.tenant_id and a.order_id = o.id and a.created_at <= m.at)
          union all
          select 'quote:' || q.id, q.supplier_id, q.quote_ref, q.total_amount, public.accounting_day_internal(m.tenant_id, q.said_at)
            from (select distinct on (q.supplier_id) q.* from public.supplier_quotes q where q.tenant_id = m.tenant_id and q.created_at <= m.at and q.said_at between m.at - interval '15 days' and m.at
                     and (q.dropped_at is null or q.dropped_at > m.at) order by q.supplier_id, q.said_at desc) q
           where not exists (select 1 from public.purchase_invoices i where i.tenant_id = m.tenant_id and i.supplier_id = q.supplier_id and i.created_at between q.said_at and m.at)
             and not exists (select 1 from public.supplier_orders o where o.tenant_id = m.tenant_id and o.supplier_id = q.supplier_id and o.created_at <= m.at and abs(o.total_amount - q.total_amount) <= 5)
          union all
          select 'purchase:' || i.id, i.supplier_id, coalesce(nullif(btrim(i.supplier_invoice_number), ''), i.invoice_number), left_to_pay.amount, public.accounting_day_internal(m.tenant_id, i.date)
            from public.purchase_invoices i
            cross join lateral (select i.total - coalesce((select sum(p.amount) from public.purchase_payments p where p.invoice_id = i.id and p.created_at <= m.at and (p.deleted_at is null or p.deleted_at > m.at)), 0) as amount) left_to_pay
           where i.tenant_id = m.tenant_id and i.created_at <= m.at and i.supplier_id is not null and public.purchase_invoice_is_posted_internal(i.status) and left_to_pay.amount >= 1) s), '[]'),
    'bills', coalesce((select jsonb_agg(jsonb_build_object('key', 'monthly:' || md5(b.payee) || ':' || to_char(t.month, 'YYYY-MM'), 'kind', 'monthly', 'label', b.label, 'month', t.month::date, 'amount', round(b.amount),
          'due_on', least(t.month::date + b.due_day - 1, (t.month + interval '1 month')::date - 1), 'account', b.account_id, 'supplier', b.supplier_id, 'payee', b.name, 'last_on', b.last_on, 'last_amount', round(b.amount)))
        from pg_temp.bills_then(m.tenant_id, m.at) b
        cross join lateral generate_series(date_trunc('month', m.day::timestamp) - interval '1 month', date_trunc('month', m.day::timestamp) + interval '1 month', interval '1 month') t(month)
       where date_trunc('month', b.last_on::timestamp) < t.month and least(t.month::date + b.due_day - 1, (t.month + interval '1 month')::date - 1) between m.day - 40 and m.day + 40), '[]'),
    'parties', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', people.kind, 'id', people.id, 'name', people.name, 'names', people.names, 'sells', case when people.sells then true end,
          'account', usual.account)))
        from people left join lateral (
          select case when count(*) > 1 and count(distinct l.account_id) = 1 then jsonb_build_object('id', (array_agg(l.account_id))[1], 'name', 'La de siempre') end as account
            from (select (select l.account_id from public.expense_lines l where l.expense_id = e.id order by l.line_index limit 1) as account_id from public.expenses e
                   where people.kind <> 'employee' and e.tenant_id = m.tenant_id and e.created_at <= m.at and e.posting_status = 'posted' and e.total_amount > 0 and e.issue_date > m.at - interval '1 year' and e.issue_date <= m.at
                     and (e.supplier_id = people.id or public.expense_supplier_name_key_internal(e.supplier_name) = public.expense_supplier_name_key_internal(people.name))
                   order by e.issue_date desc, e.created_at desc limit 3) l) usual on true))
) order by m.day, m.id) from moved m)) as facts;
