-- 20261205060000: el tope del espacio de la Consola cuenta todo el ERP, y
-- Claude detenido por plata se le avisa al dueño una vez al día por motivo.
begin;

select no_plan();

select hasnt_column('public', 'chat_review_runtime', 'monthly_cap_usd',
  'the cap lives in one place: the Claude settings of the shop');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('ca9e0000-0000-4000-8000-000000000001', 'Cap tenant', 'owner-cap@example.invalid', 'America/Santiago'),
  ('ca9e0000-0000-4000-8000-000000000002', 'Ownerless tenant', 'nobody-cap@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('ca9e0000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'mechanic-cap@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('ca9e0000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'owner-cap@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('ca9e0000-0000-4000-8000-000000000021', 'authenticated', 'authenticated',
   'staff-ownerless@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('ca9e0000-0000-4000-8000-000000000011', 'ca9e0000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('ca9e0000-0000-4000-8000-000000000012', 'ca9e0000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb),
  ('ca9e0000-0000-4000-8000-000000000021', 'ca9e0000-0000-4000-8000-000000000002', 'admin', '{}'::jsonb);

insert into public.ai_credit_settings (
  tenant_id, monthly_credit_microusd, credit_day, configured_at, workspace_cap_microusd
) values (
  'ca9e0000-0000-4000-8000-000000000001', 200000000, 25, now() - interval '90 days', 60000000
);

-- Este mes (el de la Consola, en UTC): una respuesta del asistente, una
-- revisión de chat y una tarea del ERP. El mes pasado, otra respuesta.
insert into public.assistant_threads (id, tenant_id, actor_user_id, authority_role, authority_fingerprint) values
  ('ca9e0000-0000-4000-8000-000000000101', 'ca9e0000-0000-4000-8000-000000000001',
   'ca9e0000-0000-4000-8000-000000000012', 'admin', repeat('a', 64));
insert into public.assistant_runs (
  id, tenant_id, actor_user_id, thread_id, run_no, client_request_id,
  request_hash, model_role, status, authority_role, authority_fingerprint,
  turn_budget, provider_attempt_budget, tool_call_budget, max_output_tokens, created_at
) values
  ('ca9e0000-0000-4000-8000-000000000111', 'ca9e0000-0000-4000-8000-000000000001',
   'ca9e0000-0000-4000-8000-000000000012', 'ca9e0000-0000-4000-8000-000000000101', 1,
   'ca9e0000-0000-4000-8000-000000000121', repeat('1', 64), 'deep', 'succeeded', 'admin',
   repeat('a', 64), 5, 12, 8, 2048, now());
insert into public.assistant_provider_attempts (
  tenant_id, actor_user_id, run_id, attempt_no, provider, model, model_role, status,
  finish_reason, error_code, estimated_cost_microusd, started_at, completed_at, created_at
) values
  ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012',
   'ca9e0000-0000-4000-8000-000000000111', 1, 'anthropic', 'claude-opus-5-5', 'deep', 'succeeded',
   'stop', null, 2000000, now(), now(), now()),
  ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012',
   'ca9e0000-0000-4000-8000-000000000111', 2, 'anthropic', 'claude-opus-5-5', 'deep', 'succeeded',
   'stop', null, 9000000,
   date_trunc('month', now() at time zone 'UTC') at time zone 'UTC' - interval '1 day',
   date_trunc('month', now() at time zone 'UTC') at time zone 'UTC' - interval '1 day',
   date_trunc('month', now() at time zone 'UTC') at time zone 'UTC' - interval '1 day');
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, title, status, created_by)
values ('ca9e0000-0000-4000-8000-000000000201', 'ca9e0000-0000-4000-8000-000000000001',
  'internal', 'internal', 'internal', 'Chat del tope', 'active', 'ca9e0000-0000-4000-8000-000000000012');
