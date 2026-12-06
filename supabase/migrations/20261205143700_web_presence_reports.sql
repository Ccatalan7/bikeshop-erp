-- Reportes del sitio (2026-12-05). El dueño: «Podemos crear un nuevo
-- submódulo ahí en el módulo de sitio web, que sea de reportes? Y que esté
-- toda la estadística de analytics, console y merchant? Así no tengo que
-- estar pidiéndotela a cada rato».
--
-- La página Sitio Web › Reportes (antes «Presencia en internet») lee las
-- tablas de 20261014150000 y estas tres:
--   web_presence_funnel        personas distintas en cada paso de la compra,
--                              por período fijo: Analytics no suma personas
--                              de un día con las del siguiente, así que el
--                              período se le pide entero (web-presence-collect).
--   web_presence_landing_daily visitas por día, canal y página de entrada: a
--                              qué páginas llega quien viene de ChatGPT, de
--                              Instagram o de Google.
--   web_presence_readings      lo que sólo se lee en las consolas (Search
--                              Console y Merchant Center no lo dan por API),
--                              con el día en que se leyó. Lo escribe la
--                              revisión de cada dos días por
--                              web_presence_record_readings_v1.

create table if not exists public.web_presence_funnel (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  scope text not null check (scope in ('sitio', 'chile')),
  period_days integer not null check (period_days in (7, 28, 91, 182, 365)),
  window_kind text not null check (window_kind in ('actual', 'anterior')),
  event_name text not null check (length(event_name) between 1 and 60),
  from_day date not null,
  to_day date not null,
  users integer not null default 0 check (users >= 0),
  events integer not null default 0 check (events >= 0),
  collected_at timestamptz not null default now(),
  primary key (tenant_id, scope, period_days, window_kind, event_name),
  check (to_day >= from_day)
);

create table if not exists public.web_presence_landing_daily (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  scope text not null check (scope in ('sitio', 'chile')),
  channel text not null,
  landing_page text not null check (length(landing_page) between 1 and 500),
  sessions integer not null default 0,
  engaged_sessions integer not null default 0,
  key_events numeric not null default 0,
  primary key (tenant_id, scope, day, channel, landing_page)
);

create table if not exists public.web_presence_readings (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  source text not null check (source in ('search_console', 'analytics', 'merchant')),
  key text not null check (key ~ '^[a-z0-9_]{1,40}$'),
  label text not null check (length(label) between 1 and 120),
  figure text check (figure is null or length(figure) between 1 and 24),
  detail text check (detail is null or length(detail) between 1 and 240),
  change_pct numeric,
  tone text not null default 'neutral' check (tone in ('ok', 'warning', 'danger', 'neutral')),
  sort integer not null default 0,
  created_at timestamptz not null default now(),
  primary key (tenant_id, day, source, key)
);
create index if not exists web_presence_readings_recent_idx
  on public.web_presence_readings (tenant_id, source, day desc);

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'web_presence_funnel', 'web_presence_landing_daily', 'web_presence_readings'
  ] loop
    execute format('alter table public.%I enable row level security', v_table);
    execute format('revoke all on public.%I from public, anon, authenticated', v_table);
    execute format('grant select on public.%I to authenticated', v_table);
    execute format('drop policy if exists %I on public.%I', v_table || '_tenant_read', v_table);
    execute format(
      'create policy %I on public.%I for select to authenticated using (tenant_id = (select public.user_tenant_id()))',
      v_table || '_tenant_read', v_table);
  end loop;
end;
$$;

-- La revisión de cada dos días guarda lo que leyó en las consolas. Reemplaza
-- las lecturas del mismo día y de las mismas fuentes, para que una lectura
-- repetida no deje filas que ya no dijo. Sólo la llama la base (la tarea
-- programada por scripts/db/query.sh --write): ni la app ni la función.
create or replace function public.web_presence_record_readings_v1(
  p_subdomain text,
  p_day date,
  p_readings jsonb
)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid;
  v_sources text[];
  v_count integer;
begin
  select t.id into v_tenant from public.tenants t where t.subdomain = p_subdomain;
  if v_tenant is null then
    raise exception 'web_presence_readings_unknown_tenant' using errcode = 'P0002';
  end if;
  if p_day is null or p_day > current_date + 1
     or p_readings is null or jsonb_typeof(p_readings) <> 'array'
     or jsonb_array_length(p_readings) = 0 then
    raise exception 'web_presence_readings_invalid' using errcode = '22023';
  end if;

  select array_agg(distinct r.value ->> 'source')
    into v_sources
    from jsonb_array_elements(p_readings) as r(value);

  delete from public.web_presence_readings w
   where w.tenant_id = v_tenant
     and w.day = p_day
     and w.source = any (v_sources);

  insert into public.web_presence_readings (
    tenant_id, day, source, key, label, figure, detail, change_pct, tone, sort
  )
  select v_tenant,
         p_day,
         e.value ->> 'source',
         e.value ->> 'key',
         e.value ->> 'label',
         nullif(btrim(e.value ->> 'figure'), ''),
         nullif(btrim(e.value ->> 'detail'), ''),
         (e.value ->> 'change_pct')::numeric,
         coalesce(nullif(e.value ->> 'tone', ''), 'neutral'),
         coalesce((e.value ->> 'sort')::integer, e.ordinality::integer)
    from jsonb_array_elements(p_readings) with ordinality as e(value, ordinality);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.web_presence_record_readings_v1(text, date, jsonb)
  from public, anon, authenticated, service_role;
