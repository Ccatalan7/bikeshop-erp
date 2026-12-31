-- Vuelve a ofrecer «Deshacer» sólo para lo que salió de un chat. No cambia ningún dato.
begin;
set local lock_timeout = '3s';
do $$
declare
  v_source text := pg_get_functiondef('public.change_row_internal(uuid,text,jsonb,jsonb,boolean)'::regprocedure);
  v_new text := $a$
                    -- Lo movió una regla: `event_id` ya es «status:<cambio>», lo que entiende `undo_change_v1`.
                    when p_last and p_kind = 'job' and v_aspect = 'status' and coalesce((p_event->>'auto')::boolean, false)
                         and p_event->>'what' in ('finish', 'deliver') then p_event->>'event_id' end))$a$;
begin
  if position(v_new in v_source) = 0 then raise exception 'change_row_internal ya no es la de 20261231830000'; end if;
  execute replace(v_source, v_new, ' end))');
end;
$$;
commit;
