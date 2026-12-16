begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- El examen de lo pendiente (20261217030000): corre con hechos guardados, no toca
-- ningún pendiente, da las notas, y lo que una persona volvió a abrir entra solo.
-- Todo es sintético y se deshace.
update public.whatsapp_outbox_runtime set enabled = false;
delete from public.company_settings where key in ('chat_review_mode', 'agent_open_checks_mode');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e410000-0000-4000-8000-000000000001', 'Examen A', 'examen-a@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('5e410000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-examen@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '5e410000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e410000-0000-4000-8000-000000000091', '5e410000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values ('5e410000-0000-4000-8000-000000000001', 'chat_review_mode', 'shadow');
insert into public.chat_review_runtime (singleton, enabled, endpoint) values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true;

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('5e410000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '5e410000-0000-4000-8000-000000000001'::uuid $$;

select is((select count(*)::integer from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) a
            where has_table_privilege(r, 'public.agent_open_cases', a)), 0, 'el examen trae conversaciones: nadie lo lee directo');
select is((select string_agg(p.proname || ':' || r, ', ') from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
            where p.pronamespace = 'public'::regnamespace
              and p.proname in ('agent_open_facts_for_internal', 'agent_open_facts_internal', 'replay_agent_open_cases', 'agent_open_exam_internal')
              and has_function_privilege(r, p.oid, 'execute')), null, 'ni lo corre');

-- Un cliente con siete trabajos: el que nombra el pendiente es el más antiguo.
insert into public.customers (id, tenant_id, name) values (pg_temp.id(1, 1), pg_temp.a(), 'Cliente de examen');
set local session_replication_role = replica;
insert into public.bikes (id, tenant_id, customer_id, brand, model, created_at, updated_at)
values (pg_temp.id(6, 1), pg_temp.a(), pg_temp.id(1, 1), 'Marca', 'Modelo', now() - interval '90 days', now() - interval '1 hour');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status, quotation_status, created_at, updated_at, status_updated_at)
select pg_temp.id(2, n), pg_temp.a(), pg_temp.id(1, 1), pg_temp.id(6, 1), 'PG-E' || n, 'service', 'service', 'bike', 'EN_CURSO', 'pending',
       now() - make_interval(days => 40 - n), now() - interval '20 days', now() - interval '20 days'
  from generate_series(1, 7) n;
insert into public.smart_tasks (id, tenant_id, title, status, task_kind, visibility, created_by, linked_job_id, created_at, updated_at)
values (pg_temp.id(9, 1), pg_temp.a(), 'Corregir la ficha', 'pending', 'task', 'team', null, pg_temp.id(2, 1), now() - interval '2 hours', now() - interval '2 hours');
set local session_replication_role = origin;

select is((select count(*)::integer from jsonb_array_elements(public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 1))->'trabajos')), 5, 'van cinco trabajos');
select ok((select exists (select 1 from jsonb_array_elements(public.agent_open_facts_internal(pg_temp.a(), 'customer:' || pg_temp.id(1, 1))->'trabajos') t where t->>'numero' = 'PG-E1')),
  'y el que nombra el pendiente, siempre');

-- Dos preguntas: una que había que cerrar y una que no.
insert into public.agent_open_cases (id, tenant_id, facts, expected, source, note) values
  (pg_temp.id(20, 1), pg_temp.a(), jsonb_build_object('pendientes', jsonb_build_array(jsonb_build_object('id', pg_temp.id(9, 1), 'titulo', 'Guardada hecha'))), jsonb_build_object(pg_temp.id(9, 1), 'done'), 'history', 'hecha'),
  (pg_temp.id(20, 2), pg_temp.a(), jsonb_build_object('pendientes', jsonb_build_array(jsonb_build_object('id', pg_temp.id(9, 1), 'titulo', 'Guardada a medias'))), jsonb_build_object(pg_temp.id(9, 1), 'open'), 'history', 'a medias'),
  (pg_temp.id(20, 3), pg_temp.a(), '{}', '{}', 'history', 'retirada');
