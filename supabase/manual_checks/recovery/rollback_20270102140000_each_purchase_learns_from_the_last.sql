begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.aliexpress_paid_internal(p_tenant_id uuid)
returns table(bought_at timestamp, store_id text, item_id text, sku_id text, packs integer, coupon numeric, own numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with line as (
    select date_trunc('minute', o.created_text::timestamp) as bought_at, o.store_id, l.value ->> 'item_id' as item_id, l.value ->> 'sku_id' as sku_id,
           (l.value ->> 'packs')::integer as packs,
           (l.value ->> 'discount')::numeric / nullif((l.value ->> 'price')::numeric * (l.value ->> 'packs')::numeric, 0) as off
      from public.aliexpress_orders o cross join lateral jsonb_array_elements(o.lines) l
     where o.tenant_id = p_tenant_id and o.currency = 'CLP' and o.paid_text is not null and o.created_text ~ '^\d{4}-\d\d-\d\d \d\d:\d\d'
       and not public.aliexpress_order_void_internal(o)
  ), ranked as (
    select line.*, min(line.off) over (partition by line.bought_at) as low, count(*) over (partition by line.bought_at) as lines from line where line.off >= 0 and line.off < 1
  ), shared as (
    select ranked.bought_at, min(ranked.off) as coupon from ranked where ranked.lines >= 3 and ranked.off <= ranked.low + 0.002 group by ranked.bought_at having count(*) >= 2
  )
  select ranked.bought_at, ranked.store_id, ranked.item_id, ranked.sku_id, ranked.packs, round(shared.coupon, 4),
         round(greatest(1 - (1 - ranked.off) / (1 - shared.coupon), 0), 4)
    from ranked join shared using (bought_at)
$function$;

CREATE OR REPLACE FUNCTION public.purchase_options_internal(p_tenant_id uuid, p_need_key text DEFAULT NULL::text)
 RETURNS TABLE(need_key text, item_id text, sku_id text, units integer, product_id uuid, trusted boolean, unit_cost numeric, worry numeric, weighed numeric, place integer, said jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount, public.workshop_time_zone_internal(p_tenant_id) as zone
  ), rules as materialized (
    select lesson.need_key, lesson.rule, lesson.target, lesson.value
      from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and lesson.rule <> 'says'
  ), stores as materialized (
    select bought.store_id, count(*) filter (where bought.status = 'FINISH') as arrived
      from public.aliexpress_orders bought where bought.tenant_id = p_tenant_id and bought.store_id is not null group by bought.store_id
  ), ours as materialized (
    select sold.* from public.purchase_brands_sold_internal(p_tenant_id, p_need_key) sold
  ), standard as (
    select distinct on (ours.need_key) ours.need_key, ours.grade from ours where ours.grade is not null order by ours.need_key, ours.sold desc nulls last, ours.grade desc
  ), read as (
    select o.need_key, o.item_id, o.sku_id, o.units, o.product_id, o.brand, o.grade_why, o.material, o.proof, q.stock,
           -- Lo que se juzgó es lo que decía ese día: si la opción cambió, hay que mirarla de nuevo.
           case when o.shape <> public.purchase_shape_internal(q.variant, q.properties) then 'doubt' else o.fits end as fits,
           case when o.shape <> public.purchase_shape_internal(q.variant, q.properties) then 'cambió la publicación' else o.why end as why, q.title, q.variant,
           max((q.packs - 1) * o.units + 1) over (partition by o.need_key) as wanted,
           q.photo_url, q.store, q.store_id, q.rating, q.choice, q.described, coalesce(q.reviews, o.reviews) as reviews, o.sold, q.free_over, q.read_at,
           (q.read_at at time zone usual.zone)::date as read_on, q.days_min, q.days_max, coalesce(exact.grade, known.grade, o.grade, 3) as grade, standard.grade as usual_grade,
           known.need_key is not null as sells, coalesce(stores.arrived, 0) as arrived,
           public.purchase_brand_key_internal(o.brand) as brand_key,
           round(q.price * tax.times) as list_cost, round(q.price * tax.times * (1 - usual.discount)) as pack_cost,
           case when q.free_over is not null then 0 else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           ceil(coalesce(need.weekly_mean * 4.345, need.used_year / 12, 0) * 4) as season
      from usual
     cross join public.purchase_options o
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
     cross join lateral (select case when q.price_has_tax is false then 1.19 else 1 end as times) tax
      join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = o.need_key
      left join standard on standard.need_key = o.need_key
      left join ours known on known.need_key = o.need_key and known.brand_key is not distinct from public.purchase_brand_key_internal(o.brand)
      left join public.part_grades exact on exact.tenant_id = p_tenant_id and exact.product_id = o.product_id
      left join stores on stores.store_id = q.store_id
     where o.tenant_id = p_tenant_id and (p_need_key is null or o.need_key = p_need_key) and o.fits in ('yes', 'doubt') and o.sku_id <> ''
       and q.state = 'ok' and q.price > 0 and q.shipping is not null and q.read_at > clock_timestamp() - interval '7 days'
       and coalesce(q.currency, 'CLP') = 'CLP' and q.rating >= 4.5
  ), sized as (
    -- De un paquete grande cuenta lo que se alcanza a vender en cuatro meses, y lo que falta hoy.
    select read.*, pack.packs, least(pack.packs * read.units, greatest(read.season, read.wanted)) as useful
      from read cross join lateral (select ceil(read.wanted / read.units::numeric)::integer as packs) pack where coalesce(read.stock, pack.packs) >= pack.packs
  ), ruled as (
    select read.*, (read.pack_cost * read.packs + read.shipping_cost) / read.useful as useful_cost,
           round((read.pack_cost * read.packs + read.shipping_cost) / (read.packs * read.units), 2) as cost,
           public.purchase_worry_internal(read.rating, read.reviews, read.described, read.arrived, read.grade, read.usual_grade) as worry,
           exists (select 1 from rules where (rules.need_key is null or rules.need_key = read.need_key)
                      and (rules.rule = 'brand_no' and rules.target = coalesce(read.brand_key, 'sin marca') or rules.rule = 'listing_no' and rules.target = read.item_id
                           or rules.rule = 'store_no' and rules.target = read.store_id)) as refused,
           exists (select 1 from rules where rules.need_key = read.need_key and rules.rule = 'listing_yes'
                      and rules.target = read.item_id || ':' || read.sku_id) as chosen,
           exists (select 1 from rules where (rules.need_key is null or rules.need_key = read.need_key)
                      and rules.rule = 'brand_yes' and rules.target = coalesce(read.brand_key, 'sin marca')) as accepted,
           coalesce((select max(rules.value) from rules where rules.rule = 'grade_min' and (rules.need_key is null or rules.need_key = read.need_key)),
                    read.usual_grade - 0.5, 2.5) as least_grade
      from sized read
  ), weighed as (
    select ruled.*, not ruled.refused and (ruled.chosen or ruled.fits = 'yes' and (ruled.sells or ruled.accepted) and ruled.grade >= ruled.least_grade) as trusted,
           round(ruled.useful_cost * (1 + ruled.worry), 2) as weighed
      from ruled
  )
  select w.need_key, w.item_id, w.sku_id, w.units, w.product_id, w.trusted, w.cost, w.worry, w.weighed,
         (row_number() over (partition by w.need_key order by w.trusted desc, w.chosen desc, w.refused, w.fits desc, w.weighed, w.sold desc nulls last, w.item_id, w.sku_id))::integer,
         jsonb_strip_nulls(jsonb_build_object(
           'item_id', w.item_id, 'sku_id', w.sku_id, 'units', w.units, 'packs', w.packs, 'title', w.title, 'variant', w.variant, 'photo_url', w.photo_url,
           'store', w.store, 'rating', w.rating, 'reviews', w.reviews, 'sold', w.sold, 'stock', w.stock, 'pack_cost', w.pack_cost,
           'list_cost', nullif(w.list_cost, w.pack_cost), 'shipping_cost', w.shipping_cost, 'free_over', w.free_over, 'read_at', w.read_at,
           'arrives_from', w.read_on + w.days_min, 'arrives_to', w.read_on + w.days_max, 'unit_cost', w.cost,
           'brand', w.brand, 'grade', w.grade, 'grade_why', w.grade_why, 'material', w.material, 'proof', w.proof, 'product_id', w.product_id,
           'choice', nullif(w.choice, false), 'useful', w.useful, 'useful_cost', round(w.useful_cost, 2), 'arrived', nullif(w.arrived, 0), 'worry', w.worry, 'doubt', case when w.fits = 'doubt' then coalesce(w.why, 'duda') end,
           'trusted', nullif(w.trusted, false), 'refused', nullif(w.refused, false), 'chosen', nullif(w.chosen and w.trusted, false)))
    from weighed w
$function$;

create or replace function public.purchase_option_json_internal(q public.aliexpress_quotes, p_units integer, p_said jsonb, p_worry numeric, p_trusted boolean, p_likely jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  select jsonb_build_object(
    'id', q.item_id || ':' || q.sku_id, 'units', p_units, 'price', round(q.price * case when q.price_has_tax is false then 1.19 else 1 end),
    'shipping', round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end), 'free_over', q.free_over, 'choice', coalesce(q.choice, false),
    'store', q.store, 'store_id', q.store_id, 'stock', q.stock, 'brand', p_said -> 'brand', 'material', p_said -> 'material', 'title', left(q.title, 160), 'variant', q.variant,
    'rating', coalesce((p_said ->> 'rating')::numeric, q.rating, 4.6), 'reviews', coalesce((p_said ->> 'reviews')::integer, q.reviews, 0), 'sold', p_said -> 'sold',
    'described', q.described, 'arrived', coalesce((p_said ->> 'arrived')::integer, 0), 'grade', coalesce((p_said ->> 'grade')::numeric, 3),
    'grade_why', p_said -> 'grade_why', 'doubt', p_said -> 'doubt', 'worry', p_worry, 'trusted', p_trusted,
    'days', case when q.days_min is not null and q.days_max is not null then jsonb_build_array(q.days_min, q.days_max) end, 'likely', p_likely)
$function$;

create or replace function public.purchase_buyable_internal(p_tenant_id uuid, p_need_key text default null)
returns table(need_key text, item_id text, sku_id text, place integer, trusted boolean, chosen boolean, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with paid as materialized (
    select jsonb_agg(to_jsonb(p)) as lines from public.aliexpress_paid_internal(p_tenant_id) p
  )
  select o.need_key, o.item_id, o.sku_id, o.place, o.trusted, o.said ? 'chosen',
         public.purchase_option_json_internal(q, o.units, o.said, o.worry, o.trusted, public.aliexpress_likely_internal(paid.lines, q.item_id, q.store_id))
    from paid
   cross join public.purchase_options_internal(p_tenant_id, p_need_key) o
    join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
   where not o.said ? 'refused'
$function$;

CREATE OR REPLACE FUNCTION public.purchase_concept_list_internal(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with ali as materialized (
    select s.id from public.suppliers s where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), wanted as materialized (
    select every.need_key, max(every.units)::integer as units, max(every.buy::text)::jsonb as buy
      from (select 1 where public.purchase_concepts_mode_internal(p_tenant_id) <> 'off') shown
     cross join lateral (
       select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units, n.buy
         from public.stock_needs_now_internal(p_tenant_id) n
        where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0 and (n.buy ->> 'supplier_id')::uuid in (select id from ali)
       union all
       select line.need_key, line.quantity, null::jsonb
         from public.stock_cart_open_internal(p_tenant_id) line
        where line.kind in ('need', 'listing') and line.quantity > 0 and line.need_key is not null and line.supplier_id in (select id from ali)) every
     group by every.need_key
  )
  select coalesce(jsonb_agg(concept.data order by concept.place), '[]'::jsonb)
    from (
      select row_number() over (order by card.looked_at is not null, coalesce((wanted.buy ->> 'cost')::numeric, 0) * wanted.units desc, need.need_key) as place,
             jsonb_strip_nulls(jsonb_build_object(
               'need', need.need_key, 'label', need.label, 'family', need.family, 'units', wanted.units, 'per_year', round(need.used_year, 1),
               'count', case when need.need_key ~ '^(pastillas|patines|missinglink):' then 'par'
                             when need.need_key ~ '^(patines|punos|pedales)' then 'par'
                             when coalesce((wanted.buy #>> '{ali,share}')::numeric, 1) < 1 then 'juego'
                             when need.by_eye and coalesce((wanted.buy ->> 'contents')::integer, 1) > 1 then 'caja de ' || (wanted.buy ->> 'contents')
                             else 'unidad' end,
               'facts', fit.data -> 'facts', 'differs', fit.data -> 'differs',
               'sells', (select jsonb_agg(row.data) from (
                           select jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'brand', coalesce(brand.name, product.brand),
                                    'price', product.price, 'cost', nullif(round(coalesce(member.price_net, member.bought_cost, product.cost)), 0),
                                    'sold_year', member.sold_year, 'grade', coalesce(own.grade, shared.grade))) as data
                             from public.stock_need_products member
                             join public.products product on product.id = member.product_id and product.tenant_id = p_tenant_id and product.is_active
                             left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                             left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
                             left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id
                               and shared.kind = split_part(need.need_key, ':', 1)
                            where member.tenant_id = p_tenant_id and member.need_key = need.need_key
                            order by member.sold_year desc nulls last, member.bought_on desc nulls last, product.name limit 10) row),
               'usual', (select jsonb_build_object('item_id', q.item_id, 'title', q.title, 'variant', q.variant)
                           from public.aliexpress_quotes q
                          where q.tenant_id = p_tenant_id and q.item_id = wanted.buy #>> '{ali,item_id}' and q.sku_id = wanted.buy #>> '{ali,sku_id}'),
               'known', (select jsonb_agg(distinct jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id, 'units', v.units))
                           from public.aliexpress_variants_internal(p_tenant_id) v where v.need_key = need.need_key and not v.pack_in_doubt),
               'photo', coalesce(wanted.buy #>> '{ali,photo_url}', wanted.buy ->> 'image_url'),
               'card', case when cardinality(card.words) > 0 then jsonb_build_object('words', card.words, 'must', card.must, 'proof', card.proof, 'avoid', card.avoid) end,
               'lessons', (select jsonb_agg(lesson.says order by lesson.created_at)
                             from public.purchase_lessons lesson
                            where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and (lesson.need_key is null or lesson.need_key = need.need_key)),
               'judged', (select jsonb_agg(distinct jsonb_build_object('item_id', o.item_id, 'seen', o.seen))
                            from public.purchase_options o where o.tenant_id = p_tenant_id and o.need_key = need.need_key))) as data
        from wanted
        join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = wanted.need_key
        left join public.purchase_cards card on card.tenant_id = p_tenant_id and card.need_key = need.need_key
       cross join lateral (select public.stock_need_fit_internal(p_tenant_id, need.need_key) as data) fit
       where card.looked_at is null
          or card.looked_at < clock_timestamp() - interval '7 days'
          or card.looked_at < clock_timestamp() - interval '20 hours'
             and (card.error is not null
                  or exists (select 1 from public.purchase_lessons lesson
                              where lesson.tenant_id = p_tenant_id and lesson.need_key = need.need_key
                                and greatest(lesson.created_at, lesson.retired_at) > card.looked_at))
       order by place limit 3) concept
   where concept.place <= (select public.purchase_concept_room_internal(p_tenant_id))
$function$;

create or replace function public.purchase_brief_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with shop as materialized (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), ali as materialized (
    select s.id from public.suppliers s where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), needs as materialized (
    select n.* from public.stock_needs_now_internal(p_tenant_id) n
  ), orders as materialized (
    select o.needs, o.apart, o.listed
      from public.stock_orders_internal(p_tenant_id, (select jsonb_agg(to_jsonb(needs)) from needs), p_now) o where o.supplier_id in (select ali.id from ali)
  ), picked as materialized (
    -- Lo que una persona puso a mano va tal cual: no se cambia, pero cuenta para el cupón.
    select distinct line.need_key from public.stock_cart_open_internal(p_tenant_id) line where line.kind in ('listing', 'product') and line.quantity > 0 and line.need_key is not null
  ), goes as materialized (
    select n.need_key, n.label, n.by_eye, n.per_month / each.contents as per_month, each.contents, n.used_year, n.have, n.coming + n.on_site as coming, n.loses, n.buy, line.units,
           coalesce(public.stock_need_order_list_internal(n.buy, line.units), 0) * 1.19 as listed,
           coalesce(n.buy #> '{ali,usual}', n.buy -> 'ali') as usual
      from (select said.value ->> 'key' as key, max((said.value ->> 'suggest')::integer) as units
              from orders cross join lateral jsonb_array_elements(coalesce(orders.needs, '[]'::jsonb) || coalesce(orders.apart, '[]'::jsonb)) said group by 1) line
      join needs n on n.need_key = line.key
     -- Lo que se cuenta a ojo se compra por cajas: lo que sale al mes, también en cajas.
     cross join lateral (select case when n.by_eye then greatest(coalesce((n.buy ->> 'contents')::numeric, 1), 1) else 1 end as contents) each
     where line.units > 0 and n.need_key not in (select picked.need_key from picked)
  ), paid as materialized (
    select p.* from public.aliexpress_paid_internal(p_tenant_id) p
  ), options as materialized (
    select o.need_key, o.item_id, o.sku_id, o.place, o.trusted, o.chosen, o.data from public.purchase_buyable_internal(p_tenant_id) o
    union all
    -- La de siempre, aunque nadie la haya juzgado: el taller ya la compra.
    select goes.need_key, q.item_id, q.sku_id, 0, true, false,
           public.purchase_option_json_internal(q, (goes.usual ->> 'units')::integer, '{}'::jsonb, 0, true,
             public.aliexpress_likely_internal((select jsonb_agg(to_jsonb(paid)) from paid), q.item_id, q.store_id))
      from goes
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = goes.usual ->> 'item_id' and q.sku_id = goes.usual ->> 'sku_id'
     where goes.usual ->> 'state' = 'ok' and goes.usual ? 'units' and not goes.usual ? 'share' and q.price > 0 and q.shipping is not null
       and not exists (select 1 from public.purchase_options o where o.tenant_id = p_tenant_id and o.need_key = goes.need_key and o.item_id = q.item_id and o.sku_id = q.sku_id)
  ), sales as materialized (
    select s.* from public.aliexpress_sales s, shop where s.country = 'CL' and s.ends_on >= shop.today
  ), coupons as materialized (
    -- De una fecha que viene se suponen los últimos códigos que se vieron.
    select s.coupons from public.aliexpress_sales s, shop where s.country = 'CL' and s.coupons <> '[]'::jsonb and s.starts_on <= shop.today order by s.starts_on desc limit 1
  ), dates as (
    select sales.starts_on <= shop.today as open, sales.starts_on,
           jsonb_build_object('name', sales.name, 'starts_on', sales.starts_on, 'ends_on', sales.ends_on, 'expected', sales.state = 'expected',
                              'coupons', coalesce(nullif(sales.coupons, '[]'::jsonb), case when sales.starts_on > shop.today then (select coupons.coupons from coupons) end, '[]'::jsonb)) as said
      from sales cross join shop
  )
  select jsonb_build_object(
    'today', (select shop.today from shop), 'tax', 1.19, 'budget', public.purchase_month_internal(p_tenant_id, p_now) -> 'left',
    'campaign', (select dates.said from dates where dates.open order by dates.starts_on limit 1),
    'next', (select dates.said from dates where not dates.open order by dates.starts_on limit 1),
    'lessons', coalesce((select jsonb_agg(lesson.says order by lesson.created_at) from public.purchase_lessons lesson
                          where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and lesson.need_key is null), '[]'::jsonb),
    'paid', coalesce((select jsonb_agg(jsonb_build_object('way', way.name, 'lines', way.lines, 'off', way.off) order by way.turn, way.name)
                        from (select 1 as turn, case least(paid.packs, 3) when 1 then 'de a 1' when 2 then 'de a 2' else 'de a 3 o más' end as name, count(*) as lines, round(avg(paid.own), 3) as off
                                from paid group by least(paid.packs, 3)
                              union all
                              select 2, 'tienda ' || store.name, count(*), round(avg(paid.own), 3)
                                from paid join lateral (select max(o.store) as name from public.aliexpress_orders o where o.tenant_id = p_tenant_id and o.store_id = paid.store_id) store on true
                               group by store.name having count(*) >= 2) way), '[]'::jsonb),
    'needs', coalesce((
      select jsonb_agg(jsonb_build_object(
               'need', goes.need_key, 'label', goes.label,
               'count', case when goes.contents > 1 then 'caja de ' || goes.contents::integer
                             when goes.need_key ~ '^(pastillas|patines|missinglink|punos|pedales)' then 'par' else 'unidad' end,
               'wanted', goes.units, 'monthly', round(coalesce(goes.per_month, 0), 3), 'have', goes.have, 'coming', goes.coming, 'must', false,
               'loses', round(coalesce(goes.loses, 0) * coalesce(nullif(goes.listed / 1.19 / goes.units, 0), cheap.price / 1.19, 0)),
               'sells', coalesce((select jsonb_agg(row.data) from (
                          select jsonb_build_object('name', product.name, 'brand', coalesce(brand.name, product.brand), 'price', product.price,
                                                    'sold_year', member.sold_year, 'grade', coalesce(own.grade, shared.grade)) as data
                            from public.stock_need_products member
                            join public.products product on product.id = member.product_id and product.tenant_id = p_tenant_id and product.is_active
                            left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                            left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
                            left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id and shared.kind = split_part(goes.need_key, ':', 1)
                           where member.tenant_id = p_tenant_id and member.need_key = goes.need_key
                           order by member.sold_year desc nulls last, product.name limit 6) row), '[]'::jsonb),
               'local', (select jsonb_build_object('supplier', supplier.name, 'cost', round(coalesce(member.price_net, member.bought_cost)
                                  * case when public.supplier_no_tax_internal(p_tenant_id, supplier.id) then 1 else 1.19 end), 'on', coalesce(member.price_on, member.bought_on))
                           from public.stock_need_products member
                           join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = p_tenant_id and supplier.is_active
                          where member.tenant_id = p_tenant_id and member.need_key = goes.need_key and member.supplier_id not in (select ali.id from ali)
                            and coalesce(member.price_net, member.bought_cost) > 0 and coalesce(member.price_on, member.bought_on) > current_date - 540
                          order by coalesce(member.price_net, member.bought_cost) limit 1),
               'card', (select jsonb_build_object('must', card.must, 'avoid', card.avoid, 'words', card.words) from public.purchase_cards card
                         where card.tenant_id = p_tenant_id and card.need_key = goes.need_key and cardinality(card.words) > 0),
               'lessons', coalesce((select jsonb_agg(lesson.says order by lesson.created_at) from public.purchase_lessons lesson
                                     where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and lesson.need_key = goes.need_key), '[]'::jsonb),
               'options', coalesce(able.list, '[]'::jsonb))
             order by goes.listed desc, goes.need_key)
        from goes
       left join lateral (select min((o.data ->> 'price')::numeric / (o.data ->> 'units')::integer) as price from options o where o.need_key = goes.need_key and o.trusted) cheap on true
       left join lateral (
         select jsonb_agg(o.data || jsonb_build_object('usual', o.item_id = goes.usual ->> 'item_id' and o.sku_id = goes.usual ->> 'sku_id')
                          order by o.trusted desc, o.place) as list
           from (select every.* from options every where every.need_key = goes.need_key
                  -- Una elegida por una persona es la única que puede entrar sola.
                  and not (every.trusted and not every.chosen and exists (select 1 from options c where c.need_key = goes.need_key and c.chosen))
                  order by every.trusted desc, every.place limit 12) o) able on true), '[]'::jsonb)
      || coalesce((
      select jsonb_build_array(jsonb_build_object(
               'need', 'fijo', 'label', 'Lo demás del carro, que no se cambia', 'count', 'unidad', 'wanted', 1, 'monthly', 0, 'have', 0, 'coming', 0, 'must', true, 'loses', 0,
               'sells', '[]'::jsonb, 'local', null, 'card', null, 'lessons', '[]'::jsonb,
               'options', jsonb_build_array(jsonb_build_object('id', 'fijo:0', 'units', 1, 'price', rest.amount, 'shipping', 0, 'free_over', null, 'choice', false, 'store', null,
                 'store_id', null, 'stock', 1, 'brand', null, 'material', null, 'title', 'Lo que se eligió a mano y lo de los trabajos', 'variant', null, 'rating', 5, 'reviews', 0,
                 'sold', null, 'described', null, 'arrived', 0, 'grade', 3, 'grade_why', null, 'worry', 0, 'trusted', true, 'usual', true, 'days', null, 'likely', '[0, 0, 0]'::jsonb))))
        from (select round(coalesce((select sum(orders.listed) from orders), 0)
                           - coalesce((select sum(goes.listed) from goes where public.aliexpress_buyable_internal(goes.buy, goes.units)), 0)) as amount) rest
       where rest.amount > 50), '[]'::jsonb))
$function$;

create or replace function public.ask_purchase_plan_internal(p_tenant_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_ticket text := encode(extensions.gen_random_bytes(32), 'hex');
  v_basis text;
begin
  if public.purchase_concepts_mode_internal(p_tenant_id) = 'off'
     or not exists (select 1 from public.aliexpress_connections connection
                     where connection.tenant_id = p_tenant_id and connection.access_until > clock_timestamp())
     or (select count(*) from public.aliexpress_plans plan where plan.tenant_id = p_tenant_id and plan.made_at > clock_timestamp() - interval '20 hours') >= 2
     or (select least((month.facts #>> '{workspaceCap,remainingMicrousd}')::bigint, (month.facts ->> 'remainingMicrousd')::bigint)
           from (select private.ai_credit_standing(p_tenant_id) as facts) month) < 5000000 then
    return false;
  end if;
  -- Si falta lo mismo, gana la misma y nadie dijo nada nuevo, el plan sigue siendo ése: se renueva sin preguntar de nuevo.
  select md5(coalesce((select sale.name from public.aliexpress_sale_internal((clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date) sale), '')
             || coalesce(string_agg(concat_ws(' ', n.need_key, n.suggest, best.item_id, best.sku_id, round(ln(best.unit_cost) * 20)), ',' order by n.need_key), '')
             || coalesce((select max(greatest(lesson.created_at, lesson.retired_at))::text from public.purchase_lessons lesson
                           where lesson.tenant_id = p_tenant_id and lesson.source = 'team'), ''))
    into v_basis
    from public.stock_needs_now_internal(p_tenant_id) n
    join public.suppliers s on s.id = (n.buy ->> 'supplier_id')::uuid and s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)
    left join public.purchase_options_internal(p_tenant_id) best on best.need_key = n.need_key and best.place = 1
   where n.suggest > 0;
  update public.aliexpress_plans plan set checked_at = clock_timestamp()
   where plan.id = (select last.id from public.aliexpress_plans last where last.tenant_id = p_tenant_id order by last.made_at desc limit 1)
     and plan.basis = v_basis and (plan.plan ->> 'reviewed')::boolean and plan.made_at > clock_timestamp() - interval '6 days';
  if found then
    return false;
  end if;
  update public.aliexpress_reads reading
     set plan_basis = v_basis, plan_asked_at = clock_timestamp(), plan_ticket_hash = encode(extensions.digest(v_ticket, 'sha256'), 'hex'),
         plan_ticket_until = clock_timestamp() + interval '5 minutes', plan_run_id = null
   where reading.tenant_id = p_tenant_id
     and (coalesce(reading.plan_asked_at, '-infinity') < clock_timestamp() - interval '4 minutes' or reading.plan_finished_at >= reading.plan_asked_at);
  if not found then
    return false;
  end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/purchase-buyer',
    headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
    body := jsonb_build_object('tenant_id', p_tenant_id, 'ticket', v_ticket),
    timeout_milliseconds := 150000);
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.purchase_card_v1(p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  t uuid := public.stock_team_tenant_internal();
  card jsonb;
begin
  select jsonb_build_object(
    'key', need.need_key, 'label', need.label, 'mode', public.purchase_concepts_mode_internal(t),
    'words', to_jsonb(coalesce(written.words, '{}')), 'must', coalesce(written.must, '[]'::jsonb), 'proof', to_jsonb(coalesce(written.proof, '{}')),
    'avoid', coalesce(written.avoid, '[]'::jsonb), 'looked_at', written.looked_at, 'looked', coalesce(written.looked, 0),
    'options', coalesce((select jsonb_agg(o.said || jsonb_build_object('weighed', o.weighed, 'place', o.place) order by o.place)
                           from public.purchase_options_internal(t, p_key) o where o.place <= 12), '[]'::jsonb),
    'sold', (select jsonb_agg(jsonb_build_object('brand', b.name, 'units', b.units) order by b.units desc, b.name)
               from (select coalesce(brand.name, product.brand, 'Sin marca') as name, sum(member.sold_year) as units
                       from public.stock_need_products member
                       join public.products product on product.id = member.product_id and product.tenant_id = t
                       left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = t or brand.tenant_id is null)
                      where member.tenant_id = t and member.need_key = p_key and member.sold_year > 0 group by 1 order by 2 desc limit 3) b),
    'paid', (select jsonb_agg(jsonb_build_object('packs', p.packs, 'lines', p.lines, 'off', p.off) order by p.packs)
               from (select least(paid.packs, 3) as packs, count(*) as lines, round(avg(paid.own), 3) as off
                       from public.aliexpress_paid_internal(t) paid group by 1) p),
    'refused', (select count(distinct o.item_id) from public.purchase_options o where o.tenant_id = t and o.need_key = p_key and o.fits = 'no'),
    'lessons', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', lesson.id, 'rule', lesson.rule, 'target', lesson.target, 'says', lesson.says,
                                            'source', lesson.source, 'on', lesson.created_at, 'everywhere', nullif(lesson.need_key is null, false),
                                            'by', nullif(btrim(person.first_name), ''))) order by lesson.created_at desc)
                           from public.purchase_lessons lesson
                           left join public.user_profiles profile on profile.user_id = lesson.actor and profile.tenant_id = t
                           left join public.employees person on person.id = profile.employee_id and person.tenant_id = t
                          where lesson.tenant_id = t and lesson.retired_at is null and (lesson.need_key = p_key or lesson.need_key is null)), '[]'::jsonb))
    into card
    from public.stock_needs need
    left join public.purchase_cards written on written.tenant_id = t and written.need_key = need.need_key
   where need.tenant_id = t and need.need_key = p_key;
  if card is null then raise exception 'stock_need_unknown' using errcode = '22023'; end if;
  return card;
end
$function$;

create or replace function public.redeem_purchase_plan(p_tenant_id uuid, p_ticket text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_run uuid := gen_random_uuid();
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_reads reading
     set plan_ticket_hash = null, plan_ticket_until = null, plan_run_id = v_run
   where reading.tenant_id = p_tenant_id and reading.plan_ticket_until > clock_timestamp()
     and reading.plan_ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex');
  if not found then
    return null;
  end if;
  return jsonb_build_object('run', v_run, 'country', 'CL', 'currency', 'CLP', 'language', 'es_ES', 'brief', public.purchase_brief_internal(p_tenant_id));
end;
$function$;

create or replace function public.keep_purchase_options(p_tenant_id uuid, p_run uuid, p_need_key text, p_options jsonb, p_quotes jsonb, p_model text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading where reading.tenant_id = p_tenant_id and reading.plan_run_id = p_run for update;
  if not found or not exists (select 1 from public.stock_needs need where need.tenant_id = p_tenant_id and need.need_key = p_need_key) then
    return null;
  end if;
  perform public.keep_purchase_options_internal(p_tenant_id, p_need_key, p_options, p_quotes, p_model);
  -- Cómo queda cada una: si puede entrar sola lo dice la base, no quien la encontró.
  return coalesce((select jsonb_agg(o.data order by o.place) from public.purchase_buyable_internal(p_tenant_id, p_need_key) o
                    where o.item_id in (select fresh.item_id from jsonb_to_recordset(coalesce(p_options, '[]'::jsonb)) as fresh(item_id text))), '[]'::jsonb);
end;
$function$;

create or replace function public.save_purchase_plan(p_tenant_id uuid, p_run uuid, p_plan jsonb, p_model text, p_error text)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_plan uuid;
  v_basis text;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  select reading.plan_basis into v_basis from public.aliexpress_reads reading where reading.tenant_id = p_tenant_id and reading.plan_run_id = p_run for update;
  if not found then
    return false;
  end if;
  if jsonb_typeof(p_plan -> 'picks') = 'array' then
    insert into public.aliexpress_plans (tenant_id, plan, model, basis) values (p_tenant_id, p_plan, left(p_model, 80), v_basis) returning id into v_plan;
    insert into public.purchase_lessons (tenant_id, need_key, rule, says, source, basis)
    select p_tenant_id, need.need_key, 'says', left(btrim(said.says), 160), 'claude', jsonb_build_object('plan', v_plan)
      from jsonb_to_recordset(case when jsonb_typeof(p_plan -> 'learned') = 'array' then p_plan -> 'learned' else '[]'::jsonb end) as said(need text, says text)
      left join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = said.need
     where nullif(btrim(said.says), '') is not null and (said.need is null or need.need_key is not null)
       and not exists (select 1 from public.purchase_lessons known where known.tenant_id = p_tenant_id and known.need_key is not distinct from need.need_key
                          and lower(known.says) = lower(left(btrim(said.says), 160)))
     limit 3;
    -- De las que anotó Claude viven cinco por cosa: una vieja que sigue siendo cierta la vuelve a decir.
    update public.purchase_lessons old set retired_at = clock_timestamp()
      from (select lesson.id, row_number() over (partition by lesson.need_key order by lesson.created_at desc) as place from public.purchase_lessons lesson
             where lesson.tenant_id = p_tenant_id and lesson.source = 'claude' and lesson.retired_at is null) ranked
     where old.id = ranked.id and ranked.place > 5;
  end if;
  update public.aliexpress_reads reading set plan_finished_at = clock_timestamp(), plan_run_id = null, plan_error = left(p_error, 120) where reading.tenant_id = p_tenant_id;
  return true;
end;
$function$;

create or replace function public.keep_aliexpress_quotes_internal(p_tenant_id uuid, p_quotes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  insert into public.aliexpress_quotes as quote (
    tenant_id, item_id, sku_id, packs, state, title, variant, photo_url, store, store_id, rating, sold, currency, price, list_price,
    price_has_tax, stock, max_per_order, sku_attr, shipping, shipping_has_tax, shipping_code, shipping_name, free_over,
    days_min, days_max, properties, others, failed_at, error, reviews, choice, described, ships)
  select p_tenant_id, q.item_id, q.sku_id, q.packs, q.state, left(q.title, 500), left(q.variant, 300), left(q.photo_url, 1000),
         left(q.store, 200), left(q.store_id, 40), q.rating, left(q.sold, 40), q.currency, q.price, q.list_price,
         q.price_has_tax, q.stock, q.max_per_order, left(q.sku_attr, 500), q.shipping, q.shipping_has_tax, left(q.shipping_code, 120),
         left(q.shipping_name, 200), q.free_over, q.days_min, q.days_max, coalesce(q.properties, '{}'::jsonb), coalesce(q.others, '[]'::jsonb),
         case when q.error is not null then clock_timestamp() end, left(q.error, 120), q.reviews, q.choice, q.described, q.ships
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(
      item_id text, sku_id text, packs integer, state text, title text, variant text, photo_url text, store text, store_id text,
      rating numeric, sold text, currency text, price numeric, list_price numeric, price_has_tax boolean, stock integer,
      max_per_order integer, sku_attr text, shipping numeric, shipping_has_tax boolean, shipping_code text, shipping_name text,
      free_over numeric, days_min integer, days_max integer, properties jsonb, others jsonb, error text, reviews integer, choice boolean, described numeric,
      ships numeric)
   where q.state is not null
  on conflict (tenant_id, item_id, sku_id) do update
     set packs = excluded.packs, state = excluded.state, read_at = clock_timestamp(), title = coalesce(excluded.title, quote.title),
         variant = coalesce(excluded.variant, quote.variant), photo_url = coalesce(excluded.photo_url, quote.photo_url),
         store = coalesce(excluded.store, quote.store), store_id = coalesce(excluded.store_id, quote.store_id),
         rating = excluded.rating, sold = excluded.sold, currency = excluded.currency, price = excluded.price,
         list_price = excluded.list_price, price_has_tax = excluded.price_has_tax, stock = excluded.stock,
         max_per_order = excluded.max_per_order, sku_attr = excluded.sku_attr,
         (shipping, shipping_has_tax, shipping_code, shipping_name, free_over, days_min, days_max) = (
           select case when keep then quote.shipping else excluded.shipping end,
                  case when keep then quote.shipping_has_tax else excluded.shipping_has_tax end,
                  case when keep then quote.shipping_code else excluded.shipping_code end,
                  case when keep then quote.shipping_name else excluded.shipping_name end,
                  case when keep then quote.free_over else excluded.free_over end,
                  case when keep then quote.days_min else excluded.days_min end,
                  case when keep then quote.days_max else excluded.days_max end
             from (select excluded.shipping is null and (excluded.error is not null or excluded.state = 'ok') and quote.currency is not distinct from excluded.currency
                         and (quote.packs = excluded.packs or quote.free_over is not null) as keep) same),
         properties = excluded.properties, others = excluded.others, failed_at = excluded.failed_at, error = excluded.error,
         reviews = coalesce(excluded.reviews, quote.reviews), choice = coalesce(excluded.choice, quote.choice),
         described = coalesce(excluded.described, quote.described), ships = coalesce(excluded.ships, quote.ships);
  update public.aliexpress_quotes quote
     set failed_at = clock_timestamp(), error = left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(item_id text, sku_id text, state text, error text)
   where quote.tenant_id = p_tenant_id and quote.item_id = q.item_id and quote.sku_id = q.sku_id and q.state is null;
end;
$function$;

create or replace function public.purchase_brands_sold_internal(p_tenant_id uuid, p_need_key text default null)
returns table(need_key text, brand_key text, grade numeric, sold numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select member.need_key, public.purchase_brand_key_internal(coalesce(brand.name, product.brand)), coalesce(max(shared.grade), min(own.grade)), sum(member.sold_year)
    from public.stock_need_products member
    join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id and product.is_active
    left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
    left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
    left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id and shared.kind = split_part(member.need_key, ':', 1)
   where member.tenant_id = p_tenant_id and (p_need_key is null or member.need_key = p_need_key)
   group by 1, 2
$function$;

CREATE OR REPLACE FUNCTION public.purchase_option_say_v1(p_key text, p_item_id text, p_sku_id text, p_rule text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  t uuid := public.stock_team_tenant_internal();
  v_option public.purchase_options;
  v_store text;
  v_store_id text;
  v_target text;
  v_says text;
begin
  if p_rule not in ('brand_yes', 'brand_no', 'listing_yes', 'listing_no', 'store_no') then
    raise exception 'purchase_lesson_invalid' using errcode = '22023';
  end if;
  select o.* into v_option from public.purchase_options o
   where o.tenant_id = t and o.need_key = p_key and o.item_id = p_item_id and o.sku_id = p_sku_id;
  if not found then raise exception 'purchase_option_unknown' using errcode = '22023'; end if;
  select q.store, q.store_id into v_store, v_store_id from public.aliexpress_quotes q
   where q.tenant_id = t and q.item_id = p_item_id and q.sku_id = p_sku_id;
  v_target := case p_rule when 'listing_yes' then p_item_id || ':' || p_sku_id when 'listing_no' then p_item_id when 'store_no' then v_store_id
                else coalesce(public.purchase_brand_key_internal(v_option.brand), 'sin marca') end;
  if v_target is null then raise exception 'purchase_option_unknown' using errcode = '22023'; end if;
  v_says := case p_rule when 'brand_yes' then 'Sirve ' || coalesce(v_option.brand, 'sin marca') when 'brand_no' then 'No comprar ' || coalesce(v_option.brand, 'sin marca')
              when 'store_no' then 'No comprarle a ' || coalesce(v_store, 'esa tienda')
              when 'listing_yes' then 'Se usa ' || coalesce(v_option.brand, 'sin marca') || case when v_option.units > 1 then ', de a ' || v_option.units else '' end
              else 'No calza ' || coalesce(v_option.brand, 'esa publicación') end;
  update public.purchase_lessons lesson set retired_at = clock_timestamp(), retired_by = auth.uid()
   where lesson.tenant_id = t and lesson.retired_at is null and lesson.need_key = p_key and lesson.target = v_target
     and lesson.rule = case p_rule when 'brand_yes' then 'brand_no' when 'brand_no' then 'brand_yes' end;
  -- Una sola elegida por concepto, y nunca una rechazada.
  update public.purchase_lessons lesson set retired_at = clock_timestamp(), retired_by = auth.uid()
   where lesson.tenant_id = t and lesson.retired_at is null and lesson.need_key = p_key
     and (p_rule = 'listing_yes' and (lesson.rule = 'listing_yes' and lesson.target <> v_target or lesson.rule = 'listing_no' and lesson.target = p_item_id)
          or p_rule = 'listing_no' and lesson.rule = 'listing_yes' and split_part(lesson.target, ':', 1) = p_item_id);
  insert into public.purchase_lessons (tenant_id, need_key, rule, target, says, actor, basis)
  values (t, p_key, p_rule, v_target, left(v_says, 300), auth.uid(), jsonb_strip_nulls(jsonb_build_object('item_id', p_item_id, 'sku_id', p_sku_id)))
  on conflict do nothing;
  return public.purchase_card_v1(p_key);
end
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_reading_list_internal(p_tenant_id uuid, p_orders_only boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with wanted as (
    select every.need_key, max(every.units) as units, max(every.proposed) as proposed
      from (select 1 where not coalesce(p_orders_only, false)) whole
      cross join lateral (
        select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units,
               (n.buy #>> '{ali,item_id}') || ' ' || (n.buy #>> '{ali,sku_id}') as proposed
          from public.stock_needs_now_internal(p_tenant_id) n
        union all
        select line.need_key, line.quantity, null
          from public.stock_cart_open_internal(p_tenant_id) line
          join public.suppliers s on s.id = line.supplier_id and s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)
         where line.kind = 'need' and line.quantity > 0) every
     group by every.need_key
    having max(every.units) > 0
  ), variants as (
    select v.item_id, v.sku_id, max(least(greatest(ceil(v.wanted / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from (select known.item_id, known.sku_id, known.units, known.wanted, known.turn
              from (select v.item_id, v.sku_id, v.units, w.units as wanted,
                           (row_number() over (partition by v.need_key
                                               order by coalesce(q.state = 'item_gone', false), (v.item_id || ' ' || v.sku_id) is distinct from w.proposed, v.turn))::integer as turn
                      from wanted w
                      join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id) known
             where known.turn <= 3
            union all
            -- Lo que alguien eligió de una publicación, aunque nunca se haya comprado.
            select chosen.item_id, chosen.sku_id, chosen.units, chosen.quantity, 0
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen
             where chosen.sku_id is not null
            union all
            -- De lo mismo en otras tiendas, las cuatro que salen menos. De lo dudoso, lo que alguien puede mirar.
            select found.item_id, found.sku_id, found.units, found.wanted, case when found.alone and found.place = 1 then 1 else 4 end
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           not exists (select 1 from public.aliexpress_variants_internal(p_tenant_id) v where v.product_id = f.product_id) as alone,
                           row_number() over (partition by f.product_id
                                              order by f.stands desc, q.price * ceil(w.units / f.units::numeric) nulls last, f.judged_at desc, f.item_id, f.sku_id) as place
                      from wanted w
                      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.need_key = w.need_key
                      join public.aliexpress_finds f on f.tenant_id = p_tenant_id and f.product_id = member.product_id and f.confirmed is null
                       and f.verdict in ('same', 'unsure')
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
                     where public.aliexpress_finds_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') <> 'item_gone'
                       and (f.stands or q.item_id is not null and not exists (
                              select 1 from public.aliexpress_finds sure where sure.tenant_id = p_tenant_id and sure.product_id = f.product_id and sure.stands))) found
             where found.place <= 4
            union all
            -- De las que calzan en cada concepto, seis: primero las que pueden entrar solas, y de ésas las que salen menos.
            select fit.item_id, fit.sku_id, fit.units, fit.wanted, 3
              from (select o.item_id, o.sku_id, o.units, w.units as wanted,
                           row_number() over (partition by o.need_key order by exists (
                                     select 1 from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and lesson.need_key = o.need_key
                                        and lesson.retired_at is null and lesson.rule = 'listing_yes' and lesson.target = o.item_id || ':' || o.sku_id) desc,
                                   sold.need_key is not null or exists (
                                     select 1 from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and (lesson.need_key is null or lesson.need_key = o.need_key)
                                        and lesson.retired_at is null and lesson.rule = 'brand_yes' and lesson.target = coalesce(public.purchase_brand_key_internal(o.brand), 'sin marca')) desc,
                                   o.fits desc, q.price * ceil(w.units / o.units::numeric)
                                              / (ceil(w.units / o.units::numeric) * o.units) nulls last, o.item_id, o.sku_id) as place
                      from wanted w
                      join public.purchase_options o on o.tenant_id = p_tenant_id and o.need_key = w.need_key and o.fits in ('yes', 'doubt') and o.sku_id <> ''
                      left join public.purchase_brands_sold_internal(p_tenant_id) sold on sold.need_key = o.need_key and sold.brand_key is not distinct from public.purchase_brand_key_internal(o.brand)
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
                     where public.purchase_concepts_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') not in ('item_gone', 'not_shipped')) fit
             where fit.place <= 6
            union all
            -- Lo que un cliente pidió cotizar en la web: lo ya comprado y lo mismo en otras tiendas.
            select own.item_id, own.sku_id, own.units, asked.units, 1
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.aliexpress_asked_on_web_internal(p_tenant_id) asked
              cross join lateral public.aliexpress_same_thing_internal(p_tenant_id, asked.product_id) own) v
     group by v.item_id, v.sku_id
  ), numbers as (
    select number as order_id
      from public.purchase_invoices invoice
      cross join lateral public.aliexpress_invoice_numbers_internal(invoice.items) number
     where invoice.tenant_id = p_tenant_id and invoice.status <> 'cancelled' and invoice.date > now() - interval '200 days'
    union
    select line.paid_order_ref from public.stock_cart_lines line
     where line.tenant_id = p_tenant_id and line.paid_order_ref is not null and line.ordered_on > current_date - 200
    union
    -- El que nunca se pudo leer se deja a los dos días.
    select known.order_id from public.aliexpress_orders known
     where known.tenant_id = p_tenant_id and known.noted_at > now() - interval '200 days'
       and (known.read_at is not null or known.noted_at > now() - interval '2 days')
  ), pending as (
    select numbers.order_id, known.read_at, known.created_text, known.family_at, known.lines
      from numbers
      left join public.aliexpress_orders known on known.tenant_id = p_tenant_id and known.order_id = numbers.order_id
     where numbers.order_id ~ '^\d{10,24}$'
       and (coalesce(known.status, '') not in ('FINISH', 'IN_CANCEL') or known.family_at is null)
     order by numbers.order_id desc
     limit 60
  )
  select jsonb_build_object(
    'variants', coalesce((select jsonb_agg(jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id, 'packs', v.packs)
                                           order by v.turn, v.item_id, v.sku_id)
                            from (select * from variants order by turn, item_id, sku_id limit 80) v), '[]'::jsonb),
    -- Lo recién elegido, por el código de sus propiedades: al leerlo se sabe su número.
    'chosen', coalesce((select jsonb_agg(jsonb_build_object('item_id', chosen.item_id, 'props', chosen.props,
                                                          'packs', greatest(ceil(chosen.quantity / chosen.units::numeric), 1)::integer) order by chosen.item_id, chosen.props)
                           from (select 1 where not coalesce(p_orders_only, false)) whole
                           cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen where chosen.sku_id is null), '[]'::jsonb),
    'orders', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending), '[]'::jsonb),
    'fresh', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending
                        where pending.read_at is null or not coalesce(pending.lines -> 0 ? 'title', false)), '[]'::jsonb),
    'around', coalesce((select jsonb_agg(seed.order_id order by seed.order_id desc)
                          from (select distinct on (coalesce(pending.created_text, pending.order_id)) pending.order_id
                                  from pending
                                 where pending.family_at is null
                                 order by coalesce(pending.created_text, pending.order_id), pending.order_id) seed), '[]'::jsonb));
$function$;

CREATE OR REPLACE FUNCTION public.note_aliexpress_checkout_v1(p_items jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  t uuid := public.stock_team_tenant_internal();
  v_noted integer;
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 100 then
    raise exception 'aliexpress_checkout_invalid' using errcode = '22023';
  end if;
  insert into public.aliexpress_item_names as known (tenant_id, item_id, sku_id, name, units, parts, sure, tries, model, read_at)
  select t, said.item_id, said.sku_id, left(coalesce(nullif(btrim(product.website_name), ''), product.name), 120), said.units,
         jsonb_build_array(jsonb_build_object('product', product.id, 'units', said.units)), true, 0, 'carro del ERP', clock_timestamp()
    from (
      select public.stock_cart_item_internal(x.item_id) as item_id, x.sku_id, min(x.product_id::text)::uuid as product_id, min(x.units) as units
        from jsonb_to_recordset(p_items) as x(item_id text, sku_id text, product_id uuid, units integer)
       where x.item_id ~ '^[0-9]{5,24}$' and x.sku_id ~ '^[0-9]{5,24}$' and x.units between 1 and 1000
       group by 1, 2
      -- La misma opción para dos productos no dice cuál llega.
      having count(distinct x.product_id) = 1 and count(distinct x.units) = 1) said
    left join lateral (
      select o.product_id, public.purchase_brand_key_internal(o.brand) as brand_key
        from public.purchase_options o
       where public.purchase_concepts_mode_internal(t) = 'on' and o.tenant_id = t and o.item_id = said.item_id and o.sku_id = said.sku_id
         and (o.fits = 'yes' or exists (select 1 from public.purchase_lessons lesson where lesson.tenant_id = t and lesson.need_key = o.need_key
                                          and lesson.retired_at is null and lesson.rule = 'listing_yes' and lesson.target = o.item_id || ':' || o.sku_id))
         and exists (select 1 from public.stock_need_products member where member.tenant_id = t and member.need_key = o.need_key and member.product_id = said.product_id)
       order by o.product_id is null, o.judged_at desc limit 1) fit on true
    left join lateral (
      select public.purchase_brand_key_internal(coalesce(brand.name, own.brand)) as brand_key
        from public.products own left join public.product_brands brand on brand.id = own.brand_id
       where own.id = said.product_id and own.tenant_id = t) usual on true
    -- Si se compra otra marca que calza, entra esa y no la de siempre. Sin ficha propia, se reconoce cuando llega.
    join public.products product on product.tenant_id = t and product.is_active and product.merged_into_product_id is null
     and product.id = case when fit.brand_key is not null and fit.brand_key is distinct from usual.brand_key then fit.product_id else said.product_id end
     and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)
   where public.aliexpress_line_parts_internal(t, said.item_id, said.sku_id) is null
  on conflict (tenant_id, item_id, sku_id) do update
     set name = excluded.name, units = excluded.units, parts = excluded.parts, sure = true, model = excluded.model, read_at = excluded.read_at;
  get diagnostics v_noted = row_count;
  return v_noted;
end;
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_offers_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount
  ), read as (
    select v.*, q.packs, q.stock, q.read_at, q.variant, q.photo_url, q.store, q.rating, q.sold, q.days_min, q.days_max, q.free_over,
           case when exists (select 1 from public.purchase_lessons lesson
                              where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and (lesson.need_key is null or lesson.need_key = v.need_key)
                                and (lesson.rule = 'listing_no' and lesson.target = v.item_id or lesson.rule = 'store_no' and lesson.target = q.store_id
                                     or lesson.rule = 'brand_no' and lesson.target = (
                                          select coalesce(public.purchase_brand_key_internal(coalesce(brand.name, product.brand)), 'sin marca')
                                            from public.products product left join public.product_brands brand on brand.id = product.brand_id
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
    select f.* from (select 1 where public.purchase_concepts_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.purchase_options_internal(p_tenant_id) f
  ), planned as materialized (
    select pick.value ->> 'need' as need_key, pick.value ->> 'option' as option, pick.value ->> 'why' as why
      from (select 1 where public.purchase_concepts_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.purchase_plan_now_internal(p_tenant_id) plan
     cross join lateral jsonb_array_elements(plan.plan -> 'picks') pick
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
                                                               left join public.product_brands brand on brand.id = product.brand_id
                                                              where product.id = chosen.product_id and product.tenant_id = p_tenant_id), 'state', chosen.state, 'item_id', chosen.offer -> 'item_id', 'sku_id', chosen.offer -> 'sku_id',
                                                   'store', chosen.offer -> 'store', 'unit_cost', chosen.cost))) end as offer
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
  select chosen.need_key, chosen.product_id, chosen.cost,
         chosen.offer || case when beaten.other is null then '{}'::jsonb
                              else jsonb_build_object(case when beaten.other ? 'doubt' then 'maybe' else 'other' end, beaten.other) end
    from taken chosen left join beaten using (need_key, product_id)
  union all
  -- Lo que se compró sin anotar su variante: su costo no cambia solo, pero se sabe dónde está y qué se pagaría.
  select member.need_key, member.product_id, null::numeric,
         case when pick.fits then jsonb_build_object('other', (best.said - array['trusted', 'refused', 'useful', 'useful_cost']) || '{"counts": true}'::jsonb)
              when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join public.stock_need_products member on member.tenant_id = p_tenant_id
    left join better on better.product_id = member.product_id and (shows.counts or not better.other ? 'doubt')
    left join firsts best on shows.counts and best.need_key = member.need_key
   cross join lateral (
     select best.item_id is not null
            and (better.product_id is null or better.other ? 'doubt'
                 or best.unit_cost <= 0.95 * ((better.other ->> 'pack_cost')::numeric * (better.other ->> 'packs')::integer + (better.other ->> 'shipping_cost')::numeric)
                                      / ((better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)) as fits) pick
   where (better.product_id is not null or best.item_id is not null)
     and not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$function$;

create or replace function public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb, p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric, gone integer, jobs integer, loses numeric, needs jsonb, listed numeric, coupon jsonb, apart jsonb)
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
                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1
                    -- La elegida que ya no se puede comprar no cubre nada. De la que no se alcanzó a leer no se sabe.
                    and (coalesce(other.official ->> 'state', 'unread') = 'unread' or public.aliexpress_sells_internal(other.official, other.quantity))))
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
           w.quantity, public.stock_need_order_cost_internal(w.part -> 'buy', w.quantity) as net, public.stock_need_order_list_internal(w.part -> 'buy', w.quantity) as listed,
           null::text as state, false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month,
           public.aliexpress_buyable_internal(w.part -> 'buy', w.quantity) as goes
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), public.stock_need_order_list_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.loses, d.per_month,
           public.aliexpress_buyable_internal(d.buy, d.quantity)
      from decided d
     where d.quantity > 0 and d.buy ->> 'supplier_id' is not null
    union all
    select c.kind, c.supplier_id, coalesce(n.need_key, c.kind || ':' || coalesce(c.product_id, c.listing ->> 'item_id')),
           coalesce(n.label, c.buy ->> 'name', c.listing ->> 'title'), c.quantity,
           case when c.kind <> 'listing' then public.stock_need_order_cost_internal(c.buy, c.quantity)
                -- La cotización de hoy; si no hay, lo que decía la página, en pesos.
                else coalesce(nullif(public.stock_need_order_cost_internal(jsonb_build_object('ali', c.official), c.quantity), 0), page.total) end,
           case when c.kind <> 'listing' then public.stock_need_order_list_internal(c.buy, c.quantity)
                else coalesce(nullif(public.stock_need_order_list_internal(jsonb_build_object('ali', c.official), c.quantity), 0), page.total) end,
           n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month,
           case when c.kind <> 'listing' then public.aliexpress_buyable_internal(c.buy, c.quantity)
                -- Recién elegida vale lo que decía la página, si se sabe cuál opción es.
                when c.official is null then page.total > 0 and c.listing ->> 'variant_key' ~ '^sku:\d{5,24}$'
                else public.aliexpress_sells_internal(c.official, c.quantity) end
      from cart c
      left join needs n on n.need_key = c.need_key
     cross join lateral (
       select case when upper(c.listing ->> 'currency') = 'CLP' and said.pack >= 1 and c.quantity % said.pack = 0 and said.price > 0 and said.shipping >= 0
                   then said.price * (c.quantity / said.pack) + said.shipping end as total
         from (select (c.listing ->> 'pack_size')::numeric::integer as pack,
                      case when jsonb_typeof(c.listing -> 'price') = 'number' then (c.listing ->> 'price')::numeric end as price,
                      case when jsonb_typeof(c.listing -> 'shipping') = 'number' then (c.listing ->> 'shipping')::numeric end as shipping) said) page
     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  ), campaign as materialized (
    -- Abierta y con sus códigos a la vista, cada cosa va a su precio y el cupón aparte, como en la página de AliExpress.
    select sale.coupons
      from (select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day) shop
     cross join lateral public.aliexpress_sale_internal(shop.day) sale
     where sale.starts_on <= shop.day and sale.coupons <> '[]'::jsonb and public.aliexpress_prices_on_internal(p_tenant_id)
  ), parted as (
    -- Ahí se compra todo de una vez: lo que no tiene dónde no va ni se suma. Si nada se puede, es un pedido como cualquiera.
    select l.*, s.name, s.website, s.is_active,
           not public.stock_cart_ali_internal(s.website, s.name) or l.goes or not bool_or(l.goes) over (partition by l.supplier_id) as inside
      from lines l
      join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
  ), sums as (
    select l.supplier_id as id, l.name, l.website, (count(*) filter (where l.inside))::integer as things, (sum(l.quantity) filter (where l.inside))::integer as units,
           sum(l.net) filter (where l.inside) as net,
           bool_and(coalesce(l.net, 0) > 0) filter (where l.inside) as whole, coalesce(sum(l.net * paid.times) filter (where l.inside), 0) as averaged,
           coalesce(sum(l.listed * paid.times) filter (where l.inside), 0) as listed,
           (count(*) filter (where l.inside and l.gone))::integer as gone, (count(*) filter (where l.inside and l.kind = 'job'))::integer as jobs,
           -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
           round(coalesce(sum(l.loses * l.net / l.quantity) filter (where l.inside), 0)) as loses,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', l.name))
                     order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key) filter (where l.inside) as needs,
           jsonb_agg(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity)
                     order by (l.kind = 'job') desc, l.worth desc nulls last, l.label, l.key) filter (where not l.inside) as apart
      from parted l
     cross join lateral (select l.is_active and public.supplier_no_tax_internal(p_tenant_id, l.supplier_id) as no_tax) taxed
     -- El precio de una publicación ya es el final.
     cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
     group by l.supplier_id, l.name, l.website
  )
  select sums.id, sums.name, sums.things, sums.units, sums.net,
         -- Sin el costo de algo no se dice un total a medias.
         case when sums.whole then round(pay.total) end, round(pay.total), sums.gone, sums.jobs, sums.loses, sums.needs, round(sums.listed), best.coupon, sums.apart
    from sums
    left join campaign on public.stock_cart_ali_internal(sums.website, sums.name)
    -- El mínimo de un código se mira sin IVA, y así también se resta.
    left join lateral public.aliexpress_coupon_for_internal(campaign.coupons, sums.listed / 1.19) as best(coupon) on true
   cross join lateral (
     select case when campaign.coupons is null then sums.averaged
                 else sums.listed - coalesce((best.coupon ->> 'off')::numeric, 0) * 1.19 end as total) pay
$function$;

drop function public.purchase_picks_basis_internal(uuid, text, jsonb, numeric, boolean);
drop function public.purchase_basis_internal(uuid, date, jsonb);
drop function public.purchase_live_lessons_internal(uuid);

drop function public.purchase_words_internal(text);

drop function public.purchase_proof_internal(jsonb, text, jsonb, text);

drop function public.purchase_evidence_internal(text, jsonb);

drop function public.purchase_quoted_internal(uuid, text, jsonb, jsonb);

drop function public.purchase_ranked_internal(uuid, text, jsonb);

drop function public.purchase_worry_internal(numeric, integer, numeric, bigint, numeric, numeric, bigint);

drop function public.purchase_track_internal(uuid, boolean);

drop function public.purchase_campaign_weight_internal(date);

drop function public.purchase_monthly_internal(uuid);

drop function public.purchase_results_internal(uuid);

drop function public.purchase_lines_internal(uuid);

drop function public.purchase_receipts_internal(uuid);

drop function public.purchase_paid_lines_internal(uuid);

drop function public.purchase_time_internal(text);

-- Deshacer sólo el retiro hecho por esta migración. Las decisiones posteriores se conservan.
update public.purchase_lessons l set retired_at = null, basis = l.basis - 'retirement'
  from public.aliexpress_plans p
 where p.tenant_id = l.tenant_id and p.id::text = l.basis ->> 'plan'
   and l.source = 'claude' and l.basis #>> '{retirement,by}' = '20270102140000'
   and l.retired_by is null and l.retired_at is not null;

alter table public.aliexpress_reads drop column plan_memory;

revoke all on function public.purchase_brands_sold_internal(uuid, text),
  public.aliexpress_offers_internal(uuid),
  public.keep_aliexpress_quotes_internal(uuid, jsonb),
  public.aliexpress_reading_list_internal(uuid, boolean),
  public.stock_orders_internal(uuid, jsonb, timestamptz),
  public.purchase_option_say_v1(text, text, text, text),
  public.note_aliexpress_checkout_v1(jsonb),
  public.purchase_buyable_internal(uuid, text),
  public.aliexpress_paid_internal(uuid),
  public.purchase_options_internal(uuid, text),
  public.purchase_option_json_internal(public.aliexpress_quotes, integer, jsonb, numeric, boolean, jsonb),
  public.purchase_concept_list_internal(uuid),
  public.purchase_brief_internal(uuid, timestamptz),
  public.ask_purchase_plan_internal(uuid),
  public.save_purchase_plan(uuid, uuid, jsonb, text, text),
  public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text),
  public.redeem_purchase_plan(uuid, text),
  public.purchase_card_v1(text)
  from public, anon, authenticated, service_role;
grant execute on function public.save_purchase_plan(uuid, uuid, jsonb, text, text),
  public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text),
  public.redeem_purchase_plan(uuid, text) to service_role;
grant execute on function public.purchase_card_v1(text),
  public.purchase_option_say_v1(text, text, text, text),
  public.note_aliexpress_checkout_v1(jsonb) to authenticated;

commit;
