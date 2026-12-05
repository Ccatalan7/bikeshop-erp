-- 20261205013000: «Enviar a Claude» (sólo quien administra) y el aviso que
-- abre /reportes/<id>.
begin;

select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone)
values ('a1890000-0000-4000-8000-000000000001', 'Requeue tenant',
  'owner-requeue@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('a1890000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'mechanic-requeue@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('a1890000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'owner-requeue@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('a1890000-0000-4000-8000-000000000011', 'a1890000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('a1890000-0000-4000-8000-000000000012', 'a1890000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb);

insert into public.problem_reports (
  id, tenant_id, report_no, reported_by, reporter_name, kind, title, statement,
  status, reply, closed_at, attempts, claimed_by, timeline
) values (
  'a1890000-0000-4000-8000-000000000101', 'a1890000-0000-4000-8000-000000000001', 1,
  'a1890000-0000-4000-8000-000000000011', 'Mecánico', 'broken', 'Algo no anda',
  'Un problema que quedó esperando al dueño.', 'needs_owner',
  'Lo decide el dueño.', now(), 3, null, '[]'::jsonb
);

select is(private.problem_report_notify('a1890000-0000-4000-8000-000000000101', 'needs_owner'), 2,
  'the reporter and the owner get a notice');
select is((select string_agg(distinct route, ',') from public.erp_notifications
  where tenant_id = 'a1890000-0000-4000-8000-000000000001'),
  '/reportes/a1890000-0000-4000-8000-000000000101', 'the notice opens the report page');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1890000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1890000-0000-4000-8000-000000000011', true);
set local role authenticated;
select throws_ok($$
  select public.problem_report_requeue_v1('a1890000-0000-4000-8000-000000000101', null)
$$, '42501', null, 'a mechanic cannot send a report back to Claude');
reset role;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1890000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1890000-0000-4000-8000-000000000012', true);
set local role authenticated;
select is((public.problem_report_requeue_v1('a1890000-0000-4000-8000-000000000101', 'Sigue pasando')) ->> 'status',
  'agreed', 'the owner sends it back to Claude');
select throws_ok($$
  select public.problem_report_requeue_v1('a1890000-0000-4000-8000-000000000101', null)
$$, '42501', null, 'an open report cannot be sent again');
reset role;

select is((select status || '|' || attempts || '|' || coalesce(reply, '-') || '|' || (timeline #>> '{-1,text}')
  from public.problem_reports where id = 'a1890000-0000-4000-8000-000000000101'),
  'agreed|0|-|Sigue pasando', 'it starts again with three attempts and says why');

select * from finish();
rollback;
