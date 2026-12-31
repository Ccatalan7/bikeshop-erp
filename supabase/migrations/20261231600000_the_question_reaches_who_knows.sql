-- La pregunta del manual le llega a quien sabe, y se puede contestar hablando (R-371).
--
-- Lo que sólo contesta una persona (abrir, cerrar, la boleta, dónde va cada cosa) llevaba dos semanas sin
-- respuesta el 2026-12-30. Salía en «Hoy» sólo con la entrada de «quien enseña» puesta, y en el taller casi
-- todas las entradas se escriben más tarde: en 4 de sus 8 jornadas desde que existen las preguntas la escribió
-- recién al irse, y la pregunta estuvo entre 0 y 9 minutos a la vista. Al dueño, que no es quien sabe, le salía
-- siempre.
--
-- 1. A QUIÉN. A quien trabaja en el local con su cuenta hace rato: cinco días marcados en los últimos noventa,
--    tenga o no puesta la entrada de hoy. Una persona nueva entra sola a su segunda semana, cuando ya lo hizo.
--    Donde nadie marca, a quien manda.
--
-- 2. CUÁNDO. La de abrir, en la mañana; la de cerrar, al cierre: recién hecho se cuenta sin pensarlo. Fuera de
--    su rato van después de las demás. «Otra» no la trae de vuelta el mismo día.
--
-- 3. HABLANDO. `spoken_text_begin_v1` autoriza una grabación de quien trabaja en el taller y la función
--    `spoken-text` la escribe. El texto vuelve a la pantalla y la persona lo guarda donde lo iba a escribir.
--    Aquí queda cuánto duró y cómo salió, nunca lo que se dijo.
--
-- 4. ENTERA. Hablando se dice más de lo que cabía: una regla llegaba a 1.600 letras y lo demás se perdía al
--    guardarla sin que nadie lo supiera; ahora son 4.000, lo mismo que la respuesta. Y el asistente leía sólo
--    las ocho primeras líneas de cada regla: a tres de las 167 les faltaba el final («Cuál va en cada freno»
--    tiene trece). Las líneas van juntas en los ocho textos que él acepta. Esto no lleva interruptor.
--
-- Interruptores, sin fila apagados: `company_settings.shop_manual_asks` = shop (a quién y cuándo) y
-- `company_settings.spoken_text_mode` = on (hablar; necesita la función desplegada). Una app anterior sigue
-- igual: no conoce `short` ni `speak`.
--
-- Contrato: docs/architecture/hoy-cada-fila.md, «El manual».
-- Prueba: supabase/tests/the_question_reaches_who_knows.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231600000_the_question_reaches_who_knows.sql

begin;

set local lock_timeout = '3s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('shop_manual_next_internal', '71d6cac768386a7b9ec07d2108295e08'),
      ('shop_manual_pending_internal', 'f671930fa1860041907edd5a0cc639db'),
      ('shop_manual_teacher_in_internal', '274878f9ecf4f2c72608a201e688cb3a'),
      ('answer_shop_manual_question_v1', 'ceb8f440ed0112a30e5af43b6803cd55'),
      ('assistant_search_shop_manual_v1', '4c798cff8b3bc993b7f0973e95395bb4')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception '% cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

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

-- 1. A quién ------------------------------------------------------------------------------------------------
create function public.shop_regular_internal(p_tenant_id uuid, p_user_id uuid, p_now timestamptz, p_days integer default 1)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- Trabaja en el local con su cuenta: marcó al menos tantos días distintos en los últimos noventa.
  with zone as materialized (
    select public.workshop_time_zone_internal(p_tenant_id) as z
  )
  select count(distinct (shift.check_in at time zone zone.z)::date) >= p_days
    from zone
    join public.user_profiles person on person.tenant_id = p_tenant_id and person.user_id = p_user_id and person.is_active
    join public.attendances shift on shift.tenant_id = p_tenant_id and shift.employee_id = person.employee_id
   where shift.check_in > p_now - interval '90 days' and shift.check_in <= p_now
$function$;

