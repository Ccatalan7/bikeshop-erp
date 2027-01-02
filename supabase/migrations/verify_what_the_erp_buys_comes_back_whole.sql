-- Después de 20270101250000.
select 1 / (case when has_function_privilege('authenticated', 'public.note_aliexpress_checkout_v1(jsonb)', 'execute') then 1 else 0 end) as el_equipo_anota;
select 1 / (case when not has_function_privilege('anon', 'public.note_aliexpress_checkout_v1(jsonb)', 'execute') then 1 else 0 end) as nadie_mas;
select 1 / (case when not has_function_privilege('authenticated', 'public.stock_cart_bought_internal(uuid,uuid)', 'execute') then 1 else 0 end) as interna;
select 1 / (case when pg_get_functiondef('public.aliexpress_purchases_settle_internal(uuid)'::regprocedure) like '%stock_cart_bought_internal(p_tenant_id, v_order.id)%' then 1 else 0 end) as al_entrar_sale_del_carro;
