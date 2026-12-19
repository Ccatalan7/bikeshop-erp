-- Verifica 20261219051000_accounting_reads_ask_the_shop_once.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (count(*) = 17 and bool_and(p.prosrc !~* '(^|[^:<>!])=\s*(public\.)?user_tenant_id\s*\('
            and p.prosrc ~ '\(select public\.user_tenant_id\(\)\)'))::integer as preguntan_una_vez
  from (values
    ('public.calculate_net_income(timestamp with time zone,timestamp with time zone)'),
    ('public.get_account_balance(uuid,timestamp with time zone,timestamp with time zone)'),
    ('public.get_balance_sheet_data(timestamp with time zone)'),
    ('public.get_balances_by_category(text,timestamp with time zone,timestamp with time zone)'),
    ('public.get_balances_by_type(text,timestamp with time zone,timestamp with time zone)'),
    ('public.get_cumulative_balance(uuid,timestamp with time zone)'),
    ('public.get_cumulative_balances_by_type(text,timestamp with time zone)'),
    ('public.get_expense_breakdown(timestamp with time zone,timestamp with time zone,integer)'),
    ('public.get_expense_period_details(timestamp with time zone,timestamp with time zone,boolean)'),
    ('public.get_income_expense_daily_timeseries(timestamp with time zone,timestamp with time zone)'),
    ('public.get_income_expense_daily_timeseries_internal(timestamp with time zone,timestamp with time zone,boolean)'),
    ('public.get_income_expense_timeseries(integer)'),
    ('public.get_income_expense_timeseries_internal(integer,boolean)'),
    ('public.get_income_statement_data(timestamp with time zone,timestamp with time zone)'),
    ('public.get_income_statement_data_internal(timestamp with time zone,timestamp with time zone,boolean)'),
    ('public.get_trial_balance(timestamp with time zone,timestamp with time zone)'),
    ('public.verify_accounting_equation(timestamp with time zone)')
  ) expected(fn)
  join pg_proc p on p.oid = expected.fn::regprocedure;

select 1 / (count(*) = 4 and bool_and(p.prosrc !~ 'sum\(jl\.(debit|credit)_amount\)(?! filter \(where je\.id is not null\))'))::integer
       as suman_solo_lo_del_periodo
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace
   and p.proname in ('get_trial_balance', 'get_balances_by_category', 'get_balances_by_type', 'get_cumulative_balances_by_type');
