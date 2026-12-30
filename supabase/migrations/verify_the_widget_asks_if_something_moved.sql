-- Lectura de 20261231370000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                        where n.nspname = 'public' and p.proname = 'finance_widget_read_v1') = 1
  and has_function_privilege('anon', 'public.finance_widget_read_v1(text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.finance_widget_read_v1(text, text)', 'execute')
  and not has_function_privilege('anon', 'public.finance_widget_mark_internal_v1(uuid, date)', 'execute')
  and not has_function_privilege('authenticated', 'public.finance_widget_mark_internal_v1(uuid, date)', 'execute')
  then 1 else 0 end) as una_sola_y_solo_el_telefono;
select 1 / (case when public.finance_widget_read_v1(repeat('0', 64)) is null
  and public.finance_widget_read_v1(repeat('0', 64), 'x') is null then 1 else 0 end) as otra_llave_no_lee;
select 1 / (case when (select count(*) from pg_trigger where tgname = 'finance_widget_money_moved' and not tgisinternal) = 6
  and exists (select 1 from pg_trigger where tgname = 'finance_widget_money_moved'
               and tgrelid = 'public.supplier_advances'::regclass) then 1 else 0 end) as avisan_las_seis_tablas;
select 1 / (case when (select count(distinct public.finance_widget_mark_internal_v1(t.id, current_date)) from public.tenants t)
  >= 1 and (select bool_and(public.finance_widget_mark_internal_v1(t.id, current_date) ~ '^[0-9a-f]{32}$') from public.tenants t)
  then 1 else 0 end) as la_marca_se_calcula;
