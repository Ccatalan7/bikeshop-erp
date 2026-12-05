-- 20261205040000: el medidor de créditos de Claude y el modelo de cada
-- respuesta del asistente.
begin;

select no_plan();

-- El ciclo va de la medianoche local de un día de crédito a la del siguiente;
-- el 31 cae el último día de un mes más corto.
select is((select cycle_start from private.ai_credit_cycle(25, '2026-12-04 12:00:00-03', 'America/Santiago')),
  '2026-11-25 00:00:00-03'::timestamptz, 'on the 4th the cycle started on the 25th of last month');
select is((select next_credit_at from private.ai_credit_cycle(25, '2026-12-04 12:00:00-03', 'America/Santiago')),
  '2026-12-25 00:00:00-03'::timestamptz, 'and the next credit arrives on the 25th');
select is((select cycle_start from private.ai_credit_cycle(25, '2026-12-25 00:30:00-03', 'America/Santiago')),
  '2026-12-25 00:00:00-03'::timestamptz, 'on the credit day the new cycle has begun');
select is((select cycle_start || '|' || next_credit_at
             from private.ai_credit_cycle(31, '2027-02-15 12:00:00-03', 'America/Santiago')),
  '2027-01-31 00:00:00-03'::timestamptz || '|' || '2027-02-28 00:00:00-03'::timestamptz,
  'a credit on the 31st falls on the last day of February');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c5e10000-0000-4000-8000-000000000001', 'Credit tenant', 'owner-credit@example.invalid', 'America/Santiago'),
  ('c5e10000-0000-4000-8000-000000000002', 'Other tenant', 'owner-other@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c5e10000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'mechanic-credit@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('c5e10000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'owner-credit@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('c5e10000-0000-4000-8000-000000000021', 'authenticated', 'authenticated',
   'owner-other@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('c5e10000-0000-4000-8000-000000000011', 'c5e10000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('c5e10000-0000-4000-8000-000000000012', 'c5e10000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb),
  ('c5e10000-0000-4000-8000-000000000021', 'c5e10000-0000-4000-8000-000000000002', 'admin', '{}'::jsonb);

-- Lo que gastó el taller: una respuesta del dueño (un intento bueno con Opus
-- y uno fallido), una del mecánico con Sonnet, una de hace 40 días, un intento
-- antiguo de Gemini y una revisión de un chat.
insert into public.assistant_threads (id, tenant_id, actor_user_id, authority_role, authority_fingerprint) values
  ('c5e10000-0000-4000-8000-000000000101', 'c5e10000-0000-4000-8000-000000000001',
   'c5e10000-0000-4000-8000-000000000012', 'admin', repeat('a', 64)),
  ('c5e10000-0000-4000-8000-000000000102', 'c5e10000-0000-4000-8000-000000000001',
   'c5e10000-0000-4000-8000-000000000011', 'mechanic', repeat('b', 64));
insert into public.assistant_runs (
  id, tenant_id, actor_user_id, thread_id, run_no, client_request_id,
  request_hash, model_role, status, authority_role, authority_fingerprint,
  turn_budget, provider_attempt_budget, tool_call_budget, max_output_tokens, created_at
) values
  ('c5e10000-0000-4000-8000-000000000111', 'c5e10000-0000-4000-8000-000000000001',
   'c5e10000-0000-4000-8000-000000000012', 'c5e10000-0000-4000-8000-000000000101', 1,
   'c5e10000-0000-4000-8000-000000000121', repeat('1', 64), 'deep', 'succeeded', 'admin',
   repeat('a', 64), 5, 12, 8, 2048, now()),
  ('c5e10000-0000-4000-8000-000000000112', 'c5e10000-0000-4000-8000-000000000001',
   'c5e10000-0000-4000-8000-000000000012', 'c5e10000-0000-4000-8000-000000000101', 2,
   'c5e10000-0000-4000-8000-000000000122', repeat('2', 64), 'deep', 'succeeded', 'admin',
   repeat('a', 64), 5, 12, 8, 2048, now() - interval '40 days'),
  ('c5e10000-0000-4000-8000-000000000113', 'c5e10000-0000-4000-8000-000000000001',
   'c5e10000-0000-4000-8000-000000000011', 'c5e10000-0000-4000-8000-000000000102', 1,
   'c5e10000-0000-4000-8000-000000000123', repeat('3', 64), 'fast', 'succeeded', 'mechanic',
   repeat('b', 64), 5, 12, 8, 2048, now());
insert into public.assistant_provider_attempts (
  tenant_id, actor_user_id, run_id, attempt_no, provider, model, model_role, status,
  finish_reason, error_code, estimated_cost_microusd, started_at, completed_at, created_at
) values
  ('c5e10000-0000-4000-8000-000000000001', 'c5e10000-0000-4000-8000-000000000012',
   'c5e10000-0000-4000-8000-000000000111', 1, 'anthropic', 'claude-opus-5-5', 'deep', 'succeeded',
   'stop', null, 778141, now(), now(), now()),
  ('c5e10000-0000-4000-8000-000000000001', 'c5e10000-0000-4000-8000-000000000012',
   'c5e10000-0000-4000-8000-000000000111', 2, 'anthropic', 'claude-sonnet-5-5', 'deep', 'failed',
   null, 'provider_unavailable', 0, now(), now(), now()),
  ('c5e10000-0000-4000-8000-000000000001', 'c5e10000-0000-4000-8000-000000000012',
   'c5e10000-0000-4000-8000-000000000112', 1, 'anthropic', 'claude-opus-5-5', 'deep', 'succeeded',
   'stop', null, 5000000, now() - interval '40 days', now() - interval '40 days', now() - interval '40 days'),
  ('c5e10000-0000-4000-8000-000000000001', 'c5e10000-0000-4000-8000-000000000012',
   'c5e10000-0000-4000-8000-000000000112', 2, 'gemini', 'gemini-2.5-flash', 'deep', 'succeeded',
   'stop', null, 999, now(), now(), now()),
  ('c5e10000-0000-4000-8000-000000000001', 'c5e10000-0000-4000-8000-000000000011',
   'c5e10000-0000-4000-8000-000000000113', 1, 'anthropic', 'claude-sonnet-5-5', 'fast', 'succeeded',
   'stop', null, 20000, now(), now(), now());

insert into public.conversations (id, tenant_id, type, channel, counterparty_type, title, status, created_by)
values ('c5e10000-0000-4000-8000-000000000201', 'c5e10000-0000-4000-8000-000000000001',
  'internal', 'internal', 'internal', 'Chat del medidor', 'active', 'c5e10000-0000-4000-8000-000000000012');
insert into public.chat_reviews (tenant_id, conversation_id, state, to_sequence, model, cost_usd, dispatched_at)
values ('c5e10000-0000-4000-8000-000000000001', 'c5e10000-0000-4000-8000-000000000201',
  'done', 3, 'claude-sonnet-5-5', 0.0123, now());

-- La función del traductor anota; nadie más puede.
set local role service_role;
select is(public.ai_usage_record_v1('c5e10000-0000-4000-8000-000000000012', 'erp_tasks',
  'claude-sonnet-5-5', 1200, 0, 0, 0, 300, 5400), true, 'the translator records a call');
select is(public.ai_usage_record_v1('c5e10000-0000-4000-8000-000000000021', 'erp_tasks',
  'claude-haiku-5-5', 10, 0, 0, 0, 1, 2), true, 'another shop records its own call');
select is(public.ai_usage_record_v1('c5e10000-0000-4000-8000-000000000099', 'erp_tasks',
  'claude-sonnet-5-5', 1, 0, 0, 0, 1, 3), false, 'a person without a shop records nothing');
reset role;
select is((select tenant_id from public.ai_usage_events where cost_microusd = 5400),
  'c5e10000-0000-4000-8000-000000000001'::uuid, 'the call lands in the caller''s shop');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5e10000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5e10000-0000-4000-8000-000000000011', true);
set local role authenticated;
select throws_ok($$
  select public.ai_usage_record_v1('c5e10000-0000-4000-8000-000000000011', 'erp_tasks',
    'claude-sonnet-5-5', 1, 0, 0, 0, 1, 1)
$$, '42501', null, 'a person cannot record usage');
select throws_ok($$ select public.ai_credit_status_v1() $$, '42501', null,
  'a mechanic does not see the credit');
select throws_ok($$ select public.ai_credit_settings_set_v1(200, 25) $$, '42501', null,
  'a mechanic does not set the credit');
select is((public.assistant_run_meta_v1(array['c5e10000-0000-4000-8000-000000000113'::uuid]) -> 0)::text,
  jsonb_build_object('runId', 'c5e10000-0000-4000-8000-000000000113', 'modelRole', 'fast',
    'model', 'claude-sonnet-5-5', 'costMicrousd', null)::text,
  'a mechanic sees the model of an own answer, never its cost');
select is(public.assistant_run_meta_v1(array['c5e10000-0000-4000-8000-000000000111'::uuid]),
  '[]'::jsonb, 'nor another person''s answer');
reset role;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5e10000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5e10000-0000-4000-8000-000000000012', true);
set local role authenticated;
select is(public.ai_credit_status_v1(), '{"configured": false}'::jsonb, 'without a plan there is no meter');
select throws_ok($$ select public.ai_credit_anchor_set_v1(150) $$, '22023', null,
  'the console balance needs the plan first');
select throws_ok($$ select public.ai_credit_settings_set_v1(200, 32) $$, '22023', null,
  'a credit day is between 1 and 31');

-- El medidor parte hoy, con el crédito hoy: lo gastado antes no se cuenta y el
-- saldo no se adivina.
select is(public.ai_credit_settings_set_v1(200,
    extract(day from now() at time zone 'America/Santiago')::integer)
    #>> '{basis}', 'unknown', 'a meter started mid-cycle does not guess the balance');
select is(public.ai_credit_status_v1() #>> '{spentMicrousd,total}', '0',
  'and counts only from when it started');
select is(public.ai_credit_status_v1() -> 'remainingMicrousd', 'null'::jsonb, 'with no remaining figure');
select is((public.assistant_run_meta_v1(array['c5e10000-0000-4000-8000-000000000111'::uuid]) -> 0 ->> 'costMicrousd'),
  null, 'an answer from before the meter shows no cost');
reset role;

-- Un medidor que ya existía al empezar el ciclo: el crédito del mes menos todo
-- lo del ciclo, por fuente.
update public.ai_credit_settings set configured_at = now() - interval '40 days'
 where tenant_id = 'c5e10000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.ai_credit_status_v1() #>> '{basis}', 'monthly', 'a whole cycle counts against the monthly credit');
select is(public.ai_credit_status_v1() -> 'spentMicrousd',
  '{"assistant": 798141, "chats": 12300, "erpTasks": 5400, "total": 815841}'::jsonb,
  'each source of this cycle, never another shop''s, Gemini''s or last cycle''s');
select is((public.ai_credit_status_v1() ->> 'remainingMicrousd')::bigint, (200000000 - 815841)::bigint,
  'the remaining credit is exact to the microdollar');
select is((public.assistant_run_meta_v1(array[
    'c5e10000-0000-4000-8000-000000000111'::uuid, 'c5e10000-0000-4000-8000-000000000113'::uuid]))::text,
  jsonb_build_array(jsonb_build_object('runId', 'c5e10000-0000-4000-8000-000000000111', 'modelRole', 'deep',
    'model', 'claude-opus-5-5', 'costMicrousd', 778141))::text,
  'the owner sees the model and the cost of an own answer, the answering attempt first');
select throws_ok(format($$ select public.assistant_run_meta_v1(array[%s]::uuid[]) $$,
    (select string_agg(quote_literal(gen_random_uuid()::text), ',') from generate_series(1, 101)))
  , '22023', null, 'at most one hundred answers per call');

-- El saldo de la Consola manda desde que se anota.
select is(public.ai_credit_anchor_set_v1(150) #>> '{basis}', 'anchor', 'the console balance becomes the basis');
select is((public.ai_credit_status_v1() ->> 'remainingMicrousd')::bigint, 150000000::bigint,
  'what was spent before it is already in it');
reset role;
set local role service_role;
select is(public.ai_usage_record_v1('c5e10000-0000-4000-8000-000000000012', 'erp_tasks',
  'claude-sonnet-5-5', 1200, 0, 0, 0, 300, 5400), true, 'a later call is recorded');
reset role;
set local role authenticated;
select is((public.ai_credit_status_v1() ->> 'remainingMicrousd')::bigint, 150000000::bigint - 5400,
  'and comes off the console balance');
select throws_ok($$ select public.ai_credit_anchor_set_v1(-1) $$, '22023', null, 'a balance is not negative');
select is(public.ai_credit_anchor_set_v1(null) #>> '{basis}', 'monthly', 'clearing it returns to the monthly credit');
reset role;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5e10000-0000-4000-8000-000000000021', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5e10000-0000-4000-8000-000000000021', true);
set local role authenticated;
select is(public.ai_credit_status_v1(), '{"configured": false}'::jsonb, 'another shop sees only its own meter');
select is(public.assistant_run_meta_v1(array['c5e10000-0000-4000-8000-000000000111'::uuid]),
  '[]'::jsonb, 'and none of this shop''s answers');
reset role;

select * from finish();
rollback;
