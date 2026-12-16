-- Precios de servicios por aprobar (20261216234000).
select 1 / case when (select count(*) from pg_class c where c.oid in ('public.service_market_prices'::regclass, 'public.service_price_proposals'::regclass,
      'public.product_price_changes'::regclass) and c.relrowsecurity) = 3
    and not exists (select 1 from unnest(array['service_market_prices', 'service_price_proposals', 'product_price_changes']) t
      cross join unnest(array['anon', 'authenticated']) r cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p where has_table_privilege(r, 'public.' || t, p))
  then 1 else 0 end as tables_are_closed;
select 1 / case when (select string_agg(f || ': ' || r, ', ' order by f, r)
      from unnest(array['service_prices_now_internal(uuid)', 'agent_today_prices_internal(uuid, uuid, timestamptz)', 'service_prices_v1()',
        'service_prices_apply_v1(jsonb, boolean)', 'service_price_keep_v1(uuid, boolean)',
        'service_market_prices_add_v1(text, jsonb, text, text)', 'service_market_price_remove_v1(uuid)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
    = 'service_market_price_remove_v1(uuid): authenticated, service_market_prices_add_v1(text, jsonb, text, text): authenticated, service_price_keep_v1(uuid, boolean): authenticated, service_prices_apply_v1(jsonb, boolean): authenticated, service_prices_v1(): authenticated'
  then 1 else 0 end as only_the_five_doors;
select 1 / case when exists (select 1 from pg_trigger t where t.tgrelid = 'public.products'::regclass and t.tgname = 'zzz_product_price_change_note' and t.tgenabled = 'O')
    and position('''prices''' in pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure)) > 0
    and public.agent_today_title_internal('price_review', '{}') = 'Precios de servicios'
    and public.agent_today_line_internal('price_review', '{"count": 2, "gain": 1000}', now(), 'America/Santiago') = 'Aprobar 2 precios de servicios · +$1.000 al mes'
  then 1 else 0 end as the_day_knows_about_prices;
