-- La salida que se olvidó marcar.
--
-- Quien se iba sin marcar quedaba adentro toda la noche. A la mañana siguiente el reloj control le ofrecía «salida» con la
-- hora de ahora: para entrar había que cerrar primero una jornada de 24 horas, y alguien la corregía después a mano.
--
-- Con el interruptor encendido, una entrada de un día del taller que ya terminó (a las cuatro de la mañana,
-- `shop_day_ends_internal`) no es estar adentro:
--
-- - El reloj la dice aparte, en `forgot`: cuándo entró y una hora sugerida. Es la que esa persona suele marcar ese día de la
--   semana (la del medio de las últimas seis, con tres al menos), o la de cierre.
-- - Marcar la entrada lleva la salida de ese día (`p_left_at`), con la hora que quedó en la pantalla: se cierra la de antes
--   y parte la de hoy, de una vez.
-- - Sin esa hora, o si no calza con su jornada, la entrada de hoy se marca igual. La de antes queda en `review`: no suma
--   horas, no es alguien adentro y se completa en Asistencias. Una app anterior cae aquí. Nunca detiene a nadie.
--
-- La hora puesta después, en el reloj o a mano, queda en la historia de cambios (`record_changes`, clase attendance), firmada
-- por la base como todo: quién, desde dónde y cuándo. También lo que se corrija después en esa jornada. Una salida marcada en
-- el momento no deja nada, y las horas y los sueldos se calculan como siempre.
--
-- En el taller casi todas las marcas se escriben más tarde, muchas la entrada y la salida juntas al cierre. Eso no es olvidarse:
-- el mismo día no se pregunta nada, y una jornada escrita otro día tampoco queda como puesta después.
--
-- Interruptor: `company_settings.forgotten_exit_mode` en `on`. Sin fila, apagado: el reloj contesta y marca como antes.
--
-- Contrato: docs/architecture/quien-usa-el-computador.md. Prueba: supabase/tests/the_exit_someone_forgot.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231350000_the_exit_someone_forgot.sql

begin;

set local lock_timeout = '3s';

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
    -- Aplicada dos veces, la segunda no cambia nada.
    continue when position(v_edit->>1 in v_source) > 0;
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- ───────────── Qué jornada quedó sin salida ─────────────

create or replace function public.forgotten_exit_on_internal(p_tenant uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (select from public.company_settings s
                  where s.tenant_id = p_tenant and s.key = 'forgotten_exit_mode' and lower(btrim(s.value)) = 'on')
      or public.trying_new_things_internal(p_tenant)
$$;

-- `{since, out, why}`: desde cuándo está abierta, qué hora se sugiere y de dónde sale (`usual`, la de esa persona ese día
-- de la semana; `close`, la de cierre). Sin `out`, entró después de las dos. Nulo: nada que cerrar, o apagado.
create or replace function public.staff_clock_forgotten_internal(p_tenant uuid, p_employee uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with open as materialized (
    select a.check_in, place.zone
      from public.attendances a
     cross join lateral (select public.workshop_time_zone_internal(p_tenant) as zone) place
     where a.tenant_id = p_tenant and a.employee_id = p_employee and a.status = 'ongoing' and a.check_out is null
     order by a.check_in desc limit 1
  ), late as materialized (
    select open.check_in, open.zone, ((open.check_in at time zone open.zone) - interval '4 hours')::date as day
      from open
     where public.forgotten_exit_on_internal(p_tenant)
       and public.shop_day_ends_internal(p_tenant, open.check_in) <= clock_timestamp()
  ), past as (
    select max(b.check_out at time zone late.zone)::time as went
      from late
      join public.attendances b on b.tenant_id = p_tenant and b.employee_id = p_employee and b.check_out is not null
       and b.status is distinct from 'rejected' and b.check_in < late.check_in and b.check_in > late.check_in - interval '120 days'
     where extract(dow from (b.check_in at time zone late.zone)::date) = extract(dow from late.day)
       and (b.check_out at time zone late.zone)::date = (b.check_in at time zone late.zone)::date
     group by (b.check_in at time zone late.zone)::date
     order by (b.check_in at time zone late.zone)::date desc limit 6
  ), guess as (
    select late.check_in,
           (select max(period.closes_at) from public.workshop_open_periods_internal(p_tenant, late.day, late.day) period) as closes,
           -- Al cuarto de hora, como en «Hoy».
           (select date_bin('15 minutes', ((late.day + percentile_disc(0.5) within group (order by past.went)) at time zone late.zone)
                                          + interval '450 seconds', timestamptz '2026-01-01 00:00+00')
              from past having count(*) >= 3) as own
      from late
  )
  select jsonb_strip_nulls(jsonb_build_object('since', guess.check_in, 'why', pick.why,
           'out', case pick.why when 'usual' then guess.own when 'close' then guess.closes end))
    from guess
   cross join lateral (
     -- A un cuarto de hora del cierre, es la de cierre.
     select case when guess.own > guess.check_in and abs(extract(epoch from guess.own - guess.closes)) > 900 then 'usual'
                 when guess.closes > guess.check_in then 'close'
                 when guess.own > guess.check_in then 'usual' end as why) pick
$$;

-- ───────────── El reloj ─────────────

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
             'since', case when late.told is null then
                        (select a.check_in from public.attendances a
                          where a.tenant_id = shop and a.employee_id = worker.id and a.status = 'ongoing' and a.check_out is null
                          order by a.check_in desc limit 1) end,
             'forgot', late.told))
             order by worker.last_name, worker.first_name, worker.id), '[]'::jsonb)
      from public.employees worker
     cross join lateral (select public.staff_clock_forgotten_internal(shop, worker.id) as told) late
     where worker.tenant_id = shop and worker.status = 'active' and public.staff_clock_reaches_internal(shop, worker.id)));
