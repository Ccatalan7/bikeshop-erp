-- 20261218090000: el tramo que cada persona marca con la estrella en el Inicio, y las
-- entregas del taller día por día.
--
-- El gráfico de ventas y gastos del Inicio tiene tramos (hoy, ayer, siete días, este mes,
-- el pasado, seis o doce meses y uno a elección). Cada persona marca el suyo con una
-- estrella y lo sigue en el Mac y en el teléfono (dueño, 2026-12-18): va en la base, por
-- taller y persona, como el modelo del asistente (20261205050000), y no en los metadatos
-- de la cuenta, que la app trata como un cambio de sesión.
--
-- «Entregas» de la pestaña Taller muestra los últimos 31 días en trozos de semana y las
-- últimas ocho semanas. `get_strategic_dashboard_metrics` sólo trae semanas enteras: el
-- primer trozo de los 31 días (del día 31 al domingo siguiente) no se podía separar. Las
-- entregas por día salen de los mismos hitos que esa semana
-- (`mechanic_job_milestones_internal_v1`, sin trabajos de prueba), así que las dos vistas
-- suman lo mismo.
--
-- Locks: una tabla y cuatro funciones nuevas; nada existente cambia. Recuperación: drop
-- de las funciones y de la tabla.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table if not exists public.home_preferences (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null,
  chart_range text not null default 'six'
    check (chart_range in ('today', 'yesterday', 'week', 'month', 'previous', 'six', 'year', 'custom')),
  custom_from date,
  custom_to date,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, user_id),
  -- Sólo el tramo a elección lleva fechas, y siempre las dos, en orden.
  constraint home_preferences_custom_dates check (
    (chart_range = 'custom') = (custom_from is not null and custom_to is not null)
    and (custom_from is null or custom_from <= custom_to)
  )
);

alter table public.home_preferences enable row level security;
revoke all on public.home_preferences from public, anon, authenticated;
grant all on public.home_preferences to service_role;

comment on table public.home_preferences is
  'Lo que cada persona deja por defecto en su Inicio, por taller (hoy, el tramo del gráfico de ventas y gastos). Se lee y se guarda sólo con home_preferences_v1 y home_chart_range_set_v1.';

create or replace function public.home_preferences_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant_id is null or not public.is_active_tenant_member(v_tenant_id) then
    raise exception 'home_preferences_forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_strip_nulls(jsonb_build_object(
             'chartRange', preference.chart_range,
             'from', preference.custom_from,
             'to', preference.custom_to))
      from public.home_preferences preference
     where preference.tenant_id = v_tenant_id
       and preference.user_id = auth.uid()
  ), '{}'::jsonb);
end;
$$;

revoke all on function public.home_preferences_v1() from public, anon, authenticated, service_role;
grant execute on function public.home_preferences_v1() to authenticated;

create or replace function public.home_chart_range_set_v1(
  p_range text,
  p_from date default null,
  p_to date default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant_id is null or not public.is_active_tenant_member(v_tenant_id) then
    raise exception 'home_preferences_forbidden' using errcode = '42501';
  end if;
  if p_range is null
     or p_range not in ('today', 'yesterday', 'week', 'month', 'previous', 'six', 'year', 'custom') then
    raise exception 'Invalid home chart range' using errcode = '22023';
  end if;
  if p_range = 'custom' and (p_from is null or p_to is null or p_from > p_to) then
    raise exception 'Invalid home chart dates' using errcode = '22023';
  end if;

  insert into public.home_preferences (tenant_id, user_id, chart_range, custom_from, custom_to)
  values (v_tenant_id, auth.uid(), p_range,
          case when p_range = 'custom' then p_from end,
          case when p_range = 'custom' then p_to end)
  on conflict (tenant_id, user_id) do update set
    chart_range = excluded.chart_range,
    custom_from = excluded.custom_from,
    custom_to = excluded.custom_to,
    updated_at = clock_timestamp();

  return jsonb_strip_nulls(jsonb_build_object(
    'chartRange', p_range,
    'from', case when p_range = 'custom' then p_from end,
    'to', case when p_range = 'custom' then p_to end));
end;
$$;

revoke all on function public.home_chart_range_set_v1(text, date, date) from public, anon, authenticated, service_role;
grant execute on function public.home_chart_range_set_v1(text, date, date) to authenticated;

-- Las entregas de cada día del taller entre dos fechas (las dos incluidas).
create or replace function public.home_deliveries_internal(p_tenant_id uuid, p_from date, p_to date)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  ), delivered as (
    -- Cuándo se entregó cada trabajo lo dicen los hitos, y nadie más; como en las semanas
    -- de get_strategic_dashboard_metrics.
    select (milestone.delivered_at at time zone zone.z)::date as day
      from public.mechanic_job_milestones_internal_v1(p_tenant_id) milestone
      join public.mechanic_jobs job on job.id = milestone.job_id and job.tenant_id = p_tenant_id
      cross join zone
     where not milestone.is_test_fixture
       and milestone.delivered_at is not null
       and milestone.delivered_at >= (p_from::timestamp at time zone zone.z)
       and milestone.delivered_at < ((p_to + 1)::timestamp at time zone zone.z)
  ), counted as (
    select day, count(*)::integer as n from delivered group by day
  )
  select coalesce(jsonb_agg(jsonb_build_object('day', calendar.day::date, 'count', coalesce(counted.n, 0))
                            order by calendar.day), '[]'::jsonb)
    from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') calendar(day)
    left join counted on counted.day = calendar.day::date;
$$;

revoke all on function public.home_deliveries_internal(uuid, date, date) from public, anon, authenticated, service_role;

create or replace function public.home_deliveries_v1(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant_id is null or not public.is_active_tenant_member(v_tenant_id) then
    raise exception 'home_deliveries_forbidden' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 92 then
    raise exception 'Invalid home deliveries range' using errcode = '22023';
  end if;
  return public.home_deliveries_internal(v_tenant_id, p_from, p_to);
end;
$$;

revoke all on function public.home_deliveries_v1(date, date) from public, anon, authenticated, service_role;
grant execute on function public.home_deliveries_v1(date, date) to authenticated;

comment on function public.home_deliveries_v1(date, date) is
  'Inicio, pestaña Taller: entregas por día del taller entre dos fechas, de los mismos hitos que las semanas de get_strategic_dashboard_metrics.';

commit;
