-- El pedido se presenta solo cuando le toca a su proveedor (2026-12-28).
--
-- El dueño: «¿al final tú podrás generar los carros y presentárselos a Vicente o a mí para
-- la aprobación?». El carro ya se armaba solo, pero había que acordarse de abrirlo: «Hoy»
-- decía «Pedir 32 cosas · $552.156», seis proveedores juntos y más de lo que se gasta en
-- una semana. No había un paso que dar, y a AliExpress, que se le compra cada 45 días, nadie
-- le había pedido hacía 46.
--
-- Ahora «Hoy» trae un pedido por proveedor, sólo cuando le toca, con el mismo total que
-- muestra su carro; y ese día, con el taller abierto, suena una vez en el teléfono de quien
-- compra. Lo demás sigue entero en «Lo que no puede faltar».

begin;

set local lock_timeout = '5s';

-- 1. El pedido de cada proveedor, sumado como lo suma su carro ---------------------------

create function public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb default null)
returns table(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric,
              gone integer, jobs integer, loses numeric, needs jsonb)
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- La misma cuenta de `StockNeedsController.orders`: lo que decidió el equipo manda sobre
  -- lo que se propone, una publicación o una ficha elegida cubre su necesidad, y lo que
  -- espera un trabajo va en el mismo pedido. Quien ya leyó las necesidades las pasa.
  with needs as materialized (
    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.per_month,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from (select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x where p_needs is null
            union all
            select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.per_month
              from jsonb_to_recordset(p_needs) as x(need_key text, label text, state text, rhythm text, suggest integer, coming numeric,
                                                    on_site numeric, buy jsonb, worth numeric, per_month numeric)) n
  ), cart as materialized (
    select c.*
      from public.stock_cart_rows_internal(p_tenant_id) r
     cross join lateral jsonb_to_record(r.data) as c(kind text, supplier_id uuid, need_key text, product_id text, job_part_id text,
                                                     quantity integer, listing jsonb, official jsonb, buy jsonb)
  ), decided as (
    select n.need_key, n.label, n.state, n.gone, n.worth, n.per_month,
           case when choice.buy is not null then choice.buy
                when choice.supplier_id is not null then jsonb_build_object('supplier_id', choice.supplier_id)
                else n.buy end as buy,
           case when choice.kind is not null then choice.quantity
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
  ), lines as (
    select 'job' as kind, (w.part #>> '{buy,supplier_id}')::uuid as supplier_id, 'job:' || (w.part ->> 'id') as key, w.part ->> 'name' as label,
           w.quantity, (w.part #>> '{buy,cost}')::numeric * w.quantity as net, null::text as state, false as gone, null::numeric as worth, null::numeric as per_month
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.per_month
      from decided d
     where d.quantity > 0 and d.buy ->> 'supplier_id' is not null
    union all
    select c.kind, c.supplier_id, coalesce(n.need_key, c.kind || ':' || coalesce(c.product_id, c.listing ->> 'item_id')),
           coalesce(n.label, c.buy ->> 'name', c.listing ->> 'title'), c.quantity,
           case when c.kind <> 'listing' then public.stock_need_order_cost_internal(c.buy, c.quantity)
                -- La cotización de hoy; si no hay, lo que decía la página, en pesos.
                else coalesce(nullif(public.stock_need_order_cost_internal(jsonb_build_object('ali', c.official), c.quantity), 0),
                              case when upper(c.listing ->> 'currency') = 'CLP' and page.pack >= 1 and c.quantity % page.pack = 0 and page.price > 0 and page.shipping >= 0
                                   then page.price * (c.quantity / page.pack) + page.shipping end) end,
           n.state, coalesce(n.gone, false), n.worth, n.per_month
      from cart c
      left join needs n on n.need_key = c.need_key
     cross join lateral (
       select (c.listing ->> 'pack_size')::numeric::integer as pack,
              case when jsonb_typeof(c.listing -> 'price') = 'number' then (c.listing ->> 'price')::numeric end as price,
              case when jsonb_typeof(c.listing -> 'shipping') = 'number' then (c.listing ->> 'shipping')::numeric end as shipping) page
     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  )
  select s.id, s.name, count(*)::integer, sum(l.quantity)::integer, sum(l.net),
         -- Sin el costo de algo no se dice un total a medias.
         case when bool_and(coalesce(l.net, 0) > 0) then round(sum(l.net * paid.times)) end,
         round(coalesce(sum(l.net * paid.times), 0)),
         (count(*) filter (where l.gone))::integer, (count(*) filter (where l.kind = 'job'))::integer,
         -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
         round(coalesce(sum(l.worth * l.net / l.quantity), 0)),
         jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', s.name))
                   order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key)
    from lines l
    join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
   cross join lateral (select s.is_active and public.supplier_no_tax_internal(p_tenant_id, s.id) as no_tax) taxed
   -- El precio de una publicación ya es el final.
   cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
   group by s.id, s.name
$function$;

-- 2. A quién le toca ---------------------------------------------------------------------

create function public.stock_supplier_turns_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp(), p_needs jsonb default null)
returns table(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, gone integer, jobs integer,
              loses numeric, needs jsonb, last_on date, every_days integer, usual numeric, due boolean)
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with orders as materialized (
    select o.* from public.stock_orders_internal(p_tenant_id, p_needs) o
  ), shop as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), bought as (
    select i.supplier_id, (i.date at time zone shop.zone)::date as day, i.total,
           row_number() over (partition by i.supplier_id order by i.date desc, i.created_at desc, i.id) as turn
      from shop
      join public.purchase_invoices i on i.tenant_id = p_tenant_id
     where i.supplier_id in (select orders.supplier_id from orders) and i.status in ('confirmed', 'received', 'paid')
       and i.date > p_now - interval '15 months'
  ), usual as (
    select b.supplier_id, percentile_cont(0.5) within group (order by b.total)::numeric as total
      from bought b where b.turn <= 6 group by b.supplier_id
  ), placed as (
    -- Lo último que se le compró o se le pidió, aunque todavía no llegue su factura.
    select p.supplier_id, max(p.day) as day
      from (select b.supplier_id, b.day from bought b
            union all
            select so.supplier_id, (so.ordered_at at time zone shop.zone)::date
              from shop join public.supplier_orders so on so.tenant_id = p_tenant_id and so.closed_at is null
            union all
            select ask.supplier_id, (ask.asked_at at time zone shop.zone)::date
              from shop cross join lateral public.stock_need_asks_open_internal(p_tenant_id) ask) p
     group by p.supplier_id
  )
  select o.supplier_id, o.supplier, o.things, o.units, o.net, o.payable, o.gone, o.jobs, o.loses, o.needs,
         placed.day, cycle.days, round(usual.total),
         -- Le toca cuando pasó lo que suele pasar entre una compra y la otra y ya hay
         -- la mitad de lo que se le suele comprar. O antes, si en dos semanas se juntó
         -- lo de siempre. Un pedido chico espera: el flete cuesta lo mismo.
         coalesce(o.counted > 0
                  and ((placed.day + cycle.days <= shop.today and o.counted >= usual.total * 0.5)
                       or (placed.day + 14 <= shop.today and o.counted >= usual.total)), false)
    from orders o
   cross join shop
    left join usual on usual.supplier_id = o.supplier_id
    left join placed on placed.supplier_id = o.supplier_id
    left join public.stock_supplier_cycles chosen on chosen.tenant_id = p_tenant_id and chosen.supplier_id = o.supplier_id
    left join public.stock_supplier_rhythm_internal(p_tenant_id) rhythm on rhythm.supplier_id = o.supplier_id
   cross join lateral (select coalesce(chosen.every_days, rhythm.every_days, 30) as days) cycle
