-- Vuelta atrás de 20261217233000: las preguntas vuelven a esperar una respuesta escrita desde
-- cero y nada se calcula solo. Las columnas y las entradas ya guardadas se quedan: son del taller.
begin;
set local lock_timeout = '5s';

do $cron$
begin
  if to_regprocedure('cron.unschedule(text)') is not null
     and exists (select 1 from cron.job where jobname = 'vinabike_shop_manual_facts') then
    perform cron.unschedule('vinabike_shop_manual_facts');
  end if;
end;
$cron$;

do $patch$
declare
  v_def text := pg_get_functiondef('public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure);
  v_at integer := position('  -- Cómo se hace aquí, de a una.' in v_def);
begin
  if v_at = 0 then
    return;
  end if;
  execute left(v_def, v_at - 1) || $old$  -- Hasta tres preguntas por día.
  select 'questions:' || today.d, 'questions', 'calm', 'shop', 60::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('count', least(3 - (
           select count(*) from public.shop_manual_questions seen
            where seen.tenant_id = p_tenant_id and seen.asked_on = today.d
              and (seen.answered_at is not null or seen.dropped_at is not null)), count(*)))
    from public.shop_manual_questions question
   cross join (select public.tenant_business_date(p_tenant_id, p_now) as d) today
   where question.tenant_id = p_tenant_id and question.answered_at is null and question.dropped_at is null
   group by today.d
  having (select count(*) from public.shop_manual_questions seen
           where seen.tenant_id = p_tenant_id and seen.asked_on = today.d
             and (seen.answered_at is not null or seen.dropped_at is not null)) < 3
$function$
$old$;
end;
$patch$;

create or replace function public.shop_manual_entry_json_internal(p_entry public.shop_manual_entries)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_entry).id, 'area', (p_entry).area, 'title', (p_entry).title, 'body', (p_entry).body,
    'why', (p_entry).why, 'keywords', to_jsonb((p_entry).keywords), 'source_kind', (p_entry).source_kind,
    'source_note', (p_entry).source_note, 'said_on', (p_entry).said_on,
    'reviewed_at', (p_entry).reviewed_at, 'created_at', (p_entry).created_at))
$function$;

create or replace function public.shop_manual_v1(p_query text default null, p_area text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
begin
  return jsonb_build_object(
    'entries', coalesce((
      select jsonb_agg(public.shop_manual_entry_json_internal(s.entry) order by s.ord)
        from (select f.entry, row_number() over () as ord
                from public.shop_manual_search_internal(v_tenant, p_query, p_area, 500) f) s), '[]'::jsonb),
    'open_questions', (
      select count(*) from public.shop_manual_questions q
       where q.tenant_id = v_tenant and q.answered_at is null and q.dropped_at is null));
end;
$function$;

create or replace function public.answer_shop_manual_question_v1(p_id uuid, p_answer text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_id uuid;
begin
  -- Sin respuesta es «no sé» o «no corresponde»: se descarta y no vuelve.
  update public.shop_manual_questions q
     set answer = nullif(btrim(p_answer), ''),
         answered_at = case when nullif(btrim(p_answer), '') is not null then clock_timestamp() end,
         answered_by = case when nullif(btrim(p_answer), '') is not null then auth.uid() end,
         dropped_at = case when nullif(btrim(p_answer), '') is null then clock_timestamp() end
   where q.id = p_id and q.tenant_id = v_tenant and q.answered_at is null
  returning q.id into v_id;
  if v_id is null then
    raise exception 'shop_manual_question_not_found' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', v_id, 'answered', nullif(btrim(p_answer), '') is not null);
end;
$function$;

create or replace function public.assistant_search_shop_manual_v1(p_query text, p_limit integer default 6)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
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
           'confirmed', (e).reviewed_at is not null or (e).source_kind = 'owner') order by n)
           filter (where n <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from found;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

drop function if exists public.skip_shop_manual_v1(uuid);
drop function if exists public.shop_manual_next_internal(uuid, uuid, timestamptz);
drop function if exists public.shop_manual_pending_internal(uuid, date);
drop function if exists public.shop_manual_teacher_in_internal(uuid, uuid, timestamptz);
drop function if exists public.refresh_shop_manual_facts_all_internal();
drop function if exists public.refresh_shop_manual_facts_internal(uuid, timestamptz);
drop function if exists public.shop_manual_facts_internal(uuid, timestamptz);

notify pgrst, 'reload schema';
commit;
