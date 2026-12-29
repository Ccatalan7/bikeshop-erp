-- Vuelta atrás de 20261231120000_claude_acts_type_by_type.sql: deja las funciones como estaban y saca las nuevas.
-- Lo que se movió solo se queda como está (son cambios de estado como cualquiera). Los interruptores
-- `claude_act_*` quedan sin quien los lea. Antes, si existe, se saca el disparador de 20261231121000.
begin;
set local lock_timeout = '3s';
drop trigger if exists trg_messages_ready_button on public.messages;
drop function if exists public.messages_ready_button();

create function pg_temp.edited_source(p_function regprocedure, p_edits jsonb)
returns text
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'edited_source: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  return v_source;
end;
$$;
create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
begin
  execute pg_temp.edited_source(p_function, p_edits);
end;
$$;

do $$
begin
  execute pg_temp.edited_source(
    'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)'::regprocedure,
    jsonb_build_array(
      jsonb_build_array('public.move_mechanic_job_internal(p_tenant_id uuid, p_job_id uuid, ',
                        'public.transition_mechanic_job_status_v2(p_job_id uuid, '),
      jsonb_build_array('p_seen_status_id uuid DEFAULT NULL::uuid, p_step_source text DEFAULT ''boton''::text)',
                        'p_seen_status_id uuid DEFAULT NULL::uuid)'),
      jsonb_build_array('v_tenant_id uuid := p_tenant_id;', 'v_tenant_id uuid := public.user_tenant_id();'),
      jsonb_build_array('case when v_step is null then '''' else coalesce(nullif(btrim(p_step_source), ''''), ''boton'') end',
                        'case when v_step is null then '''' else ''boton'' end'),
      jsonb_build_array('       -- Lo que movió Claude se devuelve mientras nadie haya movido el trabajo después.' || E'\n'
                        || '       or (v_undo.occurred_at < clock_timestamp() - interval ''10 minutes''' || E'\n'
                        || '           and v_undo.step_source is distinct from ''claude'') then',
                        '       or v_undo.occurred_at < clock_timestamp() - interval ''10 minutes'' then')));
end;
$$;

select pg_temp.patch_function('public.chat_review_apply_action_internal(uuid,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;

  -- Solo, únicamente lo que está prendido y la base no ve nada que lo frene (20261231120000).
  if p_auto and not public.claude_act_note_internal(v_action.id) then
    return 'proposed';
  end if;
$a$, $b$  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;
$b$),
  jsonb_build_array($a$    elsif p_auto and public.claude_act_type_internal(v_action) in ('finish', 'start', 'deliver') then
      v_before := jsonb_build_object('status', v_job.status, 'status_id', v_job.status_id);
      v_result := public.claude_move_job_internal(v_action.tenant_id, v_job.id, v_action.payload->>'paso', 'claude',
                    'claude-act:' || v_action.id::text)
        || jsonb_build_object('closed_reason', 'already_moved', 'closed_at', clock_timestamp());

    elsif v_action.kind = 'task' then
$a$, $b$    elsif v_action.kind = 'task' then
$b$)));

select pg_temp.patch_function('public.chat_review_undo_action_internal(uuid,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  elsif v_action.kind = 'task' and v_action.result->>'transition_id' is not null then
    v_note := public.claude_unmove_job_internal(v_action.tenant_id, v_action.job_id,
                (v_action.result->>'transition_id')::uuid, 'claude-act-undo:' || v_action.id::text);

  elsif v_action.kind = 'task' then
    select * into v_task
$a$, $b$  elsif v_action.kind = 'task' then
    select * into v_task
$b$),
  jsonb_build_array($a$           || jsonb_strip_nulls(jsonb_build_object('undo_note', v_note))
   where action.id = v_action.id;
  if v_action.applied_auto then
    perform public.claude_act_rest_internal(v_action.tenant_id, public.claude_act_type_internal(v_action));
  end if;
$a$, $b$           || jsonb_strip_nulls(jsonb_build_object('undo_note', v_note))
   where action.id = v_action.id;
$b$)));