insert into public.chat_reviews (tenant_id, conversation_id, state, to_sequence, model, cost_usd, dispatched_at)
values ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000201',
  'done', 3, 'claude-sonnet-5-5', 0.5, now());
insert into public.ai_usage_events (
  tenant_id, actor_user_id, source, model, input_tokens, cache_read_tokens,
  cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd
) values (
  'ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012', 'erp_tasks',
  'claude-sonnet-5-5', 1000, 0, 0, 0, 100, 250000
);

-- El medidor: el tope cuenta el mes entero de la Consola, de las tres fuentes.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'ca9e0000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'ca9e0000-0000-4000-8000-000000000012', true);
set local role authenticated;
select is((public.ai_credit_status_v1() -> 'workspaceCap' ->> 'spentMicrousd')::bigint, 2750000::bigint,
  'the month spend of the cap adds the assistant, the chats and the ERP tasks, never last month');
select is((public.ai_credit_status_v1() -> 'workspaceCap' ->> 'remainingMicrousd')::bigint, 57250000::bigint,
  'and what is left of the cap is exact to the microdollar');
select is((public.ai_credit_status_v1() -> 'workspaceCap' ->> 'resetsAt')::timestamptz,
  (date_trunc('month', now() at time zone 'UTC') + interval '1 month') at time zone 'UTC',
  'the cap resets on the 1st at 00:00 UTC, like the Console');
select is((public.ai_credit_cap_set_v1(80) -> 'workspaceCap' ->> 'capMicrousd')::bigint, 80000000::bigint,
  'the administrator writes the cap the Console shows');
select throws_ok($$ select public.ai_credit_cap_set_v1(0) $$, '22023', null, 'a cap is above zero');
select is(public.ai_credit_cap_set_v1(null) -> 'workspaceCap', 'null'::jsonb,
  'clearing the cap leaves the meter without one');
select is((public.ai_credit_cap_set_v1(60) -> 'workspaceCap' ->> 'capMicrousd')::bigint, 60000000::bigint,
  'and it can be written again');
reset role;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'ca9e0000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'ca9e0000-0000-4000-8000-000000000011', true);
set local role authenticated;
select throws_ok($$ select public.ai_credit_cap_set_v1(100) $$, '42501', null,
  'a mechanic does not change the cap');
-- La página de los chats compara el gasto de todo el ERP con el tope.
select is((select (body->>'month_cost_usd') || ':' || (body->>'month_chats_cost_usd') || ':'
                  || (body->>'month_cap_usd')
             from (select public.chat_review_overview_v1('ca9e0000-0000-4000-8000-000000000001') as body) overview),
  '2.75:0.50:60.00', 'the chats page shows the whole ERP''s month against the cap, and the chats apart');
select throws_ok($$ select public.ai_claude_stopped_v1('ca9e0000-0000-4000-8000-000000000011', 'credit_exhausted') $$,
  '42501', null, 'a person cannot raise the stop notice');
reset role;

-- El asistente choca con el crédito: el dueño recibe un aviso, una vez al día.
insert into public.assistant_provider_attempts (
  tenant_id, actor_user_id, run_id, attempt_no, provider, model, model_role, status,
  error_code, estimated_cost_microusd, started_at, completed_at, created_at
) values
  ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012',
   'ca9e0000-0000-4000-8000-000000000111', 3, 'anthropic', 'claude-opus-5-5', 'deep', 'failed',
   'provider_rejected_400_credit_balance_too_low', 0, now(), now(), now()),
  ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012',
   'ca9e0000-0000-4000-8000-000000000111', 4, 'anthropic', 'claude-opus-5-5', 'deep', 'failed',
   'provider_rejected_400_credit_balance_too_low', 0, now(), now(), now()),
  ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012',
   'ca9e0000-0000-4000-8000-000000000111', 5, 'anthropic', 'claude-opus-5-5', 'deep', 'failed',
   'provider_unavailable_503', 0, now(), now(), now());