$function$;

-- Si desde esa hora se le pidió o se le compró algo a un proveedor.
create function public.stock_order_placed_internal(p_tenant_id uuid, p_supplier_id uuid, p_since timestamptz)
returns boolean
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select exists (select 1 from public.stock_need_asks ask
                  where ask.tenant_id = p_tenant_id and ask.supplier_id = p_supplier_id and ask.cancelled_at is null and ask.asked_at >= p_since)
      or exists (select 1 from public.supplier_orders so
                  where so.tenant_id = p_tenant_id and so.supplier_id = p_supplier_id and so.closed_at is null and so.created_at >= p_since)
      or exists (select 1 from public.purchase_invoices i
                  where i.tenant_id = p_tenant_id and i.supplier_id = p_supplier_id and i.created_at >= p_since
                    and i.status in ('confirmed', 'received', 'paid'))
$function$;

-- 3. «Hoy»: un pedido por proveedor, cuando le toca ---------------------------------------

create function public.patch_function_internal(p_function regprocedure, p_edits jsonb)
returns void language plpgsql set search_path to 'pg_catalog' as $patch$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 0)) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 0, 90);
    end if;
    v_source := replace(v_source, v_edit ->> 0, v_edit ->> 1);
  end loop;
  execute v_source;
end
$patch$;