update public.agent_open_cases set retired_at = now() where id = pg_temp.id(20, 3);
select is(public.replay_agent_open_cases(pg_temp.a(), 'claude-opus-5-5'), 2, 'se preguntan las vigentes');
select is((select array_agg(distinct asked_model) from public.agent_open_checks where case_id is not null), array['claude-opus-5-5'], 'con el modelo que se pidió');

update public.agent_open_checks set token_hash = encode(extensions.digest('llave', 'sha256'), 'hex');
create function pg_temp.answer(p_case integer, p_said text) returns jsonb language plpgsql as $$
declare v_check uuid; v_facts jsonb; v_out jsonb;
begin
  select id into v_check from public.agent_open_checks where case_id = pg_temp.id(20, p_case);
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_facts := public.redeem_agent_open_check(v_check, 'llave');
  v_out := public.finish_agent_open_check(v_check, jsonb_build_object('pendientes', jsonb_build_array(jsonb_build_object(
    'id', pg_temp.id(9, 1), 'estado', p_said, 'prueba', 'Se vio', 'cuando', to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI'), 'falta', ''))), '{}', 'claude-opus-5-5', 0.01, null);
  perform set_config('request.jwt.claims', '{}', true);
  return v_facts || v_out;
end $$;
select is(pg_temp.answer(1, 'hecho') #>> '{hechos,pendientes,0,titulo}', 'Guardada hecha', 'recibe los hechos guardados, no los de ahora');
select is(pg_temp.answer(2, 'hecho')->>'state', 'exam', 'y la respuesta queda como examen');
select is((select status from public.smart_tasks where id = pg_temp.id(9, 1)), 'pending', 'el pendiente de verdad no se toca');
select is((select count(*)::integer from public.agent_open_verdicts), 0, 'ni queda como visto');
select results_eq($$ select note, expected, said, right_answer, false_close from public.agent_open_exam_internal(pg_temp.a(), now() - interval '1 hour') order by note $$,
  $$ values ('a medias', 'open', 'done', false, true), ('hecha', 'done', 'done', true, false) $$, 'cerrar lo que no estaba hecho es el error que se cuenta aparte');

-- El examen no cuenta como haber mirado al cliente.
insert into public.agent_open_checks (tenant_id, subject, mode, state, moved_at, case_id)
values (pg_temp.a(), 'customer:' || pg_temp.id(1, 1), 'shadow', 'done', now(), pg_temp.id(20, 1));
select is((select count(*)::integer from public.agent_open_due_internal(pg_temp.a(), null, false)), 1, 'el cliente sigue por mirar');

-- Lo que una persona vuelve a abrir entra al examen.
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at) values (pg_temp.id(21, 1), pg_temp.a(), 'customer:' || pg_temp.id(1, 1), 'on', 'done', now());
insert into public.agent_open_verdicts (id, tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, proof, applied_at)
values (pg_temp.id(22, 1), pg_temp.a(), pg_temp.id(21, 1), 'task', pg_temp.id(9, 1), 'Corregir la ficha', true, 'done', 'La ficha cambió', now());
update public.smart_tasks set status = 'completed' where id = pg_temp.id(9, 1);
select set_config('request.jwt.claims', '{"sub":"5e410000-0000-4000-8000-000000000091","role":"authenticated"}', true),
       set_config('request.jwt.claim.sub', '5e410000-0000-4000-8000-000000000091', true);
select lives_ok($$ select public.agent_open_reopen_v1(pg_temp.id(22, 1)) $$, 'una persona lo vuelve a abrir');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select is((select expected->>pg_temp.id(9, 1)::text || ' · ' || note from public.agent_open_cases where source = 'reopened'), 'open · Corregir la ficha · La ficha cambió', 'y queda como pregunta para la próxima vez');
select ok((select facts #>> '{pendientes,0,titulo}' = 'Corregir la ficha' from public.agent_open_cases where source = 'reopened'), 'con los hechos de ese momento');

select * from finish();
rollback;
