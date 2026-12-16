-- Lo agotado se pide primero (20261216201500).
select 1 / case when (select n.need_key from public.stock_need_internal('frenos', 'Piola Freno Bicicleta Rutera', '{}') n) = 'piola:freno-ruta'
   and (select n.need_key from public.stock_need_internal('frenos', 'Piola Freno', '{}') n) = 'piola:freno'
  then 1 else 0 end as road_cable_is_road;
select 1 / case when not exists (
  select 1 from public.tenants tenant cross join lateral public.agent_today_stock_internal(tenant.id, null, now()) row
   where tenant.is_active and row.kind = 'stock_buy'
     and (row.item_key <> 'stock:buy:' || public.tenant_business_date(tenant.id, now())
          or (row.grp = 'first') <> exists (
            select 1 from public.stock_needs_now_internal(tenant.id) n
             where n.suggest > 0 and n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0)))
  then 1 else 0 end as gone_goes_first;
select 1 / case when not exists (
  select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, 'public.agent_today_stock_internal(uuid,uuid,timestamptz)', 'execute')
      or has_function_privilege(r, 'public.stock_need_internal(text,text,jsonb)', 'execute'))
  then 1 else 0 end as same_doors;
