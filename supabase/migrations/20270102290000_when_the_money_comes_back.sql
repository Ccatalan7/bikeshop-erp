-- La cuenta del pedido sigue en stock_orders_internal. Cada línea ya trae su despacho.
-- El mismo factor del cupón se aplica al costo neto, sin descontar IVA a quien no lo cobra.
begin;
set local lock_timeout = '4s';

-- Una venta entera a la vez, desde la recepción. Las ventas del stock anterior
-- no pagan esta caja. Dos líneas de la misma necesidad no pueden usar dos veces su ritmo.
create function public.stock_payback_internal(p_lines jsonb, p_paid_fraction numeric)
returns jsonb language sql immutable strict
set search_path to 'pg_catalog'
as $$
  with lines as materialized (
    select item - 'cash' as line, pos, c.monthly, c.ahead,
           case when chosen.offer ->> 'pack_in_doubt' is distinct from 'true'
                then public.stock_need_whole_packs_internal(jsonb_build_object('ali',chosen.offer), c.units) end as units,
           c.price / 1.19 as sale, round(c.cost * p_paid_fraction, 8) as cost,
           count(*) over (partition by item ->> 'key') as copies
      from jsonb_array_elements(p_lines) with ordinality x(item, pos)
     cross join lateral jsonb_to_record(item -> 'cash') c(units integer, monthly numeric, ahead numeric, price numeric, cost numeric, ali jsonb)
     cross join lateral (select coalesce(public.aliexpress_instead_internal(c.ali, c.units) || '{"state":"ok"}', c.ali) as offer) chosen
  ), known as materialized (
    select l.*, ceil(l.cost / l.sale) as sold
      from lines l
     where copies = 1 and units > 0 and monthly > 0 and ahead >= 0 and sale > 0 and cost > 0
  ), target as (
    -- Lo que se usa en el trabajo sin cobrarse aparte, un terminal de piola, no trae plata propia: la devuelven las demás.
    -- Si de buena parte del pedido no se sabe, el plazo del pedido no se dice.
    select sum(l.cost) as amount from lines l having bool_and(l.cost > 0) and (select sum(k.cost) from known k) >= sum(l.cost) * 0.7
  ), receipts as (
    -- Ingresos acumulados, hasta agotar cada paquete. Una línea puede financiar otra.
    select (k.ahead + u.n) / k.monthly as months, t.amount,
           sum(k.sale) over (order by (k.ahead + u.n) / k.monthly) as received
      from target t cross join known k
     cross join lateral generate_series(1, least(k.units, ceil(t.amount / k.sale))::integer) u(n)
  ), paid as (
    select min(months) as months from receipts where received >= amount
  )
  select jsonb_agg(l.line || jsonb_strip_nulls(jsonb_build_object(
           'payback_months', case when k.sold <= k.units then (k.ahead + k.sold) / k.monthly end,
           'margin_per_peso', (k.sale * k.units - k.cost) / k.cost,
           'order_months', case when l.pos = 1 then paid.months end)) order by l.pos)
    from lines l left join known k using (pos) cross join paid
$$;
revoke all on function public.stock_payback_internal(jsonb, numeric) from public, anon, authenticated, service_role;

