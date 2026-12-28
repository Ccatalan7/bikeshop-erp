-- Verificación de 20261229140000.
select 1/(case when public.aliexpress_props_key_internal('234928316:201980864#4 pairs;14:29#MS01B') = 'props:14:29|234928316:201980864'
                and public.aliexpress_props_key_internal(null) is null then 1 else 0 end) as el_codigo_como_lo_escribe_la_franja;

select 1/(case when not exists (
  select from public.aliexpress_quotes q
   where q.price is not null and q.sku_attr is not null
     and public.aliexpress_sku_internal(q.tenant_id, q.item_id, public.aliexpress_props_key_internal(q.sku_attr)) is null) then 1 else 0 end) as todo_lo_cotizado_se_reconoce;

select 1/(case when position('aliexpress_sku_internal' in pg_get_functiondef('public.stock_cart_identify_v1(text,text,text,text)'::regprocedure)) > 0
                and position('''sku_id'',sku_open' in pg_get_functiondef('public.stock_cart_identify_v1(text,text,text,text)'::regprocedure)) > 0 then 1 else 0 end) as la_franja_sabe_el_numero;

select 1/(case when jsonb_typeof(public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890') -> 'chosen') = 'array'
                and public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890', true) -> 'chosen' = '[]'::jsonb then 1 else 0 end) as la_lectura_dice_que_buscar;

select 1/(case when not exists (
  select from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array[
    'public.aliexpress_props_key_internal(text)', 'public.aliexpress_sku_internal(uuid,text,text)', 'public.stock_cart_listings_internal(uuid)']) f
   where has_function_privilege(r, f, 'execute')) then 1 else 0 end) as por_dentro_no_se_llaman;