end
$$;

-- La marca. Quien la llama ya comprobó que esa cuenta, o ese computador, puede marcar a esa persona.
drop function if exists public.staff_clock_mark_internal(uuid, uuid, text, text);
create or replace function public.staff_clock_mark_internal(
  p_tenant uuid, p_employee uuid, p_way text, p_place text, p_left_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  shift public.attendances%rowtype;
  late public.attendances%rowtype;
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
  -- La de otro día no es estar adentro.
  if shift.id is not null and public.staff_clock_forgotten_internal(p_tenant, p_employee) is not null then
    late := shift;
    shift := null;
  end if;
  if p_way = 'in' and shift.id is null then
    if late.id is not null then
      update public.attendances a set status = 'review' where a.id = late.id;
    end if;
    insert into public.attendances (tenant_id, employee_id, check_in, location_check_in, status)
    -- Cerrando la de antes, la hora de la operación: es la que lleva la firma de esa salida, y quien la pone ya está adentro.
    values (p_tenant, p_employee, case when late.id is null then clock_timestamp() else now() end, p_place, 'ongoing')
    returning * into shift;
    marked := true;
    if late.id is not null and p_left_at > late.check_in
       and p_left_at <= least(clock_timestamp(), public.shop_day_ends_internal(p_tenant, late.check_in)) then
      begin
        update public.attendances a set check_out = p_left_at, location_check_out = p_place
         where a.id = late.id
        returning * into late;
      exception when others then
        -- Queda por revisar; la entrada ya está.
        raise warning 'staff clock forgotten exit: %', sqlstate;
      end;
    end if;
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
    'at', case p_way when 'in' then shift.check_in else shift.check_out end)
    -- La jornada de antes: con su salida, o sin hora y por revisar.
    || case when late.id is null then '{}'::jsonb
            else jsonb_build_object('left', jsonb_build_object('since', late.check_in, 'at', late.check_out)) end;
end
$$;

drop function if exists public.staff_clock_mark_v1(uuid, text);
create or replace function public.staff_clock_mark_v1(p_employee uuid, p_way text, p_left_at timestamptz default null)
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
  return public.staff_clock_mark_internal(shop, p_employee, p_way, public.staff_clock_place_internal(), p_left_at);
end
$$;

-- ───────────── El reloj del computador del taller ─────────────

