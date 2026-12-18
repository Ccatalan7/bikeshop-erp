-- 20261211192000: los reportes acordados despiertan a la tarea en la nube por
-- la pasada de cada minuto; se vuelve a llamar a los 20 minutos, se llama
-- cuando vence el plazo de una sesión muerta, y a la cuarta se avisa al dueño.
begin;

select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('a1910000-0000-4000-8000-000000000001', 'Cloud tenant',
   'owner-cloud@example.invalid', 'America/Santiago'),
  ('a1910000-0000-4000-8000-000000000002', 'Other tenant',
   'owner-other@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('a1910000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'mechanic-cloud@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('a1910000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'owner-cloud@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('a1910000-0000-4000-8000-000000000021', 'authenticated', 'authenticated',
   'mechanic-other@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('a1910000-0000-4000-8000-000000000011', 'a1910000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('a1910000-0000-4000-8000-000000000012', 'a1910000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb),
  ('a1910000-0000-4000-8000-000000000021', 'a1910000-0000-4000-8000-000000000002', 'mechanic', '{}'::jsonb);

-- Solo lo que escribe esta prueba cuenta en la lista de la pasada.
delete from public.work_wakeups where worker = 'problem_reports_cloud';

insert into public.problem_reports (
  id, tenant_id, report_no, reported_by, reporter_name, kind, title, statement
) values
  ('a1910000-0000-4000-8000-000000000101', 'a1910000-0000-4000-8000-000000000001', 1,
   'a1910000-0000-4000-8000-000000000011', 'Mecánico', 'broken', 'Algo no anda',
   'Un problema acordado que espera a Claude.'),
  ('a1910000-0000-4000-8000-000000000201', 'a1910000-0000-4000-8000-000000000002', 1,
   'a1910000-0000-4000-8000-000000000021', 'Otro', 'broken', 'Otro taller',
   'Un problema de un taller sin tarea en la nube.');

select is((select count(*)::integer from public.work_wakeups where worker = 'problem_reports_cloud'), 2,
  'each report that is born agreed wakes the cloud worker');

-- Sin tarea encendida, nadie llama a nadie.
select is(public.problem_reports_cloud_next_due_internal(clock_timestamp()), null,
  'without a target nothing is due');
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '0', 'without a target nothing is fired');

insert into private.problem_report_cloud_targets (tenant_id, fire_url, token_secret) values
  ('a1910000-0000-4000-8000-000000000001',
   'https://api.anthropic.com/v1/claude_code/routines/trig_0123456789abcdef/fire',
   'claude_reports_fire_token_pgtap');
select is((select count(*)::integer from public.work_wakeups where worker = 'problem_reports_cloud'), 3,
  'turning a target on wakes the worker');
select throws_ok($$
  insert into private.problem_report_cloud_targets (tenant_id, fire_url)
  values ('a1910000-0000-4000-8000-000000000002', 'https://example.com/fire')
$$, '23514', null, 'a target only calls the routines API');

select ok(public.problem_reports_cloud_next_due_internal(clock_timestamp()) <= clock_timestamp(),
  'an agreed report of a target is due now');

-- Sin la llave en Vault: no hay llamada, pero la vuelta cuenta.
select is(public.problem_reports_cloud_run_v1(),
  '{"fired": 0, "gave_up": 0, "without_token": 1}'::jsonb,
  'without the Vault secret the call is counted but not sent');
select is((select fires || '|' || coalesce(last_error, '-') from private.problem_report_cloud_fires
  where report_id = 'a1910000-0000-4000-8000-000000000101'),
  '1|Falta el secreto claude_reports_fire_token_pgtap en Vault', 'the missing secret is named');
delete from private.problem_report_cloud_fires;

select vault.create_secret('token-de-prueba', 'claude_reports_fire_token_pgtap');

select is(public.problem_reports_cloud_run_v1(),
  '{"fired": 1, "gave_up": 0, "without_token": 0}'::jsonb,
  'the agreed report of the target is fired once; the other workshop is not');
select ok((select request_id is not null and fires = 1 from private.problem_report_cloud_fires
  where report_id = 'a1910000-0000-4000-8000-000000000101'), 'the call keeps its pg_net request');
select ok((select r.headers ->> 'Authorization' = 'Bearer token-de-prueba'
       and r.headers ->> 'anthropic-beta' = 'experimental-cc-routine-2026-04-01'
       -- La copia de producción guarda el cuerpo en jsonb, como lo leen las demás
       -- pruebas (`scripts/db/test_production_shape.sh`); pg_net lo guarda en bytea.
       and r.body ->> 'text'
           = 'Reporte N°1 (acordado): a1910000-0000-4000-8000-000000000101'
       and r.url = 'https://api.anthropic.com/v1/claude_code/routines/trig_0123456789abcdef/fire'
  from net.http_request_queue r
  join private.problem_report_cloud_fires f on f.request_id = r.id
 where f.report_id = 'a1910000-0000-4000-8000-000000000101'),
  'the call carries the token, the beta header and only the number and the id');

-- No se repite antes de los 20 minutos.
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '0', 'it is not fired again right away');
select ok(public.problem_reports_cloud_next_due_internal(clock_timestamp())
    between clock_timestamp() + interval '19 minutes' and clock_timestamp() + interval '21 minutes',
  'the clock says twenty minutes after the call');

