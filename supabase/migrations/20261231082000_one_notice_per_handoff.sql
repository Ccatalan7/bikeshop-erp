-- Un solo aviso por traspaso, cuando la persona empieza.
--
-- - Quien está en el taller lo recibe dos minutos después de lo último que le dejaron: varias cosas pasadas de a una
--   llegan juntas, y lo que se deshizo antes no avisa. Nunca espera más de diez desde la primera.
-- - Quien viene después lo recibe cuando marca su entrada ese día. Si ese día no viene, no hay aviso y lo suyo vuelve a
--   la lista de todos.
-- - Quien nunca marca (el que manda) lo recibe al tiro, o a la hora en que abre el taller si es para otro día.
-- - Lo que uno toma para sí no se avisa, ni lo que ya se hizo antes del aviso.
--
-- El aviso va a la campana y al teléfono de esa persona, y abre «Hoy». Corre en la pasada única de cada minuto
-- (20261204100000): lo despiertan el traspaso y la marca de entrada, no otra tarea que pregunte.
-- Además la entrada y la salida se avisan en vivo a los otros equipos: con ellas cambia quién mira y qué se pliega.
--
-- Con `today_handoff_mode` apagado no hay traspasos y no hace nada.
--
-- Contrato: docs/architecture/repartir-y-traspaso.md.
-- Prueba: supabase/tests/one_notice_per_handoff.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231082000_one_notice_per_handoff.sql

begin;

set local lock_timeout = '3s';
-- shop_people_here_internal nació con un número mayor (20261231160000): una base armada desde cero la crea después.
set local check_function_bodies = off;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

create index agent_today_handoffs_untold on public.agent_today_handoffs (tenant_id, to_employee_id, for_day)
  where told_at is null and undone_at is null;

-- A quién le falta el aviso y cuándo le toca. Sin hora: espera su entrada.
create function public.today_handoff_plan_internal(p_now timestamptz)
returns table (tenant_id uuid, employee_id uuid, user_id uuid, for_day date, handoffs uuid[], due_at timestamptz)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with waiting as materialized (
    select h.tenant_id, h.to_employee_id as employee_id, h.for_day, array_agg(h.id order by h.created_at) as handoffs,
           least(max(h.created_at) + interval '2 minutes', min(h.created_at) + interval '10 minutes') as ready_at
      from public.agent_today_handoffs h
     where h.told_at is null and h.undone_at is null and h.for_day >= (p_now - interval '1 day')::date
       and public.today_handoff_mode_internal(h.tenant_id) = 'on'
       and h.to_employee_id is distinct from coalesce(h.from_employee_id, (
             select giver.employee_id from public.user_profiles giver where giver.user_id = h.given_by and giver.tenant_id = h.tenant_id limit 1))
       and exists (select 1 from public.agent_today_assignments a where a.handoff_id = h.id and a.ended_at is null)
     group by h.tenant_id, h.to_employee_id, h.for_day
  ), dated as (
    select waiting.*, zone.z, (p_now at time zone zone.z)::date as today
      from waiting cross join lateral (select public.workshop_time_zone_internal(waiting.tenant_id) as z) zone
  )
  select dated.tenant_id, dated.employee_id, account.user_id, dated.for_day, dated.handoffs,
         case when clocks.yes then case when dated.for_day = dated.today then greatest(dated.ready_at, here.since) end
              when dated.for_day = dated.today then dated.ready_at
              else greatest(dated.ready_at, coalesce(opening.at, (dated.for_day + time '10:00') at time zone dated.z)) end
    from dated
    join lateral (select profile.user_id from public.user_profiles profile
                   where profile.tenant_id = dated.tenant_id and profile.employee_id = dated.employee_id and profile.is_active is true
                   order by profile.created_at limit 1) account on true
    -- Marca, o entró hace poco y va a marcar.
    cross join lateral (select exists (select 1 from public.attendances a where a.tenant_id = dated.tenant_id and a.employee_id = dated.employee_id
                                          and a.status is distinct from 'rejected' and a.check_in between p_now - interval '60 days' and p_now)
                            or exists (select 1 from public.employees worker where worker.id = dated.employee_id and worker.tenant_id = dated.tenant_id
                                          and worker.hire_date >= dated.today - 30) as yes) clocks
    left join lateral (select people.since from public.shop_people_here_internal(dated.tenant_id, p_now) people
                        where people.employee_id = dated.employee_id) here on true
    left join lateral (select min(period.opens_at) as at from public.workshop_open_periods_internal(dated.tenant_id, dated.for_day, dated.for_day) period) opening on true
   where dated.for_day >= dated.today and (not clocks.yes or dated.for_day > dated.today or here.since is not null)
$$;

create function public.today_handoff_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select min(plan.due_at) from public.today_handoff_plan_internal(p_now) plan
$$;

