-- Vuelve las dos funciones a como estaban antes de 20270102210000.
begin;
set local lock_timeout = '4s';

CREATE OR REPLACE FUNCTION public.aliexpress_offers_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount,
           public.purchase_concepts_mode_internal(p_tenant_id) = 'on' as enabled
  ), read as (
    select v.*, q.packs, q.stock, q.read_at, q.variant, q.photo_url, q.store, q.rating, q.sold, q.days_min, q.days_max, q.free_over,
           case when usual.enabled and exists (select 1 from public.purchase_lessons lesson
                              where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and (lesson.need_key is null or lesson.need_key = v.need_key)
                                and (lesson.rule = 'listing_no' and lesson.target = v.item_id or lesson.rule = 'store_no' and lesson.target = q.store_id
                                     or lesson.rule = 'brand_no' and lesson.target = (
                                          select coalesce(public.purchase_brand_key_internal(coalesce(brand.name, product.brand)), 'sin marca')
                                            from public.products product left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                                           where product.id = v.product_id and product.tenant_id = p_tenant_id))) then 'refused'
                when q.state = 'ok' and (q.price is null or q.shipping is null) then 'unread' else q.state end as state,
           -- Con el IVA, si la vía oficial dice que no viene en el precio.
           q.price * case when q.price_has_tax is false then 1.19 else 1 end as list_cost,
           q.price * case when q.price_has_tax is false then 1.19 else 1 end * (1 - usual.discount) as pack_cost,
           -- Gratis desde un monto por compra completa: con el resto del pedido se pasa.
           case when q.free_over is not null then 0
                else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           (q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on
      from usual
     cross join public.aliexpress_variants_internal(p_tenant_id) v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id
     -- Un precio de hace más de una semana ya no es el de hoy, y en otra moneda no se suma.
     where q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
  ), costed as (
    select read.*, case when read.state = 'ok'
                        then round((round(read.pack_cost) * read.packs + read.shipping_cost) * read.share / (read.packs * read.units), 2) end as cost
      from read
  ), chosen as (
    select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost, c.state, c.packs, c.units,
           jsonb_strip_nulls(jsonb_build_object(
           'state', c.state, 'item_id', c.item_id, 'sku_id', c.sku_id, 'units', c.units, 'pack_in_doubt', nullif(c.pack_in_doubt, false),
           'share', nullif(trim_scale(c.share), 1), 'pack_cost', round(c.pack_cost), 'shipping_cost', c.shipping_cost, 'stock', c.stock,
           -- Lo que se pagaría sin el descuento habitual, y desde cuánto el envío es gratis.
           'list_cost', nullif(round(c.list_cost), round(c.pack_cost)), 'free_over', c.free_over,
           'variant', c.variant, 'photo_url', c.photo_url, 'store', c.store, 'rating', c.rating, 'sold', c.sold,
           'unit_cost', c.cost, 'paid', c.paid_unit, 'bought_on', c.bought_on, 'read_at', c.read_at,
           'arrives_from', c.read_on + c.days_min, 'arrives_to', c.read_on + c.days_max)) as offer
      from costed c
     order by c.need_key, c.product_id, c.cost,
              array_position(array['unread', 'out_of_stock', 'not_shipped', 'sku_gone', 'item_gone', 'refused'], c.state), c.turn
  ), options as materialized (
    select f.* from usual cross join lateral public.purchase_options_internal(p_tenant_id) f where usual.enabled
  ), current_plan as materialized (
    select p.plan from usual cross join lateral public.purchase_plan_now_internal(p_tenant_id) p where usual.enabled
  ), planned as materialized (
    -- El precio guardado es de un paquete con IVA. Sin él tampoco se impone una decisión antigua.
    select pick.need as need_key, pick.option, pick.why
      from current_plan p cross join lateral jsonb_to_recordset(p.plan -> 'picks') pick(need text, option text, price numeric, why text)
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = split_part(pick.option,':',1) and q.sku_id = split_part(pick.option,':',2)
     where pick.price > 0 and q.state = 'ok' and q.price > 0 and q.shipping is not null
       and coalesce(q.currency,'CLP') = 'CLP' and q.read_at > clock_timestamp() - interval '7 days'
       and round(q.price * case when q.price_has_tax is false then 1.19 else 1 end) <= pick.price * 1.05
  ), skipped as materialized (
    -- Esperar sólo informa. Llevar igual devuelve la línea al cálculo normal.
    select l.need as need_key, l.why
      from current_plan p cross join lateral jsonb_to_recordset(p.plan -> 'left') l(need text, kind text, why text)
     where l.kind in ('local','not_worth','no_option')
       and not exists (select 1 from public.stock_cart_open_internal(p_tenant_id) c
                        where c.tenant_id = p_tenant_id and c.kind = 'need' and c.quantity > 0 and c.need_key = l.need)
  ), firsts as materialized (
    -- Lo que eligió una persona, lo que decidió la compra completa, y si no, la que menos pesa.
    select distinct on (o.need_key) o.*, planned.option is not null or o.said ? 'chosen' as decided, planned.why
      from options o
      left join planned on planned.need_key = o.need_key and planned.option = o.item_id || ':' || o.sku_id
     where o.trusted
     order by o.need_key, (o.said ? 'chosen') desc, planned.option is null, o.place
  ), taken as materialized (
    -- Entre todas las marcas que calzan, la mejor de una que el taller vende o aceptó. Cambia la de siempre si así se decidió,
    -- si ésa hoy no se puede comprar, o si pesa 5 % menos y se ahorran $1.000.
    select chosen.need_key, chosen.product_id, chosen.packs, chosen.units, best.item_id is not null as swapped,
           case when best.item_id is null then chosen.state else 'ok' end as state,
           case when best.item_id is null then chosen.cost else best.unit_cost end as cost,
           case when best.item_id is null then chosen.offer
                else (best.said - array['packs', 'trusted', 'refused', 'useful', 'useful_cost']) || jsonb_strip_nulls(jsonb_build_object(
                       'state', 'ok', 'why', best.why, 'paid', chosen.offer -> 'paid', 'bought_on', chosen.offer -> 'bought_on',
                       'usual', jsonb_build_object('brand', (select coalesce(brand.name, product.brand) from public.products product
                                                               left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                                                              where product.id = chosen.product_id and product.tenant_id = p_tenant_id), 'state', chosen.state, 'item_id', chosen.offer -> 'item_id', 'sku_id', chosen.offer -> 'sku_id',
                                                   'units', chosen.units, 'store', chosen.offer -> 'store', 'unit_cost', chosen.cost))) end as offer
      from chosen
      left join options mine on mine.need_key = chosen.need_key and mine.item_id = chosen.offer ->> 'item_id' and mine.sku_id = chosen.offer ->> 'sku_id'
      left join planned on planned.need_key = chosen.need_key
      left join firsts best on best.need_key = chosen.need_key
       and (best.item_id <> chosen.offer ->> 'item_id' or best.sku_id <> chosen.offer ->> 'sku_id')
       -- De la que no se alcanzó a leer no se sabe nada, y un juego no se parte.
       and chosen.state <> 'unread' and not chosen.offer ? 'share'
       and (chosen.state <> 'ok' or best.decided
            -- Si la compra completa se quedó con la de siempre, no se vuelve a discutir de a una.
            or planned.option is distinct from (chosen.offer ->> 'item_id') || ':' || (chosen.offer ->> 'sku_id')
               and best.weighed <= coalesce(mine.weighed, chosen.cost * 1.05) * 0.95
               and (coalesce((mine.said ->> 'useful_cost')::numeric, chosen.cost) - (best.said ->> 'useful_cost')::numeric) * (best.said ->> 'useful')::numeric >= 1000)
  ), better as materialized (
    select b.* from (select 1 where public.aliexpress_finds_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.aliexpress_better_internal(p_tenant_id) b
  ), shows as materialized (
    select public.aliexpress_finds_count_internal(p_tenant_id) as counts
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from shows cross join taken chosen
      join better on better.product_id = chosen.product_id and not chosen.swapped
       and not exists (select 1 from firsts f where f.need_key = chosen.need_key)
       and not exists (select 1 from skipped sk where sk.need_key = chosen.need_key)
     -- Las dos por las mismas unidades: pudieron cotizarse para cantidades distintas.
     cross join lateral (select least(chosen.packs * chosen.units, (better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)::numeric as units) same
     cross join lateral (select ceil(same.units / chosen.units) as usual, ceil(same.units / (better.other ->> 'units')::integer) as other) packs
     cross join lateral (
       select case when chosen.state = 'ok' then packs.usual * (chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric end as usual,
              packs.other * (better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other,
              packs.usual * coalesce(chosen.offer ->> 'list_cost', chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric as usual_list,
              packs.other * coalesce(better.other ->> 'list_cost', better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other_list) paid
     where chosen.state not in ('ok', 'unread') and (shows.counts or not better.other ? 'doubt')
        or (not better.other ? 'doubt' and paid.usual - paid.other >= greatest(1500, paid.usual * 0.05) and paid.other_list < paid.usual_list)
  )
  select chosen.need_key, chosen.product_id, case when sk.need_key is null then chosen.cost end,
         case when sk.need_key is not null then (chosen.offer - array['other','maybe']) || jsonb_build_object('state','skipped','why',sk.why)
              when beaten.other is null then chosen.offer
              else chosen.offer || jsonb_build_object(case when beaten.other ? 'doubt' then 'maybe' else 'other' end, beaten.other) end
    from taken chosen left join beaten using (need_key, product_id)
    left join skipped sk on sk.need_key = chosen.need_key
  union all
  -- Sin publicación habitual la opción elegida llega como alternativa ya comprobada.
  select member.need_key, member.product_id, null::numeric,
         -- Aparte, con su motivo y su publicación, para quien la quiera llevar igual.
         case when sk.need_key is not null then coalesce(best.said - array['trusted','refused','useful','useful_cost'], '{}'::jsonb) || jsonb_build_object('state','skipped','why',sk.why)
              when best.item_id is not null then jsonb_build_object('other',
                (best.said - array['trusted','refused','useful','useful_cost']) ||
                jsonb_build_object('counts',true,'fits',true,'brand',best.said -> 'brand','why',best.why))
              when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join public.stock_need_products member on member.tenant_id = p_tenant_id
    left join skipped sk on sk.need_key = member.need_key
    left join firsts best on best.need_key = member.need_key
    left join better on best.item_id is null and better.product_id = member.product_id and (shows.counts or not better.other ? 'doubt')
   where (sk.need_key is not null or best.item_id is not null or better.product_id is not null)
     and not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$function$;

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
           case when product.price > 0 and paid.cost > 0 then greatest(product.price / 1.19 / paid.cost - 1, 0) end as ratio,
           case when member.bought_on is not null or supplier.id is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'image_url', coalesce(nullif(product.image_url_optimized,''),product.image_url),
             'stock',coalesce(product.stock_quantity,product.inventory_qty,0), 'price', product.price, 'cost', costs.cost, 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name, 'ali', costs.ali, 'out_on', refused.day)) || costs.said end as buy
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
        and (member.supplier_id is not null or supplier.is_active)
      join costs on costs.product_id = member.product_id
      -- Cuánto deja se mira con lo que se pagaría hoy. «Antes» sigue siendo el de la ficha o la última compra.
     cross join lateral (select coalesce(public.aliexpress_found_cost_internal(costs.ali), costs.cost) as cost) paid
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

commit;
