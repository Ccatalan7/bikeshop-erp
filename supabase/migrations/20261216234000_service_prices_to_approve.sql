-- Precios de servicios por aprobar (2026-12-16).
--
-- El dueño: «hace mucho no hacemos reestructuración de precios, muchos precios
-- deben estar obsoletos, no están actualizados».
--
-- * Lo que se cobra de verdad sale de las facturas. Cuando el taller cobra por
--   sobre su propia lista una y otra vez, la lista quedó atrás.
-- * Lo que cobran otros talleres se anota con su fuente y su fecha. Muchos no
--   publican lista: alguien pregunta y lo agrega a mano.
-- * El precio propuesto es un criterio, no una fórmula: lo escribe quien hace el
--   análisis, con su motivo, y lo aprueba una persona. Nada cambia solo.
-- * Cada cambio de precio de un producto queda anotado, lo haga quien lo haga:
--   sin el antes no se puede saber si subirlo salió bien.
--
-- Fuera del respaldo del taller.

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- Las tablas
-- ---------------------------------------------------------------------------

-- Lo que cobra otro taller por lo mismo.
create table if not exists public.service_market_prices (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  source text not null,
  place text,
  price numeric not null,
  url text,
  read_on date not null,
  actor uuid,
  created_at timestamptz not null default clock_timestamp(),
  constraint service_market_prices_source check (btrim(source) <> '' and length(source) <= 80),
  constraint service_market_prices_place check (place is null or length(place) <= 80),
  constraint service_market_prices_price check (price > 0 and price <= 10000000),
  constraint service_market_prices_url check (url is null or (url ~ '^https://' and length(url) <= 500))
);

-- Uno por taller y servicio: volver a preguntar lo pone al día.
create unique index if not exists service_market_prices_one_per_shop
  on public.service_market_prices (tenant_id, product_id, lower(source), lower(coalesce(place, '')));

-- Un precio propuesto, con su motivo. Uno abierto por servicio.
create table if not exists public.service_price_proposals (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  price numeric not null,
  -- El de la lista cuando se propuso.
  seen_price numeric not null,
  reason text not null,
  state text not null default 'open',
  created_at timestamptz not null default clock_timestamp(),
  decided_at timestamptz,
  actor uuid,
  -- El que se aprobó, que puede no ser el propuesto.
  applied_price numeric,
  constraint service_price_proposals_price check (price > 0 and price <= 10000000),
  constraint service_price_proposals_reason check (btrim(reason) <> '' and length(reason) <= 200),
  constraint service_price_proposals_state check (state in ('open', 'applied', 'dismissed', 'replaced')),
  constraint service_price_proposals_decided check ((state = 'open') = (decided_at is null))
);

create unique index if not exists service_price_proposals_one_open
  on public.service_price_proposals (tenant_id, product_id) where state = 'open';

-- Cada cambio de precio de un producto, para medir después si salió bien.
create table if not exists public.product_price_changes (
  id bigint generated always as identity primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null,
  old_price numeric,
  new_price numeric,
  changed_at timestamptz not null default clock_timestamp(),
  actor uuid
);

create index if not exists product_price_changes_product on public.product_price_changes (tenant_id, product_id, changed_at desc);

alter table public.service_market_prices enable row level security;
alter table public.service_price_proposals enable row level security;
alter table public.product_price_changes enable row level security;

revoke all on public.service_market_prices from public, anon, authenticated;
revoke all on public.service_price_proposals from public, anon, authenticated;
revoke all on public.product_price_changes from public, anon, authenticated;

create or replace function private.product_price_change_note()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  -- Anotar nunca detiene un guardado.
  insert into public.product_price_changes (tenant_id, product_id, old_price, new_price, actor)
  select new.tenant_id, new.id, old.price, new.price, auth.uid()
    from public.tenants t where t.id = new.tenant_id;
  return null;
end;
$function$;

