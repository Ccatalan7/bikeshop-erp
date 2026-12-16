-- La semana que terminó, en «Hoy» (2026-12-16).
--
-- El dueño pidió que el agente haga «todo el análisis de gestión de
-- operaciones» y «un registro constante también del desarrollo de redes
-- sociales, de la página web». Las cifras ya existían en cinco pantallas, y hay
-- que acordarse de ir a mirarlas. Esto guarda una fila por semana y, cada
-- lunes, le pone en «Hoy» a quien manda la que terminó contra lo normal.
--
-- Nada de esto llama a un modelo. Lo normal es la semana del medio de las ocho
-- anteriores; lo que depende de tener abierto se compara por hora abierta, para
-- que una semana con feriado no parezca mala.

begin;

set local lock_timeout = '5s';

create table public.week_reviews (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  week_start date not null check (extract(isodow from week_start) = 1),
  open_hours numeric not null check (open_hours >= 0),
  collected numeric not null default 0,
  arrived integer not null default 0,
  delivered integer not null default 0,
  -- Nulo: esa semana todavía no se medía, que no es lo mismo que cero.
  web_visits integer,
  web_contacts integer,
  instagram_published integer,
  instagram_followers integer,
  computed_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, week_start)
);
comment on table public.week_reviews is
  'Una fila por semana (lunes a domingo, hora del taller): lo cobrado, lo que entró y se entregó, la web y el Instagram. La recalcula refresh_week_review_internal cada mañana. Trae plata: se lee sólo por «Hoy», para quien manda.';
alter table public.week_reviews enable row level security;
revoke all on public.week_reviews from public, anon, authenticated;

-- Recalcula las últimas semanas: un pago anulado o una entrega corregida
-- después también cambian la suya.
create or replace function public.refresh_week_review_internal(p_tenant_id uuid, p_weeks integer default 10, p_now timestamptz default clock_timestamp())
returns integer
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_monday date := date_trunc('week', p_now at time zone v_zone)::date;
  v_done integer;
begin
  with weeks as (
    select (v_monday - 7 * g.n) as d0, (v_monday - 7 * g.n)::timestamp at time zone v_zone as t0,
           (v_monday - 7 * g.n + 7)::timestamp at time zone v_zone as t1
      from generate_series(0, least(greatest(p_weeks, 1), 60) - 1) g(n)
  ), jobs as materialized (
    select m.received_at, m.delivered_at
      from public.mechanic_job_milestones_internal_v1(p_tenant_id) m
     where not m.is_test_fixture
  ), since as (
    -- Desde cuándo se anota cada cosa.
    select (select min(t.day) from public.web_presence_traffic_daily t where t.tenant_id = p_tenant_id and t.scope = 'chile') as web,
           -- Las historias traídas a mano del archivo (`archive-…`) son sólo
           -- algunas: cuenta desde la primera que anotó el barrido.
           (select min(m.published_at) from public.web_presence_instagram_media m
             where m.tenant_id = p_tenant_id and m.kind = 'story' and m.media_id ~ '^\d+$') as instagram
  )
  insert into public.week_reviews as r (tenant_id, week_start, open_hours, collected, arrived, delivered,
    web_visits, web_contacts, instagram_published, instagram_followers, computed_at)
  select p_tenant_id, w.d0, public.workshop_open_hours_internal(p_tenant_id, w.t0, w.t1),
         coalesce((select sum(p.amount) from public.sales_payments p
                    where p.tenant_id = p_tenant_id and p.deleted_at is null and p.date >= w.t0 and p.date < w.t1), 0),
         (select count(*) from jobs j where j.received_at >= w.t0 and j.received_at < w.t1),
         (select count(*) from jobs j where j.delivered_at >= w.t0 and j.delivered_at < w.t1),
         case when since.web <= w.d0 then coalesce((select sum(t.sessions) from public.web_presence_traffic_daily t
                    where t.tenant_id = p_tenant_id and t.scope = 'chile' and t.day >= w.d0 and t.day < w.d0 + 7), 0) end,
         case when since.web <= w.d0 then coalesce((select sum(e.event_count) from public.web_presence_events_daily e
                    where e.tenant_id = p_tenant_id and e.scope = 'chile' and e.event_name = 'contact' and e.day >= w.d0 and e.day < w.d0 + 7), 0) end,
         case when since.instagram < w.t1 then (select count(*) from public.web_presence_instagram_media m
                    where m.tenant_id = p_tenant_id and m.removed_at is null and m.published_at >= w.t0 and m.published_at < w.t1) end,
         (select d.followers from public.web_presence_instagram_daily d
           where d.tenant_id = p_tenant_id and d.day >= w.d0 and d.day < w.d0 + 7 order by d.day desc limit 1),
         p_now
    from weeks w cross join since
  on conflict (tenant_id, week_start) do update
    set open_hours = excluded.open_hours, collected = excluded.collected, arrived = excluded.arrived, delivered = excluded.delivered,
        web_visits = excluded.web_visits, web_contacts = excluded.web_contacts, instagram_published = excluded.instagram_published,
        instagram_followers = coalesce(excluded.instagram_followers, r.instagram_followers), computed_at = excluded.computed_at;
  get diagnostics v_done = row_count;
  return v_done;
