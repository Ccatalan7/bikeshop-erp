begin;
set local lock_timeout = '5s';

-- Lo que no puede faltar. La serie se arma al clasificar las fichas. Existencias,
-- encargos, plazos y decisiones se vuelven a leer al abrir la lista.
create table public.stock_supplier_cycles (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  every_days integer not null check (every_days between 1 and 365),
  lead_days integer not null check (lead_days between 0 and 365),
  decided_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, supplier_id)
);

create table public.stock_events (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 80),
  day date not null check (extract(year from day) between 2000 and 2100),
  starts_on date not null,
  ends_on date not null,
  annual boolean not null,
  source text not null check (length(btrim(source)) between 1 and 200),
  decided_by uuid references auth.users(id) on delete set null,
  dismissed boolean not null default false,
  updated_at timestamptz not null default clock_timestamp(),
  check (starts_on <= ends_on and greatest(ends_on, day) - least(starts_on, day) < 90)
);
create unique index stock_events_name_year on public.stock_events
  (tenant_id, public.stock_need_fold_internal(btrim(name)), extract(year from day)) where not dismissed;

alter table public.stock_events enable row level security;
alter table public.stock_supplier_cycles enable row level security;
revoke all on public.stock_events, public.stock_supplier_cycles from public, anon, authenticated, service_role;
comment on table public.stock_events is
  'Fechas en que se vende distinto (una peregrinación, una feria). Valen las filas con dismissed en falso. Las semanas que tocan starts_on a ends_on no cuentan para el ritmo normal; annual repite la fecha cada año.';
comment on table public.stock_supplier_cycles is
  'Cada cuántos días se le pide a un proveedor (every_days) y cuántos demora en llegar (lead_days), dicho por una persona. Sin fila se usan 14 y 7.';

alter table public.stock_needs
  add column weekly_mean numeric,
  add column weekly_variance numeric,
  add column raw_weekly_mean numeric,
  add column untracked boolean not null default false,
  add column week_history jsonb not null default '[]',
  add column event_history jsonb not null default '[]';
comment on column public.stock_needs.weekly_mean is
  'Unidades por semana sin las semanas de evento ni las agotadas. Por 4,345 da el mes.';
comment on column public.stock_needs.raw_weekly_mean is
  'Unidades por semana con los eventos adentro. No es el ritmo con que se compra.';
comment on column public.stock_needs.untracked is
  'Ninguna ficha de la necesidad lleva stock: se mira en el estante, no en las existencias.';

-- No mezclar generaciones durante el primer recálculo. El cron ya existente
-- toma también los talleres sin actividad. 'off' devuelve el cálculo anterior.
create function public.stock_forecast_enabled_internal(p_tenant_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select s.value = 'on' from public.company_settings s
                    where s.tenant_id = p_tenant_id and s.key = 'stock_forecast_mode'), true)
     and not exists (select 1 from public.stock_needs n
                      where n.tenant_id = p_tenant_id and n.weekly_mean is null)
$$;

-- Una excepción de un año manda también si fue descartada. La ventana mantiene
-- sus días relativos al evento, incluso al pasar de diciembre a enero.
create function public.stock_event_calendar_internal(p_tenant_id uuid, p_from date, p_to date)
returns table(id uuid, name text, day date, starts_on date, ends_on date, annual boolean, source text)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with instances as (
    select e.*, public.stock_need_fold_internal(e.name) as key, y,
           y - extract(year from e.day)::int as delta
      from public.stock_events e
      cross join generate_series(extract(year from p_from)::int - 1, extract(year from p_to)::int + 1) y
     where e.tenant_id = p_tenant_id and (y = extract(year from e.day) or (e.annual and not e.dismissed))
  ), picked as (
    select distinct on (key, y) i.*, (i.day + make_interval(years => delta))::date as occurrence
      from instances i
     order by key, y, (delta = 0) desc, dismissed, (delta > 0) desc, abs(delta)
  )
  select p.id, p.name, p.occurrence, p.occurrence + (p.starts_on - p.day),
         p.occurrence + (p.ends_on - p.day), p.annual, p.source
    from picked p
   where not p.dismissed and p.occurrence + (p.starts_on - p.day) <= p_to
     and p.occurrence + (p.ends_on - p.day) >= p_from
$$;

-- Para un mismo horizonte basta una pasada por la masa de probabilidad.
-- Tras sumar P(D=k-1), lo que queda es P(D>=k). Empezar con log P(0)
-- evita perder la distribución entera en necesidades de mucha rotación.
create function public.stock_demand_tails_internal(
  p_mean double precision, p_variance double precision, p_position integer, p_count integer
) returns double precision[] language plpgsql immutable strict
set search_path = pg_catalog as $$
declare
  tails double precision[] := array_fill(0::float8, array[p_count]);
  k bigint := 0;
  log_mass float8;
  remaining float8 := 1;
  rate float8;
  shape float8;
  poisson boolean := p_variance <= p_mean;
begin
  if p_mean <= 0 or p_count <= 0 then return tails; end if;
  if poisson then
    log_mass := -p_mean;
  else
    rate := p_mean / p_variance;
    shape := p_mean * rate / (1 - rate);
    log_mass := shape * ln(rate);
  end if;
  while k < p_position::bigint + p_count loop
    k := k + 1;
    if log_mass > -700 then remaining := greatest(0, remaining - exp(log_mass)); end if;
    exit when remaining < 1e-13 or (k > p_mean and log_mass < -70);
    if k > p_position then tails[(k - p_position)::int] := remaining; end if;
    log_mass := log_mass + ln(case when poisson then p_mean / k
                              else (shape + (k - 1)) * (1 - rate) / k end);
  end loop;
  return tails;
end
$$;