select public.patch_function_internal('public.agent_today_stock_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  ), wanted as (
    select n.*, public.stock_need_order_cost_internal(n.buy, n.suggest) as net,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from needs n where n.suggest > 0
  )
$a$, $b$  ), turns as (
    -- Un pedido por proveedor, sólo cuando le toca (20261229170000). Primero el que
    -- más pierde si se espera.
    select t.*, row_number() over (order by t.loses desc, t.supplier) as place
      from public.stock_supplier_turns_internal(p_tenant_id, p_now, (select coalesce(jsonb_agg(to_jsonb(needs)), '[]'::jsonb) from needs)) t
     where t.due
  )
$b$),
  jsonb_build_array($a$  select 'stock:buy:' || week.d, 'stock_buy', case when exists (select 1 from wanted w where w.gone) then 'first' else 'calm' end,
         'shop', case when exists (select 1 from wanted w where w.gone) then 2 else 4 end, null, null,
         jsonb_build_object('count', (select count(*) from wanted), 'net', (select sum(w.net) from wanted w),
           -- Lo que no tiene a quién pedirse no está en ningún pedido y no suma. Si a
           -- lo demás le falta un costo, no se dice un total a medias.
           'payable', (select case when bool_and(coalesce(w.net, 0) > 0) then round(sum(w.net *
                         case when taxed.no_tax then 1 else 1.19 end)) end
                       from (select distinct (x.buy->>'supplier_id')::uuid as id from wanted x where x.buy->>'supplier_id' is not null) b
                       cross join lateral (select public.supplier_no_tax_internal(p_tenant_id, b.id) as no_tax) taxed
                       join wanted w on (w.buy->>'supplier_id')::uuid = b.id),
           'suppliers', (select count(distinct w.buy->>'supplier_id') from wanted w),
           'needs', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', w.need_key, 'label', w.label, 'suggest', w.suggest,
                              'state', w.state, 'supplier', w.buy->>'supplier')) order by
                              w.worth desc nulls last,
                              case when w.worth is null then w.gone else w.state = 'none' end desc,
                              w.per_month desc, w.label, w.need_key) from wanted w))
    from week where exists (select 1 from wanted)
$a$, $b$  -- «No corresponde» vale por la semana: si nadie le pidió, a la siguiente vuelve.
  select 'stock:buy:' || t.supplier_id || ':' || week.w, 'stock_buy', case when t.gone > 0 then 'first' else 'calm' end,
         'shop', trim_scale(case when t.gone > 0 then 2 else 4 end + (t.place - 1) * 0.01), null, null,
         jsonb_build_object('count', t.things, 'net', t.net, 'payable', t.payable, 'suppliers', 1, 'needs', t.needs,
           'turn', jsonb_strip_nulls(jsonb_build_object('supplier_id', t.supplier_id, 'supplier', t.supplier, 'units', t.units,
             'gone', nullif(t.gone, 0), 'jobs', nullif(t.jobs, 0), 'last_on', t.last_on, 'days', week.d - t.last_on, 'every_days', t.every_days)))
    from week cross join turns t
$b$)));

