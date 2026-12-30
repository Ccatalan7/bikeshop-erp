-- Comprobación de 20261231129000: cada línea se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.cash_ahead_internal(uuid,integer,timestamptz)'::regprocedure) ~ 'bill_unseen_internal'
                  and pg_get_functiondef('public.cash_ahead_internal(uuid,integer,timestamptz)'::regprocedure) ~ 'bill_by_statement_internal'
                  and pg_get_functiondef('public.supplier_transfer_sheet_v1(text)'::regprocedure) ~ 'bank_waiting_internal' then 1 else 0 end) as una_sola_regla;
select 1 / (case when not exists (
    select 1 from (select distinct tenant_id from public.bank_statement_imports) shop
      cross join lateral (select public.cash_ahead_internal(shop.tenant_id, 6, now()) as j) ahead
     where (ahead.j->>'total')::bigint - (ahead.j->>'available')::bigint <> public.bank_waiting_internal(shop.tenant_id, now())) then 1 else 0 end) as la_misma_cifra;
select 1 / (case when count(*) = 3 and not bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')
                                                   or has_function_privilege('service_role', oid, 'execute')) then 1 else 0 end) as por_dentro
  from pg_proc where pronamespace = 'public'::regnamespace and proname in ('bank_waiting_internal', 'bill_unseen_internal', 'bill_by_statement_internal');
select 1 / (case when has_function_privilege('authenticated', 'public.supplier_transfer_sheet_v1(text)', 'execute')
                  and not has_function_privilege('anon', 'public.supplier_transfer_sheet_v1(text)', 'execute') then 1 else 0 end) as quien_puede;
