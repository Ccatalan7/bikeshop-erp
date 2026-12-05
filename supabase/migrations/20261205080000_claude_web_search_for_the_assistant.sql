-- La búsqueda en internet del asistente vuelve, ahora con Claude.
--
-- Corría sobre Gemini con Google Search y se apagó con Gemini el 2026-12-04
-- sin reemplazo. El dueño lo encontró el 2026-12-05 con «según reddit, ¿cuál
-- es la mejor forma de prevenir un pinchazo?» («la idea de hacer la
-- transición es que no se perdiera ninguna función»). La búsqueda la hace
-- ahora la búsqueda web de Claude (US$10 por 1.000 búsquedas más los tokens),
-- y su costo viaja en el recibo de la herramienta igual que el de Gemini.
--
-- Esta migración (1) deja pasar ese recibo —proveedor `anthropic`, medidor
-- `web_search_request`, uso informado por la API— en la tabla y en el único
-- comando que lo anota, y (2) lo suma al gasto del asistente en el medidor de
-- créditos de Claude: es la misma cuenta de Claude y la misma plata.
-- Gemini y Browser Use quedan permitidos sólo para las filas antiguas.

begin;

alter table public.assistant_tool_receipts
  drop constraint assistant_tool_receipts_external_usage_check;
alter table public.assistant_tool_receipts
  add constraint assistant_tool_receipts_external_usage_check check (
    external_input_tokens between 0 and 100000000
    and external_output_tokens between 0 and 100000000
    and external_meter_units between 0 and 100000000
    and external_cost_microusd between 0 and 1000000000000
    and coalesce((
      (
        external_provider is null
        and external_model is null
        and external_usage_state is null
        and external_meter is null
        and external_input_tokens = 0
        and external_output_tokens = 0
        and external_meter_units = 0
        and external_cost_microusd = 0
      )
      or
      (
        tool_name = 'research_public_web'
        and risk = 'public_research'
        and external_provider in ('browser_use', 'gemini', 'anthropic')
        and external_model is not null
        and octet_length(external_model) between 1 and 120
        and external_model ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]*$'
        and external_usage_state in (
          'provider_reported', 'configured_estimate', 'unavailable'
        )
        and (
          (external_provider = 'browser_use'
            and external_meter = 'browser_step'
            and external_usage_state in ('provider_reported', 'unavailable'))
          or
          (external_provider = 'gemini'
            and external_meter = 'google_search_query'
            and external_usage_state in ('configured_estimate', 'unavailable'))
          or
          (external_provider = 'anthropic'
            and external_meter = 'web_search_request'
            and external_usage_state in ('provider_reported', 'unavailable'))
        )
      )
    ), false)
  );