-- A cuánto se vende lo que se compra: si se trae otra marca que el taller ya vende, al precio de ésa.
create function public.stock_sale_price_internal(p_tenant_id uuid, p_buy jsonb)
returns numeric language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select coalesce((select p.price from public.products p where p.tenant_id = p_tenant_id and p.id = (p_buy #>> '{ali,other,product_id}')::uuid and p.price > 0),
                  (p_buy ->> 'price')::numeric)
$$;
revoke all on function public.stock_sale_price_internal(uuid, jsonb) from public, anon, authenticated, service_role;

-- Cambios puntuales sobre las definiciones vigentes. Fallar si cambió el contrato.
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

-- El mismo pedido de Hoy: se conserva la suma y sólo se enriquece lo que entra.
select pg_temp.patch_payback('public.stock_orders_internal(uuid,jsonb,timestamptz)', jsonb_build_array(
  jsonb_build_array($old$n.per_month,
           n.rhythm$old$, $new$n.per_month,
           case when not n.by_eye then n.have + n.on_site + n.coming end as ahead,
           n.rhythm$new$),
  jsonb_build_array($old$x.per_month
              from public.stock_needs_now_internal$old$, $new$x.per_month, x.have, x.by_eye
              from public.stock_needs_now_internal$new$),
  jsonb_build_array($old$x.per_month
              from jsonb_to_recordset$old$, $new$x.per_month, x.have, x.by_eye
              from jsonb_to_recordset$new$),
  jsonb_build_array($old$per_month numeric)) n$old$, $new$per_month numeric, have integer, by_eye boolean)) n$new$),
  jsonb_build_array($old$n.gone, n.worth, n.loses, n.per_month,$old$, $new$n.gone, n.worth, n.loses, n.per_month, n.ahead,$new$),
  jsonb_build_array($old$false as skipped, null::text as why$old$, $new$false as skipped, null::text as why,
           null::numeric as ahead, null::jsonb as buy$new$),
  jsonb_build_array($old$d.buy #>> '{ali,why}'$old$, $new$d.buy #>> '{ali,why}', d.ahead, d.buy$new$),
  jsonb_build_array($old$c.quantity) end, false, null::text$old$, $new$c.quantity) end, false, null::text, n.ahead,
           case when c.kind <> 'listing' then c.buy
                when c.listing ->> 'verdict' = 'match' and (c.listing ->> 'pack_size')::numeric > 0
                then jsonb_build_object('price', coalesce(c.buy -> 'price', n.buy -> 'price'), 'ali', c.official) end$new$),
  jsonb_build_array($old$'state', l.state, 'supplier', l.name))$old$, $new$'state', l.state, 'supplier', l.name,
                     'cash', jsonb_build_object('monthly', l.per_month, 'ahead', l.ahead, 'price', public.stock_sale_price_internal(p_tenant_id, l.buy),
                       'units', l.quantity, 'ali', l.buy -> 'ali',
                       'cost', case when public.stock_cart_ali_internal(l.website, l.name) and exists (select 1 from campaign)
                                    then l.listed else l.net end)))$new$),
  jsonb_build_array($old$coalesce(sums.needs,'[]'::jsonb)$old$, $new$coalesce(public.stock_payback_internal(sums.needs,
           case when campaign.coupons is null then 1 else coalesce(pay.total / nullif(sums.listed, 0), 0) end), '[]'::jsonb)$new$)));

-- Reutilizar la lectura de necesidades del carro. El total y la cantidad identifican
-- la cotización mientras se guarda una edición y llega la nueva lectura.
select pg_temp.patch_payback('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$return jsonb_build_object($old$, $new$return (with needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
  orders as materialized (select o.* from public.stock_orders_internal(v_tenant,
    (select coalesce(jsonb_agg(to_jsonb(n)), '[]'::jsonb) from needs n)) o where o.things > 0)
  select jsonb_build_object(
    'payback', (select jsonb_object_agg(o.supplier_id, jsonb_build_object(
                  'payable', o.payable, 'months', o.needs #> '{0,order_months}',
                  'lines', (select jsonb_object_agg(l ->> 'key', jsonb_build_array(l -> 'suggest', l -> 'payback_months'))
                              from jsonb_array_elements(o.needs) l where l ? 'payback_months')))
               from orders o where o.payable > 0),$new$),
  jsonb_build_array($old$           needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
           costs as$old$, $new$           costs as$new$),
  -- El pronóstico usa la misma línea. Si propone otra cantidad, se cotiza sola.
  jsonb_build_array($old$'late', late.orders,$old$, $new$'payback_months', case when proposed.units > 0 and not n.by_eye then
                 case when quoted.key is not null then quoted.months
                      when n.buy #>> '{ali,state}' is distinct from 'skipped' then
                        public.stock_payback_internal(jsonb_build_array(jsonb_build_object('key', n.need_key, 'cash', jsonb_build_object(
                          'monthly', n.per_month, 'ahead', n.have + n.on_site + n.coming, 'price', public.stock_sale_price_internal(v_tenant, n.buy),
                          'units', proposed.units, 'ali', n.buy -> 'ali', 'cost', public.stock_need_order_cost_internal(n.buy, proposed.units)))),
                          1) #> '{0,payback_months}' end end,
               'late', late.orders,$new$),
  jsonb_build_array($old$left join late on late.need_key = n.need_key$old$, $new$left join late on late.need_key = n.need_key
        cross join lateral (select coalesce(nullif(n.suggest, 0), n.topup) as units) proposed
        left join (select l ->> 'key' as key, (l ->> 'suggest')::integer as units,
                          case when count(*) = 1 then to_jsonb(max((l ->> 'payback_months')::numeric)) end as months
                     from orders o cross join lateral jsonb_array_elements(o.needs) l group by 1,2) quoted
          on quoted.key = n.need_key and quoted.units = proposed.units$new$),
  jsonb_build_array($old$line.need_key = n.need_key)), '[]'::jsonb));$old$, $new$line.need_key = n.need_key)), '[]'::jsonb)));$new$)));

