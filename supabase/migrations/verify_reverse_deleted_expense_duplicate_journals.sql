-- Read-back de 20261206160000: los tres asientos de gastos borrados tienen un
-- reverso contabilizado con su misma fecha, y juntos dejan cada cuenta en
-- cero. Falla antes de aplicar.
with orphan as (
  select entry.id, entry.tenant_id, entry.entry_date
  from public.journal_entries entry
  where entry.id in (
    'c48b70e1-38a1-48ed-bdf2-caac11d21ad5'::uuid,
    '718926db-081c-4ac0-a77f-0024c500c9a1'::uuid,
    'ef57a49b-6ae5-4bfc-8423-ebc5e8be8250'::uuid
  )
), pair as (
  select orphan.id as orphan_id, reversal.id as reversal_id, orphan.tenant_id
  from orphan
  join public.journal_entries reversal
    on reversal.tenant_id = orphan.tenant_id
   and reversal.reversal_of_id = orphan.id
   and lower(reversal.status) = 'posted'
   and reversal.entry_date = orphan.entry_date
), net as (
  select pair.orphan_id, line.account_code,
         sum(line.debit_amount - line.credit_amount) as balance
  from pair
  join public.journal_lines line
    on line.tenant_id = pair.tenant_id
   and line.entry_id in (pair.orphan_id, pair.reversal_id)
  group by pair.orphan_id, line.account_code
)
select 1 / (
  (select count(*) from pair) = 3
  and (select count(distinct orphan_id) from pair) = 3
  and not exists (select 1 from net where abs(balance) > 0.004)
)::integer as deleted_expense_duplicates_reversed;