CREATE OR REPLACE FUNCTION assistant_runtime.assistant_record_tool_receipt_usage_v1(p_tenant_id uuid, p_actor_user_id uuid, p_authority_fingerprint text, p_run_id uuid, p_lease_token uuid, p_fence_token bigint, p_ordinal integer, p_provider_attempt_no integer, p_provider_call_hash text, p_tool_name text, p_tool_version text, p_risk text, p_policy_decision text, p_status text, p_arguments_hash text, p_output_hash text, p_result_count integer, p_output_bytes integer, p_approval_used boolean, p_read_back_verified boolean, p_failure_code text, p_external_provider text, p_external_model text, p_external_usage_state text, p_external_input_tokens bigint, p_external_output_tokens bigint, p_external_meter text, p_external_meter_units integer, p_external_cost_microusd bigint, p_started_at timestamp with time zone, p_completed_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'assistant_runtime', 'pg_temp'
AS $function$
declare
  v_response jsonb;
  v_receipt_id uuid;
  v_tenant_id uuid;
  v_actor_user_id uuid;
begin
  if p_external_input_tokens is null
     or p_external_output_tokens is null
     or p_external_meter_units is null
     or p_external_cost_microusd is null
     or p_external_input_tokens not between 0 and 100000000
     or p_external_output_tokens not between 0 and 100000000
     or p_external_meter_units not between 0 and 100000000
     or p_external_cost_microusd not between 0 and 1000000000000
     or not coalesce((
       (
         p_external_provider is null
         and p_external_model is null
         and p_external_usage_state is null
         and p_external_meter is null
         and p_external_input_tokens = 0
         and p_external_output_tokens = 0
         and p_external_meter_units = 0
         and p_external_cost_microusd = 0
       )
       or
       (
         p_tool_name = 'research_public_web'
         and p_risk = 'public_research'
         and p_external_provider in ('browser_use', 'gemini', 'anthropic')
         and p_external_model is not null
         and octet_length(p_external_model) between 1 and 120
         and p_external_model ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]*$'
         and p_external_usage_state in (
           'provider_reported', 'configured_estimate', 'unavailable'
         )
         and (
           (p_external_provider = 'browser_use'
             and p_external_meter = 'browser_step'
             and p_external_usage_state in ('provider_reported', 'unavailable'))
           or
           (p_external_provider = 'gemini'
             and p_external_meter = 'google_search_query'
             and p_external_usage_state in ('configured_estimate', 'unavailable'))
           or
           (p_external_provider = 'anthropic'
             and p_external_meter = 'web_search_request'
             and p_external_usage_state in ('provider_reported', 'unavailable'))
         )
       )
     ), false) then
    raise exception 'Invalid external tool usage' using errcode = '22023';
  end if;

  v_response := assistant_runtime.assistant_record_tool_receipt_v1(
    p_tenant_id, p_actor_user_id, p_authority_fingerprint,
    p_run_id, p_lease_token, p_fence_token, p_ordinal,
    p_provider_attempt_no, p_provider_call_hash, p_tool_name,
    p_tool_version, p_risk, p_policy_decision, p_status,
    p_arguments_hash, p_output_hash, p_result_count, p_output_bytes,
    p_approval_used, p_read_back_verified, p_failure_code,
    p_started_at, p_completed_at
  );

  v_receipt_id := (v_response ->> 'receiptId')::uuid;
  update public.assistant_tool_receipts receipt set
    external_provider = p_external_provider,
    external_model = p_external_model,
    external_usage_state = p_external_usage_state,
    external_input_tokens = p_external_input_tokens,
    external_output_tokens = p_external_output_tokens,
    external_meter = p_external_meter,
    external_meter_units = p_external_meter_units,
    external_cost_microusd = p_external_cost_microusd
  where receipt.id = v_receipt_id
    and receipt.run_id = p_run_id
  returning receipt.tenant_id, receipt.actor_user_id
  into strict v_tenant_id, v_actor_user_id;

  update public.assistant_runs run set
    input_tokens = run.input_tokens + p_external_input_tokens,
    output_tokens = run.output_tokens + p_external_output_tokens,
    estimated_cost_microusd = run.estimated_cost_microusd
      + p_external_cost_microusd,
    heartbeat_at = statement_timestamp()
  where run.id = p_run_id
    and run.tenant_id = v_tenant_id
    and run.actor_user_id = v_actor_user_id;

  -- External research usage belongs to the current accounting windows but is
  -- not a second model-provider attempt and does not consume that ordinal.
  insert into public.assistant_quota_buckets (
    tenant_id, scope, scope_id, period, window_started_at,
    input_tokens, output_tokens, estimated_cost_microusd
  ) values
    (v_tenant_id, 'user', v_actor_user_id, 'five_minutes',
      date_bin('5 minutes', statement_timestamp(),
        '2000-01-01 00:00:00+00'::timestamptz),
      p_external_input_tokens, p_external_output_tokens, p_external_cost_microusd),
    (v_tenant_id, 'tenant', v_tenant_id, 'five_minutes',
      date_bin('5 minutes', statement_timestamp(),
        '2000-01-01 00:00:00+00'::timestamptz),
      p_external_input_tokens, p_external_output_tokens, p_external_cost_microusd),
    (v_tenant_id, 'user', v_actor_user_id, 'day',
      date_trunc('day', statement_timestamp()),
      p_external_input_tokens, p_external_output_tokens, p_external_cost_microusd),
    (v_tenant_id, 'tenant', v_tenant_id, 'day',
      date_trunc('day', statement_timestamp()),
      p_external_input_tokens, p_external_output_tokens, p_external_cost_microusd)
  on conflict (tenant_id, scope, scope_id, period, window_started_at) do update set
    input_tokens = public.assistant_quota_buckets.input_tokens
      + excluded.input_tokens,
    output_tokens = public.assistant_quota_buckets.output_tokens
      + excluded.output_tokens,
    estimated_cost_microusd = public.assistant_quota_buckets.estimated_cost_microusd
      + excluded.estimated_cost_microusd,
    updated_at = statement_timestamp();

  return v_response;
end;
$function$;

-- El gasto del asistente en el medidor suma ahora las búsquedas en internet:
-- se anotan en el recibo de la herramienta, no como intento del modelo.
create or replace function private.ai_claude_spend(p_tenant_id uuid, p_since timestamptz)
returns table(assistant bigint, chats bigint, erp_tasks bigint)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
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
        and receipt.created_at >= p_since),
    (select coalesce(sum(round(review.cost_usd * 1000000)), 0)::bigint
       from public.chat_reviews review
      where review.tenant_id = p_tenant_id
        and review.dispatched_at >= p_since
        and review.cost_usd is not null),
    (select coalesce(sum(event.cost_microusd), 0)::bigint
       from public.ai_usage_events event
      where event.tenant_id = p_tenant_id
        and event.created_at >= p_since)
$$;

commit;
