-- Cada llamada a Claude dice su tarea y el medidor del mes las cuenta todas (20261231340000), con lo del taller aparte de lo que
-- probamos nosotros (20261231341000).
begin;
select plan(21);

insert into public.tenants (id, shop_name, timezone) values
  ('9f340000-0000-4000-8000-000000000001', 'Gasto A', 'America/Santiago'),
  ('9f340000-0000-4000-8000-000000000002', 'Gasto B', 'America/Santiago');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f340000-0001-4000-8000-000000000001', 'gasto-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f340000-0001-4000-8000-000000000001';
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f340000-0001-4000-8000-000000000001', '9f340000-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb);
create function pg_temp.t() returns uuid language sql immutable as $$ select '9f340000-0000-4000-8000-000000000001'::uuid $$;

-- 1. Toda tabla con costo de Claude está en la suma o tiene por qué no. Si esta prueba falla, la tabla nueva se agrega a
--    `private.ai_claude_calls`; aquí sólo entra lo que repite un gasto que ya está o no es un gasto.
select is(
  (select array_agg(distinct c.table_name::text order by c.table_name::text) from information_schema.columns c
     join information_schema.tables t using (table_schema, table_name)
    where c.table_schema in ('public', 'private') and t.table_type = 'BASE TABLE' and c.column_name ~ 'cost_(micro)?usd$'
      and not exists (select 1 from pg_proc p where p.oid = 'private.ai_claude_calls(uuid,timestamptz)'::regprocedure
                                                and p.prosrc ~ ('(public|private)\.' || c.table_name || '\M'))),
  array[
    'assistant_quota_buckets', -- suma de los intentos del asistente
    'assistant_runs',          -- lo mismo, por respuesta
    'claude_model_trials',     -- suma de las pruebas de un modelo
    'claude_model_watch',      -- un tope, no un gasto
    'today_claude_work'        -- lo que preparó, que ya está en ai_usage_events
  ], 'ninguna tabla con costo de Claude queda fuera del medidor');

-- 2. El traductor de la app anota la tarea.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
select ok(public.ai_usage_record_v1('9f340000-0001-4000-8000-000000000001', 'erp_tasks', 'claude-x', 100, 0, 0, 0, 10, 1000), 'sin tarea, como la app de antes');
select ok(public.ai_usage_record_v1('9f340000-0001-4000-8000-000000000001', 'erp_tasks', 'claude-x', 100, 0, 0, 0, 10, 2000, 'mail_reply'), 'con su tarea');
select ok(public.ai_usage_record_v1(p_user_id => '9f340000-0001-4000-8000-000000000001', p_source => 'erp_tasks', p_model => 'claude-x', p_input_tokens => 1,
  p_cache_read_tokens => 0, p_cache_write_5m_tokens => 0, p_cache_write_1h_tokens => 0, p_output_tokens => 1, p_cost_microusd => 4000, p_task => 'Mal Escrita'),
  'una tarea mal escrita no bota el gasto');
reset role;
select results_eq($$select cost_microusd, task from public.ai_usage_events where tenant_id = pg_temp.t() order by cost_microusd$$,
  $$values (1000::bigint, null::text), (2000, 'mail_reply'), (4000, null)$$, 'quedan las tres, y la mal escrita sin tarea');
select throws_ok($$insert into public.ai_usage_events (tenant_id, source, task, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd)
  values (pg_temp.t(), 'erp_tasks', 'Mal Escrita', 'claude-x', 1, 0, 0, 0, 1, 1)$$, '23514', null, 'nadie escribe una tarea de otra forma');

-- 3. Los chats de los proveedores cuentan en el mes.
insert into public.suppliers (id, tenant_id, name, is_active) values ('9f340000-0002-4000-8000-000000000001', pg_temp.t(), 'Proveedor inventado', true);
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, title, status, created_by)
values ('9f340000-0003-4000-8000-000000000001', pg_temp.t(), 'internal', 'internal', 'internal', 'Chat del gasto', 'active', '9f340000-0001-4000-8000-000000000001');
create function pg_temp.gastado() returns bigint[] language sql as $$
  select array[assistant, chats, erp_tasks] from private.ai_claude_spend(pg_temp.t(), clock_timestamp() - interval '1 hour')
