-- Lectura después de aplicar 20261228220000_an_aliexpress_purchase_comes_in_by_itself.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.aliexpress_purchases_settle_internal(uuid)', 'public.aliexpress_line_parts_internal(uuid,text,text)',
      'public.aliexpress_order_lines_internal(public.aliexpress_orders,uuid)', 'public.aliexpress_own_numbers_internal(uuid,text)',
      'public.supplier_order_pack_internal(uuid,uuid,integer,text,text,numeric,integer,jsonb,jsonb)', 'public.aliexpress_purchase_total_internal(uuid)',
      'public.aliexpress_reading_list_internal(uuid,boolean)', 'public.ask_aliexpress_reading_internal(uuid,boolean)',
      'public.note_aliexpress_notice(text,text,text)', 'public.store_aliexpress_reading(uuid,uuid,jsonb,jsonb,boolean,text)',
      'public.redeem_aliexpress_reading(uuid,text)', 'public.supplier_orders_settle_all_v1()', 'public.aliexpress_variants_internal(uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and has_function_privilege('service_role', 'public.note_aliexpress_notice(text,text,text)', 'execute')
  and not exists (
    select 1 from unnest(array['public.follow_aliexpress_order_v1(text,text)', 'public.aliexpress_purchase_v1(text)', 'public.supplier_order_pack_v1(uuid,jsonb)',
                               'public.supplier_order_box_v1(uuid)', 'public.supplier_order_receive_v1(uuid,jsonb,jsonb)']) signature
     where not has_function_privilege('authenticated', signature, 'execute') or has_function_privilege('anon', signature, 'execute'))
  then 1 else 0 end) as cada_uno_lo_suyo;
-- Una sola de cada una: con la firma vieja al lado, llamarlas sería ambiguo.
select 1/(case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
    and proname in ('aliexpress_reading_list_internal', 'ask_aliexpress_reading_internal')) = 2 then 1 else 0 end) as sin_firmas_viejas;
select 1/(case when pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure) like '%v_order.paid_at is not null then%'
  and pg_get_functiondef('public.supplier_order_arrival_internal(public.supplier_orders,timestamptz)'::regprocedure) like '%facts.eta is not null%'
  and pg_get_functiondef('public.supplier_orders_settle_internal(uuid)'::regprocedure) like '%l.source ? ''item_id''%'
  and pg_get_functiondef('public.stock_need_asks_open_internal(uuid)'::regprocedure) like '%any(so.other_refs)%'
  then 1 else 0 end) as los_demas_lo_leen;
-- Lo que ya compraba sigue teniendo su precio de hoy.
select 1/(case when (select count(*) from public.aliexpress_variants_internal('5443b130-cc28-45af-a420-cd500b288890')) >= 20
  and not exists (select 1 from public.aliexpress_variants_internal('5443b130-cc28-45af-a420-cd500b288890') where units < 1 or share <= 0)
  then 1 else 0 end) as variantes_conocidas;
-- Los que ya conocía se van a leer de nuevo, con los demás de su compra.
select 1/(case when jsonb_array_length(public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890', true) -> 'around') >= 1
  and jsonb_array_length(public.aliexpress_reading_list_internal('5443b130-cc28-45af-a420-cd500b288890', true) -> 'variants') = 0
  then 1 else 0 end) as que_se_va_a_leer;
