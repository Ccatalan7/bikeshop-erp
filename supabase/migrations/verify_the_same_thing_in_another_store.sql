select 1/(case when (select bool_and(c.relrowsecurity) and count(*) = 2 from pg_class c
                      where c.oid in ('public.aliexpress_finds'::regclass, 'public.aliexpress_searches'::regclass))
                and not has_table_privilege('authenticated', 'public.aliexpress_finds', 'select')
                and not has_table_privilege('anon', 'public.aliexpress_finds', 'select')
                and not has_table_privilege('authenticated', 'public.aliexpress_searches', 'select')
               then 1 else 0 end) as tablas_cerradas;
select 1/(case when not exists (
    select 1 from unnest(array[
      'public.aliexpress_finds_mode_internal(uuid)', 'public.aliexpress_search_list_internal(uuid)', 'public.ask_aliexpress_search_internal(uuid)',
      'public.keep_aliexpress_quotes_internal(uuid,jsonb)', 'public.aliexpress_better_internal(uuid)', 'public.redeem_aliexpress_search(uuid,text)',
      'public.save_aliexpress_search(uuid,uuid,uuid,integer,jsonb,jsonb,text,text,boolean)']) as f(name)
     where has_function_privilege('anon', f.name, 'execute') or has_function_privilege('authenticated', f.name, 'execute'))
                and has_function_privilege('service_role', 'public.redeem_aliexpress_search(uuid,text)', 'execute')
                and has_function_privilege('service_role', 'public.save_aliexpress_search(uuid,uuid,uuid,integer,jsonb,jsonb,text,text,boolean)', 'execute')
               then 1 else 0 end) as permisos;
select 1/(case when pg_get_functiondef('public.store_aliexpress_reading(uuid,uuid,jsonb,jsonb,boolean,text)'::regprocedure) like '%keep_aliexpress_quotes_internal(p_tenant_id, p_quotes)%ask_aliexpress_search_internal(p_tenant_id)%'
                and pg_get_functiondef('public.keep_aliexpress_quotes_internal(uuid,jsonb)'::regprocedure) like '%quote.packs = excluded.packs or quote.free_over is not null%'
                and pg_get_functiondef('public.aliexpress_reading_list_internal(uuid,boolean)'::regprocedure) like '%aliexpress_finds%'
                and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%aliexpress_finds%aliexpress_searches%'
               then 1 else 0 end) as lectura;
select 1/(case when public.aliexpress_finds_mode_internal('5443b130-cc28-45af-a420-cd500b288890') = 'off'
                and not exists (select 1 from public.aliexpress_offers_internal('5443b130-cc28-45af-a420-cd500b288890') where offer ? 'other')
                and jsonb_typeof(public.aliexpress_search_list_internal('5443b130-cc28-45af-a420-cd500b288890')) = 'array'
               then 1 else 0 end) as parte_apagado;
