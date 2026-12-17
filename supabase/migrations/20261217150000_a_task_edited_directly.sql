-- Una tarea corregida fuera de los comandos guarda su cambio (2026-12-17).
--
-- `smart_tasks_audit_direct_write` deja el rastro de lo que se escribe directo en una
-- tarea. Armaba la lista de campos con `v_fields || 'title'`, y Postgres lee ese texto
-- suelto como una lista mal escrita: cambiar el título, el detalle, la fecha, la
-- prioridad o el trabajo de una tarea fallaba entero, con «malformed array literal».
-- Los comandos de la app no pasan por ahí, por eso no se vio desde agosto.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217150000_a_task_edited_directly.sql

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.smart_tasks_audit_direct_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_cmd text := coalesce(current_setting('vinabike.smart_task_cmd', true), '');
  v_actor uuid := auth.uid();
  v_event text;
  v_fields text[] := array[]::text[];
begin
  if v_cmd <> '' then
    return new;
  end if;

  if new.status is distinct from old.status then
    v_event := case
      when new.status = 'in_progress' and old.status = 'blocked' then 'unblocked'
      when new.status = 'in_progress' then 'started'
      when new.status = 'blocked' then 'blocked'
      when new.status = 'completed' then 'completed'
      when new.status = 'cancelled' then 'cancelled'
      when new.status = 'pending' and old.status = 'blocked' then 'unblocked'
      when new.status = 'pending' then 'reopened'
    end;
    if v_event is not null then
      insert into public.smart_task_events (
        tenant_id, task_id, actor_user_id, event_type, task_version, payload
      ) values (
        new.tenant_id, new.id, v_actor, v_event, new.version,
        jsonb_strip_nulls(jsonb_build_object(
          'source', 'direct',
          'reason', case when v_event = 'blocked' then new.blocked_reason end
        ))
      );
    end if;
  end if;

  if new.assigned_to is distinct from old.assigned_to
    or new.assigned_employee_id is distinct from old.assigned_employee_id then
    insert into public.smart_task_events (
      tenant_id, task_id, actor_user_id, event_type, task_version, payload
    ) values (
      new.tenant_id, new.id, v_actor,
      case
        when new.assigned_to is null and new.assigned_employee_id is null
          then 'unassigned'
        else 'assigned'
      end,
      new.version,
      jsonb_strip_nulls(jsonb_build_object(
        'source', 'direct',
        'assigned_to', new.assigned_to,
        'assigned_employee_id', new.assigned_employee_id,
        'previous_assignee', old.assigned_to,
        'previous_employee_id', old.assigned_employee_id
      ))
    );
    -- El hilo sigue al trabajo también cuando la reasignación entró por la
    -- ruta directa legada.
    perform public.smart_task_thread_sync_participants(
      new, new.assigned_to, old.assigned_to);
  end if;

  if new.title is distinct from old.title then v_fields := array_append(v_fields, 'title'); end if;
  if new.description is distinct from old.description then v_fields := array_append(v_fields, 'description'); end if;
  if new.priority is distinct from old.priority then v_fields := array_append(v_fields, 'priority'); end if;
  if new.due_date is distinct from old.due_date then v_fields := array_append(v_fields, 'due_date'); end if;
  if new.visibility is distinct from old.visibility then v_fields := array_append(v_fields, 'visibility'); end if;
  if new.linked_job_id is distinct from old.linked_job_id then v_fields := array_append(v_fields, 'linked_job_id'); end if;
  if new.attachments is distinct from old.attachments then v_fields := array_append(v_fields, 'attachments'); end if;
  if array_length(v_fields, 1) > 0 then
    insert into public.smart_task_events (
      tenant_id, task_id, actor_user_id, event_type, task_version, payload
    ) values (
      new.tenant_id, new.id, v_actor, 'details_updated', new.version,
      jsonb_build_object('source', 'direct', 'fields', to_jsonb(v_fields))
    );
  end if;

  return new;
end;
$function$;

commit;
