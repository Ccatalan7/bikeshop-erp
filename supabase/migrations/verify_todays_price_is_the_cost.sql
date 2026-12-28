-- Lectura después de aplicar 20261228100000_todays_price_is_the_cost.sql.
-- Nace apagado: ningún taller lo tiene encendido y ninguna compra propuesta cambia de costo.
select 1/(case when not exists (select 1 from public.tenants t where public.aliexpress_prices_on_internal(t.id))
  then 1 else 0 end) as nace_apagado;
select 1/(case when not exists (
    select 1 from public.tenants t
      cross join lateral public.stock_need_position_internal(t.id) p
     where p.buy ? 'ali') then 1 else 0 end) as ninguna_oferta_a_la_vista;
select 1/(case when (
    select bool_and(pg_get_functiondef(f::regprocedure) like '%aliexpress_offers_internal%')
      from unnest(array['public.stock_need_position_internal(uuid)', 'public.stock_needs_v1()', 'public.stock_cart_rows_internal(uuid)']) f)
  and pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure) like '%stock_need_whole_packs_internal%stock_need_whole_packs_internal%'
  and pg_get_functiondef('public.agent_today_stock_internal(uuid,uuid,timestamptz)'::regprocedure) like '%stock_need_order_cost_internal%'
  and pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure) like '%Precio de hoy en AliExpress%'
  then 1 else 0 end) as todas_leen_la_misma;
select 1/(case when to_regprocedure('public.patch_function_internal(regprocedure,jsonb)') is null
  and not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) role_name,
                  unnest(array['public.aliexpress_prices_on_internal(uuid)', 'public.aliexpress_offers_internal(uuid)',
                               'public.stock_need_order_cost_internal(jsonb,numeric)', 'public.stock_need_whole_packs_internal(jsonb,integer)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and has_function_privilege('authenticated', 'public.aliexpress_connection_v1()', 'execute')
  and not has_function_privilege('anon', 'public.aliexpress_connection_v1()', 'execute')
  then 1 else 0 end) as permisos;
