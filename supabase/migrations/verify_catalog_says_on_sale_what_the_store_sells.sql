-- Falla antes de 20261226060000 y pasa después: un producto que la tienda vende
-- con plazo no sale agotado, y la regla interna no la llama nadie de afuera.
select 1 / (case when
  (select count(*) from public.catalog_web_states_internal_v1('5443b130-cc28-45af-a420-cd500b288890') w
     join public.product_on_order_offer_internal_v1('5443b130-cc28-45af-a420-cd500b288890') o using (product_id)
    where w.block is null and w.state <> 'venta') = 0
  and (select count(*) from public.catalog_web_states_internal_v1('5443b130-cc28-45af-a420-cd500b288890')) > 1000
  and pg_get_functiondef('public.catalog_web_items_v1(uuid)'::regprocedure) like '%catalog_web_states_internal_v1%'
  and has_function_privilege('authenticated', 'public.catalog_web_states_v1(uuid,uuid[])', 'execute')
  and not has_function_privilege('anon', 'public.catalog_web_states_v1(uuid,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.catalog_web_states_internal_v1(uuid,uuid[])', 'execute')
then 1 else 0 end) as ok;
