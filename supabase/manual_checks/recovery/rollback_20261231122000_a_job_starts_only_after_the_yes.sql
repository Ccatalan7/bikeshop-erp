-- Vuelta atrás de 20261231122000: «empezar» vuelve a frenarse sólo en los estados de espera.
begin;
set local lock_timeout = '3s';
do $$
declare
  v_source text := pg_get_functiondef('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure);
  v_new text := $new$      return case when v_code = any (public.chat_review_waiting_statuses_internal(p_action.tenant_id))
                    or not (public.chat_review_job_started_internal(v_job) or exists (
                         select 1 from public.mechanic_job_approvals approval
                          where approval.tenant_id = p_action.tenant_id and approval.job_id = v_job.id and approval.undone_at is null))
                  then 'espera_el_si' end;
$new$;
begin
  if (length(v_source) - length(replace(v_source, v_new, ''))) / length(v_new) <> 1 then
    raise exception 'claude_act_hold_internal: la compuerta de «empezar» no calza una vez';
  end if;
  execute replace(v_source, v_new, $old$      return case when v_code = any (public.chat_review_waiting_statuses_internal(p_action.tenant_id))
                  then 'espera_el_si' end;
$old$);
end;
$$;
commit;
