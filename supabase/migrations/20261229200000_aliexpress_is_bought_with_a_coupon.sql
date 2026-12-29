-- AliExpress se compra cuando hay cupón (2026-12-29).
--
-- El dueño: «eso es cuando hay cupones de descuento por tramos de pagos. En este momento no
-- hay». En los pedidos leídos se ve: en septiembre todas las líneas bajaron al menos 11,8 %,
-- en noviembre al menos 17 %, y en agosto la mitad no bajó nada. Eso es un cupón, que
-- AliExpress reparte parejo entre todo el pedido, encima de lo que descuenta cada tienda.
--
-- El costo que se muestra ya cuenta con ese descuento, así que presentar el carro un día sin
-- cupón era proponer pagar más de lo que decía. Los cupones salen por campaña, una a tres
-- veces al mes y con fechas que se repiten cada año: el carro se presenta cuando hay una. Si
-- ya le tocaba, espera la que viene, salvo que en esos días se pierda más de lo que baja el
-- cupón o que un trabajo esté esperando su repuesto.

begin;

set local lock_timeout = '5s';

-- 1. Las campañas ---------------------------------------------------------------------------

-- Son de AliExpress y del país, no de un taller.
create table public.aliexpress_sales (
  country text not null default 'CL' check (country ~ '^[A-Z]{2}$'),
  starts_on date not null,
  ends_on date not null,
  name text not null,
  -- «expected»: las fechas del año anterior. «seen»: ya se vieron sus cupones publicados.
  state text not null default 'expected' check (state in ('expected', 'seen')),
  -- Cuánto baja el cupón una compra mediana. Es menos que el descuento sobre su mínimo,
  -- porque casi nunca se compra justo el mínimo.
  off numeric not null check (off >= 0 and off < 0.5),
  -- [{"code", "over", "off"}], en pesos y antes del IVA.
  coupons jsonb not null default '[]'::jsonb check (jsonb_typeof(coupons) = 'array'),
  source text,
  seen_at timestamptz,
  constraint aliexpress_sales_pkey primary key (country, starts_on),
  constraint aliexpress_sales_days check (ends_on between starts_on and starts_on + 40)
);
alter table public.aliexpress_sales enable row level security;
revoke all on table public.aliexpress_sales from public, anon, authenticated, service_role;
comment on table public.aliexpress_sales is
  'Las campañas con cupones de AliExpress por país: desde cuándo, hasta cuándo y cuánto bajan (20261229200000). No es de ningún taller.';

insert into public.aliexpress_sales (starts_on, ends_on, name, state, off, coupons, source, seen_at) values
  ('2026-11-01', '2026-11-18', '11.11', 'seen', 0.15, '[]', 'https://pauta.cl/dato-en-pauta/2026/11/11/aliexpress-lanza-descuentos-de-hasta-80-en-chile-por-11-11-y-black-friday.html', now()),
  ('2026-11-19', '2026-12-03', 'Black Friday', 'seen', 0.15,
   '[{"code":"CLBF03","over":14990,"off":2990},{"code":"CLBF05","over":27990,"off":4990},{"code":"CLBF08","over":44990,"off":7990},{"code":"CLBF12","over":64990,"off":11990},{"code":"CLBF20N","over":114990,"off":19990},{"code":"CLBF33","over":184990,"off":32990},{"code":"CLBF51","over":299990,"off":52990}]',
   'https://duplos.cl/dato-util/aliexpress-black-friday-chile-2026-cupones-descuentos/286767/2026/11/26/', now()),
  ('2026-12-07', '2026-12-13', 'Big Sale', 'seen', 0.08, '[]', 'https://codigodescuentos.com/aliexpress/12-12/', now()),
  ('2026-12-20', '2026-12-23', 'Big Sale', 'seen', 0.08,
   '[{"code":"BDCL02","over":19000,"off":2100},{"code":"BDCL04","over":38000,"off":4300},{"code":"BDCL06","over":63000,"off":6450},{"code":"BDCL10","over":106000,"off":10500},{"code":"BDCL15","over":149000,"off":16000},{"code":"BDCL30","over":288000,"off":32000}]',
   'https://codigodescuentos.com/aliexpress/chile/', now()),
  ('2027-01-01', '2027-01-07', 'Choice Day', 'expected', 0.10, '[]', 'https://premium.gamepedia.jp/shopping/archives/64893', null),
  ('2027-01-11', '2027-01-17', 'Rebajas de enero', 'expected', 0.10, '[]', 'https://premium.gamepedia.jp/shopping/archives/64893', null),
  ('2027-02-01', '2027-02-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-03-01', '2027-03-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-03-15', '2027-03-24', 'Aniversario', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-04-01', '2027-04-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-05-01', '2027-05-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-06-01', '2027-06-10', 'Rebajas de junio', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-06-15', '2027-06-20', 'Mitad de año', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-07-01', '2027-07-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-08-01', '2027-08-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-08-16', '2027-08-25', 'Rebajas de agosto', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-09-01', '2027-09-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-09-13', '2027-09-19', 'Rebajas de septiembre', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-10-01', '2027-10-07', 'Choice Day', 'expected', 0.10, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-11-01', '2027-11-18', '11.11', 'expected', 0.15, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null),
  ('2027-11-19', '2027-12-02', 'Black Friday', 'expected', 0.15, '[]', 'https://mychooz.com/en/info-en/aliexpress-sale-schedule-237827', null);

