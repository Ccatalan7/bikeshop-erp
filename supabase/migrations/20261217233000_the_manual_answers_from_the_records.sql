-- El manual se contesta con los registros (2026-12-17).
--
-- Las preguntas del manual (20261216130000) esperaban una respuesta escrita desde cero,
-- al final de «Hoy». Casi todas se pueden contestar con lo que el ERP ya guarda: cuánto
-- demora cada trabajo, qué queda fuera cuando parece caro, cuántas bicis caben. Así que:
--
-- * Lo que es una cifra se calcula solo y se pone al día cada semana
--   (`shop_manual_facts_internal`, `fact_key`). No hay que confirmarlo ni preguntarlo.
-- * Lo que los registros sugieren llega escrito, con su evidencia, y una persona dice
--   «así es» o lo corrige (`shop_manual_next_internal`). Hasta tres por día y de a una.
-- * Lo que sólo sabe alguien se sigue preguntando, y la respuesta pasa directo al manual.
--
-- Se ofrece cuando está en el local quien más sabe (`shop_manual_teacher` en
-- `company_settings`, el id de su ficha de empleado); sin esa llave, a cualquiera.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217233000_the_manual_answers_from_the_records.sql

begin;

set local lock_timeout = '5s';

alter table public.shop_manual_entries
  add column if not exists fact_key text,
  add column if not exists refreshed_at timestamptz,
  add column if not exists priority integer not null default 50,
  add column if not exists asked_on date;
alter table public.shop_manual_entries drop constraint if exists shop_manual_entries_fact;
alter table public.shop_manual_entries add constraint shop_manual_entries_fact
  check (fact_key is null or source_kind = 'records');
alter table public.shop_manual_entries drop constraint if exists shop_manual_entries_priority;
alter table public.shop_manual_entries add constraint shop_manual_entries_priority check (priority between 0 and 100);
create unique index if not exists shop_manual_entries_one_fact
  on public.shop_manual_entries (tenant_id, fact_key) where fact_key is not null;

comment on column public.shop_manual_entries.fact_key is
  'La cifra que esta entrada mantiene al día sola (`shop_manual_facts_internal`, 20261217233000). Corregirla a mano la reemplaza y deja de actualizarse.';
comment on column public.shop_manual_entries.asked_on is
  'El día en que se dejó para después sin decidirla (20261217233000).';

alter table public.shop_manual_questions add column if not exists title text;
alter table public.shop_manual_questions drop constraint if exists shop_manual_questions_title;
alter table public.shop_manual_questions add constraint shop_manual_questions_title
  check (title is null or length(btrim(title)) between 4 and 160);

comment on column public.shop_manual_questions.title is
  'Con qué título entra al manual al contestarla; sin título, la respuesta queda sólo en la pregunta (20261217233000).';

-- ---------------------------------------------------------------------------
-- Las cifras que el ERP mantiene al día
-- ---------------------------------------------------------------------------

