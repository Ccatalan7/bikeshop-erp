-- Primero se compra lo que devuelve la plata antes, y la vara se mueve con la que hay.
--
-- La lista pedía una unidad si P(se necesita) × margen ÷ costo pasaba de 0,05. Eso no mira cuánto demora en volver la
-- plata ni si este mes hay: proponía la segunda maza cara de algo que se vende una vez cada cuatro meses al lado de la
-- primera cadena. Y lo que vendió en menos de tres meses distintos del año quedaba fuera siempre, aunque fuera sano y
-- lento: con una venta cada cuatro meses, casi la mitad de los años pasa por azar.
--
-- 1. `stock_need_pays_internal`: lo que devuelve al mes cada peso puesto en la unidad k. Es la ganancia esperada de
--    tenerla hasta la compra siguiente, partida por su costo y por los meses que estaría parada. Con ventas al azar
--    (Poisson), ventas al mes × margen ÷ costo × T(k) ÷ (T(1) + … + T(k)), con T(k) = P(se piden k o más). La primera
--    unidad devuelve margen ÷ costo × lo que se vende al mes; cada una que se agrega, menos. Un paquete vale entero.
-- 2. `stock_need_bar_internal`: la vara. Se ponen las unidades de todas las necesidades de la que más devuelve a la que
--    menos y se corta donde se acaba la plata de una vuelta de proveedores (45 días): lo que queda del mes más la parte
--    que toca del siguiente, por la proporción de las compras que se va en estas cosas. Con holgura baja hasta 4 % al
--    mes, y nunca más abajo. La calcula la pasada de cada hora y queda en `stock_need_runs`: la lista no parpadea.
-- 3. `stock_needs_now_internal`: pide las unidades que alcanzan la vara, de cualquier ritmo menos lo que una persona
--    dejó «A pedido» (`rhythm` ya no lo dice por su cuenta). Lo que vale la pena y no alcanza va en `topup`: vuelve solo cuando hay más plata. `worth` es lo
--    que devuelve al mes la primera unidad y ordena la lista; `loses`, la ganancia que se arriesga en dos semanas.
-- 4. Lo que lleva más de 30 semanas sin venderse, habiendo con qué, cuenta la mitad (`stock_needs.quiet_weeks`). Antes
--    de eso el silencio es azar: con las ventas del taller, lo que llevaba de tres a siete meses callado se vendió
--    igual que lo demás.
--
-- `company_settings.stock_need_rule` = reach vuelve a la regla anterior, sin publicar.
--
-- Probado día por día, cada regla con su stock, sus compras y la plata que el mes tenía ese día, con las ventas reales y
-- con futuros sorteados, a la mitad del presupuesto, entero y con la mitad más.
--
-- Contrato y fuentes: docs/architecture/hoy-stock-y-precios.md «Primero lo que devuelve la plata».
-- Prueba: supabase/tests/first_what_returns_the_money.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231202000_first_what_returns_the_money.sql

begin;

set local lock_timeout = '3s';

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

alter table public.stock_needs add column quiet_weeks integer;
alter table public.stock_need_runs add column bar numeric, add column money numeric;
comment on column public.stock_needs.quiet_weeks is 'Semanas desde la última venta en que había con qué vender.';
comment on column public.stock_need_runs.bar is 'Lo que tiene que devolver al mes cada peso para que hoy se pida: la peor unidad que cabe en `money`.';
comment on column public.stock_need_runs.money is 'La plata de una vuelta de proveedores para lo que no puede faltar, con IVA.';

-- 1. La regla y lo que devuelve cada unidad.
create function public.stock_need_rule_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select case when exists (select 1 from public.company_settings setting
                            where setting.tenant_id = p_tenant_id and setting.key = 'stock_need_rule' and setting.value = 'reach')
              then 'reach' else 'return' end
$$;

create function public.stock_need_pays_internal(p_mean double precision, p_variance double precision, p_weeks double precision,
                                                p_ratio double precision, p_position integer, p_pack integer)
returns double precision[]
language plpgsql
immutable
strict
set search_path to 'pg_catalog'
as $$
declare
  v_units constant integer := greatest(60 / p_pack, 1) * p_pack;
  v_tails double precision[];
  v_pays double precision[] := array_fill(0::double precision, array[v_units]);
  -- Los meses que esa unidad estaría parada, por lo que se vende al mes: la suma de T(1) a T(k).
  v_parked double precision := 0;
  v_sold double precision := 0;
  v_held double precision := 0;
begin
  if p_mean <= 0 or p_ratio <= 0 or p_weeks <= 0 then return v_pays; end if;
  v_tails := public.stock_demand_tails_internal(p_mean * p_weeks, greatest(p_variance, p_mean) * p_weeks, 0, p_position + v_units);
  for k in 1 .. p_position loop
    v_parked := v_parked + v_tails[k];
  end loop;
  for k in 1 .. v_units loop
    v_parked := v_parked + v_tails[p_position + k];
    v_sold := v_sold + v_tails[p_position + k];
    v_held := v_held + v_parked;
    if k % p_pack = 0 then
      -- De un paquete no se compra un pedazo: todas sus unidades valen lo que vale entero.
      for unit in k - p_pack + 1 .. k loop
        v_pays[unit] := coalesce(p_ratio * p_mean * 4.345 * v_sold / nullif(v_held, 0), 0);
      end loop;
      v_sold := 0;
      v_held := 0;
    end if;
  end loop;
  return v_pays;
