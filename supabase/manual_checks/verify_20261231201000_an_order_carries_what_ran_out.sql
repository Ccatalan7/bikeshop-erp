select
  1/(case when (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.proname in ('stock_order_offers_internal', 'stock_order_offers_v1', 'stock_cart_release_v1')) = 3 then 1 else 0 end) as tres_funciones,
  1/(case when (select string_agg(f || ' ' || r, ', ' order by f, r)
                  from unnest(array['stock_order_offers_internal(uuid, timestamptz)', 'stock_order_offers_v1()', 'stock_cart_release_v1(text, integer)']) f
                 cross join unnest(array['anon', 'authenticated', 'service_role']) r
                 where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
               = 'stock_cart_release_v1(text, integer) authenticated, stock_order_offers_v1() authenticated' then 1 else 0 end) as solo_el_equipo,
  1/(case when not exists (select 1 from public.tenants t cross join lateral public.stock_order_offers_internal(t.id) o
                            where t.is_active and (o.units <= 0 or o.sooner < 3 or o.kept <= 0 or (o.grade ->> 'value')::numeric < least(o.usual_grade, 3)
                                                   or o.supplier_id = (select (n.buy ->> 'supplier_id')::uuid from public.stock_needs_now_internal(t.id) n where n.need_key = o.need_key)))
                then 1 else 0 end) as solo_lo_que_llega_antes_y_cumple,
  1/(case when not exists (select 1 from public.company_settings s where s.key = 'stock_order_offers_mode' and s.value = 'off') then 1 else 0 end) as prendida;
