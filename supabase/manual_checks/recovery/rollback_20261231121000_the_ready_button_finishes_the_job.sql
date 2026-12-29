-- Vuelta atrás de 20261231121000: el aviso «Lista para retiro» vuelve a no tocar el trabajo.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '1min';

drop trigger if exists work_wake_ready_button on public.messages;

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

select pg_temp.patch_function('public.work_workers_internal()'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$    'ready_button',
$new$, '')));
select pg_temp.patch_function('public.work_run_internal(text)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$    when 'ready_button' then
      return public.ready_button_run_internal(clock_timestamp());
$new$, '')));
select pg_temp.patch_function('public.work_next_due_internal(text,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$    when 'ready_button' then
      -- Nada depende de la hora: lo despierta el aviso.
      return null;
$new$, '')));
select pg_temp.patch_function(
  'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)'::regprocedure,
  jsonb_build_array(jsonb_build_array(
$new$       -- Lo que movió Claude, o el aviso de «lista», se devuelve mientras nadie haya movido el trabajo después.
       or (v_undo.occurred_at < clock_timestamp() - interval '10 minutes'
           and v_undo.step_source is distinct from 'claude'
           and (v_undo.step_source is distinct from 'accion' or v_undo.step is distinct from 'finish')) then
$new$,
$old$       -- Lo que movió Claude se devuelve mientras nadie haya movido el trabajo después.
       or (v_undo.occurred_at < clock_timestamp() - interval '10 minutes'
           and v_undo.step_source is distinct from 'claude') then
$old$)));
select pg_temp.patch_function('public.claude_did_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$           'job_id', job.id, 'undo_id', case moved.step when 'finish' then 'status:' || moved.id end)), moved.occurred_at
$new$,
$old$           'job_id', job.id, 'undo_id', 'status:' || moved.id)), moved.occurred_at
$old$)));
select pg_temp.patch_function('public.job_ready_by_message_internal(uuid)'::regprocedure, jsonb_build_array(jsonb_build_array(
$new$  elsif exists (select 1 from public.mechanic_job_status_transition_events done
                 where done.tenant_id = v_job.tenant_id and done.operation_key = 'lista-para-retiro:' || v_message.id::text) then
    return 'ya_se_miro';
  elsif public.claude_act_touched_internal(v_job.tenant_id, v_job.id, v_message.created_at, true) then
    return 'cambio_despues';
$new$, '')));

delete from public.work_wakeups where worker = 'ready_button';
drop function if exists public.ready_button_run_internal(timestamptz);
commit;
