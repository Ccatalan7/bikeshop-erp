-- Una tarea que se cierra sola no la completó «Alguien».
--
-- 15 de los 16 avisos «Tarea completada» decían «Alguien completó: …» (medido el
-- 2027-01-02). Ninguno era de una persona: 10 los cerró una regla al ver que el
-- chat ya estaba contestado, el presupuesto enviado o la bici entregada, y 5
-- Claude, con su prueba.
begin;

CREATE OR REPLACE FUNCTION public.create_smart_task_erp_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_task public.smart_tasks%rowtype;
  v_actor_name text;
  v_recipients jsonb := '[]'::jsonb;
  v_entry jsonb;
  v_recipient uuid;
begin
  -- Borrar la nota del turno retira su aviso: no queda un texto que ya no
  -- está en la tarea.
  if new.event_type = 'handoff_note_cleared' then
    delete from public.erp_notifications notification
     where notification.tenant_id = new.tenant_id
       and notification.type = 'smart_task_handoff_note'
       and notification.entity_type = 'smart_task'
       and notification.entity_id = new.task_id;
    return new;
  end if;

  -- Cada nota de servicio tiene su propio aviso (entidad: la nota), para que
  -- una nota nueva no pise el aviso sin leer de otra. Retirarla lo retira;
  -- corregirla lo actualiza sin volver a encenderlo.
  if new.event_type = 'job_item_note_withdrawn' then
    delete from public.erp_notifications notification
     where notification.tenant_id = new.tenant_id
       and notification.type = 'smart_task_service_note'
       and notification.entity_type = 'smart_task_service_note'
       and notification.entity_id = (new.payload ->> 'note_id')::uuid;
    return new;
  end if;
  if new.event_type = 'job_item_note_edited' then
    update public.erp_notifications notification
       set body = coalesce(
             public.erp_actor_display_name(new.actor_user_id, new.tenant_id), 'Alguien')
             || ' sobre «' || coalesce(new.payload ->> 'item_name', 'un servicio') || '»: '
             || left(new.payload ->> 'note', 140)
             || case when length(new.payload ->> 'note') > 140 then '…' else '' end,
           updated_at = now()
     where notification.tenant_id = new.tenant_id
       and notification.type = 'smart_task_service_note'
       and notification.entity_type = 'smart_task_service_note'
       and notification.entity_id = (new.payload ->> 'note_id')::uuid;
    return new;
  end if;

  if new.event_type not in (
    'assigned', 'unassigned', 'returned', 'blocked', 'completed', 'handoff_note_set',
    'job_item_note_added'
  ) then
    return new;
  end if;

  -- Las notas que trae el encargo llegan con el aviso de la asignación.
  if new.event_type = 'job_item_note_added'
    and coalesce((new.payload ->> 'at_create')::boolean, false) then
    return new;
  end if;

  select * into v_task from public.smart_tasks where id = new.task_id;
  if not found or v_task.task_kind <> 'task' then
    return new;
  end if;

  v_actor_name := public.erp_actor_display_name(new.actor_user_id, new.tenant_id);

  case new.event_type
    when 'assigned' then
      v_recipients := jsonb_build_array(
        jsonb_build_object(
          'recipient', new.payload ->> 'assigned_to',
          'type', 'smart_task_assigned',
          'title', 'Tarea asignada',
          'body', coalesce(v_actor_name, 'Alguien') || ' te asignó: ' || v_task.title,
          'severity', 'info'
        ),
        jsonb_build_object(
          'recipient', new.payload ->> 'previous_assignee',
          'type', 'smart_task_reassigned',
          'title', 'Tarea reasignada',
          'body', v_task.title || ' ahora tiene otro responsable',
          'severity', 'info'
        )
      );
    when 'unassigned' then
      v_recipients := jsonb_build_array(jsonb_build_object(
        'recipient', new.payload ->> 'previous_assignee',
        'type', 'smart_task_unassigned',
        'title', 'Tarea sin responsable',
        'body', v_task.title || ' quedó sin responsable',
        'severity', 'info'
      ));
    when 'returned' then
      v_recipients := jsonb_build_array(jsonb_build_object(
        'recipient', v_task.created_by::text,
        'type', 'smart_task_returned',
        'title', 'Tarea devuelta',
        'body', coalesce(v_actor_name, 'El asignado') || ' devolvió: ' || v_task.title
          || coalesce(' — ' || (new.payload ->> 'reason'), ''),
        'severity', 'warning'
      ));
    when 'blocked' then
      v_recipient := case
        when new.actor_user_id = v_task.assigned_to then v_task.created_by
        else coalesce(v_task.assigned_to, v_task.created_by)
      end;
      v_recipients := jsonb_build_array(jsonb_build_object(
        'recipient', v_recipient::text,
        'type', 'smart_task_blocked',
        'title', 'Tarea bloqueada',
        'body', v_task.title || coalesce(' — ' || (new.payload ->> 'reason'), ''),
        'severity', 'warning'
      ));
    when 'completed' then
      v_recipient := case
        when new.actor_user_id = v_task.created_by
          then v_task.assigned_to
        else v_task.created_by
      end;
      v_recipients := jsonb_build_array(jsonb_build_object(
        'recipient', v_recipient::text,
        'type', 'smart_task_completed',
        'title', 'Tarea completada',
        'body', case
          when v_actor_name is not null then v_actor_name || ' completó: '
          when new.actor_user_id is not null then 'Alguien completó: '
          -- Sin nadie detrás: la cerró Claude al ver que ya estaba, o una regla.
          when new.change_actor ->> 'kind' = 'claude' then 'Claude la dio por hecha: '
          else 'Se cerró sola: '
        end || v_task.title,
        'severity', 'success'
      ));
    when 'handoff_note_set' then
      -- La nota va a quien no la escribió: del que trabaja a quien encargó,
      -- o del que encargó al que trabaja.
      v_recipient := case
        when new.actor_user_id = v_task.assigned_to then v_task.created_by
        else coalesce(v_task.assigned_to, v_task.created_by)
      end;
      v_recipients := jsonb_build_array(jsonb_build_object(
        'recipient', v_recipient::text,
        'type', 'smart_task_handoff_note',
        'title', 'Nota para el siguiente turno',
        'body', coalesce(v_actor_name, 'Alguien') || ' sobre ' || v_task.title || ': '
          || left(new.payload ->> 'note', 140)
          || case when length(new.payload ->> 'note') > 140 then '…' else '' end,
        'severity', 'info'
      ));
    when 'job_item_note_added' then
      -- Igual que la nota del turno: a quien no la escribió.
      v_recipient := case
        when new.actor_user_id = v_task.assigned_to then v_task.created_by
        else coalesce(v_task.assigned_to, v_task.created_by)
      end;
      v_recipients := jsonb_build_array(jsonb_build_object(
        'recipient', v_recipient::text,
        'type', 'smart_task_service_note',
        'entity_type', 'smart_task_service_note',
        'entity_id', new.payload ->> 'note_id',
        'title', 'Nota en ' || v_task.title,
        'body', coalesce(v_actor_name, 'Alguien') || ' sobre «'
          || coalesce(new.payload ->> 'item_name', 'un servicio') || '»: '
          || left(new.payload ->> 'note', 140)
          || case when length(new.payload ->> 'note') > 140 then '…' else '' end,
        'severity', 'info'
      ));
  end case;

  for v_entry in select * from jsonb_array_elements(v_recipients) loop
    v_recipient := nullif(coalesce(v_entry ->> 'recipient', ''), '')::uuid;
    if v_recipient is null or v_recipient = new.actor_user_id then
      continue;
    end if;
    -- erp_notifications es único por (tenant, type, entity): la notificación
    -- viva de cada tipo se RE-DIRIGE al destinatario vigente y vuelve a
    -- no-leída, en vez de acumular una fila por ocurrencia.
    insert into public.erp_notifications (
      tenant_id, type, title, body, route, entity_type, entity_id,
      severity, data, recipient_user_id, occurred_at
    ) values (
      new.tenant_id,
      v_entry ->> 'type',
      v_entry ->> 'title',
      v_entry ->> 'body',
      null,
      coalesce(v_entry ->> 'entity_type', 'smart_task'),
      coalesce((v_entry ->> 'entity_id')::uuid, v_task.id),
      v_entry ->> 'severity',
      jsonb_strip_nulls(jsonb_build_object(
        'task_id', v_task.id,
        'task_title', v_task.title,
        'event_type', new.event_type,
        'actor_name', v_actor_name,
        'job_id', v_task.linked_job_id,
        'job_item_id', new.payload ->> 'job_item_id',
        'note_id', new.payload ->> 'note_id'
      )),
      v_recipient,
      new.created_at
    )
    on conflict (tenant_id, type, entity_type, entity_id) do update set
      title = excluded.title,
      body = excluded.body,
      severity = excluded.severity,
      data = excluded.data,
      recipient_user_id = excluded.recipient_user_id,
      occurred_at = excluded.occurred_at,
      read_at = null,
      updated_at = now();
  end loop;

  return new;
end;
$function$;

revoke all on function public.create_smart_task_erp_notification() from public, anon, authenticated;

-- Los que ya están en la campana, con lo que de verdad pasó.
update public.erp_notifications notice
   set body = case when exists (
                select 1 from public.agent_open_verdicts seen
                 where seen.tenant_id = notice.tenant_id and seen.item_kind = 'task'
                   and seen.item_id = notice.entity_id and seen.applied_at is not null)
              then 'Claude la dio por hecha: ' else 'Se cerró sola: ' end
              || substr(notice.body, length('Alguien completó: ') + 1)
 where notice.type = 'smart_task_completed'
   and notice.body like 'Alguien completó: %'
   and not exists (
         select 1 from public.smart_task_events done
          where done.tenant_id = notice.tenant_id and done.task_id = notice.entity_id
            and done.event_type = 'completed' and done.actor_user_id is not null);

commit;
