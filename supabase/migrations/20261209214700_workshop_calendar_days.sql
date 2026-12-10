-- R-48 de docs/development/AGENT_ROOT_FIX_PLAN.md: el calendario del taller.
--
-- Hasta hoy, saber si el taller abre un día tenía dos dueños: la semana tipo
-- (`website_settings.business_hours_json`, que trae Google) y la tabla
-- nacional de feriados (`chile_public_holidays`, la del pedido a proveedor).
-- La pasada de los recordatorios saltaba todos los feriados nacionales,
-- también los sábados que el taller trabaja; no había dónde anotar un cierre
-- propio del taller, y las métricas no tenían calendario.
--
-- Medido el 2026-12-09 con los cambios de estado, los trabajos, las ventas y
-- los pagos de Viñabike desde noviembre de 2025: cerró los doce feriados que
-- cayeron de lunes a viernes (8 y 25-dic-2025; 1-ene, 3-abr, 1-may, 21-may,
-- 29-jun, 16-jul, 18-sep, 12-oct y 8-dic-2026; el 16-jul sólo se anotaron
-- trabajos de noche y ningún pago) y el sábado 19-sep, irrenunciable; trabajó
-- los sábados 4-abr, 15-ago y 31-oct.
--
-- Desde aquí:
-- - `workshop_calendar_days` es el calendario de cada taller: sus días
--   cerrados y los feriados que trabaja (`closed = false`).
-- - Cada feriado nacional entra solo al calendario de cada taller, con la
--   regla medida: cerrado, salvo un sábado que no es irrenunciable. Entran
--   los que ya están (2026 y 2027), los que traiga la pasada de cada hora
--   (`chile_public_holidays_refresh_internal`) y, en un taller nuevo, todos.
--   Lo que el taller ya decidió para ese día no se pisa.
-- - Los irrenunciables del comercio (1-ene, 1-may, 18 y 19-sep, 25-dic) no
--   se pueden abrir.
-- - `workshop_open_periods_internal` da los turnos abiertos día por día y
--   `workshop_open_hours_internal`, las horas abiertas entre dos momentos,
--   para las métricas.
-- - La pasada de los recordatorios los anota en el turno abierto siguiente
--   según el calendario. Si un día pasa a cerrado, lo que iba a salir ese día
--   se corre al turno abierto siguiente, con la misma vida: nunca se pierde ni
--   se frena. La sombra anota igual.
-- - Se lee con `workshop_calendar_v1` y se corrige con
--   `set_workshop_calendar_day_v1` (quien edita los ajustes del taller).

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-09.
do $guard$
declare
  v_src text;
begin
  select p.prosrc into v_src
    from pg_catalog.pg_proc p
   where p.oid = 'public.workshop_notice_open_slot_internal(uuid,timestamp with time zone)'::regprocedure;
  if md5(v_src) is distinct from 'e0a8e35d4f674aded46118cd523c2f6d'
     and position('workshop_open_periods_internal' in coalesce(v_src, '')) = 0 then
    raise exception 'R-48: workshop_notice_open_slot_internal cambió desde que se leyó (md5 %)', md5(v_src);
  end if;
end
$guard$;

-- ---------------------------------------------------------------------------
-- 1. El calendario
-- ---------------------------------------------------------------------------

create table if not exists public.workshop_calendar_days (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  closed boolean not null,
  name text not null,
  origin text not null,
  updated_at timestamptz not null default clock_timestamp(),
  updated_by uuid,
  constraint workshop_calendar_days_pkey primary key (tenant_id, day),
  constraint workshop_calendar_days_name check (char_length(btrim(name)) between 1 and 120),
  constraint workshop_calendar_days_origin check (origin in ('holiday', 'workshop')),
  -- Un día propio del taller es un cierre; abrir un día normal es de la semana.
  constraint workshop_calendar_days_workshop_closes check (origin = 'holiday' or closed)
);

comment on table public.workshop_calendar_days is
  'R-48: el calendario de cada taller. Un feriado nacional (origin holiday) entra solo, cerrado salvo un sábado que no es irrenunciable, y el taller lo puede abrir; un cierre propio (origin workshop) lo anota el taller. Lo leen la pasada de los recordatorios y las horas abiertas de las métricas.';
