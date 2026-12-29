-- «Hecho hoy» dice quién hizo cada cosa (20261231190000). Datos sintéticos, con rollback.
begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('570b0000-0000-4000-8000-000000000001', 'Taller Hecho', 'hecho@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('570b0000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'q' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}', '{}', now(), now() from unnest(array['91', '92', '93']) n;
delete from public.user_profiles where user_id::text like '570b0000-%';
create function pg_temp.t() returns uuid language sql immutable as $$ select '570b0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.id(n text) returns uuid language sql immutable as $$ select ('570b0000-0000-4000-8000-000000000' || n)::uuid $$;
create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(p_user), 'role', 'authenticated', 'exp', 4102444800)::text, true) $$;

set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.id('201'), pg_temp.t(), 'Vera', 'Ejemplo'), (pg_temp.id('202'), pg_temp.t(), 'Beto', 'Ejemplo'), (pg_temp.id('203'), pg_temp.t(), 'Dueña', 'Ejemplo');
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.id('091'), pg_temp.t(), pg_temp.id('201'), 'mechanic', '{}', true),
  (pg_temp.id('092'), pg_temp.t(), pg_temp.id('202'), 'mechanic', '{}', true),
  (pg_temp.id('093'), pg_temp.t(), pg_temp.id('203'), 'admin', '{}', true);
-- Vera marca siempre y hoy no vino; Beto está desde hace tres horas.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.id('201'), now() - interval '2 days', now() - interval '45 hours', 'completed'),
  (pg_temp.t(), pg_temp.id('202'), now() - interval '3 hours', null, 'ongoing');
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id('301'), pg_temp.t(), 'Cliente Ejemplo', true);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, client_request, created_at)
select pg_temp.id(n), pg_temp.t(), 'HECHO-' || n, pg_temp.id('301'), 'service', s, 'Revisar frenos', now() - interval '3 days'
  from (values ('401', 'ENTREGADO'), ('402', 'TERMINADO'), ('403', 'EN_CURSO'), ('404', 'EN_CURSO')) j(n, s);
insert into public.mechanic_job_status_transitions (tenant_id, job_id, occurred_at, from_status, to_status, actor_user_id, step, step_source, change_actor) values
  -- La entregó Beto hace diez minutos; cuatro después salió solo el comprobante.
  (pg_temp.t(), pg_temp.id('401'), now() - interval '10 minutes', 'TERMINADO', 'ENTREGADO', pg_temp.id('092'), 'deliver', 'persona', null),
  -- La movió la cuenta de Vera, que no estaba.
  (pg_temp.t(), pg_temp.id('402'), now() - interval '5 minutes', 'EN_CURSO', 'TERMINADO', pg_temp.id('091'), 'finish', 'persona',
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('091'), 'name', 'Vera Ejemplo', 'on', 'macos')),
  -- Se movió hace seis horas: no prueba quién hizo lo de ahora.
  (pg_temp.t(), pg_temp.id('403'), now() - interval '6 hours', 'PENDIENTE', 'EN_CURSO', pg_temp.id('092'), 'start', 'persona', null),
  -- El cliente aprobó con su botón y el trabajo se movió solo.
  (pg_temp.t(), pg_temp.id('404'), now() - interval '4 minutes' + interval '1 second', 'ESPERANDO_APROBACION', 'EN_CURSO', null, 'approve', 'accion', null);
insert into public.mechanic_job_approvals (tenant_id, job_id, scope, channel, approved_total, snapshot, evidence, actor_id, approved_at, created_at, operation_key) values
  (pg_temp.t(), pg_temp.id('404'), 'quote', 'whatsapp_button', 60000, '{}', '{}', null, now() - interval '4 minutes', now() - interval '4 minutes', 'hecho-1');
insert into public.smart_task_events (tenant_id, task_id, event_type, task_version, payload, created_at, actor_user_id, change_actor) values
  (pg_temp.t(), pg_temp.id('501'), 'created', 1, '{}', now() - interval '3 hours', null, '{"kind": "claude", "source": "chat"}'),
  (pg_temp.t(), pg_temp.id('501'), 'completed', 2, '{}', now() - interval '2 hours', pg_temp.id('092'), null);
