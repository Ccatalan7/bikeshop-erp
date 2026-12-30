-- Vuelta atrás de 20261231211000: «Después» vuelve a saber sólo de días. Lo que estaba esperando sigue guardado hasta su tope (`until`), que es
-- lo que entienden las versiones instaladas: no se pierde nada.
begin;
set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb) returns void language plpgsql as $$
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
  jsonb_build_array($b$             else listed.item end), '[]'::jsonb)))$b$,
$a$             else listed.item end), '[]'::jsonb))$a$),
  jsonb_build_array($b$  select public.agent_today_ways_internal(p_tenant_id, p_now, public.agent_today_held_internal(p_tenant_id, p_now, coalesce(jsonb_agg($b$,
$a$  select public.agent_today_held_internal(p_tenant_id, p_now, coalesce(jsonb_agg($a$),
  jsonb_build_array($b$         order by m.created_at desc limit 1) mark on true
      left join lateral (
        -- Lo último que se dijo, aunque la fila tenga algo más nuevo: puede ser justo lo que se esperaba.
        select last.over, case when last.over is not null then jsonb_build_object('returned', (last.waits_for - 'needs' - 'conversation') || jsonb_build_object('came', last.over->'what', 'at', last.over->'at', 'since', last.created_at))
                               when last.is_waiting then jsonb_build_object('wait', (last.waits_for - 'needs') || jsonb_build_object('until', last.until, 'since', last.created_at)) end as shown
          from (select m.*, m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity') as is_waiting,
                       public.agent_today_wait_over_internal(p_tenant_id, p_now, m.waits_for, m.created_at, m.until) as over
                  from (select said.decision, said.until, said.waits_for, said.created_at from public.agent_today_marks said
                         where said.tenant_id = p_tenant_id and said.item_key = l.item->>'item_key' and said.decision not in ('acted', 'opened')
                         order by said.created_at desc limit 1) m
                 where m.decision = 'later' and m.waits_for is not null) last) held on true
$b$,
$a$         order by m.created_at desc limit 1) mark on true
$a$),
  jsonb_build_array($b$             || case when busy.who ? (l.item->>'item_key') then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || coalesce(held.shown, '{}'::jsonb)$b$,
$a$             || case when busy.who ? (l.item->>'item_key') then jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb)$a$),
  jsonb_build_array($b$    select l.item || jsonb_build_object('later_until', case when held.over is null and mark.decision = 'later' then mark.until end)
             -- Qué espera, o qué pasó para que volviera (20261231211000).
             || case when held.shown is null then '{}'::jsonb else jsonb_build_object('data', coalesce(l.item->'data', '{}'::jsonb) || held.shown) end$b$,
$a$    select l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)$a$)
));

select pg_temp.patch_function('public.agent_today_v1()', jsonb_build_array(
  jsonb_build_array($b$    -- Las que vuelven solas, con lo que espera cada una (20261231211000).
    'returns', case when public.today_return_mode_internal(v_tenant) then coalesce((
      select jsonb_agg(jsonb_build_object('key', n.item_key, 'kind', n.kind, 'group', n.grp, 'audience', n.audience)
                       || n.data || case when n.data ? 'wait' then '{}'::jsonb else jsonb_build_object('wait', jsonb_build_object('for', 'day', 'until', n.later_until)) end
                       order by n.later_until, n.item_key)
        from jsonb_to_recordset(v_rows) n(item_key text, kind text, grp text, audience text, data jsonb, later_until timestamptz)
       where n.later_until > v_now
         and (n.audience = 'shop' or v_owner = v_actor or ((v_owner is null or n.data#>>'{assignee,user_id}' = v_actor::text)
              and (select public.can_manage_tenant_accounting(v_tenant))))
         and public.agent_today_kind_reaches_me_internal(v_tenant, n.kind)), '[]'::jsonb) end,
    'done', coalesce((
      with seen as ($b$,
$a$    'done', coalesce((
      with seen as ($a$)
));

drop function public.agent_today_wait_v1(jsonb, jsonb);
drop function public.agent_today_ways_internal(uuid, timestamptz, jsonb);
drop function public.agent_today_wait_over_internal(uuid, timestamptz, jsonb, timestamptz, timestamptz);
drop function public.today_return_mode_internal(uuid);
alter table public.agent_today_marks drop column waits_for;

commit;
