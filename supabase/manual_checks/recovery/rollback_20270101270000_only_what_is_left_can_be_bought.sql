-- Vuelta atrás de 20270101270000: las funciones como estaban antes, leídas de producción el 2027-01-01.

begin;

set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.aliexpress_instead_internal(p_ali jsonb, p_units numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case when jsonb_typeof(p_ali -> 'other') = 'object'
               and (p_ali #> '{other,counts}' = 'true'::jsonb or p_ali ->> 'state' not in ('ok', 'unread'))
               and coalesce(ceil(p_units / (p_ali #>> '{other,units}')::numeric) <= (p_ali #>> '{other,stock}')::numeric, true)
              then p_ali -> 'other' end
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_buyable_internal(p_buy jsonb, p_units numeric)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select coalesce(p_buy #>> '{ali,state}' = 'ok', false) or public.aliexpress_instead_internal(p_buy -> 'ali', p_units) is not null
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    when instead.other is not null
      then ceil(p_units / (instead.other ->> 'units')::numeric) * (instead.other ->> 'pack_cost')::numeric + (instead.other ->> 'shipping_cost')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) / coalesce((p_buy #>> '{ali,share}')::numeric, 1) end
    from (select public.aliexpress_instead_internal(p_buy -> 'ali', p_units) as other) instead
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_order_list_internal(p_buy jsonb, p_units numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select public.stock_need_order_cost_internal(
    case when p_buy #>> '{ali,state}' = 'ok' and p_buy #> '{ali,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,pack_cost}', p_buy #> '{ali,list_cost}')
         when public.aliexpress_instead_internal(p_buy -> 'ali', p_units) -> 'list_cost' is not null
           then jsonb_set(p_buy, '{ali,other,pack_cost}', p_buy #> '{ali,other,list_cost}')
         else p_buy end, p_units)
$function$;

CREATE OR REPLACE FUNCTION public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb, p_now timestamp with time zone DEFAULT clock_timestamp())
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
                else c.official ->> 'state' = 'ok' end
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

drop function public.aliexpress_sells_internal(jsonb, numeric);

commit;