insert into public.conversations (id, tenant_id, type, counterparty_type) values
  (pg_temp.id('601'), pg_temp.t(), 'support', 'customer'), (pg_temp.id('602'), pg_temp.t(), 'support', 'customer');
insert into public.messages (conversation_id, tenant_id, sender_id, content, type, message_direction, metadata, created_at) values
  (pg_temp.id('601'), pg_temp.t(), pg_temp.id('092'), 'Sí, a las cinco', 'text', 'outbound', '{"source": "flutter_erp"}', now() - interval '3 minutes'),
  (pg_temp.id('601'), pg_temp.t(), pg_temp.id('092'), 'Tu bici está lista', 'text', 'outbound', '{"source": "workshop_notice"}', now() - interval '1 minute'),
  (pg_temp.id('602'), pg_temp.t(), pg_temp.id('092'), 'Abrimos a las diez y media', 'text', 'outbound', '{"source": "claude_after_hours"}', now() - interval '3 minutes');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, change_actor) values
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('801'), 'delivered', now() - interval '1 day', 'mail', 'm1', null),
  (pg_temp.t(), pg_temp.id('802'), pg_temp.id('801'), 'received', now() - interval '20 minutes', 'purchase_receipt', pg_temp.id('803')::text,
   jsonb_build_object('kind', 'person', 'source', 'app', 'user_id', pg_temp.id('092'), 'name', 'Beto Ejemplo', 'on', 'android'));
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values
  (pg_temp.t(), 'stock:count:hoy', 'stock_count', 'done', pg_temp.id('093'), now() - interval '2 minutes');
set local session_replication_role = origin;

insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot, first_seen_at)
select pg_temp.t(), public.tenant_business_date(pg_temp.t(), now()), x.key, x.kind, 'shop', x.snapshot || jsonb_build_object('title', x.key), now() - interval '4 hours'
  from (values
    ('job:' || pg_temp.id('401') || ':job_pickup', 'job_pickup', jsonb_build_object('job_id', pg_temp.id('401'))),
    ('job:' || pg_temp.id('402') || ':job_workshop', 'job_workshop', jsonb_build_object('job_id', pg_temp.id('402'))),
    ('job:' || pg_temp.id('403') || ':job_quote', 'job_quote', jsonb_build_object('job_id', pg_temp.id('403'))),
    ('job:' || pg_temp.id('404') || ':job_no_answer', 'job_no_answer', jsonb_build_object('job_id', pg_temp.id('404'))),
    ('task:' || pg_temp.id('501'), 'task', '{}'::jsonb),
    ('chat:' || pg_temp.id('601') || ':0', 'chat_reply', jsonb_build_object('conversation_id', pg_temp.id('601'))),
    ('chat:' || pg_temp.id('602') || ':0', 'chat_reply', jsonb_build_object('conversation_id', pg_temp.id('602'))),
    ('order:' || pg_temp.id('801') || ':enter', 'order_enter', '{}'::jsonb),
    ('stock:count:hoy', 'stock_count', '{}'::jsonb),
    ('stock:buy:hoy', 'stock_buy', '{}'::jsonb)) x(key, kind, snapshot);
update public.agent_today_items set outcome = 'done', gone_at = now() where tenant_id = pg_temp.t();

