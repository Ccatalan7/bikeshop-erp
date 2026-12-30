-- Vuelta atrás de 20261231350000_the_exit_someone_forgot.sql.
--
-- Antes de esto, apagar basta: `company_settings.forgotten_exit_mode` en `off`, o sin su fila. El reloj contesta y marca como
-- siempre, al tiro.
--
-- Deja todo como estaba. Con una jornada en `review` se niega: sin las lecturas que la conocen contaría como trabajada hasta
-- hoy. Primero se le pone su salida en Asistencias. Se queda lo anotado en `record_changes` con su clase attendance: quién
-- puso cada hora es evidencia.
begin;

set local lock_timeout = '3s';

do $$
begin
  if exists (select 1 from public.attendances a where a.status = 'review') then
    raise exception 'Hay jornadas por revisar: se apaga con forgotten_exit_mode, y se vuelve atrás cuando tengan su salida';
  end if;
end
$$;

create or replace function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    -- Ya estaba de vuelta.
    continue when position(v_edit->>0 in v_source) = 0 and position(v_edit->>1 in v_source) > 0;
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

drop trigger if exists zz_exit_put_later on public.attendances;
drop function if exists public.exit_put_later();

drop function if exists public.staff_clock_mark_v1(uuid, text, timestamptz);
drop function if exists public.shop_clock_v1(uuid, text, uuid, text, timestamptz);
drop function if exists public.staff_clock_mark_internal(uuid, uuid, text, text, timestamptz);

create or replace function public.staff_clock_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  shop uuid := public.erp_member_tenant_id();
begin
  if shop is null then
    raise exception 'staff_clock_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object('people', (
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'employee_id', worker.id,
             'first_name', btrim(worker.first_name),
             'name', btrim(concat_ws(' ', nullif(btrim(worker.first_name), ''), nullif(btrim(worker.last_name), ''))),
             'job_title', nullif(btrim(worker.job_title), ''),
             'photo', nullif(btrim(worker.photo_url), ''),
             'since', (select a.check_in from public.attendances a
                        where a.tenant_id = shop and a.employee_id = worker.id and a.status = 'ongoing' and a.check_out is null
                        order by a.check_in desc limit 1)))
             order by worker.last_name, worker.first_name, worker.id), '[]'::jsonb)
      from public.employees worker
     where worker.tenant_id = shop and worker.status = 'active' and public.staff_clock_reaches_internal(shop, worker.id)));
end
$$;