end
$$;

-- 2. Lo que lleva mucho callado cuenta la mitad.
select pg_temp.patch_function('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$public.stock_forecast_enabled_internal(p_tenant_id) as enabled), incoming as ($old$,
$new$public.stock_forecast_enabled_internal(p_tenant_id) as enabled,
                                      public.stock_need_rule_internal(p_tenant_id) = 'return' as returns), incoming as ($new$),
  jsonb_build_array($old$mode.enabled, need.weekly_mean, need.weekly_variance,$old$,
$new$mode.enabled, need.weekly_mean * quiet.rate as weekly_mean, need.weekly_variance * quiet.rate as weekly_variance,$new$),
  jsonb_build_array($old$      from public.stock_needs need cross join mode
$old$,
$new$      from public.stock_needs need cross join mode
     cross join lateral (select case when mode.returns and need.quiet_weeks > 30 then 0.5 else 1 end as rate) quiet
$new$)));

-- 3. La vara de hoy.
create function public.stock_need_bar_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns table(bar numeric, money numeric)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with month as materialized (
    select (asked.m ->> 'left')::numeric as remains, (asked.m #>> '{next,budget}')::numeric as next_budget, (asked.m #>> '{next,month}')::date as next_month,
           (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
      from (select public.purchase_month_internal(p_tenant_id, p_now) as m) asked
  ), part as (
    -- El resto de las compras del año se fue en otras cosas.
    select sum(line.net_amount) filter (where need.need_key is not null) / nullif(sum(line.net_amount), 0) as share
      from public.purchase_invoices invoice
      join public.purchase_invoice_lines line on line.purchase_invoice_id = invoice.id and line.tenant_id = invoice.tenant_id
      left join public.stock_need_products member on member.tenant_id = invoice.tenant_id and member.product_id = line.product_id
      left join public.stock_needs need on need.tenant_id = member.tenant_id and need.need_key = member.need_key and not need.by_eye
     where invoice.tenant_id = p_tenant_id and public.purchase_invoice_is_posted_internal(invoice.status) and invoice.date > p_now - interval '12 months'
  ), purse as (
    -- 45 días: lo más que pasa entre dos compras a un mismo proveedor (`stock_supplier_rhythm_internal`).
    select round(coalesce(part.share, 1) * (greatest(month.remains, 0) + month.next_budget * greatest(45 - (month.next_month - month.today), 0)
             / ((month.next_month + interval '1 month')::date - month.next_month))) as money
      from month cross join part
  ), units as materialized (
    select p.need_key, unit.k, unit.pays, (p.buy ->> 'cost')::numeric * case when public.supplier_no_tax_internal(p_tenant_id, (p.buy ->> 'supplier_id')::uuid) then 1 else 1.19 end as cost
      from public.stock_need_position_internal(p_tenant_id) p
      left join public.stock_need_choices choice on choice.tenant_id = p_tenant_id and choice.need_key = p.need_key
     cross join lateral unnest(public.stock_need_pays_internal(p.m::float8, p.v::float8, (p.every_days + p.lead_days) / 7.0::float8, p.ratio::float8,
             floor(p.have + p.on_site + p.coming)::integer,
             greatest(case when p.buy #>> '{ali,state}' = 'ok' then (p.buy #>> '{ali,units}')::integer end, 1))) with ordinality unit(pays, k)
     where p.enabled and not p.by_eye and (choice.rhythm = 'order') is not true and p.ratio > 0 and p.m > 0 and p.buy is not null and unit.pays >= 0.04
  ), spent as (
    select units.pays, sum(units.cost) over (order by units.pays desc, units.need_key, units.k rows unbounded preceding) as total from units
  )
  select case when purse.money is null or (select coalesce(max(spent.total), 0) from spent) <= purse.money then 0.04
              -- Si no cabe ninguna, tampoco se pide ninguna.
              else (floor(coalesce((select min(spent.pays) from spent where spent.total <= purse.money),
                                   (select 2 * max(spent.pays) from spent)) * 1000000) / 1000000)::numeric end, purse.money
    from purse
$$;

select pg_temp.patch_function('public.refresh_stock_needs_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$  perform public.stock_lines_follow_product_internal(p_tenant_id);
$old$,
$new$  perform public.stock_lines_follow_product_internal(p_tenant_id);

  -- Cuánto lleva callado, sin contar las semanas en que no había con qué vender.
  update public.stock_needs need
     set quiet_weeks = quiet.weeks
    from (select week.need_key, (count(*) filter (where week.in_history and not week.stockout and week.w < sold.w))::integer as weeks
            from stock_need_weeks week
            join (select need_key, min(w) filter (where units > 0) as w from stock_need_weeks group by need_key) sold using (need_key)
           group by week.need_key) quiet
   where need.tenant_id = p_tenant_id and need.need_key = quiet.need_key and need.quiet_weeks is distinct from quiet.weeks;
$new$),
  jsonb_build_array($old$  insert into public.stock_need_runs as run (tenant_id, computed_at) values (p_tenant_id, v_started)
  on conflict (tenant_id) do update set computed_at = excluded.computed_at;$old$,
$new$  insert into public.stock_need_runs as run (tenant_id, computed_at, bar, money)
  select p_tenant_id, v_started, today.bar, today.money from public.stock_need_bar_internal(p_tenant_id, v_started) today
  on conflict (tenant_id) do update set computed_at = excluded.computed_at, bar = excluded.bar, money = excluded.money;$new$)));

-- 4. Qué pedir. Dos columnas más: lo que se arriesga, que antes era la prioridad, y si espera por plata.
drop function public.stock_needs_now_internal(uuid);
create function public.stock_needs_now_internal(p_tenant_id uuid)
returns table(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric,
              last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamptz, months numeric, state text,
              suggest integer, topup integer, buy jsonb, worth numeric, loses numeric, waits boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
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
$$;

-- 5. Lo que se arriesga por esperar sigue midiéndose en dos semanas, no con la prioridad.
select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($old$    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.per_month,
$old$, $new$    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.loses, n.per_month,
$new$),
  jsonb_build_array($old$x.on_site, x.buy, x.worth, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x$old$, $new$x.on_site, x.buy, x.worth, x.loses, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x$new$),
  jsonb_build_array($old$x.on_site, x.buy, x.worth, x.per_month
              from jsonb_to_recordset$old$, $new$x.on_site, x.buy, x.worth, x.loses, x.per_month
              from jsonb_to_recordset$new$),
  jsonb_build_array($old$on_site numeric, buy jsonb, worth numeric, per_month numeric)) n$old$,
                    $new$on_site numeric, buy jsonb, worth numeric, loses numeric, per_month numeric)) n$new$),
  jsonb_build_array($old$    select n.need_key, n.label, n.state, n.gone, n.worth, n.per_month,
           case$old$, $new$    select n.need_key, n.label, n.state, n.gone, n.worth, n.loses, n.per_month,
           case$new$),
  jsonb_build_array($old$false as gone, null::numeric as worth, null::numeric as per_month$old$,
                    $new$false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month$new$),
  jsonb_build_array($old$d.state, d.gone, d.worth, d.per_month$old$, $new$d.state, d.gone, d.worth, d.loses, d.per_month$new$),
  jsonb_build_array($old$n.state, coalesce(n.gone, false), n.worth, n.per_month$old$, $new$n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month$new$),
  jsonb_build_array($old$round(coalesce(sum(l.worth * l.net / l.quantity), 0))$old$, $new$round(coalesce(sum(l.loses * l.net / l.quantity), 0))$new$)));

