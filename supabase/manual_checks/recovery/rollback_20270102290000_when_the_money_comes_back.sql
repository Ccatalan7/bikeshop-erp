-- Deshacer sólo estas sustituciones. Si alguna cambió después, se revierte la transacción.
begin;
set local lock_timeout = '4s';

create or replace function pg_temp.patch_payback(fn regprocedure, edits jsonb)
returns void language plpgsql as $$
declare
  src text := pg_get_functiondef(fn);
  edit jsonb;
begin
  for edit in select value from jsonb_array_elements(edits) loop
    if cardinality(string_to_array(src, edit ->> 0)) <> 2 then
      raise exception 'Revisar %: %', fn, left(edit ->> 0, 80);
    end if;
    src := replace(src, edit ->> 0, edit ->> 1);
  end loop;
  execute src;
end $$;

select pg_temp.patch_payback('public.purchase_picks_basis_internal(uuid,text,jsonb,numeric,boolean)', jsonb_build_array(
  jsonb_build_array($old$jsonb_build_array(p_base,
           case when p_plan -> 'left' @> '[{"kind":"not_worth"}]'::jsonb then floor(log(1.25, greatest(p_budget, 1))) end,$old$, $new$jsonb_build_array(p_base,$new$)));


select pg_temp.patch_payback('public.purchase_brief_internal(uuid,timestamptz)', jsonb_build_array(
  jsonb_build_array($old$limit 12) o) able on true
       left join lateral (
         select public.stock_payback_internal(jsonb_build_array(jsonb_build_object('key', goes.need_key,
                  'cash', jsonb_build_object('monthly', goes.per_month, 'ahead', goes.have + goes.coming, 'price', goes.buy -> 'price',
                    'units', goes.units, 'ali', q.buy -> 'ali',
                    'cost', public.stock_need_order_cost_internal(q.buy, goes.units)))), 1) -> 0 as data
           from (select jsonb_build_object('ali', jsonb_build_object('state','ok','units',o -> 'units','stock',o -> 'stock',
                   'pack_cost',o -> 'price','shipping_cost',o -> 'shipping')) as buy
                   from jsonb_array_elements(able.list) o where (o ->> 'trusted')::boolean limit 1) q
          where not goes.by_eye and goes.buy #>> '{ali,state}' = 'skipped' and public.aliexpress_buyable_internal(q.buy,goes.units)
       ) again on true),$old$, $new$limit 12) o) able on true),$new$),
  jsonb_build_array($old$'payback_months', coalesce(goes.payback_months, (again.data ->> 'payback_months')::numeric),
               'margin_per_peso', coalesce(goes.margin_per_peso, (again.data ->> 'margin_per_peso')::numeric), 'worth', goes.worth,
               'wanted', goes.units,$old$, $new$'wanted', goes.units,$new$),
  jsonb_build_array($old$max((said.value ->> 'suggest')::integer) as units,
                   max((said.value ->> 'payback_months')::numeric) as payback_months,
                   max((said.value ->> 'margin_per_peso')::numeric) as margin_per_peso$old$, $new$max((said.value ->> 'suggest')::integer) as units$new$),
  jsonb_build_array($old$n.loses, n.buy, line.units, line.payback_months, line.margin_per_peso, n.worth,$old$, $new$n.loses, n.buy, line.units,$new$),
  jsonb_build_array($old$sum(case when public.supplier_no_tax_internal(p_tenant_id, (goes.buy ->> 'supplier_id')::uuid)
                                               then goes.listed / 1.19 else goes.listed end) from goes$old$, $new$sum(goes.listed) from goes$new$)));