-- La que está en curso ese día o, si no hay, la que viene.
create function public.aliexpress_sale_internal(p_day date)
returns setof public.aliexpress_sales
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select s.* from public.aliexpress_sales s
   where s.country = 'CL' and s.ends_on >= p_day
   order by s.starts_on limit 1
$function$;

-- «hasta el 7 de enero», «del 1 al 7 de enero», «del 28 de septiembre al 7 de octubre».
create function public.aliexpress_sale_words_internal(p_sale jsonb)
returns text language sql immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select case when (p_sale ->> 'open')::boolean then 'hasta el ' || last.words
              when date_trunc('month', first.day) = date_trunc('month', last.day) then 'del ' || extract(day from first.day) || ' al ' || last.words
              else 'del ' || first.words || ' al ' || last.words end
    from (select (p_sale ->> 'starts_on')::date as starts, (p_sale ->> 'ends_on')::date as ends) sale
   cross join lateral (select sale.starts as day, extract(day from sale.starts) || ' de ' || (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
                         'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from sale.starts)::integer] as words) first
   cross join lateral (select sale.ends as day, extract(day from sale.ends) || ' de ' || (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
                         'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from sale.ends)::integer] as words) last
$function$;

-- 2. A quién le toca, y si conviene esperar -------------------------------------------------

drop function public.stock_supplier_turns_internal(uuid, timestamptz, jsonb);
create function public.stock_supplier_turns_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp(), p_needs jsonb default null)
returns table(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, gone integer, jobs integer,
              loses numeric, needs jsonb, last_on date, every_days integer, usual numeric, sale jsonb, waits boolean, due boolean)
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
         case when sale.starts_on is not null then jsonb_strip_nulls(jsonb_build_object(
           'name', sale.name, 'starts_on', sale.starts_on, 'ends_on', sale.ends_on, 'open', offer.open,
           'expected', nullif(sale.state = 'expected', false), 'off', sale.off, 'coupons', nullif(sale.coupons, '[]'::jsonb),
           -- Cuánto más se pagaría por lo mismo sin el cupón.
           'saves', round(offer.saves))) end,
         turn.ready and offer.waits, turn.ready and not offer.waits
    from orders o
   cross join shop
    left join usual on usual.supplier_id = o.supplier_id
    left join placed on placed.supplier_id = o.supplier_id
    left join public.stock_supplier_cycles chosen on chosen.tenant_id = p_tenant_id and chosen.supplier_id = o.supplier_id
    left join public.stock_supplier_rhythm_internal(p_tenant_id) rhythm on rhythm.supplier_id = o.supplier_id
   cross join lateral (select coalesce(chosen.every_days, rhythm.every_days, 30) as days) cycle
    left join lateral (
      select running.*,
             (select min(later.starts_on) from public.aliexpress_sales later
               where later.country = running.country and later.starts_on > running.ends_on) as following
        from public.suppliers s
       cross join lateral public.aliexpress_sale_internal(shop.today) running
       where s.id = o.supplier_id and s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)) sale on true
   cross join lateral (
      select coalesce(sale.starts_on <= shop.today, false) as open, sale.starts_on - shop.today as days,
             o.counted * sale.off / (1 - sale.off) as saves) coupon
   cross join lateral (
      -- Se espera la campaña si en esos días se pierde menos de lo que baja su cupón. El
      -- repuesto de un trabajo no espera más de tres días.
      select coupon.open, coupon.saves,
             coalesce(not coupon.open and coupon.days <= 21 and (o.jobs = 0 or coupon.days <= 3)
                      and o.loses * coupon.days / 14 < coupon.saves, false) as waits) offer
   cross join lateral (
      -- Le toca cuando pasó lo que suele pasar entre una compra y la otra y ya hay la mitad
      -- de lo que se le suele comprar. O antes, si en dos semanas se juntó lo de siempre. Un
      -- pedido chico espera: el flete cuesta lo mismo. Con la campaña abierta le toca también
      -- si iba a tocarle antes de la siguiente.
      select coalesce(o.counted > 0
                      and ((placed.day + cycle.days <= case when offer.open then coalesce(sale.following, sale.ends_on) else shop.today end
                            and o.counted >= usual.total * 0.5)
                           or (placed.day + 14 <= shop.today and o.counted >= usual.total)), false) as ready) turn
$function$;

-- 3. El aviso y «Hoy» dicen hasta cuándo hay cupón -------------------------------------------

alter table public.stock_order_presentations add column sale jsonb;
comment on column public.stock_order_presentations.sale is 'La campaña de AliExpress con que se presentó, si había.';

drop function public.stock_order_notice_internal(text, integer, numeric, jsonb, integer);
create function public.stock_order_notice_internal(p_supplier text, p_things integer, p_payable numeric, p_needs jsonb, p_days integer, p_sale jsonb default null)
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
           || case when (p_sale ->> 'open')::boolean
                   then case when (p_sale ->> 'expected')::boolean then ' Campaña esperada ' else ' Con cupón ' end
                          || public.aliexpress_sale_words_internal(p_sale) || '.' else '' end
$function$;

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

select public.patch_function_internal('public.present_stock_orders_internal(timestamptz)', jsonb_build_array(
  jsonb_build_array($a$(tenant_id, day, supplier_id, last_on, things, units, payable, needs, presented_at)$a$,
                    $b$(tenant_id, day, supplier_id, last_on, things, units, payable, needs, presented_at, sale)$b$),
  jsonb_build_array($a$v_turn.payable, v_turn.needs, p_now)$a$,
                    $b$v_turn.payable, v_turn.needs, p_now, case when (v_turn.sale ->> 'open')::boolean then v_turn.sale end)$b$),
  jsonb_build_array($a$v_turn.needs, v_day - v_turn.last_on) words$a$, $b$v_turn.needs, v_day - v_turn.last_on, v_turn.sale) words$b$)));

