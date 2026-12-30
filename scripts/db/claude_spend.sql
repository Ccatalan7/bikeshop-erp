-- Cuánto gastó cada tarea en Claude: el mes de la Consola, hoy y los seis días anteriores, en dólares. Primero lo del taller y
-- aparte lo nuestro: exámenes, chats viejos contestados otra vez y lo pedido desde la cuenta general, la de la app de prueba.
-- Si alcanza se mira así: el TOTAL del taller por día contra `queda_del_tope`, que descuenta las dos cosas.
-- `just db-claude`, o `scripts/db/query.sh production --file scripts/db/claude_spend.sql`.
-- El mes de la Consola parte el día 1 a las 00:00 UTC; los días son los del taller. Más atrás, o un día entero:
--   select * from public.ai_claude_spend_by_day_internal('<taller>', '2026-12-20') order by day, ours, microusd desc
with shop as (
  select settings.tenant_id, tenant.shop_name as taller, (clock_timestamp() at time zone public.workshop_time_zone_internal(settings.tenant_id))::date as hoy,
         (private.ai_credit_standing(settings.tenant_id) #>> '{workspaceCap,remainingMicrousd}')::numeric / 1000000 as queda
    from public.ai_credit_settings settings join public.tenants tenant on tenant.id = settings.tenant_id
), spent as (
  select shop.tenant_id, shop.taller, shop.hoy - day.day as hace, day.ours, day.task, day.calls, day.microusd / 1000000.0 as usd
    from shop cross join lateral public.ai_claude_spend_by_day_internal(shop.tenant_id) day
)
select taller, case when grouping(ours) = 1 then 'todo' when ours then 'pruebas' else 'taller' end as de, coalesce(task, 'TOTAL') as tarea,
       sum(calls) as veces, round(sum(usd), 2) as mes,
       round(coalesce(sum(usd) filter (where hace = 0), 0), 2) as hoy, round(coalesce(sum(usd) filter (where hace = 1), 0), 2) as ayer,
       round(coalesce(sum(usd) filter (where hace = 2), 0), 2) as hace_2, round(coalesce(sum(usd) filter (where hace = 3), 0), 2) as hace_3,
       round(coalesce(sum(usd) filter (where hace = 4), 0), 2) as hace_4, round(coalesce(sum(usd) filter (where hace = 5), 0), 2) as hace_5,
       round(coalesce(sum(usd) filter (where hace = 6), 0), 2) as hace_6,
       case when grouping(ours) = 1 then (select round(shop.queda, 2) from shop where shop.tenant_id = spent.tenant_id) end as queda_del_tope
  from spent
 group by grouping sets ((tenant_id, taller, ours, task), (tenant_id, taller, ours), (tenant_id, taller))
 order by taller, grouping(ours), ours, grouping(task), sum(usd) desc;
