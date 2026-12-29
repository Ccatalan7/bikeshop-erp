-- Vuelta atrás de 20261231190000. «Hecho hoy» vuelve a no decir quién; la columna y lo anotado se quedan.
begin;
set local lock_timeout = '3s';
do $$
declare
  v_source text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
begin
  v_source := replace(v_source, ', ''conversation_id'', n.data->>''conversation_id'',', ',');
  v_source := replace(v_source, '''reopen_id'', seen.id, ''actor'', ''{"kind": "claude", "source": "review"}''::jsonb)) as item', '''reopen_id'', seen.id)) as item');
  v_source := replace(v_source, ''', i.gone_at,
                           ''actor'', public.change_actor_shown_internal(i.done_by, (select public.change_viewer_internal(v_tenant))))), i.gone_at', ''', i.gone_at)), i.gone_at');
  if position('done_by' in v_source) > 0 then
    raise exception 'agent_today_v1 cambió: sacar done_by a mano';
  end if;
  execute v_source;
end $$;
drop trigger if exists agent_today_done_by on public.agent_today_items;
drop function if exists public.agent_today_done_by();
drop function if exists public.agent_today_done_by_internal(uuid, text, text, jsonb, timestamptz, timestamptz);
commit;
