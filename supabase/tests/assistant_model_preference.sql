-- 20261205050000: el modelo que elige cada persona, en la base y no en la
-- cuenta.
begin;

select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c5e20000-0000-4000-8000-000000000001', 'Preference tenant', 'owner-pref@example.invalid', 'America/Santiago'),
  ('c5e20000-0000-4000-8000-000000000002', 'Other pref tenant', 'other-pref@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c5e20000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'mechanic-pref@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('c5e20000-0000-4000-8000-000000000021', 'authenticated', 'authenticated',
   'other-pref@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('c5e20000-0000-4000-8000-000000000011', 'c5e20000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('c5e20000-0000-4000-8000-000000000021', 'c5e20000-0000-4000-8000-000000000002', 'admin', '{}'::jsonb);

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5e20000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5e20000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is(public.assistant_preferences_v1(), '{}'::jsonb, 'nobody chose yet');
select is(public.assistant_model_choice_set_v1('fast') ->> 'modelRole', 'fast', 'a mechanic chooses the fast model');
select is(public.assistant_preferences_v1() ->> 'modelRole', 'fast', 'and finds it again');
select is(public.assistant_model_choice_set_v1('deep') ->> 'modelRole', 'deep', 'choosing again replaces it');
select is(public.assistant_preferences_v1() ->> 'modelRole', 'deep', 'one choice per person');
select throws_ok($$ select public.assistant_model_choice_set_v1('claude-opus-9') $$, '22023', null,
  'only the two roles, never a model name');
select throws_ok($$ select * from public.assistant_preferences $$, '42501', null,
  'the table is read only through the function');
reset role;

select is((select raw_user_meta_data from auth.users where id = 'c5e20000-0000-4000-8000-000000000011'),
  '{}'::jsonb, 'the account is never touched');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c5e20000-0000-4000-8000-000000000021', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c5e20000-0000-4000-8000-000000000021', true);
set local role authenticated;
select is(public.assistant_preferences_v1(), '{}'::jsonb, 'another shop sees nothing of it');
reset role;

set local role anon;
select throws_ok($$ select public.assistant_preferences_v1() $$, '42501', null, 'not without a session');
reset role;

select * from finish();
rollback;