select is((select count(*)::int || ':' || max(recipient_user_id::text) || ':' || max(title)
             from public.erp_notifications
            where tenant_id = 'ca9e0000-0000-4000-8000-000000000001' and type = 'claude_stopped'),
  '1:ca9e0000-0000-4000-8000-000000000012:Claude se detuvo: se acabó el crédito',
  'running out of credit tells the owner once, and a passing failure tells nobody');
select ok((select body from public.erp_notifications
            where tenant_id = 'ca9e0000-0000-4000-8000-000000000001' and type = 'claude_stopped')
          like '%cuando llega el crédito nuevo%',
  'and says when the credit comes back');

-- El tope, como 429 del nivel o como el del espacio: otro motivo, otro aviso.
insert into public.assistant_provider_attempts (
  tenant_id, actor_user_id, run_id, attempt_no, provider, model, model_role, status,
  error_code, estimated_cost_microusd, started_at, completed_at, created_at
) values
  ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000012',
   'ca9e0000-0000-4000-8000-000000000111', 6, 'anthropic', 'claude-opus-5-5', 'deep', 'failed',
   'provider_rejected_429_spend_limit_reached', 0, now(), now(), now());
select ok((select body from public.erp_notifications
            where tenant_id = 'ca9e0000-0000-4000-8000-000000000001' and type = 'claude_stopped'
              and data->>'stop' = 'spend_limit_reached')
          like '%cuando se reinicia el tope%',
  'reaching the cap tells the owner when it resets');
-- Los chats chocan con el mismo tope el mismo día: no se repite el aviso.
select public.chat_review_notify_failure_internal('ca9e0000-0000-4000-8000-000000000001', 'tope_mensual');
select is((select count(*)::int from public.erp_notifications
            where tenant_id = 'ca9e0000-0000-4000-8000-000000000001'
              and type in ('claude_stopped', 'chat_review_stopped')),
  2, 'the chats hitting the same cap the same day add no second notice');
select public.chat_review_notify_failure_internal('ca9e0000-0000-4000-8000-000000000001', 'clave_invalida');
select is((select count(*)::int from public.erp_notifications
            where tenant_id = 'ca9e0000-0000-4000-8000-000000000001' and type = 'chat_review_stopped'),
  1, 'a broken key still has its own chats notice');

-- Una tarea del ERP en un taller sin dueño en el ERP: el aviso queda para el
-- personal, sin teléfono.
set local role service_role;
select is(public.ai_claude_stopped_v1('ca9e0000-0000-4000-8000-000000000021', 'spend_limit_reached'), true,
  'an ERP task raises the notice in the caller''s shop');
select is(public.ai_claude_stopped_v1('ca9e0000-0000-4000-8000-000000000099', 'spend_limit_reached'), false,
  'a person without a shop raises nothing');
select is(public.ai_claude_stopped_v1('ca9e0000-0000-4000-8000-000000000021', 'rate_limited'), false,
  'only the two money stops are notices');
reset role;
select is((select count(*)::int || ':' || coalesce(max(recipient_user_id::text), 'everyone')
             from public.erp_notifications
            where tenant_id = 'ca9e0000-0000-4000-8000-000000000002' and type = 'claude_stopped'),
  '1:everyone', 'without an owner in the ERP the notice is for the staff');

-- Un tope alcanzado en los chats se dice a la primera.
insert into public.chat_reviews (tenant_id, conversation_id, state, to_sequence, model, error_code,
  dispatched_at, finished_at)
values ('ca9e0000-0000-4000-8000-000000000001', 'ca9e0000-0000-4000-8000-000000000201',
  'failed', 4, 'claude-sonnet-5-5', 'tope_mensual', now(), now() + interval '1 second');
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'ca9e0000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'ca9e0000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is(public.chat_review_overview_v1('ca9e0000-0000-4000-8000-000000000001') -> 'failure' ->> 'code',
  'tope_mensual', 'the chats page says the cap was reached at the first failure');
reset role;

select * from finish();
rollback;
