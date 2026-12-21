-- Sólo lectura. También se puede repetir después de activar una tienda.
select 1 / ((
  public.online_transfer_mode_internal(null::uuid) = 'shadow'
  and (select count(*) = 2 from pg_class where oid in (
    'public.online_transfer_stock'::regclass,'public.online_transfer_settings'::regclass) and relrowsecurity)
  and not has_table_privilege('authenticated','public.online_transfer_settings','UPDATE')
  and not has_table_privilege('authenticated','public.online_transfer_stock','INSERT')
  and has_function_privilege('authenticated','public.confirm_online_order_stock_v1(uuid,boolean)','EXECUTE')
  and not has_function_privilege('anon','public.confirm_online_order_stock_v1(uuid,boolean)','EXECUTE')
  and not has_function_privilege('authenticated','public.online_transfer_reserve_internal(public.online_orders)','EXECUTE')
  and (select count(*) = 2 from pg_trigger where tgrelid='public.online_order_events'::regclass
       and tgname in ('transfer_shadow','zz_transfer_pickup') and tgenabled='O')
  and strpos(pg_get_functiondef('public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure),
             '''transfers''') > 0
  and strpos(pg_get_functiondef('public.agent_today_v1()'::regprocedure),'online_transfer_schedule_internal') > 0
  and strpos(pg_get_functiondef('public.get_public_checkout_capabilities(uuid)'::regprocedure),'transferNotice') > 0
  and strpos(pg_get_functiondef('public.get_public_online_order_by_access_token(text)'::regprocedure),
             'online_transfer_public_internal') > 0
  and strpos(pg_get_functiondef('public.enqueue_transactional_email_from_order_event_id(uuid)'::regprocedure),
             'online_transfer_copy_internal') > 0
  and strpos(pg_get_functiondef(
    'public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)'::regprocedure),
             'transfer_superseded') > 0
  and strpos(pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure),'online_transfer_stock') > 0
) is true)::integer as online_transfer_stock_installed;
