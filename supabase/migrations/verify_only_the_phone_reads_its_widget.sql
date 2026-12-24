-- Lectura de 20261224035000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when has_function_privilege('anon', 'public.finance_widget_read_v1(text)', 'execute')
  and has_function_privilege('anon', 'public.finance_widget_unlink_v1(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.finance_widget_read_v1(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.finance_widget_unlink_v1(text)', 'execute') then 1 else 0 end) as solo_el_telefono;
