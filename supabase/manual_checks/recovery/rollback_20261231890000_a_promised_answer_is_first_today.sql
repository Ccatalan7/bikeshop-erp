-- Vuelta atrás de 20261231890000: lo prometido que sale aparte del trabajo vuelve a «Con calma». No toca datos.
begin;
set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

select pg_temp.patch_function('public.agent_today_work_internal(uuid,uuid,timestamptz)', jsonb_build_array(
  jsonb_build_array($a$case when asks.complaint or owed.since is not null then 'first' else 'calm' end, 'shop',
         case when owed.since is not null then 8 when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object(
           -- Lo que se le prometió, y desde cuándo espera.
           'owed', case when owed.since is not null then jsonb_build_object('at', owed.since) end,$a$,
                    $b$case when asks.complaint then 'first' else 'calm' end, 'shop',
         case when asks.complaint then 9 else 10 end::numeric, asks.created_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object($b$),
  jsonb_build_array($a$
    left join lateral (
      select coalesce(question.since, c.asked_at) as since from chats c
        left join lateral public.agent_today_asked_internal(p_tenant_id, c.conversation_id, c.answered_sequence, p_now) question on true
       where c.conversation_id = asks.conversation_id and c.waits_answer and c.promised
         and asks.closes_with = 'reply' and not asks.complaint limit 1) owed on true$a$, '')));

select pg_temp.patch_function('public.agent_today_points_internal(text,text,text,numeric,jsonb,timestamptz,jsonb)', jsonb_build_array(
  jsonb_build_array($a$  elsif p_kind = 'ask' and p_data ? 'owed' then
    v_at := (p_data#>>'{owed,at}')::timestamptz;
    v_hours := greatest(0, extract(epoch from p_now - v_at) / 3600);
    v_why := v_why || jsonb_build_object('c', 'waits', 'p', round(35 + least(20, 2 * v_hours), 1), 'at', v_at)
                   || jsonb_build_object('c', 'promised', 'p', 10);
$a$, '')));

commit;
