-- 20261223500000: el widget del teléfono lee solo y la base le avisa.
select 1 / (case when
  to_regclass('public.finance_widget_devices') is not null
  and (select relrowsecurity from pg_class where oid = 'public.finance_widget_devices'::regclass)
  and not has_table_privilege('authenticated', 'public.finance_widget_devices', 'SELECT')
  and has_function_privilege('anon', 'public.finance_widget_read_v1(text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.finance_widget_link_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.finance_widget_snapshot_internal_v1()', 'EXECUTE')
  and (select count(*) from pg_trigger where tgname = 'finance_widget_money_moved' and not tgisinternal and tgenabled = 'O') = 5
  and public.finance_widget_clp_internal_v1(2647700, false) = '$2.647.700'
then 1 else 0 end) as ok;
