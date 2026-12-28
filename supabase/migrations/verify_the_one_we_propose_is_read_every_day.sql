-- Lo prometido por 20261229110000: toda publicación que hoy se propone está en lo que se cotiza mañana.
select 1/(case when not exists (
  select 1 from public.stock_needs_now_internal('5443b130-cc28-45af-a420-cd500b288890') n
   where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0 and n.buy #>> '{ali,item_id}' is not null
     and not (public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890') -> 'variants')
             @> jsonb_build_array(jsonb_build_object('item_id', n.buy #>> '{ali,item_id}', 'sku_id', n.buy #>> '{ali,sku_id}')))
  then 1 else 0 end) as la_propuesta_se_relee;
select 1/(case when not has_function_privilege('authenticated', 'public.aliexpress_reading_list_internal(uuid,boolean)', 'execute')
                and not has_function_privilege('anon', 'public.aliexpress_reading_list_internal(uuid,boolean)', 'execute')
               then 1 else 0 end) as permisos;
select 1/(case when jsonb_array_length(public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890', true) -> 'variants') = 0
               then 1 else 0 end) as solo_pedidos;