select pg_temp.patch_payback('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$line.need_key = n.need_key)), '[]'::jsonb)));$old$, $new$line.need_key = n.need_key)), '[]'::jsonb));$new$),
  jsonb_build_array($old$left join late on late.need_key = n.need_key
        cross join lateral (select coalesce(nullif(n.suggest, 0), n.topup) as units) proposed
        left join (select l ->> 'key' as key, (l ->> 'suggest')::integer as units,
                          case when count(*) = 1 then to_jsonb(max((l ->> 'payback_months')::numeric)) end as months
                     from orders o cross join lateral jsonb_array_elements(o.needs) l group by 1,2) quoted
          on quoted.key = n.need_key and quoted.units = proposed.units$old$, $new$left join late on late.need_key = n.need_key$new$),
  jsonb_build_array($old$'payback_months', case when proposed.units > 0 and not n.by_eye then
                 case when quoted.key is not null then quoted.months
                      when n.buy #>> '{ali,state}' is distinct from 'skipped' then
                        public.stock_payback_internal(jsonb_build_array(jsonb_build_object('key', n.need_key, 'cash', jsonb_build_object(
                          'monthly', n.per_month, 'ahead', n.have + n.on_site + n.coming, 'price', public.stock_sale_price_internal(v_tenant, n.buy),
                          'units', proposed.units, 'ali', n.buy -> 'ali', 'cost', public.stock_need_order_cost_internal(n.buy, proposed.units)))),
                          1) #> '{0,payback_months}' end end,
               'late', late.orders,$old$, $new$'late', late.orders,$new$),
  jsonb_build_array($old$           costs as$old$, $new$           needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
           costs as$new$),
  jsonb_build_array($old$return (with needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
  orders as materialized (select o.* from public.stock_orders_internal(v_tenant,
    (select coalesce(jsonb_agg(to_jsonb(n)), '[]'::jsonb) from needs n)) o where o.things > 0)
  select jsonb_build_object(
    'payback', (select jsonb_object_agg(o.supplier_id, jsonb_build_object(
                  'payable', o.payable, 'months', o.needs #> '{0,order_months}',
                  'lines', (select jsonb_object_agg(l ->> 'key', jsonb_build_array(l -> 'suggest', l -> 'payback_months'))
                              from jsonb_array_elements(o.needs) l where l ? 'payback_months')))
               from orders o where o.payable > 0),$old$, $new$return jsonb_build_object($new$)));

select pg_temp.patch_payback('public.stock_orders_internal(uuid,jsonb,timestamptz)', jsonb_build_array(
  jsonb_build_array($old$coalesce(public.stock_payback_internal(sums.needs,
           case when campaign.coupons is null then 1 else coalesce(pay.total / nullif(sums.listed, 0), 0) end), '[]'::jsonb)$old$, $new$coalesce(sums.needs,'[]'::jsonb)$new$),
  jsonb_build_array($old$'state', l.state, 'supplier', l.name,
                     'cash', jsonb_build_object('monthly', l.per_month, 'ahead', l.ahead, 'price', public.stock_sale_price_internal(p_tenant_id, l.buy),
                       'units', l.quantity, 'ali', l.buy -> 'ali',
                       'cost', case when public.stock_cart_ali_internal(l.website, l.name) and exists (select 1 from campaign)
                                    then l.listed else l.net end)))$old$, $new$'state', l.state, 'supplier', l.name))$new$),
  jsonb_build_array($old$c.quantity) end, false, null::text, n.ahead,
           case when c.kind <> 'listing' then c.buy
                when c.listing ->> 'verdict' = 'match' and (c.listing ->> 'pack_size')::numeric > 0
                then jsonb_build_object('price', coalesce(c.buy -> 'price', n.buy -> 'price'), 'ali', c.official) end$old$, $new$c.quantity) end, false, null::text$new$),
  jsonb_build_array($old$d.buy #>> '{ali,why}', d.ahead, d.buy$old$, $new$d.buy #>> '{ali,why}'$new$),
  jsonb_build_array($old$false as skipped, null::text as why,
           null::numeric as ahead, null::jsonb as buy$old$, $new$false as skipped, null::text as why$new$),
  jsonb_build_array($old$n.gone, n.worth, n.loses, n.per_month, n.ahead,$old$, $new$n.gone, n.worth, n.loses, n.per_month,$new$),
  jsonb_build_array($old$per_month numeric, have integer, by_eye boolean)) n$old$, $new$per_month numeric)) n$new$),
  jsonb_build_array($old$x.per_month, x.have, x.by_eye
              from jsonb_to_recordset$old$, $new$x.per_month
              from jsonb_to_recordset$new$),
  jsonb_build_array($old$x.per_month, x.have, x.by_eye
              from public.stock_needs_now_internal$old$, $new$x.per_month
              from public.stock_needs_now_internal$new$),
  jsonb_build_array($old$n.per_month,
           case when not n.by_eye then n.have + n.on_site + n.coming end as ahead,
           n.rhythm$old$, $new$n.per_month,
           n.rhythm$new$)));

drop function public.stock_payback_internal(jsonb, numeric);
drop function public.stock_sale_price_internal(uuid, jsonb);
alter function public.aliexpress_found_cost_internal(jsonb) called on null input;
commit;