drop trigger if exists zzz_product_price_change_note on public.products;
create trigger zzz_product_price_change_note
  after update of price on public.products
  for each row when (old.price is distinct from new.price)
  execute function private.product_price_change_note();

-- ---------------------------------------------------------------------------
-- La lectura
-- ---------------------------------------------------------------------------

-- Los servicios que se hacen al menos una vez al mes, más los que tienen algo
-- por decidir o una referencia: cuánto dice la lista, cuánto se cobra y cuánto
-- cobran otros. Lo que entraría de más al mes se cuenta contra lo que ya se
-- cobra: subir la lista hasta ahí no suma nada. Si se cobra menos que la lista
-- (un descuento de costumbre), se cuenta contra la lista, que es lo prudente.
create or replace function public.service_prices_now_internal(p_tenant_id uuid)
returns table (product_id uuid, name text, sku text, price numeric, on_web boolean, per_month numeric, charged numeric,
  times integer, above integer, below integer, market jsonb, market_price numeric, proposal jsonb, gain numeric, changed jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with today as (
    select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as d
  ), services as (
    select p.id, p.name, p.sku, p.price, coalesce(p.show_on_website and p.is_published, false) as on_web
      from public.products p
     where p.tenant_id = p_tenant_id and p.is_service and p.is_active and p.merged_into_product_id is null
  ), lines as (
    select s.id, s.price, (item.value->>'quantity')::numeric as quantity, (item.value->>'unit_price')::numeric as unit_price
      from today
      join public.sales_invoices i on i.tenant_id = p_tenant_id and i.date >= today.d - 183 and i.voided_at is null
       and coalesce(i.status, '') not in ('cancelled', 'draft', 'void', 'voided')
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join services s on s.id::text = item.value->>'product_id'
     where coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$' and coalesce(item.value->>'unit_price', '') ~ '^\d+(\.\d+)?$'
  ), used as (
    select l.id, round(sum(l.quantity) / 6.0, 1) as per_month, round(sum(l.quantity * l.unit_price) / nullif(sum(l.quantity), 0)) as charged,
           count(*)::integer as times, (count(*) filter (where l.unit_price > l.price))::integer as above,
           (count(*) filter (where l.unit_price < l.price))::integer as below
      from lines l where l.quantity > 0 and l.unit_price > 0 group by l.id
  ), others as (
    select m.product_id as id, round(percentile_cont(0.5) within group (order by m.price)::numeric) as middle,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', m.id, 'source', m.source, 'place', m.place, 'price', m.price,
             'url', m.url, 'read_on', m.read_on)) order by m.price, m.source) as list
      from public.service_market_prices m where m.tenant_id = p_tenant_id group by m.product_id
  )
  select s.id, s.name, s.sku, s.price, s.on_web, coalesce(u.per_month, 0), u.charged, coalesce(u.times, 0), coalesce(u.above, 0),
         coalesce(u.below, 0), coalesce(o.list, '[]'::jsonb), o.middle,
         case when a.id is not null then jsonb_build_object('id', a.id, 'price', a.price, 'reason', a.reason, 'created_at', a.created_at) end,
         case when a.price > s.price then
                greatest(round((a.price - greatest(u.charged, s.price)) * coalesce(u.per_month, 0), -2), 0)
              when a.price < s.price then round((a.price - s.price) * coalesce(u.per_month, 0), -2) end,
         last.changed
    from services s
    left join used u on u.id = s.id
    left join others o on o.id = s.id
    left join public.service_price_proposals a on a.tenant_id = p_tenant_id and a.product_id = s.id and a.state = 'open'
      and a.price is distinct from s.price
    left join lateral (
      select jsonb_build_object('from', c.old_price, 'at', c.changed_at) as changed
        from public.product_price_changes c
       where c.tenant_id = p_tenant_id and c.product_id = s.id and c.new_price = s.price
       order by c.changed_at desc, c.id desc limit 1
    ) last on true
   where a.id is not null or o.id is not null or u.per_month >= 1