create or replace function public.shop_manual_teacher_in_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select case when exists (select 1 from public.company_settings s
                            where s.tenant_id = p_tenant_id and s.key = 'shop_manual_asks' and lower(btrim(s.value)) = 'shop')
    then public.shop_regular_internal(p_tenant_id, p_actor, p_now, 5)
         -- Donde nadie marca, sólo puede contestar quien manda.
         or coalesce(p_actor = public.agent_today_owner_internal(p_tenant_id), false)
            and not exists (select 1 from public.user_profiles person
                             where person.tenant_id = p_tenant_id and person.is_active
                               and public.shop_regular_internal(p_tenant_id, person.user_id, p_now, 5))
    else p_actor is not distinct from coalesce(public.agent_today_owner_internal(p_tenant_id), '00000000-0000-0000-0000-000000000000'::uuid)
      or not exists (select 1 from public.company_settings s
                      where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher' and btrim(s.value) <> '')
      or exists (
        select 1
          from public.company_settings s
          join public.attendances a on a.tenant_id = p_tenant_id and a.employee_id::text = btrim(s.value)
         where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher'
           and a.check_out is null and a.check_in > p_now - interval '16 hours') end
$function$;

-- 2. Cuándo -------------------------------------------------------------------------------------------------
alter table public.shop_manual_questions
  add column moment text,
  add constraint shop_manual_questions_moment check (moment in ('opening', 'closing'));
comment on column public.shop_manual_questions.moment is
  'El rato del día en que se acaba de hacer: opening, closing. Nulo: a cualquier hora (20261231600000).';

create function public.spoken_text_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select exists (select 1 from public.company_settings s
                  where s.tenant_id = p_tenant_id and s.key = 'spoken_text_mode' and lower(btrim(s.value)) = 'on')
$function$;

drop function public.shop_manual_pending_internal(uuid, date);
create function public.shop_manual_pending_internal(p_tenant_id uuid, p_today date, p_moment text)
returns table(kind text, id uuid, area text, title text, body text, why text, note text, short text, n bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select 'question'::text, q.id, q.area, q.question, q.context, null::text, null::text, q.title,
         row_number() over (order by q.asked_on is not distinct from p_today,
                                     case when q.moment = p_moment then 0 when q.moment is null then 1 else 2 end,
                                     case when q.asked_on > p_today - 7 then q.asked_on end nulls first, q.priority desc, q.created_at, q.id)
    from public.shop_manual_questions q
   where q.tenant_id = p_tenant_id and q.answered_at is null and q.dropped_at is null
$function$;

create or replace function public.shop_manual_next_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table(day date, left_today integer, ask jsonb)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with today as (
    select t.d, t.d::timestamp at time zone public.workshop_time_zone_internal(p_tenant_id) as since
      from (select public.tenant_business_date(p_tenant_id, p_now) as d) t
  ), decided as (
    select (select count(*) from public.shop_manual_entries e
             where e.tenant_id = p_tenant_id and e.source_kind in ('records', 'research') and e.fact_key is null
               and ((e.reviewed_by = p_actor and e.reviewed_at >= today.since) or (e.retired_by = p_actor and e.retired_at >= today.since)))
         + (select count(*) from public.shop_manual_questions q
             where q.tenant_id = p_tenant_id
               and ((q.answered_by = p_actor and q.answered_at >= today.since) or (q.dropped_by = p_actor and q.dropped_at >= today.since))) as n
      from today
  ), hours as (
    -- Recién abierto, o a punto de cerrar y un rato después.
    select case when p_now between min(open.opens_at) - interval '30 minutes' and min(open.opens_at) + interval '2 hours' then 'opening'
                when p_now between max(open.closes_at) - interval '75 minutes' and max(open.closes_at) + interval '2 hours' then 'closing' end as moment
      from today cross join lateral public.workshop_open_periods_internal(p_tenant_id, today.d, today.d) open
  )
  select today.d, (least(3 - decided.n, next.total))::integer,
         jsonb_strip_nulls(jsonb_build_object('kind', next.kind, 'id', next.id, 'area', next.area, 'title', next.title, 'short', next.short,
           'body', next.body, 'why', next.why, 'note', next.note, 'done', decided.n, 'total', next.total,
           'speak', case when public.spoken_text_on_internal(p_tenant_id) then true end))
    from today cross join decided cross join hours
    join lateral (select p.*, count(*) over () as total
                    from public.shop_manual_pending_internal(p_tenant_id, today.d, hours.moment) p order by p.n limit 1) next on true
   where decided.n < 3 and public.shop_manual_teacher_in_internal(p_tenant_id, p_actor, p_now)
$function$;

-- La pantalla del manual también deja hablar.
select pg_temp.patch_function('public.shop_manual_v1(text, text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  return jsonb_build_object($a$,
    $b$  return case when public.spoken_text_on_internal(v_tenant) then '{"speak": true}'::jsonb else '{}'::jsonb end || jsonb_build_object($b$)));

-- 3. Hablando -----------------------------------------------------------------------------------------------
create table public.spoken_texts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  place text not null check (place ~ '^[a-z_]{2,40}$'),
  asked_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  seconds numeric check (seconds >= 0),
  outcome text check (outcome ~ '^[a-z0-9_]{2,60}$')
);
create index spoken_texts_day on public.spoken_texts (tenant_id, asked_at desc);
create index spoken_texts_user on public.spoken_texts (user_id);
comment on table public.spoken_texts is
  'Cada vez que alguien habló en vez de escribir: dónde, cuánto duró y cómo salió. Ni el audio ni el texto (20261231600000).';
alter table public.spoken_texts enable row level security;
revoke all on table public.spoken_texts from public, anon, authenticated, service_role;

