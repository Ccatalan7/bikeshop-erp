-- Deshace 20261218180000_what_was_done_elsewhere_leaves_today.sql: vuelven las reglas
-- del 2026-12-16 (sólo se cierra lo que dejó Claude; lo que era para antes de entregar
-- espera a una persona) y se borran las funciones nuevas.
--
-- Lo que la migración ya cerró queda cerrado: cada tarea se reabre desde «Hoy» o desde la
-- tarea (cancelada o completada → pendiente), y cada propuesta descartada vuelve con
-- `agent_open_reopen_v1` si la cerró una revisión.
--
-- Correr con:
--   VINABIKE_DB_WRITE_CONFIRM=production bash scripts/db/query.sh production --write \
--     --file supabase/manual_checks/recovery/rollback_20261218180000_what_was_done_elsewhere_leaves_today.sql

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.chat_review_settle_internal(p_tenant_id uuid, p_conversation_id uuid DEFAULT NULL::uuid, p_job_id uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id uuid;
  v_before text;
  v_changed integer := 0;
begin
  for v_id, v_before in
    select action.id, action.state
      from public.chat_review_actions action
     where action.tenant_id = p_tenant_id
       and (p_conversation_id is null
            or action.conversation_id = p_conversation_id)
       and (p_job_id is null or action.job_id = p_job_id)
       and action.created_at > clock_timestamp() - interval '60 days'
       and (action.state = 'proposed'
            or (action.state = 'applied'
                and action.kind = 'task'
                and action.result->>'task_id' is not null
                and action.result->>'closed_reason' is null
                and action.result->>'lines_added_at' is null
                and (coalesce(action.payload->>'tarea_tipo', 'otra')
                       in ('pago', 'otra', 'estado')
                     or action.payload->'lineas' is not null
                     or action.payload->'cambios' is not null)))
     order by action.created_at
     limit 300
  loop
    if public.chat_review_settle_action_internal(v_id)
         is distinct from v_before then
      v_changed := v_changed + 1;
    end if;
  end loop;
  return v_changed;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_settle_action_internal(p_action_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_task public.smart_tasks%rowtype;
  v_reason text := null;
  v_deadline timestamptz;
  v_phase text;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    return null;
  end if;

  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
    if found then
      v_phase := public.chat_review_job_phase_internal(v_job);
    end if;
  end if;

  if v_action.state = 'proposed' then
    if v_action.kind in ('quote_approval', 'deadline') and v_job.id is null then
      v_reason := 'job_gone';
    elsif v_action.kind = 'quote_approval' then
      if v_job.status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
        v_reason := 'job_closed';
      elsif not (upper(btrim(v_job.status)) = any (
                   public.chat_review_waiting_statuses_internal(
                     v_action.tenant_id)))
            and public.chat_review_job_started_internal(v_job)
      then
        v_reason := 'already_started';
      end if;
    elsif v_action.kind = 'deadline' then
      v_deadline := public.chat_review_local_time_internal(
        v_action.payload->>'plazo');
      if v_deadline is not null
         and v_job.deadline is not distinct from v_deadline then
        v_reason := 'same_deadline';
      elsif v_phase = 'complete' then
        v_reason := 'job_closed';
      elsif v_deadline is not null and v_deadline < clock_timestamp() then
        v_reason := 'expired';
      end if;
    elsif v_action.kind = 'task' then
      v_reason := public.chat_review_task_done_reason_internal(v_action);
    end if;

    if v_reason is not null then
      update public.chat_review_actions action
         set state = 'skipped',
             dismissed_at = clock_timestamp(),
             result = action.result || jsonb_build_object(
               'skip_reason', v_reason, 'settled', true)
       where action.id = v_action.id;
      return 'skipped';
    end if;
    return v_action.state;
  end if;

  if v_action.state = 'applied' and v_action.kind = 'task'
     and v_action.result->>'task_id' is not null
     and v_action.result->>'closed_reason' is null
     and v_action.result->>'lines_added_at' is null then
    v_reason := public.chat_review_task_done_reason_internal(v_action);
    if v_reason is null then
      return v_action.state;
    end if;
    select * into v_task
      from public.smart_tasks task
     where task.tenant_id = v_action.tenant_id
       and task.id::text = v_action.result->>'task_id'
     for update;
    if not found
       or v_task.status in ('completed', 'cancelled') then
      return v_action.state;
    end if;
    update public.smart_tasks task
       set status = 'completed'
     where task.id = v_task.id
       and task.tenant_id = v_action.tenant_id;
    update public.chat_review_actions action
       set result = action.result || jsonb_strip_nulls(jsonb_build_object(
             'closed_reason', v_reason,
             'closed_at', clock_timestamp(),
             'lines_added_at', case when v_reason = 'already_added'
               then clock_timestamp() end))
     where action.id = v_action.id;
  end if;
  return v_action.state;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_other_task_done_internal(p_action chat_review_actions)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_closes_with text := public.chat_review_task_closes_with_internal(p_action.payload);
  v_review public.chat_reviews%rowtype;
  v_read_at timestamptz;
begin
  if v_closes_with = 'person' then
    return null;
  end if;
  -- Cuenta lo que pasó después de lo que Claude leyó: lo anterior ya lo sabía
  -- cuando dejó la tarea. (Con la hora del mensaje citado, el «nos vemos» que
  -- cerró una conversación diez días antes daba por hecho un seguimiento.)
  select * into v_review
    from public.chat_reviews review
   where review.tenant_id = p_action.tenant_id
     and review.id = p_action.review_id;
  if not found then
    return null;
  end if;
  v_read_at := coalesce(v_review.started_at, v_review.dispatched_at);

  if v_closes_with = 'reply' and exists (
    select 1
      from public.messages m
     where m.tenant_id = p_action.tenant_id
       and m.conversation_id = p_action.conversation_id
       and m.message_direction = 'outbound'
       and m.message_sequence > v_review.to_sequence
       and not public.chat_after_hours_is_automatic_internal(m.metadata)
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
  ) then
    return 'answered';
  end if;

  if p_action.job_id is null then
    return null;
  end if;

  -- Salió con «Enviar presupuesto», o alguien adjuntó el PDF en el chat.
  if v_closes_with = 'quote' and (
    exists (
      select 1
        from public.mechanic_job_quote_versions version
       where version.tenant_id = p_action.tenant_id
         and version.job_id = p_action.job_id
         and version.last_sent_at > v_read_at
    ) or exists (
      select 1
        from public.messages m
       where m.tenant_id = p_action.tenant_id
         and m.conversation_id = p_action.conversation_id
         and m.message_direction = 'outbound'
         and m.type = 'file'
         and m.content ilike 'presupuesto%'
         and m.message_sequence > v_review.to_sequence
         and not public.chat_after_hours_is_automatic_internal(m.metadata)
         and coalesce(m.external_status, '') <> 'failed'
         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
    )
  ) then
    return 'quote_sent';
  end if;

  -- Vino a buscarla: lo que se le debía contestar se vio en el mesón.
  if exists (
    select 1
      from public.mechanic_job_delivery_events event
     where event.tenant_id = p_action.tenant_id
       and event.job_id = p_action.job_id
       and event.event_kind = 'delivered'
       and event.occurred_at > v_read_at
  ) then
    return 'job_delivered';
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_open_apply_internal(p_verdict_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_seen public.agent_open_verdicts%rowtype;
  v_text text;
  v_done boolean := false;
begin
  select * into v_seen from public.agent_open_verdicts seen where seen.id = p_verdict_id and seen.applied_at is null for update;
  if not found or v_seen.verdict not in ('done', 'gone') or not v_seen.by_claude or nullif(btrim(v_seen.proof), '') is null then
    return false;
  end if;
  if exists (select 1 from public.agent_open_verdicts again
              where again.tenant_id = v_seen.tenant_id and again.item_kind = v_seen.item_kind and again.item_id = v_seen.item_id
                and again.reopened_at is not null) then
    return false;
  end if;
  select lower(concat_ws(' ', item.title, item.detail, item.quote)) into v_text
    from public.agent_open_items_internal(v_seen.tenant_id) item
   where item.item_kind = v_seen.item_kind and item.item_id = v_seen.item_id;
  if v_text is null or v_text ~ '(reclam|sernac|devoluci|reembols|garant)' then
    return false;
  end if;

  if v_seen.item_kind = 'task' then
    update public.smart_tasks task
       set status = case v_seen.verdict when 'done' then 'completed' else 'cancelled' end
     where task.id = v_seen.item_id and task.tenant_id = v_seen.tenant_id and task.status in ('pending', 'in_progress', 'blocked');
    v_done := found;
    -- La propuesta de donde salió la tarea sabe por qué se cerró.
    update public.chat_review_actions action
       set result = action.result || jsonb_build_object('closed_reason', 'seen_' || v_seen.verdict, 'closed_at', clock_timestamp(),
                                                        'closed_proof', v_seen.proof)
     where action.tenant_id = v_seen.tenant_id and action.kind = 'task' and action.state = 'applied'
       and action.result->>'task_id' = v_seen.item_id::text and v_done;
  else
    update public.chat_review_actions action
       set state = 'skipped', dismissed_at = clock_timestamp(),
           result = action.result || jsonb_build_object('skip_reason', 'seen_' || v_seen.verdict, 'settled', true,
                                                        'closed_proof', v_seen.proof)
     where action.id = v_seen.item_id and action.tenant_id = v_seen.tenant_id and action.state = 'proposed';
    v_done := found;
  end if;
  if v_done then
    update public.agent_open_verdicts seen set applied_at = clock_timestamp() where seen.id = v_seen.id;
  end if;
  return v_done;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_task_closes_with_internal(p_payload jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  -- El título empieza con un verbo (lo exige la instrucción de Claude). Sólo
  -- se cierran solas las que el ERP puede ver hechas: contestar y mandar el
  -- presupuesto. «Avisar cuando llegue», «corregir la ficha» o una tarea que
  -- además pide otra cosa esperan a una persona. Un reclamo también, aunque
  -- alguien haya escrito: contestarlo no es resolverlo.
  select case
    when title || detail ~ '(reclam|sernac|devoluci|reembols)' or title ~ 'garant'
      then 'person'
    when title ~ ' y (corregir|cambiar|agregar|cargar|arreglar|anotar|registrar|cotizar) '
      then 'person'
    when title ~ '^(responder|contestar|confirmar|contactar|aclarar) ' then 'reply'
    when title ~ '^(armar|rearmar|rehacer|ajustar|mandar|enviar|reenviar) '
     and title ~ 'presupuesto' then 'quote'
    else 'person'
  end
  from (
    select lower(btrim(coalesce(p_payload->>'tarea_titulo', ''))) || ' ' as title,
           lower(coalesce(p_payload->>'tarea_detalle', '')) as detail
  ) task;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_is_complaint_internal(p_payload jsonb, p_quote text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select lower(concat_ws(' ', p_payload->>'tarea_titulo', p_payload->>'tarea_detalle', p_quote)) ~ '(reclam|sernac|devoluci|reembols)'
      or lower(coalesce(p_payload->>'tarea_titulo', '')) ~ 'garant'
$function$;

drop function public.smart_task_settle_moot_internal(uuid, uuid);
drop function public.agent_task_moot_after_delivery_internal(text);
drop function public.agent_item_reopened_internal(uuid, uuid, uuid);

commit;
