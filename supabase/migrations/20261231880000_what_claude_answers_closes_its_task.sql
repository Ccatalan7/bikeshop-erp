-- Lo que Claude contesta cierra la tarea de contestar que él mismo había dejado (R-396).
--
-- Un cliente preguntó si estaba abierto. Claude dejó propuesta «Responder…» y, media
-- hora después, nadie había escrito y contestó él. La propuesta sólo se cerraba con
-- lo que escribe una persona, así que la fila siguió en «Hoy» hasta el cierre y subió
-- al tercer lugar por la espera de alguien que ya tenía su respuesta.

begin;

do $guard$
begin
  if md5(pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure)) <> 'd77743b92d6d9caff57229d85993f284' then
    raise exception 'chat_review_other_task_done_internal cambió: rehacer sobre la de hoy';
  end if;
end;
$guard$;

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
  -- Un reclamo lo cierra una persona, también cuando sólo se lee en lo que escribió el
  -- cliente: contestarlo no es resolverlo.
  if public.chat_review_is_complaint_internal(p_action.payload, p_action.quote) then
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

  if v_closes_with = 'person' then
    -- Lo que era trabajo sobre la bici o su presupuesto ya no corresponde si la bici se
    -- entregó o el trabajo se cerró después de leerlo. Lo que el diagnóstico pedía y
    -- nadie hizo sigue en la historia de la bici, para la próxima visita.
    if p_action.job_id is not null
       and public.agent_task_moot_after_delivery_internal(p_action.payload->>'tarea_titulo')
       and (exists (
              select 1 from public.mechanic_job_standing_deliveries event
               where event.tenant_id = p_action.tenant_id and event.job_id = p_action.job_id
                 and event.event_kind = 'delivered' and event.occurred_at > v_read_at)
            or exists (
              select 1 from public.mechanic_jobs job
               where job.id = p_action.job_id and job.tenant_id = p_action.tenant_id
                 and job.status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') and job.status_updated_at > v_read_at)) then
      return 'moot_delivered';
    end if;
    return null;
  end if;

  if v_closes_with = 'reply' and exists (
    select 1
      from public.messages m
     where m.tenant_id = p_action.tenant_id
       and m.conversation_id = p_action.conversation_id
       and m.message_direction = 'outbound'
       and m.message_sequence > v_review.to_sequence
       and public.chat_message_class_internal(m.metadata) = 'chat'
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
       and (m.external_provider is null or m.external_message_id is not null)
  ) then
    return 'answered';
  end if;

  -- Lo que contestó Claude también la cierra, si leyó lo mismo o más, salió después
  -- de dejarla y no quedó nada para una persona. Prometer que el equipo responde no
  -- contesta nada, y una respuesta que rebotó tampoco.
  if v_closes_with = 'reply' and exists (
    select 1
      from public.chat_after_hours_replies reply
      left join public.messages sent on sent.tenant_id = reply.tenant_id
        and sent.id = reply.message_id and sent.conversation_id = reply.conversation_id
     where reply.tenant_id = p_action.tenant_id
       and reply.conversation_id = p_action.conversation_id
       and reply.state = 'sent' and not reply.replay
       and reply.kind is distinct from 'persona' and not reply.owes
       and reply.to_sequence >= v_review.to_sequence
       and reply.sent_at > v_read_at
       and not public.agent_today_message_failed_internal(sent.external_status, sent.metadata)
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
         and v_read_at < any (public.quote_version_sends_internal(version.*))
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
         and (m.external_provider is null or m.external_message_id is not null)
    )
  ) then
    return 'quote_sent';
  end if;

  -- Vino a buscarla: lo que se le debía contestar se vio en el mesón.
  if exists (
    select 1
      from public.mechanic_job_standing_deliveries event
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

revoke all on function public.chat_review_other_task_done_internal(public.chat_review_actions) from public, anon, authenticated;
grant execute on function public.chat_review_other_task_done_internal(public.chat_review_actions) to service_role;

commit;
