-- «En eso estamos» no empieza un trabajo que todavía espera el sí.
--
-- De ocho veces en 90 días que el taller escribió algo parecido, cinco hablaban del diagnóstico: el cliente
-- preguntaba por su presupuesto. La compuerta sólo frenaba los estados de espera, y un trabajo Pendiente o en
-- Diagnóstico pasaba a En curso sin que nadie lo aprobara. Ahora «empezar» se hace solo si el trabajo ya podía
-- empezar: pasó por el estado de partida o tiene un sí en pie. Si no, queda propuesto.
--
-- Contrato: docs/architecture/lo-que-claude-hace-solo.md. Prueba: supabase/tests/what_claude_does_alone.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231122000_a_job_starts_only_after_the_yes.sql

begin;

set local lock_timeout = '3s';

do $$
declare
  v_source text := pg_get_functiondef('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure);
  v_old text := $old$      return case when v_code = any (public.chat_review_waiting_statuses_internal(p_action.tenant_id))
                  then 'espera_el_si' end;
$old$;
begin
  if (length(v_source) - length(replace(v_source, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'claude_act_hold_internal: la compuerta de «empezar» no calza una vez';
  end if;
  execute replace(v_source, v_old, $new$      return case when v_code = any (public.chat_review_waiting_statuses_internal(p_action.tenant_id))
                    or not (public.chat_review_job_started_internal(v_job) or exists (
                         select 1 from public.mechanic_job_approvals approval
                          where approval.tenant_id = p_action.tenant_id and approval.job_id = v_job.id and approval.undone_at is null))
                  then 'espera_el_si' end;
$new$);
end;
$$;

commit;
