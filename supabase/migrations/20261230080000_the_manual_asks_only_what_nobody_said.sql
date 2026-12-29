-- El manual pregunta sólo lo que nadie ha dicho.
--
-- «Así se hace aquí» ofrecía de a una, en «Hoy», las reglas que salieron de los
-- registros para que alguien dijera «Así es», mezcladas con las preguntas que sólo
-- contesta una persona. En ocho días de taller, con quien más sabe en el local,
-- nadie tocó ninguna de las 37 (2026-12-29): 26 eran reglas que ya valían y tapaban
-- las que faltaban de verdad. Una regla de los registros vale desde que entra, con su
-- evidencia a la vista, y se confirma o se corrige en «Manual del taller».
--
-- De paso, «Lo que más se usa al mes» decía «12,6874»: el consumo se calcula con
-- decimales desde que mira más de un período, y el texto los copiaba.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261230080000_the_manual_asks_only_what_nobody_said.sql

begin;

set local lock_timeout = '3s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('shop_manual_pending_internal', 'ee65c20e0515d83d3e76eff8b2c160b6'),
      ('shop_manual_facts_internal', 'c2f29985b2eff88613714bd32fed795f')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception '% cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

create or replace function public.shop_manual_pending_internal(p_tenant_id uuid, p_today date)
 returns table(kind text, id uuid, area text, title text, body text, why text, note text, n bigint)
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public'
as $function$
  select 'question'::text, q.id, q.area, q.question, q.context, null::text, null::text,
         row_number() over (order by case when q.asked_on > p_today - 7 then q.asked_on end nulls first, q.priority desc, q.created_at, q.id)
    from public.shop_manual_questions q
   where q.tenant_id = p_tenant_id and q.answered_at is null and q.dropped_at is null
$function$;

