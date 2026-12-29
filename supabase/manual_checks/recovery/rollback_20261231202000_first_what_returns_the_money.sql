-- Vuelve atrás 20261231202000: la lista pide otra vez por P(se necesita) × margen ÷ costo, sin mirar la plata del mes.
-- Las funciones quedan como estaban y se sueltan las columnas nuevas; ninguna guarda algo que una persona haya puesto.
-- La app que lee `waits` y `tight_money` sigue andando: si no vienen, muestra la lista de antes.
-- Para volver sin desplegar basta el ajuste `stock_need_rule` = reach.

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

select pg_temp.patch_function('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$public.stock_forecast_enabled_internal(p_tenant_id) as enabled,
                                      public.stock_need_rule_internal(p_tenant_id) = 'return' as returns), incoming as ($old$,
$new$public.stock_forecast_enabled_internal(p_tenant_id) as enabled), incoming as ($new$),
  jsonb_build_array($old$mode.enabled, need.weekly_mean * quiet.rate as weekly_mean, need.weekly_variance * quiet.rate as weekly_variance,$old$,
$new$mode.enabled, need.weekly_mean, need.weekly_variance,$new$),
  jsonb_build_array($old$      from public.stock_needs need cross join mode
     cross join lateral (select case when mode.returns and need.quiet_weeks > 30 then 0.5 else 1 end as rate) quiet
$old$,
$new$      from public.stock_needs need cross join mode
$new$)));

select pg_temp.patch_function('public.refresh_stock_needs_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$  perform public.stock_lines_follow_product_internal(p_tenant_id);

  -- Cuánto lleva callado, sin contar las semanas en que no había con qué vender.
  update public.stock_needs need
     set quiet_weeks = quiet.weeks
    from (select week.need_key, (count(*) filter (where week.in_history and not week.stockout and week.w < sold.w))::integer as weeks
            from stock_need_weeks week
            join (select need_key, min(w) filter (where units > 0) as w from stock_need_weeks group by need_key) sold using (need_key)
           group by week.need_key) quiet
   where need.tenant_id = p_tenant_id and need.need_key = quiet.need_key and need.quiet_weeks is distinct from quiet.weeks;
$old$,
$new$  perform public.stock_lines_follow_product_internal(p_tenant_id);
$new$),
  jsonb_build_array($old$  insert into public.stock_need_runs as run (tenant_id, computed_at, bar, money)
  select p_tenant_id, v_started, today.bar, today.money from public.stock_need_bar_internal(p_tenant_id, v_started) today
  on conflict (tenant_id) do update set computed_at = excluded.computed_at, bar = excluded.bar, money = excluded.money;$old$,
$new$  insert into public.stock_need_runs as run (tenant_id, computed_at) values (p_tenant_id, v_started)
  on conflict (tenant_id) do update set computed_at = excluded.computed_at;$new$)));

select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($old$    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.loses, n.per_month,
$old$,
$new$    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.per_month,
$new$),
  jsonb_build_array($old$x.on_site, x.buy, x.worth, x.loses, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x$old$,
$new$x.on_site, x.buy, x.worth, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x$new$),
  jsonb_build_array($old$x.on_site, x.buy, x.worth, x.loses, x.per_month
              from jsonb_to_recordset$old$,
$new$x.on_site, x.buy, x.worth, x.per_month
              from jsonb_to_recordset$new$),
  jsonb_build_array($old$on_site numeric, buy jsonb, worth numeric, loses numeric, per_month numeric)) n$old$,
$new$on_site numeric, buy jsonb, worth numeric, per_month numeric)) n$new$),
  jsonb_build_array($old$    select n.need_key, n.label, n.state, n.gone, n.worth, n.loses, n.per_month,
           case$old$,
$new$    select n.need_key, n.label, n.state, n.gone, n.worth, n.per_month,
           case$new$),
  jsonb_build_array($old$false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month$old$,
$new$false as gone, null::numeric as worth, null::numeric as per_month$new$),
  jsonb_build_array($old$d.state, d.gone, d.worth, d.loses, d.per_month$old$,
$new$d.state, d.gone, d.worth, d.per_month$new$),
  jsonb_build_array($old$n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month$old$,
$new$n.state, coalesce(n.gone, false), n.worth, n.per_month$new$),
  jsonb_build_array($old$round(coalesce(sum(l.loses * l.net / l.quantity), 0))$old$,
$new$round(coalesce(sum(l.worth * l.net / l.quantity), 0))$new$)));

select pg_temp.patch_function('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    'tight_money', (select run.money from public.stock_need_runs run
                     where run.tenant_id = v_tenant and run.bar > 0.04 and public.stock_need_rule_internal(v_tenant) = 'return'),
$old$,
$new$    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
$new$),
  jsonb_build_array($old$'topup', nullif(n.topup, 0), 'waits', nullif(n.waits, false), 'buy', n.buy,$old$,
$new$'topup', nullif(n.topup, 0), 'buy', n.buy,$new$)));

