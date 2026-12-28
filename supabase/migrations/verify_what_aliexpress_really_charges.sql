-- Lectura después de aplicar 20261228210000_what_aliexpress_really_charges.sql.
select 1/(case when to_regprocedure('public.aliexpress_prices_v1()') is null
  and pg_get_functiondef('public.aliexpress_offers_internal(uuid)'::regprocedure) like '%aliexpress_discount_internal%list_cost%free_over%'
  and pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure) like '%que suele descontar al pagar%sin ese descuento%'
  then 1 else 0 end) as una_sola_cuenta;
-- Se mide con los pedidos conocidos: nunca un aumento ni más de la mitad.
select 1/(case when not exists (
    select 1 from public.tenants t where public.aliexpress_discount_internal(t.id) not between 0 and 0.5) then 1 else 0 end) as descuento_posible;
-- Cada variante leída tiene su día, y las que vienen lo dejarán solas.
select 1/(case when not exists (
    select 1 from public.aliexpress_quotes q
     where not exists (select 1 from public.aliexpress_price_days d
                        where d.tenant_id = q.tenant_id and d.item_id = q.item_id and d.sku_id = q.sku_id))
  and exists (select 1 from pg_trigger where tgrelid = 'public.aliexpress_quotes'::regclass and tgname = 'keep_aliexpress_price_day' and tgenabled = 'O')
  then 1 else 0 end) as queda_el_precio_del_dia;
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.aliexpress_price_days'::regclass)
  and not has_table_privilege('authenticated', 'public.aliexpress_price_days', 'select')
  and not has_table_privilege('anon', 'public.aliexpress_price_days', 'select')
  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%aliexpress_price_days%'
  and not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) role_name,
                  unnest(array['public.aliexpress_offers_internal(uuid)', 'public.aliexpress_discount_internal(uuid)',
                               'public.keep_aliexpress_price_day_internal()']) signature
     where has_function_privilege(role_name, signature, 'execute')) then 1 else 0 end) as permisos;
