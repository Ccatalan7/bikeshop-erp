-- Guardar las líneas que Claude leyó en el chat es aceptar su propuesta
-- (2026-12-16).
--
-- «Agregar» en «Hoy» abre el trabajo con las líneas acordadas ya puestas. Hasta
-- hoy eso servía sólo si alguien había aceptado antes la propuesta en «Claude en
-- los chats»: sin ese paso el formulario abría vacío, y con él nacía una tarea
-- que el mismo guardado cerraba. Ahora `lines_added` acepta la propuesta al
-- guardar y `reopen_for_lines` no exige haberla aceptado. Lo demás queda igual.

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.chat_review_action_command_v1(p_tenant_id uuid, p_action_id uuid, p_command text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_action public.chat_review_actions%rowtype;
  v_task public.smart_tasks%rowtype;
begin
  if v_actor is null
     or not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
     and action.tenant_id = p_tenant_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;

  if p_command = 'apply' then
    perform public.chat_review_apply_action_internal(v_action.id, v_actor, false);

  elsif p_command = 'dismiss' then
    update public.chat_review_actions action
       set state = 'skipped',
           dismissed_at = clock_timestamp(),
           dismissed_by = v_actor
     where action.id = v_action.id
       and action.state in ('proposed', 'failed');

  elsif p_command = 'undo' then
    perform public.chat_review_undo_action_internal(v_action.id, v_actor);

  elsif p_command = 'reopen_for_lines' then
    -- El adicional va a un trabajo cuyo presupuesto el cliente ya aprobó con
    -- el botón: sus líneas están cerradas. Se reabre por el comando canónico,
    -- con el motivo, para que el mecánico las agregue; al guardarlas
    -- («lines_added») vuelve a quedar aprobado.
    -- Sirve también con la propuesta que nadie aceptó aparte: sigue propuesta
    -- hasta que se guarden sus líneas.
    if v_action.kind <> 'task' or v_action.state not in ('proposed', 'applied')
       or v_action.payload->'lineas' is null or v_action.job_id is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if exists (
      select 1
        from public.mechanic_jobs job
       where job.id = v_action.job_id
         and job.tenant_id = p_tenant_id
         and job.deleted_at is null
         and job.workflow_kind = 'quotation'
         and job.quotation_status = 'approved'
    ) then
      perform public.transition_mechanic_job_quotation(
        v_action.job_id,
        'pending',
        left('Adicional acordado por WhatsApp: «' || v_action.quote || '»', 500),
        md5('chat-review-lines-reopen:' || v_action.id::text)::uuid
      );
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'reopened_for_lines_at', clock_timestamp(),
               'reopened_for_lines_by', v_actor)
       where action.id = v_action.id;
    end if;

  elsif p_command = 'lines_added' then
    -- El mecánico guardó en el trabajo las líneas del adicional: la tarea
    -- queda hecha, y un presupuesto que se reabrió para eso vuelve a quedar
    -- aprobado, con lo que el cliente aceptó por chat.
    if v_action.kind <> 'task' or v_action.state not in ('proposed', 'applied')
       or v_action.payload->'lineas' is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if v_action.state = 'proposed' then
      -- Guardar sus líneas es aceptarla: queda registrada sin crear una tarea
      -- que ya está hecha.
      update public.chat_review_actions action
         set state = 'applied',
             applied_at = clock_timestamp(),
             applied_by = v_actor,
             applied_auto = false
       where action.id = v_action.id
      returning * into v_action;
    end if;
    if v_action.result->>'lines_added_at' is null then
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'lines_added_at', clock_timestamp(),
               'lines_added_by', v_actor)
       where action.id = v_action.id;
      -- B1.2: el adicional que el cliente aceptó por escrito queda como
      -- aprobación del cambio, con el total de hoy (ya con las líneas). Si
      -- no se pudo anotar, las líneas quedan igual.
      if v_action.job_id is not null then
        begin
          perform public.chat_review_register_approval_internal(
            v_action.id, v_actor, 'change', 'chat-review-lines:');
        exception
          when others then
            raise warning 'mechanic_job_approval_not_recorded action=% error=%',
              v_action.id, sqlerrm;
        end;
      end if;
      if v_action.result->>'reopened_for_lines_at' is not null and exists (
        select 1
          from public.mechanic_jobs job
         where job.id = v_action.job_id
           and job.tenant_id = p_tenant_id
           and job.deleted_at is null
           and job.workflow_kind = 'quotation'
           and job.quotation_status = 'pending'
      ) then
        perform public.transition_mechanic_job_quotation(
          v_action.job_id,
          'approved',
          left('Adicional aceptado por escrito en WhatsApp: «'
               || v_action.quote || '»', 500),
          md5('chat-review-lines-approve:' || v_action.id::text)::uuid
        );
      end if;
      select * into v_task
        from public.smart_tasks task
       where task.tenant_id = p_tenant_id
         and task.id::text = v_action.result->>'task_id'
       for update;
      if found and v_task.status in ('pending', 'in_progress', 'blocked') then
        update public.smart_tasks task
           set status = 'completed'
         where task.id = v_task.id
           and task.tenant_id = p_tenant_id;
      end if;
    end if;

  else
    raise exception 'chat_review_invalid_command' using errcode = '22023';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id;
  return jsonb_build_object(
    'item', public.chat_review_action_json_internal(v_action));
end;
$function$;

commit;
