-- El comprador recibe cada opción con las mismas reglas del carro.
--
-- Al probarlo con la compra de verdad: lo que se cuenta a ojo sale por piezas y se compra por cajas, así que sobraba una caja;
-- lo que el comprador encuentra buscando tiene que volver con lo que la base sabe de su marca y su tienda; y sin nada nuevo que
-- decidir no se vuelve a preguntar.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.aliexpress_reads add column plan_basis text;
alter table public.aliexpress_plans add column basis text, add column checked_at timestamptz not null default clock_timestamp();
comment on column public.aliexpress_plans.checked_at is 'La última vez que se vio que nada cambió desde que se decidió.';

-- Lo que una publicación suele rebajar al pagar, llevando uno, dos o tres paquetes: la experiencia con ella, con su tienda y con
-- todas. Con dos líneas de nada puestas de partida: poca experiencia promete poco.
create function public.aliexpress_likely_internal(p_paid jsonb, p_item_id text, p_store_id text)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  with paid as (
    select least(p.packs, 3) as packs, p.item_id, p.store_id, p.own
      from jsonb_to_recordset(coalesce(p_paid, '[]'::jsonb)) as p(packs integer, item_id text, store_id text, own numeric)
  ), many as (
    select b.packs, coalesce((select sum(paid.own) / (count(*) + 2) from paid where paid.packs = b.packs), 0) as off from generate_series(1, 3) b(packs)
  )
  select jsonb_agg(round((coalesce(item.own, 0) + 2 * (coalesce(shop.own, 0) + 3 * many.off) / (shop.lines + 3)) / (item.lines + 2), 3) order by many.packs)
    from many
   cross join lateral (select sum(paid.own) as own, count(*) as lines from paid where paid.item_id = p_item_id and (paid.packs > 1) = (many.packs > 1)) item
   cross join lateral (select sum(paid.own) as own, count(*) as lines from paid where paid.store_id = p_store_id and (paid.packs > 1) = (many.packs > 1)) shop
$function$;

create function public.purchase_option_json_internal(q public.aliexpress_quotes, p_units integer, p_said jsonb, p_worry numeric, p_trusted boolean, p_likely jsonb)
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

-- Las opciones de cada cosa como las ve el comprador, sin las rechazadas.
create function public.purchase_buyable_internal(p_tenant_id uuid, p_need_key text default null)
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

create or replace function public.purchase_plan_now_internal(p_tenant_id uuid)
returns setof public.aliexpress_plans
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select last.* from (select p.* from public.aliexpress_plans p where p.tenant_id = p_tenant_id order by p.made_at desc limit 1) last
   where last.checked_at > clock_timestamp() - interval '36 hours'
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

-- Pide la compra: dos al día a lo más, sólo si cambió algo y queda crédito.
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

drop function public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text);
create function public.keep_purchase_options(p_tenant_id uuid, p_run uuid, p_need_key text, p_options jsonb, p_quotes jsonb, p_model text)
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

revoke all on function public.aliexpress_likely_internal(jsonb, text, text), public.purchase_buyable_internal(uuid, text),
  public.purchase_option_json_internal(public.aliexpress_quotes, integer, jsonb, numeric, boolean, jsonb),
  public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text) from public, anon, authenticated, service_role;
grant execute on function public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text) to service_role;

commit;