-- Cada una con su texto listo para leer, y sólo cuando hay historia suficiente para
-- decirla. Los trabajos de prueba no cuentan (`mechanic_job_milestones_internal_v1`).
create or replace function public.shop_manual_facts_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns table (fact_key text, area text, title text, body text, why text, keywords text[], note text)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), today as (
    select (p_now at time zone zone.z)::date as d, zone.z from zone
  ), opened as materialized (
    -- Los días en que el taller abrió, numerados: restar dos da los días abiertos.
    select day.open_day, row_number() over (order by day.open_day) as n
      from (select distinct period.open_day
              from today, public.workshop_open_periods_internal(p_tenant_id, today.d - 400, today.d) period) day
  ), mark as materialized (
    select m.job_id, m.received_at, m.ready_at, m.delivered_at,
           (m.received_at at time zone zone.z) as came, (m.ready_at at time zone zone.z) as ready, (m.delivered_at at time zone zone.z) as gone,
           (select count(*) from public.mechanic_job_items item where item.job_id = m.job_id and item.tenant_id = p_tenant_id) as things,
           exists (select 1 from public.mechanic_job_status_transitions move
                    where move.tenant_id = p_tenant_id and move.job_id = m.job_id and move.to_status = 'ESPERANDO_REPUESTOS') as waited
      from zone, public.mechanic_job_milestones_internal_v1(p_tenant_id) m
     where not m.is_test_fixture and m.received_at > p_now - interval '180 days'
  ), finished as materialized (
    select mark.job_id, mark.came, mark.ready, mark.things, mark.waited, (select count(*) from opened where opened.open_day > mark.came::date and opened.open_day <= mark.ready::date) as days
      from mark where mark.ready_at >= mark.received_at and mark.things > 0
  ), sized as (
    select case when f.waited then 5 when f.things = 1 then 1 when f.things <= 3 then 2 when f.things <= 6 then 3 else 4 end as size,
           count(*) as n, ceil(percentile_cont(0.5) within group (order by f.days))::integer as usual,
           ceil(percentile_cont(0.8) within group (order by f.days))::integer as most
      from finished f group by 1
  ), thing as materialized (
    -- Cada cosa de un trabajo con su nombre de todos los días: el servicio, o el tipo de repuesto.
    select distinct f.job_id, f.days, f.came::date = f.ready::date as same_day,
           lower(case when item.item_type = 'service'
             then btrim(regexp_replace(coalesce(product.name, item.product_name), '\s*\(.*\)', '', 'g'))
             else category.name end) as name
      from finished f
      join public.mechanic_job_items item on item.job_id = f.job_id and item.tenant_id = p_tenant_id
      left join public.products product on product.id = item.product_id and product.tenant_id = p_tenant_id
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
     where item.item_type in ('service', 'product')
  ), named as (
    select public.mail_fold_internal(thing.name) as fold, mode() within group (order by thing.name) as name, count(*) as n,
           count(*) filter (where thing.same_day) as same_day
      from thing where thing.name is not null and thing.name <> '' group by 1
  ), picked as (
    select mark.job_id, (mark.gone::date - mark.ready::date) as days
      from mark where mark.delivered_at >= mark.ready_at and mark.ready_at is not null
  ), left_out as (
    select coalesce(lower(case when item.item_type = 'service'
             then btrim(regexp_replace(coalesce(product.name, item.product_name), '\s*\(.*\)', '', 'g'))
             else category.name end), lower(item.product_name)) as name, item.job_id
      from public.mechanic_job_declined_items item
      left join public.products product on product.id = item.product_id and product.tenant_id = p_tenant_id
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
     where item.tenant_id = p_tenant_id and item.origin in ('sheet', 'history') and item.dismissed_at is null
       and item.declined_at > p_now - interval '365 days'
  ), left_names as (
    select mode() within group (order by left_out.name) as name, count(*) as n
      from left_out group by public.mail_fold_internal(left_out.name)
  ), needs as (
    select need.label, need.per_month, row_number() over (order by need.per_month desc, need.label) as n
      from public.stock_needs_now_internal(p_tenant_id) need where need.rhythm = 'always' and need.per_month >= 1
  ), moved as (
    select move.product_id, max(move.date) filter (where move.quantity < 0) as sold
      from public.stock_movements move where move.tenant_id = p_tenant_id group by 1
  ), still as (
    select coalesce(category.name, 'Sin categoría') as name, count(*) as n,
           sum(coalesce(product.stock_quantity, product.inventory_qty, 0) * coalesce(product.cost, 0)) as money
      from public.products product
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
      left join moved on moved.product_id = product.id
     where product.tenant_id = p_tenant_id and product.is_active and coalesce(product.stock_quantity, product.inventory_qty, 0) > 0
       and product.created_at < p_now - interval '365 days' and coalesce(moved.sold, '-infinity') < p_now - interval '365 days'
     group by 1
  ), stay as materialized (
    -- Lo que ocupa lugar: desde que llega hasta que se entrega o se cierra.
    select mark.came::date as from_day,
           coalesce(mark.gone, case when status.stage = 'cerrado' then job.status_updated_at at time zone zone.z end)::date as to_day
      from mark cross join zone
      join public.mechanic_jobs job on job.id = mark.job_id and job.tenant_id = p_tenant_id
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = p_tenant_id
  ), inside as (
    select day.open_day, count(stay.from_day) as n
      from opened day cross join today
      left join stay on stay.from_day <= day.open_day and coalesce(stay.to_day, 'infinity'::date) > day.open_day
     where day.open_day between today.d - 120 and today.d - 1
     group by 1
  ), weekly as (
    select date_trunc('week', finished.ready)::date as week, count(*) as n
      from finished cross join today
     where finished.ready::date between today.d - 90 and today.d - extract(isodow from today.d)::integer
     group by 1
  ), journey as (
    select supplier.name, shipped.order_id,
           min(shipped.occurred_at) filter (where shipped.kind in ('ordered', 'invoiced')) as asked,
           min(shipped.occurred_at) filter (where shipped.kind in ('delivered', 'received')) as came
      from public.supplier_order_events shipped
      join public.suppliers supplier on supplier.id = shipped.supplier_id and supplier.tenant_id = p_tenant_id
     where shipped.tenant_id = p_tenant_id and shipped.order_id is not null
     group by 1, 2
  ), travel as (
    select journey.name, count(*) as n, min(days.d) as least, max(days.d) as most
      from journey cross join zone
      cross join lateral (select (journey.came at time zone zone.z)::date - (journey.asked at time zone zone.z)::date as d) days
     where journey.came > journey.asked group by 1
  ), bill as (
    select case when f.things <= 2 then 1 when f.things <= 4 then 2 else 3 end as size,
           count(*) as n, percentile_cont(array[0.25, 0.75]) within group (order by paid.total) as span
      from finished f
      cross join lateral (select sum(item.total_price) as total from public.mechanic_job_items item
                           where item.job_id = f.job_id and item.tenant_id = p_tenant_id) paid
     where paid.total > 0 group by 1
  )
  select 'plazo'::text, 'clientes'::text, 'Para cuándo prometer una bici'::text,
         'En días con el taller abierto, desde que llega hasta que está lista:' || string_agg(E'\n' || case sized.size
             when 1 then '1 cosa: ' when 2 then '2 o 3 cosas: ' when 3 then '4 a 6: ' when 4 then '7 o más: ' else 'Si falta un repuesto: ' end
             || case sized.usual when 0 then 'el mismo día' when 1 then '1 día' else sized.usual || ' días' end
             || case when sized.most > sized.usual then ', hasta ' || sized.most
                  || case when sized.usual > 0 then '' when sized.most = 1 then ' día' else ' días' end else '' end || '.', '' order by sized.size),
         '8 de cada 10 trabajos salen dentro del número más alto: ése es el que se promete.'::text,
         array['demora', 'plazo', 'fecha', 'cuánto se demora', 'para cuándo', 'lista', 'promesa'],
         sum(sized.n) || ' trabajos terminados en los últimos seis meses'
    from sized where sized.n >= 8 having sum(sized.n) >= 60
  union all
  select 'hoy_mismo', 'clientes', 'La quiere para hoy',
         'Con una sola cosa y antes de las 16:00, sale el mismo día ' || one.same || ' de ' || one.n || ' veces. Con 2 o 3 cosas, ' || few.same || ' de ' || few.n || '.'
         || coalesce(E'\nLo que más sale en el día: ' || (select string_agg(top.name, ', ' order by top.same_day::numeric / top.n desc)
              from (select named.name, named.n, named.same_day from named where named.n >= 8 and named.same_day::numeric / named.n >= 0.25 order by named.same_day::numeric / named.n desc limit 6) top) || '.', '')
         || coalesce(E'\nLo que no ha salido el mismo día: ' || (select string_agg(never.name, ', ' order by never.n desc)
              from (select named.name, named.n from named where named.n >= 6 and named.same_day = 0 order by named.n desc limit 6) never) || '.', ''),
         null, array['urgente', 'hoy mismo', 'apurado', 'altiro', 'en el día', 'esperar'],
         (one.n + few.n) || ' trabajos de los últimos seis meses'
    from (select count(*) as n, count(*) filter (where f.came::date = f.ready::date) as same from finished f where f.things = 1 and f.came::time < '16:00') one
   cross join (select count(*) as n, count(*) filter (where f.came::date = f.ready::date) as same from finished f where f.things between 2 and 3 and f.came::time < '16:00') few
   where one.n >= 15 and few.n >= 15
  union all
  select 'retiro', 'clientes', 'Cuánto demoran en venir a buscarla',
         count(*) filter (where picked.days = 0) || ' de ' || count(*) || ' vinieron el mismo día en que quedó lista y 8 de cada 10, '
         || case ceil(percentile_cont(0.8) within group (order by picked.days))::integer when 0 then 'también' when 1 then 'a más tardar al otro día'
              else 'dentro de ' || ceil(percentile_cont(0.8) within group (order by picked.days))::integer || ' días' end
         || E'.\nMás de una semana: ' || count(*) filter (where picked.days > 7) || '.',
         null, array['retiro', 'retirar', 'buscar', 'no viene', 'insistir'], count(*) || ' entregas de los últimos seis meses'
    from picked having count(*) >= 60
  union all
  select 'queda_fuera', 'clientes', 'Qué se deja para después cuando parece caro',
         'Lo que más queda fuera: ' || (select string_agg(top.name || ' (' || top.n || ')', ', ' order by top.n desc, top.name)
            from (select left_names.name, left_names.n from left_names order by left_names.n desc, left_names.name limit 7) top) || '.',
         null, array['caro', 'abaratar', 'sacar', 'rebajar', 'lo indispensable', 'para después'],
         count(*) || ' cosas dejadas para después en ' || count(distinct left_out.job_id) || ' trabajos'
    from left_out having count(*) >= 20
  union all
  select 'se_usa', 'compras', 'Lo que más se usa al mes',
         string_agg(needs.label || ': ' || replace(trim(trailing '.' from trim(trailing '0' from needs.per_month::text)), '.', ','), E'\n' order by needs.n),
         '«Hoy» avisa cuando queda menos de un mes.', array['reponer', 'stock', 'cuánto comprar', 'pedido', 'se acaba', 'no puede faltar'],
         'ventas y trabajos de los últimos doce meses'
    from needs where needs.n <= 14 having count(*) >= 5
  union all
  select 'parado', 'compras', 'Lo que no se ha vendido en un año',
         string_agg(top.name || ': ' || top.n || case top.n when 1 then ' producto, $' else ' productos, $' end || replace(to_char(round(top.money), 'FM999G999G999'), ',', '.'), E'\n' order by top.money desc),
         null, array['no comprar', 'parado', 'liquidar', 'sobra', 'no se vende'],
         'a costo, productos con más de un año en el local'
    from (select still.name, still.n, still.money from still order by still.money desc limit 8) top having count(*) >= 3
  union all
  select 'a_la_vez', 'taller', 'Cuántas bicis hay a la vez',
         'Lo normal son ' || (percentile_cont(0.5) within group (order by inside.n))::integer || '; el día más lleno de los últimos cuatro meses hubo ' || max(inside.n)
         || E'.\nSalen ' || (select min(weekly.n) || ' a ' || max(weekly.n) from weekly) || ' por semana.',
         null, array['capacidad', 'cuántas caben', 'espacio', 'lleno', 'decir que no'], 'días abiertos de los últimos cuatro meses'
    from inside having count(*) >= 40 and (select count(*) from weekly) >= 8
  union all
  select 'llegan', 'proveedores', 'Cuánto demora en llegar cada pedido',
         string_agg(travel.name || ': ' || case when travel.least = travel.most then travel.most::text else travel.least || ' a ' || travel.most end
           || case travel.most when 1 then ' día' else ' días' end, E'\n' order by travel.most, travel.name),
         null, array['despacho', 'demora', 'proveedor', 'cuándo llega'], sum(travel.n) || ' pedidos seguidos por correo, del pedido a la entrega'
    from travel where travel.n >= 2 having sum(travel.n) >= 5
  union all
  select 'cuanto_sale', 'precios', 'En cuánto terminan los trabajos',
         string_agg(case bill.size when 1 then '1 o 2 cosas: ' when 2 then '3 o 4: ' else '5 o más: ' end
           || case when round(bill.span[1]::numeric, -3) = round(bill.span[2]::numeric, -3) then 'cerca de $' else 'entre $'
                || replace(to_char(round(bill.span[1]::numeric, -3), 'FM999G999G999'), ',', '.') || ' y $' end
           || replace(to_char(round(bill.span[2]::numeric, -3), 'FM999G999G999'), ',', '.') || '.', E'\n' order by bill.size)
         || E'\nEl precio sale del diagnóstico, que no se cobra.',
         null, array['cuánto sale', 'cuánto cuesta', 'mantención', 'valor', 'precio promedio'],
         sum(bill.n) || ' trabajos de los últimos seis meses; la mitad del medio de cada grupo'
    from bill where bill.n >= 12 having count(*) = 3