-- Desde 20261220080000 la recuperación de un trabajo exige una decisión
-- por tabla. Como stock_need_choices, los plazos y el calendario pertenecen
-- a la compra vigente. Una recuperación no sustituye esas decisiones.
do $policy$
declare
  owner_function regprocedure := to_regprocedure('public.workshop_backup_policy_internal()');
  previous text;
  anchor text := $before$('Conteos, reservas y compromisos actuales.$before$;
  extra text := $after$('Los plazos y eventos de compra siguen vigentes al recuperar un trabajo.', array[
      'stock_supplier_cycles', 'stock_events']),
    $after$;
begin
  if owner_function is not null then
    previous := pg_get_functiondef(owner_function);
    if position(anchor in previous) = 0 then
      raise exception 'Revisar la política de respaldo del inventario antes de agregar las tablas de compras';
    end if;
    execute replace(previous, anchor, extra || anchor);
  end if;
end
$policy$;

CREATE OR REPLACE FUNCTION public.refresh_stock_needs_internal(p_tenant_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_started timestamptz := clock_timestamp();
  v_today date := (v_started at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_first_sale date;
  v_from date;
begin
  -- Los comandos de eventos y el cron no pueden publicar series cruzadas.
  perform pg_advisory_xact_lock(hashtextextended('stock-needs:' || p_tenant_id, 0));
  select coalesce((min(i.date) at time zone v_zone)::date, v_today) into v_first_sale
    from public.sales_invoices i
   where i.tenant_id = p_tenant_id and public.sales_invoice_is_sale_internal(i.status, i.voided_at);
  select least(v_today-391, min(e.starts_on)) into v_from
    from public.stock_event_calendar_internal(p_tenant_id, v_today-730, v_today) e where e.ends_on < v_today;

  create temporary table stock_need_goods on commit drop as
    select g.product_id, x.need_key, x.label, x.family,
           (p.created_at at time zone v_zone)::date as created_on, p.track_stock is not false as tracked
      from public.stock_need_facts_internal(p_tenant_id) g
      join public.products p on p.id = g.product_id and p.tenant_id = p_tenant_id
      cross join lateral public.stock_need_internal(g.family, g.name, g.facts) x;

  create temporary table stock_need_lines on commit drop as
    select coalesce(p.merged_into_product_id, p.id) as product_id, p.is_service, p.name, i.id as invoice_id,
           (i.date at time zone v_zone)::date as sold_on,
           (item.value->>'quantity')::numeric as quantity
      from public.sales_invoices i
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join public.products p on p.tenant_id = i.tenant_id and p.id::text = item.value->>'product_id'
     where i.tenant_id = p_tenant_id and i.date >= (v_from::timestamp at time zone v_zone)
       and i.date < ((v_today + 1)::timestamp at time zone v_zone)
       and public.sales_invoice_is_sale_internal(i.status, i.voided_at)
       and coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$';

  create temporary table stock_need_usage on commit drop as
    select g.need_key, l.invoice_id, l.sold_on, l.quantity from stock_need_lines l join stock_need_goods g using (product_id)
    union all
    select used.need_key, l.invoice_id, l.sold_on, l.quantity * used.units
      from stock_need_lines l
      cross join lateral (select public.stock_need_fold_internal(l.name) as n) s
      cross join lateral (values
        ('piola:freno', case when s.n ~ 'fundas y piolas' and s.n ~ 'freno' then 1 when s.n ~ 'cambio de piola' then 0.5 end),
        ('piola:cambio', case when s.n ~ 'fundas y piolas' and s.n ~ '(de|y) cambios' then 1 when s.n ~ 'cambio de piola' then 0.5 end),
        ('funda:freno', case when s.n ~ 'fundas y piolas' and s.n ~ 'freno' then 1 end),
        ('funda:cambio', case when s.n ~ 'fundas y piolas' and s.n ~ '(de|y) cambios' then 1 end),
        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end)) used(need_key, units)
     where l.is_service and used.units is not null;

  analyze stock_need_goods;
  analyze stock_need_usage;

  -- Intervalos conocidos, nunca reconstruidos desde la cantidad de hoy. Un
  -- movimiento sin saldo corta la prueba. Si hay varias fichas, deben estar
  -- agotadas todas, los siete días, en la zona horaria del taller.
  -- El piso de ocho se aplica al denominador, sin importar ventas
  -- anteriores al alta de las fichas.
  create temporary table stock_need_weeks on commit drop as
  with weeks as (
    select w, v_today - 6 - 7*w as first_day, v_today - 7*w as last_day
      from generate_series(0, 55) w
  ), calendar as materialized (
    select * from public.stock_event_calendar_internal(p_tenant_id, v_today - 391, v_today)
  ), movements as (
    select m.product_id, m.stock_after,
           lead(m.stock_before, 1, 0) over chronology as next_before,
           (m.date at time zone v_zone)::date as d,
           lead((m.date at time zone v_zone)::date, 1, v_today+1)
             over chronology as next_d
      from public.stock_movements m join stock_need_goods g on g.product_id = m.product_id
     where m.tenant_id = p_tenant_id and m.date <= v_started
    window chronology as (partition by m.product_id order by m.date, m.created_at, m.id)
  ), depleted as (
    select product_id, range_agg(daterange(greatest(d+1, v_today-391), next_d, '[)')) as days
      from movements
     where stock_after <= 0 and next_before <= 0 and next_d > greatest(d+1, v_today-391)
     group by product_id
  ), products as (
    select g.need_key, g.product_id, g.created_on, g.tracked, d.days
      from stock_need_goods g left join depleted d using (product_id)
  ), coverage as (
    select p.need_key, w.w, w.first_day, w.last_day,
           bool_and(p.tracked and coalesce(p.days @> daterange(w.first_day,w.last_day+1), false))
             filter (where p.created_on is null or p.created_on <= w.last_day) is true as empty,
           w.last_day >= greatest(v_first_sale, min(p.created_on)) as in_history
      from products p cross join weeks w group by p.need_key, w.w, w.first_day, w.last_day
  ), sales as (
    select u.need_key, (v_today - u.sold_on)/7 as w, sum(u.quantity) as units,
           count(distinct u.invoice_id)::int as receipts
      from stock_need_usage u where u.sold_on >= v_today - 391 and u.quantity > 0
     group by u.need_key, (v_today - u.sold_on)/7
  ), flags as (
    select c.need_key, c.w, c.first_day, coalesce(s.units, 0) as units,
           coalesce(s.receipts, 0) as receipts, ev.name as event,
           c.empty and s.units is null as stockout,
           c.in_history and c.w < 52 as in_history
      from coverage c left join sales s using (need_key, w)
      left join lateral (
        select string_agg(e.name, ', ' order by e.day, e.name) as name
          from calendar e where e.starts_on <= c.last_day and e.ends_on >= c.first_day
      ) ev on true
  ), ranked as (
    select f.*,
           count(*) filter (where in_history and event is null) over (partition by need_key) as normal,
           count(*) filter (where in_history and event is null and stockout)
             over (partition by need_key order by w) as lost
      from flags f
  )
  select r.*, not (stockout and lost <= least(normal/2, normal - 8)) as keep_stock,
         in_history and event is null and not (stockout and lost <= least(normal/2, normal - 8)) as included
    from ranked r;

  create temporary table stock_need_rates on commit drop as
  with stats as (
    select need_key,
           coalesce(sum(units) filter (where included), 0) / greatest(8, count(*) filter (where included)) as m,
           coalesce(sum(units*units) filter (where included), 0) as squares,
           greatest(8, count(*) filter (where included)) as n,
           coalesce(sum(units) filter (where in_history and (event is not null or keep_stock)), 0)
             / greatest(8, count(*) filter (where in_history and (event is not null or keep_stock))) as raw_m,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'from', first_day, 'units', units, 'event', event, 'stockout', stockout,
             'receipts', receipts, 'included', included)) order by w desc) as weeks
      from stock_need_weeks group by need_key
  ), events as (
    -- Una semana tocada sale del ritmo. Para atribuir ventas sólo cuenta
    -- la ventana exacta, y una boleta con varias líneas sigue siendo una.
    select e.name, e.day, e.starts_on, e.ends_on, u.need_key, sum(u.quantity) as units,
           count(distinct u.invoice_id) as receipts
      from public.stock_event_calendar_internal(p_tenant_id, v_today - 730, v_today) e
      join stock_need_usage u on u.sold_on between e.starts_on and e.ends_on
     where u.quantity > 0 and e.ends_on < v_today
     group by e.name, e.day, e.starts_on, e.ends_on, u.need_key
  ), history as (
    select e.need_key, jsonb_agg(jsonb_build_object(
             'name', e.name, 'day', e.day, 'starts_on', e.starts_on, 'ends_on', e.ends_on,
             'units', e.units, 'receipts', e.receipts, 'normal', b.units,
             'qualifies', e.receipts >= 3 and e.units >= 3*b.units) order by e.day desc, e.name) as events
      from events e join stats s using (need_key)
      cross join lateral (select s.m*(e.ends_on-e.starts_on+1)/7 as units) b
     group by e.need_key
  )
  select s.*, greatest(s.m, (s.squares - s.n*s.m*s.m)/(s.n - 1)) as variance,
         coalesce(h.events, '[]'::jsonb) as events
    from stats s left join history h using (need_key);

  insert into public.stock_needs as need (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, last_used_on, rhythm,
      weekly_mean, weekly_variance, raw_weekly_mean, untracked, week_history, event_history)
  select p_tenant_id, g.need_key, g.label, g.family, g.family = 'Insumos',
         coalesce(u.year, 0), coalesce(u.quarter, 0), coalesce(u.months, 0), u.last_on,
         case when coalesce(u.months, 0) >= 6 or coalesce(u.year, 0) >= 12 then 'always'
              when coalesce(u.months, 0) >= 3 then 'sometimes' else 'order' end,
         r.m, r.variance, r.raw_m, g.untracked, r.weeks, r.events
    from (select need_key, min(label) as label, min(family) as family, bool_and(not tracked) as untracked
            from stock_need_goods group by need_key) g
    join stock_need_rates r using (need_key)
    left join (select need_key, sum(quantity) as year, sum(quantity) filter (where sold_on > v_today - 91) as quarter,
                      count(distinct date_trunc('month', sold_on)) as months, max(sold_on) as last_on
                 from stock_need_usage where sold_on >= v_today - 365 group by need_key) u using (need_key)
  on conflict (tenant_id, need_key) do update
     set label = excluded.label, family = excluded.family, by_eye = excluded.by_eye, used_year = excluded.used_year,
         used_quarter = excluded.used_quarter, used_months = excluded.used_months, last_used_on = excluded.last_used_on,
         rhythm = excluded.rhythm, weekly_mean = excluded.weekly_mean, weekly_variance = excluded.weekly_variance,
         raw_weekly_mean = excluded.raw_weekly_mean, untracked = excluded.untracked,
         week_history = excluded.week_history, event_history = excluded.event_history
   where (need.label, need.family, need.by_eye, need.used_year, need.used_quarter, need.used_months, need.last_used_on, need.rhythm,
          need.weekly_mean, need.weekly_variance, need.raw_weekly_mean, need.untracked, need.week_history, need.event_history)
         is distinct from (excluded.label, excluded.family, excluded.by_eye, excluded.used_year, excluded.used_quarter,
                           excluded.used_months, excluded.last_used_on, excluded.rhythm,
          excluded.weekly_mean, excluded.weekly_variance, excluded.raw_weekly_mean, excluded.untracked, excluded.week_history, excluded.event_history);

  insert into public.stock_need_products as member (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
  select p_tenant_id, g.product_id, g.need_key, coalesce(sold.units, 0), bought.bought_on, bought.cost, bought.supplier_id
    from stock_need_goods g
    left join (select product_id, sum(quantity) as units from stock_need_lines where sold_on >= v_today - 365 group by product_id) sold using (product_id)
    left join lateral (
      select invoice.date::date as bought_on, invoice.supplier_id, round(line.net_amount / line.quantity) as cost
        from public.purchase_invoice_lines line
        join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
       where line.tenant_id = p_tenant_id and line.product_id = g.product_id and line.quantity > 0 and line.net_amount > 0
         and invoice.status in ('received', 'paid')
       order by invoice.date desc limit 1) bought on true
  on conflict (tenant_id, product_id) do update
     set need_key = excluded.need_key, sold_year = excluded.sold_year, bought_on = excluded.bought_on,
         bought_cost = excluded.bought_cost, supplier_id = excluded.supplier_id
   where (member.need_key, member.sold_year, member.bought_on, member.bought_cost, member.supplier_id)
         is distinct from (excluded.need_key, excluded.sold_year, excluded.bought_on, excluded.bought_cost, excluded.supplier_id);

  -- Un producto archivado, unido o reclasificado deja de cubrir lo que cubría.
  delete from public.stock_need_products member
   where member.tenant_id = p_tenant_id and not exists (select 1 from stock_need_goods g where g.product_id = member.product_id);
  delete from public.stock_needs need
   where need.tenant_id = p_tenant_id and not exists (select 1 from stock_need_goods g where g.need_key = need.need_key);

  drop table stock_need_goods, stock_need_lines, stock_need_usage, stock_need_weeks, stock_need_rates;
  insert into public.stock_need_runs as run (tenant_id, computed_at) values (p_tenant_id, v_started)
  on conflict (tenant_id) do update set computed_at = excluded.computed_at;
  return (select count(*) from public.stock_needs need where need.tenant_id = p_tenant_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.refresh_stock_needs_all_internal()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid;
  v_last timestamptz;
  v_done integer := 0;
begin
  for v_tenant in select t.id from public.tenants t where t.is_active loop
    select run.computed_at into v_last from public.stock_need_runs run where run.tenant_id = v_tenant;
    if v_last is null or v_last < clock_timestamp() - interval '20 hours'
       or public.tenant_business_date(v_tenant, v_last) <> public.tenant_business_date(v_tenant, clock_timestamp())
       or exists (select 1 from public.stock_needs n where n.tenant_id = v_tenant and n.weekly_mean is null)
       or exists (select 1 from public.stock_movements m where m.tenant_id = v_tenant and (m.updated_at > v_last or m.created_at > v_last))
       or exists (select 1 from public.products p where p.tenant_id = v_tenant and p.updated_at > v_last)
       or exists (select 1 from public.spec_facts f where f.tenant_id = v_tenant and f.updated_at > v_last)
       or exists (select 1 from public.sales_invoices i where i.tenant_id = v_tenant and i.updated_at > v_last)
       or exists (select 1 from public.purchase_invoices i where i.tenant_id = v_tenant and i.updated_at > v_last) then
      perform public.refresh_stock_needs_internal(v_tenant);
      v_done := v_done + 1;
    end if;
  end loop;
  return v_done;
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_position_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, buy jsonb, enabled boolean, m numeric, v numeric, every_days integer, lead_days integer, ratio numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with mode as materialized (select public.stock_forecast_enabled_internal(p_tenant_id) as enabled), incoming as (
    select coalesce(member.need_key, guess.need_key) as need_key,
           coalesce(sum(line.quantity) filter (where not line.delivered), 0) as coming,
           coalesce(sum(line.quantity) filter (where line.delivered), 0) as on_site
      from public.supplier_incoming_lines_internal(p_tenant_id) line
      left join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member
        on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, line.product_id)
      left join lateral public.stock_need_internal(
        public.stock_need_text_family_internal(line.description), line.description, null) guess on member.need_key is null
     group by 1
  ), held as (
    select c.product_id, sum(c.quantity) as quantity
      from public.active_inventory_commitments_v1 c where c.tenant_id = p_tenant_id group by c.product_id
  ), shelf as (
    select member.need_key,
           sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0) - coalesce(held.quantity, 0), 0))::integer as have,
           (count(*) filter (where coalesce(product.stock_quantity, product.inventory_qty, 0) < 0))::integer as negatives
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join held on held.product_id = member.product_id
     where member.tenant_id = p_tenant_id
     group by member.need_key
  ), jobs as (
    -- Lo que ya es de un trabajo que sigue adelante (20261218034000).
    select member.need_key, sum(line.wanted) as units
      from public.job_parts_lines_internal(p_tenant_id) line
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = line.product_id
     group by member.need_key
  ), buying as (
    -- Qué pedir: lo que más se vendió entre lo que se compró hace menos de un
    -- año y medio; si nada, lo último que se compró.
    select distinct on (member.need_key) member.need_key,
           case when product.price > 0 and coalesce(member.bought_cost, product.cost) > 0
                then greatest(product.price / 1.19 / coalesce(member.bought_cost, product.cost) - 1, 0) end as ratio,
           case when member.bought_on is not null then jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'sku', product.sku,
             'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
             'supplier_id', supplier.id, 'supplier', supplier.name)) end as buy
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
     where member.tenant_id = p_tenant_id
     order by member.need_key, (member.bought_on > current_date - 540) desc nulls last,
              member.sold_year desc, member.bought_on desc nulls last, member.product_id
  ), looked as (
    select distinct on (c.need_key) c.need_key, c.seen, c.created_at
      from public.stock_need_checks c where c.tenant_id = p_tenant_id
     order by c.need_key, c.created_at desc
  ), facts as materialized (
    select need.need_key, need.label, need.family, need.by_eye or (mode.enabled and need.untracked) as by_eye, coalesce(choice.rhythm, need.rhythm) as rhythm,
           choice.rhythm is not null or choice.min_units is not null as chosen, choice.min_units, choice.note,
           case when mode.enabled then need.weekly_mean * 4.345
                else round(greatest(need.used_year / 12, need.used_quarter / 3), 1) end as per_month, need.used_year, need.last_used_on,
           greatest(coalesce(shelf.have, 0) - coalesce(jobs.units, 0), 0)::integer as have, coalesce(shelf.negatives, 0) as negatives,
           greatest(coalesce(incoming.on_site, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0), 0), 0) as on_site,
           greatest(coalesce(incoming.coming, 0) - greatest(coalesce(jobs.units, 0) - coalesce(shelf.have, 0) - coalesce(incoming.on_site, 0), 0), 0) as coming,
           -- Lo que se vio hace más de un mes ya no dice nada.
           case when looked.created_at > clock_timestamp() - interval '30 days' then looked.seen end as seen,
           looked.created_at as seen_at, buying.buy, mode.enabled, need.weekly_mean, need.weekly_variance,
           coalesce(c.every_days, 14) as every_days, coalesce(c.lead_days, 7) as lead_days, buying.ratio
      from public.stock_needs need cross join mode
      left join public.stock_need_choices choice on choice.tenant_id = need.tenant_id and choice.need_key = need.need_key
      left join shelf on shelf.need_key = need.need_key
      left join incoming on incoming.need_key = need.need_key
      left join jobs on jobs.need_key = need.need_key
      left join buying on buying.need_key = need.need_key
      left join public.stock_supplier_cycles c on c.tenant_id = need.tenant_id and c.supplier_id = (buying.buy->>'supplier_id')::uuid
      left join looked on looked.need_key = need.need_key
     where need.tenant_id = p_tenant_id
  ), medians as (
    select family, percentile_cont(0.5) within group (order by ratio)::numeric as median
      from facts where ratio is not null group by family
  )
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at, f.buy, f.enabled,
         f.weekly_mean, f.weekly_variance, f.every_days, f.lead_days, coalesce(f.ratio, medians.median, 1)
    from facts f left join medians using (family)
$function$;

