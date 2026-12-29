-- Vuelta atrás de 20261231124000. Si 20261231121000 está aplicada, primero la suya: usa la misma comprobación.
begin;
set local lock_timeout = '3s';
do $$
begin
  if pg_get_functiondef('public.job_ready_by_message_internal(uuid)'::regprocedure) ~ 'claude_act_touched_internal' then
    raise exception 'Antes, rollback_20261231121000_the_ready_button_finishes_the_job.sql';
  end if;
end;
$$;
create function pg_temp.patch_function(p_function regprocedure, p_changes jsonb) returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_change jsonb;
begin
  for v_change in select value from jsonb_array_elements(p_changes) loop
    if (length(v_source) - length(replace(v_source, v_change->>0, ''))) / length(v_change->>0) <> 1 then
      raise exception '%: no calza una vez: %', p_function, left(v_change->>0, 80);
    end if;
    v_source := replace(v_source, v_change->>0, v_change->>1);
  end loop;
  execute v_source;
end;
$$;
select pg_temp.patch_function('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$      return 'no_lo_dijo_el_taller';
    elsif public.claude_act_touched_internal(p_action.tenant_id, v_job.id, v_said.created_at, v_type = 'finish') then
      return 'cambio_despues';
    elsif v_type = 'start' then
$new$,
$old$      return 'no_lo_dijo_el_taller';
    elsif v_type = 'start' then
$old$)));
select pg_temp.patch_function('public.claude_act_rest_internal(uuid,text)'::regprocedure, jsonb_build_array(jsonb_build_array(
  'order by log.done_at desc limit 20) recent', 'order by log.done_at desc limit 10) recent')));
select pg_temp.patch_function('public.claude_acts_json_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
  'order by log.done_at desc limit 20) last', 'order by log.done_at desc limit 10) last')));
drop function public.claude_act_touched_internal(uuid, uuid, timestamptz, boolean);
commit;