$$;
select is(pg_temp.gastado(), array[0, 0, 7000]::bigint[], 'sólo lo del traductor');
insert into public.supplier_chat_reads (tenant_id, supplier_id, conversation_id, mode, state, from_sequence, to_sequence, model, cost_usd, finished_at)
values (pg_temp.t(), '9f340000-0002-4000-8000-000000000001', '9f340000-0003-4000-8000-000000000001', 'shadow', 'done', 1, 5, 'claude-x', 0.045, clock_timestamp());
select is(pg_temp.gastado(), array[0, 45000, 7000]::bigint[], 'leer el chat de un proveedor suma en los chats');
insert into public.chat_reviews (tenant_id, conversation_id, state, to_sequence, model, cost_usd, dispatched_at)
values (pg_temp.t(), '9f340000-0003-4000-8000-000000000001', 'done', 3, 'claude-x', 0.0123, clock_timestamp());
select is(pg_temp.gastado(), array[0, 57300, 7000]::bigint[], 'junto con las revisiones');
insert into public.ai_credit_settings (tenant_id, monthly_credit_microusd, credit_day, configured_at, workspace_cap_microusd)
values (pg_temp.t(), 200000000, 1, clock_timestamp() - interval '90 days', 10000000);
select is((private.ai_credit_standing(pg_temp.t()) #>> '{workspaceCap,remainingMicrousd}')::bigint, 10000000 - 64300::bigint, 'y lo que queda del mes ya los descuenta');
select is((select sum(microusd)::bigint from private.ai_claude_calls(pg_temp.t(), clock_timestamp() - interval '1 hour')), 64300::bigint, 'cada gasto, una vez');
select is((private.ai_claude_spend('9f340000-0000-4000-8000-000000000002', clock_timestamp() - interval '1 hour')).chats, 0::bigint, 'el otro taller no ve nada');

-- 4. Por tarea y por día.
create function pg_temp.dia(p_ago integer) returns date language sql as $$ select (clock_timestamp() at time zone 'America/Santiago')::date - p_ago $$;
create function pg_temp.anota(p_task text, p_micro bigint, p_at timestamptz) returns void language sql as $$
  insert into public.ai_usage_events (tenant_id, source, task, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd, created_at)
  values (pg_temp.t(), 'erp_tasks', p_task, 'claude-x', 1, 0, 0, 0, 1, p_micro, p_at)
$$;
delete from public.ai_usage_events where tenant_id = pg_temp.t();
delete from public.supplier_chat_reads where tenant_id = pg_temp.t();
delete from public.chat_reviews where tenant_id = pg_temp.t();
-- Las 23:30 y las 00:30 del taller son dos días, aunque en UTC sean el mismo.
select pg_temp.anota('aliexpress_search', 100, (pg_temp.dia(3) + time '23:30') at time zone 'America/Santiago'),
       pg_temp.anota('aliexpress_search', 200, (pg_temp.dia(2) + time '00:30') at time zone 'America/Santiago'),
       pg_temp.anota('aliexpress_search', 300, (pg_temp.dia(2) + time '18:00') at time zone 'America/Santiago'),
       pg_temp.anota(null, 50, (pg_temp.dia(2) + time '18:00') at time zone 'America/Santiago');
select results_eq($$select day, task, calls, microusd from public.ai_claude_spend_by_day_internal(pg_temp.t(), clock_timestamp() - interval '10 days') order by day, task$$,
  $$values (pg_temp.dia(3), 'aliexpress_search', 1, 100::bigint), (pg_temp.dia(2), 'aliexpress_search', 2, 500), (pg_temp.dia(2), 'sin_decir', 1, 50)$$,
  'cada tarea en el día del taller, y lo que no la dijo se nota');
select is((select count(*)::integer from public.ai_claude_spend_by_day_internal('9f340000-0000-4000-8000-000000000002', clock_timestamp() - interval '10 days')), 0, 'el otro taller, vacío');
delete from public.ai_usage_events where tenant_id = pg_temp.t();
select pg_temp.anota('today_say', 10, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC'),
       pg_temp.anota('today_say', 20, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC' - interval '1 second');
select is((select sum(microusd)::bigint from public.ai_claude_spend_by_day_internal(pg_temp.t())), 10::bigint, 'sin fecha, desde que partió el mes de la Consola');

-- 5. Lo nuestro, aparte: exámenes, chats viejos contestados otra vez y lo que se pide desde la cuenta general, sin ficha de trabajador.
--    La persona 1 es esa cuenta; la 2 tiene su ficha; la 3 ya no está en el taller.
delete from public.ai_usage_events where tenant_id = pg_temp.t();
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f340000-0001-4000-8000-000000000002', 'gasto-b@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f340000-0001-4000-8000-000000000002';
insert into public.employees (id, tenant_id, first_name, last_name) values ('9f340000-0004-4000-8000-000000000001', pg_temp.t(), 'Persona', 'Inventada');
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions, employee_id) values
  ('9f340000-0001-4000-8000-000000000002', pg_temp.t(), 'mechanic', true, '{}'::jsonb, '9f340000-0004-4000-8000-000000000001');
create function pg_temp.quien(p_n integer) returns uuid language sql immutable as $$ select ('9f340000-0001-4000-8000-00000000000' || p_n)::uuid $$;

insert into public.assistant_threads (id, tenant_id, actor_user_id, authority_role, authority_fingerprint)
select ('9f340000-0005-4000-8000-00000000000' || n)::uuid, pg_temp.t(), pg_temp.quien(n), 'admin', repeat('a', 64) from generate_series(1, 2) n;
insert into public.assistant_runs (id, tenant_id, actor_user_id, thread_id, run_no, client_request_id, request_hash, model_role, status, authority_role,
  authority_fingerprint, turn_budget, provider_attempt_budget, tool_call_budget, max_output_tokens)
select ('9f340000-0006-4000-8000-00000000000' || n)::uuid, pg_temp.t(), pg_temp.quien(n), ('9f340000-0005-4000-8000-00000000000' || n)::uuid, 1, gen_random_uuid(),
  repeat('1', 64), 'fast', 'succeeded', 'admin', repeat('a', 64), 5, 12, 8, 2048 from generate_series(1, 2) n;
insert into public.assistant_provider_attempts (tenant_id, actor_user_id, run_id, attempt_no, provider, model, model_role, status, finish_reason, estimated_cost_microusd, started_at, completed_at)
select pg_temp.t(), pg_temp.quien(n), ('9f340000-0006-4000-8000-00000000000' || n)::uuid, 1, 'anthropic', 'claude-x', 'fast', 'succeeded', 'stop', n * 1000, now(), now() from generate_series(1, 2) n;

select pg_temp.anota('today_say', n * 10, clock_timestamp()) from generate_series(1, 4) n;
update public.ai_usage_events set actor_user_id = case when cost_microusd < 40 then pg_temp.quien((cost_microusd / 10)::integer) end where tenant_id = pg_temp.t();

insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, replay, for_team, asked_by, as_of, closed_from, from_sequence, to_sequence, state, model, cost_usd)
select pg_temp.t(), '9f340000-0003-4000-8000-000000000001', 'whatsapp', 'shadow', said.replay, said.for_team, said.asked_by, now(), now(), said.n, said.n, 'drafted', 'claude-x', said.usd
  from (values (1, false, false, null::uuid, 0.001), (2, true, false, null, 0.002), (3, true, true, pg_temp.quien(1), 0.004), (4, true, true, pg_temp.quien(2), 0.008)) said(n, replay, for_team, asked_by, usd);

insert into public.chat_review_cases (id, tenant_id, context, expected, note) values ('9f340000-0007-4000-8000-000000000001', pg_temp.t(), '{}', '{}', 'inventado');
insert into public.chat_review_case_runs (tenant_id, case_id, state, model, cost_usd) values (pg_temp.t(), '9f340000-0007-4000-8000-000000000001', 'done', 'claude-x', 0.016);
insert into public.claude_model_routes (route, label, line, model, exam) values ('gasto_inventado', 'Ruta inventada', 'sonnet', 'claude-y', 'fixtures');
insert into public.claude_model_trials (id, route, exam_tenant_id, candidate, baseline)
values ('9f340000-0008-4000-8000-000000000001', 'gasto_inventado', pg_temp.t(), 'claude-x', 'claude-y');
insert into public.claude_exam_answers (tenant_id, trial_id, model, case_key, state, cost_usd, asked_at)
values (pg_temp.t(), '9f340000-0008-4000-8000-000000000001', 'claude-x', 'uno', 'done', 0.032, clock_timestamp());

create function pg_temp.de(p_ours boolean) returns table(task text, microusd bigint) language sql as $$
  select day.task, sum(day.microusd)::bigint from public.ai_claude_spend_by_day_internal(pg_temp.t(), clock_timestamp() - interval '1 hour') day where day.ours = p_ours group by 1 order by 1
$$;
select results_eq('select * from pg_temp.de(false)', $$values ('assistant', 2000::bigint), ('chat_after_hours', 9000), ('today_say', 90)$$,
  'del taller: lo que pide cada persona, los borradores que pidió y lo que parte solo');
select results_eq('select * from pg_temp.de(true)', $$values ('assistant', 1000::bigint), ('chat_after_hours', 6000), ('chat_review_cases', 16000), ('model_exam', 32000), ('today_say', 10)$$,
  'nuestro: lo de la cuenta general, los chats repetidos y los exámenes');
select is((select sum(value)::bigint from unnest(pg_temp.gastado()) value), (select sum(microusd)::bigint from (select * from pg_temp.de(true) union all select * from pg_temp.de(false)) every),
  'y el medidor suma los dos: todo se cobra');
select is((select count(*)::integer from private.ai_claude_calls(pg_temp.t(), clock_timestamp() - interval '1 hour') call where call.ours is null), 0, 'de cada gasto se sabe de quién es');

-- 6. Quién puede.
select ok(has_function_privilege('service_role', 'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint,text)', 'execute')
  and not has_function_privilege('service_role', 'private.ai_claude_calls(uuid,timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.ai_claude_spend_by_day_internal(uuid,timestamptz)', 'execute'), 'anota la función; leer el detalle, sólo la base');

-- 5. La fecha en que se acaba sale de una semana del taller, sin lo nuestro (20261231800000).
delete from public.ai_usage_events where tenant_id = pg_temp.t();
delete from public.chat_reviews where tenant_id = pg_temp.t();
select set_config('gasto.antes', private.ai_claude_daily_use(pg_temp.t())::text, true); -- lo de las personas de arriba
select pg_temp.anota('mail_reply', 7000000, clock_timestamp() - interval '1 day');
select pg_temp.anota('mail_reply', 99000000, clock_timestamp() - interval '10 days');
insert into public.ai_usage_events (tenant_id, actor_user_id, source, task, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd, created_at)
values (pg_temp.t(), '9f340000-0001-4000-8000-000000000001', 'erp_tasks', 'mail_reply', 'claude-x', 1, 0, 0, 0, 1, 70000000, clock_timestamp() - interval '1 day');
select is(private.ai_claude_daily_use(pg_temp.t()) - current_setting('gasto.antes')::bigint, 1000000::bigint, 'ni lo de la cuenta general ni lo de hace diez días');
select * from finish();
rollback;
