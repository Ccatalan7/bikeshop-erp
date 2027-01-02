-- La compra de AliExpress suma lo que de verdad va en ella (R-407).
--
-- El botón «Comprar en AliExpress» lleva todo el pedido a la confirmación, y el total del ERP tenía que ser el de esa página. No lo era:
-- contaba lo que no tiene publicación conocida, al costo de su ficha, y lo que hoy se compra en otra publicación, al precio de antes.
--
--   1. Cuando en la de siempre hoy no se puede, lo que cuenta es la otra donde se compra: para decidir, para los paquetes y para sumar.
--   2. Lo que no tiene dónde comprarse va aparte: ni en la cuenta ni en el total. Si en ese pedido nada se puede comprar ahí, no cambia nada.
--   3. El repuesto que espera un trabajo también sabe en qué publicación se compra, y va en la misma compra.
--
-- Contrato: docs/architecture/aliexpress-connection-contract.md «Comprar desde el ERP».
-- Prueba: supabase/tests/what_has_nowhere_to_be_bought_goes_apart.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270101260000_what_has_nowhere_to_be_bought_goes_apart.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. La otra publicación donde se compra: la de siempre hoy no se puede, o nunca se supo cuál era y ésa cuenta. Sin `p_units` no se mira
--    si le quedan. De una que no se alcanzó a leer no se sabe nada: no se cambia por otra.
create function public.aliexpress_instead_internal(p_ali jsonb, p_units numeric default null)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select case when jsonb_typeof(p_ali -> 'other') = 'object'
               and (p_ali #> '{other,counts}' = 'true'::jsonb or p_ali ->> 'state' not in ('ok', 'unread'))
               and coalesce(ceil(p_units / (p_ali #>> '{other,units}')::numeric) <= (p_ali #>> '{other,stock}')::numeric, true)
              then p_ali -> 'other' end
$$;

-- Si esa cantidad se puede comprar hoy en AliExpress.
create function public.aliexpress_buyable_internal(p_buy jsonb, p_units numeric)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce(p_buy #>> '{ali,state}' = 'ok', false) or public.aliexpress_instead_internal(p_buy -> 'ali', p_units) is not null
$$;

create or replace function public.aliexpress_found_cost_internal(p_ali jsonb)
returns numeric
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select round(((o.other ->> 'pack_cost')::numeric * o.packs + (o.other ->> 'shipping_cost')::numeric) / (o.packs * (o.other ->> 'units')::numeric), 2)
    from (select found.other, greatest(coalesce((found.other ->> 'packs')::numeric, 1), 1) as packs
            from (select public.aliexpress_instead_internal(p_ali) as other) found) o
$$;

create or replace function public.stock_need_pack_internal(p_buy jsonb)
returns integer
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select greatest(case when p_buy #>> '{ali,state}' = 'ok' then (p_buy #>> '{ali,units}')::integer
                       else (public.aliexpress_instead_internal(p_buy -> 'ali') ->> 'units')::integer end, 1)
$$;

create or replace function public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    when instead.other is not null
      then ceil(p_units / (instead.other ->> 'units')::numeric) * (instead.other ->> 'pack_cost')::numeric + (instead.other ->> 'shipping_cost')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) / coalesce((p_buy #>> '{ali,share}')::numeric, 1) end
    from (select public.aliexpress_instead_internal(p_buy -> 'ali', p_units) as other) instead
$$;

create or replace function public.stock_need_order_list_internal(p_buy jsonb, p_units numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select public.stock_need_order_cost_internal(
    case when p_buy #>> '{ali,state}' = 'ok' and p_buy #> '{ali,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,pack_cost}', p_buy #> '{ali,list_cost}')
         when public.aliexpress_instead_internal(p_buy -> 'ali', p_units) -> 'list_cost' is not null
           then jsonb_set(p_buy, '{ali,other,pack_cost}', p_buy #> '{ali,other,list_cost}')
         else p_buy end, p_units)
$$;

-- 3. Lo que espera un trabajo, con su publicación.
select pg_temp.patch_function('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$'cost', coalesce(today.cost, last.cost), 'on', last.bought_on,$old$,
    $new$'cost', coalesce(today.cost, last.cost), 'ali', today.ali, 'on', last.bought_on,$new$),
  jsonb_build_array(
    $old$              select costs.cost
                from public.stock_costs_internal(p_tenant_id, jsonb_build_array(jsonb_build_object('product_id', parts.product_id, 'supplier_id', last.supplier_id))) costs
               where public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' and costs.source <> 'card') today on true$old$,
    $new$              select case when public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' and costs.source <> 'card' then costs.cost end as cost, costs.ali
                from public.stock_costs_internal(p_tenant_id, jsonb_build_array(jsonb_build_object('product_id', parts.product_id, 'supplier_id', last.supplier_id))) costs) today on true$new$)));

-- 2. Lo que va en la compra, y lo que queda aparte.
drop function public.stock_orders_internal(uuid, jsonb, timestamptz);
create function public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb, p_now timestamp with time zone DEFAULT clock_timestamp())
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

-- El asistente dice lo mismo: qué va en la compra y qué falta encontrar.
select pg_temp.patch_function('public.assistant_supplier_carts_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$case when c.things > 15 then '; y ' || (c.things - 15) || ' más' else '' end) order by c.ord)$old$,
    $new$case when c.things > 15 then '; y ' || (c.things - 15) || ' más' else '' end
                        || coalesce((select '. Aparte, sin publicación donde comprarlo y fuera de ese total: ' || string_agg((n.value->>'label') || ' × ' || (n.value->>'suggest'), '; ' order by n.ord)
                                       from jsonb_array_elements(c.apart) with ordinality n(value, ord) where n.ord <= 5), '')) order by c.ord)$new$)));

select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$             case when r.units > 0 and r.buy #>> '{ali,maybe,item_id}' is not null then$old$,
    $new$             case when r.units > 0 and public.aliexpress_prices_on_internal(v_tenant) and not public.aliexpress_buyable_internal(r.buy, r.units)
                   and exists (select from public.suppliers s where s.id::text = r.buy ->> 'supplier_id' and s.tenant_id = v_tenant and public.stock_cart_ali_internal(s.website, s.name))
               then 'Hoy no tiene en AliExpress dónde comprarlo: no va en esa compra hasta que se le elija una publicación, y se busca desde el carro' end,
             case when r.units > 0 and r.buy #>> '{ali,maybe,item_id}' is not null then$new$)));

revoke all on function public.aliexpress_instead_internal(jsonb, numeric), public.aliexpress_buyable_internal(jsonb, numeric), public.aliexpress_found_cost_internal(jsonb),
  public.stock_need_pack_internal(jsonb), public.stock_need_order_list_internal(jsonb, numeric), public.stock_orders_internal(uuid, jsonb, timestamptz)
  from public, anon, authenticated, service_role;

commit;
