-- Cada uno marca su entrada y su salida con su propia cuenta.
--
-- El reloj control escribía directo en `attendances`, y ahí sólo escribe quien maneja personal. Con la cuenta de un
-- mecánico el reloj ni aparecía: para marcar había que volver a la cuenta de otro, y por eso el computador del
-- taller quedaba con ella todo el día.
--
-- - `staff_clock_v1`: a quién puede marcar esta cuenta y quién está adentro. Nombre, cargo, foto y desde cuándo;
--   ni sueldo, ni RUT, ni horas de nadie.
-- - `staff_clock_mark_v1`: marca. La hora la pone la base, no el equipo; apretar dos veces, o de nuevo porque se
--   cortó la conexión, no hace dos marcas.
--
-- A quién marca cada cuenta: quien maneja personal, a todos, como antes. El resto, a sí mismo y a quien no tiene
-- cuenta, que si no nunca podría marcar desde ahí. Corregir o borrar una hora sigue siendo sólo de quien maneja
-- personal: las reglas de la tabla no cambian.
--
-- Desde dónde se marcó queda en `location_check_in` / `location_check_out`: «Tienda» en un computador (como hasta
-- ahora), «Teléfono» o «Navegador».
--
-- Contrato: docs/architecture/quien-usa-el-computador.md. Prueba: supabase/tests/each_one_marks_with_their_own_account.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231086000_each_one_marks_with_their_own_account.sql

begin;

set local lock_timeout = '3s';

create or replace function public.staff_clock_reaches_internal(p_tenant uuid, p_employee uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (
    select from public.employees worker
     where worker.id = p_employee and worker.tenant_id = p_tenant and worker.status = 'active'
       and (public.can_manage_tenant_users(p_tenant)
            or worker.id = public.current_erp_employee_id()
            or public.current_erp_employee_id() is not null
               and not exists (select from public.user_profiles account
                                where account.tenant_id = p_tenant and account.employee_id = worker.id
                                  and account.is_active is true)))
$$;

-- Desde qué aparato se marca. Lo dice la cabecera de la app; un error aquí no puede detener una marca.
create or replace function public.staff_clock_place_internal()
returns text
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  return case coalesce(public.change_device_internal(nullif(current_setting('request.headers', true), '')::jsonb), 'macos')
    when 'android' then 'Teléfono' when 'ios' then 'Teléfono' when 'web_phone' then 'Teléfono'
    when 'web' then 'Navegador' else 'Tienda' end;
exception when others then
  return 'Tienda';
end
$$;

-- La marca. Quien la llama ya comprobó que esa cuenta, o ese computador, puede marcar a esa persona.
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

revoke all on function public.staff_clock_reaches_internal(uuid, uuid), public.staff_clock_place_internal(),
  public.staff_clock_mark_internal(uuid, uuid, text, text), public.staff_clock_v1(), public.staff_clock_mark_v1(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.staff_clock_v1(), public.staff_clock_mark_v1(uuid, text) to authenticated;

notify pgrst, 'reload schema';
commit;
