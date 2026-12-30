-- Vuelve atrás 20261231340000: el medidor suma como antes, sin los chats de los proveedores, y no hay gasto por tarea y por día.
-- `ai_usage_record_v1` sigue aceptando la tarea (el traductor desplegado se la manda) y lo ya atribuido se queda: no cambia ningún monto.

begin;

set local lock_timeout = '3s';

create or replace function private.ai_claude_spend(p_tenant_id uuid, p_since timestamptz)
returns table(assistant bigint, chats bigint, erp_tasks bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select
    (select coalesce(sum(attempt.estimated_cost_microusd), 0)::bigint
       from public.assistant_provider_attempts attempt
      where attempt.tenant_id = p_tenant_id
        and attempt.provider = 'anthropic'
        and attempt.created_at >= p_since)
    + (select coalesce(sum(receipt.external_cost_microusd), 0)::bigint
       from public.assistant_tool_receipts receipt
      where receipt.tenant_id = p_tenant_id
        and receipt.external_provider = 'anthropic'
        and receipt.created_at >= p_since)
    -- Las pruebas de un modelo nuevo que no tienen su propia tabla.
    + (select coalesce(sum(round(answer.cost_usd * 1000000)), 0)::bigint
       from public.claude_exam_answers answer
      where answer.tenant_id = p_tenant_id
        and answer.asked_at >= p_since
        and answer.ref_id is null
        and answer.cost_usd is not null),
    -- Claude en los chats: la revisión y las respuestas fuera de horario.
    (select coalesce(sum(round(review.cost_usd * 1000000)), 0)::bigint
       from public.chat_reviews review
      where review.tenant_id = p_tenant_id
        and review.dispatched_at >= p_since
        and review.cost_usd is not null)
    + (select coalesce(sum(round(reply.cost_usd * 1000000)), 0)::bigint
       from public.chat_after_hours_replies reply
      where reply.tenant_id = p_tenant_id
        and reply.created_at >= p_since
        and reply.cost_usd is not null)
    + (select coalesce(sum(round(seen.cost_usd * 1000000)), 0)::bigint
       from public.agent_open_checks seen
      where seen.tenant_id = p_tenant_id
        and seen.dispatched_at >= p_since
        and seen.cost_usd is not null)
    + (select coalesce(sum(round(run.cost_usd * 1000000)), 0)::bigint
       from public.chat_review_case_runs run
      where run.tenant_id = p_tenant_id
        and run.dispatched_at >= p_since
        and run.cost_usd is not null),
    (select coalesce(sum(event.cost_microusd), 0)::bigint
       from public.ai_usage_events event
      where event.tenant_id = p_tenant_id
        and event.created_at >= p_since)
$function$;

drop function public.ai_claude_spend_by_day_internal(uuid, timestamptz);
drop function private.ai_claude_calls(uuid, timestamptz);

commit;