$function$;

-- Una entrada por cifra. La que alguien corrigió o retiró no vuelve.
create or replace function public.refresh_shop_manual_facts_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_fact record;
  v_done integer := 0;
begin
  for v_fact in select f.* from public.shop_manual_facts_internal(p_tenant_id, p_now) f where f.body is not null loop
    insert into public.shop_manual_entries as entry (
      tenant_id, area, title, body, why, keywords, source_kind, source_note, said_on, fact_key, refreshed_at)
    values (p_tenant_id, v_fact.area, v_fact.title, left(v_fact.body, 1600), v_fact.why, v_fact.keywords, 'records',
            left(v_fact.note, 200), public.tenant_business_date(p_tenant_id, p_now), v_fact.fact_key, p_now)
    on conflict (tenant_id, fact_key) where fact_key is not null do update
      set area = excluded.area, title = excluded.title, body = excluded.body, why = excluded.why, keywords = excluded.keywords,
          source_note = excluded.source_note, said_on = excluded.said_on, refreshed_at = excluded.refreshed_at
      where entry.retired_at is null;
    if found then
      v_done := v_done + 1;
    end if;
  end loop;
  return v_done;
end;
$function$;

create or replace function public.refresh_shop_manual_facts_all_internal()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  -- Sólo quien lleva un manual.
  for v_tenant in
    select t.id from public.tenants t
     where t.is_active and exists (select 1 from public.shop_manual_entries e where e.tenant_id = t.id)
  loop
    begin
      v_done := v_done + public.refresh_shop_manual_facts_internal(v_tenant);
    exception when others then
      raise warning 'shop_manual_facts: % %', v_tenant, sqlstate;
    end;
  end loop;
  return v_done;
