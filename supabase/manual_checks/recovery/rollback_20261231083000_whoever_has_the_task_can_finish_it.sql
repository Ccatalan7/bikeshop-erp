-- Vuelta atrás de 20261231083000: la regla de quién trabaja una tarea vuelve a ser la de antes.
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

select pg_temp.patch_function('public.smart_task_apply_command(uuid, uuid, boolean, text[], uuid, integer, text, jsonb)', jsonb_build_array(
  jsonb_build_array($b$
  v_reach record;$b$, ''),
  jsonb_build_array($b$  -- Quien la tiene en este turno, o cualquiera del equipo si no es de nadie, la trabaja como su responsable. Aceptarla o
  -- devolverla es sólo del responsable (20261231083000).
  select * into v_reach from public.smart_task_reach_internal(p_tenant_id, p_actor, v_task);
  v_is_creator := coalesce(v_task.created_by = p_actor, v_reach.is_member);
  v_is_assignee := coalesce(v_task.assigned_to = p_actor, false)
    or (v_reach.works_on and p_command not in ('acknowledge', 'return'));$b$, $a$  v_is_creator := v_task.created_by = p_actor;
  v_is_assignee := v_task.assigned_to = p_actor;$a$),
  jsonb_build_array($b$
      -- Quien la terminó puede arrepentirse.
      if not (v_is_creator or p_is_manager or coalesce(v_task.completed_by = p_actor, false)) then$b$, $a$
      if not (v_is_creator or p_is_manager) then$a$)));

drop function public.smart_task_reach_internal(uuid, uuid, public.smart_tasks);

commit;