create or replace function public.shop_manual_facts_internal(p_tenant_id uuid, p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS TABLE(fact_key text, area text, title text, body text, why text, keywords text[], note text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), today as (
    select (p_now at time zone zone.z)::date as d, zone.z from zone
  ), opened as materialized (
    -- Los días en que el taller abrió, numerados: restar dos da los días abiertos.
    select day.open_day, row_number() over (order by day.open_day) as n
      from (select distinct period.open_day
              from today, public.workshop_open_periods_internal(p_tenant_id, today.d - 400, today.d) period) day
  ), mark as materialized (
    select m.job_id, m.received_at, m.ready_at, m.delivered_at,
           (m.received_at at time zone zone.z) as came, (m.ready_at at time zone zone.z) as ready, (m.delivered_at at time zone zone.z) as gone,
           (select count(*) from public.mechanic_job_items item where item.job_id = m.job_id and item.tenant_id = p_tenant_id) as things,
           exists (select 1 from public.mechanic_job_standing_moves move
                    where move.tenant_id = p_tenant_id and move.job_id = m.job_id and move.to_status = 'ESPERANDO_REPUESTOS') as waited
      from zone, public.mechanic_job_milestones_internal_v1(p_tenant_id) m
     where not m.is_test_fixture and m.received_at > p_now - interval '180 days'
  ), finished as materialized (
    select mark.job_id, mark.came, mark.ready, mark.things, mark.waited, (select count(*) from opened where opened.open_day > mark.came::date and opened.open_day <= mark.ready::date) as days
      from mark where mark.ready_at >= mark.received_at and mark.things > 0
  ), sized as (
    select case when f.waited then 5 when f.things = 1 then 1 when f.things <= 3 then 2 when f.things <= 6 then 3 else 4 end as size,
           count(*) as n, ceil(percentile_cont(0.5) within group (order by f.days))::integer as usual,
           ceil(percentile_cont(0.8) within group (order by f.days))::integer as most
      from finished f group by 1
  ), thing as materialized (
    -- Cada cosa de un trabajo con su nombre de todos los días: el servicio, o el tipo de repuesto.
    select distinct f.job_id, f.days, f.came::date = f.ready::date as same_day,
           lower(case when item.item_type = 'service'
             then btrim(regexp_replace(coalesce(product.name, item.product_name), '\s*\(.*\)', '', 'g'))
             else category.name end) as name
      from finished f
      join public.mechanic_job_items item on item.job_id = f.job_id and item.tenant_id = p_tenant_id
      left join public.products product on product.id = item.product_id and product.tenant_id = p_tenant_id
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
     where item.item_type in ('service', 'product')
  ), named as (
    select public.mail_fold_internal(thing.name) as fold, mode() within group (order by thing.name) as name, count(*) as n,
           count(*) filter (where thing.same_day) as same_day
      from thing where thing.name is not null and thing.name <> '' group by 1
  ), picked as (
    select mark.job_id, (mark.gone::date - mark.ready::date) as days
      from mark where mark.delivered_at >= mark.ready_at and mark.ready_at is not null
  ), left_out as (
    select coalesce(lower(case when item.item_type = 'service'
             then btrim(regexp_replace(coalesce(product.name, item.product_name), '\s*\(.*\)', '', 'g'))
             else category.name end), lower(item.product_name)) as name, item.job_id
      from public.mechanic_job_declined_items item
      left join public.products product on product.id = item.product_id and product.tenant_id = p_tenant_id
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
     where item.tenant_id = p_tenant_id and item.origin in ('sheet', 'history') and item.dismissed_at is null
       and item.declined_at > p_now - interval '365 days'
  ), left_names as (
    select mode() within group (order by left_out.name) as name, count(*) as n
      from left_out group by public.mail_fold_internal(left_out.name)
  ), needs as (
    select need.label, need.per_month, row_number() over (order by need.per_month desc, need.label) as n
      from public.stock_needs_now_internal(p_tenant_id) need where need.rhythm = 'always' and need.per_month >= 1
  ), still as (
    select coalesce(category.name, 'Sin categoría') as name, count(*) as n, sum(idle.cost_value) as money
      from public.idle_stock_internal(p_tenant_id, p_now) idle
      left join public.product_categories category on category.id = idle.category_id and category.tenant_id = p_tenant_id
     group by 1
  ), stay as materialized (
    -- Lo que ocupa lugar: desde que llega hasta que se entrega o se cierra.
    select mark.came::date as from_day,
           coalesce(mark.gone, case when status.stage = 'cerrado' then job.status_updated_at at time zone zone.z end)::date as to_day
      from mark cross join zone
      join public.mechanic_jobs job on job.id = mark.job_id and job.tenant_id = p_tenant_id
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = p_tenant_id
  ), inside as (
    select day.open_day, count(stay.from_day) as n
      from opened day cross join today
      left join stay on stay.from_day <= day.open_day and coalesce(stay.to_day, 'infinity'::date) > day.open_day
     where day.open_day between today.d - 120 and today.d - 1
     group by 1
  ), weekly as (
    select date_trunc('week', finished.ready)::date as week, count(*) as n
      from finished cross join today
     where finished.ready::date between today.d - 90 and today.d - extract(isodow from today.d)::integer
     group by 1
  ), journey as (
    select supplier.name, shipped.order_id,
           min(shipped.occurred_at) filter (where shipped.kind in ('ordered', 'invoiced')) as asked,
           min(shipped.occurred_at) filter (where shipped.kind in ('delivered', 'received')) as came
      from public.supplier_order_events shipped
      join public.suppliers supplier on supplier.id = shipped.supplier_id and supplier.tenant_id = p_tenant_id
     where shipped.tenant_id = p_tenant_id and shipped.order_id is not null
     group by 1, 2
  ), travel as (
    select journey.name, count(*) as n, min(days.d) as least, max(days.d) as most
      from journey cross join zone
      cross join lateral (select (journey.came at time zone zone.z)::date - (journey.asked at time zone zone.z)::date as d) days
     where journey.came > journey.asked group by 1
  ), bill as (
    select case when f.things <= 2 then 1 when f.things <= 4 then 2 else 3 end as size,
           count(*) as n, percentile_cont(array[0.25, 0.75]) within group (order by paid.total) as span
      from finished f
      cross join lateral (select sum(item.total_price) as total from public.mechanic_job_items item
                           where item.job_id = f.job_id and item.tenant_id = p_tenant_id) paid
     where paid.total > 0 group by 1
  )
  select 'plazo'::text, 'clientes'::text, 'Para cuándo prometer una bici'::text,
         'En días con el taller abierto, desde que llega hasta que está lista:' || string_agg(E'\n' || case sized.size
             when 1 then '1 cosa: ' when 2 then '2 o 3 cosas: ' when 3 then '4 a 6: ' when 4 then '7 o más: ' else 'Si falta un repuesto: ' end
             || case sized.usual when 0 then 'el mismo día' when 1 then '1 día' else sized.usual || ' días' end
             || case when sized.most > sized.usual then ', hasta ' || sized.most
                  || case when sized.usual > 0 then '' when sized.most = 1 then ' día' else ' días' end else '' end || '.', '' order by sized.size),
         '8 de cada 10 trabajos salen dentro del número más alto: ése es el que se promete.'::text,
         array['demora', 'mantención', 'arreglo', 'reparación', 'plazo', 'fecha', 'cuánto se demora', 'para cuándo', 'lista', 'promesa'],
         sum(sized.n) || ' trabajos terminados en los últimos seis meses'
    from sized where sized.n >= 8 having sum(sized.n) >= 60
  union all
  select 'hoy_mismo', 'clientes', 'La quiere para hoy',
         'Con una sola cosa y antes de las 16:00, sale el mismo día ' || one.same || ' de ' || one.n || ' veces. Con 2 o 3 cosas, ' || few.same || ' de ' || few.n || '.'
         || coalesce(E'\nLo que más sale en el día: ' || (select string_agg(top.name, ', ' order by top.same_day::numeric / top.n desc)
              from (select named.name, named.n, named.same_day from named where named.n >= 8 and named.same_day::numeric / named.n >= 0.25 order by named.same_day::numeric / named.n desc limit 6) top) || '.', '')
         || coalesce(E'\nLo que no ha salido el mismo día: ' || (select string_agg(never.name, ', ' order by never.n desc)
              from (select named.name, named.n from named where named.n >= 6 and named.same_day = 0 order by named.n desc limit 6) never) || '.', ''),
         null, array['urgente', 'hoy mismo', 'apurado', 'altiro', 'en el día', 'esperar'],
         (one.n + few.n) || ' trabajos de los últimos seis meses'
    from (select count(*) as n, count(*) filter (where f.came::date = f.ready::date) as same from finished f where f.things = 1 and f.came::time < '16:00') one
   cross join (select count(*) as n, count(*) filter (where f.came::date = f.ready::date) as same from finished f where f.things between 2 and 3 and f.came::time < '16:00') few
   where one.n >= 15 and few.n >= 15
  union all
  select 'retiro', 'clientes', 'Cuánto demoran en venir a buscarla',
         count(*) filter (where picked.days = 0) || ' de ' || count(*) || ' vinieron el mismo día en que quedó lista y 8 de cada 10, '
         || case ceil(percentile_cont(0.8) within group (order by picked.days))::integer when 0 then 'también' when 1 then 'a más tardar al otro día'
              else 'dentro de ' || ceil(percentile_cont(0.8) within group (order by picked.days))::integer || ' días' end
         || E'.\nMás de una semana: ' || count(*) filter (where picked.days > 7) || '.',
         null, array['retiro', 'retirar', 'buscar', 'no viene', 'insistir'], count(*) || ' entregas de los últimos seis meses'
    from picked having count(*) >= 60
  union all
  select 'queda_fuera', 'clientes', 'Qué se deja para después cuando parece caro',
         'Lo que más queda fuera: ' || (select string_agg(top.name || ' (' || top.n || ')', ', ' order by top.n desc, top.name)
            from (select left_names.name, left_names.n from left_names order by left_names.n desc, left_names.name limit 7) top) || '.',
         null, array['caro', 'abaratar', 'sacar', 'rebajar', 'lo indispensable', 'para después'],
         count(*) || ' cosas dejadas para después en ' || count(distinct left_out.job_id) || ' trabajos'
    from left_out having count(*) >= 20
  union all
  select 'se_usa', 'compras', 'Lo que más se usa al mes',
         string_agg(needs.label || ': ' || round(needs.per_month)::text, E'\n' order by needs.n),
         '«Hoy» avisa cuando queda menos de un mes.', array['reponer', 'stock', 'cuánto comprar', 'pedido', 'se acaba', 'no puede faltar'],
         'ventas y trabajos de los últimos doce meses'
    from needs where needs.n <= 14 having count(*) >= 5
  union all
  select 'parado', 'compras', 'Lo que no se ha vendido en un año',
         string_agg(top.name || ': ' || top.n || case top.n when 1 then ' producto, $' else ' productos, $' end || replace(to_char(round(top.money), 'FM999G999G999'), ',', '.'), E'\n' order by top.money desc),
         null, array['no comprar', 'parado', 'liquidar', 'sobra', 'no se vende'],
         'a costo, productos con más de un año en el local'
    from (select still.name, still.n, still.money from still order by still.money desc limit 8) top having count(*) >= 3
  union all
  select 'a_la_vez', 'taller', 'Cuántas bicis hay a la vez',
         'Lo normal son ' || (percentile_cont(0.5) within group (order by inside.n))::integer || '; el día más lleno de los últimos cuatro meses hubo ' || max(inside.n)
         || E'.\nSalen ' || (select min(weekly.n) || ' a ' || max(weekly.n) from weekly) || ' por semana.',
         null, array['capacidad', 'cuántas caben', 'espacio', 'lleno', 'decir que no'], 'días abiertos de los últimos cuatro meses'
    from inside having count(*) >= 40 and (select count(*) from weekly) >= 8
  union all
  select 'llegan', 'proveedores', 'Cuánto demora en llegar cada pedido',
         string_agg(travel.name || ': ' || case when travel.least = travel.most then travel.most::text else travel.least || ' a ' || travel.most end
           || case travel.most when 1 then ' día' else ' días' end, E'\n' order by travel.most, travel.name),
         null, array['despacho', 'demora', 'proveedor', 'cuándo llega'], sum(travel.n) || ' pedidos seguidos por correo, del pedido a la entrega'
    from travel where travel.n >= 2 having sum(travel.n) >= 5
  union all
  select 'cuanto_sale', 'precios', 'En cuánto terminan los trabajos',
         string_agg(case bill.size when 1 then '1 o 2 cosas: ' when 2 then '3 o 4: ' else '5 o más: ' end
           || case when round(bill.span[1]::numeric, -3) = round(bill.span[2]::numeric, -3) then 'cerca de $' else 'entre $'
                || replace(to_char(round(bill.span[1]::numeric, -3), 'FM999G999G999'), ',', '.') || ' y $' end
           || replace(to_char(round(bill.span[2]::numeric, -3), 'FM999G999G999'), ',', '.') || '.', E'\n' order by bill.size)
         || E'\nEl precio sale del diagnóstico, que no se cobra.',
         null, array['cuánto sale', 'cuánto cuesta', 'mantención', 'valor', 'precio promedio'],
         sum(bill.n) || ' trabajos de los últimos seis meses; la mitad del medio de cada grupo'
    from bill where bill.n >= 12 having count(*) = 3
$function$;

-- La cifra al día ahora, sin esperar al lunes.
select public.refresh_shop_manual_facts_all_internal();

commit;