end;
$function$;

-- ---------------------------------------------------------------------------
-- Confirmar de a una
-- ---------------------------------------------------------------------------

-- ¿Está en el local quien puede contestar? Sin nadie nombrado, cualquiera. El dueño,
-- siempre.
create or replace function public.shop_manual_teacher_in_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select p_actor is not distinct from coalesce(public.agent_today_owner_internal(p_tenant_id), '00000000-0000-0000-0000-000000000000'::uuid)
      or not exists (select 1 from public.company_settings s
                      where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher' and btrim(s.value) <> '')
      or exists (
        select 1
          from public.company_settings s
          join public.attendances a on a.tenant_id = p_tenant_id and a.employee_id::text = btrim(s.value)
         where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher'
           and a.check_out is null and a.check_in > p_now - interval '16 hours')
$function$;

-- Lo que espera una decisión, en orden: lo importante primero y lo que hoy se dejó para
-- después, al final.
create or replace function public.shop_manual_pending_internal(p_tenant_id uuid, p_today date)
returns table (kind text, id uuid, area text, title text, body text, why text, note text, n bigint)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select w.kind, w.id, w.area, w.title, w.body, w.why, w.note,
         row_number() over (order by w.asked_on is not distinct from p_today, w.priority desc, w.created_at, w.id)
    from (select 'entry'::text as kind, e.id, e.area, e.title, e.body, e.why, e.source_note as note, e.asked_on, e.priority, e.created_at
            from public.shop_manual_entries e
           where e.tenant_id = p_tenant_id and e.retired_at is null and e.reviewed_at is null
             and e.fact_key is null and e.source_kind in ('records', 'research')
          union all
          select 'question', q.id, q.area, q.question, q.context, null, null, q.asked_on, q.priority, q.created_at
            from public.shop_manual_questions q
           where q.tenant_id = p_tenant_id and q.answered_at is null and q.dropped_at is null) w
$function$;

-- La que toca ahora, o nada: tres decisiones por día.
create or replace function public.shop_manual_next_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (day date, left_today integer, ask jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with today as (
    select public.tenant_business_date(p_tenant_id, p_now) as d, public.workshop_time_zone_internal(p_tenant_id) as z
  ), decided as (
    select (select count(*) from public.shop_manual_entries e
             where e.tenant_id = p_tenant_id and e.source_kind in ('records', 'research') and e.fact_key is null
               and greatest(e.reviewed_at, e.retired_at) >= today.d::timestamp at time zone today.z)
         + (select count(*) from public.shop_manual_questions q
             where q.tenant_id = p_tenant_id and greatest(q.answered_at, q.dropped_at) >= today.d::timestamp at time zone today.z) as n
      from today
  )
  select today.d, (least(3 - decided.n, next.total))::integer,
         jsonb_strip_nulls(jsonb_build_object('kind', next.kind, 'id', next.id, 'area', next.area, 'title', next.title,
           'body', next.body, 'why', next.why, 'note', next.note, 'done', decided.n, 'total', next.total))
    from today cross join decided
    join lateral (select p.*, count(*) over () as total from public.shop_manual_pending_internal(p_tenant_id, today.d) p order by p.n limit 1) next on true
   where decided.n < 3 and public.shop_manual_teacher_in_internal(p_tenant_id, p_actor, p_now)
$function$;

-- «Otra»: queda para otro día, sin decidir.
create or replace function public.skip_shop_manual_v1(p_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_today date := public.tenant_business_date(v_tenant);
begin
  update public.shop_manual_entries e set asked_on = v_today
   where e.id = p_id and e.tenant_id = v_tenant and e.retired_at is null and e.reviewed_at is null;
  if not found then
    update public.shop_manual_questions q set asked_on = v_today
     where q.id = p_id and q.tenant_id = v_tenant and q.answered_at is null and q.dropped_at is null;
    if not found then
      raise exception 'shop_manual_entry_not_found' using errcode = 'P0002';
    end if;
  end if;
end;
$function$;

-- La respuesta entra al manual como la dijo, ya revisada por quien la dio.
create or replace function public.answer_shop_manual_question_v1(p_id uuid, p_answer text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_answer text := nullif(btrim(p_answer), '');
  v_question public.shop_manual_questions%rowtype;
  v_entry uuid;
begin
  -- Sin respuesta es «no sé» o «no corresponde»: se descarta y no vuelve.
  update public.shop_manual_questions q
     set answer = v_answer,
         answered_at = case when v_answer is not null then clock_timestamp() end,
         answered_by = case when v_answer is not null then auth.uid() end,
         dropped_at = case when v_answer is null then clock_timestamp() end
   where q.id = p_id and q.tenant_id = v_tenant and q.answered_at is null
  returning q.* into v_question;
  if v_question.id is null then
    raise exception 'shop_manual_question_not_found' using errcode = 'P0002';
  end if;
  if v_answer is not null and v_question.title is not null and length(v_answer) >= 4 then
    insert into public.shop_manual_entries (
      tenant_id, area, title, body, source_kind, source_note, said_on, reviewed_at, reviewed_by, created_by)
    values (v_tenant, v_question.area, v_question.title, left(v_answer, 1600), 'team', 'Contestada en el ERP',
            public.tenant_business_date(v_tenant), clock_timestamp(), auth.uid(), auth.uid())
    returning id into v_entry;
    update public.shop_manual_questions q set entry_id = v_entry where q.id = v_question.id and q.tenant_id = v_tenant;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('id', v_question.id, 'answered', v_answer is not null, 'entry_id', v_entry));
end;
$function$;

-- ---------------------------------------------------------------------------
-- Leer
-- ---------------------------------------------------------------------------

create or replace function public.shop_manual_entry_json_internal(p_entry public.shop_manual_entries)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_entry).id, 'area', (p_entry).area, 'title', (p_entry).title, 'body', (p_entry).body,
    'why', (p_entry).why, 'keywords', to_jsonb((p_entry).keywords), 'source_kind', (p_entry).source_kind,
    'source_note', (p_entry).source_note, 'said_on', (p_entry).said_on,
    'reviewed_at', (p_entry).reviewed_at, 'created_at', (p_entry).created_at,
    -- La mantiene al día el ERP.
    'live', nullif((p_entry).fact_key is not null, false),
    -- Los registros la sugieren y nadie la ha confirmado.
    'pending', nullif((p_entry).fact_key is null and (p_entry).reviewed_at is null
                      and (p_entry).source_kind in ('records', 'research'), false)))