-- El comprador y su respaldo reciben el plazo de esta cantidad, junto con lo
-- que deja por peso y la ganancia que ya se estimaba en riesgo al esperar.
select pg_temp.patch_payback('public.purchase_brief_internal(uuid,timestamptz)', jsonb_build_array(
  -- Descontar del total sólo lo que se sumó por reposición. Lo demás queda
  -- reservado para trabajos y compras manuales aun si no se cobra IVA aparte.
  jsonb_build_array($old$sum(goes.listed) from goes$old$, $new$sum(case when public.supplier_no_tax_internal(p_tenant_id, (goes.buy ->> 'supplier_id')::uuid)
                                               then goes.listed / 1.19 else goes.listed end) from goes$new$),
  jsonb_build_array($old$n.loses, n.buy, line.units,$old$, $new$n.loses, n.buy, line.units, line.payback_months, line.margin_per_peso, n.worth,$new$),
  jsonb_build_array($old$max((said.value ->> 'suggest')::integer) as units$old$, $new$max((said.value ->> 'suggest')::integer) as units,
                   max((said.value ->> 'payback_months')::numeric) as payback_months,
                   max((said.value ->> 'margin_per_peso')::numeric) as margin_per_peso$new$),
  jsonb_build_array($old$'wanted', goes.units,$old$, $new$'payback_months', coalesce(goes.payback_months, (again.data ->> 'payback_months')::numeric),
               'margin_per_peso', coalesce(goes.margin_per_peso, (again.data ->> 'margin_per_peso')::numeric), 'worth', goes.worth,
               'wanted', goes.units,$new$),
  -- Si ayer quedó fuera, hoy compite de nuevo con la primera cotización segura.
  -- Sin atribuirle el cupón de un pedido del que no forma parte.
  jsonb_build_array($old$limit 12) o) able on true),$old$, $new$limit 12) o) able on true
       left join lateral (
         select public.stock_payback_internal(jsonb_build_array(jsonb_build_object('key', goes.need_key,
                  'cash', jsonb_build_object('monthly', goes.per_month, 'ahead', goes.have + goes.coming, 'price', goes.buy -> 'price',
                    'units', goes.units, 'ali', q.buy -> 'ali',
                    'cost', public.stock_need_order_cost_internal(q.buy, goes.units)))), 1) -> 0 as data
           from (select jsonb_build_object('ali', jsonb_build_object('state','ok','units',o -> 'units','stock',o -> 'stock',
                   'pack_cost',o -> 'price','shipping_cost',o -> 'shipping')) as buy
                   from jsonb_array_elements(able.list) o where (o ->> 'trusted')::boolean limit 1) q
          where not goes.by_eye and goes.buy #>> '{ali,state}' = 'skipped' and public.aliexpress_buyable_internal(q.buy,goes.units)
       ) again on true),$new$)));

-- Si quedaron reposiciones fuera por caja, un saldo bastante mayor puede darles lugar. Por tramos de un cuarto: con el saldo al peso,
-- cada gasto anotado haría decidir el pedido de nuevo, y cada decisión se paga.
select pg_temp.patch_payback('public.purchase_picks_basis_internal(uuid,text,jsonb,numeric,boolean)', jsonb_build_array(
  jsonb_build_array($old$jsonb_build_array(p_base,$old$, $new$jsonb_build_array(p_base,
           case when p_plan -> 'left' @> '[{"kind":"not_worth"}]'::jsonb then floor(log(1.25, greatest(p_budget, 1))) end,$new$)));

-- Abrir el carro tardaba un segundo de más: esta cuenta se hacía para los mil productos y sirve sólo para los que se miraron en AliExpress.
-- Sin publicación mirada la respuesta siempre fue «nada»: así la base ni la llama.
alter function public.aliexpress_found_cost_internal(jsonb) strict;

commit;
