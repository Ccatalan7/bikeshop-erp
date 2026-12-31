-- Lo que se movió solo se deshace donde se ve.
--
-- La ficha de un cambio ofrecía «Deshacer» sólo para lo que Claude leyó en un chat. Una bici que una regla pasó a
-- «Entregado» o a «Terminado» decía «Automático» y nada más: para devolverla había que ir a «Claude en los chats», o mover
-- el estado a mano, y a mano la regla no se entera de que se equivocó. `undo_change_v1` ya sabía deshacerlo.
--
-- Sólo lo que la base acepta deshacer sin plazo (`finish` y `deliver` de una regla), y si sigue siendo lo último. Lo que
-- aprobó el cliente se deshace con su aprobación.
--
-- Contrato: docs/architecture/quien-hizo-cada-cambio.md. Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231830000_what_moved_alone_is_undone_where_it_is_seen.sql

begin;

set local lock_timeout = '3s';

create or replace function public.change_row_internal(p_tenant_id uuid, p_kind text, p_event jsonb, p_viewer jsonb, p_last boolean)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_raw jsonb := nullif(p_event->'raw_actor', 'null'::jsonb);
  v_at timestamptz := (p_event->>'at')::timestamptz;
  v_aspect text := p_event->>'aspect';
  v_action uuid;
  v_quote text;
  v_chat uuid;
  v_state text;
begin
  -- Lo que salió de un chat trae la frase, el chat y cómo se deshace.
  if p_kind = 'job' and v_raw->>'source' in ('chat', 'proposal') and v_aspect in ('deadline', 'approval', 'status', 'task') then
    select a.id, a.quote, a.conversation_id, a.state into v_action, v_quote, v_chat, v_state
      from public.chat_review_actions a
     where a.tenant_id = p_tenant_id and a.job_id = (p_event->>'record_id')::uuid
       and a.applied_at between v_at - interval '5 seconds' and v_at + interval '5 seconds'
       and a.kind = case v_aspect when 'deadline' then 'deadline' when 'task' then 'task'
                                  when 'approval' then 'quote_approval' else a.kind end
     order by abs(extract(epoch from (a.applied_at - v_at))), a.id
     limit 1;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'id', p_event->>'event_id', 'at', v_at, 'aspect', v_aspect, 'what', p_event->>'what',
    'before', p_event->>'before', 'after', p_event->>'after', 'amount', trim_scale((p_event->>'amount')::numeric),
    'label', p_event->>'label', 'note', p_event->>'note', 'count', p_event->'count',
    'quote', left(v_quote, 240), 'chat', v_chat,
    'undo_id', case when p_last and v_state = 'applied' and v_aspect <> 'task' then 'chat_action:' || v_action
                    -- Lo movió una regla: `event_id` ya es «status:<cambio>», lo que entiende `undo_change_v1`.
                    when p_last and p_kind = 'job' and v_aspect = 'status' and coalesce((p_event->>'auto')::boolean, false)
                         and p_event->>'what' in ('finish', 'deliver') then p_event->>'event_id' end))
    || jsonb_build_object('actor', public.change_actor_shown_internal(
         public.change_actor_read_internal(p_tenant_id, v_raw, nullif(p_event->>'user_id', '')::uuid, v_at,
           coalesce((p_event->>'auto')::boolean, false), (p_viewer->>'user_id')::uuid), p_viewer));
end;
$$;

revoke all on function public.change_row_internal(uuid, text, jsonb, jsonb, boolean) from public, anon, authenticated, service_role;

commit;