select pg_temp.patch_function('public.stock_order_offers_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($old$    select n.need_key, n.label, n.state, n.have, n.have + n.on_site + n.coming as pos, n.suggest, n.worth as pays,
$old$,
$new$    select n.need_key, n.label, n.state, n.have, n.have + n.on_site + n.coming as pos, n.suggest,
$new$),
  jsonb_build_array($old$    select s.*, w.label, w.state, w.have, w.pays, w.usual_cost,$old$,
$new$    select s.*, w.label, w.state, w.have, w.usual_cost,$new$),
  jsonb_build_array($old$order by b.pays desc nulls last, b.gain desc, b.need_key$old$,
$new$order by b.state = 'none' desc, b.gain desc, b.need_key$new$)));

select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($old$           'group', case when r.waits then 'espera por plata' else (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place] end,$old$,
$new$           'group', (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place],$new$),
  jsonb_build_array($old$             case when r.waits then 'Vale la pena, pero la plata del mes alcanza para lo que la devuelve antes: espera' end,
             case when r.units > 0 and not r.by_eye then (
$old$,
$new$             case when r.units > 0 and not r.by_eye then (
$new$)));

drop function public.stock_needs_now_internal(uuid);
create function public.stock_needs_now_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, months numeric, state text, suggest integer, topup integer, buy jsonb, worth numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Qué pedir y cuánto se mira hasta la compra siguiente. La prioridad
  -- (worth) es de la primera unidad mirando sólo dos semanas más la
  -- demora: primero lo que se pierde antes. El límite de 60 es del
  -- pronóstico ordinario.
  with position as materialized (
    select p.*, p.have+p.on_site+p.coming as pos, (p.every_days+p.lead_days)/7.0 as horizon, (least(p.every_days,14)+p.lead_days)/7.0 as near
      from public.stock_need_position_internal(p_tenant_id) p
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
           case when p.enabled then coalesce(score.worth, 0) end as worth, coalesce(score.reach, 0) as reach, score.units
      from position p left join due using (need_key)
      cross join lateral (
        select case when p.enabled and not p.by_eye and p.rhythm <> 'order' and p.ratio > 0 then
                 ((public.stock_demand_tails_internal((p.m*p.near)::float8, (p.v*p.near)::float8, floor(p.pos)::int, 1))[1]*p.ratio::float8)::numeric end as worth,
               max(value) filter (where k = 1) as reach, count(*) filter (where paid >= 0.05 and filled = size) as units
          -- De a paquetes: el valor de cada uno es el promedio de sus unidades.
          from (select prob.k, box.size, prob.tail*p.ratio::float8 as value,
                       avg(prob.tail*p.ratio::float8) over pack as paid, count(*) over pack as filled
                  from (select greatest(case when p.buy #>> '{ali,state}' = 'ok' then (p.buy #>> '{ali,units}')::integer end, 1) as size) box
                  cross join unnest(case when p.enabled and not p.by_eye and p.rhythm <> 'order' and p.ratio > 0 then
            public.stock_demand_tails_internal((p.m*p.horizon)::float8, (p.v*p.horizon)::float8,
                                               floor(p.pos)::int, 60) end) with ordinality as prob(tail,k)
                window pack as (partition by (prob.k-1)/box.size)) unit
      ) score
  ), rows(need_key, label, family, by_eye, rhythm, chosen, min_units, note, per_month, used_year, last_used_on, have, negatives,
          on_site, coming, seen, seen_at, months, state, suggest, topup, buy, worth) as (
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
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
             -- A pedido no se propone solo. El mínimo que puso una persona sí se completa.
             case when f.rhythm = 'order' then greatest(ceil(coalesce(f.min_units, 0) - f.pos), 0)
                  when f.reach >= 0.10 or f.floor_units > 0 then greatest(f.floor_units, f.units, 1) else 0 end
           when f.rhythm = 'always' and f.have + f.on_site + f.coming < f.per_month * 1.25
             then greatest(ceil(f.per_month * 2), coalesce(f.min_units, 0)) - (f.have + f.on_site + f.coming)
           when f.have + f.on_site + f.coming < f.min_units then f.min_units - (f.have + f.on_site + f.coming)
           else 0 end::integer),
         public.stock_need_whole_packs_internal(f.buy, case
           when f.enabled then
             case when not f.by_eye and f.rhythm <> 'order' and f.reach < 0.10 and f.floor_units = 0
                  then f.units else 0 end
           when not f.by_eye and f.rhythm = 'always' and f.have + f.on_site + f.coming >= f.per_month * 1.25
             then greatest(ceil(f.per_month * 2) - (f.have + f.on_site + f.coming), 0)
           else 0 end::integer),
         f.buy, f.worth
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
         case when s.side > 1 then 0 else s.suggest end, case when s.side > 1 then 0 else s.topup end, s.buy, s.worth
    from sides s
$function$;
revoke all on function public.stock_needs_now_internal(uuid) from public, anon, authenticated, service_role;

drop function public.stock_need_bar_internal(uuid, timestamptz);
drop function public.stock_need_pays_internal(double precision, double precision, double precision, double precision, integer, integer);
drop function public.stock_need_rule_internal(uuid);
alter table public.stock_needs drop column quiet_weeks;
alter table public.stock_need_runs drop column bar, drop column money;
delete from public.company_settings where key = 'stock_need_rule';

commit;
