-- Lo prometido por 20261229130000: sólo lecturas, cada una falla si no se cumple.
select 1/(case when not has_function_privilege('authenticated', 'public.aliexpress_quote_offer_internal(uuid,text,text,integer)', 'execute')
                and not has_function_privilege('anon', 'public.stock_cart_listings_internal(uuid)', 'execute')
                and has_function_privilege('authenticated', 'public.stock_cart_identify_v1(text,text,text,text)', 'execute')
                and not has_function_privilege('anon', 'public.stock_cart_identify_v1(text,text,text,text)', 'execute')
               then 1 else 0 end) as permisos;
-- Una variante de siempre da lo mismo por los dos caminos.
select 1/(case when not exists (
  select 1 from public.aliexpress_offers_internal('5443b130-cc28-45af-a420-cd500b288890') o
   cross join lateral (select public.aliexpress_quote_offer_internal('5443b130-cc28-45af-a420-cd500b288890', o.offer ->> 'item_id', o.offer ->> 'sku_id', (o.offer ->> 'units')::integer) as q) same
   where o.offer ? 'state' and (same.q -> 'pack_cost' is distinct from o.offer -> 'pack_cost' or same.q -> 'shipping_cost' is distinct from o.offer -> 'shipping_cost'
                                or same.q ->> 'state' is distinct from o.offer ->> 'state')) then 1 else 0 end) as una_sola_cuenta;
select 1/(case when not exists (
  select 1 from public.stock_cart_listings_internal('5443b130-cc28-45af-a420-cd500b288890') chosen
   where not (public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890') -> 'variants')
             @> jsonb_build_array(jsonb_build_object('item_id', chosen.item_id, 'sku_id', chosen.sku_id))) then 1 else 0 end) as lo_elegido_se_cotiza;
