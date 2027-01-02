-- Vuelta atrás de 20270101240000: se decide con el costo de la ficha y se suma con el descuento promedio.
begin;
set local lock_timeout = '3s';

drop function public.stock_orders_internal(uuid, jsonb, timestamptz);
CREATE OR REPLACE FUNCTION public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb)
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric, gone integer, jobs integer, loses numeric, needs jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- La misma cuenta de `StockNeedsController.orders`: lo que decidió el equipo manda sobre
  -- lo que se propone, una publicación o una ficha elegida cubre su necesidad, y lo que
  -- espera un trabajo va en el mismo pedido. Quien ya leyó las necesidades las pasa.
  with needs as materialized (
    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.loses, n.per_month,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from (select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x where p_needs is null
            union all
            select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from jsonb_to_recordset(p_needs) as x(need_key text, label text, state text, rhythm text, suggest integer, coming numeric,
                                                    on_site numeric, buy jsonb, worth numeric, loses numeric, per_month numeric)) n
  ), cart as materialized (
    select c.*
      from public.stock_cart_rows_internal(p_tenant_id) r
     cross join lateral jsonb_to_record(r.data) as c(kind text, supplier_id uuid, need_key text, product_id text, job_part_id text,
                                                     quantity integer, listing jsonb, official jsonb, buy jsonb)
  ), decided as (
    select n.need_key, n.label, n.state, n.gone, n.worth, n.loses, n.per_month,
           case when choice.buy is not null then choice.buy
                when choice.supplier_id is not null then jsonb_build_object('supplier_id', choice.supplier_id)
                else n.buy end as buy,
           case when choice.kind is not null then choice.quantity
                -- Su proveedor hoy no lo tiene, o ya lo debe: pedírselo igual lo decide una persona.
                when n.buy ?| array['gone', 'late'] then 0
                else greatest(n.suggest - coalesce(covered.units, 0), 0) end as quantity
      from needs n
      left join cart choice on choice.kind = 'need' and choice.need_key = n.need_key
      left join lateral (
        select sum(other.quantity) as units
          from cart other
         where (other.kind = 'product'
                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1))
           and (other.need_key = n.need_key or other.product_id = n.buy ->> 'product_id')) covered on n.suggest > 0
  ), waiting as (
    -- Los repuestos que espera un trabajo y nadie ha pedido.
    select part.value as part, ceil((part.value ->> 'quantity')::numeric)::integer as quantity
      from (select 1 where public.job_parts_wait_mode(p_tenant_id) <> 'off') shown
     cross join lateral jsonb_array_elements(public.job_parts_display_internal(p_tenant_id, null, clock_timestamp(), false)) job
     cross join lateral jsonb_array_elements(job.value -> 'parts') part
     where part.value ->> 'step' = 'missing' and part.value #>> '{product,id}' is not null and part.value #>> '{buy,supplier_id}' is not null
       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
       and (part.value -> 'heard' is null
            or exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity > 0))
  ), lines as (
    select 'job' as kind, (w.part #>> '{buy,supplier_id}')::uuid as supplier_id, 'job:' || (w.part ->> 'id') as key, w.part ->> 'name' as label,
           w.quantity, (w.part #>> '{buy,cost}')::numeric * w.quantity as net, null::text as state, false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.loses, d.per_month
      from decided d
     where d.quantity > 0 and d.buy ->> 'supplier_id' is not null
    union all
    select c.kind, c.supplier_id, coalesce(n.need_key, c.kind || ':' || coalesce(c.product_id, c.listing ->> 'item_id')),
           coalesce(n.label, c.buy ->> 'name', c.listing ->> 'title'), c.quantity,
           case when c.kind <> 'listing' then public.stock_need_order_cost_internal(c.buy, c.quantity)
                -- La cotización de hoy; si no hay, lo que decía la página, en pesos.
                else coalesce(nullif(public.stock_need_order_cost_internal(jsonb_build_object('ali', c.official), c.quantity), 0),
                              case when upper(c.listing ->> 'currency') = 'CLP' and page.pack >= 1 and c.quantity % page.pack = 0 and page.price > 0 and page.shipping >= 0
                                   then page.price * (c.quantity / page.pack) + page.shipping end) end,
           n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month
      from cart c
      left join needs n on n.need_key = c.need_key
     cross join lateral (
       select (c.listing ->> 'pack_size')::numeric::integer as pack,
              case when jsonb_typeof(c.listing -> 'price') = 'number' then (c.listing ->> 'price')::numeric end as price,
              case when jsonb_typeof(c.listing -> 'shipping') = 'number' then (c.listing ->> 'shipping')::numeric end as shipping) page
     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  )
  select s.id, s.name, count(*)::integer, sum(l.quantity)::integer, sum(l.net),
         -- Sin el costo de algo no se dice un total a medias.
         case when bool_and(coalesce(l.net, 0) > 0) then round(sum(l.net * paid.times)) end,
         round(coalesce(sum(l.net * paid.times), 0)),
         (count(*) filter (where l.gone))::integer, (count(*) filter (where l.kind = 'job'))::integer,
         -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
         round(coalesce(sum(l.loses * l.net / l.quantity), 0)),
         jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', s.name))
                   order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key)
    from lines l
    join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
   cross join lateral (select s.is_active and public.supplier_no_tax_internal(p_tenant_id, s.id) as no_tax) taxed
   -- El precio de una publicación ya es el final.
   cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
   group by s.id, s.name
$function$;
revoke all on function public.stock_orders_internal(uuid, jsonb) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.stock_need_position_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, buy jsonb, enabled boolean, m numeric, v numeric, every_days integer, lead_days integer, ratio numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with mode as materialized (select public.stock_forecast_enabled_internal(p_tenant_id) as enabled,
                                      public.stock_need_rule_internal(p_tenant_id) = 'return' as returns), incoming as (
    select line.need_key,
           coalesce(sum(line.units) filter (where not line.here and not line.late), 0) as coming,
           coalesce(sum(line.units) filter (where line.here), 0) as on_site,
           array_agg(line.supplier_id::text) filter (where line.late) as owing
      from public.stock_need_incoming_internal(p_tenant_id) line
     group by 1
  ), held as (
    select c.product_id, sum(c.quantity) as quantity
      from public.active_inventory_commitments_v1 c where c.tenant_id = p_tenant_id group by c.product_id
  ), shelf as (
    select member.need_key,
           sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0) - coalesce(held.quantity, 0), 0))::integer as have,
           (count(*) filter (where coalesce(product.stock_quantity, product.inventory_qty, 0) < 0))::integer as negatives
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join held on held.product_id = member.product_id
     where member.tenant_id = p_tenant_id
     group by member.need_key
  ), jobs as (
    -- Lo que ya es de un trabajo que sigue adelante (20261218034000).
    select member.need_key, sum(line.wanted) as units
      from public.job_parts_lines_internal(p_tenant_id) line
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = line.product_id
     group by member.need_key
  ), rhythm as materialized (
    select r.* from public.stock_supplier_rhythm_internal(p_tenant_id) r
  ), costs as materialized (
    select today.* from public.stock_costs_internal(p_tenant_id) today
  ), buying as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, entre lo que tiene a quién pedirse. Lo que su proveedor no tiene va después.
    select distinct on (member.need_key) member.need_key,
           case when product.price > 0 and costs.cost > 0 then greatest(product.price / 1.19 / costs.cost - 1, 0) end as ratio,
           case when member.bought_on is not null or supplier.id is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'image_url', coalesce(nullif(product.image_url_optimized,''),product.image_url),
             'stock',coalesce(product.stock_quantity,product.inventory_qty,0), 'price', product.price, 'cost', costs.cost, 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name, 'ali', costs.ali, 'out_on', refused.day)) || costs.said end as buy
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
        and (member.supplier_id is not null or supplier.is_active)
      join costs on costs.product_id = member.product_id
      left join lateral (
        select max(said.answered_at)::date as day from public.stock_need_asks said
         where said.tenant_id = p_tenant_id and said.product_id = member.product_id and said.supplier_id = supplier.id
           and said.offered < said.quantity and said.answered_at > clock_timestamp() - interval '21 days'
           and (member.bought_on is null or member.bought_on <= said.answered_at::date)) refused on true
     where member.tenant_id = p_tenant_id
     order by member.need_key, ((member.bought_on > current_date - 540) is true and refused.day is null and not costs.gone) desc, (member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, (refused.day is null and not costs.gone) desc, member.sold_year desc, member.bought_on desc nulls last, member.product_id
  ), looked as (
    select distinct on (c.need_key) c.need_key, c.seen, c.created_at
      from public.stock_need_checks c where c.tenant_id = p_tenant_id
     order by c.need_key, c.created_at desc
  ), facts as materialized (
    select need.need_key, need.label, need.family, need.by_eye or (mode.enabled and need.untracked) as by_eye, coalesce(choice.rhythm, need.rhythm) as rhythm,
           choice.rhythm is not null or choice.min_units is not null as chosen, choice.min_units, choice.note,
           case when mode.enabled then need.weekly_mean * 4.345
                else round(greatest(need.used_year / 12, need.used_quarter / 3), 1) end as per_month, need.used_year, need.last_used_on,
           greatest(coalesce(shelf.have, 0) - coalesce(jobs.units, 0), 0)::integer as have, coalesce(shelf.negatives, 0) as negatives,
           greatest(coalesce(incoming.on_site, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0), 0), 0) as on_site,
           greatest(coalesce(incoming.coming, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0) - coalesce(incoming.on_site, 0), 0), 0) as coming,
           -- Lo que se vio hace más de un mes ya no dice nada.
           case when looked.created_at > clock_timestamp() - interval '30 days' then looked.seen end as seen,
           looked.created_at as seen_at,
           case when box.contents > 1 then buying.buy || jsonb_build_object('contents', box.contents) else buying.buy end
             -- Ya lo debe de un pedido atrasado.
             || case when buying.buy ->> 'supplier_id' = any (incoming.owing) then '{"late": true}'::jsonb else '{}'::jsonb end as buy, mode.enabled, need.weekly_mean * quiet.rate as weekly_mean, need.weekly_variance * quiet.rate as weekly_variance,
           coalesce(c.every_days, rhythm.every_days, 30) as every_days, coalesce(c.lead_days, rhythm.lead_days, 7) as lead_days, buying.ratio
      from public.stock_needs need cross join mode
     cross join lateral (select case when mode.returns and need.quiet_weeks > 30 then 0.5 else 1 end as rate) quiet
      left join public.stock_need_choices choice on choice.tenant_id = need.tenant_id and choice.need_key = need.need_key
      left join shelf on shelf.need_key = need.need_key
      left join incoming on incoming.need_key = need.need_key
      left join jobs on jobs.need_key = need.need_key
      left join buying on buying.need_key = need.need_key
      left join lateral (select public.stock_need_contents_internal(buying.buy->>'name', (buying.buy->>'cost')::numeric) as contents
                          where need.by_eye) box on true
      left join public.stock_supplier_cycles c on c.tenant_id = need.tenant_id and c.supplier_id = (buying.buy->>'supplier_id')::uuid
      left join rhythm on rhythm.supplier_id = (buying.buy->>'supplier_id')::uuid
      left join looked on looked.need_key = need.need_key
     where need.tenant_id = p_tenant_id
  ), medians as (
    select family, percentile_cont(0.5) within group (order by ratio)::numeric as median
      from facts where ratio is not null group by family
  )
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at, f.buy, f.enabled,
         f.weekly_mean, f.weekly_variance, f.every_days, f.lead_days, coalesce(f.ratio, medians.median, 1)
    from facts f left join medians using (family)