comment on column public.workshop_calendar_days.closed is
  'true: el taller no abre ese día. false: un feriado que el taller trabaja con el horario de su semana.';
comment on column public.workshop_calendar_days.origin is
  'holiday: un feriado nacional de chile_public_holidays. workshop: un cierre que anotó el taller.';
comment on column public.workshop_calendar_days.updated_by is
  'Quién lo cambió por última vez (auth.uid()); null si lo sembró la base.';

alter table public.workshop_calendar_days enable row level security;
drop policy if exists workshop_calendar_days_read on public.workshop_calendar_days;
create policy workshop_calendar_days_read
  on public.workshop_calendar_days
  for select
  to authenticated
  using (tenant_id = (select public.user_tenant_id()));
revoke all on public.workshop_calendar_days from public, anon, authenticated;
grant select on public.workshop_calendar_days to authenticated;
grant all on public.workshop_calendar_days to service_role;

-- ---------------------------------------------------------------------------
-- 2. La regla con que entra un feriado
-- ---------------------------------------------------------------------------

create or replace function public.chile_holiday_irrenunciable_internal(p_day date)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Los cinco irrenunciables del comercio. Los días de elecciones también lo
  -- son hoy, pero caen en domingo y no hay ninguno hasta 2028.
  select p_day is not null
     and (extract(month from p_day)::integer, extract(day from p_day)::integer)
         in ((1, 1), (5, 1), (9, 18), (9, 19), (12, 25));
$$;

create or replace function public.workshop_calendar_holiday_closed_internal(p_day date)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Cómo entra un feriado nacional al calendario de un taller, medido con
  -- Viñabike (R-48): cerrado, salvo un sábado que no es irrenunciable.
  select not (extract(isodow from p_day) = 6
              and not public.chile_holiday_irrenunciable_internal(p_day));
$$;

create or replace function public.workshop_calendar_seed_internal(
  p_tenant_id uuid default null,
  p_day date default null
)
returns integer
language sql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Los feriados nacionales (todos, o sólo [p_day]) entran al calendario de
  -- cada taller (todos, o sólo [p_tenant_id]). Lo que el taller ya tiene para
  -- ese día se queda.
  with seeded as (
    insert into public.workshop_calendar_days (tenant_id, day, closed, name, origin)
    select tenant.id, holiday.holiday_date,
           public.workshop_calendar_holiday_closed_internal(holiday.holiday_date),
           holiday.name, 'holiday'
      from public.tenants tenant
      join public.chile_public_holidays holiday
        on p_day is null or holiday.holiday_date = p_day
     where p_tenant_id is null or tenant.id = p_tenant_id
    on conflict (tenant_id, day) do nothing
    returning 1
  )
  select count(*)::integer from seeded;
$$;

create or replace function public.workshop_calendar_seed_on_tenant_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.workshop_calendar_seed_internal(new.id, null);
  return null;
end;
$$;

create or replace function public.workshop_calendar_seed_on_holiday_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.workshop_calendar_seed_internal(null, new.holiday_date);
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Los turnos y las horas abiertas
-- ---------------------------------------------------------------------------

create or replace function public.workshop_time_zone_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce(
    (select nullif(btrim(tenant.timezone), '') from public.tenants tenant where tenant.id = p_tenant_id),
    'America/Santiago');
$$;

create or replace function public.workshop_week_hours_internal(p_tenant_id uuid)
returns table (dow integer, opens time, closes time)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_raw text;
  v_periods jsonb;
  v_period jsonb;
  v_open_day integer;
  v_close_day integer;
  v_opens time;
  v_closes time;
