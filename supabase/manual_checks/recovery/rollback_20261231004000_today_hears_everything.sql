-- Vuelta atrás de 20261231004000: las ocho tablas dejan de avisar y «Hoy» no dice quién tiene abierta cada cosa.
-- La app que ya las escucha sigue bien: sin aviso, relee con su reloj.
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

select pg_temp.patch_function('public.agent_today_mark_v1(text, text, text, timestamptz, text)', jsonb_build_array(
  jsonb_build_array($b$p_decision not in ('opened', 'acted', 'done', 'later', 'dismissed', 'back')$b$, $a$p_decision not in ('acted', 'done', 'later', 'dismissed', 'back')$a$)));

select pg_temp.patch_function('public.agent_today_rows_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)
             -- Quién la abrió o la está haciendo (20261231004000). La propia no se dice.
             || case when busy.at is not null then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || jsonb_build_object('doing', jsonb_strip_nulls(
                  jsonb_build_object('user_id', busy.actor, 'name', public.agent_today_person_internal(p_tenant_id, busy.actor, p_now), 'since', busy.at))))
                else '{}'::jsonb end as item$b$, $a$    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end) as item$a$),
  jsonb_build_array($b$and m.decision not in ('acted', 'opened')
           and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
         order by m.created_at desc limit 1) mark on true
      left join lateral (
        -- Desde cuándo: el primero de sus toques seguidos.
        select last.actor, (select min(first.created_at) from public.agent_today_marks first
                             where first.tenant_id = p_tenant_id and first.item_key = l.item->>'item_key' and first.actor = last.actor
                               and first.created_at > last.created_at - interval '15 minutes') as at
          from (select m.actor, m.decision, m.created_at from public.agent_today_marks m
                 where m.tenant_id = p_tenant_id and m.item_key = l.item->>'item_key' and m.created_at between p_now - interval '15 minutes' and p_now
                   and m.actor is distinct from p_actor
                 order by m.created_at desc limit 1) last
         where last.decision in ('acted', 'opened')) busy on true$b$, $a$and m.decision <> 'acted'
           and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
         order by m.created_at desc limit 1) mark on true$a$)));

select pg_temp.patch_function('public.day_close_agenda_internal(uuid, date, timestamptz, jsonb, timestamptz)', jsonb_build_array(
  jsonb_build_array($b$and m.decision not in ('acted', 'opened')$b$, $a$and m.decision <> 'acted'$a$)));

drop trigger table_changes_broadcast_insert on public.agent_today_marks;
drop trigger table_changes_broadcast_insert on public.chat_review_actions;
drop trigger table_changes_broadcast_update on public.chat_review_actions;
drop trigger table_changes_broadcast_insert on public.customer_visits;
drop trigger table_changes_broadcast_update on public.customer_visits;
drop trigger table_changes_broadcast_insert on public.supplier_orders;
drop trigger table_changes_broadcast_update on public.supplier_orders;
drop trigger table_changes_broadcast_insert on public.supply_needs;
drop trigger table_changes_broadcast_update on public.supply_needs;
drop trigger table_changes_broadcast_insert on public.supply_need_links;
drop trigger table_changes_broadcast_update on public.supply_need_links;
drop trigger table_changes_broadcast_insert on public.customer_quotes;
drop trigger table_changes_broadcast_update on public.customer_quotes;
drop trigger table_changes_broadcast_insert on public.stock_counts;

-- Las aperturas anotadas no caben en la regla de antes y no dicen nada que haga falta.
delete from public.agent_today_marks where decision = 'opened';
alter table public.agent_today_marks drop constraint agent_today_marks_decision;
alter table public.agent_today_marks add constraint agent_today_marks_decision
  check (decision in ('acted', 'done', 'later', 'dismissed', 'back'));
drop function public.agent_today_person_internal(uuid, uuid, timestamptz);

commit;
