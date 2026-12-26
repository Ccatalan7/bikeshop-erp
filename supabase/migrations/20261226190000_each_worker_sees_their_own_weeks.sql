-- Cada trabajador ve en su Inicio sus horas y lo que espera cobrar (dueño, 2026-12-26: «que pueda ver
-- su data ahí al tiro apenas abra la aplicación, lo que ya ha trabajado y lo que va a ganar»).
--
-- Una sola lectura, sólo de quien pregunta: no recibe de quién, y una cuenta sin ficha de trabajador
-- recibe null. RR.HH. y Nóminas siguen cerradas para quien no tiene el permiso.
--
-- La plata sale de donde la paga Nóminas: una semana guardada vale lo de su nómina; una en borrador o sin
-- guardar, las horas marcadas por el valor de esa semana (`worked_hour_rate_internal`), con un decimal,
-- como se anotan.
--
-- No escribe nada. Prueba: supabase/tests/each_worker_sees_their_own_weeks.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261226190000_each_worker_sees_their_own_weeks.sql

begin;
set local lock_timeout = '5s';

create or replace function public.my_work_weeks_v1(p_weeks integer default 13)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_employee uuid;
  v_zone text;
  v_today date;
  v_monday date;
  v_from date;
  v_result jsonb;
begin
  if p_weeks is null or p_weeks not between 1 and 53 then
    raise exception 'invalid_weeks' using errcode = '22023';
  end if;
  select person.id into v_employee
    from public.user_profiles profile
    join public.employees person on person.tenant_id = profile.tenant_id and person.id = profile.employee_id
   where profile.user_id = (select auth.uid()) and profile.tenant_id = v_tenant and profile.is_active is true
     and person.status = 'active';
  if v_employee is null then return null; end if;

  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_today := (statement_timestamp() at time zone v_zone)::date;
  v_monday := date_trunc('week', v_today)::date;
  v_from := v_monday - 7 * (p_weeks - 1);

  with shifts as materialized (
    -- Las mismas marcas que suma la nómina.
    select (shift.check_in at time zone v_zone)::date as day, shift.check_in, shift.check_out, coalesce(shift.worked_hours, 0) as hours
      from public.attendances shift
     where shift.tenant_id = v_tenant and shift.employee_id = v_employee and shift.status in ('completed', 'approved')
       and shift.check_in >= (v_from::timestamp at time zone v_zone)
  ), marked as (
    select date_trunc('week', shifts.day)::date as monday, round(sum(shifts.hours), 1) as hours from shifts group by 1
  ), saved as (
    select distinct on (voucher.period_start) voucher.period_start as monday, voucher.status, line.worked_hours, line.total_amount,
           (voucher.paid_at at time zone v_zone)::date as paid_on
      from public.payroll_vouchers voucher
      join public.payroll_voucher_lines line on line.tenant_id = voucher.tenant_id and line.voucher_id = voucher.id
                                            and line.employee_id = v_employee and line.is_included
     where voucher.tenant_id = v_tenant and voucher.status not in ('voided', 'draft') and voucher.period_start >= v_from
     order by voucher.period_start, voucher.created_at desc
  ), weeks as materialized (
    select week.monday::date as monday, saved.status, saved.paid_on,
           coalesce(round(saved.worked_hours, 1), marked.hours, 0) as hours,
           coalesce(saved.total_amount,
             round(coalesce(marked.hours, 0) * public.worked_hour_rate_internal(v_tenant, v_employee, week.monday::date))) as amount
      from generate_series(v_from, v_monday, interval '7 days') week(monday)
      left join marked on marked.monday = week.monday::date
      left join saved on saved.monday = week.monday::date
  ), usual as (
    -- Una semana habitual: la del medio de las últimas ocho trabajadas. Con menos de tres no hay costumbre.
    select case when count(*) >= 3 then round((percentile_cont(0.5) within group (order by weeks.hours))::numeric, 1) end as hours
      from weeks where weeks.monday between v_monday - 56 and v_monday - 7 and weeks.hours > 0
  )
  select jsonb_build_object(
    'today', v_today,
    'rate', public.worked_hour_rate_internal(v_tenant, v_employee, v_today),
    'usualHours', (select usual.hours from usual),
    'openSince', (select max(shift.check_in) from public.attendances shift
                   where shift.tenant_id = v_tenant and shift.employee_id = v_employee and shift.check_out is null
                     and shift.status = 'ongoing' and (shift.check_in at time zone v_zone)::date = v_today),
    'advance', (select coalesce(sum(advance.amount - advance.amount_applied), 0) from public.employee_advances advance
                 where advance.tenant_id = v_tenant and advance.employee_id = v_employee and advance.status = 'open'),
    'days', (select jsonb_agg(jsonb_build_object('day', day.day::date, 'hours', coalesce(worked.hours, 0),
                      'start', worked.start, 'end', worked.finish) order by day.day)
               from generate_series(v_monday, v_monday + 6, interval '1 day') day(day)
               left join lateral (select round(sum(shifts.hours), 1) as hours, min(shifts.check_in) as start, max(shifts.check_out) as finish
                                    from shifts where shifts.day = day.day::date) worked on true),
    'weeks', (select coalesce(jsonb_agg(jsonb_build_object('monday', weeks.monday, 'hours', weeks.hours, 'amount', weeks.amount,
                      'paidOn', case when weeks.status = 'paid' then weeks.paid_on end,
                      'state', case when weeks.status = 'paid' then 'paid' when weeks.monday = v_monday then 'running'
                                    when weeks.hours > 0 then 'due' else 'none' end) order by weeks.monday), '[]'::jsonb)
                from weeks
               -- Antes de su primera semana no hay nada que mostrar.
               where weeks.monday >= coalesce((select min(first.monday) from weeks first where first.hours > 0), v_monday))
  ) into v_result;
  return v_result;
end;
$function$;
comment on function public.my_work_weeks_v1(integer) is
  'Las semanas de quien pregunta: horas marcadas, lo que se le pagó o espera cobrar, y los días de ésta. null si la cuenta no tiene ficha de trabajador.';
revoke all on function public.my_work_weeks_v1(integer) from public, anon, authenticated, service_role;
grant execute on function public.my_work_weeks_v1(integer) to authenticated;

commit;