-- «De Vicente · 7 para hoy» y las tres primeras: antes las que traen nota. Una sola va con su nota.
create function public.today_handoff_words_internal(p_tenant_id uuid, p_handoffs uuid[])
returns table (title text, body text, things integer)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with open as (
    select case when length(a.title) > 60 then rtrim(left(a.title, 58)) || '…' else a.title end as title, a.note,
           row_number() over (order by a.note is null, a.created_at, a.title, a.id) as n
      from public.agent_today_assignments a
     where a.tenant_id = p_tenant_id and a.handoff_id = any (p_handoffs) and a.ended_at is null
  ), givers as (
    select given.name, min(given.created_at) as at
      from (select h.created_at, nullif(split_part(btrim(coalesce(worker.first_name, public.erp_actor_display_name(h.given_by, p_tenant_id), '')), ' ', 1), '') as name
              from public.agent_today_handoffs h
              left join public.employees worker on worker.id = h.from_employee_id and worker.tenant_id = p_tenant_id
             where h.id = any (p_handoffs) and exists (select 1 from public.agent_today_assignments a where a.handoff_id = h.id and a.ended_at is null)) given
     where given.name is not null group by given.name
  ), said as (
    select (select count(*)::integer from open) as total,
           coalesce('De ' || (select regexp_replace(string_agg(givers.name, ', ' order by givers.at, givers.name), ', ([^,]*)$', ' y \1') from givers), 'Traspaso') as who
  )
  select case when said.total = 1 then said.who else said.who || ' · ' || said.total || ' para hoy' end,
         case when said.total = 1 then (select left(concat_ws(': ', open.title, open.note), 240) from open)
              else (select string_agg(open.title, ', ' order by open.n) from open where open.n <= 3)
                || case when said.total > 3 then ' y ' || (said.total - 3) || ' más' else '' end end,
         said.total
    from said where said.total > 0
$$;

create function public.today_handoff_run_internal(p_now timestamptz)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_plan record;
  v_words record;
  v_told integer := 0;
  v_notice uuid;
begin
  for v_plan in select * from public.today_handoff_plan_internal(p_now) plan where plan.due_at <= p_now loop
    select * into v_words from public.today_handoff_words_internal(v_plan.tenant_id, v_plan.handoffs);
    -- Quien lo marca avisado es quien avisa: dos pasadas juntas no avisan dos veces.
    update public.agent_today_handoffs h set told_at = p_now
     where h.tenant_id = v_plan.tenant_id and h.id = any (v_plan.handoffs) and h.told_at is null;
    if not found or v_words.things is null then continue; end if;
    v_notice := null;
    insert into public.erp_notifications (tenant_id, type, title, body, route, entity_type, entity_id, severity, data, recipient_user_id, occurred_at)
    values (v_plan.tenant_id, 'today_handoff', v_words.title, v_words.body, '/dashboard?abrir=hoy', 'agent_today_handoff',
            v_plan.handoffs[cardinality(v_plan.handoffs)], 'info', jsonb_build_object('day', v_plan.for_day, 'things', v_words.things), v_plan.user_id, p_now)
    on conflict do nothing
    returning id into v_notice;
    if v_notice is null then continue; end if;
    v_told := v_told + 1;
    perform public.ring_erp_notice_internal(v_plan.tenant_id, v_notice);
  end loop;
  return jsonb_build_object('told', v_told);
end;
$$;

-- La pasada de siempre, con un trabajador más.
select pg_temp.patch_function('public.work_workers_internal()', jsonb_build_array(
  jsonb_build_array($a$    'transactional_email',$a$, $b$    'today_handoff',
    'transactional_email',$b$)));
select pg_temp.patch_function('public.work_next_due_internal(text, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$    when 'transactional_email' then$a$, $b$    when 'today_handoff' then
      return public.today_handoff_next_due_internal(p_now);
    when 'transactional_email' then$b$)));
select pg_temp.patch_function('public.work_run_internal(text)', jsonb_build_array(
  jsonb_build_array($a$    when 'transactional_email' then$a$, $b$    when 'today_handoff' then
      return public.today_handoff_run_internal(clock_timestamp());
    when 'transactional_email' then$b$)));

revoke all on function public.today_handoff_plan_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.today_handoff_next_due_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.today_handoff_words_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.today_handoff_run_internal(timestamptz) from public, anon, authenticated, service_role;

create trigger work_wake_today_handoff after insert on public.agent_today_handoffs
  for each row execute function public.work_wake_from_row('today_handoff');
create trigger work_wake_today_handoff_mode after insert or update of value on public.company_settings
  for each row when (new.key = 'today_handoff_mode') execute function public.work_wake_from_row('today_handoff');
create trigger work_wake_today_handoff after insert or update of check_in, check_out, status on public.attendances
  for each row when (new.check_out is null) execute function public.work_wake_from_row('today_handoff');

create trigger table_changes_broadcast_insert after insert on public.attendances
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.attendances
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

commit;