-- El pico se compara con las OTRAS semanas. Una señal sin explicar sigue
-- participando en el ritmo. Sólo un evento anotado cambia la serie.
create function public.stock_event_candidates_internal(p_tenant_id uuid)
returns table(need_key text, label text, week_start date, units numeric, receipts int, probability double precision)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with weeks as (
    select n.need_key, n.label, w.*,
           sum(w.units) over group_weeks as total, sum(w.units*w.units) over group_weeks as squares,
           count(*) over group_weeks - 1 as others
      from public.stock_needs n
      cross join lateral jsonb_to_recordset(n.week_history)
        as w("from" date, units numeric, receipts int, included boolean)
     where n.tenant_id = p_tenant_id and w.included
    window group_weeks as (partition by n.need_key)
  ), unusual as materialized (
    select w.need_key, w.label, w."from", w.units, w.receipts,
           (public.stock_demand_tails_internal(b.m::float8,
             greatest(b.m, (w.squares - w.units*w.units - w.others*b.m*b.m)/(w.others-1))::float8,
             ceil(w.units)::int - 1, 1))[1] as probability
      from weeks w cross join lateral (select (w.total - w.units)/nullif(w.others, 0) as m) b
     where w.receipts >= 4 and w.others >= 7 and w.units > 0
  )
  select * from unusual u where u.probability < 0.00001
$$;

-- Última edición terminada, no el máximo histórico. Si no hubo ventas
-- atribuibles en esa edición, no se hereda el pico de un año anterior.
create function public.stock_event_targets_internal(p_tenant_id uuid)
returns table(need_key text, event_id uuid, name text, day date, starts_on date, ends_on date,
              target numeric, today date)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with clock as (select public.tenant_business_date(p_tenant_id, statement_timestamp()) as d),
  calendar as materialized (
    select e.*, public.stock_need_fold_internal(e.name) as key, c.d
      from clock c cross join lateral public.stock_event_calendar_internal(p_tenant_id, c.d - 730, c.d + 365) e
  ), previous as (
    select distinct on (key) key, day from calendar where ends_on < d order by key, day desc
  )
  select n.need_key, e.id, e.name, e.day, e.starts_on, e.ends_on,
         h.units - h.normal + n.weekly_mean*(e.ends_on - e.starts_on + 1)/7, e.d
    from public.stock_needs n
    cross join lateral jsonb_to_recordset(n.event_history)
      as h(name text, day date, units numeric, normal numeric, qualifies boolean)
    join previous p on p.key = public.stock_need_fold_internal(h.name) and p.day = h.day
    join calendar e on e.key = p.key and e.ends_on >= e.d
   where n.tenant_id = p_tenant_id and h.qualifies
$$;

create function public.stock_event_gap_internal(p_target numeric, p_days int, p_week numeric, p_position numeric)
returns integer language sql immutable set search_path = pg_catalog as $$
  select greatest(0, ceil(p_target - greatest(0, p_position - p_week*greatest(p_days, 0)/7)))::integer
$$;

create function public.stock_event_orders_internal(p_tenant_id uuid)
returns table(need_key text, event_id uuid, name text, day date, starts_on date, ends_on date,
              order_by date, units int, due boolean)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select p.need_key, t.event_id, t.name, t.day, t.starts_on, t.ends_on, t.starts_on - p.lead_days - 7,
         public.stock_event_gap_internal(t.target, t.starts_on - t.today, p.m, p.have+p.on_site+p.coming),
         t.starts_on - p.lead_days - 7 < t.today + p.every_days
    from public.stock_event_targets_internal(p_tenant_id) t
    join public.stock_need_position_internal(p_tenant_id) p using (need_key)
   where p.enabled and not p.by_eye and p.rhythm <> 'order' and t.day - p.lead_days >= t.today
$$;

drop function public.stock_needs_now_internal(uuid);
CREATE OR REPLACE FUNCTION public.stock_needs_now_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, label text, family text, by_eye boolean, rhythm text, chosen boolean, min_units integer, note text, per_month numeric, used_year numeric, last_used_on date, have integer, negatives integer, on_site numeric, coming numeric, seen text, seen_at timestamp with time zone, months numeric, state text, suggest integer, topup integer, buy jsonb, worth numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- La prioridad depende de la primera unidad, la cantidad de la última
  -- que cruza el umbral. El límite de 60 es del pronóstico ordinario.
  with position as materialized (
    select p.*, p.have+p.on_site+p.coming as pos, (p.every_days+p.lead_days)/7.0 as horizon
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
           case when p.enabled then coalesce(score.worth, 0) end as worth, score.units
      from position p left join due using (need_key)
      cross join lateral (
        select max(value) filter (where k = 1)::numeric as worth, count(*) filter (where value >= 0.05) as units
          from unnest(case when p.enabled and not p.by_eye and p.rhythm <> 'order' and p.ratio > 0 then
            public.stock_demand_tails_internal((p.m*p.horizon)::float8, (p.v*p.horizon)::float8,
                                               floor(p.pos)::int, 60) end) with ordinality as prob(tail,k)
          cross join lateral (select prob.tail*p.ratio::float8 as value) unit
      ) score
  )
  select f.need_key, f.label, f.family, f.by_eye, f.rhythm, f.chosen, f.min_units, f.note, f.per_month, f.used_year,
         f.last_used_on, f.have, f.negatives, f.on_site, f.coming, f.seen, f.seen_at,
         case when not f.by_eye and f.per_month > 0 then round((f.have + f.on_site + f.coming) / f.per_month, 1) end,
         case
           when f.by_eye then case f.seen when 'none' then 'none' when 'low' then 'low' when 'plenty' then 'ok' else 'unseen' end
           when f.have + f.on_site <= 0 then 'none'
           when f.per_month > 0 and f.have + f.on_site < f.per_month then 'low'
           when f.have >= 6 and f.have > f.per_month * 12 then 'over'
           else 'ok' end,
         case
           when f.by_eye then
             case when f.rhythm = 'always' and f.seen in ('none', 'low') and f.on_site + f.coming <= 0
                  then greatest(ceil(f.per_month * 3), 1, case when f.enabled then f.min_units end) else 0 end
           when f.enabled then
             -- A pedido no se propone solo. El mínimo que puso una persona sí se completa.
             case when f.rhythm = 'order' then greatest(ceil(coalesce(f.min_units, 0) - f.pos), 0)
                  when f.worth >= 0.10 or f.floor_units > 0 then greatest(f.floor_units, f.units) else 0 end
           when f.rhythm = 'always' and f.have + f.on_site + f.coming < f.per_month * 1.25
             then greatest(ceil(f.per_month * 2), coalesce(f.min_units, 0)) - (f.have + f.on_site + f.coming)
           when f.have + f.on_site + f.coming < f.min_units then f.min_units - (f.have + f.on_site + f.coming)
           else 0 end::integer,
         case
           when f.enabled then
             case when not f.by_eye and f.rhythm <> 'order' and f.worth < 0.10 and f.floor_units = 0
                  then f.units else 0 end
           when not f.by_eye and f.rhythm = 'always' and f.have + f.on_site + f.coming >= f.per_month * 1.25
             then greatest(ceil(f.per_month * 2) - (f.have + f.on_site + f.coming), 0)
           else 0 end::integer,
         f.buy, f.worth
    from facts f
$function$;

-- Una ficha, un voto por campo. Un conjunto de opciones se compara completo,
-- por código y sin importar el orden en que lo marcó la persona. Las filas
-- técnicas conservan juntas sus medidas (un ancho pertenece a un solo aro).
create or replace function public.stock_need_fit_internal(p_tenant_id uuid, p_need_key text)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $fit$
  with members as materialized (
    select p.id, p.name, public.spec_template_resolution_internal_v1(
             p.tenant_id, p.category_id, p.spec_template_id) template_id
      from public.stock_need_products m
      join public.products p on p.tenant_id = m.tenant_id and p.id = m.product_id
     where m.tenant_id = p_tenant_id and m.need_key = p_need_key
       and p.is_active and p.merged_into_product_id is null
       and not coalesce(p.is_service, false) and not coalesce(p.is_set, false)
  ), fields as (
    -- El alcance nulo es la pieza entera. Un campo de un miembro del kit
    -- pertenece a ese miembro. El índice de la ficha garantiza un solo voto.
    select m.id product_id, d.id definition_id, f.id fact_id,
           f.value_number, f.value_boolean, f.value_text, f.value_json,
           d.validation_rules->'rows_schema' row_schema,
           coalesce(t.form_contract->'semantic_roles'->>d.key = 'compatibility',
                    d.is_compatibility_relevant) decisive
      from members m
      join public.spec_facts f on f.subject_id = m.id and f.tenant_id = p_tenant_id
       and f.subject_type = 'product' and f.subject_scope is null
      join public.spec_definitions d on d.id = f.spec_definition_id and d.is_mechanic_visible
       and (d.tenant_id is null or d.tenant_id = p_tenant_id)
      left join public.spec_templates t on t.id = m.template_id
     where coalesce(t.form_contract->'roles'->>d.key, '') <> 'legacy'
       and coalesce(t.form_contract->'semantic_roles'->>d.key, '') not in ('legacy', 'evidence')
       and (m.template_id is null or exists (
         select 1 from public.spec_template_fields tf
          where tf.template_id = m.template_id and tf.spec_definition_id = d.id
            and (tf.tenant_id is null or tf.tenant_id = p_tenant_id)))
  ), readings as (
    select f.product_id, f.definition_id, f.decisive,
           coalesce(o.codes, r.configurations, to_jsonb(f.value_number), to_jsonb(f.value_boolean),
                    to_jsonb(btrim(f.value_text))) reading,
           coalesce(o.labels, case when r.configurations is not null then
                      public.spec_rows_display_internal_v1(f.row_schema, r.configurations) end,
                    replace(trim_scale(f.value_number)::text, '.', ','),
                    case f.value_boolean when true then 'Sí' when false then 'No' end,
                    btrim(f.value_text)) display_value
      from fields f
      left join lateral (
        select jsonb_agg(v.code order by v.code) codes,
               string_agg(coalesce(nullif(btrim(v.display_label), ''), v.label), ' o '
                          order by v.sort_order, v.code) labels
          from public.spec_fact_values fv
          left join public.spec_definition_values v on v.id = fv.value_id and v.is_active
           and v.spec_definition_id = f.definition_id and (v.tenant_id is null or v.tenant_id = p_tenant_id)
         where fv.fact_id = f.fact_id
        having count(*) = count(v.id) and bool_and(public.spec_rule_known_internal_v1(to_jsonb(v.label)))
      ) o on true
      left join lateral (
        select jsonb_build_object('rows', jsonb_agg(jsonb_build_object('values', e->'values')
                                              order by e->'values')) configurations
          from jsonb_array_elements(case when jsonb_typeof(f.value_json->'rows') = 'array'
                                     then f.value_json->'rows' else '[]'::jsonb end) rows_of_fact(e)
         where jsonb_typeof(f.row_schema->'columns') = 'array'
        having count(*) > 0 and bool_and(case when jsonb_typeof(e->'values') = 'object' then
          e->'values' <> '{}'::jsonb and not exists (
            select from jsonb_each(e->'values') cell
             where not public.spec_rule_known_internal_v1(cell.value))
          else false end)
      ) r on true
  ), known as materialized (
    select * from readings where public.spec_rule_known_internal_v1(to_jsonb(display_value))
  ), votes as (
    select definition_id, reading, min(display_value) display_value, bool_and(decisive) decisive,
           count(*) matches, sum(count(*)) over (partition by definition_id) written
      from known group by definition_id, reading
  ), total as (
    select count(*) products from members
  )
  select jsonb_build_object('products', total.products,
    'facts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'key', d.key, 'label', d.label, 'value', v.display_value,
        'unit', case when d.data_type <> 'json' then nullif(btrim(d.unit), '') end,
        'matches', v.matches, 'written', v.written, 'decisive', v.decisive)
        order by v.decisive desc, v.matches desc, v.written desc, d.sort_order, d.label, d.key, d.id)
        from votes v join public.spec_definitions d on d.id = v.definition_id
       where v.written * 2 >= total.products and v.matches * 4 >= v.written * 3
    ), '[]'::jsonb),
    'missing', coalesce((
      select jsonb_agg(jsonb_build_object('product_id', m.id, 'name', m.name) order by m.name, m.id)
        from members m where not exists (select from known k where k.product_id = m.id)
    ), '[]'::jsonb))
    from total
