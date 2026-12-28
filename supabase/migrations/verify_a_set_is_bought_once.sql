-- Sólo lectura: un juego lo pide un solo lado, y sin el precio de hoy cuesta
-- entero.
select 1/(case when public.stock_need_order_cost_internal('{"cost": 100, "ali": {"state": "out_of_stock", "share": 0.5}}', 1) = 200
                and public.stock_need_order_cost_internal('{"cost": 100}', 3) = 300 then 1 else 0 end) as el_juego_entero,
       1/(case when not has_function_privilege('authenticated', 'public.stock_need_order_cost_internal(jsonb,numeric)', 'execute')
                and not has_function_privilege('authenticated', 'public.stock_needs_now_internal(uuid)', 'execute') then 1 else 0 end) as internas;

select t.id as taller, count(*) as necesidades, count(*) filter (where n.suggest > 0) as por_pedir,
       1/(case when (select count(*) = count(distinct x.buy #>> '{ali,sku_id}') from public.stock_needs_now_internal(t.id) x
                      where x.buy #>> '{ali,share}' is not null and x.buy #>> '{ali,state}' = 'ok' and greatest(x.suggest, x.topup) > 0) then 1 else 0 end) as un_lado_por_juego
  from public.tenants t cross join lateral public.stock_needs_now_internal(t.id) n group by t.id;
