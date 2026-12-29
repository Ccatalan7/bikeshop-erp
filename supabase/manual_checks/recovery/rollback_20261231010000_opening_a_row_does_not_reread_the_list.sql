-- Vuelta atrás de 20261231010000: la lista vuelve a buscar fila por fila quién la tiene y se va la pregunta corta.
-- La app que la usa sigue bien: si no contesta, relee la lista.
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

select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$  with busy as materialized (
    select public.agent_today_doing_internal(p_tenant_id, p_actor, p_now) as who
  ), listed as materialized ($b$, $a$  with listed as materialized ($a$),
  jsonb_build_array($b$             || case when busy.who ? (l.item->>'item_key') then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb)
                  || jsonb_build_object('doing', busy.who->(l.item->>'item_key'))) else '{}'::jsonb end as item$b$, $a$             || case when busy.at is not null then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || jsonb_build_object('doing', jsonb_strip_nulls(
                  jsonb_build_object('user_id', busy.actor, 'name', public.agent_today_person_internal(p_tenant_id, busy.actor, p_now), 'since', busy.at))))
                else '{}'::jsonb end as item$a$),
  jsonb_build_array($b$      cross join busy$b$, $a$      left join lateral (
        -- Desde cuándo: el primero de sus toques seguidos.
        select last.actor, (select min(first.created_at) from public.agent_today_marks first
                             where first.tenant_id = p_tenant_id and first.item_key = l.item->>'item_key' and first.actor = last.actor
                               and first.created_at > last.created_at - interval '15 minutes') as at
          from (select m.actor, m.decision, m.created_at from public.agent_today_marks m
                 where m.tenant_id = p_tenant_id and m.item_key = l.item->>'item_key' and m.created_at between p_now - interval '15 minutes' and p_now
                   and m.actor is distinct from p_actor
                 order by m.created_at desc limit 1) last
         where last.decision in ('acted', 'opened')) busy on true$a$)));

drop function public.agent_today_marks_v1(timestamptz);
drop function public.agent_today_doing_internal(uuid, uuid, timestamptz);

commit;