create function pg_temp.quien(p_key text) returns text language sql stable as $$
  select concat_ws(' ', i.done_by->>'kind', i.done_by->>'source', split_part(i.done_by->>'name', ' ', 1), 'estaba ' || (i.done_by->'there'->>0),
                   'por ' || (i.done_by#>>'{cause,kind}')) from public.agent_today_items i where i.tenant_id = pg_temp.t() and i.item_key like p_key $$;
select is(pg_temp.quien('%job_pickup'), 'person app Beto', 'la entrega es de quien la entregó, no del comprobante que salió solo');
select is(pg_temp.quien('%job_workshop'), 'person app Vera estaba Beto', 'con la cuenta de quien no estaba, lo dice');
select is(pg_temp.quien('%job_quote'), '', 'un cambio de hace seis horas no prueba nada: sin firma');
select is(pg_temp.quien('%job_no_answer'), 'customer whatsapp', 'lo que aprobó el cliente es del cliente, no de lo que se movió solo');
select is(pg_temp.quien('task:%'), 'person app Beto', 'la tarea es de quien la terminó');
select is(pg_temp.quien('chat:%601:0'), 'person app Beto', 'la respuesta es de quien escribió, no del aviso automático de después');
select is(pg_temp.quien('chat:%602:0'), 'claude after_hours', 'con el taller cerrado contestó Claude');
select is(pg_temp.quien('order:%'), 'person app Beto', 'la caja es de quien la ingresó');
select is(pg_temp.quien('stock:count:hoy'), 'person app Dueña', 'la que alguien marcó es de quien la marcó');
select is(pg_temp.quien('stock:buy:hoy'), '', 'lo que no se sabe queda sin firma');
select is((select (i.done_by->>'at')::timestamptz from public.agent_today_items i where i.tenant_id = pg_temp.t() and i.kind = 'job_pickup'), now() - interval '10 minutes', 'con la hora en que se hizo');

-- Lo que no se da por hecho no se firma, y una firma no se arrastra a la próxima vez.
update public.agent_today_items set outcome = null, gone_at = null where tenant_id = pg_temp.t() and kind = 'job_pickup';
update public.agent_today_items set outcome = 'moved', gone_at = now(), done_by = null where tenant_id = pg_temp.t() and kind = 'job_pickup';
select is(pg_temp.quien('%job_pickup'), '', 'lo que dejó de ser de hoy no lo hizo nadie');
update public.agent_today_items set outcome = 'done', gone_at = now() where tenant_id = pg_temp.t() and kind = 'job_pickup';

-- Una fila que no se entiende se da por hecha igual, sin firma; y con el interruptor apagado no se anota.
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot, first_seen_at) values
  (pg_temp.t(), public.tenant_business_date(pg_temp.t(), now()), 'rara:1', 'job_reply', 'shop', '{"title": "rara", "job_id": "no-es-un-id"}', now() - interval '1 hour');
update public.agent_today_items set outcome = 'done', gone_at = now() where tenant_id = pg_temp.t() and item_key = 'rara:1';
select is((select i.outcome || ' ' || coalesce(i.done_by::text, 'sin firma') from public.agent_today_items i where i.tenant_id = pg_temp.t() and i.item_key = 'rara:1'),
  'done sin firma', 'un dato ilegible no detiene la lista');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'change_sign_mode', 'off');
update public.agent_today_items set outcome = null, gone_at = null where tenant_id = pg_temp.t() and kind = 'task';
update public.agent_today_items set outcome = 'done', gone_at = now() where tenant_id = pg_temp.t() and kind = 'task';
select is(pg_temp.quien('task:%'), '', 'con la firma apagada no se anota quién');
delete from public.company_settings where tenant_id = pg_temp.t() and key = 'change_sign_mode';

-- La lista: con los nombres para quien lleva la asistencia, sin ellos para los demás.
create function pg_temp.lista(p_key text) returns jsonb language sql as $$
  select d->'actor' from jsonb_array_elements(public.agent_today_v1()->'done') d where d->>'key' like p_key $$;
select pg_temp.entra('093');
select is(pg_temp.lista('%job_workshop')->'there', '["Beto"]'::jsonb, 'la dueña ve quién estaba');
select is(pg_temp.lista('%job_pickup')->>'name', 'Beto Ejemplo', 'y quién entregó');
select pg_temp.entra('092');
select is(pg_temp.lista('%job_workshop')->'there', '[]'::jsonb, 'los demás ven que la cuenta no alcanza, sin nombres');
select is(pg_temp.lista('%job_pickup')->>'mine', 'true', 'lo que hizo quien mira viene dicho: la pantalla no lo marca');
select pg_temp.entra('091');
select is(pg_temp.lista('%job_workshop')->'there', '["Beto"]'::jsonb, 'la dueña de la cuenta también ve quién estaba');
select ok(public.agent_today_v1()::text !~ '"person": *"[0-9a-f]{8}-', 'la ficha de la persona no sale en la lista');

select * from finish();
rollback;