end;
$function$;

-- Cada taller que tiene a alguien que manda. Uno que falla no deja sin cifras
-- al resto.
create or replace function public.refresh_week_reviews_all_internal()
returns integer
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  for v_tenant in select distinct s.tenant_id from public.company_settings s where s.key = 'agent_today_owner' loop
    begin
      perform public.refresh_week_review_internal(v_tenant);
      v_done := v_done + 1;
    exception when others then
      raise warning 'week_review: % %', v_tenant, sqlstate;
    end;
  end loop;
  return v_done;
end;
$function$;

-- La fila de «Hoy»: la semana que terminó. Se queda hasta que se marque o hasta
-- el otro lunes.
create or replace function public.agent_today_week_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with last as (
    select r.* from public.week_reviews r
     where r.tenant_id = p_tenant_id
       and r.week_start = date_trunc('week', p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date - 7
       and (r.collected > 0 or r.arrived > 0)
  ), cells as (
    select k.n, k.key, k.by_hour, r.week_start, r.open_hours, trim_scale((to_jsonb(r)->>k.key)::numeric) as value
      from last join public.week_reviews r on r.tenant_id = last.tenant_id and r.week_start between last.week_start - 56 and last.week_start
     cross join (values (1, 'collected', true), (2, 'arrived', true), (3, 'delivered', true), (4, 'web_visits', false),
                        (5, 'web_contacts', false), (6, 'instagram_published', false), (7, 'instagram_followers', false)) k(n, key, by_hour)
  ), lines as (
    select c.n, c.key, max(c.value) filter (where c.week_start = last.week_start) as now,
           max(c.value) filter (where c.week_start = last.week_start - 7) as before,
           -- Con menos de cuatro semanas no hay un «normal».
           case when c.key <> 'instagram_followers' and count(c.value) filter (where c.week_start < last.week_start) >= 4 then
             percentile_cont(0.5) within group (order by case when c.by_hour then c.value / nullif(c.open_hours, 0) else c.value end)
               filter (where c.week_start < last.week_start and c.value is not null)
             * case when c.by_hour then last.open_hours else 1 end end as usual,
           jsonb_agg(c.value order by c.week_start) as weeks
      from cells c cross join last
     group by c.n, c.key, c.by_hour, last.week_start, last.open_hours
  )
  select 'week:' || last.week_start, 'week_review', 'calm', 'owner', 7::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('week', jsonb_build_object('from', last.week_start, 'to', last.week_start + 6,
           'holidays', (select count(*) from public.workshop_calendar_days d
                         where d.tenant_id = p_tenant_id and d.closed and d.day between last.week_start and last.week_start + 5),
           'lines', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'now', l.now,
                       'usual', round(l.usual::numeric, case when l.key = 'collected' then -3 else 0 end),
                       'change', case when l.key = 'instagram_followers' then l.now - l.before end)) || jsonb_build_object('weeks', l.weeks) order by l.n)
                       from lines l where l.now is not null)))
    from last
$function$;

create or replace function public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;
  return v_all;
end;
$function$;

-- Cómo se llama ya hecha, y cómo la lee el asistente.
create or replace function public.agent_today_title_internal(p_kind text, p_data jsonb)
returns text
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

create or replace function public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamptz, p_zone text)
returns text
language sql
stable
set search_path = pg_catalog, public
as $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      else coalesce(ask, 'Pendiente') end,
    bike, number,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total) end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

revoke all on function public.refresh_week_review_internal(uuid, integer, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.refresh_week_reviews_all_internal() from public, anon, authenticated, service_role;
revoke all on function public.agent_today_week_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

-- Todas las mañanas a las 7 de Chile, después de que llegan las cifras de Google
-- de ayer (`web-presence-collect-daily`, 9:23 UTC).
do $agenda$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_week_review';
    perform cron.schedule('vinabike_week_review', '3 10 * * *', 'select public.refresh_week_reviews_all_internal()');
  end if;
end;
$agenda$;
select public.refresh_week_reviews_all_internal();

commit;