-- Nadie lo tomó en 20 minutos: segunda y tercera llamada.
update private.problem_report_cloud_fires set fired_at = clock_timestamp() - interval '21 minutes';
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '1', 'twenty minutes without a claim: fired again');
update private.problem_report_cloud_fires set fired_at = clock_timestamp() - interval '21 minutes';
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '1', 'and a third time');
select is((select fires from private.problem_report_cloud_fires
  where report_id = 'a1910000-0000-4000-8000-000000000101'), 3, 'three calls in this round');

-- La cuarta vez se rinde y avisa.
update private.problem_report_cloud_fires set fired_at = clock_timestamp() - interval '21 minutes';
select is(public.problem_reports_cloud_run_v1(),
  '{"fired": 0, "gave_up": 1, "without_token": 0}'::jsonb, 'after three calls without a claim it gives up');
select is((select status || '|' || (timeline #>> '{-1,kind}') from public.problem_reports
  where id = 'a1910000-0000-4000-8000-000000000101'),
  'needs_owner|needs_owner', 'the report waits for the owner');
select is((select count(*)::integer from public.erp_notifications
  where tenant_id = 'a1910000-0000-4000-8000-000000000001'), 2,
  'the reporter and the owner get the notice');
select is(public.problem_reports_cloud_next_due_internal(clock_timestamp()), null,
  'a closed report is not due');

-- El dueño lo devuelve a Claude («Enviar a Claude»): los intentos vuelven a
-- cero, pero es una vuelta nueva y se llama de cero.
delete from public.work_wakeups where worker = 'problem_reports_cloud';
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1910000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1910000-0000-4000-8000-000000000012', true);
set local role authenticated;
select is((public.problem_report_requeue_v1('a1910000-0000-4000-8000-000000000101', null)) ->> 'status',
  'agreed', 'the owner sends it back to Claude');
reset role;
select is((select count(*)::integer from public.work_wakeups where worker = 'problem_reports_cloud'), 1,
  'a report that becomes agreed again wakes the worker');
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '1', 'a new round is fired at once');
select is((select fires from private.problem_report_cloud_fires
  where report_id = 'a1910000-0000-4000-8000-000000000101'), 1, 'and counts from one');

-- Una sesión lo toma: mientras su plazo corre, no se llama.
select is((private.problem_report_claim_v1('a1910000-0000-4000-8000-000000000001', 'nube:prueba', 60)) ->> 'id',
  'a1910000-0000-4000-8000-000000000101', 'a cloud session claims it');
select ok(public.problem_reports_cloud_next_due_internal(clock_timestamp())
    between clock_timestamp() + interval '59 minutes' and clock_timestamp() + interval '61 minutes',
  'while the session holds it, the clock is its lease');
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '0', 'a report in review is not fired');

-- La sesión murió sin responder: vence el plazo y se llama otra vez.
update public.problem_reports set lease_expires_at = clock_timestamp() - interval '1 minute'
 where id = 'a1910000-0000-4000-8000-000000000101';
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '1', 'an expired lease is fired again');
select is((select fires || '|' || split_part(round_key, '|', 1) from private.problem_report_cloud_fires
  where report_id = 'a1910000-0000-4000-8000-000000000101'), '1|in_review',
  'the expired lease is a round of its own');

-- Apagada la tarea, nadie llama.
update private.problem_report_cloud_targets set enabled = false;
update private.problem_report_cloud_fires set fired_at = clock_timestamp() - interval '21 minutes';
select is(public.problem_reports_cloud_next_due_internal(clock_timestamp()), null,
  'a disabled target is never due');
select is(public.problem_reports_cloud_run_v1() ->> 'fired', '0', 'a disabled target is never fired');

-- Es un trabajador más de la pasada de cada minuto.
select ok('problem_reports_cloud' = any (public.work_workers_internal()), 'the pass knows the worker');
select is(public.work_run_internal('problem_reports_cloud') ->> 'fired', '0', 'the pass runs its branch');

select * from finish();
rollback;
