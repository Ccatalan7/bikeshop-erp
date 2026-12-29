-- 20261231202000: cada columna divide por cero si algo no quedó como debe.
with shop as (
  select '5443b130-cc28-45af-a420-cd500b288890'::uuid as id
), needs as materialized (
  select n.* from shop cross join lateral public.stock_needs_now_internal(shop.id) n
), today as materialized (
  select b.* from shop cross join lateral public.stock_need_bar_internal(shop.id) b
)
select 1/(case when (select count(*) from needs) > 100 then 1 else 0 end) as la_lista_sale,
       1/(case when (select bar >= 0.04 from today) then 1 else 0 end) as la_vara_tiene_piso,
       1/(case when (select count(*) from needs where waits and suggest > 0) = 0 then 1 else 0 end) as nada_se_pide_y_espera_a_la_vez,
       1/(case when (select count(*) from needs where suggest > 0 and buy is not null and (buy->>'cost')::numeric > 0) > 5 then 1 else 0 end) as algo_se_pide,
       1/(case when round((public.stock_need_pays_internal(1, 1, 7, 1, 0, 1))[1]::numeric, 6) = 4.345 then 1 else 0 end) as la_primera_devuelve_su_margen_al_mes,
       1/(case when (select count(*) from shop cross join lateral public.stock_orders_internal(shop.id) o where o.loses < 0) = 0 then 1 else 0 end) as lo_que_se_arriesga,
       1/(case when not exists (select 1 from unnest(array['stock_need_rule_internal(uuid)', 'stock_need_bar_internal(uuid, timestamptz)', 'stock_needs_now_internal(uuid)',
                 'stock_need_pays_internal(double precision, double precision, double precision, double precision, integer, integer)']) f
                 cross join unnest(array['anon', 'authenticated', 'service_role']) r
                 where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')) then 1 else 0 end) as es_interno;
