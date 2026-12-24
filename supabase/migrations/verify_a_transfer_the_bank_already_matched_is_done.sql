-- Read-back for 20261224060000. Before the migration the first check fails.
select 1 / (position('bank_reconciliation_allocations' in
  pg_get_functiondef('public.mail_message_state_parts_internal(uuid)'::regprocedure)) > 0
  and position('array[''transfer'']' in
  pg_get_functiondef('public.mail_state_stale_from_mail()'::regprocedure)) > 0)::integer as the_state_asks_the_bank;

select 1 / (count(*) = 22 and count(distinct t.tgrelid) = 11)::integer as stale_signals
from pg_trigger t
where not t.tgisinternal
  and t.tgfoid in ('public.mail_state_stale_from_row()'::regprocedure,
                   'public.mail_state_stale_from_mail()'::regprocedure,
                   'public.mail_state_stale_from_mailbox()'::regprocedure);

-- Ninguna transferencia pide un pago si su único abono está unido a uno.
with asking as (
  select m.tenant_id, m.id, m.received_at, (m.facts->>'amount')::numeric as amount,
         m.facts->>'amount' as amount_text
    from public.mail_messages m
    cross join lateral public.mail_message_state_parts_internal(m.id) s
   where m.kind = 'transfer' and m.direction = 'in' and s.action = 'register_payment' and not s.done
     and m.facts ? 'amount' and m.received_at > now() - interval '120 days'
), matched as (
  select a.id
    from asking a
    join public.bank_statement_rows b
      on b.tenant_id = a.tenant_id and b.direction = 'credit' and b.amount = a.amount
     and b.booking_date between public.tenant_business_date(a.tenant_id, a.received_at) - 1
                            and public.tenant_business_date(a.tenant_id, a.received_at) + 4
    left join public.bank_reconciliation_allocations x
      on x.tenant_id = b.tenant_id and x.row_id = b.id and x.target_kind = 'sales_payment'
   where not exists (
     select 1 from public.mail_messages twin
      where twin.tenant_id = a.tenant_id and twin.id <> a.id and twin.kind = 'transfer' and twin.direction = 'in'
        and twin.received_at between a.received_at - interval '5 days' and a.received_at + interval '5 days'
        and twin.facts->>'amount' = a.amount_text)
   group by a.id
  having count(distinct b.id) = 1 and count(x.id) > 0
)
select 1 / (count(*) = 0)::integer as nothing_matched_still_asks from matched;
