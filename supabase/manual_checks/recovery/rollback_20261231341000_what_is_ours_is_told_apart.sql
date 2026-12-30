-- Vuelve atrás 20261231341000: el gasto por tarea y por día como lo dejó 20261231340000, sin separar lo nuestro de lo del taller.
-- No toca lo anotado ni el medidor del mes, que suma lo mismo antes y después. `just db-claude` necesita la separación: con esto
-- vuelve también su versión anterior.

begin;

set local lock_timeout = '3s';

drop function if exists private.ai_claude_calls(uuid, timestamptz);
create function private.ai_claude_calls(p_tenant_id uuid, p_since timestamptz)
returns table(at timestamptz, source text, task text, model text, microusd bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select attempt.created_at, 'assistant', 'assistant', attempt.model, coalesce(attempt.estimated_cost_microusd, 0)
    from public.assistant_provider_attempts attempt
   where attempt.tenant_id = p_tenant_id and attempt.provider = 'anthropic' and attempt.created_at >= p_since
  union all
  select receipt.created_at, 'assistant', 'assistant_web_search', receipt.external_model, coalesce(receipt.external_cost_microusd, 0)
    from public.assistant_tool_receipts receipt
   where receipt.tenant_id = p_tenant_id and receipt.external_provider = 'anthropic' and receipt.created_at >= p_since
  union all
  -- Las pruebas de un modelo nuevo que no tienen su propia tabla.
  select answer.asked_at, 'assistant', 'model_exam', answer.model, round(answer.cost_usd * 1000000)::bigint
    from public.claude_exam_answers answer
   where answer.tenant_id = p_tenant_id and answer.asked_at >= p_since and answer.ref_id is null and answer.cost_usd is not null
  union all
  -- Claude en los chats: la revisión, las respuestas fuera de horario, lo que sigue abierto, sus pruebas y los chats de los proveedores.
  select review.dispatched_at, 'chats', 'chat_review', review.model, round(review.cost_usd * 1000000)::bigint
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id and review.dispatched_at >= p_since and review.cost_usd is not null
  union all
  select reply.created_at, 'chats', 'chat_after_hours', reply.model, round(reply.cost_usd * 1000000)::bigint
    from public.chat_after_hours_replies reply
   where reply.tenant_id = p_tenant_id and reply.created_at >= p_since and reply.cost_usd is not null
  union all
  select seen.dispatched_at, 'chats', 'open_checks', seen.model, round(seen.cost_usd * 1000000)::bigint
    from public.agent_open_checks seen
   where seen.tenant_id = p_tenant_id and seen.dispatched_at >= p_since and seen.cost_usd is not null
  union all
  select run.dispatched_at, 'chats', 'chat_review_cases', run.model, round(run.cost_usd * 1000000)::bigint
    from public.chat_review_case_runs run
   where run.tenant_id = p_tenant_id and run.dispatched_at >= p_since and run.cost_usd is not null
  union all
  select read.created_at, 'chats', 'supplier_chat_read', read.model, round(read.cost_usd * 1000000)::bigint
    from public.supplier_chat_reads read
   where read.tenant_id = p_tenant_id and read.created_at >= p_since and read.cost_usd is not null
  union all
  select event.created_at, 'erp_tasks', event.task, event.model, event.cost_microusd
    from public.ai_usage_events event
   where event.tenant_id = p_tenant_id and event.created_at >= p_since
$$;
comment on function private.ai_claude_calls(uuid, timestamptz) is
  'Cada gasto de un taller en Claude desde un momento, con su fuente y su tarea. De aquí salen el medidor del mes y el gasto por tarea y por día.';

drop function if exists public.ai_claude_spend_by_day_internal(uuid, timestamptz);
create function public.ai_claude_spend_by_day_internal(p_tenant_id uuid, p_since timestamptz default null)
returns table(day date, task text, calls integer, microusd bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select (call.at at time zone zone.name)::date, coalesce(call.task, 'sin_decir'), count(*)::integer, sum(call.microusd)::bigint
    from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
   cross join lateral private.ai_claude_calls(p_tenant_id,
           coalesce(p_since, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC')) call
   group by 1, 2
$$;
comment on function public.ai_claude_spend_by_day_internal(uuid, timestamptz) is
  'Lo que gastó cada tarea en Claude, por día del taller. `sin_decir`: lo anotado antes de que las funciones dijeran su tarea.';

revoke all on function private.ai_claude_calls(uuid, timestamptz), public.ai_claude_spend_by_day_internal(uuid, timestamptz)
  from public, anon, authenticated, service_role;

commit;
