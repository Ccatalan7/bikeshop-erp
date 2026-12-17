-- Inicio contra los datos (20261217210000), leído como lo lee la app.
select 1 / case when set_config('request.jwt.claims', json_build_object('sub', (
    select profile.user_id from public.user_profiles profile
     where profile.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and profile.is_active
     order by (profile.role = 'admin') desc, profile.created_at limit 1),
    'role', 'authenticated')::text, true) like '%sub%' then 1 else 0 end as signed_in;
-- «Carga actual» es la tabla «Trabajos activos».
select 1 / case when (public.get_strategic_dashboard_metrics(now() - interval '1 day', now()) #>> '{load,activeCount}')::bigint
    = (select count(*) from public.workshop_active_jobs_internal_v1('5443b130-cc28-45af-a420-cd500b288890'))
  then 1 else 0 end as load_is_the_table;
-- Las entregas de un mes terminado son las de Métricas, y las semanas no
-- dependen del período elegido.
select 1 / case when (public.get_strategic_dashboard_metrics('2026-11-01 03:00:00+00', '2026-12-01 03:00:00+00') #>> '{flow,deliveredCount}')::bigint
    = (public.workshop_operation_metrics_internal_v1('5443b130-cc28-45af-a420-cd500b288890', '2026-11-01', '2026-11-30') #>> '{coverage,ready,delivered}')::bigint
  then 1 else 0 end as deliveries_match;
select 1 / case when public.get_strategic_dashboard_metrics('2026-11-01 03:00:00+00', '2026-12-01 03:00:00+00') -> 'weekly'
    = public.get_strategic_dashboard_metrics('2026-11-30 03:00:00+00', '2026-12-01 03:00:00+00') -> 'weekly'
  then 1 else 0 end as weeks_are_whole;
-- Cada barra devengada del último año suma lo mismo que su detalle.
select 1 / case when count(*) = 12 and bool_and(abs(month.income - coalesce((
      select sum(detail.amount) from public.get_income_period_details(
        month.period_start::timestamp at time zone 'America/Santiago',
        (month.period_end + 1)::timestamp at time zone 'America/Santiago', false) detail), 0)) < 1)
  then 1 else 0 end as bar_equals_detail
  from public.get_income_expense_timeseries(12, false) month;
select 1 / case when has_function_privilege('authenticated', 'public.get_income_period_details(timestamptz,timestamptz,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.get_income_period_details(timestamptz,timestamptz,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.get_strategic_dashboard_metrics(timestamptz,timestamptz)', 'execute')
  then 1 else 0 end as same_doors;
