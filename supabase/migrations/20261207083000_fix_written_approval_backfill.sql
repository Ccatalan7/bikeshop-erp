-- Corrige el relleno del sí escrito de 20261207080000. Tomaba la hora del
-- primer mensaje de la prueba («confío en tu decisión técnica»), no la del
-- último («aceptado»). Con esa hora no encontraba la tarjeta del presupuesto,
-- enviada entre los dos, ni su monto. Una aprobación no se edita: la fila mala
-- se deshace con su motivo y queda la buena, con la hora del último mensaje y
-- el monto de la última tarjeta anterior a él.
do $fix$
begin
  if to_regclass('public.chat_review_actions') is null then
    return;
  end if;
  execute $sql$
    with wrong as (
      update public.mechanic_job_approvals approval
      set undone_at = clock_timestamp(),
          undo_reason = 'Relleno corregido: la hora era la del primer mensaje de la prueba, no la del sí.'
      where approval.channel = 'whatsapp_text'
        and approval.evidence->>'backfill' = 'true'
        and approval.undone_at is null
        and approval.operation_key like 'backfill:chat_review:%'
        and approval.operation_key not like 'backfill:chat_review:v2:%'
      returning approval.*
    )
    insert into public.mechanic_job_approvals (
      tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
      actor_id, approved_at, operation_key
    )
    select
      wrong.tenant_id,
      wrong.job_id,
      'quote',
      'whatsapp_text',
      (
        select case
          when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
            then (card.metadata->>'amount')::numeric
        end
        from public.messages card
        where card.tenant_id = action.tenant_id
          and card.conversation_id = action.conversation_id
          and card.type = 'action_request'
          and coalesce(nullif(card.metadata->>'target_id', ''), nullif(card.metadata->>'jobId', ''))
            = action.job_id::text
          and card.created_at <= coalesce(said.at, action.created_at)
        order by card.created_at desc
        limit 1
      ),
      '{}'::jsonb,
      wrong.evidence || jsonb_build_object('corrects_approval_id', wrong.id),
      wrong.actor_id,
      coalesce(said.at, wrong.approved_at),
      'backfill:chat_review:v2:' || action.id
    from wrong
    join public.chat_review_actions action
      on action.id = (wrong.evidence->>'chat_review_action_id')::uuid
     and action.tenant_id = wrong.tenant_id
    left join lateral (
      select max(m.created_at) as at
      from public.messages m
      where m.tenant_id = action.tenant_id
        and m.id = any(action.evidence_message_ids)
    ) said on true
    on conflict (tenant_id, operation_key) do nothing
  $sql$;
end
$fix$;