begin
  -- La semana tipo del taller, de `business_hours_json` (días de Google: 0 es
  -- domingo). Un turno que pasa la medianoche se parte en sus dos días; uno
  -- mal formado no cuenta. Sin horario, ninguno.
  select setting.value into v_raw
    from public.website_settings setting
   where setting.tenant_id = p_tenant_id
     and setting.key = 'business_hours_json';
  if v_raw is null or not pg_input_is_valid(v_raw, 'jsonb') then
    return;
  end if;
  v_periods := v_raw::jsonb -> 'periods';
  if jsonb_typeof(v_periods) is distinct from 'array' then
    return;
  end if;

  for v_period in select value from jsonb_array_elements(v_periods)
  loop
    continue when coalesce(v_period #>> '{open,day}', '') !~ '^[0-6]$'
      or coalesce(v_period #>> '{close,day}', '') !~ '^[0-6]$'
      or coalesce(v_period #>> '{open,time}', '') !~ '^([01][0-9]|2[0-3])[0-5][0-9]$'
      or coalesce(v_period #>> '{close,time}', '') !~ '^([01][0-9]|2[0-3])[0-5][0-9]$';
    v_open_day := (v_period #>> '{open,day}')::integer;
    v_close_day := (v_period #>> '{close,day}')::integer;
    v_opens := (substr(v_period #>> '{open,time}', 1, 2) || ':' || substr(v_period #>> '{open,time}', 3, 2))::time;
    v_closes := (substr(v_period #>> '{close,time}', 1, 2) || ':' || substr(v_period #>> '{close,time}', 3, 2))::time;
    if v_close_day = v_open_day and v_closes > v_opens then
      dow := v_open_day; opens := v_opens; closes := v_closes;
      return next;
    elsif v_close_day = (v_open_day + 1) % 7 then
      dow := v_open_day; opens := v_opens; closes := time '24:00';
      return next;
      if v_closes > time '00:00' then
        dow := v_close_day; opens := time '00:00'; closes := v_closes;
        return next;
      end if;
    end if;
  end loop;
end;
$$;

create or replace function public.workshop_open_periods_internal(
  p_tenant_id uuid,
  p_from date,
  p_to date
)
returns table (open_day date, opens_at timestamptz, closes_at timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Los turnos abiertos del taller, día por día de [p_from] a [p_to] (fechas
  -- del taller): los de su semana, menos sus días cerrados. Un feriado que el
  -- taller trabaja tiene el horario de su semana.
  with tz as (
    select public.workshop_time_zone_internal(p_tenant_id) as zone_name
  ), days as (
    select p_from + step as open_day
      from generate_series(0, greatest(p_to - p_from, -1)) as step
  )
  select days.open_day,
         (days.open_day + shift.opens) at time zone tz.zone_name,
         (days.open_day + shift.closes) at time zone tz.zone_name
    from days
    cross join tz
    join public.workshop_week_hours_internal(p_tenant_id) shift
      on shift.dow = extract(dow from days.open_day)::integer
   where not exists (
     select 1 from public.workshop_calendar_days calendar
      where calendar.tenant_id = p_tenant_id
        and calendar.day = days.open_day
        and calendar.closed)
   order by 2;
$$;

create or replace function public.workshop_open_hours_internal(
  p_tenant_id uuid,
  p_from timestamptz,
  p_to timestamptz
)
returns numeric
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Las horas con el taller abierto entre dos momentos, para las métricas:
  -- el cruce del tramo con cada turno abierto. Un tramo nulo o al revés da 0.
  select coalesce(round(sum(extract(epoch from
           least(period.closes_at, p_to) - greatest(period.opens_at, p_from))) / 3600.0, 4), 0)
    from public.workshop_open_periods_internal(
           p_tenant_id,
           (p_from at time zone 'UTC')::date - 1,
           (p_to at time zone 'UTC')::date + 1) period
   where p_from < p_to
     and period.closes_at > p_from
     and period.opens_at < p_to;
$$;

-- ---------------------------------------------------------------------------
-- 4. La pasada de los recordatorios lee el calendario
-- ---------------------------------------------------------------------------

create or replace function public.workshop_notice_open_slot_internal(p_tenant_id uuid, p_at timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- El primer momento abierto del taller desde [p_at], con su semana y su
  -- calendario (R-48): un día cerrado pasa el recordatorio al turno abierto
  -- siguiente. Nunca lo pierde ni lo frena: sin horario, o si en dos meses el
  -- taller no abre, [p_at] tal cual (el despacho igual espera las 9).
  select coalesce(
    (select greatest(period.opens_at, p_at)
       from public.workshop_open_periods_internal(
              p_tenant_id,
              (p_at at time zone 'UTC')::date - 1,
              (p_at at time zone 'UTC')::date + 62) period
      where period.closes_at > p_at
      order by period.opens_at
      limit 1),
    p_at);
$$;

create or replace function public.workshop_calendar_moves_reminders_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_zone text;
begin
  -- Un día que pasa a cerrado corre al turno abierto siguiente los
  -- recordatorios que iban a salir ese día (y los de la sombra), con la
  -- misma vida. Nunca los borra ni los calla.
  if tg_op = 'UPDATE' and old.closed then
    return null;
  end if;
  v_zone := public.workshop_time_zone_internal(new.tenant_id);
  update public.workshop_customer_notices notice
     set available_at = moved.slot,
         expires_at = notice.expires_at + (moved.slot - notice.available_at)
    from public.workshop_customer_notices current_notice
    cross join lateral (
      select public.workshop_notice_open_slot_internal(current_notice.tenant_id, current_notice.available_at) as slot
    ) moved
   where notice.id = current_notice.id
     and current_notice.tenant_id = new.tenant_id
     and current_notice.kind in ('quote_reminder', 'pickup_reminder')
     and current_notice.sent_at is null
     and (current_notice.state = 'pending'
          or (current_notice.state = 'skipped' and current_notice.reason = 'shadow'))
     and current_notice.available_at >= (new.day::timestamp at time zone v_zone)
     and current_notice.available_at < ((new.day + 1)::timestamp at time zone v_zone)
     and moved.slot > current_notice.available_at;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Leer y corregir el calendario
-- ---------------------------------------------------------------------------

create or replace function public.workshop_calendar_v1(p_from date default null, p_to date default null)
returns table (
  day date,
  closed boolean,
  name text,
  origin text,
  irrenunciable boolean,
  week_hours numeric,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- El calendario del taller de quien pregunta, de [p_from] (hoy, en la hora
  -- del taller) a [p_to] (un año después), con las horas que su semana abre
  -- ese día de la semana (`week_hours`): lo que un cierre le quita.
  with scope as (
    select public.user_tenant_id() as tenant_id
  ), bounds as (
    select scope.tenant_id,
           coalesce(p_from, (clock_timestamp() at time zone public.workshop_time_zone_internal(scope.tenant_id))::date) as first_day
      from scope
     where scope.tenant_id is not null
  )
  select calendar.day, calendar.closed, calendar.name, calendar.origin,
         calendar.origin = 'holiday' and public.chile_holiday_irrenunciable_internal(calendar.day),
         coalesce((select round(sum(extract(epoch from shift.closes - shift.opens)) / 3600.0, 2)
                     from public.workshop_week_hours_internal(bounds.tenant_id) shift
                    where shift.dow = extract(dow from calendar.day)::integer), 0),
         calendar.updated_at
    from bounds
    join public.workshop_calendar_days calendar
      on calendar.tenant_id = bounds.tenant_id
     and calendar.day between bounds.first_day and coalesce(p_to, bounds.first_day + 366)
   order by calendar.day;
$$;

create or replace function public.set_workshop_calendar_day_v1(
  p_day date,
  p_closed boolean,
  p_name text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_row public.workshop_calendar_days%rowtype;
  v_name text := nullif(btrim(coalesce(p_name, '')), '');
begin
  -- Abre o cierra un día del calendario del taller. Un feriado nacional se
  -- abre o se cierra y conserva su nombre; un cierre propio se anota con su
  -- nombre y, al abrirlo, se borra (el día vuelve a su semana). Los
  -- irrenunciables no se abren.
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'workshop_calendar_not_allowed' using errcode = '42501';
  end if;
  if p_day is null or p_closed is null then
    raise exception 'workshop_calendar_invalid_day' using errcode = '22023';
  end if;
  if v_name is not null and char_length(v_name) > 120 then
    raise exception 'workshop_calendar_invalid_name' using errcode = '22023';
  end if;

  select * into v_row
    from public.workshop_calendar_days calendar
   where calendar.tenant_id = v_tenant_id
     and calendar.day = p_day
   for update;

  if v_row.tenant_id is not null and v_row.origin = 'holiday' then
    if not p_closed and public.chile_holiday_irrenunciable_internal(p_day) then
      raise exception 'workshop_calendar_irrenunciable' using errcode = '22023';
    end if;
    update public.workshop_calendar_days calendar
       set closed = p_closed,
           updated_at = clock_timestamp(),
           updated_by = auth.uid()
     where calendar.tenant_id = v_tenant_id
       and calendar.day = p_day
       and calendar.closed is distinct from p_closed;
  elsif p_closed then
    insert into public.workshop_calendar_days as calendar (tenant_id, day, closed, name, origin, updated_by)
    values (v_tenant_id, p_day, true, coalesce(v_name, 'Cerrado'), 'workshop', auth.uid())
    on conflict (tenant_id, day) do update
       set name = coalesce(v_name, calendar.name),
           updated_at = clock_timestamp(),
           updated_by = auth.uid();
  elsif v_row.tenant_id is not null then
    delete from public.workshop_calendar_days calendar
     where calendar.tenant_id = v_tenant_id
       and calendar.day = p_day
       and calendar.origin = 'workshop';
  end if;

  return coalesce(
    (select jsonb_build_object(
              'day', calendar.day,
              'closed', calendar.closed,
              'name', calendar.name,
              'origin', calendar.origin,
              'irrenunciable', calendar.origin = 'holiday'
                and public.chile_holiday_irrenunciable_internal(calendar.day))
       from public.workshop_calendar_days calendar
      where calendar.tenant_id = v_tenant_id
        and calendar.day = p_day),
    jsonb_build_object('day', p_day, 'closed', false, 'name', null, 'origin', null,
                       'irrenunciable', false));
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Disparadores, siembra y permisos
-- ---------------------------------------------------------------------------

-- `create or replace trigger` pide el mismo candado que leer no estorba;
-- `drop trigger if exists` pide la tabla entera aunque el disparador no
-- exista, y `tenants` se lee en cada pedido (el ensayo del 2026-12-09 se
-- quedó esperándola).
create or replace trigger trg_seed_workshop_calendar_on_tenant
  after insert on public.tenants
  for each row execute function public.workshop_calendar_seed_on_tenant_trigger();

create or replace trigger trg_seed_workshop_calendar_on_holiday
  after insert on public.chile_public_holidays
  for each row execute function public.workshop_calendar_seed_on_holiday_trigger();

create or replace trigger trg_workshop_calendar_moves_reminders
  after insert or update of closed on public.workshop_calendar_days
  for each row when (new.closed)
  execute function public.workshop_calendar_moves_reminders_trigger();

select public.workshop_calendar_seed_internal(null, null);

revoke all on function public.chile_holiday_irrenunciable_internal(date) from public, anon, authenticated;
revoke all on function public.workshop_calendar_holiday_closed_internal(date) from public, anon, authenticated;
revoke all on function public.workshop_calendar_seed_internal(uuid, date) from public, anon, authenticated;
revoke all on function public.workshop_calendar_seed_on_tenant_trigger() from public, anon, authenticated;
revoke all on function public.workshop_calendar_seed_on_holiday_trigger() from public, anon, authenticated;
revoke all on function public.workshop_time_zone_internal(uuid) from public, anon, authenticated;
revoke all on function public.workshop_week_hours_internal(uuid) from public, anon, authenticated;
revoke all on function public.workshop_open_periods_internal(uuid, date, date) from public, anon, authenticated;
revoke all on function public.workshop_open_hours_internal(uuid, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public.workshop_notice_open_slot_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.workshop_calendar_moves_reminders_trigger() from public, anon, authenticated;
revoke all on function public.workshop_calendar_v1(date, date) from public, anon;
grant execute on function public.workshop_calendar_v1(date, date) to authenticated;
revoke all on function public.set_workshop_calendar_day_v1(date, boolean, text) from public, anon;
grant execute on function public.set_workshop_calendar_day_v1(date, boolean, text) to authenticated;

commit;
