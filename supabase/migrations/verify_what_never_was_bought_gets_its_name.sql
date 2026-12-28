-- Lectura después de aplicar 20261228230000_what_never_was_bought_gets_its_name.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.aliexpress_items_to_name_internal(uuid)', 'public.aliexpress_names_apply_internal(uuid)', 'public.save_aliexpress_item_names(uuid,text,jsonb)',
      'public.aliexpress_order_lines_internal(public.aliexpress_orders,uuid)', 'public.supplier_line_options_internal(uuid,text,jsonb)',
      'public.aliexpress_line_parts_internal(uuid,text,text)', 'public.aliexpress_variants_internal(uuid)', 'public.aliexpress_purchases_settle_internal(uuid)',
      'public.supplier_orders_in_transit_internal(uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and not has_table_privilege('authenticated', 'public.aliexpress_item_names', 'select') and not has_table_privilege('anon', 'public.aliexpress_item_names', 'select')
  and has_function_privilege('service_role', 'public.aliexpress_items_to_name_internal(uuid)', 'execute')
  and has_function_privilege('service_role', 'public.save_aliexpress_item_names(uuid,text,jsonb)', 'execute')
  and not exists (
    select 1 from unnest(array['public.supplier_order_pack_v1(uuid,jsonb)', 'public.supplier_order_box_v1(uuid)', 'public.supplier_order_receive_v1(uuid,jsonb,jsonb)',
                               'public.supplier_orders_in_transit_v1()', 'public.assistant_list_incoming_orders_v1(integer)']) signature
     where not has_function_privilege('authenticated', signature, 'execute') or has_function_privilege('anon', signature, 'execute'))
  then 1 else 0 end) as cada_uno_lo_suyo;
select 1/(case when pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%supplier_line_options_internal%'
  and pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%''arrival''%'
  and pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure) like '%l.source ? ''guess''%'
  and pg_get_functiondef('public.supplier_order_pack_v1(uuid,jsonb)'::regprocedure) like '%- ''guess''::text%'
  and pg_get_functiondef('public.aliexpress_line_parts_internal(uuid,text,text)'::regprocedure) like '%seen.source ? ''guess''%'
  and pg_get_functiondef('public.aliexpress_variants_internal(uuid)'::regprocedure) like '%not line.source ? ''guess''%'
  and pg_get_functiondef('public.assistant_list_incoming_orders_v1(integer)'::regprocedure) like '%expectedBy%'
  and pg_get_functiondef('public.aliexpress_purchases_settle_internal(uuid)'::regprocedure) like '%o.noted_by = ''browser''%'
  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%aliexpress_item_names%'
  then 1 else 0 end) as los_demas_lo_leen;
-- Lo que ya compraba sigue teniendo su precio de hoy, y lo pendiente no cambió.
select 1/(case when (select count(*) from public.aliexpress_variants_internal('5443b130-cc28-45af-a420-cd500b288890')) >= 20
  and jsonb_typeof(public.supplier_orders_in_transit_internal('5443b130-cc28-45af-a420-cd500b288890') -> 'orders') = 'array'
  then 1 else 0 end) as todo_sigue_leyendo;
