-- Quien tiene una tarea la puede terminar.
--
-- «Hoy» le muestra a cada uno las tareas del equipo y deja pasarle una por su turno, pero el servidor sólo dejaba
-- trabajarla a su responsable de siempre, a quien la creó o a un administrador: a quien se la dejaron le contestaba
-- «no se pudo terminar». «Deshacer» fallaba igual, y callado: sólo reabría quien la creó o un administrador.
-- Con las tareas sin responsable pasaba lo contrario por accidente: comparar con un nulo no da falso, y la guarda dejaba
-- pasar a cualquiera, también a una cuenta del portal del trabajador.
--
-- - La trabajan (iniciar, bloquear, terminar, marcar servicios y dejar notas) su responsable, quien la tiene en este
--   turno (agent_today_assignments) y, si no es de nadie, cualquiera del equipo. Quien la creó o administra, como antes.
-- - La reabre también quien la terminó.
-- - Aceptarla o devolverla es sólo de su responsable.
-- - La que creó el sistema, sin autor, la edita o cancela cualquiera del equipo, como hasta ahora; el portal, no.
--
-- No quita nada a quien ya podía desde el ERP.
--
-- Contrato: docs/architecture/repartir-y-traspaso.md.
-- Prueba: supabase/tests/whoever_has_the_task_can_finish_it.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231083000_whoever_has_the_task_can_finish_it.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- ¿Es del equipo que usa el ERP? Y si lo es, ¿le toca esta tarea sin ser su responsable?
create function public.smart_task_reach_internal(p_tenant_id uuid, p_actor uuid, p_task public.smart_tasks)
returns table (is_member boolean, works_on boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select me.found,
         me.found and (
           -- No es de nadie: es de todos.
           (p_task.assigned_to is null and p_task.assigned_employee_id is null and p_task.visibility in ('team', 'company'))
           -- Se la dejaron.
           or exists (select 1 from public.agent_today_assignments a
                       where a.tenant_id = p_tenant_id and a.subject = 'task:' || p_task.id and a.ended_at is null and a.employee_id = any (me.workers)))
    from (select count(*) > 0 as found, coalesce(array_agg(profile.employee_id), '{}') as workers
            from public.user_profiles profile
           where profile.tenant_id = p_tenant_id and profile.user_id = p_actor and profile.is_active is not false) me
$$;
revoke all on function public.smart_task_reach_internal(uuid, uuid, public.smart_tasks) from public, anon, authenticated, service_role;

select pg_temp.patch_function('public.smart_task_apply_command(uuid, uuid, boolean, text[], uuid, integer, text, jsonb)', jsonb_build_array(
  jsonb_build_array($a$  v_entry public.smart_task_job_item_notes%rowtype;
begin$a$, $b$  v_entry public.smart_task_job_item_notes%rowtype;
  v_reach record;
begin$b$),
  jsonb_build_array($a$  v_is_creator := v_task.created_by = p_actor;
  v_is_assignee := v_task.assigned_to = p_actor;$a$, $b$  -- Quien la tiene en este turno, o cualquiera del equipo si no es de nadie, la trabaja como su responsable. Aceptarla o
  -- devolverla es sólo del responsable (20261231083000).
  select * into v_reach from public.smart_task_reach_internal(p_tenant_id, p_actor, v_task);
  v_is_creator := coalesce(v_task.created_by = p_actor, v_reach.is_member);
  v_is_assignee := coalesce(v_task.assigned_to = p_actor, false)
    or (v_reach.works_on and p_command not in ('acknowledge', 'return'));$b$),
  jsonb_build_array($a$    when 'reopen' then
      if not (v_is_creator or p_is_manager) then$a$, $b$    when 'reopen' then
      -- Quien la terminó puede arrepentirse.
      if not (v_is_creator or p_is_manager or coalesce(v_task.completed_by = p_actor, false)) then$b$)));

commit;
