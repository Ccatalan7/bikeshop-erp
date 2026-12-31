-- Vuelve a preguntar sólo con la entrada de «quien enseña» puesta, y a escribir la respuesta (20261231600000).
-- Las funciones son las de antes, copiadas de producción el 2026-12-31. Lo contestado no se toca.
begin;
set local lock_timeout = '3s';

drop function if exists public.shop_manual_pending_internal(uuid, date, text);
CREATE OR REPLACE FUNCTION public.shop_manual_pending_internal(p_tenant_id uuid, p_today date)
 RETURNS TABLE(kind text, id uuid, area text, title text, body text, why text, note text, n bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select 'question'::text, q.id, q.area, q.question, q.context, null::text, null::text,
         row_number() over (order by case when q.asked_on > p_today - 7 then q.asked_on end nulls first, q.priority desc, q.created_at, q.id)
    from public.shop_manual_questions q
   where q.tenant_id = p_tenant_id and q.answered_at is null and q.dropped_at is null
$function$;

CREATE OR REPLACE FUNCTION public.shop_manual_next_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS TABLE(day date, left_today integer, ask jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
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
  )
  select today.d, (least(3 - decided.n, next.total))::integer,
         jsonb_strip_nulls(jsonb_build_object('kind', next.kind, 'id', next.id, 'area', next.area, 'title', next.title,
           'body', next.body, 'why', next.why, 'note', next.note, 'done', decided.n, 'total', next.total))
    from today cross join decided
    join lateral (select p.*, count(*) over () as total from public.shop_manual_pending_internal(p_tenant_id, today.d) p order by p.n limit 1) next on true
   where decided.n < 3 and public.shop_manual_teacher_in_internal(p_tenant_id, p_actor, p_now)
$function$;

CREATE OR REPLACE FUNCTION public.shop_manual_teacher_in_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select p_actor is not distinct from coalesce(public.agent_today_owner_internal(p_tenant_id), '00000000-0000-0000-0000-000000000000'::uuid)
      or not exists (select 1 from public.company_settings s
                      where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher' and btrim(s.value) <> '')
      or exists (
        select 1
          from public.company_settings s
          join public.attendances a on a.tenant_id = p_tenant_id and a.employee_id::text = btrim(s.value)
         where s.tenant_id = p_tenant_id and s.key = 'shop_manual_teacher'
           and a.check_out is null and a.check_in > p_now - interval '16 hours')
$function$;

-- El tope de 4.000 letras se queda: una regla larga ya guardada no cabría en el de antes.
CREATE OR REPLACE FUNCTION public.assistant_search_shop_manual_v1(p_query text, p_limit integer DEFAULT 6)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_tenant uuid;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_query is null or btrim(p_query) = '' or octet_length(p_query) > 240
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  with found as (
    select f.entry as e, row_number() over () as n
      from public.shop_manual_search_internal(v_tenant, p_query, null, 50) f
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'entityId', (e).id,
           'area', (e).area,
           'title', public.assistant_truncate_utf8_internal_v1((e).title, 200),
           'body', array(
             select public.assistant_truncate_utf8_internal_v1(btrim(line), 500)
               from regexp_split_to_table((e).body, E'\\n+') line where btrim(line) <> '' limit 8),
           'why', nullif(public.assistant_truncate_utf8_internal_v1(coalesce((e).why, ''), 500), ''),
           'saidBy', case (e).source_kind when 'owner' then 'el dueño' when 'team' then 'el equipo del taller'
                                          when 'records' then 'los registros del ERP' else 'una fuente de afuera' end,
           'saidOn', (e).said_on::text,
           'confirmed', (e).reviewed_at is not null or (e).source_kind = 'owner' or (e).fact_key is not null) order by n)
           filter (where n <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from found;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

CREATE OR REPLACE FUNCTION public.answer_shop_manual_question_v1(p_id uuid, p_answer text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_answer text := nullif(btrim(p_answer), '');
  v_question public.shop_manual_questions%rowtype;
  v_entry uuid;
begin
  -- Sin respuesta se descarta y no vuelve sola.
  update public.shop_manual_questions q
     set answer = v_answer,
         answered_at = case when v_answer is not null then clock_timestamp() end,
         answered_by = case when v_answer is not null then auth.uid() end,
         dropped_at = case when v_answer is null then clock_timestamp() end,
         dropped_by = case when v_answer is null then auth.uid() end
   where q.id = p_id and q.tenant_id = v_tenant and q.answered_at is null
  returning q.* into v_question;
  if v_question.id is null then
    -- La misma respuesta de la misma persona, mandada otra vez: ya quedó.
    select q.* into v_question from public.shop_manual_questions q
     where q.id = p_id and q.tenant_id = v_tenant and q.answer = v_answer and q.answered_by = auth.uid();
    if v_question.id is null then
      raise exception 'shop_manual_question_not_found' using errcode = 'P0002';
    end if;
    return jsonb_strip_nulls(jsonb_build_object('id', v_question.id, 'answered', true, 'entry_id', v_question.entry_id));
  end if;
  if v_answer is not null and v_question.title is not null and length(v_answer) >= 4 then
    insert into public.shop_manual_entries (
      tenant_id, area, title, body, source_kind, source_note, said_on, reviewed_at, reviewed_by, created_by)
    values (v_tenant, v_question.area, v_question.title, left(v_answer, 1600), 'team', 'Contestada en el ERP',
            public.tenant_business_date(v_tenant), clock_timestamp(), auth.uid(), auth.uid())
    returning id into v_entry;
    update public.shop_manual_questions q set entry_id = v_entry where q.id = v_question.id and q.tenant_id = v_tenant;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('id', v_question.id, 'answered', v_answer is not null, 'entry_id', v_entry));
end;
$function$;

drop function if exists public.shop_manual_body_parts_internal(text);

do $undo$
declare
  v_manual text := pg_get_functiondef('public.shop_manual_v1(text, text)'::regprocedure);
  v_policy text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(v_manual, $a$case when public.spoken_text_on_internal(v_tenant) then '{"speak": true}'::jsonb else '{}'::jsonb end || $a$, '');
  execute replace(v_policy, ' ''spoken_texts'',', '');
end;
$undo$;

drop function if exists public.spoken_text_begin_v1(text);
drop function if exists public.spoken_text_finish_v1(uuid, text, numeric);
drop function if exists public.spoken_text_on_internal(uuid);
drop function if exists public.shop_regular_internal(uuid, uuid, timestamptz, integer);
drop table if exists public.spoken_texts;
alter table public.shop_manual_questions drop column if exists moment;

revoke all on function public.shop_manual_pending_internal(uuid, date), public.shop_manual_next_internal(uuid, uuid, timestamptz),
  public.shop_manual_teacher_in_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
commit;