$function$;

create or replace function public.service_prices_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
set statement_timeout to '5s'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'can_decide', public.can_edit_tenant_settings(v_tenant),
    'services', coalesce((
      select jsonb_agg(jsonb_strip_nulls(to_jsonb(s))
                       order by s.proposal is null, s.gain desc nulls last, s.charged * s.per_month desc nulls last, s.name)
        from public.service_prices_now_internal(v_tenant) s), '[]'::jsonb));
end;
$function$;

-- ---------------------------------------------------------------------------
-- Las decisiones
-- ---------------------------------------------------------------------------

-- Cambia la lista de uno o varios servicios: todos o ninguno. `seen` es el
-- precio que la persona tenía a la vista; si cambió entre medio, no se pisa.
-- Con p_reopen se deshace: vuelve el precio de antes y la propuesta.
create or replace function public.service_prices_apply_v1(p_changes jsonb, p_reopen boolean default false)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_change record;
  v_price numeric;
  v_done integer := 0;
begin
  if v_tenant is null or not public.can_edit_tenant_settings(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes) not between 1 and 100 then
    raise exception 'service_prices_invalid' using errcode = '22023';
  end if;
  for v_change in
    select c.product_id, c.price, c.seen
      from jsonb_to_recordset(p_changes) c(product_id uuid, price numeric, seen numeric)
     order by c.product_id
  loop
    if v_change.product_id is null or v_change.seen is null or v_change.price is null
       or v_change.price <= 0 or v_change.price > 10000000 or v_change.price <> trunc(v_change.price) then
      raise exception 'service_prices_invalid' using errcode = '22023';
    end if;
    select p.price into v_price from public.products p
     where p.tenant_id = v_tenant and p.id = v_change.product_id and p.is_service and p.is_active and p.merged_into_product_id is null
     for update;
    if not found then
      raise exception 'service_prices_unknown' using errcode = '22023';
    end if;
    if v_price is distinct from v_change.seen then
      raise exception 'service_prices_changed' using errcode = 'PT409';
    end if;
    update public.products p set price = v_change.price, updated_at = clock_timestamp()
     where p.tenant_id = v_tenant and p.id = v_change.product_id and p.price is distinct from v_change.price;
    if p_reopen then
      update public.service_price_proposals a
         set state = 'open', decided_at = null, actor = null, applied_price = null
       where a.id = (select last.id from public.service_price_proposals last
                      where last.tenant_id = v_tenant and last.product_id = v_change.product_id and last.state = 'applied'
                        and last.applied_price = v_change.seen
                      order by last.decided_at desc limit 1)
         and not exists (select 1 from public.service_price_proposals other
                          where other.tenant_id = v_tenant and other.product_id = v_change.product_id and other.state = 'open');
    else
      update public.service_price_proposals a
         set state = 'applied', decided_at = clock_timestamp(), actor = auth.uid(), applied_price = v_change.price
       where a.tenant_id = v_tenant and a.product_id = v_change.product_id and a.state = 'open';
    end if;
    v_done := v_done + 1;
  end loop;
  return v_done;
end;
$function$;

