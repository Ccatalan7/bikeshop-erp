-- Quién tiene cada cosa de «Hoy», durante qué turno y con qué nota.
--
-- El dueño (2026-12-29): repartir lo que hay entre los trabajadores, traspasarlo antes de terminar el turno, y que
-- quien recibe vea lo suyo primero. En 60 días hubo 71 salidas: en 65 había quien siguiera, y nadie dejó nada dicho.
--
-- - Se reparte la fila viva, no una copia. Se guarda la cosa (esa bici, ese chat) y lo que hay que hacerle
--   (arreglar, contestar), no su llave: la misma bici cambia de llave varias veces al día. El título, la plata y el
--   botón salen siempre de la fila de ese momento.
-- - Se cierra sola cuando eso avanza, lo haga quien lo haga. Lo que sigue vuelve a la lista de todos.
-- - Dura un turno. Lo que no alcanzó vuelve a la lista de todos, dice de quién quedó y conserva su nota.
-- - Una bici puede tener dos: uno la arregla y otro contesta. Repartir nunca le quita a nadie poder hacerla.
-- - Una tarea también se reparte aquí. Su responsable de siempre (`smart_tasks.assigned_employee_id`) no se toca: el
--   traspaso va encima y, cuando termina, vuelve a él. «Hoy» y Tareas leen esto mismo.
-- - Quién sigue sale de las marcas del reloj control, no del turno anotado, que nadie mantiene.
--
-- Parte apagado (`company_settings.today_handoff_mode`: `on`; cualquier otra cosa, apagado): cada fila lleva sólo su
-- `thing` y la lista es la de siempre. Si algo de esto falla, la lista sale igual.
--
-- Contrato: docs/architecture/repartir-y-traspaso.md.
-- Prueba: supabase/tests/who_has_each_thing_in_today.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231080000_who_has_each_thing_in_today.sql

begin;

set local lock_timeout = '3s';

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

-- 1. Lo que se guarda -----------------------------------------------------------------------------------------

create table public.agent_today_handoffs (
  -- La pone la app: mandarlo dos veces no reparte dos veces.
  id uuid primary key,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  to_employee_id uuid not null,
  for_day date not null,
  given_by uuid not null,
  -- La persona que lo dejó. En el computador del taller la cuenta puede ser de otro.
  from_employee_id uuid,
  source text not null default 'sheet',
  -- Cuándo abrió la hoja: con esto se mide si repartir toma menos de dos minutos.
  opened_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  -- Lo que no se pudo dejar y por qué: el mismo envío contesta siempre lo mismo.
  skipped jsonb not null default '[]',
  told_at timestamptz,
  undone_at timestamptz,
  constraint agent_today_handoffs_to foreign key (to_employee_id, tenant_id) references public.employees(id, tenant_id) on delete cascade,
  constraint agent_today_handoffs_from foreign key (from_employee_id, tenant_id) references public.employees(id, tenant_id) on delete set null (from_employee_id),
  constraint agent_today_handoffs_source check (source in ('strip', 'clock', 'sheet', 'row', 'assistant'))
);
create index agent_today_handoffs_day on public.agent_today_handoffs (tenant_id, for_day, to_employee_id);
comment on table public.agent_today_handoffs is
  'Un traspaso de «Hoy»: quién le dejó cosas a quién, para qué día y cuándo se le avisó. Las cosas van en agent_today_assignments.';

create table public.agent_today_assignments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  handoff_id uuid not null references public.agent_today_handoffs(id) on delete cascade,
  employee_id uuid not null,
  for_day date not null,
  -- La cosa y lo que hay que hacerle: agent_today_thing_internal.
  subject text not null,
  work text not null,
  -- La fila que se vio al repartir, para la historia. Lo que se muestra sale de la fila de ese momento.
  item_key text not null,
  kind text not null,
  title text not null,
  note text,
  created_at timestamptz not null default clock_timestamp(),
  ended_at timestamptz,
  outcome text,
  ended_by uuid,
  replaces uuid references public.agent_today_assignments(id) on delete set null,
  constraint agent_today_assignments_employee foreign key (employee_id, tenant_id) references public.employees(id, tenant_id) on delete cascade,
  constraint agent_today_assignments_thing check (length(subject) between 3 and 200 and length(work) between 2 and 40),
  constraint agent_today_assignments_note check (note is null or length(note) between 1 and 300),
  -- advanced: ese paso se hizo · cleared: dejó de pedir algo · dismissed: no correspondía · unfinished: terminó el turno
  -- released: la devolvieron a todos · replaced: pasó a otra persona · undone: se arrepintieron
  constraint agent_today_assignments_outcome check ((ended_at is null) = (outcome is null) and (outcome is null
    or outcome in ('advanced', 'cleared', 'dismissed', 'unfinished', 'released', 'replaced', 'undone')))
);
create unique index agent_today_assignments_open on public.agent_today_assignments (tenant_id, subject, work) where ended_at is null;
create index agent_today_assignments_last on public.agent_today_assignments (tenant_id, for_day, subject, work, created_at desc);
create index agent_today_assignments_handoff on public.agent_today_assignments (handoff_id);
comment on table public.agent_today_assignments is
  'Quién tiene una cosa de «Hoy» durante un turno, con su nota. Una abierta por cosa y por trabajo; se cierra sola cuando avanza.';