create or replace function public.staff_clock_mark_internal(p_tenant uuid, p_employee uuid, p_way text, p_place text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  shift public.attendances%rowtype;
  marked boolean := false;
begin
  if p_way is null or p_way not in ('in', 'out') then
    raise exception 'staff_clock_way' using errcode = '22023';
  end if;
  -- Dos toques, o dos aparatos a la vez, se turnan.
  perform pg_advisory_xact_lock(hashtextextended('staff_clock:' || p_employee::text, 0));
  select * into shift from public.attendances a
   where a.tenant_id = p_tenant and a.employee_id = p_employee and a.status = 'ongoing' and a.check_out is null
   order by a.check_in desc limit 1 for update;
  if p_way = 'in' and shift.id is null then
    insert into public.attendances (tenant_id, employee_id, check_in, location_check_in, status)
    values (p_tenant, p_employee, clock_timestamp(), p_place, 'ongoing')
    returning * into shift;
    marked := true;
  elsif p_way = 'out' and shift.id is not null then
    update public.attendances a set check_out = clock_timestamp(), location_check_out = p_place
     where a.id = shift.id
    returning * into shift;
    marked := true;
  elsif p_way = 'out' then
    -- La salida ya estaba: la respuesta anterior se perdió, o la marcó otro aparato.
    select * into shift from public.attendances a
     where a.tenant_id = p_tenant and a.employee_id = p_employee and a.check_out > clock_timestamp() - interval '10 minutes'
     order by a.check_out desc limit 1;
    if shift.id is null then
      return jsonb_build_object('employee_id', p_employee, 'way', p_way, 'at', null);
    end if;
  end if;
  return jsonb_build_object('employee_id', p_employee, 'way', p_way, 'attendance_id', shift.id, 'new', marked,
    'at', case p_way when 'in' then shift.check_in else shift.check_out end);
end
$$;

create or replace function public.staff_clock_mark_v1(p_employee uuid, p_way text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  shop uuid := public.erp_member_tenant_id();
begin
  if shop is null or not public.staff_clock_reaches_internal(shop, p_employee) then
    raise exception 'staff_clock_forbidden' using errcode = '42501';
  end if;
  return public.staff_clock_mark_internal(shop, p_employee, p_way, public.staff_clock_place_internal());
end
$$;

create or replace function public.shop_clock_v1(p_key uuid, p_secret text, p_employee uuid, p_way text)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  mark jsonb;
begin
  if not exists (select from public.employees worker where worker.id = p_employee and worker.tenant_id = mine.tenant_id and worker.status = 'active') then
    raise exception 'staff_clock_forbidden' using errcode = '42501';
  end if;
  mark := public.staff_clock_mark_internal(mine.tenant_id, p_employee, p_way, 'Tienda');
  -- Aparte: en la misma sentencia se leería como estaba antes de marcar.
  return mark || jsonb_build_object('computer', public.shop_computer_json_internal(mine.id));
end
$$;

select pg_temp.patch_function('public.shop_crew_json_internal(uuid,timestamptz)', jsonb_build_array(
  jsonb_build_array($a$           'since', inside.check_in, 'forgot', late.told, 'left',$a$,
                    $b$           'since', inside.check_in, 'left',$b$),
  jsonb_build_array($a$    from workers cross join day
    cross join lateral (select public.staff_clock_forgotten_internal(p_tenant, workers.id) as told) late
    left join lateral ($a$,
                    $b$    from workers cross join day
    left join lateral ($b$),
  jsonb_build_array($a$       order by a.check_in desc limit 1) inside on late.told is null$a$,
                    $b$       order by a.check_in desc limit 1) inside on true$b$)));

select pg_temp.patch_function('public.shop_computer_someone_left()', jsonb_build_array(
  jsonb_build_array($a$       and c.user_id is distinct from p.user_id and p.entered_at <= new.check_out loop$a$,
                    $b$       and c.user_id is distinct from p.user_id loop$b$)));

select pg_temp.patch_function('public.calculate_attendance_hours()', jsonb_build_array(
  jsonb_build_array($a$    if NEW.status in ('ongoing', 'review') then$a$,
                    $b$    if NEW.status = 'ongoing' then$b$)));

select pg_temp.patch_function((select p.oid::regprocedure from pg_proc p
                                where p.pronamespace = 'public'::regnamespace and p.proname = 'strategic_dashboard_metrics_internal'),
  jsonb_build_array(
  jsonb_build_array($a$lower(coalesce(attendance.status, '')) not in ('rejected', 'cancelled', 'canceled', 'review')$a$,
                    $b$lower(coalesce(attendance.status, '')) not in ('rejected', 'cancelled', 'canceled')$b$)));

select pg_temp.patch_function('public.agent_today_team_internal(uuid,uuid,timestamptz)', jsonb_build_array(
  jsonb_build_array($a$max(coalesce(a.check_out, case when (a.check_in at time zone clock.z)::date = clock.today then p_now end) at time zone clock.z)::time as went$a$,
                    $b$max(coalesce(a.check_out, p_now) at time zone clock.z)::time as went$b$),
  jsonb_build_array($a$coalesce(case when usual.came_days > 0 then (o.day + usual.went) at time zone clock.z end, o.closes_at) as ends_at$a$,
                    $b$case when usual.came_days > 0 then (o.day + usual.went) at time zone clock.z else o.closes_at end as ends_at$b$)));

select pg_temp.patch_function('public.change_events_internal(uuid,text,text[])', jsonb_build_array(
  jsonb_build_array($a$  elsif p_kind = 'attendance' then
    -- La salida puesta después. La ven los mismos que ven esa asistencia.
    return query
      select c.record_id, 'change:' || c.id, c.at, c.field, null::text, c.before, c.after, null::numeric, null::text,
             null::text, null::integer, c.change_actor, null::uuid, false, false
        from public.record_changes c
       where c.tenant_id = p_tenant_id and c.record_kind = 'attendance' and c.record_id = any (v_ids::text[])
         and exists (select 1 from public.attendances a
                      where a.tenant_id = p_tenant_id and a.id::text = c.record_id
                        and (p_tenant_id = public.rls_hr_tenant_id() or p_tenant_id = public.rls_payroll_tenant_id()
                          or a.employee_id = public.current_erp_employee_id()));
  else
    raise exception 'change_kind_unknown' using errcode = '22023';$a$,
                    $b$  else
    raise exception 'change_kind_unknown' using errcode = '22023';$b$)));

drop function if exists public.staff_clock_forgotten_internal(uuid, uuid);
drop function if exists public.forgotten_exit_on_internal(uuid);

revoke all on function public.staff_clock_v1(), public.staff_clock_mark_internal(uuid, uuid, text, text),
  public.staff_clock_mark_v1(uuid, text), public.shop_clock_v1(uuid, text, uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.staff_clock_v1(), public.staff_clock_mark_v1(uuid, text) to authenticated;
grant execute on function public.shop_clock_v1(uuid, text, uuid, text) to anon, authenticated;

alter table public.attendances drop constraint if exists attendances_status_check;
alter table public.attendances add constraint attendances_status_check
  check (status in ('ongoing', 'completed', 'approved', 'rejected'));
comment on column public.attendances.status is null;

notify pgrst, 'reload schema';
commit;