$fit$;
revoke all on function public.stock_need_fit_internal(uuid, text) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.stock_needs_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'forecast_enabled', public.stock_forecast_enabled_internal(v_tenant),
    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    -- A quién se le compra y en qué chat se le pide.
    'suppliers', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', s.id, 'name', s.name, 'chat', chat.data->>'conversation_id',
               'window_open', nullif((chat.data->>'last_inbound_at')::timestamptz > clock_timestamp() - interval '24 hours', false)))
               order by s.name)
        from (select distinct member.supplier_id from public.stock_need_products member
               where member.tenant_id = v_tenant and member.bought_on > current_date - 540) used
        join public.suppliers s on s.id = used.supplier_id and s.tenant_id = v_tenant
        cross join lateral (select public.supplier_order_chat_internal(v_tenant, s.id) as data) chat), '[]'::jsonb),
    'needs', coalesce((
      with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant))
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'key', n.need_key, 'label', n.label, 'family', n.family, 'by_eye', n.by_eye, 'rhythm', n.rhythm, 'chosen', n.chosen,
               'min_units', n.min_units, 'note', n.note, 'per_month', n.per_month, 'used_year', n.used_year,
               'last_used_on', n.last_used_on, 'have', n.have, 'negatives', nullif(n.negatives, 0), 'on_site', nullif(n.on_site, 0),
               'coming', nullif(n.coming, 0), 'seen', n.seen, 'seen_at', n.seen_at, 'months', n.months, 'state', n.state,
               'worth', n.worth, 'suggest', nullif(n.suggest, 0), 'topup', nullif(n.topup, 0), 'buy', n.buy,
               'asks', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', ask.ask_id, 'quantity', ask.quantity,
                          'asked_at', ask.asked_at, 'supplier', supplier.name)) order by ask.asked_at)
                   from asks ask
                   left join public.suppliers supplier on supplier.id = ask.supplier_id and supplier.tenant_id = v_tenant
                  where ask.need_key = n.need_key),
               'products', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                          'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                          'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
                          'supplier', supplier.name, 'supplier_id', supplier.id))
                        order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name)
                   from public.stock_need_products member
                   join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                   left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
                  where member.tenant_id = v_tenant and member.need_key = n.need_key
                    and (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                         or member.bought_on > current_date - 540))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n), '[]'::jsonb));
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_check_v1(p_key text, p_seen text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  if not exists (select 1 from public.stock_needs need where need.tenant_id = v_tenant and need.need_key = p_key and (need.by_eye or (need.untracked and public.stock_forecast_enabled_internal(v_tenant)))) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  insert into public.stock_need_checks (tenant_id, need_key, seen, actor) values (v_tenant, p_key, p_seen, auth.uid());
end;
$function$;

create function public.stock_team_tenant_internal()
returns uuid language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  t uuid := public.user_tenant_id();
begin
  if t is null or not public.messaging_is_staff_in_tenant(t) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  return t;
end
$$;

create function public.stock_need_detail_v1(p_key text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  detail jsonb;
begin
  select jsonb_build_object(
    'key', n.need_key, 'weeks', n.week_history, 'per_month', p.per_month,
    'raw_per_month', n.raw_weekly_mean * 4.345, 'every_days', p.every_days, 'lead_days', p.lead_days,
    'supplier_id', p.buy->>'supplier_id', 'fit', public.stock_need_fit_internal(t, p_key),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.event_id, 'name', e.name, 'day', e.day,
          'starts_on', e.starts_on, 'ends_on', e.ends_on, 'order_by', e.starts_on - p.lead_days - 7,
          'units', public.stock_event_gap_internal(e.target, e.starts_on - e.today, p.m, p.have+p.on_site+p.coming))
          order by e.starts_on, e.name)
        from public.stock_event_targets_internal(t) e
       where e.need_key = p_key and p.enabled and not p.by_eye and p.rhythm <> 'order'
         and e.day - p.lead_days >= e.today), '[]'::jsonb)
  ) into detail
    from public.stock_needs n join public.stock_need_position_internal(t) p using (need_key)
   where n.tenant_id = t and n.need_key = p_key;
  if detail is null then raise exception 'stock_need_unknown' using errcode = '22023'; end if;
  return detail;
end
$$;

create function public.stock_events_v1()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  d date := public.tenant_business_date(t, statement_timestamp());
begin
  return jsonb_build_object(
    'events', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'day', e.day,
          'starts_on', e.starts_on, 'ends_on', e.ends_on, 'annual', e.annual, 'source', e.source,
          'original_day', o.day, 'original_starts_on', o.starts_on, 'original_ends_on', o.ends_on)
          order by e.ends_on < d, case when e.ends_on < d then d - e.ends_on else e.starts_on - d end, e.name)
        from public.stock_event_calendar_internal(t, d-391, d+365) e
        join public.stock_events o on o.id = e.id and o.tenant_id = t), '[]'::jsonb),
    'candidates', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.need_key, 'label', a.label, 'from', a.week_start,
          'units', a.units, 'receipts', a.receipts) order by a.week_start desc, a.label)
        from public.stock_event_candidates_internal(t) a), '[]'::jsonb));
end
$$;

create function public.stock_supplier_cycle_save_v1(p_supplier_id uuid, p_every_days int, p_lead_days int)
returns void language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
begin
  if not exists (select from public.suppliers where tenant_id = t and id = p_supplier_id) then
    raise exception 'stock_supplier_unknown' using errcode = '22023';
  end if;
  insert into public.stock_supplier_cycles(tenant_id, supplier_id, every_days, lead_days, decided_by)
    values(t, p_supplier_id, p_every_days, p_lead_days, auth.uid())
    on conflict (tenant_id, supplier_id) do update
      set every_days = excluded.every_days, lead_days = excluded.lead_days,
          decided_by = excluded.decided_by, updated_at = clock_timestamp();
end
$$;

create function public.stock_event_save_v1(
  p_name text, p_day date, p_starts_on date, p_ends_on date, p_annual boolean, p_source text, p_id uuid default null
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
  e public.stock_events;
begin
  if p_id is null then
    insert into public.stock_events(tenant_id, name, day, starts_on, ends_on, annual, source, decided_by)
      values (t, btrim(p_name), p_day, p_starts_on, p_ends_on, p_annual, btrim(p_source), auth.uid())
      returning * into e;
  else
    update public.stock_events set name = btrim(p_name), day = p_day, starts_on = p_starts_on,
           ends_on = p_ends_on, annual = p_annual, source = btrim(p_source), decided_by = auth.uid(),
           updated_at = clock_timestamp()
     where tenant_id = t and id = p_id and not dismissed returning * into e;
    if not found then raise exception 'stock_event_unknown' using errcode = '22023'; end if;
  end if;
  perform public.refresh_stock_needs_internal(t);
  return jsonb_build_object('id', e.id, 'name', e.name, 'day', e.day, 'starts_on', e.starts_on,
                            'ends_on', e.ends_on, 'annual', e.annual, 'source', e.source);
end
$$;

create function public.stock_event_dismiss_v1(p_id uuid)
returns void language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  t uuid := public.stock_team_tenant_internal();
begin
  update public.stock_events set dismissed = true, decided_by = auth.uid(), updated_at = clock_timestamp()
   where tenant_id = t and id = p_id and not dismissed;
  if not found then raise exception 'stock_event_unknown' using errcode = '22023'; end if;
  perform public.refresh_stock_needs_internal(t);
end
$$;

revoke all on function
  public.stock_team_tenant_internal(), public.stock_forecast_enabled_internal(uuid),
  public.stock_event_calendar_internal(uuid,date,date),
  public.stock_demand_tails_internal(double precision,double precision,integer,integer),
  public.stock_need_position_internal(uuid), public.stock_event_candidates_internal(uuid),
  public.stock_event_targets_internal(uuid), public.stock_event_gap_internal(numeric,int,numeric,numeric),
  public.stock_event_orders_internal(uuid), public.stock_needs_now_internal(uuid),
  public.stock_need_detail_v1(text), public.stock_events_v1(),
  public.stock_supplier_cycle_save_v1(uuid,int,int), public.stock_event_dismiss_v1(uuid),
  public.stock_event_save_v1(text,date,date,date,boolean,text,uuid)
from public, anon, authenticated, service_role;
grant execute on function
  public.stock_need_detail_v1(text), public.stock_events_v1(),
  public.stock_supplier_cycle_save_v1(uuid,int,int), public.stock_event_dismiss_v1(uuid),
  public.stock_event_save_v1(text,date,date,date,boolean,text,uuid)
to authenticated;

-- El mismo orden en Hoy y el asistente.
CREATE OR REPLACE FUNCTION public.agent_today_stock_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamp with time zone, fresh_at timestamp with time zone, data jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with needs as materialized (
    select * from public.stock_needs_now_internal(p_tenant_id)
  ), week as (
    select to_char(p_now at time zone public.workshop_time_zone_internal(p_tenant_id), 'IYYY-"W"IW') as w,
           public.tenant_business_date(p_tenant_id, p_now) as d
  ), eye as (
    select n.* from needs n
     where n.by_eye and n.rhythm = 'always' and coalesce(n.seen_at, '-infinity') < p_now - interval '7 days'
  ), short as (
    select n.* from needs n where not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
  ), wanted as (
    select n.*, n.suggest * coalesce((n.buy->>'cost')::numeric, 0) as net,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from needs n where n.suggest > 0
  )
  select 'stock:check:' || week.w, 'stock_check', 'calm', 'shop', 42::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', (select count(*) from eye),
           'needs', (select jsonb_agg(jsonb_build_object('key', e.need_key, 'label', e.label) order by e.used_year desc, e.label) from eye e))
    from week where exists (select 1 from eye)
  union all
  select 'stock:short:' || week.w, 'stock_short', 'calm', 'shop', 44, null, null,
         jsonb_build_object('count', (select count(*) from short),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', s.need_key, 'label', s.label, 'state', s.state,
                              'have', s.have, 'coming', nullif(s.coming + s.on_site, 0), 'per_month', s.per_month))
                              order by s.state = 'low', s.per_month desc) from short s))
    from week where exists (select 1 from short)
  union all
  select 'stock:buy:' || week.d, 'stock_buy', case when exists (select 1 from wanted w where w.gone) then 'first' else 'calm' end,
         'shop', case when exists (select 1 from wanted w where w.gone) then 2 else 4 end, null, null,
         jsonb_build_object('count', (select count(*) from wanted), 'net', (select sum(w.net) from wanted w),
           'suppliers', (select count(distinct w.buy->>'supplier_id') from wanted w),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', w.need_key, 'label', w.label, 'suggest', w.suggest,
                              'state', w.state, 'supplier', w.buy->>'supplier')) order by
                              w.worth desc nulls last,
                              case when w.worth is null then w.gone else w.state = 'none' end desc,
                              w.per_month desc, w.label, w.need_key) from wanted w))
    from week where exists (select 1 from wanted)
$function$;

