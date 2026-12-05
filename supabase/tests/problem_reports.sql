-- Reportes de problemas (20261205003000): el asistente prepara, quien reportó
-- aprueba, el vigilante del Mac toma, avanza y termina, y quien reportó dice
-- si quedó bien.
begin;

select no_plan();

select has_table('public', 'problem_reports', 'the report table exists');
select has_function('public', 'assistant_prepare_problem_report_v1',
  array['text','text','text','jsonb','jsonb','uuid','integer','text','text'],
  'the assistant can prepare a report');
select has_function('private', 'problem_report_claim_v1', array['uuid','text','integer'],
  'the Mac watcher can claim a report');
select ok(
  has_function_privilege('authenticated',
    'public.assistant_prepare_problem_report_v1(text,text,text,jsonb,jsonb,uuid,integer,text,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.problem_report_feedback_v1(uuid,text,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.assistant_apply_problem_report_approval_v1(uuid,text,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'private.problem_report_claim_v1(uuid,text,integer)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.problem_report_feedback_v1(uuid,text,text)', 'EXECUTE')
  and not has_table_privilege('authenticated', 'public.problem_reports', 'INSERT')
  and not has_table_privilege('authenticated', 'public.problem_reports', 'UPDATE'),
  'the app prepares, approves and gives feedback; only the database credential claims');

-- Un taller, quien reporta (mecánico), el dueño (admin, owner_email) y otra
-- persona que no administra.
insert into public.tenants (id, shop_name, owner_email, timezone)
values ('a1880000-0000-4000-8000-000000000001', 'Report tenant',
  'owner-report@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('a1880000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'reporter-report@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('a1880000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'owner-report@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('a1880000-0000-4000-8000-000000000013', 'authenticated', 'authenticated',
   'other-report@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions) values
  ('a1880000-0000-4000-8000-000000000011', 'a1880000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb),
  ('a1880000-0000-4000-8000-000000000012', 'a1880000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb),
  ('a1880000-0000-4000-8000-000000000013', 'a1880000-0000-4000-8000-000000000001', 'cashier', '{}'::jsonb);

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1880000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1880000-0000-4000-8000-000000000011', true);

create temp table report_authority(payload jsonb);
create temp table report_preview(payload jsonb);
create temp table report_preview_again(payload jsonb);
create temp table report_discard_preview(payload jsonb);
create temp table report_commit(payload jsonb);
create temp table report_visible(who text, n integer);
grant insert, select on report_authority, report_preview, report_preview_again,
  report_discard_preview, report_commit, report_visible to authenticated;

set local role authenticated;
insert into report_authority select public.assistant_get_authority_v1();
reset role;

insert into public.assistant_threads (
  id, tenant_id, actor_user_id, authority_role, authority_fingerprint
) values ('a1880000-0000-4000-8000-000000000101', 'a1880000-0000-4000-8000-000000000001',
  'a1880000-0000-4000-8000-000000000011', 'mechanic',
  (select payload->>'authorityFingerprint' from report_authority));
insert into public.assistant_runs (
  id, tenant_id, actor_user_id, thread_id, run_no, client_request_id,
  request_hash, model_role, status, authority_role, authority_fingerprint,
  turn_budget, provider_attempt_budget, tool_call_budget, max_output_tokens
) values ('a1880000-0000-4000-8000-000000000111', 'a1880000-0000-4000-8000-000000000001',
  'a1880000-0000-4000-8000-000000000011', 'a1880000-0000-4000-8000-000000000101', 1,
  'a1880000-0000-4000-8000-000000000121', repeat('1', 64), 'deep', 'running', 'mechanic',
  (select payload->>'authorityFingerprint' from report_authority), 5, 12, 8, 2048);
insert into public.assistant_provider_attempts (
  id, tenant_id, actor_user_id, run_id, attempt_no, provider, model,
  model_role, status, finish_reason, provider_request_hash, response_hash,
  started_at, completed_at
) values ('a1880000-0000-4000-8000-000000000131', 'a1880000-0000-4000-8000-000000000001',
  'a1880000-0000-4000-8000-000000000011', 'a1880000-0000-4000-8000-000000000111', 1,
  'anthropic', 'claude-test', 'deep', 'succeeded', 'tool_calls',
  repeat('3', 64), repeat('4', 64), now(), now());

-- El modelo prepara; la misma llamada devuelve la misma aprobación.
set local role authenticated;
insert into report_preview select public.assistant_prepare_problem_report_v1(
  'broken', 'Nada pide la fecha de entrega',
  'Después del diagnóstico nada pide poner la fecha de entrega y los trabajos no aparecen en el calendario.',
  '["16 de 19 trabajos abiertos sin fecha", "El calendario muestra bien los 3 con fecha"]'::jsonb,
  '{"screen":"Taller › Calendario","route":"/bikeshop/calendar","appVersion":"1.0.74+613","platform":"macos"}'::jsonb,
  'a1880000-0000-4000-8000-000000000111', 1, repeat('7', 64), repeat('8', 64));
insert into report_preview_again select public.assistant_prepare_problem_report_v1(
  'broken', 'Nada pide la fecha de entrega',
  'Después del diagnóstico nada pide poner la fecha de entrega y los trabajos no aparecen en el calendario.',
  '["16 de 19 trabajos abiertos sin fecha", "El calendario muestra bien los 3 con fecha"]'::jsonb,
  '{"screen":"Taller › Calendario","route":"/bikeshop/calendar","appVersion":"1.0.74+613","platform":"macos"}'::jsonb,
  'a1880000-0000-4000-8000-000000000111', 1, repeat('7', 64), repeat('8', 64));
insert into report_discard_preview select public.assistant_prepare_problem_report_v1(
  'idea', 'Otra idea', 'Una idea que al final no se reporta.', '[]'::jsonb,
  '{"screen":"Inicio","route":"/","appVersion":"1.0.74","platform":"android"}'::jsonb,
  'a1880000-0000-4000-8000-000000000111', 1, repeat('9', 64), repeat('a', 64));
reset role;

select is((select payload #>> '{items,0,action}' from report_preview), 'create_problem_report',
  'preparing leaves a report approval');
select is((select payload #>> '{items,0,approvalId}' from report_preview_again),
  (select payload #>> '{items,0,approvalId}' from report_preview),
  'the same model call returns the same approval');
select is((select count(*)::integer from public.problem_reports
  where tenant_id = 'a1880000-0000-4000-8000-000000000001'), 0,
  'preparing never creates the report');

set local role authenticated;
select throws_ok($$
  select public.assistant_prepare_problem_report_v1(
    'broken', 'Nada pide la fecha', 'Después del diagnóstico nada pide la fecha.',
    '[]'::jsonb, '{"screen":"Taller","route":"sin barra","appVersion":"1.0.74","platform":"macos"}'::jsonb,
    'a1880000-0000-4000-8000-000000000111', 1, repeat('b', 64), repeat('c', 64))
$$, '22023', null, 'a context the app did not build is refused');
select throws_ok($$
  select public.assistant_prepare_problem_report_v1(
    'broken', 'Nada pide la fecha', 'Después del diagnóstico nada pide la fecha.',
    '["una línea de evidencia que es demasiado larga para caber en la tarjeta del reporte de verdad"]'::jsonb,
    '{"screen":"Taller","route":"/","appVersion":"1.0.74","platform":"macos"}'::jsonb,
    'a1880000-0000-4000-8000-000000000111', 1, repeat('d', 64), repeat('e', 64))
$$, '22023', null, 'evidence that does not fit the card is refused');
reset role;

-- «Sí, ese es el problema».
update public.assistant_runs set status = 'succeeded', completed_at = now()
where id = 'a1880000-0000-4000-8000-000000000111';
set local role authenticated;
insert into report_commit select public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from report_preview),
  'approve', 'a1880000-0000-4000-8000-000000000151');
select is((public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from report_discard_preview),
  'discard', 'a1880000-0000-4000-8000-000000000152')) ->> 'approvalState',
  'discarded', '«No, falta algo» discards without a report');
reset role;

select is((select payload ->> 'action' from report_commit), 'create_problem_report',
  'the generic approval command delegates to the report');
select is((select payload #>> '{result,reportNo}' from report_commit), '1',
  'the first report of the shop is number 1');
select is((select count(*)::integer from public.problem_reports
  where tenant_id = 'a1880000-0000-4000-8000-000000000001'), 1,
  'only the approved report exists');
select is((select status || '|' || reporter_name || '|' || (timeline #>> '{0,kind}') || '|' || (context ->> 'route')
  from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
  'agreed|reporter-report|agreed|/bikeshop/calendar',
  'the report starts agreed, named and with the context the app sent');
select is((select count(*)::integer from public.assistant_tool_receipts
  where run_id = 'a1880000-0000-4000-8000-000000000111' and tool_name = 'create_problem_report'
    and approval_used and read_back_verified), 1,
  'approving leaves its receipt');

-- Quién lo ve.
set local role authenticated;
insert into report_visible select 'reporter', count(*)::integer from public.problem_reports;
reset role;
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1880000-0000-4000-8000-000000000013', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1880000-0000-4000-8000-000000000013', true);
set local role authenticated;
insert into report_visible select 'other', count(*)::integer from public.problem_reports;
reset role;
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1880000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1880000-0000-4000-8000-000000000012', true);
set local role authenticated;
insert into report_visible select 'owner', count(*)::integer from public.problem_reports;
reset role;
select is((select string_agg(who || '=' || n, ',' order by who) from report_visible),
  'other=0,owner=1,reporter=1',
  'the reporter and whoever runs the shop see it; nobody else');

-- El vigilante toma, avanza y termina.
select is((private.problem_report_claim_v1('a1880000-0000-4000-8000-000000000001', 'mac-test', 180)) ->> 'title',
  'Nada pide la fecha de entrega', 'the watcher claims the agreed report');
select is((select status || '|' || claimed_by || '|' || attempts from public.problem_reports
  where tenant_id = 'a1880000-0000-4000-8000-000000000001'), 'in_review|mac-test|1',
  'a claimed report is in review by that worker');
select is(private.problem_report_claim_v1('a1880000-0000-4000-8000-000000000001', 'mac-test', 180), null,
  'nothing else is waiting');
select throws_ok($$
  select private.problem_report_progress_v1('a1880000-0000-4000-8000-000000000001',
    (select id from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
    'otro-mac', 'cause_found', 'No es mío')
$$, '42501', null, 'another worker cannot write on a report it did not claim');
select is((private.problem_report_progress_v1('a1880000-0000-4000-8000-000000000001',
    (select id from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
    'mac-test', 'cause_found', 'El diagnóstico se guarda sin pedir la fecha')) #>> '{timeline,2,kind}',
  'cause_found', 'a progress step is shown in order');
select is((private.problem_report_finish_v1('a1880000-0000-4000-8000-000000000001',
    (select id from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
    'mac-test', 'resolved', 'Desde la 1.0.75 el diagnóstico pide la fecha.', '1.0.75')) ->> 'status',
  'resolved', 'finishing resolves the report');
select is((select count(*)::integer from public.erp_notifications
  where tenant_id = 'a1880000-0000-4000-8000-000000000001' and type = 'problem_report_resolved'
    and recipient_user_id in ('a1880000-0000-4000-8000-000000000011', 'a1880000-0000-4000-8000-000000000012')), 2,
  'the reporter and the owner are told');

-- Quien reportó dice que todavía falla: vuelve a esperar a Claude.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1880000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1880000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is((public.problem_report_feedback_v1(
    (select id from public.problem_reports), 'still_failing', 'En el teléfono no aparece')) ->> 'status',
  'agreed', '«Todavía falla» reopens the report');
reset role;
select is((select timeline #>> '{-1,kind}' || '|' || (timeline #>> '{-1,text}') || '|' || coalesce(reply, '-')
  from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
  'reopened|En el teléfono no aparece|-', 'the reopening keeps what the reporter said');

select is((private.problem_report_claim_v1('a1880000-0000-4000-8000-000000000001', 'mac-test', 180)) ->> 'feedbackNote',
  'En el teléfono no aparece', 'the next review reads what still fails');
select is((private.problem_report_finish_v1('a1880000-0000-4000-8000-000000000001',
    (select id from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
    'mac-test', 'answered', 'En el teléfono se ve en la pestaña Calendario.', null)) ->> 'status',
  'answered', 'a report can be answered without a change');
set local role authenticated;
select is((public.problem_report_feedback_v1((select id from public.problem_reports), 'ok', null)) ->> 'feedback',
  'ok', '«Sí, quedó bien» closes it');
reset role;

-- Tres revisiones abandonadas: falla y avisa.
update public.problem_reports set status = 'agreed', attempts = 3, closed_at = null, reply = null,
  feedback = null, feedback_at = null, resolved_version = null
where tenant_id = 'a1880000-0000-4000-8000-000000000001';
select is(private.problem_report_claim_v1('a1880000-0000-4000-8000-000000000001', 'mac-test', 180), null,
  'a report reviewed three times is not taken again');
select is((select status from public.problem_reports where tenant_id = 'a1880000-0000-4000-8000-000000000001'),
  'failed', 'it fails and waits for a person');

select * from finish();
rollback;
