-- Read-back for 20261218130000_the_search_asks_the_server.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.

select 1 / (count(*) = 1)::integer as search_is_a_guarded_definer
from pg_proc
where oid = 'public.global_search_v1(uuid,text,integer,text[])'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and prosrc like '%can_manage_tenant_accounting%'
  and prosrc like '%messaging_can_access_conversation%';

-- The small helpers carry no SET, so the planner inlines them (R-121).
select 1 / (count(*) = 1)::integer as fold_is_inlinable
from pg_proc
where oid = 'public.global_search_fold(text)'::regprocedure
  and provolatile = 'i'
  and proconfig is null;

select 1 / (count(*) = 4)::integer as four_trigram_indexes
from pg_indexes
where schemaname = 'public'
  and indexname in (
    'customers_global_search_trgm',
    'products_global_search_trgm',
    'sales_invoices_global_search_trgm',
    'bank_statement_rows_global_search_trgm'
  );

-- Read as an active administrator of the shop, as the app does.
select set_config(
         'request.jwt.claims',
         json_build_object('sub', profile.user_id, 'role', 'authenticated')::text,
         false)
from public.user_profiles profile
where profile.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
  and profile.role = 'admin'
  and profile.is_active
order by profile.created_at
limit 1;

-- The counterparty with the most expenses that arrived with only its name:
-- searching its name brings its card with every expense, linked or not.
with counterparty as (
  select s.name,
         (select count(*)
            from public.expenses e
           where e.tenant_id = s.tenant_id
             and coalesce(e.posting_status, '') <> 'void'
             and (e.supplier_id = s.id
                  or (e.supplier_id is null
                      and btrim(regexp_replace(public.global_search_fold(e.supplier_name), '\s+', ' ', 'g'))
                          = btrim(regexp_replace(public.global_search_fold(s.name), '\s+', ' ', 'g'))))) as expenses,
         (select count(*)
            from public.expenses e
           where e.tenant_id = s.tenant_id
             and e.supplier_id is null
             and btrim(regexp_replace(public.global_search_fold(e.supplier_name), '\s+', ' ', 'g'))
                 = btrim(regexp_replace(public.global_search_fold(s.name), '\s+', ' ', 'g'))) as name_only
    from public.suppliers s
   where s.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
   order by name_only desc, s.id
   limit 1
)
select 1 / (count(*) = 1)::integer as a_name_brings_its_expenses
from counterparty c
cross join lateral (
  select public.global_search_v1('5443b130-cc28-45af-a420-cd500b288890', c.name, 8, null) as r
) found
where c.name_only > 0
  and (found.r #>> '{kinds,supplier,rows,0,expenses,count}')::integer = c.expenses
  and (found.r #>> '{kinds,expense,total}')::integer >= c.expenses;

-- Naming only kinds is answered by their screen, not by guessing records.
select 1 / (count(*) = 1)::integer as kinds_alone_ask_nothing
from (select public.global_search_v1(
        '5443b130-cc28-45af-a420-cd500b288890', 'facturas de compra', 8, null) as r) q
where q.r -> 'kinds' = '{}'::jsonb;

-- An amount reaches the bank movement that has it.
with movement as (
  select round(r.amount)::bigint as amount
    from public.bank_statement_rows r
   where r.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
     and r.amount >= 10000
   order by r.booking_date desc, r.id
   limit 1
)
select 1 / (count(*) = 1)::integer as an_amount_reaches_the_bank
from movement m
cross join lateral (
  select public.global_search_v1('5443b130-cc28-45af-a420-cd500b288890', '$' || m.amount::text, 8, null) as r
) found
where (found.r #>> '{kinds,bank,total}')::integer >= 1;

-- Without a session nothing is read.
select set_config('request.jwt.claims', '{}', false);
select 1 / (count(*) = 0)::integer as no_session_reads_nothing
from pg_proc
where oid = 'public.global_search_v1(uuid,text,integer,text[])'::regprocedure
  and has_function_privilege('anon', oid, 'execute');
