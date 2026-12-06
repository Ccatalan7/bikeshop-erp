-- Read-back de 20261206150000: cada uno de los dos asientos huérfanos de
-- prueba tiene exactamente un reverso contabilizado, con su misma fecha, y
-- juntos dejan en cero cada cuenta que tocaban. Falla antes de aplicar.
with orphan as (
  select entry.id, entry.tenant_id, entry.entry_date
  from public.journal_entries entry
  where entry.id in (
    '683967e3-a123-4915-b78c-1b257356bb44'::uuid,
    'b11bcea5-0598-4aa1-8d51-0c70ada893bd'::uuid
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
  (select count(*) from pair) = 2
  and (select count(distinct orphan_id) from pair) = 2
  and (select count(*) from net) >= 4
  and not exists (select 1 from net where abs(balance) > 0.004)
)::integer as reversed_and_net_zero;
