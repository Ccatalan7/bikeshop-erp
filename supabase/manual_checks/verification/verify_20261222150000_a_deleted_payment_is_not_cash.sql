-- Sólo lectura. Ninguna lectura en efectivo cuenta un pago borrado, y nadie con sesión reescribe asientos.
select 1 / (
    (select prosrc ~ 'pp\.deleted_at is null' from pg_proc where oid = to_regprocedure('public.get_income_expense_timeseries_internal(integer,boolean)'))
    and (select prosrc ~ 'pp\.deleted_at is null' from pg_proc where oid = to_regprocedure('public.get_income_expense_daily_timeseries_internal(timestamptz,timestamptz,boolean)'))
    and (select prosrc ~ 'pp\.deleted_at is null' and prosrc ~ 'sp\.deleted_at is null' from pg_proc where oid = to_regprocedure('public.get_income_statement_data_internal(timestamptz,timestamptz,boolean)'))
    and (select prosrc ~ 'payment\.deleted_at is null' from pg_proc where oid = to_regprocedure('public.get_expense_period_details(timestamptz,timestamptz,boolean)'))
  )::integer as deleted_payments_are_not_cash;

select 1 / (not has_function_privilege('authenticated', 'public.normalize_journal_entry_to_clp(uuid)', 'execute'))::integer
  as only_the_server_rewrites_entries;