drop function if exists public.shop_clock_v1(uuid, text, uuid, text);
create or replace function public.shop_clock_v1(
  p_key uuid, p_secret text, p_employee uuid, p_way text, p_left_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  mine public.shop_computers := public.shop_computer_mine_internal(p_key, p_secret);
  mark jsonb;
begin
  if not exists (select from public.employees worker where worker.id = p_employee and worker.tenant_id = mine.tenant_id and worker.status = 'active') then
    raise exception 'staff_clock_forbidden' using errcode = '42501';
  end if;
  mark := public.staff_clock_mark_internal(mine.tenant_id, p_employee, p_way, 'Tienda', p_left_at);
  -- Aparte: en la misma sentencia se leería como estaba antes de marcar.
  return mark || jsonb_build_object('computer', public.shop_computer_json_internal(mine.id));
end
$$;

select pg_temp.patch_function('public.shop_crew_json_internal(uuid,timestamptz)', jsonb_build_array(
  jsonb_build_array($a$           'since', inside.check_in, 'left',$a$,
                    $b$           'since', inside.check_in, 'forgot', late.told, 'left',$b$),
  jsonb_build_array($a$    from workers cross join day
    left join lateral ($a$,
                    $b$    from workers cross join day
    cross join lateral (select public.staff_clock_forgotten_internal(p_tenant, workers.id) as told) late
    left join lateral ($b$),
  jsonb_build_array($a$       order by a.check_in desc limit 1) inside on true$a$,
                    $b$       order by a.check_in desc limit 1) inside on late.told is null$b$)));

-- La salida de ayer, puesta hoy, no saca del computador a quien ya entró hoy.
select pg_temp.patch_function('public.shop_computer_someone_left()', jsonb_build_array(
  jsonb_build_array($a$       and c.user_id is distinct from p.user_id loop$a$,
                    $b$       and c.user_id is distinct from p.user_id and p.entered_at <= new.check_out loop$b$)));

-- ───────────── Una jornada por revisar, para quien cuenta horas ─────────────

-- Al ponerle la salida queda completa, venga de donde venga.
select pg_temp.patch_function('public.calculate_attendance_hours()', jsonb_build_array(
  jsonb_build_array($a$    if NEW.status = 'ongoing' then$a$,
                    $b$    if NEW.status in ('ongoing', 'review') then$b$)));

-- Sin salida contaba como trabajada hasta el fin del período.
select pg_temp.patch_function((select p.oid::regprocedure from pg_proc p
                                where p.pronamespace = 'public'::regnamespace and p.proname = 'strategic_dashboard_metrics_internal'),
  jsonb_build_array(
  jsonb_build_array($a$lower(coalesce(attendance.status, '')) not in ('rejected', 'cancelled', 'canceled')$a$,
                    $b$lower(coalesce(attendance.status, '')) not in ('rejected', 'cancelled', 'canceled', 'review')$b$)));

-- «Hoy» aprende a qué hora se va cada uno. Un día sin salida se leía como que se fue a la hora de esta consulta.
select pg_temp.patch_function('public.agent_today_team_internal(uuid,uuid,timestamptz)', jsonb_build_array(
  jsonb_build_array($a$max(coalesce(a.check_out, p_now) at time zone clock.z)::time as went$a$,
                    $b$max(coalesce(a.check_out, case when (a.check_in at time zone clock.z)::date = clock.today then p_now end) at time zone clock.z)::time as went$b$),
  jsonb_build_array($a$case when usual.came_days > 0 then (o.day + usual.went) at time zone clock.z else o.closes_at end as ends_at$a$,
                    $b$coalesce(case when usual.came_days > 0 then (o.day + usual.went) at time zone clock.z end, o.closes_at) as ends_at$b$)));

-- ───────────── Quién puso la hora ─────────────

create or replace function public.exit_put_later()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  -- Sólo una jornada que terminó su día sin salida, la complete el reloj o una persona, y lo que se le corrija después. La que
  -- se escribe otro día, aunque sea en dos pasos, no se le olvidó a nadie.
  if (old.status = 'review'
      or old.check_out is null and public.forgotten_exit_on_internal(new.tenant_id)
         and public.shop_day_ends_internal(new.tenant_id, old.check_in) between old.created_at and clock_timestamp()
      or exists (
        select 1 from public.record_changes c
         where c.tenant_id = new.tenant_id and c.record_kind = 'attendance' and c.record_id = new.id::text))
     and not exists (
        select 1 from public.company_settings s
         where s.tenant_id = new.tenant_id and s.key = 'record_changes_mode' and s.value = 'off') then
    insert into public.record_changes (tenant_id, record_kind, record_id, field, before, after)
    values (new.tenant_id, 'attendance', new.id::text, 'check_out', to_jsonb(old)->>'check_out', to_jsonb(new)->>'check_out');
  end if;
  return null;
exception when others then
  raise warning 'exit_put_later: no quedó anotado (%)', sqlstate;
  return null;
end;
$$;

select pg_temp.patch_function('public.change_events_internal(uuid,text,text[])', jsonb_build_array(
  jsonb_build_array($a$  else
    raise exception 'change_kind_unknown' using errcode = '22023';$a$,
                    $b$  elsif p_kind = 'attendance' then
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
    raise exception 'change_kind_unknown' using errcode = '22023';$b$)));

revoke all on function public.forgotten_exit_on_internal(uuid), public.staff_clock_forgotten_internal(uuid, uuid),
  public.staff_clock_mark_internal(uuid, uuid, text, text, timestamptz), public.staff_clock_v1(),
  public.staff_clock_mark_v1(uuid, text, timestamptz), public.shop_clock_v1(uuid, text, uuid, text, timestamptz),
  public.exit_put_later()
  from public, anon, authenticated, service_role;
grant execute on function public.staff_clock_v1(), public.staff_clock_mark_v1(uuid, text, timestamptz) to authenticated;
grant execute on function public.shop_clock_v1(uuid, text, uuid, text, timestamptz) to anon, authenticated;

-- ───────────── Las tablas, al final: se toman un instante ─────────────

alter table public.record_changes drop constraint if exists record_changes_record_kind_check;
alter table public.record_changes add constraint record_changes_record_kind_check
  check (record_kind in ('job', 'line', 'product', 'setting', 'expense', 'attendance'));

alter table public.attendances drop constraint if exists attendances_status_check;
alter table public.attendances add constraint attendances_status_check
  check (status in ('ongoing', 'completed', 'approved', 'rejected', 'review'));
comment on column public.attendances.status is
  'ongoing: adentro. completed: con su salida. approved, rejected: revisada. review: se olvidó marcar la salida y nadie ha '
  'puesto la hora; no suma horas y no es alguien adentro. Quién puso una salida después está en record_changes (attendance).';

drop trigger if exists zz_exit_put_later on public.attendances;
create trigger zz_exit_put_later after update of check_out on public.attendances
  for each row when (old.check_out is distinct from new.check_out) execute function public.exit_put_later();

notify pgrst, 'reload schema';
commit;