CREATE OR REPLACE FUNCTION public.assistant_list_stock_needs_v1(p_query text, p_scope text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_tenant uuid;
  v_words text[];
  v_items jsonb;
  v_total integer;
  v_calendar jsonb;
  v_day date;
  v_forecast boolean;
  v_headers jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_scope is null or p_scope not in ('to_order', 'running_out', 'shelf', 'surplus', 'all')
     or p_limit is null or p_limit not between 1 and 20
     or (p_query is not null and (btrim(p_query) = '' or octet_length(p_query) > 240)) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  -- «cámaras 27,5» encuentra «Cámara 27.5, válvula auto».
  select coalesce(array_agg(distinct case when length(w) > 4 then regexp_replace(w, 'e?s$', '') else w end), '{}')
    into v_words
    from regexp_split_to_table(public.stock_need_fold_internal(p_query), '[^a-z0-9.]+') w
   where length(w) > 1 and w not in ('de', 'del', 'la', 'las', 'el', 'los', 'para', 'con', 'que', 'hay', 'nos', 'me', 'falta', 'faltan', 'queda', 'quedan');
  v_day := public.tenant_business_date(v_tenant, statement_timestamp());
  v_forecast := public.stock_forecast_enabled_internal(v_tenant);
  with needs as materialized (
    select n.*, case
             when n.suggest > 0 then 1
             when n.topup > 0 then 2
             when n.by_eye and n.state = 'unseen' then 3
             when n.state in ('none', 'low') then 4
             when n.state = 'over' then 5 else 6 end as place,
           greatest(n.suggest, n.topup) as units
      from public.stock_needs_now_internal(v_tenant) n
     where case p_scope
             when 'to_order' then n.suggest > 0 or n.topup > 0
             when 'running_out' then not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
             when 'shelf' then n.by_eye
             when 'surplus' then n.state = 'over'
             else true end
       and not exists (
             select 1 from unnest(v_words) w
              where position(w in public.stock_need_fold_internal(concat_ws(' ', n.label, n.family, n.buy->>'supplier',
                      (select string_agg(p.name, ' ') from public.stock_need_products m
                         join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                        where m.tenant_id = v_tenant and m.need_key = n.need_key)))) = 0)
  ), ranked as (
    select needs.*, row_number() over (order by place,
             case when place in (1, 2) then worth end desc nulls last,
             (state = 'none') desc,
             case when p_scope = 'surplus' then -months end, per_month desc, label, need_key) as ordinal,
           sum(suggest * coalesce((buy->>'cost')::numeric, 0)) over () as must_net,
           count(*) filter (where suggest > 0) over () as must_count
      from needs
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'need', r.label,
           'group', (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place],
           'detail', concat_ws(', ',
             case when r.by_eye then case r.seen when 'plenty' then 'visto: harto' when 'low' then 'visto: poco' when 'none' then 'visto: nada'
                                                 else 'nadie lo ha mirado este mes' end
                  when r.have <= 0 then 'no queda' when r.have = 1 then 'queda 1' else 'quedan ' || r.have end,
             case when r.coming > 0 then 'vienen ' || r.coming::integer end,
             case when r.on_site > 0 then r.on_site::integer || ' en una caja sin ingresar' end,
             case when r.per_month > 0 then 'se van ' || replace(trim_scale(round(r.per_month, 2))::text, '.', ',') || ' al mes' end,
             case when r.months >= 24 then 'alcanza para ' || round(r.months / 12) || ' años'
                  when r.months >= 2 then 'alcanza para ' || round(r.months) || ' meses'
                  when r.months * 4.3 >= 1.5 then 'alcanza para ' || round(r.months * 4.3) || ' semanas'
                  when r.months > 0 then 'alcanza para una semana' end,
             case r.rhythm when 'sometimes' then 'se usa a veces' when 'order' then 'sólo a pedido' end),
           'worth', r.worth,
           'orderUnits', r.units,
           'orderNet', round(r.units * coalesce((r.buy->>'cost')::numeric, 0)),
           'product', r.buy->>'name',
           'supplierName', r.buy->>'supplier',
           'mustOrderCount', case when r.ordinal = 1 then r.must_count end,
           'mustOrderNet', case when r.ordinal = 1 then round(r.must_net) end) order by r.ordinal)
           filter (where r.ordinal <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from ranked r;
  -- La base se publica antes del gateway. El anterior exige el sobre
  -- exacto y sus nueve campos. Esta cabecera sólo negocia la proyección.
  if v_headers is not null and v_headers ->> 'x-vinabike-stock-calendar' is distinct from '1' then
    select coalesce(jsonb_agg(i - 'worth' order by ord), '[]'::jsonb) into v_items
      from jsonb_array_elements(v_items) with ordinality t(i,ord);
    return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
  end if;
  -- El calendario cubre todo el taller, incluso si lo buscado no necesita
  -- reposición. Los totales y el límite de las filas siguen contando necesidades.
  with upcoming as (
    select c.*, row_number() over (order by c.day, c.name, c.id) as ord
      from public.stock_event_calendar_internal(v_tenant, v_day, v_day + 365) c
  ), orders as (
    select o.*, n.label,
           row_number() over (order by o.order_by, o.day, o.name, o.need_key) as ord
      from public.stock_event_orders_internal(v_tenant) o
      join public.stock_needs n on n.tenant_id = v_tenant and n.need_key = o.need_key
     where v_forecast and o.units > 0
  ), anomalies as (
    select a.*, row_number() over (order by a.week_start desc, a.probability, a.need_key) as ord
      from public.stock_event_candidates_internal(v_tenant) a where v_forecast
  )
  select jsonb_build_object(
    'priority', case when v_forecast then 'worth_desc' else 'legacy' end,
    'upcomingCount', (select count(*) from upcoming),
    'upcoming', coalesce((select jsonb_agg(jsonb_build_object(
        'event', e.name, 'day', e.day, 'startsOn', e.starts_on, 'endsOn', e.ends_on, 'annual', e.annual)
        order by e.ord) from upcoming e where e.ord <= 10), '[]'::jsonb),
    'orderCount', (select count(*) from orders),
    'orders', coalesce((select jsonb_agg(jsonb_build_object(
        'event', o.name, 'day', o.day, 'need', left(o.label, 120), 'orderBy', o.order_by,
        'units', o.units, 'due', o.due) order by o.ord) from orders o where o.ord <= 10), '[]'::jsonb),
    'unexplainedCount', (select count(*) from anomalies),
    'unexplained', coalesce((select jsonb_agg(jsonb_build_object(
        'need', left(a.label, 120), 'startsOn', a.week_start, 'units', a.units, 'receipts', a.receipts)
        order by a.ord) from anomalies a where a.ord <= 10), '[]'::jsonb)
  ) into v_calendar;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total)
    || jsonb_build_object('stockCalendar', v_calendar);
end;
$function$;

-- Confirmación, tarjeta y recibo del evento de compras.
CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_business_result', 'read', 'allowed', 6),
    ('cut_business', 'read', 'allowed', 62),
    ('check_available_funds', 'read', 'allowed', 1),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('explore_data', 'read', 'allowed', 20),
    ('query_data', 'read', 'allowed', 200),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_stock_event', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

alter table public.assistant_approvals
  drop constraint if exists assistant_approvals_action_name_check;
alter table public.assistant_approvals
  add constraint assistant_approvals_action_name_check
  check (action_name in ('create_task', 'update_diagnosis', 'add_workshop_item', 'create_problem_report', 'create_stock_event'));

