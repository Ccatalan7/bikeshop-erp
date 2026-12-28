-- Lectura después de aplicar 20261229030000_the_supplier_chat_says_what_is_owed.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.dispatch_supplier_chat_reads(uuid[],boolean,boolean,text,text)', 'public.redeem_supplier_chat_read(uuid,text)', 'public.finish_supplier_chat_read(uuid,jsonb,jsonb,text,numeric,text)',
      'public.supplier_chat_item_internal(public.supplier_chat_reads,jsonb,boolean)', 'public.supplier_chat_purchases_internal(uuid,uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and has_function_privilege('service_role', 'public.redeem_supplier_chat_read(uuid,text)', 'execute')
  and has_function_privilege('service_role', 'public.finish_supplier_chat_read(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
  and not has_table_privilege('authenticated', 'public.supplier_chat_reads', 'select')
  then 1 else 0 end) as cada_uno_lo_suyo;
select 1/(case when pg_get_functiondef('public.supplier_orders_settle_all_v1()'::regprocedure) like '%dispatch_supplier_chat_reads%'
  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%supplier_chat_reads%'
  and exists (select 1 from public.claude_model_routes route where route.route = 'supplier_chat_read')
  then 1 else 0 end) as entra_en_la_pasada;
select 1/(case when jsonb_typeof(public.supplier_chat_purchases_internal('5443b130-cc28-45af-a420-cd500b288890', (select pi.supplier_id from public.purchase_invoices pi where pi.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and pi.supplier_id is not null order by pi.date desc limit 1))) = 'array'
  then 1 else 0 end) as se_leen_las_compras;
