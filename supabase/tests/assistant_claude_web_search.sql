begin;

select no_plan();

-- La búsqueda en internet del asistente con la búsqueda web de Claude: su
-- recibo se anota, el costo entra a la corrida y el medidor lo suma.

insert into public.tenants(id, shop_name, owner_email) values
('a1205000-0000-4000-8000-000000000001', 'Claude web search',
 'owner-websearch@example.invalid');
insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'a1205000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
  'websearch@example.invalid', '', now(), '{}', '{}', now(), now()
);
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
('a1205000-0000-4000-8000-000000000011',
 'a1205000-0000-4000-8000-000000000001', 'admin', '{}');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1205000-0000-4000-8000-000000000011',
  'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub',
  'a1205000-0000-4000-8000-000000000011', true);
set local role authenticated;
create temp table websearch_authority as
select public.assistant_get_authority_v1() payload;
create temp table websearch_begin as
select public.assistant_begin_run_v1(
  'a1205000-0000-4000-8000-000000000101', repeat('a', 64),
  'segun reddit, cual es la mejor forma de prevenir un pinchazo?',
  'deep', null, 5, 8, 2048, 'ai-agent-gateway-v1', 110
) payload;
reset role;

select assistant_runtime.assistant_record_provider_attempt_v1(
  'a1205000-0000-4000-8000-000000000001',
  'a1205000-0000-4000-8000-000000000011',
  (select payload->>'authorityFingerprint' from websearch_authority),
  (select (payload->>'runId')::uuid from websearch_begin),
  (select (payload->>'leaseToken')::uuid from websearch_begin),
  (select (payload->>'fenceToken')::bigint from websearch_begin),
  1, 'anthropic', 'claude-opus-5-5', 'deep', 'succeeded', 'tool_calls',
  20, 5, 100, repeat('b', 64), repeat('c', 64), null, now(), now()
);

create temp table websearch_before as
select run.estimated_cost_microusd run_cost
from public.assistant_runs run
where run.id = (select (payload->>'runId')::uuid from websearch_begin);

create function pg_temp.websearch_receipt(
  p_ordinal integer,
  p_tool text,
  p_risk text,
  p_provider text,
  p_model text,
  p_state text,
  p_meter text,
  p_cost bigint
) returns jsonb language sql as $$
  select assistant_runtime.assistant_record_tool_receipt_usage_v1(
    'a1205000-0000-4000-8000-000000000001'::uuid,
    'a1205000-0000-4000-8000-000000000011'::uuid,
    (select payload->>'authorityFingerprint' from websearch_authority),
    (select (payload->>'runId')::uuid from websearch_begin),
    (select (payload->>'leaseToken')::uuid from websearch_begin),
    (select (payload->>'fenceToken')::bigint from websearch_begin),
    p_ordinal, 1, repeat(p_ordinal::text, 64), p_tool, 'v1', p_risk,
    'allowed', 'succeeded', repeat('e', 64), repeat('f', 64), 2, 512,
    false, true, null, p_provider, p_model, p_state, 12000, 400, p_meter, 2,
    p_cost, now(), now()
  )
$$;

select lives_ok(
  $$select pg_temp.websearch_receipt(1, 'research_public_web', 'public_research',
    'anthropic', 'claude-sonnet-5-5', 'provider_reported', 'web_search_request',
    48000)$$,
  'a Claude web search receipt is recorded');
select is((select external_provider || '/' || external_meter || '/' || external_cost_microusd
    from public.assistant_tool_receipts
    where run_id = (select (payload->>'runId')::uuid from websearch_begin)),
  'anthropic/web_search_request/48000',
  'the receipt keeps provider, meter and exact cost');
select is((select (run.estimated_cost_microusd - before.run_cost)::text
    from public.assistant_runs run cross join websearch_before before
    where run.id = (select (payload->>'runId')::uuid from websearch_begin)),
  '48000', 'the search cost enters the run once');
select is((select spend.assistant::text
    from private.ai_claude_spend(
      'a1205000-0000-4000-8000-000000000001', now() - interval '1 hour') spend),
  '48100', 'the meter adds the search to the model calls of the assistant');

select throws_ok(
  $$select pg_temp.websearch_receipt(2, 'research_public_web', 'public_research',
    'anthropic', 'claude-sonnet-5-5', 'provider_reported', 'google_search_query',
    1)$$,
  '22023', 'Invalid external tool usage',
  'Claude research is metered in web searches, never Google queries');
select throws_ok(
  $$select pg_temp.websearch_receipt(3, 'research_public_web', 'public_research',
    'anthropic', 'claude-sonnet-5-5', 'configured_estimate', 'web_search_request',
    1)$$,
  '22023', 'Invalid external tool usage',
  'Claude research usage is the one the API reported, not an estimate');
select throws_ok(
  $$select pg_temp.websearch_receipt(4, 'search_tasks', 'read',
    'anthropic', 'claude-sonnet-5-5', 'provider_reported', 'web_search_request',
    1)$$,
  '22023', 'Invalid external tool usage',
  'only the research tool can carry web search cost');
select throws_ok($$
  insert into public.assistant_tool_receipts (
    tenant_id, actor_user_id, run_id, ordinal, provider_call_hash,
    tool_name, tool_version, risk, policy_decision, status, arguments_hash,
    result_count, output_bytes, approval_used, read_back_verified,
    failure_code, started_at, completed_at, external_provider,
    external_model, external_usage_state, external_meter
  ) values (
    gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), 9, repeat('a',64),
    'research_public_web', 'v1', 'public_research', 'allowed', 'failed',
    repeat('b',64), 0, 0, false, false, 'tool_source_unavailable', now(), now(),
    'anthropic', null, 'provider_reported', 'web_search_request'
  )
$$, '23514', null,
  'a partial Claude usage tuple is rejected by the table itself');

select * from finish();

rollback;