-- Sólo se congela la propuesta. La confirmación del operador llama al
-- mismo comando de stock que la pantalla y verifica la fila resultante.
create or replace function public.assistant_prepare_stock_event_v1(
  p_name text,
  p_day date,
  p_starts_on date,
  p_ends_on date,
  p_annual boolean,
  p_source text,
  p_run_id uuid,
  p_provider_attempt_no integer,
  p_provider_call_hash text,
  p_arguments_hash text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth', 'extensions', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_authority record;
  v_run record;
  v_attempt record;
  v_existing record;
  v_approval record;
  v_payload jsonb;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if not public.messaging_is_staff_in_tenant(v_authority.tenant_id) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  v_payload := jsonb_build_object('name', btrim(p_name), 'day', p_day,
    'startsOn', p_starts_on, 'endsOn', p_ends_on, 'annual', p_annual, 'source', btrim(p_source));
  if p_day is null or p_starts_on is null or p_ends_on is null or p_annual is null
     or p_day not between date '2000-01-01' and date '2100-12-31'
     or p_starts_on > p_ends_on or greatest(p_ends_on, p_day) - least(p_starts_on, p_day) >= 90
     or length(btrim(coalesce(p_name, ''))) not between 1 and 80
     or length(btrim(coalesce(p_source, ''))) not between 1 and 200
     -- La tarjeta debe mostrar todo lo que se aprueba, sin recortes.
     or octet_length(btrim(p_name)) > 160 or octet_length(btrim(p_source)) > 500
     or coalesce(p_provider_call_hash, '') !~ '^[0-9a-f]{64}$'
     or coalesce(p_arguments_hash, '') !~ '^[0-9a-f]{64}$'
     or p_provider_attempt_no is null or p_provider_attempt_no not between 1 and 42 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;

  select run.id, run.tenant_id, run.actor_user_id, run.thread_id
  into v_run
  from public.assistant_runs run
  where run.id = p_run_id
    and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint
    and run.status in ('running', 'waiting_tool')
    and run.expires_at > statement_timestamp();
  if not found then
    raise exception 'Assistant run is unavailable' using errcode = '42501';
  end if;
  select attempt.id into v_attempt
  from public.assistant_provider_attempts attempt
  where attempt.run_id = v_run.id
    and attempt.attempt_no = p_provider_attempt_no
    and attempt.status = 'succeeded'
    and attempt.finish_reason = 'tool_calls';
  if not found then
    raise exception 'Assistant provider attempt is unavailable'
      using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(
    'assistant:prepare-stock-event:' || v_run.id::text || ':' || p_provider_call_hash, 0
  ));
  select approval.id, approval.action_name, approval.state,
    approval.expires_at, approval.arguments_hash, approval.action_payload,
    approval.authority_fingerprint
  into v_existing
  from public.assistant_approvals approval
  where approval.run_id = v_run.id
    and approval.provider_call_hash = p_provider_call_hash
  for update;
  if found then
    if v_existing.action_name <> 'create_stock_event' or v_existing.arguments_hash <> p_arguments_hash
       or v_existing.action_payload <> v_payload
       or v_existing.authority_fingerprint <> v_authority.authority_fingerprint then
      raise exception 'AI preparation idempotency conflict' using errcode = '22023';
    end if;
    v_approval := v_existing;
  else
    insert into public.assistant_approvals (
      tenant_id, actor_user_id, thread_id, run_id, provider_attempt_id,
      provider_call_hash, arguments_hash, authority_fingerprint,
      action_name, action_payload, created_at, expires_at
    ) values (
      v_run.tenant_id, v_run.actor_user_id, v_run.thread_id, v_run.id,
      v_attempt.id, p_provider_call_hash, p_arguments_hash,
      v_authority.authority_fingerprint, 'create_stock_event', v_payload,
      statement_timestamp(), statement_timestamp() + interval '10 minutes'
    ) returning id, action_name, state, expires_at, arguments_hash,
      action_payload, authority_fingerprint into v_approval;
  end if;

  return jsonb_build_object(
    'authorityTenantId', v_authority.tenant_id,
    'asOf', statement_timestamp(),
    'status', 'success',
    'items', jsonb_build_array(v_payload || jsonb_build_object(
      'approvalId', v_approval.id,
      'action', v_approval.action_name,
      'state', v_approval.state,
      'expiresAt', to_char(v_approval.expires_at at time zone 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    )),
    'resultCount', 1,
    'hasMore', false
  );
end;
$function$;

revoke all on function public.assistant_prepare_stock_event_v1(text, date, date, date, boolean, text, uuid, integer, text, text)
  from public, anon, authenticated, service_role;
grant execute on function public.assistant_prepare_stock_event_v1(text, date, date, date, boolean, text, uuid, integer, text, text)
  to authenticated;
CREATE OR REPLACE FUNCTION public.assistant_cards_valid_v1(p_cards jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_card jsonb; v_chip jsonb; v_entity_ref jsonb; v_approval_ref jsonb;
  v_list_ref jsonb; v_list_entity_id jsonb; v_list_entity_ids text[];
  v_list_result_count integer; v_list_has_more boolean;
  v_supply_draft jsonb; v_supply_line jsonb; v_supply_predicate jsonb;
  v_supply_value jsonb; v_supply_line_refs text[]; v_supply_fields text[];
  v_kind text; v_destination text; v_expected_action text;
begin
  if p_cards is null or jsonb_typeof(p_cards) <> 'array'
     or jsonb_array_length(p_cards) > 6 then return false; end if;
  for v_card in select value from jsonb_array_elements(p_cards) element(value)
  loop
    if jsonb_typeof(v_card) <> 'object'
       or not (v_card ? 'kind' and v_card ? 'title'
         and v_card ? 'destination' and v_card ? 'chips')
       or jsonb_typeof(v_card -> 'kind') <> 'string'
       or jsonb_typeof(v_card -> 'title') <> 'string'
       or jsonb_typeof(v_card -> 'destination') <> 'string'
       or jsonb_typeof(v_card -> 'chips') <> 'array'
       or (v_card ? 'eyebrow' and jsonb_typeof(v_card -> 'eyebrow') <> 'string')
       or (v_card ? 'subtitle' and jsonb_typeof(v_card -> 'subtitle') <> 'string')
       or (v_card ? 'description' and jsonb_typeof(v_card -> 'description') <> 'string')
       or (v_card ? 'entityRef' and jsonb_typeof(v_card -> 'entityRef') <> 'object')
       or (v_card ? 'approvalRef' and jsonb_typeof(v_card -> 'approvalRef') <> 'object')
       or (v_card ? 'listRef' and jsonb_typeof(v_card -> 'listRef') <> 'object')
       or (v_card ? 'supplyNeedDraft'
         and jsonb_typeof(v_card -> 'supplyNeedDraft') <> 'object')
       or (v_card ? 'options' and jsonb_typeof(v_card -> 'options') <> 'array')
       or (v_card ? 'optionKind' and jsonb_typeof(v_card -> 'optionKind') <> 'string')
       or exists (select 1 from jsonb_object_keys(v_card) key where key not in (
         'kind','title','destination','eyebrow','subtitle','description',
         'chips','entityRef','approvalRef','listRef','supplyNeedDraft',
         'options','optionKind'
       )) then return false; end if;
    v_kind := v_card ->> 'kind'; v_destination := v_card ->> 'destination';
    if v_kind !~ '^[a-z][a-z0-9_]{0,31}$'
       or octet_length(v_kind) > 32
       or octet_length(v_card ->> 'title') not between 1 and 160
       or octet_length(coalesce(v_card ->> 'eyebrow','')) > 80
       or octet_length(coalesce(v_card ->> 'subtitle','')) > 240
       or octet_length(coalesce(v_card ->> 'description','')) > 500
       or not (
         (v_kind = 'customer' and v_destination = 'customers')
         or (v_kind = 'supplier' and v_destination = 'suppliers')
         or (v_kind in ('job','diagnosis_preview','workshop_item_preview')
           and v_destination = 'workshop_jobs')
         or (v_kind = 'sales_invoice' and v_destination = 'sales_invoices')
         or (v_kind in ('purchase_invoice','supply_need_draft')
           and v_destination = 'purchases')
         or (v_kind in ('stock_event','stock_event_preview') and v_destination = 'stock_needs')
         or (v_kind = 'inventory' and v_destination = 'inventory_products')
         or (v_kind in ('task','task_preview') and v_destination = 'tasks')
         or (v_kind = 'expense' and v_destination = 'expenses')
         or (v_kind in ('conversation','customer_contact')
           and v_destination = 'conversations')
         -- 20261205003000: el reporte de un problema y su borrador.
         or (v_kind in ('problem_report','problem_report_preview')
           and v_destination = 'problem_reports')
       ) or jsonb_array_length(v_card -> 'chips') > 4 then return false; end if;
    if v_card ? 'entityRef' then
      v_entity_ref := v_card -> 'entityRef';
      if v_kind in (
           'task_preview','diagnosis_preview','workshop_item_preview',
           'supply_need_draft','problem_report_preview','stock_event_preview','stock_event'
         ) or v_card ? 'listRef' or v_card ? 'supplyNeedDraft'
         or not (v_entity_ref ? 'kind' and v_entity_ref ? 'id')
         or jsonb_typeof(v_entity_ref -> 'kind') <> 'string'
         or jsonb_typeof(v_entity_ref -> 'id') <> 'string'
         or exists (select 1 from jsonb_object_keys(v_entity_ref) key
           where key not in ('kind','id'))
         or lower(v_entity_ref ->> 'id') !~
           '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
         or not (
           (v_kind = 'customer' and v_entity_ref ->> 'kind' = 'customer')
           or (v_kind = 'supplier' and v_entity_ref ->> 'kind' = 'supplier')
           or (v_kind = 'job' and v_entity_ref ->> 'kind' = 'workshopJob')
           or (v_kind = 'sales_invoice' and v_entity_ref ->> 'kind' = 'salesInvoice')
           or (v_kind = 'purchase_invoice' and v_entity_ref ->> 'kind' = 'purchaseInvoice')
           or (v_kind = 'inventory' and v_entity_ref ->> 'kind' = 'product')
           or (v_kind = 'expense' and v_entity_ref ->> 'kind' = 'expense')
           or (v_kind = 'conversation' and v_entity_ref ->> 'kind' = 'conversation')
           -- La tarjeta de contacto apunta al cliente: desde ahí se abre su ficha.
           or (v_kind = 'customer_contact' and v_entity_ref ->> 'kind' = 'customer')
           or (v_kind = 'problem_report' and v_entity_ref ->> 'kind' = 'problemReport')
         ) then return false; end if;
    end if;
    -- Las opciones son excluyentes y cerradas: id, rótulo y la revisión que se
    -- mostrará antes de confirmar. Elegir una nunca ejecuta nada, así que aquí
    -- no viaja ninguna referencia ni acción: sólo texto que el operador leerá.
    if v_card ? 'options' then
      if jsonb_array_length(v_card -> 'options') > 6
         or coalesce(octet_length(v_card ->> 'optionKind'), 0) not between 1 and 40
         or exists (
           select 1 from jsonb_array_elements(v_card -> 'options') option
           where jsonb_typeof(option) <> 'object'
             or not (option ? 'id' and option ? 'label')
             or jsonb_typeof(option -> 'id') <> 'string'
             or jsonb_typeof(option -> 'label') <> 'string'
             or (option ? 'description'
               and jsonb_typeof(option -> 'description') <> 'string')
             or octet_length(option ->> 'id') not between 1 and 64
             or octet_length(option ->> 'label') not between 1 and 80
             or coalesce(octet_length(option ->> 'description'), 0) > 600
             or exists (select 1 from jsonb_object_keys(option) key
               where key not in ('id','label','description'))
         ) then return false; end if;
    elsif v_card ? 'optionKind' then
      -- Una familia de opciones sin opciones no ofrece nada.
      return false;
    end if;
    if v_card ? 'listRef' then
      v_list_ref := v_card -> 'listRef';
      if v_kind <> 'inventory' or v_destination <> 'inventory_products'
         or v_card ? 'entityRef' or v_card ? 'approvalRef'
         or v_card ? 'supplyNeedDraft'
         or not (v_list_ref ? 'kind' and v_list_ref ? 'query'
           and v_list_ref ? 'availability' and v_list_ref ? 'resultCount'
           and v_list_ref ? 'hasMore' and v_list_ref ? 'entityIds'
           and v_list_ref ? 'autoOpen')
         or exists (select 1 from jsonb_object_keys(v_list_ref) key where key not in (
           'kind','query','availability','resultCount','hasMore','entityIds','autoOpen'
         ))
         or jsonb_typeof(v_list_ref -> 'kind') <> 'string'
         or jsonb_typeof(v_list_ref -> 'query') <> 'string'
         or jsonb_typeof(v_list_ref -> 'availability') <> 'string'
         or jsonb_typeof(v_list_ref -> 'resultCount') <> 'number'
         or jsonb_typeof(v_list_ref -> 'hasMore') <> 'boolean'
         or jsonb_typeof(v_list_ref -> 'autoOpen') <> 'boolean'
         or v_list_ref ->> 'kind' <> 'inventory'
         or octet_length(btrim(v_list_ref ->> 'query')) not between 1 and 240
         or v_list_ref ->> 'availability' not in (
           'any','in_stock','low_stock','out_of_stock'
         ) or v_list_ref ->> 'resultCount' !~ '^(0|[1-9]|10)$' then
        return false;
      end if;
      v_list_result_count := (v_list_ref ->> 'resultCount')::integer;
      v_list_has_more := (v_list_ref ->> 'hasMore')::boolean;
      -- Una lista parcial antigua podía no traer ids. En las demás, aunque
      -- haya más resultados, se verifican todos los ids de esta página.
      if not (v_list_has_more and v_list_ref -> 'entityIds' = 'null'::jsonb) then
        if jsonb_typeof(v_list_ref -> 'entityIds') <> 'array' then return false; end if;
        if jsonb_array_length(v_list_ref -> 'entityIds') <> v_list_result_count
          then return false; end if;
        v_list_entity_ids := array[]::text[];
        for v_list_entity_id in select value
          from jsonb_array_elements(v_list_ref -> 'entityIds') element(value)
        loop
          if jsonb_typeof(v_list_entity_id) <> 'string'
             or lower(v_list_entity_id #>> '{}') !~
               '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
             or lower(v_list_entity_id #>> '{}') = any(v_list_entity_ids)
            then return false; end if;
          v_list_entity_ids := array_append(
            v_list_entity_ids, lower(v_list_entity_id #>> '{}')
          );
        end loop;
      end if;
    end if;
    v_expected_action := case v_kind
      when 'stock_event_preview' then 'create_stock_event'
      when 'task_preview' then 'create_task'
      when 'diagnosis_preview' then 'update_diagnosis'
      when 'workshop_item_preview' then 'add_workshop_item'
      when 'problem_report_preview' then 'create_problem_report'
      else null end;
    if v_expected_action is not null then
      if not (v_card ? 'approvalRef') or v_card ? 'listRef'
         or v_card ? 'supplyNeedDraft' then return false; end if;
      v_approval_ref := v_card -> 'approvalRef';
      if not (v_approval_ref ? 'id' and v_approval_ref ? 'action'
          and v_approval_ref ? 'state' and v_approval_ref ? 'expiresAt')
         or exists (select 1 from jsonb_object_keys(v_approval_ref) key
           where key not in ('id','action','state','expiresAt'))
         or jsonb_typeof(v_approval_ref -> 'id') <> 'string'
         or jsonb_typeof(v_approval_ref -> 'action') <> 'string'
         or jsonb_typeof(v_approval_ref -> 'state') <> 'string'
         or jsonb_typeof(v_approval_ref -> 'expiresAt') <> 'string'
         or lower(v_approval_ref ->> 'id') !~
           '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
         or v_approval_ref ->> 'action' <> v_expected_action
         or v_approval_ref ->> 'state' not in ('pending','approved','discarded','expired')
         or v_approval_ref ->> 'expiresAt' !~
           '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}([.]\d{1,6})?(Z|[+-]\d{2}:\d{2})$'
        then return false; end if;
    elsif v_card ? 'approvalRef' then return false; end if;

    if v_kind = 'supply_need_draft' then
      if not (v_card ? 'supplyNeedDraft') or v_card ? 'entityRef'
         or v_card ? 'approvalRef' or v_card ? 'listRef' then return false; end if;
      v_supply_draft := v_card -> 'supplyNeedDraft';
      if not (v_supply_draft ? 'profile' and v_supply_draft ? 'lines')
         or exists (select 1 from jsonb_object_keys(v_supply_draft) key
           where key not in ('profile','lines'))
         or jsonb_typeof(v_supply_draft -> 'profile') <> 'string'
         or v_supply_draft ->> 'profile' not in (
           'balanced','profitability','urgent_local'
         )
         or jsonb_typeof(v_supply_draft -> 'lines') <> 'array'
         or jsonb_array_length(v_supply_draft -> 'lines') not between 1 and 8
        then return false; end if;
      v_supply_line_refs := array[]::text[];
      for v_supply_line in select value
        from jsonb_array_elements(v_supply_draft -> 'lines') element(value)
      loop
        if jsonb_typeof(v_supply_line) <> 'object'
           or not (
             v_supply_line ? 'lineRef' and v_supply_line ? 'description'
             and v_supply_line ? 'productId' and v_supply_line ? 'productName'
             and v_supply_line ? 'productSku' and v_supply_line ? 'identityState'
             and v_supply_line ? 'quantity' and v_supply_line ? 'unit'
             and v_supply_line ? 'technicalPredicates'
             and v_supply_line ? 'preference' and v_supply_line ? 'clarification'
             and v_supply_line ? 'clarificationRequired'
           )
           or exists (select 1 from jsonb_object_keys(v_supply_line) key where key not in (
             'lineRef','description','productId','productName','productSku',
             'identityState','quantity','unit','technicalPredicates','preference',
             'clarification','clarificationRequired',
             -- Procedencia de categoria (fase A, 20260817150000).
             'categoryId','categoryPath','technicalFamily',
             -- Objetivo comercial elegido por la IA. Opcional, como las de
             -- arriba: las tarjetas anteriores no lo traen.
             'commercialTarget'
           ))
           or (v_supply_line ? 'commercialTarget' and not (
             jsonb_typeof(v_supply_line -> 'commercialTarget') = 'null'
             or (
               jsonb_typeof(v_supply_line -> 'commercialTarget') = 'object'
               -- Dominio cerrado, identico al de
               -- `supply_need_commercial_revisions`: un validador que admita
               -- mas que la tabla deja pasar tarjetas que el comando despues
               -- rechaza, y el operador ve fallar algo que la interfaz mostro
               -- como valido.
               and not exists (
                 select 1
                 from jsonb_object_keys(v_supply_line -> 'commercialTarget') key
                 where key not in (
                   'gama','preferredBrandId','maxLandedUnitCostNet',
                   'minGrossMarginRatio'
                 )
               )
               -- La moneda es server-owned y **no es representable**: una
               -- tarjeta que la traiga se rechaza, no se ignora.
               and not (v_supply_line -> 'commercialTarget' ? 'currencyCode')
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'gama')
                 or (v_supply_line -> 'commercialTarget' ->> 'gama')
                   in ('economica','media','alta')
               )
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'preferredBrandId')
                 or lower(
                   v_supply_line -> 'commercialTarget' ->> 'preferredBrandId'
                 ) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
               )
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'maxLandedUnitCostNet')
                 or (
                   jsonb_typeof(
                     v_supply_line -> 'commercialTarget' -> 'maxLandedUnitCostNet'
                   ) = 'number'
                   -- `between` deja fuera `NaN` e `Infinity`, que numeric
                   -- acepta y los dos son mayores que cero.
                   and (v_supply_line -> 'commercialTarget'
                     ->> 'maxLandedUnitCostNet')::numeric
                     between 0.0001 and 999999999
                 )
               )
               and (
                 not (v_supply_line -> 'commercialTarget' ? 'minGrossMarginRatio')
                 or (
                   jsonb_typeof(
                     v_supply_line -> 'commercialTarget' -> 'minGrossMarginRatio'
                   ) = 'number'
                   and (v_supply_line -> 'commercialTarget'
                     ->> 'minGrossMarginRatio')::numeric between 0 and 1
                 )
               )
               -- Un objetivo vacio no es un objetivo: seria ruido que el
               -- comando tendria que distinguir de «no se pidio nada».
               and (v_supply_line -> 'commercialTarget') <> '{}'::jsonb
             )
           ))
           -- **Opcionales, no exigidas.** Las 18 tarjetas ya persistidas son
           -- anteriores a la fase A y no las traen; exigirlas convertiria esta
           -- migracion en una que rompe filas vivas. Presentes, se comprueban
           -- entera y explicitamente: la ausencia se distingue del null.
           or (v_supply_line ? 'categoryId' and not (
             jsonb_typeof(v_supply_line -> 'categoryId') = 'null'
             or (jsonb_typeof(v_supply_line -> 'categoryId') = 'string'
               and lower(v_supply_line ->> 'categoryId') ~
                 '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
           ))
           or (v_supply_line ? 'categoryPath' and (
             jsonb_typeof(v_supply_line -> 'categoryPath') not in ('null','string')
             or (jsonb_typeof(v_supply_line -> 'categoryPath') = 'string'
               and octet_length(btrim(v_supply_line ->> 'categoryPath'))
                 not between 1 and 500)
           ))
           or (v_supply_line ? 'technicalFamily' and (
             jsonb_typeof(v_supply_line -> 'technicalFamily') not in ('null','string')
             or (jsonb_typeof(v_supply_line -> 'technicalFamily') = 'string'
               and octet_length(btrim(v_supply_line ->> 'technicalFamily'))
                 not between 1 and 120)
           ))
           -- Sin identidad de categoria no hay ruta ni familia: una glosa sin
           -- nada detras seria una afirmacion que nada respalda. Misma regla
           -- que el cliente aplica en `validateSupplyNeedDraft`.
           or (coalesce(jsonb_typeof(v_supply_line -> 'categoryId'), 'null') = 'null'
             and (
               coalesce(jsonb_typeof(v_supply_line -> 'categoryPath'), 'null') <> 'null'
               or coalesce(jsonb_typeof(v_supply_line -> 'technicalFamily'), 'null') <> 'null'
             ))
           or jsonb_typeof(v_supply_line -> 'lineRef') <> 'string'
           or v_supply_line ->> 'lineRef' !~ '^line-[1-8]$'
           or v_supply_line ->> 'lineRef' = any(v_supply_line_refs)
           or jsonb_typeof(v_supply_line -> 'description') <> 'string'
           or octet_length(btrim(v_supply_line ->> 'description')) not between 1 and 2000
           or not (
             jsonb_typeof(v_supply_line -> 'productId') = 'null'
             or (jsonb_typeof(v_supply_line -> 'productId') = 'string'
               and lower(v_supply_line ->> 'productId') ~
                 '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
           )
           or jsonb_typeof(v_supply_line -> 'productName') not in ('null','string')
           or jsonb_typeof(v_supply_line -> 'productSku') not in ('null','string')
           or jsonb_typeof(v_supply_line -> 'identityState') <> 'string'
           or v_supply_line ->> 'identityState' not in ('unresolved','confirmed')
           or jsonb_typeof(v_supply_line -> 'quantity') <> 'number'
           or (v_supply_line ->> 'quantity')::numeric not between 0.001 and 999999
           or jsonb_typeof(v_supply_line -> 'unit') <> 'string'
           or octet_length(btrim(v_supply_line ->> 'unit')) not between 1 and 32
           or jsonb_typeof(v_supply_line -> 'technicalPredicates') <> 'array'
           or jsonb_array_length(v_supply_line -> 'technicalPredicates') > 8
           or jsonb_typeof(v_supply_line -> 'preference') not in ('null','string')
           or (jsonb_typeof(v_supply_line -> 'preference') = 'string'
             and octet_length(btrim(v_supply_line ->> 'preference')) not between 1 and 240)
           or jsonb_typeof(v_supply_line -> 'clarification') not in ('null','string')
           or (jsonb_typeof(v_supply_line -> 'clarification') = 'string'
             and octet_length(btrim(v_supply_line ->> 'clarification')) not between 1 and 500)
           or jsonb_typeof(v_supply_line -> 'clarificationRequired') <> 'boolean'
          then return false; end if;

        if v_supply_line ->> 'identityState' = 'unresolved' then
          if jsonb_typeof(v_supply_line -> 'productId') <> 'null'
             or jsonb_typeof(v_supply_line -> 'productName') <> 'null'
             or jsonb_typeof(v_supply_line -> 'productSku') <> 'null'
            then return false; end if;
        else
          if jsonb_typeof(v_supply_line -> 'productId') <> 'string'
             or jsonb_typeof(v_supply_line -> 'productName') <> 'string'
             or octet_length(btrim(v_supply_line ->> 'productName')) not between 1 and 500
             or (jsonb_typeof(v_supply_line -> 'productSku') = 'string'
               and octet_length(btrim(v_supply_line ->> 'productSku')) not between 1 and 160)
            then return false; end if;
        end if;
        if (v_supply_line ->> 'clarificationRequired')::boolean
           and (jsonb_typeof(v_supply_line -> 'clarification') <> 'string'
             or jsonb_typeof(v_supply_line -> 'productId') <> 'null')
          then return false; end if;

        v_supply_fields := array[]::text[];
        for v_supply_predicate in select value
          from jsonb_array_elements(v_supply_line -> 'technicalPredicates') element(value)
        loop
          if jsonb_typeof(v_supply_predicate) <> 'object'
             or not (v_supply_predicate ? 'field'
               and v_supply_predicate ? 'operator' and v_supply_predicate ? 'values')
             or exists (select 1 from jsonb_object_keys(v_supply_predicate) key
               where key not in ('field','operator','values'))
             or jsonb_typeof(v_supply_predicate -> 'field') <> 'string'
             or v_supply_predicate ->> 'field' !~ '^[a-z][a-z0-9_]{1,63}$'
             or v_supply_predicate ->> 'field' = any(v_supply_fields)
             or jsonb_typeof(v_supply_predicate -> 'operator') <> 'string'
             or v_supply_predicate ->> 'operator' not in (
               'eq','neq','lt','lte','gt','gte','between','in','contains'
             )
             or jsonb_typeof(v_supply_predicate -> 'values') <> 'array'
             or jsonb_array_length(v_supply_predicate -> 'values') not between 1 and 10
             or (v_supply_predicate ->> 'operator' = 'between'
               and jsonb_array_length(v_supply_predicate -> 'values') <> 2)
             or (v_supply_predicate ->> 'operator' not in ('between','in')
               and jsonb_array_length(v_supply_predicate -> 'values') <> 1)
            then return false; end if;
          for v_supply_value in select value
            from jsonb_array_elements(v_supply_predicate -> 'values') element(value)
          loop
            if jsonb_typeof(v_supply_value) not in ('string','number','boolean')
               or (jsonb_typeof(v_supply_value) = 'string'
                 and octet_length(v_supply_value #>> '{}') > 160)
              then return false; end if;
          end loop;
          v_supply_fields := array_append(
            v_supply_fields, v_supply_predicate ->> 'field'
          );
        end loop;
        v_supply_line_refs := array_append(
          v_supply_line_refs, v_supply_line ->> 'lineRef'
        );
      end loop;
    elsif v_card ? 'supplyNeedDraft' then return false; end if;

    for v_chip in select value from jsonb_array_elements(v_card -> 'chips') element(value)
    loop
      if jsonb_typeof(v_chip) <> 'string'
         or octet_length(v_chip #>> '{}') not between 1 and 64 then return false; end if;
    end loop;
  end loop;
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_apply_approval_v2(p_approval_id uuid, p_action text, p_client_action_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record; v_action_name text; v_legacy jsonb; v_approval record;
  v_run record; v_payload jsonb; v_response jsonb; v_result jsonb;
  v_final_state text; v_now timestamptz := statement_timestamp();
  v_job record; v_job_bike record; v_product record; v_invoice record;
  v_sheet jsonb; v_section jsonb; v_job_item_id uuid; v_affected_id uuid;
  v_receipt_id uuid; v_receipt_ordinal integer; v_action_call_hash text;
  v_output_hash text;
begin
  select authority.tenant_id,authority.actor_user_id,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_current_authority_internal_v1() authority;
  if p_approval_id is null or p_client_action_id is null
     or p_action is null or p_action not in ('approve','discard') then
    raise exception 'Invalid approval action' using errcode = '22023';
  end if;
  select approval.action_name into v_action_name
  from public.assistant_approvals approval
  where approval.id = p_approval_id and approval.tenant_id = v_authority.tenant_id
    and approval.actor_user_id = v_authority.actor_user_id
    and approval.authority_fingerprint = v_authority.authority_fingerprint;
  if not found then raise exception 'Approval is unavailable' using errcode = '42501'; end if;
  if v_action_name = 'create_task' then
    v_legacy := public.assistant_apply_task_approval_v1(
      p_approval_id,p_action,p_client_action_id
    );
    return jsonb_build_object(
      'authorityTenantId',v_legacy -> 'authorityTenantId',
      'actorUserId',v_legacy -> 'actorUserId','approvalId',v_legacy -> 'approvalId',
      'clientActionId',v_legacy -> 'clientActionId',
      'approvalState',v_legacy -> 'approvalState','action','create_task',
      'result',v_legacy -> 'task'
    );
  end if;
  -- 20261205003000: «Sí, ese es el problema» crea el reporte en su propia
  -- función, con el mismo recorrido de esta.
  if v_action_name = 'create_problem_report' then
    return public.assistant_apply_problem_report_approval_v1(
      p_approval_id,p_action,p_client_action_id
    );
  end if;
  if v_action_name not in ('update_diagnosis','add_workshop_item','create_stock_event') then
    raise exception 'Approval is unavailable' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'assistant:approval-action:' || v_authority.actor_user_id::text || ':'
      || p_client_action_id::text,0
  ));
  if exists (select 1 from public.assistant_approvals other
    where other.tenant_id = v_authority.tenant_id
      and other.actor_user_id = v_authority.actor_user_id
      and other.client_action_id = p_client_action_id and other.id <> p_approval_id
  ) then raise exception 'Approval action id was already used' using errcode = '22023'; end if;
  select approval.id, approval.run_id, approval.provider_attempt_id,
    approval.arguments_hash, approval.authority_fingerprint,
    approval.action_name, approval.action_payload, approval.state,
    approval.expires_at, approval.client_action_id, approval.decision,
    approval.decision_response
  into v_approval from public.assistant_approvals approval
  where approval.id = p_approval_id and approval.tenant_id = v_authority.tenant_id
    and approval.actor_user_id = v_authority.actor_user_id
  for update;
  if not found or v_approval.authority_fingerprint <>
      v_authority.authority_fingerprint then
    raise exception 'Approval is unavailable' using errcode = '42501';
  end if;
  if v_approval.state <> 'pending' then
    if v_approval.client_action_id = p_client_action_id
       and v_approval.decision = p_action
       and v_approval.decision_response is not null then
      return v_approval.decision_response;
    end if;
    raise exception 'Approval was already consumed' using errcode = '22023';
  end if;
  select run.id,run.status into v_run from public.assistant_runs run
  where run.id = v_approval.run_id and run.tenant_id = v_authority.tenant_id
    and run.actor_user_id = v_authority.actor_user_id
    and run.authority_fingerprint = v_authority.authority_fingerprint
  for update;
  if not found or v_run.status <> 'succeeded' then
    raise exception 'Approval run is unavailable' using errcode = '42501';
  end if;
  if v_approval.expires_at <= v_now then v_final_state := 'expired';
  elsif p_action = 'discard' then v_final_state := 'discarded';
  else v_final_state := 'approved'; end if;
  if v_final_state <> 'approved' then
    v_response := jsonb_build_object(
      'authorityTenantId',v_authority.tenant_id,'actorUserId',v_authority.actor_user_id,
      'approvalId',v_approval.id,'clientActionId',p_client_action_id,
      'approvalState',v_final_state,'action',v_approval.action_name,'result',null
    );
    update public.assistant_approvals set state=v_final_state,
      client_action_id=p_client_action_id,decision=p_action,
      decision_response=v_response,decided_at=v_now,updated_at=v_now
    where id=v_approval.id;
  else
    v_payload := v_approval.action_payload;
    if jsonb_typeof(v_payload) <> 'object' then
      raise exception 'Approval payload is invalid' using errcode = '22023';
    end if;
    if v_approval.action_name = 'create_stock_event' then
      perform 1 from public.assistant_require_capability_internal_v1('ai.read.operational');
      v_affected_id := (public.stock_event_save_v1(
        v_payload ->> 'name', (v_payload ->> 'day')::date, (v_payload ->> 'startsOn')::date,
        (v_payload ->> 'endsOn')::date, (v_payload ->> 'annual')::boolean, v_payload ->> 'source'
      ) ->> 'id')::uuid;
      select jsonb_build_object('name', e.name, 'day', e.day, 'startsOn', e.starts_on,
        'endsOn', e.ends_on, 'annual', e.annual, 'source', e.source)
        into strict v_result from public.stock_events e
       where e.id = v_affected_id and e.tenant_id = v_authority.tenant_id
         and e.decided_by = v_authority.actor_user_id and not e.dismissed;
      if v_result is distinct from v_payload then
        raise exception 'Stock event changed' using errcode = '22023';
      end if;
      v_result := v_result || jsonb_build_object('entityId', v_affected_id);
    elsif v_approval.action_name = 'update_diagnosis' then
      if exists (select 1 from jsonb_object_keys(v_payload) key where key not in (
        'jobId','jobBikeId','jobNumber','bikeLabel','section','jsonKey','field',
        'fieldLabel','storedValue','previousValue','previousDisplay','newDisplay',
        'expectedUpdatedAt'
      )) then raise exception 'Approval payload is invalid' using errcode = '22023'; end if;
      select job.id,job.job_number,job.deleted_at,job.delivered_at,job.completed_at,
        job.status,status.code status_code,status.phase,status.triggers_delivery
      into v_job from public.mechanic_jobs job
      left join public.job_statuses status
        on status.id=job.status_id and status.tenant_id=job.tenant_id
      where job.id=(v_payload ->> 'jobId')::uuid
        and job.tenant_id=v_authority.tenant_id for update of job;
      if not found or v_job.job_number <> v_payload ->> 'jobNumber'
         or v_job.deleted_at is not null or v_job.delivered_at is not null
         or v_job.completed_at is not null or coalesce(v_job.phase,'in_progress')='complete'
         or coalesce(v_job.triggers_delivery,false)
         or upper(coalesce(v_job.status_code,v_job.status,'')) in (
           'CANCELADO','CANCELADA','ANULADO','ANULADA','CANCELLED','CANCELED',
           'ENTREGADO','ENTREGADA','DELIVERED','COMPLETADO','COMPLETADA',
           'FINALIZADO','FINALIZADA','COMPLETED','COMPLETE'
         ) then raise exception 'Workshop target is unavailable' using errcode='42501'; end if;
      select job_bike.id,job_bike.diagnosis_sheet_data,
        job_bike.diagnosis_sheet_updated_at
      into v_job_bike from public.mechanic_job_bikes job_bike
      where job_bike.id=(v_payload ->> 'jobBikeId')::uuid
        and job_bike.job_id=v_job.id and job_bike.tenant_id=v_authority.tenant_id
      for update;
      if not found or v_job_bike.diagnosis_sheet_updated_at is distinct from
          nullif(v_payload ->> 'expectedUpdatedAt','')::timestamptz
         or coalesce(
           coalesce(v_job_bike.diagnosis_sheet_data,'{}'::jsonb)
             #> array[v_payload ->> 'section',v_payload ->> 'jsonKey'],
           'null'::jsonb
         ) is distinct from v_payload -> 'previousValue' then
        raise exception 'Workshop diagnosis revision changed' using errcode='22023';
      end if;
      if not exists (select 1
        from public.assistant_diagnosis_field_registry_internal_v1() registry
        where registry.section_key=v_payload ->> 'section'
          and registry.json_key=v_payload ->> 'jsonKey'
          and registry.label=v_payload ->> 'fieldLabel'
      ) then raise exception 'Approval payload is invalid' using errcode='22023'; end if;
      v_sheet := case when jsonb_typeof(v_job_bike.diagnosis_sheet_data)='object'
        then v_job_bike.diagnosis_sheet_data else '{}'::jsonb end;
      v_section := case when jsonb_typeof(v_sheet -> (v_payload ->> 'section'))='object'
        then v_sheet -> (v_payload ->> 'section') else '{}'::jsonb end;
      v_section := jsonb_set(v_section,array[v_payload ->> 'jsonKey'],
        v_payload -> 'storedValue',true);
      v_sheet := jsonb_set(v_sheet,array[v_payload ->> 'section'],v_section,true);
      update public.mechanic_job_bikes set diagnosis_sheet_data=v_sheet,
        diagnosis_sheet_key=coalesce(diagnosis_sheet_key,'basic_workshop_v1'),
        diagnosis_sheet_updated_at=v_now,updated_at=v_now
      where id=v_job_bike.id;
      select jsonb_build_object(
        'entityId',v_job.id,'jobBikeId',job_bike.id,'jobNumber',v_job.job_number,
        'bikeLabel',v_payload ->> 'bikeLabel','field',v_payload ->> 'field',
        'fieldLabel',v_payload ->> 'fieldLabel','newValue',v_payload ->> 'newDisplay',
        'updatedAt',to_char(job_bike.diagnosis_sheet_updated_at at time zone 'UTC',
          'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
      ) into strict v_result from public.mechanic_job_bikes job_bike
      where job_bike.id=v_job_bike.id and job_bike.tenant_id=v_authority.tenant_id
        and job_bike.diagnosis_sheet_data #>
          array[v_payload ->> 'section',v_payload ->> 'jsonKey']
          = v_payload -> 'storedValue';
      v_affected_id := v_job_bike.id;
    else
      if exists (select 1 from jsonb_object_keys(v_payload) key where key not in (
        'jobId','jobBikeId','jobNumber','bikeLabel','catalogItemId','itemName',
        'itemSku','itemType','quantity','unitPrice','lineTotal','notes','invoiceId',
        'invoiceNumber','expectedJobUpdatedAt'
      )) then raise exception 'Approval payload is invalid' using errcode='22023'; end if;
      -- Respect the workshop global lock order: linked invoice, then job.
      if v_payload -> 'invoiceId' <> 'null'::jsonb then
        select invoice.id, invoice.invoice_number, invoice.status,
          invoice.paid_amount
        into v_invoice from public.sales_invoices invoice
        where invoice.id=(v_payload ->> 'invoiceId')::uuid
          and invoice.tenant_id=v_authority.tenant_id for update;
        if not found or v_invoice.invoice_number <> v_payload ->> 'invoiceNumber'
           or lower(coalesce(v_invoice.status,'')) in ('paid','pagado','pagada')
           or coalesce(v_invoice.paid_amount,0)>0
           or exists (select 1 from public.sales_payments payment
             where payment.tenant_id=v_authority.tenant_id
               and payment.invoice_id=v_invoice.id and payment.deleted_at is null
               and payment.amount>0)
          then raise exception 'Workshop invoice has financial history' using errcode='42501'; end if;
      end if;
      select job.id,job.job_number,job.updated_at,job.invoice_id,job.deleted_at,
        job.delivered_at,job.completed_at,job.status,status.code status_code,
        status.phase,status.triggers_delivery
      into v_job from public.mechanic_jobs job
      left join public.job_statuses status
        on status.id=job.status_id and status.tenant_id=job.tenant_id
      where job.id=(v_payload ->> 'jobId')::uuid
        and job.tenant_id=v_authority.tenant_id for update of job;
      if not found or v_job.job_number <> v_payload ->> 'jobNumber'
         or v_job.updated_at is distinct from
           (v_payload ->> 'expectedJobUpdatedAt')::timestamptz
         or v_job.invoice_id is distinct from nullif(v_payload ->> 'invoiceId','')::uuid
         or v_job.deleted_at is not null or v_job.delivered_at is not null
         or v_job.completed_at is not null or coalesce(v_job.phase,'in_progress')='complete'
         or coalesce(v_job.triggers_delivery,false)
         or upper(coalesce(v_job.status_code,v_job.status,'')) in (
           'CANCELADO','CANCELADA','ANULADO','ANULADA','CANCELLED','CANCELED',
           'ENTREGADO','ENTREGADA','DELIVERED','COMPLETADO','COMPLETADA',
           'FINALIZADO','FINALIZADA','COMPLETED','COMPLETE'
         ) then raise exception 'Workshop target is unavailable' using errcode='42501'; end if;
      if v_payload -> 'jobBikeId' <> 'null'::jsonb and not exists (
        select 1 from public.mechanic_job_bikes job_bike
        where job_bike.id=(v_payload ->> 'jobBikeId')::uuid
          and job_bike.job_id=v_job.id and job_bike.tenant_id=v_authority.tenant_id
      ) then raise exception 'Workshop bike is unavailable' using errcode='42501'; end if;
      select product.id,product.name,product.sku,product.price,
        case when coalesce(product.is_service,false)
          or product.product_type='service' then 'service' else 'product' end item_type
      into v_product from public.products product
      where product.id=(v_payload ->> 'catalogItemId')::uuid
        and product.tenant_id=v_authority.tenant_id and product.is_active is true
      for share;
      if not found or v_product.name <> v_payload ->> 'itemName'
         or v_product.sku is distinct from nullif(v_payload ->> 'itemSku','')
         or v_product.item_type <> v_payload ->> 'itemType'
         or v_product.price <> (v_payload ->> 'unitPrice')::numeric
         or round((v_payload ->> 'quantity')::numeric * v_product.price,2)
           <> (v_payload ->> 'lineTotal')::numeric then
        raise exception 'Catalog item changed' using errcode='22023';
      end if;
      insert into public.mechanic_job_items (
        tenant_id,job_id,job_bike_id,product_id,service_product_id,
        product_name,product_sku,quantity,unit_price,total_price,notes,
        description,item_type,created_at,updated_at
      ) values (
        v_authority.tenant_id,v_job.id,nullif(v_payload ->> 'jobBikeId','')::uuid,
        case when v_product.item_type='product' then v_product.id else null end,
        case when v_product.item_type='service' then v_product.id else null end,
        v_product.name,v_product.sku,(v_payload ->> 'quantity')::numeric,
        v_product.price,(v_payload ->> 'lineTotal')::numeric,
        v_payload ->> 'notes',v_payload ->> 'notes',v_product.item_type,v_now,v_now
      ) returning id into v_job_item_id;
      if v_job.invoice_id is not null then perform public.sync_job_to_invoice(v_job.id); end if;
      select jsonb_build_object(
        'entityId',v_job.id,'jobItemId',item.id,'jobBikeId',item.job_bike_id,
        'jobNumber',v_job.job_number,'bikeLabel',v_payload -> 'bikeLabel',
        'itemName',item.product_name,'itemType',item.item_type,
        'quantity',item.quantity,'unitPrice',item.unit_price,
        'lineTotal',item.total_price,'invoiceNumber',v_payload -> 'invoiceNumber'
      ) into strict v_result from public.mechanic_job_items item
      where item.id=v_job_item_id and item.tenant_id=v_authority.tenant_id
        and item.job_id=v_job.id and item.total_price=(v_payload ->> 'lineTotal')::numeric;
      v_affected_id := v_job_item_id;
    end if;
    v_response := jsonb_build_object(
      'authorityTenantId',v_authority.tenant_id,'actorUserId',v_authority.actor_user_id,
      'approvalId',v_approval.id,'clientActionId',p_client_action_id,
      'approvalState','approved','action',v_approval.action_name,'result',v_result
    );
    v_action_call_hash := encode(extensions.digest(convert_to(
      'assistant:approval-action:' || p_client_action_id::text,'UTF8'
    ),'sha256'),'hex');
    v_output_hash := encode(extensions.digest(convert_to(v_result::text,'UTF8'),
      'sha256'),'hex');
    select coalesce(max(receipt.ordinal),0)+1 into v_receipt_ordinal
    from public.assistant_tool_receipts receipt where receipt.run_id=v_run.id;
    insert into public.assistant_tool_receipts (
      tenant_id,actor_user_id,run_id,provider_attempt_id,ordinal,
      provider_call_hash,tool_name,tool_version,risk,policy_decision,status,
      arguments_hash,output_hash,result_count,output_bytes,approval_used,
      read_back_verified,failure_code,started_at,completed_at
    ) values (
      v_authority.tenant_id,v_authority.actor_user_id,v_run.id,
      v_approval.provider_attempt_id,v_receipt_ordinal,v_action_call_hash,
      v_approval.action_name,'v1','reversible_write','allowed','succeeded',
      v_approval.arguments_hash,v_output_hash,1,octet_length(v_response::text),
      true,true,null,v_now,v_now
    ) returning id into v_receipt_id;
    update public.assistant_approvals set state='approved',
      client_action_id=p_client_action_id,decision=p_action,
      decision_response=v_response,created_entity_id=v_affected_id,
      action_receipt_id=v_receipt_id,decided_at=v_now,updated_at=v_now
    where id=v_approval.id;
  end if;
  update public.assistant_messages message set cards=coalesce((
    select jsonb_agg(case when card.value #>> '{approvalRef,id}'=v_approval.id::text
      then jsonb_set(card.value,'{approvalRef,state}',to_jsonb(v_final_state),false)
      else card.value end order by card.ordinality)
    from jsonb_array_elements(message.cards) with ordinality card(value,ordinality)
  ),'[]'::jsonb)
  where message.run_id=v_run.id and exists (
    select 1 from jsonb_array_elements(message.cards) card
    where card #>> '{approvalRef,id}'=v_approval.id::text
  );
  return v_response;
end;
$function$;

commit;