select pg_temp.patch_function('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$  v_done integer := 0;
  v_todo uuid[] := '{}';
$a$, $b$  v_done integer := 0;
$b$),
  jsonb_build_array($a$    if v_state = 'skipped' then
      v_done := v_done + 1;
    else
      v_todo := v_todo || v_action_id;
    end if;
  end loop;

  foreach v_action_id in array v_todo
  loop
    if v_review.mode = 'act' then
      v_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_state = 'applied' then
        v_applied := v_applied + 1;
      elsif v_state = 'skipped' then
        v_done := v_done + 1;
      end if;
    else
      perform public.claude_act_note_internal(v_action_id);
    end if;
  end loop;
$a$, $b$    if v_state = 'skipped' then
      v_done := v_done + 1;
    elsif v_review.mode = 'act' then
      v_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_state = 'applied' then
        v_applied := v_applied + 1;
      elsif v_state = 'skipped' then
        v_done := v_done + 1;
      end if;
    end if;
  end loop;
$b$)));

select pg_temp.patch_function('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    perform public.chat_review_settle_internal(pending.tenant_id), public.claude_acts_follow_internal(pending.tenant_id)
       from ($a$, $b$    perform public.chat_review_settle_internal(pending.tenant_id)
       from ($b$)));

select pg_temp.patch_function('public.chat_review_notify_internal(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$     and action.state = 'applied' and action.kind = 'quote_approval';
$a$, $b$     and action.state in ('applied', 'proposed', 'failed');
$b$)));

select pg_temp.patch_function('public.chat_review_overview_v1(uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$    'failure', v_failure,
    'acts', public.claude_acts_json_internal(p_tenant_id),
$a$, $b$    'failure', v_failure,
$b$)));

select pg_temp.patch_function('public.workshop_notice_told_by_person_internal(uuid,timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$     and (m.metadata->>'template_name' = 'bicicleta_lista_retiro'
          or exists (
            select 1 from public.chat_review_actions told
             where told.tenant_id = v_notice.tenant_id and told.job_id = v_job.id
               and told.state = 'applied' and told.applied_auto and told.payload->>'paso' = 'finish'
               and told.applied_at >= v_notice.source_at - interval '1 minute'
               and m.id = public.chat_review_quoted_message_internal(told.tenant_id, told.evidence_message_ids, told.quote)))
$a$, $b$     and m.metadata->>'template_name' = 'bicicleta_lista_retiro'
$b$),
  jsonb_build_array($a$         template_name = v_message.metadata->>'template_name',
$a$, $b$         template_name = 'bicicleta_lista_retiro',
$b$)));

drop function public.move_mechanic_job_internal(uuid, uuid, uuid, text, text, text, uuid, text, text, uuid, text);
drop function public.claude_act_on_internal(uuid, text);
drop function public.claude_act_type_internal(public.chat_review_actions);
drop function public.claude_act_other_open_internal(public.mechanic_jobs, text[]);
drop function public.claude_act_price_open_internal(uuid, uuid, uuid);
drop function public.claude_act_hold_internal(public.chat_review_actions);
drop function public.claude_act_note_internal(uuid);
drop function public.claude_move_job_internal(uuid, uuid, text, text, text, uuid, text);
drop function public.claude_unmove_job_internal(uuid, uuid, uuid, text);
drop function public.claude_act_log_internal(uuid, text);
drop function public.claude_act_rest_internal(uuid, text);
drop function public.claude_act_name_internal(text);
drop function public.claude_acts_follow_internal(uuid);
drop function public.claude_act_title_internal(public.chat_review_actions);
drop function public.claude_acts_json_internal(uuid);
drop function public.job_ready_by_message_internal(uuid);
drop function public.claude_act_set_v1(uuid, text, boolean);

commit;