select public.patch_function_internal('public.agent_today_stock_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$'days', week.d - t.last_on, 'every_days', t.every_days)))$a$,
                    $b$'days', week.d - t.last_on, 'every_days', t.every_days,
             'sale', case when (t.sale ->> 'open')::boolean then t.sale - 'open' end)))$b$)));

-- El asistente dice si conviene esperar y por qué.
select public.patch_function_internal('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($a$    select t.supplier_id, t.supplier, t.last_on, t.every_days
      from (select 1 where p_scope = 'to_order') asked
     cross join lateral public.stock_supplier_turns_internal(v_tenant, statement_timestamp()) t where t.due
$a$, $b$    select t.supplier_id, t.supplier, t.last_on, t.every_days, t.waits, t.sale
      from (select 1 where p_scope = 'to_order') asked
     cross join lateral public.stock_supplier_turns_internal(v_tenant, statement_timestamp()) t where t.due or t.waits
$b$),
  jsonb_build_array($a$             (select 'Le toca pedido a ' || t.supplier || ': la última compra fue hace ' || (v_day - t.last_on) || ' días y se le compra cada '
                       || t.every_days || '; su carro ya está armado' from turns t where r.units > 0 and t.supplier_id::text = r.buy->>'supplier_id'),
$a$, $b$             (select case when t.waits
                then 'Conviene esperar para pedirle a ' || t.supplier || ': su próxima campaña con cupones '
                       || case when (t.sale ->> 'expected')::boolean then 'sería ' else 'es ' end || public.aliexpress_sale_words_internal(t.sale)
                       || ', y sin cupón su carro saldría cerca de ' || public.agent_money_internal(round((t.sale ->> 'saves')::numeric, -3)) || ' más'
                else 'Le toca pedido a ' || t.supplier || ': la última compra fue hace ' || (v_day - t.last_on) || ' días y se le compra cada '
                       || t.every_days || '; su carro ya está armado'
                       || case when (t.sale ->> 'open')::boolean then ' y hay campaña con cupones ' || public.aliexpress_sale_words_internal(t.sale) else '' end end
                from turns t where r.units > 0 and t.supplier_id::text = r.buy->>'supplier_id'),
$b$),
  -- El costo ya trae el cupón: que no lea que hoy se paga eso.
  jsonb_build_array($a$ || ' % que suele descontar al pagar', '')$a$, $b$ || ' % que suele bajar al pagar en una campaña con cupones', '')$b$)));

drop function public.patch_function_internal(regprocedure, jsonb);

revoke all on function public.aliexpress_sale_internal(date), public.aliexpress_sale_words_internal(jsonb),
  public.stock_supplier_turns_internal(uuid, timestamptz, jsonb), public.stock_order_notice_internal(text, integer, numeric, jsonb, integer, jsonb)
  from public, anon, authenticated, service_role;

commit;
