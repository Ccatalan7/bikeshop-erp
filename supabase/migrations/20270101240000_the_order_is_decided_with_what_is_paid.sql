-- El pedido de AliExpress se decide y se suma con lo que se paga (R-405).
--
-- De lo que nunca se había comprado ahí el carro mostraba el precio de hoy, pero qué pedir y cuánto se decidía con el costo de la ficha,
-- que puede tener años. El 2027-01-01 proponía una maza delantera y un juego de dirección que hoy cuestan más de lo que dejan. Y el
-- total restaba un descuento promedio, cuando un cupón baja una suma fija desde cierta compra: decía 3 % menos que la página.
--
--   1. Lo encontrado que cuenta (`other.counts`) también decide: cuánto deja cada unidad y de a cuántas viene.
--   2. Con la campaña abierta y sus códigos a la vista, cada cosa va a su precio y el cupón aparte: el que ese total alcanza, como en la página.
--
-- Contrato: docs/architecture/aliexpress-connection-contract.md «Lo que nunca se supo dónde se compró» y «Los cupones».
-- Prueba: supabase/tests/the_order_is_decided_with_what_is_paid.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270101240000_the_order_is_decided_with_what_is_paid.sql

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

-- 1. Lo que cuesta cada unidad en la única publicación que se conoce, por los paquetes con que se cotizó. Nulo si no cuenta.
create function public.aliexpress_found_cost_internal(p_ali jsonb)
returns numeric
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select case when p_ali #> '{other,counts}' = 'true'::jsonb then
           round(((p_ali #>> '{other,pack_cost}')::numeric * greatest(coalesce((p_ali #>> '{other,packs}')::numeric, 1), 1) + (p_ali #>> '{other,shipping_cost}')::numeric)
                 / (greatest(coalesce((p_ali #>> '{other,packs}')::numeric, 1), 1) * (p_ali #>> '{other,units}')::numeric), 2) end
$$;

-- De a cuántas viene lo que se pide: un paquete no se compra por partes.
create function public.stock_need_pack_internal(p_buy jsonb)
returns integer
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select greatest(case when p_buy #>> '{ali,state}' = 'ok' then (p_buy #>> '{ali,units}')::integer
                       when p_buy #> '{ali,other,counts}' = 'true'::jsonb then (p_buy #>> '{ali,other,units}')::integer end, 1)
$$;

create or replace function public.stock_need_whole_packs_internal(p_buy jsonb, p_units integer)
returns integer
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case when p_units > 0 then (ceil(p_units / public.stock_need_pack_internal(p_buy)::numeric) * public.stock_need_pack_internal(p_buy))::integer
              else p_units end
$$;

select pg_temp.patch_function('public.stock_need_position_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$case when product.price > 0 and costs.cost > 0 then greatest(product.price / 1.19 / costs.cost - 1, 0) end as ratio$old$,
    $new$case when product.price > 0 and paid.cost > 0 then greatest(product.price / 1.19 / paid.cost - 1, 0) end as ratio$new$),
  jsonb_build_array(
    $old$      join costs on costs.product_id = member.product_id
      left join lateral ($old$,
    $new$      join costs on costs.product_id = member.product_id
      -- Cuánto deja se mira con lo que se pagaría hoy. «Antes» sigue siendo el de la ficha o la última compra.
     cross join lateral (select coalesce(public.aliexpress_found_cost_internal(costs.ali), costs.cost) as cost) paid
      left join lateral ($new$)));

select pg_temp.patch_function('public.stock_needs_now_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$greatest(case when p.buy #>> '{ali,state}' = 'ok' then (p.buy #>> '{ali,units}')::integer end, 1) as pack$old$,
    $new$public.stock_need_pack_internal(p.buy) as pack$new$)));

-- 2. Lo mismo que `stock_need_order_cost_internal` sin el descuento promedio: cada cosa al precio con que sale en la página, con su envío.
create function public.stock_need_order_list_internal(p_buy jsonb, p_units numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select public.stock_need_order_cost_internal(
    case when p_buy #>> '{ali,state}' = 'ok' and p_buy #> '{ali,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,pack_cost}', p_buy #> '{ali,list_cost}')
         when p_buy #> '{ali,other,counts}' = 'true'::jsonb and p_buy #> '{ali,other,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,other,pack_cost}', p_buy #> '{ali,other,list_cost}')
         else p_buy end, p_units)
$$;

drop function public.stock_orders_internal(uuid, jsonb);
create function public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb, p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric, gone integer, jobs integer, loses numeric, needs jsonb, listed numeric, coupon jsonb)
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
           w.quantity, (w.part #>> '{buy,cost}')::numeric * w.quantity as net, (w.part #>> '{buy,cost}')::numeric * w.quantity as listed, null::text as state, false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), public.stock_need_order_list_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.loses, d.per_month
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
           n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month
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
  ), sums as (
    select s.id, s.name, s.website, count(*)::integer as things, sum(l.quantity)::integer as units, sum(l.net) as net,
           bool_and(coalesce(l.net, 0) > 0) as whole, coalesce(sum(l.net * paid.times), 0) as averaged, coalesce(sum(l.listed * paid.times), 0) as listed,
           (count(*) filter (where l.gone))::integer as gone, (count(*) filter (where l.kind = 'job'))::integer as jobs,
           -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
           round(coalesce(sum(l.loses * l.net / l.quantity), 0)) as loses,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', s.name))
                     order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key) as needs
      from lines l
      join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
     cross join lateral (select s.is_active and public.supplier_no_tax_internal(p_tenant_id, s.id) as no_tax) taxed
     -- El precio de una publicación ya es el final.
     cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
     group by s.id, s.name, s.website
  )
  select sums.id, sums.name, sums.things, sums.units, sums.net,
         -- Sin el costo de algo no se dice un total a medias.
         case when sums.whole then round(pay.total) end, round(pay.total), sums.gone, sums.jobs, sums.loses, sums.needs, round(sums.listed), best.coupon
    from sums
    left join campaign on public.stock_cart_ali_internal(sums.website, sums.name)
    -- El mínimo de un código se mira sin IVA, y así también se resta.
    left join lateral public.aliexpress_coupon_for_internal(campaign.coupons, sums.listed / 1.19) as best(coupon) on true
   cross join lateral (
     select case when campaign.coupons is null then sums.averaged
                 else sums.listed - coalesce((best.coupon ->> 'off')::numeric, 0) * 1.19 end as total) pay
$function$;

select pg_temp.patch_function('public.stock_supplier_turns_internal(uuid, timestamptz, jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array('public.stock_orders_internal(p_tenant_id, p_needs) o', 'public.stock_orders_internal(p_tenant_id, p_needs, p_now) o'),
  jsonb_build_array(
    $old$from (select public.aliexpress_coupon_for_internal(sale.coupons, o.counted / (1 - sale.off) / 1.19) as best) reach$old$,
    $new$from (select case when sale.starts_on <= shop.today and sale.coupons <> '[]'::jsonb then o.coupon
                          else public.aliexpress_coupon_for_internal(sale.coupons, o.counted / (1 - sale.off) / 1.19) end as best) reach$new$)));

-- La app suma igual: necesita los códigos de la campaña abierta.
select pg_temp.patch_function('public.stock_needs_v1()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$    'tenant_id',v_tenant,'cart_suppliers',$old$,
    $new$    'sale', (select public.aliexpress_sale_json_internal(shop.day)
               from (select (clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant))::date as day) shop
              where public.aliexpress_prices_on_internal(v_tenant) and exists (
                select from public.aliexpress_sale_internal(shop.day) sale where sale.starts_on <= shop.day and sale.coupons <> '[]'::jsonb)),
    'tenant_id',v_tenant,'cart_suppliers',$new$)));

revoke all on function public.aliexpress_found_cost_internal(jsonb), public.stock_need_pack_internal(jsonb), public.stock_need_whole_packs_internal(jsonb, integer),
  public.stock_need_order_list_internal(jsonb, numeric), public.stock_orders_internal(uuid, jsonb, timestamptz) from public, anon, authenticated, service_role;

commit;