$function$;

CREATE OR REPLACE FUNCTION public.stock_needs_now_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, months numeric, state text, suggest integer, topup integer, buy jsonb, worth numeric, loses numeric, waits boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Qué pedir y cuánto se mira hasta la compra siguiente: las unidades que devuelven al mes al menos la vara de hoy
  -- (`stock_need_bar_internal`). `loses` mira sólo dos semanas más la demora. Con la regla anterior, las que pasan de
  -- 0,05 en P(se necesita) × margen ÷ costo.
  with rule as materialized (
    select public.stock_need_rule_internal(p_tenant_id) = 'return' as returns,
           greatest(coalesce((select run.bar from public.stock_need_runs run where run.tenant_id = p_tenant_id), 0), 0.04)::float8 as bar
  ), position as materialized (
    select p.*, p.have+p.on_site+p.coming as pos, (p.every_days+p.lead_days)/7.0 as horizon, (least(p.every_days,14)+p.lead_days)/7.0 as near,
           greatest(case when p.buy #>> '{ali,state}' = 'ok' then (p.buy #>> '{ali,units}')::integer end, 1) as pack,
           rule.returns, rule.bar,
           -- A pedido no se propone solo. Lo dice una persona; la regla anterior, también las ventas en menos de tres meses.
           case when rule.returns and p.enabled then (choice.rhythm = 'order') is true else p.rhythm = 'order' end as on_request
      from public.stock_need_position_internal(p_tenant_id) p
     cross join rule
      left join public.stock_need_choices choice on choice.tenant_id = p_tenant_id and choice.need_key = p.need_key
  ), due as (
    -- El mismo stock cubre ambos objetivos. Sumar los dos volvería a pedir
    -- la venta normal que ya está incluida en la ventana del evento.
    select p.need_key, max(public.stock_event_gap_internal(t.target, t.starts_on-t.today, p.m, p.pos)) as units
      from public.stock_event_targets_internal(p_tenant_id) t
      join position p using (need_key)
     where p.enabled and t.starts_on - p.lead_days - 7 < t.today + p.every_days
       -- Lo que no alcanza a llegar antes del día no se pide por el evento.
       and t.day - p.lead_days >= t.today
     group by p.need_key
  ), facts as (
    select p.*, greatest(ceil(p.min_units - p.pos), due.units, 0) as floor_units,
           case when p.enabled then coalesce(case when p.returns then today.first else soon.value end, 0) end as worth,
           case when p.enabled then coalesce(soon.value, 0) end as loses,
           coalesce(score.reach, 0) as reach, case when p.returns then today.units else score.units end as units, today.later
      from position p left join due using (need_key)
      cross join lateral (
        select case when p.enabled and not p.by_eye and not p.on_request and p.ratio > 0 then
                 ((public.stock_demand_tails_internal((p.m*p.near)::float8, (p.v*p.near)::float8, floor(p.pos)::int, 1))[1]*p.ratio::float8)::numeric end as value
      ) soon
      cross join lateral (
        select max(unit.pays) filter (where unit.k = 1)::numeric as first, (count(*) filter (where unit.pays >= p.bar))::integer as units,
               (count(*) filter (where unit.pays >= 0.04))::integer as later
          from unnest(case when p.returns and p.enabled and not p.by_eye and not p.on_request and p.ratio > 0 and p.m > 0 then
                 public.stock_need_pays_internal(p.m::float8, p.v::float8, p.horizon::float8, p.ratio::float8, floor(p.pos)::int, p.pack) end) with ordinality unit(pays, k)
      ) today
      cross join lateral (
        select max(value) filter (where k = 1) as reach, count(*) filter (where paid >= 0.05 and filled = p.pack) as units
          -- De a paquetes: el valor de cada uno es el promedio de sus unidades.
          from (select prob.k, prob.tail*p.ratio::float8 as value,
                       avg(prob.tail*p.ratio::float8) over pack as paid, count(*) over pack as filled
                  from unnest(case when p.enabled and not p.returns and not p.by_eye and not p.on_request and p.ratio > 0 then
            public.stock_demand_tails_internal((p.m*p.horizon)::float8, (p.v*p.horizon)::float8,
                                               floor(p.pos)::int, 60) end) with ordinality as prob(tail,k)
                window pack as (partition by (prob.k-1)/p.pack)) unit
      ) score
  ), rows(need_key, label, family, by_eye, rhythm, chosen, min_units, note, per_month, used_year, last_used_on, have, negatives,
          on_site, coming, seen, seen_at, months, state, suggest, topup, buy, worth, loses, returns) as (
  select f.need_key, f.label, f.family, f.by_eye, case when f.rhythm = 'order' and not f.on_request then 'sometimes' else f.rhythm end,
         f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at,
         case when not f.by_eye and f.per_month > 0 then round((f.have + f.on_site + f.coming) / f.per_month, 1) end,
         case
           when f.by_eye then case f.seen when 'none' then 'none' when 'low' then 'low' when 'plenty' then 'ok' else 'unseen' end
           when f.have + f.on_site <= 0 then 'none'
           when f.per_month > 0 and f.have + f.on_site < f.per_month then 'low'
           when f.have >= 6 and f.have > f.per_month * 12 then 'over'
           else 'ok' end,
         public.stock_need_whole_packs_internal(f.buy, case
           when f.by_eye then
             case when f.rhythm = 'always' and f.seen in ('none', 'low') and f.on_site + f.coming <= 0
                  then greatest(ceil(greatest(f.per_month * 3, case when f.enabled then f.min_units end)
                                 / coalesce((f.buy->>'contents')::numeric, 1)), 1) else 0 end
           when f.enabled then
             -- El mínimo que puso una persona se completa aunque sea a pedido.
             case when f.on_request then greatest(ceil(coalesce(f.min_units, 0) - f.pos), 0)
                  when f.returns then greatest(f.floor_units, f.units)
                  when f.reach >= 0.10 or f.floor_units > 0 then greatest(f.floor_units, f.units, 1) else 0 end
           when f.rhythm = 'always' and f.have + f.on_site + f.coming < f.per_month * 1.25
             then greatest(ceil(f.per_month * 2), coalesce(f.min_units, 0)) - (f.have + f.on_site + f.coming)
           when f.have + f.on_site + f.coming < f.min_units then f.min_units - (f.have + f.on_site + f.coming)
           else 0 end::integer),
         public.stock_need_whole_packs_internal(f.buy, case
           when f.enabled then
             case when f.by_eye or f.on_request or f.floor_units > 0 then 0
                  -- Vale la pena y hoy no alcanza: vuelve a «Falta» cuando la vara baja.
                  when f.returns then case when f.units = 0 then f.later else 0 end
                  when f.reach < 0.10 then f.units else 0 end
           when not f.by_eye and f.rhythm = 'always' and f.have + f.on_site + f.coming >= f.per_month * 1.25
             then greatest(ceil(f.per_month * 2) - (f.have + f.on_site + f.coming), 0)
           else 0 end::integer),
         f.buy, f.worth, f.loses, f.returns and f.enabled
    from facts f
  ), sides as (
    -- De un juego delantero y trasero lo pide el lado al que más le falta:
    -- el otro viene adentro.
    select r.*, case when r.buy #>> '{ali,share}' is not null and r.buy #>> '{ali,state}' = 'ok' and greatest(r.suggest, r.topup) > 0
                     then row_number() over (partition by r.buy #>> '{ali,item_id}', r.buy #>> '{ali,sku_id}', r.buy #>> '{ali,share}' is not null
                                             order by (r.suggest > 0) desc, greatest(r.suggest, r.topup) desc, r.worth desc nulls last, r.need_key) end as side
      from rows r
  )
  select s.need_key, s.label, s.family, s.by_eye, s.rhythm, s.chosen, s.min_units, s.note, s.per_month, s.used_year, s.last_used_on, s.have,
         s.negatives, s.on_site, s.coming, s.seen, s.seen_at, s.months, s.state,
         case when s.side > 1 then 0 else s.suggest end, case when s.side > 1 then 0 else s.topup end, s.buy, s.worth, s.loses,
         s.returns and (s.side > 1) is not true and s.suggest = 0 and s.topup > 0
    from sides s
$function$;

CREATE OR REPLACE FUNCTION public.stock_supplier_turns_internal(p_tenant_id uuid, p_now timestamp with time zone DEFAULT clock_timestamp(), p_needs jsonb DEFAULT NULL::jsonb)
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, gone integer, jobs integer, loses numeric, needs jsonb, last_on date, every_days integer, usual numeric, sale jsonb, waits boolean, due boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with orders as materialized (
    select o.* from public.stock_orders_internal(p_tenant_id, p_needs) o
  ), shop as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), bought as (
    select i.supplier_id, (i.date at time zone shop.zone)::date as day, i.total,
           row_number() over (partition by i.supplier_id order by i.date desc, i.created_at desc, i.id) as turn
      from shop
      join public.purchase_invoices i on i.tenant_id = p_tenant_id
     where i.supplier_id in (select orders.supplier_id from orders) and i.status in ('confirmed', 'received', 'paid')
       and i.date > p_now - interval '15 months'
  ), usual as (
    select b.supplier_id, percentile_cont(0.5) within group (order by b.total)::numeric as total
      from bought b where b.turn <= 6 group by b.supplier_id
  ), placed as (
    -- Lo último que se le compró o se le pidió, aunque todavía no llegue su factura.
    select p.supplier_id, max(p.day) as day
      from (select b.supplier_id, b.day from bought b
            union all
            select so.supplier_id, (so.ordered_at at time zone shop.zone)::date
              from shop join public.supplier_orders so on so.tenant_id = p_tenant_id and so.closed_at is null
            union all
            select ask.supplier_id, (ask.asked_at at time zone shop.zone)::date
              from shop cross join lateral public.stock_need_asks_open_internal(p_tenant_id) ask) p
     group by p.supplier_id
  )
  select o.supplier_id, o.supplier, o.things, o.units, o.net, o.payable, o.gone, o.jobs, o.loses, o.needs,
         placed.day, cycle.days, round(usual.total),
         case when sale.starts_on is not null then jsonb_strip_nulls(public.aliexpress_sale_json_internal(shop.today) || jsonb_build_object(
           -- Cuánto más se pagaría por lo mismo sin el cupón, y cuál alcanza.
           'saves', round(offer.saves), 'coupon', coupon.best)) end,
         turn.ready and offer.waits, turn.ready and not offer.waits
    from orders o
   cross join shop
    left join usual on usual.supplier_id = o.supplier_id
    left join placed on placed.supplier_id = o.supplier_id
    left join public.stock_supplier_cycles chosen on chosen.tenant_id = p_tenant_id and chosen.supplier_id = o.supplier_id
    left join public.stock_supplier_rhythm_internal(p_tenant_id) rhythm on rhythm.supplier_id = o.supplier_id
   cross join lateral (select coalesce(chosen.every_days, rhythm.every_days, 30) as days) cycle
    left join lateral (
      select running.*,
             (select min(later.starts_on) from public.aliexpress_sales later
               where later.country = running.country and later.starts_on > running.ends_on) as following
        from public.suppliers s
       cross join lateral public.aliexpress_sale_internal(shop.today) running
       where s.id = o.supplier_id and s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)) sale on true
   cross join lateral (
      select coalesce(sale.starts_on <= shop.today, false) as open, sale.starts_on - shop.today as days, reach.best,
             case when sale.coupons <> '[]'::jsonb then coalesce((reach.best ->> 'off')::numeric, 0) * 1.19
                  else o.counted * sale.off / (1 - sale.off) end as saves
        from (select public.aliexpress_coupon_for_internal(sale.coupons, o.counted / (1 - sale.off) / 1.19) as best) reach) coupon
   cross join lateral (
      -- Se espera la campaña si en esos días se pierde menos de lo que baja su cupón. El
      -- repuesto de un trabajo no espera más de tres días.
      select coupon.open, coupon.saves,
             coalesce(not coupon.open and coupon.days <= 21 and (o.jobs = 0 or coupon.days <= 3)
                      and o.loses * coupon.days / 14 < coupon.saves, false) as waits) offer
   cross join lateral (
      -- Le toca cuando pasó lo que suele pasar entre una compra y la otra y ya hay la mitad
      -- de lo que se le suele comprar. O antes, si en dos semanas se juntó lo de siempre. Un
      -- pedido chico espera: el flete cuesta lo mismo. Con la campaña abierta le toca también
      -- si iba a tocarle antes de la siguiente.
      select coalesce(o.counted > 0
                      and ((placed.day + cycle.days <= case when offer.open then coalesce(sale.following, sale.ends_on) else shop.today end
                            and o.counted >= usual.total * 0.5)
                           or (placed.day + 14 <= shop.today and o.counted >= usual.total)), false) as ready) turn
