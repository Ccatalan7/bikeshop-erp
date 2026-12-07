-- Vuelta atrás de 20261207170000 (B4.2, segunda parte).
--
-- La app de B4.2, segunda parte, cambia el estado con
-- transition_mechanic_job_status_v2: por eso la vuelta atrás no la borra.
-- La deja como un paso directo a transition_mechanic_job_status, sin motivo,
-- sin «Deshacer» y sin la fila del registro en la respuesta (la app deja de
-- ofrecer «Deshacer» sola): ningún cambio de estado se frena.
--
-- Quita el aviso al reabrir y la lectura del motivo en el disparador, que
-- vuelve a su definición de B4.1 tal como estaba en producción el
-- 2026-12-07 (pg_get_functiondef). Las columnas del motivo se quedan con lo
-- que guardaron, y la vista las sigue leyendo al final.

create or replace function public.transition_mechanic_job_status_v2(
  p_job_id uuid,
  p_status_id uuid,
  p_operation_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_undoes_transition_id uuid default null
)
returns jsonb
language sql
security invoker
set search_path = public, pg_temp
as $$
  select public.transition_mechanic_job_status(p_job_id, p_status_id, p_operation_key);
$$;

drop trigger if exists trg_mechanic_job_status_transitions_notify_reopen
  on public.mechanic_job_status_transitions;
drop function if exists public.mechanic_job_status_transitions_notify_reopen();

CREATE OR REPLACE FUNCTION public.mechanic_job_status_transitions_freeze_stage()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_from_stage text;
  v_to_code text;
  v_to_stage text;
begin
  begin
    if new.from_stage is null and new.from_status_id is not null then
      select status.stage
        into v_from_stage
        from public.job_statuses status
       where status.id = new.from_status_id
         and status.tenant_id = new.tenant_id;
      new.from_stage := v_from_stage;
    end if;

    if new.to_status_id is not null then
      select status.code, status.stage
        into v_to_code, v_to_stage
        from public.job_statuses status
       where status.id = new.to_status_id
         and status.tenant_id = new.tenant_id;
      if new.to_stage is null then
        new.to_stage := v_to_stage;
      end if;
    end if;

    if new.move_kind is null then
      new.move_kind := case
        when new.from_status_id is null then 'inicio'
        else public.job_stage_move_kind(new.from_stage, new.to_stage, v_to_code)
      end;
    end if;

    if new.stage_rules_mode is null then
      new.stage_rules_mode := public.job_stage_rules_mode(new.tenant_id);
    end if;

    new.needs_reason := coalesce(new.needs_reason, false)
      or coalesce(new.move_kind in ('atras', 'cancelacion', 'reapertura'), false);
  exception when others then
    -- Un cambio de estado nunca se frena por esto: la fila queda como esté.
    new.needs_reason := coalesce(new.needs_reason, false);
  end;
  return new;
end;
$function$;

revoke all on function public.mechanic_job_status_transitions_freeze_stage()
  from public, anon, authenticated;
