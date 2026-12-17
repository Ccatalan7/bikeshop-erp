-- Las lecturas contables piden la autoridad contable (20261217211000).
select 1 / case when not exists (
    select 1 from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname in ('get_expense_period_details', 'get_income_period_details',
         'get_expense_breakdown', 'get_trial_balance', 'get_balance_sheet_data',
         'get_income_statement_data', 'get_income_expense_timeseries',
         'get_income_expense_daily_timeseries', 'verify_accounting_equation',
         'calculate_net_income')
       and has_function_privilege('authenticated', p.oid, 'execute')
       and p.prosrc not like '%can_manage_tenant_payroll%')
  then 1 else 0 end as every_open_read_asks;
-- Cada cuenta activa con contabilidad las sigue leyendo.
select 1 / case when set_config('request.jwt.claims', json_build_object('sub', (
    select profile.user_id from public.user_profiles profile
     where profile.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and profile.is_active
     order by (profile.role = 'admin') desc, profile.created_at limit 1),
    'role', 'authenticated')::text, true) like '%sub%' then 1 else 0 end as signed_in;
select 1 / case when (select count(*) from public.get_expense_period_details(now() - interval '60 days', now(), true)) > 0
    and (select count(*) from public.get_trial_balance(now() - interval '60 days', now())) > 0
    and (select count(*) from public.get_balance_sheet_data(now())) > 0
    and (select count(*) from public.get_expense_breakdown(now() - interval '60 days', now(), 6)) > 0
    and (select count(*) from public.verify_accounting_equation(now())) = 1
    and public.calculate_net_income(now() - interval '60 days', now()) is not null
  then 1 else 0 end as the_admin_still_reads;