alter table public.agent_today_handoffs enable row level security;
alter table public.agent_today_assignments enable row level security;
revoke all on public.agent_today_handoffs, public.agent_today_assignments from public, anon, authenticated;
grant all on public.agent_today_handoffs, public.agent_today_assignments to service_role;

create trigger table_changes_broadcast_insert after insert on public.agent_today_assignments
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.agent_today_assignments
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''agent_today_items''';
begin
  if source like '%agent_today_handoffs%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''agent_today_handoffs'', ''agent_today_assignments''');
end
$policy$;

create function public.today_handoff_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select case when exists (select 1 from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'today_handoff_mode' and lower(btrim(s.value)) = 'on') then 'on' else 'off' end
$$;

-- 2. Qué cosa es y qué hay que hacerle --------------------------------------------------------------------------

-- `subject` no cambia mientras sea la misma bici, el mismo chat o el mismo pedido. `work` es lo que la fila pide ahora;
-- `base`, cuando el cliente escribió encima, lo que la bici pedía igual. `turn`: es de hoy y toca en este turno.
-- `started`: está a medias, y ahí es donde quien se va sabe algo que el otro no.
create function public.agent_today_thing_internal(p_key text, p_kind text, p_group text, p_data jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  with bike as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select 'job:' || (p_data#>>'{job,id}') as subject,
           case when p_data#>>'{job,step}' = 'diagnose' then 'diagnose'
                when p_data#>>'{job,step}' in ('prepare_quote', 'send_quote', 'resend_quote') then 'quote'
                when p_data#>>'{job,step}' in ('approve', 'approve_phone') then 'approve'
                when p_data#>>'{job,step}' in ('to_workshop', 'start', 'finish', 'resume', 'part_arrived') then 'fix'
                when p_data#>>'{job,step}' = 'deliver' then 'deliver'
                else case p_data#>>'{job,stage}' when 'recepcion' then 'diagnose' when 'con_cliente' then 'approve'
                                                 when 'taller' then 'fix' else 'deliver' end end as base
     where p_data->'job' ? 'stage'
  ), named as (
    select bike.subject, case when p_kind = 'job_lines' then 'lines'
                              when p_kind = 'job_quote' or p_data#>>'{said,step}' = 'adjust_quote' then 'quote'
                              when p_kind = 'job_reply' then 'reply'
                              else bike.base end as work, bike.base
      from bike
    union all
    select case when p_key ~ '^(chat|order|quote|web|part|bike):[^:]+:' then split_part(p_key, ':', 1) || ':' || split_part(p_key, ':', 2)
                else public.agent_today_streak_key_internal(p_key, p_kind) end,
           case when p_kind = 'chat_reply' then 'reply'
                when p_key ~ '^(order|quote|web|part|bike):[^:]+:' then split_part(p_key, ':', 3) else p_kind end, null
     where not exists (select 1 from bike)
  )
  select jsonb_strip_nulls(jsonb_build_object('subject', named.subject, 'work', named.work, 'base', nullif(named.base, named.work),
           'turn', nullif(p_group in ('first', 'workshop') and p_kind <> 'web_transfer', false),
           'started', nullif(named.work = 'fix' and (p_data#>>'{job,step}' = 'finish' or p_data#>>'{job,status}' = 'EN_CURSO'), false)))
    from named
$$;

-- 3. Quién la tiene, en cada fila -------------------------------------------------------------------------------

create function public.agent_today_held_internal(p_tenant_id uuid, p_now timestamptz, p_rows jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_today date;
  v_on boolean;
  v_rows jsonb;
begin
  -- Dentro del bloque: si falla, la lista sale igual. El cierre del día la lee desde el reloj, sin nadie conectado.
  v_today := (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
  v_on := public.today_handoff_mode_internal(p_tenant_id) = 'on';
  with rows as materialized (
    select r.item, r.n, public.agent_today_thing_internal(r.item->>'item_key', r.item->>'kind', r.item->>'grp', r.item->'data') as thing
      from jsonb_array_elements(p_rows) with ordinality r(item, n)
  ), last as materialized (
    -- Lo último que se dijo de cada cosa y su trabajo.
    select distinct on (a.subject, a.work) a.subject, a.work, a.outcome, a.for_day,
           a.ended_at is null and a.for_day >= v_today as held,
           coalesce(a.outcome, 'unfinished') = 'unfinished' and a.for_day < v_today as undone,
           jsonb_strip_nulls(jsonb_build_object('id', a.id, 'employee_id', a.employee_id, 'user_id', account.user_id,
             'name', split_part(btrim(worker.first_name), ' ', 1), 'by', handoff.given_by,
             'by_name', nullif(split_part(btrim(coalesce(giver.first_name, public.erp_actor_display_name(handoff.given_by, p_tenant_id), '')), ' ', 1), ''),
             'at', a.created_at, 'for_day', a.for_day, 'note', a.note, 'work', a.work)) as item
      from public.agent_today_assignments a
      join public.agent_today_handoffs handoff on handoff.id = a.handoff_id
      join public.employees worker on worker.id = a.employee_id and worker.tenant_id = p_tenant_id
      left join public.employees giver on giver.id = handoff.from_employee_id and giver.tenant_id = p_tenant_id
      left join lateral (select profile.user_id from public.user_profiles profile
                          where profile.tenant_id = p_tenant_id and profile.employee_id = a.employee_id and profile.is_active is true
                          order by profile.created_at limit 1) account on true
     where v_on and a.tenant_id = p_tenant_id and a.for_day >= v_today - 7 and a.outcome is distinct from 'undone'
     order by a.subject, a.work, a.created_at desc
  )
  select coalesce(jsonb_agg(rows.item || jsonb_build_object('data', coalesce(rows.item->'data', '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
           'thing', rows.thing, 'assignee', coalesce(held.item, always.item),
           'left', case when held.item is null then undone.item end)))
           order by rows.n), '[]'::jsonb)
    into v_rows
    from rows
    left join lateral (
      -- Primero por lo que pide ahora; si no, por lo que la bici pedía igual.
      select last.item from last
       where last.held and last.subject = rows.thing->>'subject' and last.work in (rows.thing->>'work', rows.thing->>'base')
       order by last.work = rows.thing->>'work' desc limit 1) held on true
    left join lateral (
      select last.item from last where last.undone and last.subject = rows.thing->>'subject' and last.work = rows.thing->>'work' limit 1) undone on true
    left join lateral (
      -- El responsable de siempre de una tarea.
      select jsonb_strip_nulls(jsonb_build_object('employee_id', worker.id, 'user_id', task.assigned_to,
               'name', split_part(btrim(coalesce(worker.first_name, public.erp_actor_display_name(task.assigned_to, p_tenant_id))), ' ', 1),
               'by', task.assigned_by, 'by_name', nullif(split_part(btrim(coalesce(public.erp_actor_display_name(task.assigned_by, p_tenant_id), '')), ' ', 1), ''),
               'at', task.assigned_at, 'note', task.handoff_note, 'work', 'task', 'always', true)) as item
        from public.smart_tasks task
        left join public.employees worker on worker.id = task.assigned_employee_id and worker.tenant_id = p_tenant_id
       where v_on and rows.item->>'kind' = 'task' and task.tenant_id = p_tenant_id and 'task:' || task.id = rows.thing->>'subject'
         and (task.assigned_to is not null or task.assigned_employee_id is not null)) always on true;
  return v_rows;
exception when others then
  raise warning 'agent_today_held: % %', sqlstate, sqlerrm;
  return p_rows;
end;
$$;

-- 4. Se cierra sola ---------------------------------------------------------------------------------------------

create function public.agent_today_settle_held_internal(p_tenant_id uuid, p_now timestamptz, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_today date := (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
  v_down boolean;
  v_count integer;
begin
  if not exists (select 1 from public.agent_today_assignments a where a.tenant_id = p_tenant_id and a.ended_at is null) then
    return 0;
  end if;
  v_down := exists (select 1 from jsonb_array_elements(p_rows) r where r.value->>'kind' = 'source_down');
  with things as materialized (
    select r.value#>>'{data,thing,subject}' as subject, r.value#>>'{data,thing,work}' as work, r.value#>>'{data,thing,base}' as base
      from jsonb_array_elements(p_rows) r
  ), judged as (
    select a.id, a.for_day, case
        -- Una tarea depende de quién mira: manda su estado, no si esta persona la ve.
        when a.subject ~ '^task:[0-9a-f-]{36}$' then
          case when not exists (select 1 from public.smart_tasks t where t.tenant_id = p_tenant_id and t.id = substr(a.subject, 6)::uuid
                                   and t.status not in ('completed', 'cancelled')) then 'cleared' end
        when exists (select 1 from things where things.subject = a.subject and a.work in (things.work, things.base)) then null
        when exists (select 1 from things where things.subject = a.subject) then 'advanced'
        -- Si una fuente falló, que falte no prueba nada.
        when v_down then null
        when exists (select 1 from public.agent_today_marks m
                      where m.tenant_id = p_tenant_id and m.item_key = a.item_key and m.decision = 'dismissed' and m.created_at >= a.created_at) then 'dismissed'
        else 'cleared' end as outcome
      from public.agent_today_assignments a
     where a.tenant_id = p_tenant_id and a.ended_at is null
  )
  update public.agent_today_assignments a
     set ended_at = p_now, outcome = coalesce(judged.outcome, 'unfinished')
    from judged
   where a.id = judged.id and a.ended_at is null and (judged.outcome is not null or judged.for_day < v_today);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- 5. Quién está y quién sigue -----------------------------------------------------------------------------------

-- Lo mismo que agent_today_kind_reaches_me_internal, para otra persona. `owner`: lo que sólo ve quien manda.
create function public.agent_today_kind_reaches_internal(p_role text, p_permissions jsonb, p_kind text)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when p_kind in ('web_transfer', 'owner') then public.account_has_permission_internal(p_role, p_permissions, 'accounting')
    when p_kind = 'stock_buy' then public.account_has_permission_internal(p_role, p_permissions, 'purchases')
    when p_kind in ('cash_count', 'freight_pay') then public.account_has_permission_internal(p_role, p_permissions, 'accounting')
      or p_role = 'cashier' or coalesce(p_permissions @> '{"access_pos": true}'::jsonb, false)
    else true end
$$;

-- Sale de las marcas: los últimos seis lunes que se abrió dicen si viene los lunes, a qué hora llega y a qué hora se va.
-- Quien entró hace poco cuenta desde su primera marca. Quien nunca marca (el dueño) recibe a distancia.
create function public.agent_today_team_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with clock as materialized (
    select zone.z, (p_now at time zone zone.z)::date as today
      from (select public.workshop_time_zone_internal(p_tenant_id) as z) zone
  ), people as materialized (
    select distinct on (worker.id) worker.id as employee_id, profile.user_id, split_part(btrim(worker.first_name), ' ', 1) as name,
           profile.role, profile.permissions, worker.hire_date
      from public.user_profiles profile
      join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = profile.tenant_id and worker.status = 'active'
     where profile.tenant_id = p_tenant_id and profile.is_active is true
     order by worker.id, profile.user_id = p_actor desc, profile.created_at
  ), marks as materialized (
    select people.employee_id, (a.check_in at time zone clock.z)::date as day,
           min(a.check_in at time zone clock.z)::time as came, max(coalesce(a.check_out, p_now) at time zone clock.z)::time as went,
           max(a.check_in) filter (where a.check_out is null) as inside_since
      from people cross join clock
      join public.attendances a on a.employee_id = people.employee_id and a.tenant_id = p_tenant_id and a.status is distinct from 'rejected'
       and a.check_in between p_now - interval '60 days' and p_now
     group by 1, 2
  ), open_days as materialized (
    select period.open_day as day, extract(dow from period.open_day)::integer as dow, min(period.opens_at) as opens_at, max(period.closes_at) as closes_at
      from clock cross join lateral public.workshop_open_periods_internal(p_tenant_id, clock.today - 45, clock.today + 9) period
     group by 1, 2
  ), usual as materialized (
    select people.employee_id, d.dow, count(past.day) as asked, count(marks.day) as came_days,
           percentile_disc(0.5) within group (order by marks.came) as came, percentile_disc(0.5) within group (order by marks.went) as went
      from people
      cross join generate_series(0, 6) d(dow)
      cross join clock
      left join lateral (
        select o.day from open_days o
         where o.dow = d.dow and o.day < clock.today and o.day >= (select min(m.day) from marks m where m.employee_id = people.employee_id)
         order by o.day desc limit 6) past on true
      left join marks on marks.employee_id = people.employee_id and marks.day = past.day
     group by 1, 2
  ), ahead as materialized (
    select people.employee_id, o.day, o.closes_at,
           case when usual.came_days > 0 then (o.day + usual.came) at time zone clock.z else o.opens_at end as starts_at,
           case when usual.came_days > 0 then (o.day + usual.went) at time zone clock.z else o.closes_at end as ends_at
      from people cross join clock
      join open_days o on o.day >= clock.today
      left join usual on usual.employee_id = people.employee_id and usual.dow = o.dow
     where case when exists (select 1 from marks m where m.employee_id = people.employee_id) then usual.came_days * 2 >= usual.asked and usual.came_days > 0
                -- Alguien nuevo que todavía no marca: se le espera cuando abre.
                else people.hire_date >= clock.today - 30 and o.day >= people.hire_date end
       and not exists (select 1 from marks m where m.employee_id = people.employee_id and m.day = o.day)
       and not exists (select 1 from public.leave_requests l where l.employee_id = people.employee_id and l.status::text = 'approved'
                         and o.day between l.start_date and l.end_date)
       and not exists (select 1 from public.medical_leaves l where l.employee_id = people.employee_id and l.status is distinct from 'rejected'
                         and o.day between l.start_date and l.end_date)
  ), rounded as materialized (
    -- 19:06 es la hora de cierre; 10:52, un cuarto para las once.
    select ahead.employee_id, ahead.day, date_bin('15 minutes', ahead.starts_at + interval '450 seconds', timestamptz '2026-01-01 00:00+00') as starts_at,
           case when abs(extract(epoch from ahead.ends_at - ahead.closes_at)) <= 900 then ahead.closes_at
                else date_bin('15 minutes', ahead.ends_at + interval '450 seconds', timestamptz '2026-01-01 00:00+00') end as ends_at,
           row_number() over (partition by ahead.employee_id order by ahead.day) as n
      from ahead where ahead.ends_at > p_now + interval '30 minutes'
  ), present as materialized (
    select people.*, marks.inside_since, marks.inside_since is not null as here,
           case when marks.inside_since is null then null
                when leaves.at > p_now + interval '5 minutes' then leaves.at
                when today_open.closes_at > p_now then today_open.closes_at end as until,
           next_day.starts_at as next_at, next_day.day as next_day, known.marked,
           not known.marked and coalesce(people.hire_date < clock.today - 30, true) as remote
      from people cross join clock
      cross join lateral (select exists (select 1 from marks m where m.employee_id = people.employee_id) as marked) known
      left join marks on marks.employee_id = people.employee_id and marks.day = clock.today and marks.inside_since is not null
      left join open_days today_open on today_open.day = clock.today
      left join usual on usual.employee_id = people.employee_id and usual.dow = extract(dow from clock.today)::integer and usual.came_days > 0
      left join lateral (
        select case when abs(extract(epoch from (clock.today + usual.went) at time zone clock.z - today_open.closes_at)) <= 900 then today_open.closes_at
                    else date_bin('15 minutes', ((clock.today + usual.went) at time zone clock.z) + interval '450 seconds', timestamptz '2026-01-01 00:00+00') end as at) leaves on true
      left join rounded next_day on next_day.employee_id = people.employee_id and next_day.n = 1
  ), free as materialized (
    -- Desde cuándo podría tomar algo: ahora, si le queda al menos una hora; si no, cuando vuelva.
    select present.*, case when present.here and present.until >= p_now + interval '1 hour' then p_now else present.next_at end as free_at,
           case when present.here and present.until >= p_now + interval '1 hour' then clock.today else present.next_day end as free_day
      from present cross join clock
  )
  select jsonb_build_object('day', (select clock.today from clock), 'people', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'employee_id', free.employee_id, 'user_id', free.user_id, 'name', free.name,
           'me', nullif(free.user_id = p_actor, false), 'mechanic', nullif(free.role = 'mechanic', false),
           'here', free.here, 'since', free.inside_since, 'until', free.until, 'remote', nullif(free.remote, false),
           'day', case when free.remote then clock.today else free.free_day end,
           'days', (select jsonb_agg(jsonb_build_object('day', r.day, 'from', r.starts_at, 'until', r.ends_at) order by r.day)
                      from rounded r where r.employee_id = free.employee_id and r.n <= 3),
           'cannot', (select jsonb_agg(k.kind order by k.kind) from unnest(array['stock_buy', 'web_transfer', 'cash_count', 'freight_pay', 'owner']) k(kind)
                       where not public.agent_today_kind_reaches_internal(free.role, free.permissions, k.kind)),
           -- A quién le tocaría lo que deje. Si vuelve antes que los demás, a nadie: sigue siendo quien está.
           'next', (select jsonb_build_object('employee_id', other.employee_id, 'day', other.free_day)
                      from free other
                     where other.employee_id <> free.employee_id and not other.remote and other.free_at is not null
                       and (free.next_at is null or other.free_day < free.next_day or other.free_at + interval '90 minutes' <= free.next_at)
                     order by other.free_day, other.marked desc, other.free_at, other.role = 'mechanic' desc, other.name limit 1),
           -- Lo que ya recibió para hoy y cuánto le queda.
           'given', (select case when count(*) > 0 then jsonb_build_object('all', count(*), 'open', count(*) filter (where a.ended_at is null)) end
                       from public.agent_today_assignments a
                      where a.tenant_id = p_tenant_id and a.employee_id = free.employee_id and a.for_day = clock.today
                        and coalesce(a.outcome, '') not in ('undone', 'released', 'replaced')))) order by free.here desc, free.remote, free.free_at nulls last, free.name), '[]'::jsonb))
    from free cross join clock
$$;

-- 6. Repartir y arrepentirse ------------------------------------------------------------------------------------

-- Una persona, varias cosas, de una vez. Cada una se revisa por separado: lo que ya se hizo, lo que otro repartió
-- mientras tanto o lo que esa persona no puede abrir queda donde estaba y se dice. Nunca se pisa en silencio.
create function public.agent_today_assign_v1(
  p_handoff uuid, p_employee uuid, p_day date, p_items jsonb,
  p_from uuid default null, p_source text default 'sheet', p_opened_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_today date;
  v_person record;
  v_from uuid;
  v_done record;
  v_item jsonb;
  v_seen public.agent_today_items;
  v_open public.agent_today_assignments;
  v_subject text;
  v_work text;
  v_note text;
  v_reason text;
  v_id uuid;
  v_left jsonb := '[]'::jsonb;
  v_skipped jsonb := '[]'::jsonb;
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  if public.today_handoff_mode_internal(v_tenant) <> 'on' then
    raise exception 'today_handoff_off' using errcode = '55000';
  end if;
  v_today := public.tenant_business_date(v_tenant, v_now);
  if p_handoff is null or p_employee is null or p_day is null or p_day not between v_today and v_today + 14
     or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 80 then
    raise exception 'today_handoff_bad' using errcode = '22023';
  end if;
  select worker.id, split_part(btrim(worker.first_name), ' ', 1) as name, profile.user_id, profile.role, profile.permissions into v_person
    from public.employees worker
    join public.user_profiles profile on profile.employee_id = worker.id and profile.tenant_id = v_tenant and profile.is_active is true
   where worker.id = p_employee and worker.tenant_id = v_tenant and worker.status = 'active'
   order by profile.created_at limit 1;
  if v_person.id is null then
    raise exception 'today_handoff_no_account' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('today_handoff:' || v_tenant::text, 0));

  select h.tenant_id, h.skipped into v_done from public.agent_today_handoffs h where h.id = p_handoff;
  if v_done.tenant_id is not null then
    if v_done.tenant_id <> v_tenant then
      raise exception 'agent_today_forbidden' using errcode = '42501';
    end if;
    return jsonb_build_object('handoff', p_handoff, 'to', jsonb_build_object('employee_id', v_person.id, 'user_id', v_person.user_id, 'name', v_person.name),
      'day', p_day, 'skipped', v_done.skipped, 'left', coalesce((select jsonb_agg(jsonb_build_object('key', a.item_key, 'id', a.id) order by a.created_at)
        from public.agent_today_assignments a where a.handoff_id = p_handoff and a.outcome is distinct from 'undone'), '[]'::jsonb));
  end if;

  select worker.id into v_from from public.employees worker
   where worker.tenant_id = v_tenant and worker.status = 'active'
     and worker.id = coalesce(p_from, (select profile.employee_id from public.user_profiles profile
                                        where profile.user_id = v_actor and profile.tenant_id = v_tenant));
  insert into public.agent_today_handoffs (id, tenant_id, to_employee_id, for_day, given_by, from_employee_id, source, opened_at, created_at)
  values (p_handoff, v_tenant, v_person.id, p_day, v_actor, v_from, coalesce(p_source, 'sheet'), p_opened_at, v_now);

  for v_item in select i.value from jsonb_array_elements(p_items) with ordinality i(value, n) order by i.n loop
    v_reason := null;
    v_seen := null;
    v_open := null;
    select i.* into v_seen from public.agent_today_items i
     where i.tenant_id = v_tenant and i.day = v_today and i.item_key = v_item->>'key';
    v_subject := coalesce(nullif(v_item#>>'{thing,subject}', ''), v_seen.snapshot#>>'{thing,subject}');
    v_work := coalesce(nullif(v_item#>>'{thing,work}', ''), v_seen.snapshot#>>'{thing,work}');
    v_note := left(nullif(btrim(v_item->>'note'), ''), 300);
    if v_seen.item_key is null or v_seen.gone_at is not null or v_subject is null or v_work is null then
      v_reason := 'gone';
    elsif not public.agent_today_kind_reaches_internal(v_person.role, v_person.permissions, v_seen.kind)
       or (v_seen.audience = 'owner' and not public.agent_today_kind_reaches_internal(v_person.role, v_person.permissions, 'owner')) then
      v_reason := 'no_access';
    elsif v_seen.kind = 'task' and not exists (
        select 1 from public.smart_tasks task where task.tenant_id = v_tenant and 'task:' || task.id = v_subject
           and public.smart_task_visible_to_internal_v1(task.visibility, task.created_by, task.assigned_to, v_person.user_id)) then
      v_reason := 'private';
    else
      select a.* into v_open from public.agent_today_assignments a
       where a.tenant_id = v_tenant and a.subject = v_subject and a.work = v_work and a.ended_at is null;
      if v_open.id is not null and v_open.employee_id = v_person.id and v_open.for_day = p_day then
        if v_note is not null and v_note is distinct from v_open.note then
          update public.agent_today_assignments a set note = v_note where a.id = v_open.id;
        end if;
        v_left := v_left || jsonb_build_object('key', v_item->>'key', 'id', v_open.id);
        continue;
      elsif v_open.id is not null and v_open.for_day >= v_today and v_open.id::text is distinct from v_item->>'was' then
        v_reason := 'taken';
      end if;
    end if;
    if v_reason is not null then
      v_skipped := v_skipped || jsonb_strip_nulls(jsonb_build_object('key', v_item->>'key', 'reason', v_reason,
        'name', case when v_reason = 'taken' then (select split_part(btrim(worker.first_name), ' ', 1) from public.employees worker where worker.id = v_open.employee_id) end));
      continue;
    end if;
    if v_open.id is not null then
      update public.agent_today_assignments a
         set ended_at = v_now, ended_by = v_actor, outcome = case when a.for_day < v_today then 'unfinished' else 'replaced' end
       where a.id = v_open.id;
    end if;
    insert into public.agent_today_assignments (tenant_id, handoff_id, employee_id, for_day, subject, work, item_key, kind, title, note, replaces)
    values (v_tenant, p_handoff, v_person.id, p_day, v_subject, v_work, v_seen.item_key, v_seen.kind,
            coalesce(nullif(v_seen.snapshot->>'title', ''), 'Pendiente'), v_note, v_open.id)
    returning id into v_id;
    v_left := v_left || jsonb_build_object('key', v_item->>'key', 'id', v_id);
  end loop;

  update public.agent_today_handoffs h set skipped = v_skipped where h.id = p_handoff and v_skipped <> '[]'::jsonb;
  return jsonb_build_object('handoff', p_handoff, 'to', jsonb_build_object('employee_id', v_person.id, 'user_id', v_person.user_id, 'name', v_person.name),
    'day', p_day, 'left', v_left, 'skipped', v_skipped);
end;
$$;

-- Con `p_handoff`, se arrepiente del traspaso entero y lo que tenía otra persona vuelve a ella. Con `p_ids`, devuelve
-- esas cosas a la lista de todos.
create function public.agent_today_unassign_v1(p_handoff uuid default null, p_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_now timestamptz := clock_timestamp();
  v_ids uuid[];
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'agent_today_forbidden' using errcode = '42501';
  end if;
  if (p_handoff is null) = (p_ids is null) then
    raise exception 'today_handoff_bad' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('today_handoff:' || v_tenant::text, 0));
  with ended as (
    update public.agent_today_assignments a
       set ended_at = v_now, ended_by = v_actor, outcome = case when p_handoff is not null then 'undone' else 'released' end
     where a.tenant_id = v_tenant and a.ended_at is null and (a.handoff_id = p_handoff or a.id = any (p_ids))
    returning a.id
  )
  select coalesce(array_agg(ended.id), '{}'::uuid[]) into v_ids from ended;
  if p_handoff is not null then
    update public.agent_today_handoffs h set undone_at = v_now where h.id = p_handoff and h.tenant_id = v_tenant and h.undone_at is null;
    update public.agent_today_assignments a
       set ended_at = null, ended_by = null, outcome = null
      from public.agent_today_assignments undone
     where undone.id = any (v_ids) and a.id = undone.replaces and a.tenant_id = v_tenant and a.outcome = 'replaced'
       and a.for_day >= public.tenant_business_date(v_tenant, v_now);
  end if;
  return jsonb_build_object('ended', cardinality(v_ids));
end;
$$;

-- 7. La lectura de siempre ---------------------------------------------------------------------------------------

select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  select coalesce(jsonb_agg(
           case when listed.item->>'kind' in$a$, $b$  -- Qué cosa es, quién la tiene y de quién quedó (20261231080000).
  select public.agent_today_held_internal(p_tenant_id, p_now, coalesce(jsonb_agg(
           case when listed.item->>'kind' in$b$),
  jsonb_build_array($a$             else listed.item end), '[]'::jsonb)$a$, $b$             else listed.item end), '[]'::jsonb))$b$)));

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($a$  v_result jsonb;
begin$a$, $b$  v_result jsonb;
  v_team jsonb;
begin$b$),
  jsonb_build_array($a$             'said', n.data#>>'{said,step}',$a$, $b$             'said', n.data#>>'{said,step}', 'thing', n.data->'thing',$b$),
  jsonb_build_array($a$                    select 1 from public.smart_tasks t
                     where t.tenant_id = v_tenant and 'task:' || t.id = i.item_key and t.status not in ('completed', 'cancelled'))));
    end if;
  end if;$a$, $b$                    select 1 from public.smart_tasks t
                     where t.tenant_id = v_tenant and 'task:' || t.id = i.item_key and t.status not in ('completed', 'cancelled'))));
    end if;
    -- Lo repartido que avanzó, o cuyo turno terminó (20261231080000).
    begin
      perform public.agent_today_settle_held_internal(v_tenant, v_now, v_rows);
    exception when others then
      raise warning 'agent_today_settle_held: % %', sqlstate, sqlerrm;
    end;
  end if;
  -- Quién está, hasta qué hora y a quién le toca lo que deje. Si falla, la lista sale igual.
  if public.today_handoff_mode_internal(v_tenant) = 'on' then
    begin
      v_team := public.agent_today_team_internal(v_tenant, v_actor, v_now);
    exception when others then
      raise warning 'agent_today_team: % %', sqlstate, sqlerrm;
    end;
  end if;$b$),
  -- Lo que sólo ve quien manda, si se lo dejaron a alguien que puede verlo, también le sale a esa persona.
  jsonb_build_array($a$         and (n.audience = 'shop' or v_owner = v_actor or (v_owner is null and (select public.can_manage_tenant_accounting(v_tenant))))
         and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)), '[]'::jsonb),$a$, $b$         and (n.audience = 'shop' or v_owner = v_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = v_actor::text)
              and (select public.can_manage_tenant_accounting(v_tenant))))
         and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)), '[]'::jsonb),$b$),
  jsonb_build_array($a$  return v_result || public.online_transfer_schedule_internal(v_tenant,v_now)$a$, $b$  return v_result || case when v_team is null then '{}'::jsonb else jsonb_build_object('team', v_team) end
      || public.online_transfer_schedule_internal(v_tenant,v_now)$b$)));

-- El orden por peso (20261231002000) mira las mismas filas.
select pg_temp.patch_function('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)', jsonb_build_array(
  jsonb_build_array($a$       and (n.audience = 'shop' or v_owner = p_actor or (v_owner is null and (select public.can_manage_tenant_accounting(p_tenant_id))))$a$,
$b$       and (n.audience = 'shop' or v_owner = p_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = p_actor::text)
            and (select public.can_manage_tenant_accounting(p_tenant_id))))$b$)));

revoke all on function public.today_handoff_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_thing_internal(text, text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_held_internal(uuid, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_settle_held_internal(uuid, timestamptz, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_kind_reaches_internal(text, jsonb, text) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_team_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_assign_v1(uuid, uuid, date, jsonb, uuid, text, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_unassign_v1(uuid, uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.agent_today_assign_v1(uuid, uuid, date, jsonb, uuid, text, timestamptz) to authenticated;
grant execute on function public.agent_today_unassign_v1(uuid, uuid[]) to authenticated;

commit;
