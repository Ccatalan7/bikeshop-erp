-- Las horas trabajadas en la semana entran en su nómina, aunque la persona ya
-- no esté activa (R-200).
--
-- El borrador y el resumen de Asistencias partían sólo de las fichas activas.
-- Si alguien trabajaba el lunes y el miércoles quedaba desvinculado, sus horas
-- no entraban y nada lo decía: es justo lo que pasa en la última semana de
-- quien se va.
--
-- Ahora entran las activas y las que tengan horas cerradas en la semana. Con
-- las mismas personas, el borrador da lo mismo que antes.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.payroll_week_includes_internal(
  p_employee public.employees, p_from timestamptz, p_to timestamptz)
returns boolean
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  select p_employee.status = 'active' or exists (
    select 1
      from public.attendances attendance
     where attendance.tenant_id = p_employee.tenant_id
       and attendance.employee_id = p_employee.id
       and attendance.status in ('completed', 'approved')
       and attendance.check_in >= p_from
       and attendance.check_in < p_to
       and coalesce(attendance.worked_hours, 0) + coalesce(attendance.overtime_hours, 0) > 0);
$$;
revoke all on function public.payroll_week_includes_internal(public.employees, timestamptz, timestamptz)
  from public, anon, authenticated;

do $patch$
declare
  target record;
  source text;
  anchor constant text := 'employee.status = ''active''';
begin
  for target in
    select * from (values
      ('public.prepare_payroll_voucher_draft_v2(date,date,text,text)'::regprocedure, 4),
      ('public.get_payroll_attendance_summary_for_period_v2(date,date)'::regprocedure, 1)
    ) as t(fn, times)
  loop
    source := pg_get_functiondef(target.fn);
    if source like '%payroll_week_includes_internal%' then continue; end if;
    if cardinality(string_to_array(source, anchor)) - 1 <> target.times then
      raise exception 'Revisar a quién incluye %', target.fn;
    end if;
    execute replace(source, anchor,
      'public.payroll_week_includes_internal(employee, period_start_at_value, period_end_at_value)');
  end loop;
end
$patch$;

commit;