$function$;

CREATE OR REPLACE FUNCTION public.stock_needs_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'forecast_enabled', public.stock_forecast_enabled_internal(v_tenant),
    'tenant_id',v_tenant,'cart_suppliers',public.stock_cart_suppliers_internal(v_tenant),
    'cart',coalesce((select jsonb_agg(r.data order by r.line_key)
                       from public.stock_cart_rows_internal(v_tenant) r),'[]'::jsonb),
    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    'tight_money', (select run.money from public.stock_need_runs run
                     where run.tenant_id = v_tenant and run.bar > 0.04 and public.stock_need_rule_internal(v_tenant) = 'return'),
    -- A quién se le compra y en qué chat se le pide.
    'suppliers', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', s.id, 'name', s.name, 'chat', chat.data->>'conversation_id',
               'window_open', nullif((chat.data->>'last_inbound_at')::timestamptz > clock_timestamp() - interval '24 hours', false)))
               order by s.name)
        from (select distinct member.supplier_id from public.stock_need_products member
               where member.tenant_id = v_tenant and member.bought_on > current_date - 540
               union select product.supplier_id from public.stock_need_products member
                       join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                      where member.tenant_id = v_tenant and member.bought_on is null and member.sold_year > 0 and product.supplier_id is not null
               union select x.supplier_id from public.stock_cart_open_internal(v_tenant) x
                where x.quantity>0 and x.supplier_id is not null) used
        join public.suppliers s on s.id = used.supplier_id and s.tenant_id = v_tenant
        cross join lateral (select public.supplier_order_chat_internal(v_tenant, s.id) as data) chat), '[]'::jsonb),
    'needs', coalesce((
      with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant)),
           needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
           costs as materialized (select today.* from public.stock_costs_internal(v_tenant) today),
           listed as materialized (
             select n.need_key, jsonb_agg(jsonb_strip_nulls(costs.said || jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                      'image_url',coalesce(nullif(product.image_url_optimized,''),product.image_url),
                      'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                      'price', product.price, 'ali', costs.ali, 'cost', costs.cost, 'bought_on', member.bought_on,
                      'contents', case when n.by_eye then nullif(public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)), 1) end,
                      'supplier', supplier.name, 'supplier_id', supplier.id,
                      'brand', brand.name, 'brand_id', brand.id, 'brand_logo', nullif(btrim(brand.logo_url), ''),
                      'grade', coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared))))
                    order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name) as products
               from needs n
               join public.stock_need_products member on member.tenant_id = v_tenant and member.need_key = n.need_key
               join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
               left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                 and (member.supplier_id is not null or supplier.is_active)
               left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)
               left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = product.id
               left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = product.brand_id
                 and shared.kind = split_part(n.need_key, ':', 1)
               join costs on costs.product_id = member.product_id
              where (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                     or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0))
              group by n.need_key),
           late as materialized (
             select owed.need_key, jsonb_agg(jsonb_build_object('order_id', owed.order_id, 'units', owed.units, 'supplier', supplier.name,
                      'asked_on', owed.asked_on, 'due_on', owed.due_on) order by owed.due_on, owed.order_id) as orders
               from (select line.need_key, line.order_id, line.supplier_id, line.asked_on, line.due_on, sum(line.units) as units
                       from (select 1 where public.stock_fact_mode_internal(v_tenant, 'stock_late_boxes') = 'on') shown
                      cross join lateral public.stock_need_incoming_internal(v_tenant) line where line.late group by 1, 2, 3, 4, 5) owed
               left join public.suppliers supplier on supplier.id = owed.supplier_id and supplier.tenant_id = v_tenant
              group by owed.need_key)
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'key', n.need_key, 'label', n.label, 'family', n.family, 'by_eye', n.by_eye, 'rhythm', n.rhythm, 'chosen', n.chosen,
               'min_units', n.min_units, 'note', n.note, 'per_month', n.per_month, 'used_year', n.used_year,
               'last_used_on', n.last_used_on, 'have', n.have, 'negatives', nullif(n.negatives, 0), 'on_site', nullif(n.on_site, 0),
               'coming', nullif(n.coming, 0), 'seen', n.seen, 'seen_at', n.seen_at, 'months', n.months, 'state', n.state,
               'late', late.orders, 'worth', n.worth, 'suggest', nullif(n.suggest, 0), 'topup', nullif(n.topup, 0), 'waits', nullif(n.waits, false), 'buy', n.buy,
               'asks', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', ask.ask_id, 'quantity', ask.quantity,
                          'asked_at', ask.asked_at, 'supplier', supplier.name)) order by ask.asked_at)
                   from asks ask
                   left join public.suppliers supplier on supplier.id = ask.supplier_id and supplier.tenant_id = v_tenant
                  where ask.need_key = n.need_key),
               'products', listed.products))
             order by n.used_year desc, n.label)
        from needs n
        left join listed on listed.need_key = n.need_key
        left join late on late.need_key = n.need_key
       where n.chosen or n.used_year > 0 or n.have > 0 or n.negatives > 0 or n.on_site + n.coming > 0
          or exists (select 1 from public.stock_need_products member
                      where member.tenant_id = v_tenant and member.need_key = n.need_key and member.bought_on > current_date - 540)
          or exists (select 1 from public.stock_cart_open_internal(v_tenant) line where line.need_key = n.need_key)), '[]'::jsonb));
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_whole_packs_internal(p_buy jsonb, p_units integer)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case when p_units > 0 and p_buy #>> '{ali,state}' = 'ok'
              then (ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,units}')::integer)::integer
              else p_units end
$function$;

drop function public.aliexpress_found_cost_internal(jsonb);
drop function public.stock_need_pack_internal(jsonb);
drop function public.stock_need_order_list_internal(jsonb, numeric);

commit;
