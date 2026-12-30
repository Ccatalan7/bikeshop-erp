-- Cuántas bicis alcanzan a quedar listas en lo que queda del día.
--
-- Se pidió «el día por hora». Al medirlo con los trabajos del taller, una hora no se puede decir: aun sabiendo cuándo parte un
-- trabajo, el cálculo se equivoca en casi tres horas, y ni la mano de obra ni las horas de la gente lo explican. Lo que sí se
-- repite es cuántas quedan listas desde esa hora hasta cerrar, con cuánta gente hay. Aprendido con 50 días y probado en otros
-- 24, «cabe» acertó 83 de cada 100 y «no cabe», 90.
--
-- `workshop_day_fit_internal` mira los días abiertos de los últimos tres meses en el momento en que les quedaba lo mismo que a
-- hoy. Se calcula al leerlo: aprende solo. Y un trabajo grande con menos de cinco horas por delante casi nunca sale ese día.
--
-- Apagado: `company_settings.today_day_fit_mode` = `on` lo prende. La app de prueba lo ve igual.
-- Contrato: docs/architecture/metricas-de-operacion-del-taller.md «Qué cabe hoy». Prueba: supabase/tests/how_many_bikes_fit_today.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231222000_how_many_bikes_fit_today.sql

begin;

set local lock_timeout = '3s';

create function public.workshop_day_fit_internal(p_tenant_id uuid, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with today as materialized (
    select period.open_day, period.closes_at, period.closes_at - greatest(p_now, period.opens_at) as remains
      from (select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day) zone
     cross join lateral public.workshop_open_periods_internal(p_tenant_id, zone.day, zone.day) period
     where period.closes_at > p_now
     order by period.closes_at desc limit 1
  ), next_open as (
    select min(period.open_day) as day from today
     cross join lateral public.workshop_open_periods_internal(p_tenant_id, today.open_day + 1, today.open_day + 21) period
  ), clocks as materialized (
    select clock.employee_id, clock.check_in, clock.check_out from public.attendances clock
     where clock.tenant_id = p_tenant_id and clock.check_in > p_now - interval '95 days' and clock.check_in <= p_now
  ), here as (
    select count(distinct clocks.employee_id) as people from clocks
     where (clocks.check_out is null or clocks.check_out > p_now) and clocks.check_in > p_now - interval '16 hours'
  ), ready as materialized (
    -- La primera vez que cada trabajo quedó listo. Lo que se entregó sin marcarlo no dice a qué hora.
    select milestone.ready_at as at from public.mechanic_job_milestones_internal_v1(p_tenant_id, null) milestone
     where not milestone.is_test_fixture and milestone.has_moves and milestone.ready_at > p_now - interval '95 days'
  ), days as materialized (
    select period.closes_at, period.closes_at - today.remains as at
      from today
     cross join lateral public.workshop_open_periods_internal(p_tenant_id, today.open_day - 90, today.open_day - 1) period
     where period.closes_at - period.opens_at >= today.remains - interval '30 minutes'
  ), past as materialized (
    select (select count(*) from ready where ready.at > days.at and ready.at <= days.closes_at + interval '3 hours') as done,
           (select count(distinct clocks.employee_id) from clocks
             where clocks.check_in between days.at - interval '16 hours' and days.at + interval '30 minutes'
               and coalesce(clocks.check_out, days.closes_at) > least(days.at + interval '1 hour', days.closes_at - interval '15 minutes')) as people
      from days
     -- Un día en que nadie marcó no es un día de trabajo.
     where exists (select from clocks where clocks.check_in between days.closes_at - interval '16 hours' and days.closes_at)
  ), alike as materialized (
    -- Con una persona o con más: si hay pocos días así, o todavía no llega nadie, todos.
    select past.done from past cross join here
     where here.people = 0
        or (past.people >= 2) = (here.people >= 2)
        or (select count(*) from past other where (other.people >= 2) = (here.people >= 2)) < 15
  ), heavy as (
    -- Con menos de cinco horas, el quinto de los trabajos con más mano de obra, o de ocho líneas o más, casi nunca sale hoy.
    select jsonb_agg(job.id order by job.id) as ids
      from today
     cross join lateral (
       select percentile_cont(0.8) within group (order by work.labor) as labor
         from (select coalesce(sum(item.total_price) filter (where item.item_type = 'service'), 0) as labor
                 from public.mechanic_jobs done
                 left join public.mechanic_job_items item on item.job_id = done.id and item.tenant_id = done.tenant_id
                where done.tenant_id = p_tenant_id and done.deleted_at is null and done.completed_at > p_now - interval '90 days'
                group by done.id) work) usual
      join public.mechanic_jobs job on job.tenant_id = p_tenant_id and job.deleted_at is null
      join public.job_statuses status on status.id = job.status_id and status.tenant_id = p_tenant_id and status.code in ('COMENZAR', 'EN_CURSO')
     cross join lateral (
       select coalesce(sum(item.total_price) filter (where item.item_type = 'service'), 0) as labor, count(*) as lines
         from public.mechanic_job_items item where item.job_id = job.id and item.tenant_id = p_tenant_id) this
     where today.remains < interval '5 hours' and (this.labor > usual.labor or this.lines >= 8)
  )
  select jsonb_strip_nulls(jsonb_build_object(
           'closes_at', today.closes_at,
           'minutes', floor(extract(epoch from today.remains) / 60),
           'people', here.people,
           'days', (select count(*) from alike),
           -- De cada cien días así, en cuántos quedó lista al menos una, al menos dos…
           'chances', (select jsonb_agg((select round(100.0 * count(*) filter (where alike.done >= step.n) / nullif(count(*), 0)) from alike) order by step.n)
                         from generate_series(1, 6) step(n)),
           'heavy', heavy.ids,
           'next_day', next_open.day))
    from today cross join here cross join heavy cross join next_open
$$;
comment on function public.workshop_day_fit_internal(uuid, timestamptz) is
  'Cuántas bicis suelen quedar listas en lo que queda del día, según los días abiertos de los últimos tres meses a los que les quedaba lo mismo y con la misma gente. Nada si el taller ya cerró.';

create function public.workshop_day_fit_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'workshop_day_fit_forbidden' using errcode = '42501';
  end if;
  if not exists (select from public.company_settings setting
                  where setting.tenant_id = v_tenant and setting.key = 'today_day_fit_mode' and lower(btrim(setting.value)) = 'on')
     and not public.trying_new_things_internal(v_tenant) then
    return null;
  end if;
  return public.workshop_day_fit_internal(v_tenant, clock_timestamp());
end;
$$;
comment on function public.workshop_day_fit_v1() is
  'Qué cabe hoy en el taller, para el equipo. Nada si está apagado (company_settings.today_day_fit_mode).';

revoke all on function public.workshop_day_fit_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.workshop_day_fit_v1() from public, anon, authenticated, service_role;
grant execute on function public.workshop_day_fit_v1() to authenticated;

commit;