$function$;

create or replace function public.shop_manual_v1(p_query text default null, p_area text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
begin
  return jsonb_build_object(
    'entries', coalesce((
      select jsonb_agg(public.shop_manual_entry_json_internal(s.entry) order by s.ord)
        from (select f.entry, row_number() over () as ord
                from public.shop_manual_search_internal(v_tenant, p_query, p_area, 500) f) s), '[]'::jsonb),
    'questions', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', q.id, 'area', q.area, 'question', q.question, 'context', q.context))
                       order by q.priority desc, q.created_at)
        from public.shop_manual_questions q
       where q.tenant_id = v_tenant and q.answered_at is null and q.dropped_at is null
         and (p_area is null or q.area = p_area)), '[]'::jsonb),
    'open_questions', (
      select count(*) from public.shop_manual_questions q
       where q.tenant_id = v_tenant and q.answered_at is null and q.dropped_at is null));
end;
$function$;

-- Una cifra al día no espera que nadie la confirme.
create or replace function public.assistant_search_shop_manual_v1(p_query text, p_limit integer DEFAULT 6)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_tenant uuid;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_query is null or btrim(p_query) = '' or octet_length(p_query) > 240
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  with found as (
    select f.entry as e, row_number() over () as n
      from public.shop_manual_search_internal(v_tenant, p_query, null, 50) f
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'entityId', (e).id,
           'area', (e).area,
           'title', public.assistant_truncate_utf8_internal_v1((e).title, 200),
           'body', array(
             select public.assistant_truncate_utf8_internal_v1(btrim(line), 500)
               from regexp_split_to_table((e).body, E'\\n+') line where btrim(line) <> '' limit 8),
           'why', nullif(public.assistant_truncate_utf8_internal_v1(coalesce((e).why, ''), 500), ''),
           'saidBy', case (e).source_kind when 'owner' then 'el dueño' when 'team' then 'el equipo del taller'
                                          when 'records' then 'los registros del ERP' else 'una fuente de afuera' end,
           'saidOn', (e).said_on::text,
           'confirmed', (e).reviewed_at is not null or (e).source_kind = 'owner' or (e).fact_key is not null) order by n)
           filter (where n <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from found;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

-- «Hoy» lleva la que toca, con su texto: se lee y se decide ahí mismo.
do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_at integer := position('  -- Hasta tres preguntas por día.' in v_def);
begin
  if position('shop_manual_next_internal' in v_def) > 0 then
    return;
  end if;
  if v_at = 0 then
    raise exception 'agent_today_tasks_internal no tiene la parte de las preguntas';
  end if;
  execute left(v_def, v_at - 1) || $new$  -- Cómo se hace aquí, de a una.
  select 'questions:' || manual.day, 'questions', 'calm', 'shop', 60::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', manual.left_today, 'ask', manual.ask)
    from public.shop_manual_next_internal(p_tenant_id, p_actor, p_now) manual
$function$
$new$;
end;
$patch$;

revoke all on function public.shop_manual_facts_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.refresh_shop_manual_facts_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.refresh_shop_manual_facts_all_internal() from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_teacher_in_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_pending_internal(uuid, date) from public, anon, authenticated, service_role;
revoke all on function public.shop_manual_next_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.skip_shop_manual_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.skip_shop_manual_v1(uuid) to authenticated;

-- Los lunes, antes de abrir.
do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('vinabike_shop_manual_facts', '40 9 * * 1', 'select public.refresh_shop_manual_facts_all_internal()');
  end if;
end;
$cron$;

select public.refresh_shop_manual_facts_all_internal() as cifras_al_dia;

notify pgrst, 'reload schema';

commit;