create function public.spoken_text_begin_v1(p_place text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_id uuid;
begin
  if v_tenant is null or auth.uid() is null or public.messaging_is_staff_in_tenant(v_tenant) is not true then
    raise exception 'spoken_text_forbidden' using errcode = '42501';
  end if;
  if not public.spoken_text_on_internal(v_tenant) then
    return jsonb_build_object('error', 'off');
  end if;
  -- Un tope para una app que se quede pidiendo: el taller entero no pasa de unas pocas al día.
  if (select count(*) from public.spoken_texts s where s.tenant_id = v_tenant and s.asked_at > clock_timestamp() - interval '24 hours') >= 120 then
    return jsonb_build_object('error', 'too_many');
  end if;
  insert into public.spoken_texts (tenant_id, user_id, place) values (v_tenant, auth.uid(), p_place) returning id into v_id;
  return jsonb_build_object('id', v_id);
end;
$function$;

create function public.spoken_text_finish_v1(p_id uuid, p_outcome text, p_seconds numeric default null)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'spoken_text_service_only' using errcode = '42501';
  end if;
  update public.spoken_texts s
     set finished_at = clock_timestamp(), outcome = p_outcome, seconds = p_seconds
   where s.id = p_id and s.finished_at is null;
end;
$function$;

-- 4. Entera -------------------------------------------------------------------------------------------------
alter table public.shop_manual_entries
  drop constraint shop_manual_entries_body,
  add constraint shop_manual_entries_body check (length(btrim(body)) between 4 and 4000);

select pg_temp.patch_function('public.answer_shop_manual_question_v1(uuid, text)'::regprocedure, jsonb_build_array(
  jsonb_build_array('left(v_answer, 1600)', 'left(v_answer, 4000)')));

create function public.shop_manual_body_parts_internal(p_body text)
returns text[]
language plpgsql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
declare
  -- Lo que acepta `search_shop_manual` en tool_executor.ts: ocho textos de 512 bytes.
  v_most constant integer := 8;
  v_bytes constant integer := 500;
  v_lines text[] := array(select btrim(l.line) from regexp_split_to_table(p_body, E'\n+') with ordinality l(line, n) where btrim(l.line) <> '' order by l.n);
  v_parts text[] := '{}';
  v_part text := '';
  v_line text;
  v_piece text;
begin
  if cardinality(v_lines) <= v_most and not exists (select 1 from unnest(v_lines) l where octet_length(l) > v_bytes) then
    return v_lines;
  end if;
  foreach v_line in array v_lines loop
    -- Una línea que no cabe sola se parte en la última palabra que alcanza.
    while octet_length(v_line) > v_bytes loop
      if v_part <> '' then
        v_parts := v_parts || v_part;
        v_part := '';
      end if;
      v_piece := public.assistant_truncate_utf8_internal_v1(v_line, v_bytes);
      v_piece := coalesce(nullif(regexp_replace(v_piece, '\s+\S*$', ''), ''), v_piece);
      v_parts := v_parts || btrim(v_piece);
      v_line := btrim(substr(v_line, length(v_piece) + 1));
    end loop;
    if v_part = '' then
      v_part := v_line;
    elsif octet_length(v_part) + 1 + octet_length(v_line) <= v_bytes then
      v_part := v_part || E'\n' || v_line;
    else
      v_parts := v_parts || v_part;
      v_part := v_line;
    end if;
  end loop;
  if v_part <> '' then
    v_parts := v_parts || v_part;
  end if;
  return v_parts[1:v_most];
end;
$function$;

select pg_temp.patch_function('public.assistant_search_shop_manual_v1(text, integer)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$array(
             select public.assistant_truncate_utf8_internal_v1(btrim(line), 500)
               from regexp_split_to_table((e).body, E'\\n+') line where btrim(line) <> '' limit 8),$a$,
    $b$public.shop_manual_body_parts_internal((e).body),$b$)));

-- Recuperar un trabajo no la toca: no es de ningún trabajo.
select pg_temp.patch_function('public.workshop_backup_policy_internal()'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'app_files', 'app_installations', 'app_versions_seen',$a$, $b$'app_files', 'app_installations', 'app_versions_seen', 'spoken_texts',$b$)));

revoke all on function public.shop_regular_internal(uuid, uuid, timestamptz, integer),
  public.shop_manual_teacher_in_internal(uuid, uuid, timestamptz),
  public.shop_manual_pending_internal(uuid, date, text),
  public.shop_manual_next_internal(uuid, uuid, timestamptz),
  public.shop_manual_body_parts_internal(text),
  public.spoken_text_on_internal(uuid),
  public.spoken_text_begin_v1(text),
  public.spoken_text_finish_v1(uuid, text, numeric)
  from public, anon, authenticated, service_role;
grant execute on function public.spoken_text_begin_v1(text) to authenticated;
grant execute on function public.spoken_text_finish_v1(uuid, text, numeric) to service_role;

commit;