-- «Queda igual»: no se vuelve a ofrecer hasta que alguien proponga otro.
create or replace function public.service_price_keep_v1(p_product_id uuid, p_undo boolean default false)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.can_edit_tenant_settings(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  if p_undo then
    update public.service_price_proposals a set state = 'open', decided_at = null, actor = null
     where a.id = (select last.id from public.service_price_proposals last
                    where last.tenant_id = v_tenant and last.product_id = p_product_id and last.state = 'dismissed'
                    order by last.decided_at desc limit 1)
       and not exists (select 1 from public.service_price_proposals other
                        where other.tenant_id = v_tenant and other.product_id = p_product_id and other.state = 'open');
  else
    update public.service_price_proposals a set state = 'dismissed', decided_at = clock_timestamp(), actor = auth.uid()
     where a.tenant_id = v_tenant and a.product_id = p_product_id and a.state = 'open';
  end if;
end;
$function$;

-- Lo que cobra otro taller, cuando alguien lo averigua: se pregunta por varios
-- servicios a la vez, y entran todos o ninguno.
create or replace function public.service_market_prices_add_v1(p_source text, p_prices jsonb,
  p_place text default null, p_url text default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_given integer;
  v_saved integer;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_prices) is distinct from 'array' or jsonb_array_length(p_prices) not between 1 and 100 then
    raise exception 'service_prices_invalid' using errcode = '22023';
  end if;
  select count(distinct g.product_id) into v_given from jsonb_to_recordset(p_prices) g(product_id uuid, price numeric);
  insert into public.service_market_prices as m (tenant_id, product_id, source, place, price, url, read_on, actor)
  select distinct on (g.product_id) v_tenant, p.id, btrim(p_source), nullif(btrim(p_place), ''), g.price, nullif(btrim(p_url), ''),
         (clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant))::date, auth.uid()
    from jsonb_to_recordset(p_prices) g(product_id uuid, price numeric)
    join public.products p on p.tenant_id = v_tenant and p.id = g.product_id and p.is_service
   order by g.product_id
  on conflict (tenant_id, product_id, lower(source), lower(coalesce(place, ''))) do update
     set price = excluded.price, url = coalesce(excluded.url, m.url), read_on = excluded.read_on, actor = excluded.actor;
  get diagnostics v_saved = row_count;
  if v_saved <> v_given then
    raise exception 'service_prices_unknown' using errcode = '22023';
  end if;
  return v_saved;
end;
$function$;

create or replace function public.service_market_price_remove_v1(p_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  delete from public.service_market_prices m where m.tenant_id = v_tenant and m.id = p_id;
end;
$function$;

-- ---------------------------------------------------------------------------
-- «Hoy»
-- ---------------------------------------------------------------------------

-- Una fila para quien decide los precios. Su llave es de la tanda: si llega un
-- precio nuevo, vuelve aunque se haya dicho «No corresponde».
create or replace function public.agent_today_prices_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz,
  fresh_at timestamptz, data jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with open as (
    select count(*)::integer as many, sum(s.gain) as gain, max((s.proposal->>'created_at')::timestamptz) as newest
      from public.service_prices_now_internal(p_tenant_id) s where s.proposal is not null
  )
  select 'prices:' || to_char(open.newest at time zone 'UTC', 'YYYYMMDDHH24MISS'), 'price_review', 'calm', 'owner', 6::numeric,
         null::timestamptz, null::timestamptz, jsonb_build_object('count', open.many, 'gain', open.gain)
    from open where open.many > 0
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
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices'] loop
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
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end), 480)
    from f
$function$;

revoke all on function private.product_price_change_note() from public, anon, authenticated, service_role;
revoke all on function public.service_prices_now_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_prices_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.service_prices_v1() from public, anon, authenticated, service_role;
revoke all on function public.service_prices_apply_v1(jsonb, boolean) from public, anon, authenticated, service_role;
revoke all on function public.service_price_keep_v1(uuid, boolean) from public, anon, authenticated, service_role;
revoke all on function public.service_market_prices_add_v1(text, jsonb, text, text) from public, anon, authenticated, service_role;
revoke all on function public.service_market_price_remove_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.service_prices_v1() to authenticated;
grant execute on function public.service_prices_apply_v1(jsonb, boolean) to authenticated;
grant execute on function public.service_price_keep_v1(uuid, boolean) to authenticated;
grant execute on function public.service_market_prices_add_v1(text, jsonb, text, text) to authenticated;
grant execute on function public.service_market_price_remove_v1(uuid) to authenticated;

commit;
