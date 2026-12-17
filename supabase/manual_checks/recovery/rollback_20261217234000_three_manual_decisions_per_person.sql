-- Vuelta atrás de 20261217234000: el tope de tres vuelve a contar lo que decide cualquiera, y
-- descartar una pregunta no se deshace. Las columnas `dropped_by` y `operation_key` se quedan.
begin;
set local lock_timeout = '5s';

create or replace function public.shop_manual_pending_internal(p_tenant_id uuid, p_today date)
returns table (kind text, id uuid, area text, title text, body text, why text, note text, n bigint)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select w.kind, w.id, w.area, w.title, w.body, w.why, w.note,
         row_number() over (order by w.asked_on is not distinct from p_today, w.priority desc, w.created_at, w.id)
    from (select 'entry'::text as kind, e.id, e.area, e.title, e.body, e.why, e.source_note as note, e.asked_on, e.priority, e.created_at
            from public.shop_manual_entries e
           where e.tenant_id = p_tenant_id and e.retired_at is null and e.reviewed_at is null
             and e.fact_key is null and e.source_kind in ('records', 'research')
          union all
          select 'question', q.id, q.area, q.question, q.context, null, null, q.asked_on, q.priority, q.created_at
            from public.shop_manual_questions q
           where q.tenant_id = p_tenant_id and q.answered_at is null and q.dropped_at is null) w
$function$;

create or replace function public.shop_manual_next_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (day date, left_today integer, ask jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with today as (
    select public.tenant_business_date(p_tenant_id, p_now) as d, public.workshop_time_zone_internal(p_tenant_id) as z
  ), decided as (
    select (select count(*) from public.shop_manual_entries e
             where e.tenant_id = p_tenant_id and e.source_kind in ('records', 'research') and e.fact_key is null
               and greatest(e.reviewed_at, e.retired_at) >= today.d::timestamp at time zone today.z)
         + (select count(*) from public.shop_manual_questions q
             where q.tenant_id = p_tenant_id and greatest(q.answered_at, q.dropped_at) >= today.d::timestamp at time zone today.z) as n
      from today
  )
  select today.d, (least(3 - decided.n, next.total))::integer,
         jsonb_strip_nulls(jsonb_build_object('kind', next.kind, 'id', next.id, 'area', next.area, 'title', next.title,
           'body', next.body, 'why', next.why, 'note', next.note, 'done', decided.n, 'total', next.total))
    from today cross join decided
    join lateral (select p.*, count(*) over () as total from public.shop_manual_pending_internal(p_tenant_id, today.d) p order by p.n limit 1) next on true
   where decided.n < 3 and public.shop_manual_teacher_in_internal(p_tenant_id, p_actor, p_now)
$function$;

create or replace function public.answer_shop_manual_question_v1(p_id uuid, p_answer text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_answer text := nullif(btrim(p_answer), '');
  v_question public.shop_manual_questions%rowtype;
  v_entry uuid;
begin
  -- Sin respuesta es «no sé» o «no corresponde»: se descarta y no vuelve.
  update public.shop_manual_questions q
     set answer = v_answer,
         answered_at = case when v_answer is not null then clock_timestamp() end,
         answered_by = case when v_answer is not null then auth.uid() end,
         dropped_at = case when v_answer is null then clock_timestamp() end
   where q.id = p_id and q.tenant_id = v_tenant and q.answered_at is null
  returning q.* into v_question;
  if v_question.id is null then
    raise exception 'shop_manual_question_not_found' using errcode = 'P0002';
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

drop function if exists public.save_shop_manual_entry_v1(jsonb, uuid, text);
create or replace function public.save_shop_manual_entry_v1(p_entry jsonb, p_replaces uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.shop_manual_tenant_internal();
  v_old public.shop_manual_entries%rowtype;
  v_new public.shop_manual_entries%rowtype;
begin
  if jsonb_typeof(p_entry) is distinct from 'object' then
    raise exception 'shop_manual_bad_entry' using errcode = '22023';
  end if;
  if p_replaces is not null then
    update public.shop_manual_entries e
       set retired_at = clock_timestamp(), retired_by = auth.uid()
     where e.id = p_replaces and e.tenant_id = v_tenant and e.retired_at is null
    returning e.* into v_old;
    if v_old.id is null then
      raise exception 'shop_manual_entry_not_found' using errcode = 'P0002';
    end if;
  end if;
  insert into public.shop_manual_entries (
    tenant_id, area, title, body, why, keywords, source_kind, source_note, said_on,
    reviewed_at, reviewed_by, supersedes, created_by)
  values (
    v_tenant,
    coalesce(nullif(btrim(p_entry->>'area'), ''), v_old.area),
    coalesce(nullif(btrim(p_entry->>'title'), ''), v_old.title),
    coalesce(nullif(btrim(p_entry->>'body'), ''), v_old.body),
    case when p_entry ? 'why' then nullif(btrim(p_entry->>'why'), '') else v_old.why end,
    case when jsonb_typeof(p_entry->'keywords') = 'array'
         then array(select btrim(k) from jsonb_array_elements_text(p_entry->'keywords') k where btrim(k) <> '')
         else coalesce(v_old.keywords, '{}') end,
    'team', nullif(btrim(p_entry->>'source_note'), ''),
    public.tenant_business_date(v_tenant),
    clock_timestamp(), auth.uid(), v_old.id, auth.uid())
  returning * into v_new;
  return public.shop_manual_entry_json_internal(v_new);
end;
$function$;
revoke all on function public.save_shop_manual_entry_v1(jsonb, uuid) from public, anon, authenticated, service_role;
grant execute on function public.save_shop_manual_entry_v1(jsonb, uuid) to authenticated;

drop function if exists public.reopen_shop_manual_question_v1(uuid);

notify pgrst, 'reload schema';
commit;