select public.patch_function_internal('public.agent_today_title_internal(text, jsonb)', jsonb_build_array(
  jsonb_build_array($a$when 'stock_buy' then 'Lo que faltaba pedir'$a$,
                    $b$when 'stock_buy' then coalesce('Pedido a ' || (p_data#>>'{turn,supplier}'), 'Lo que faltaba pedir')$b$)));

select public.patch_function_internal('public.agent_today_line_internal(text, jsonb, timestamptz, text)', jsonb_build_array(
  jsonb_build_array($a$when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'$a$,
                    $b$when 'stock_buy' then coalesce('Toca pedirle a ' || (p_data#>>'{turn,supplier}') || ': ' || many || case when many = '1' then ' cosa' else ' cosas' end || ' ya en su carro',
                                         'Pedir ' || many || ' cosas a los proveedores')$b$),
  jsonb_build_array($a$    case when p_kind = 'stock_buy' then coalesce(public.agent_money_internal((p_data->>'payable')::numeric) || ' con IVA',
                                               public.agent_money_internal((p_data->>'net')::numeric) || ' neto')$a$,
                    $b$    case when p_kind = 'stock_buy' then concat_ws(' · ', coalesce(public.agent_money_internal((p_data->>'payable')::numeric) || ' con IVA',
                                               public.agent_money_internal((p_data->>'net')::numeric) || ' neto'),
                                               'última compra hace ' || (p_data#>>'{turn,days}') || ' días')$b$)));

-- Que deje de tocar no es haberlo pedido.
select public.patch_function_internal('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($a$                                   and n.kind in ('job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')) then 'moved'
$a$, $b$                                   and n.kind in ('job_unclaimed', 'job_paused', 'job_no_answer', 'job_open_quote')) then 'moved'
               when i.kind = 'stock_buy' and i.item_key ~ '^stock:buy:[0-9a-f-]{36}:'
                    and not public.stock_order_placed_internal(v_tenant, split_part(i.item_key, ':', 3)::uuid, i.first_seen_at) then 'moved'
$b$)));

-- El asistente dice a quién le toca con lo mismo.
select public.patch_function_internal('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($a$      from public.stock_need_position_internal(v_tenant) p where v_forecast
  ), ranked as ($a$, $b$      from public.stock_need_position_internal(v_tenant) p where v_forecast
  ), turns as materialized (
    select t.supplier_id, t.supplier, t.last_on, t.every_days
      from (select 1 where p_scope = 'to_order') asked
     cross join lateral public.stock_supplier_turns_internal(v_tenant, statement_timestamp()) t where t.due
  ), ranked as ($b$),
  jsonb_build_array($a$             case when r.units > 0 and r.buy->>'supplier_id' in ($a$,
                    $b$             (select 'Le toca pedido a ' || t.supplier || ': la última compra fue hace ' || (v_day - t.last_on) || ' días y se le compra cada '
                       || t.every_days || '; su carro ya está armado' from turns t where r.units > 0 and t.supplier_id::text = r.buy->>'supplier_id'),
             case when r.units > 0 and r.buy->>'supplier_id' in ($b$)));

-- Un pedido que AliExpress cerró sin que nadie lo pagara no está por pagar.
select public.patch_function_internal('public.aliexpress_purchase_v1(text)', jsonb_build_array(
  jsonb_build_array($a$                  when v_known.read_at is not null and v_known.paid_text is null then 'unpaid'
                  when v_known.read_at is not null and public.aliexpress_order_void_internal(v_known) then 'cancelled'
$a$, $b$                  when v_known.read_at is not null and public.aliexpress_order_void_internal(v_known) then 'cancelled'
                  when v_known.read_at is not null and v_known.paid_text is null then 'unpaid'
$b$)));

drop function public.patch_function_internal(regprocedure, jsonb);

-- 4. El día en que toca, suena una vez ------------------------------------------------------

create table public.stock_order_presentations (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  last_on date,
  things integer not null,
  units integer not null,
  payable numeric,
  needs jsonb not null,
  notice_id uuid references public.erp_notifications(id) on delete set null,
  presented_at timestamptz not null default clock_timestamp(),
  -- Uno por día: tres carros juntos no los revisa nadie.
  unique (tenant_id, day)
);
create index stock_order_presentations_by_supplier on public.stock_order_presentations (supplier_id, day desc);
create index stock_order_presentations_by_notice on public.stock_order_presentations (notice_id) where notice_id is not null;
alter table public.stock_order_presentations enable row level security;
revoke all on table public.stock_order_presentations from public, anon, authenticated, service_role;
comment on table public.stock_order_presentations is
  'Cada carro que se presentó para pedirlo: a quién, cuándo, con qué y por cuánto (20261229170000). Con esto se mide si lo propuesto es lo que se pidió. No mueve compras ni stock.';

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''supplier_orders''';
begin
  if source like '%stock_order_presentations%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''stock_order_presentations''');
end
$policy$;

-- Las palabras del aviso: a quién, cuánto, qué lleva y hace cuánto no se le compra.
create function public.stock_order_notice_internal(p_supplier text, p_things integer, p_payable numeric, p_needs jsonb, p_days integer)
returns table(title text, body text)
language sql immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select concat_ws(' · ', 'Toca pedir a ' || p_supplier, public.agent_money_internal(p_payable)),
         p_things || case when p_things = 1 then ' cosa' else ' cosas' end || ' en el carro: '
           || (select string_agg((n.value ->> 'label') || ' ×' || (n.value ->> 'suggest'), ', ' order by n.ord)
                 from jsonb_array_elements(p_needs) with ordinality n(value, ord) where n.ord <= 3)
           || case when p_things > 3 then ' y ' || (p_things - 3) || ' más' else '' end || '.'
           || coalesce(' Última compra hace ' || p_days || case when p_days = 1 then ' día.' else ' días.' end, '')
$function$;

create function public.present_stock_orders_internal(p_now timestamptz default clock_timestamp())
returns integer
language plpgsql volatile security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_shop record;
  v_turn record;
  v_day date;
  v_id uuid;
  v_notice uuid;
  v_done integer := 0;
begin
  for v_shop in
    select t.id, s.value as mode
      from public.company_settings s join public.tenants t on t.id = s.tenant_id
     where t.is_active and s.key = 'stock_order_notice_mode' and s.value in ('shadow', 'on')
     order by t.id
  loop
    v_day := (p_now at time zone public.workshop_time_zone_internal(v_shop.id))::date;
    -- Con el taller abierto y tiempo para revisarlo, una vez al día.
    continue when not exists (
      select 1 from public.workshop_open_periods_internal(v_shop.id, v_day, v_day) p
       where p_now between p.opens_at + interval '30 minutes' and p.closes_at - interval '1 hour');
    continue when exists (select 1 from public.stock_order_presentations x where x.tenant_id = v_shop.id and x.day = v_day);

    select t.* into v_turn
      from public.stock_supplier_turns_internal(v_shop.id, p_now) t
      join public.suppliers s on s.id = t.supplier_id and s.tenant_id = v_shop.id
     where t.due
       -- A quien se le escribe, en día de semana.
       and (public.stock_cart_ali_internal(s.website, s.name) or extract(isodow from v_day) < 6)
       -- El mismo pedido no vuelve a sonar antes de una semana.
       and not exists (select 1 from public.stock_order_presentations x
                        where x.tenant_id = v_shop.id and x.supplier_id = t.supplier_id
                          and x.last_on is not distinct from t.last_on and x.day > v_day - 7)
     order by t.loses desc, t.supplier
     limit 1;
    continue when v_turn.supplier_id is null;

    insert into public.stock_order_presentations (tenant_id, day, supplier_id, last_on, things, units, payable, needs, presented_at)
    values (v_shop.id, v_day, v_turn.supplier_id, v_turn.last_on, v_turn.things, v_turn.units, v_turn.payable, v_turn.needs, p_now)
    on conflict (tenant_id, day) do nothing
    returning id into v_id;
    continue when v_id is null;
    v_done := v_done + 1;
    continue when v_shop.mode <> 'on';

    insert into public.erp_notifications (tenant_id, type, title, body, route, entity_type, entity_id, severity, data, occurred_at)
    select v_shop.id, 'stock_order_ready', left(words.title, 160), left(words.body, 400), '/purchases/cart/' || v_turn.supplier_id,
           'stock_order_presentation', v_id, 'info', jsonb_build_object('supplier_id', v_turn.supplier_id, 'day', v_day), p_now
      from public.stock_order_notice_internal(v_turn.supplier, v_turn.things, v_turn.payable, v_turn.needs, v_day - v_turn.last_on) words
    returning id into v_notice;
    continue when v_notice is null;
    update public.stock_order_presentations x set notice_id = v_notice where x.id = v_id;
    perform public.ring_erp_notice_internal(v_shop.id, v_notice);
  end loop;
  return v_done;
end;
$function$;

revoke all on function public.stock_orders_internal(uuid, jsonb), public.stock_supplier_turns_internal(uuid, timestamptz, jsonb),
  public.stock_order_placed_internal(uuid, uuid, timestamptz), public.stock_order_notice_internal(text, integer, numeric, jsonb, integer),
  public.present_stock_orders_internal(timestamptz) from public, anon, authenticated, service_role;

-- Cada hora, después de que se recalcula lo que falta. Fuera de horario no lee nada.
do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_stock_orders';
    perform cron.schedule('vinabike_stock_orders', '34 10-23 * * *', 'select public.present_stock_orders_internal();');
  end if;
end
$cron$;

commit;
