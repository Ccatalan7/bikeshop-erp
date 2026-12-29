-- Una sola regla de cuándo cuenta una campaña, y la leen la cuenta y la pantalla (20261229220000).
select 1/(case when pg_get_functiondef('public.aliexpress_discount_internal(uuid)'::regprocedure) like '%aliexpress_sale_counted_internal%'
  and pg_get_functiondef('public.aliexpress_connection_v1()'::regprocedure) like '%aliexpress_sale_counted_internal%' then 1 else 0 end) as la_cuenta_y_el_carro_la_leen;
select 1/(case when not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r
  where has_function_privilege(r, 'public.aliexpress_sale_counted_internal(date)', 'execute'))
  and has_function_privilege('authenticated', 'public.aliexpress_connection_v1()', 'execute')
  and not has_function_privilege('anon', 'public.aliexpress_connection_v1()', 'execute') then 1 else 0 end) as cada_una_con_su_permiso;
select 1/(case when to_regprocedure('public.patch_function_internal(regprocedure, text, text)') is null then 1 else 0 end) as sin_restos;
