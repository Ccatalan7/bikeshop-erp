-- 20261205070000: Haiku 5.5 ('light') y Fable 5.2 ('frontier') como opciones
-- del selector del asistente.
begin;

select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c5e30000-0000-4000-8000-000000000001', 'Roles tenant', 'owner-roles@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c5e30000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'owner-roles@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('c5e30000-0000-4000-8000-000000000011', 'c5e30000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb);

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5e30000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5e30000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is(public.assistant_model_choice_set_v1('frontier') ->> 'modelRole', 'frontier',
  'a person chooses the most capable model');
select is(public.assistant_preferences_v1() ->> 'modelRole', 'frontier', 'and finds it again');
select is(public.assistant_model_choice_set_v1('light') ->> 'modelRole', 'light',
  'or the cheapest one');
select throws_ok($$ select public.assistant_model_choice_set_v1('vision') $$, '22023', null,
  'reading images is not a choice');
reset role;

-- Una respuesta y su intento pueden quedar con los roles nuevos.
insert into public.assistant_threads (id, tenant_id, actor_user_id, authority_role, authority_fingerprint) values
  ('c5e30000-0000-4000-8000-000000000101', 'c5e30000-0000-4000-8000-000000000001',
   'c5e30000-0000-4000-8000-000000000011', 'admin', repeat('a', 64));
select lives_ok($$
  insert into public.assistant_runs (
    id, tenant_id, actor_user_id, thread_id, run_no, client_request_id,
    request_hash, model_role, status, authority_role, authority_fingerprint,
    turn_budget, provider_attempt_budget, tool_call_budget, max_output_tokens
  ) values (
    'c5e30000-0000-4000-8000-000000000111', 'c5e30000-0000-4000-8000-000000000001',
    'c5e30000-0000-4000-8000-000000000011', 'c5e30000-0000-4000-8000-000000000101', 1,
    'c5e30000-0000-4000-8000-000000000121', repeat('1', 64), 'frontier', 'succeeded', 'admin',
    repeat('a', 64), 5, 12, 8, 2048)
$$, 'an answer can come from Fable');
select lives_ok($$
  insert into public.assistant_provider_attempts (
    tenant_id, actor_user_id, run_id, attempt_no, provider, model, model_role, status,
    finish_reason, estimated_cost_microusd, started_at, completed_at
  ) values (
    'c5e30000-0000-4000-8000-000000000001', 'c5e30000-0000-4000-8000-000000000011',
    'c5e30000-0000-4000-8000-000000000111', 1, 'anthropic', 'claude-fable-5-2', 'frontier',
    'succeeded', 'stop', 1, now(), now())
$$, 'and its attempt keeps the role');
select throws_ok($$
  update public.assistant_runs set model_role = 'mythos'
   where id = 'c5e30000-0000-4000-8000-000000000111'
$$, '23514', null, 'a role outside the list is still refused');
select ok(pg_get_functiondef('public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure)
  like '%''light'', ''frontier''%', 'a run may start with the new roles');

select * from finish();
rollback;
