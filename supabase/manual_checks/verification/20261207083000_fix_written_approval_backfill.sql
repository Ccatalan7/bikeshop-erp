-- Read-back de 20261207083000_fix_written_approval_backfill.
-- Cada sí escrito aplicado tiene una sola aprobación vigente, con la hora de
-- su último mensaje.
select 1 / (case when (select count(*) from public.mechanic_job_approvals
                       where channel = 'whatsapp_text' and evidence->>'backfill' = 'true'
                         and undone_at is null)
  = (select count(*) from public.chat_review_actions
     where kind = 'quote_approval' and state = 'applied' and undone_at is null and job_id is not null)
then 1 else 0 end) as un_si_escrito_vigente_por_accion;

select 1 / (case when not exists (
    select 1
    from public.mechanic_job_approvals approval
    join public.chat_review_actions action
      on action.id = (approval.evidence->>'chat_review_action_id')::uuid
    where approval.channel = 'whatsapp_text'
      and approval.evidence->>'backfill' = 'true'
      and approval.undone_at is null
      and approval.approved_at <> (
        select max(m.created_at) from public.messages m
        where m.tenant_id = action.tenant_id and m.id = any(action.evidence_message_ids)))
then 1 else 0 end) as con_la_hora_del_ultimo_mensaje;
