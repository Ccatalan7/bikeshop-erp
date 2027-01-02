-- Un precio que se lee sin su envío conserva el que ya se sabía.
--
-- La búsqueda por concepto lee muchas publicaciones y pide el envío sólo de las que salen menos. De las demás guardaba el envío
-- vacío, también en una que ya lo tenía: la de siempre quedaba «sin precio de hoy» hasta la madrugada siguiente. El envío de una
-- Choice no cambia con la búsqueda, así que vale el último leído.
--
-- Y a cada producto del taller se le agrega lo que cuesta: sin eso, toda Shimano a buen precio parecía falsa, aunque el taller ya
-- la compra a ese precio.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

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

create or replace function public.purchase_concept_list_internal(p_tenant_id uuid)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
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

commit;