-- 6. La app recibe si algo espera por plata y, sólo si no alcanza para todo, con cuánta se contó.
select pg_temp.patch_function('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
$old$, $new$    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    'tight_money', (select run.money from public.stock_need_runs run
                     where run.tenant_id = v_tenant and run.bar > 0.04 and public.stock_need_rule_internal(v_tenant) = 'return'),
$new$),
  jsonb_build_array($old$'topup', nullif(n.topup, 0), 'buy', n.buy,$old$, $new$'topup', nullif(n.topup, 0), 'waits', nullif(n.waits, false), 'buy', n.buy,$new$)));

-- 7. «También lo vende» ofrece lo mismo que pide la lista, en su orden.
select pg_temp.patch_function('public.stock_order_offers_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($old$    select n.need_key, n.label, n.state, n.have, n.have + n.on_site + n.coming as pos, n.suggest,
$old$, $new$    select n.need_key, n.label, n.state, n.have, n.have + n.on_site + n.coming as pos, n.suggest, n.worth as pays,
$new$),
  jsonb_build_array($old$    select s.*, w.label, w.state, w.have, w.usual_cost,$old$, $new$    select s.*, w.label, w.state, w.have, w.pays, w.usual_cost,$new$),
  jsonb_build_array($old$order by b.state = 'none' desc, b.gain desc, b.need_key$old$, $new$order by b.pays desc nulls last, b.gain desc, b.need_key$new$)));

-- 8. El asistente dice por qué algo espera.
select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($old$           'group', (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place],$old$,
                    $new$           'group', case when r.waits then 'espera por plata' else (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place] end,$new$),
  jsonb_build_array($old$             case when r.units > 0 and not r.by_eye then (
$old$, $new$             case when r.waits then 'Vale la pena, pero la plata del mes alcanza para lo que la devuelve antes: espera' end,
             case when r.units > 0 and not r.by_eye then (
$new$)));

do $acl$
declare
  v_function text;
begin
  foreach v_function in array array['stock_need_rule_internal(uuid)', 'stock_need_pays_internal(double precision, double precision, double precision, double precision, integer, integer)',
                                    'stock_need_bar_internal(uuid, timestamptz)', 'stock_needs_now_internal(uuid)']
  loop
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role', v_function);
  end loop;
end
$acl$;

commit;
