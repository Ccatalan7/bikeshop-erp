begin;
select no_plan();
set local client_min_messages = error;

-- «Desde las 14:10»: lo que pasó desde la última vez que esa persona miró «Hoy» (20261231216000). Necesita la forma de
-- producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('7d7d0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Desde', 'duenio-desde@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'otro-desde@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-desde@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 14) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 14) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(case when n = 14 then 2 else 1 end), (array['Aurora', 'Benito', 'Camila', 'Dario'])[n - 10], 'Inventada', 'active', current_date - 200
  from generate_series(11, 14) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(113)),
  (pg_temp.id(14), pg_temp.id(2), 'admin', '{}', true, pg_temp.id(114));

create function pg_temp.since(p_who integer, p_have timestamptz default null) returns jsonb language plpgsql as $$
declare answer jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  select public.today_since_v1(p_have) into answer;
  reset role;
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  return answer;
exception when others then
  reset role;
  raise;
end $$;
-- La última vez que miró fue hace tanto.
create function pg_temp.last_seen(p_who integer, p_ago interval) returns void language sql as $$
  update public.today_looks look set seen_at = clock_timestamp() - p_ago where look.user_id = pg_temp.id(p_who) $$;

-- 1. Apagado no se anota nada ------------------------------------------------------------------------------------------------
select is(pg_temp.since(11), '{"mode": "off"}'::jsonb, 'apagado, no dice nada');
select is((select count(*)::int from public.today_looks), 0, 'ni anota que miró');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;

-- 2. Cuándo es otra mirada ---------------------------------------------------------------------------------------------------
select is(pg_temp.since(11), '{"mode": "on"}'::jsonb, 'la primera vez no hay desde cuándo');
select pg_temp.last_seen(11, '10 minutes');
select is(pg_temp.since(11), '{"mode": "on"}'::jsonb, 'diez minutos sin mirar es la misma mirada');
select pg_temp.last_seen(11, '3 hours');
create temp table looked as select seen_at as was from public.today_looks where user_id = pg_temp.id(11);
create temp table back as select pg_temp.since(11) as said;
select is((select (said ->> 'from')::timestamptz from back), (select was from looked), 'tres horas después, desde que dejó de mirar');
select is((select array(select jsonb_object_keys(said) order by 1) from back), array['from', 'mode', 'to'], 'y si no pasó nada, nada más');
select is(pg_temp.since(11) -> 'from', (select said -> 'from' from back), 'mientras mira, el desde no se corre');
select is(pg_temp.since(11, (select (said ->> 'to')::timestamptz from back)) -> 'same', 'true'::jsonb, 'si la pantalla ya lo tiene, sólo avisa que sigue ahí');
select ok(not pg_temp.since(12) ? 'from', 'lo que miró uno no cuenta para otro');
update public.today_looks set look_at = clock_timestamp() - interval '50 minutes', seen_at = clock_timestamp() where user_id = pg_temp.id(11);
select is(pg_temp.since(11), '{"mode": "on"}'::jsonb, 'a los 45 minutos de haber vuelto ya no se repite');

-- 3. Lo que pasó -------------------------------------------------------------------------------------------------------------
insert into public.customers (id, tenant_id, name) values (pg_temp.id(51), pg_temp.id(1), 'Elena Inventada'), (pg_temp.id(52), pg_temp.id(1), 'Marta Inventada');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  (pg_temp.id(53), pg_temp.id(1), pg_temp.id(51), 'Crown', 'Verde'), (pg_temp.id(54), pg_temp.id(1), pg_temp.id(52), 'Trek', 'Roja');
insert into public.job_statuses (tenant_id, name, code, phase, stage, sort_order)
select pg_temp.id(1), status.name, status.code, status.phase, status.stage, status.n
  from (values ('En curso', 'EN_CURSO', 'in_progress', 'taller', 903), ('Lista', 'FINALIZADO', 'completed', 'para_retirar', 906),
               ('Entregada', 'ENTREGADO', 'completed', 'cerrado', 907)) status(name, code, phase, stage, n)
 where not exists (select 1 from public.job_statuses had where had.tenant_id = pg_temp.id(1) and had.code = status.code);
-- Lo que sigue ya estaba en los libros: sólo se lee.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, status, status_id, arrival_date)
select pg_temp.id(job.n), pg_temp.id(1), pg_temp.id(job.customer), pg_temp.id(job.bike), 'PG-9' || job.n, 'pendiente',
       (select status.id from public.job_statuses status where status.tenant_id = pg_temp.id(1) and status.code = job.code), now()
  from (values (61, 51, 53, 'FINALIZADO'), (62, 52, 54, 'ENTREGADO'), (63, 51, 53, 'EN_CURSO'), (64, 52, 54, 'ENTREGADO')) job(n, customer, bike, code);
insert into public.mechanic_job_timeline (tenant_id, job_id, event_type, old_value, new_value, created_at, change_actor)
select pg_temp.id(1), pg_temp.id(step.n), 'status_changed', step.was, step.now, clock_timestamp() - step.ago, step.actor
  from (values
    (61, 'EN_CURSO', 'FINALIZADO', interval '2 hours', null::jsonb),
    -- Se terminó y se entregó de una vez.
    (62, 'EN_CURSO', 'ENTREGADO', interval '1 hour', jsonb_build_object('kind', 'person', 'source', 'app', 'on', 'android', 'user_id', pg_temp.id(13), 'name', 'Camila Inventada')),
    -- La dieron por lista y volvió al taller: no está terminada.
    (63, 'EN_CURSO', 'FINALIZADO', interval '1 hour', null),
    -- Ésta ya estaba lista: retirarla no es terminarla.
    (64, 'FINALIZADO', 'ENTREGADO', interval '1 hour', null)) step(n, was, now, ago, actor);
-- La de Elena la tenía Benito.
insert into public.agent_today_assignments (tenant_id, handoff_id, employee_id, for_day, subject, work, item_key, kind, title, created_at, ended_at, outcome)
values
  (pg_temp.id(1), pg_temp.id(71), pg_temp.id(112), (now() at time zone 'America/Santiago')::date, 'job:' || pg_temp.id(61), 'work', 'job:' || pg_temp.id(61), 'job_workshop', 'Elena · Crown Verde', now() - interval '5 hours', now() - interval '2 hours', 'advanced'),
  -- Ayer quedó de contar la caja y no salió; y de una bici que sí.
  (pg_temp.id(1), pg_temp.id(72), pg_temp.id(112), (now() at time zone 'America/Santiago')::date - 1, 'cash_count', 'cash_count', 'cash:ayer', 'cash_count', 'Contar la caja', now() - interval '20 hours', null, null),
  (pg_temp.id(1), pg_temp.id(73), pg_temp.id(112), (now() at time zone 'America/Santiago')::date - 1, 'task:hecha', 'task', 'task:hecha', 'task', 'Barrer', now() - interval '20 hours', now() - interval '18 hours', 'cleared');
insert into public.sales_invoices (id, tenant_id, invoice_number, date, due_date, status, total, balance) values
  (pg_temp.id(81), pg_temp.id(1), 'FV-DESDE-1', now(), now(), 'paid', 50000, 0), (pg_temp.id(82), pg_temp.id(1), 'FV-DESDE-2', now(), now(), 'paid', 22000, 0);
insert into public.payment_methods (id, tenant_id, code, name, account_id) values (pg_temp.id(80), pg_temp.id(1), 'cash_desde', 'Efectivo', pg_temp.id(79));
insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, date, created_at, deleted_at) values
  (pg_temp.id(1), pg_temp.id(81), pg_temp.id(80), 30000, now() - interval '2 hours', now() - interval '2 hours', null),
  (pg_temp.id(1), pg_temp.id(81), pg_temp.id(80), 20000, now() - interval '1 hour', now() - interval '1 hour', null),
  (pg_temp.id(1), pg_temp.id(82), pg_temp.id(80), 22000, now() - interval '1 hour', now() - interval '1 hour', null),
  -- Borrado; de otro día, anotado hoy; y de antes.
  (pg_temp.id(1), pg_temp.id(82), pg_temp.id(80), 1000, now() - interval '1 hour', now() - interval '1 hour', now()),
  (pg_temp.id(1), pg_temp.id(82), pg_temp.id(80), 2000, now() - interval '9 days', now() - interval '1 hour', null),
  (pg_temp.id(1), pg_temp.id(82), pg_temp.id(80), 4000, now() - interval '30 hours', now() - interval '30 hours', null);
insert into public.suppliers (id, tenant_id, name) values (pg_temp.id(90), pg_temp.id(1), 'RBX Inventada');
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, total) values
  (pg_temp.id(91), pg_temp.id(1), 'FC-DESDE-1', pg_temp.id(90), 'RBX Inventada', now(), 'confirmed', 1000),
  (pg_temp.id(92), pg_temp.id(1), 'FC-DESDE-2', pg_temp.id(90), 'RBX Inventada', now(), 'confirmed', 1000);
insert into public.purchase_receipts (id, tenant_id, purchase_invoice_id, receipt_number, status, received_at, idempotency_key, operation_id, created_at) values
  (pg_temp.id(93), pg_temp.id(1), pg_temp.id(91), 'R-1', 'posted', now(), 'desde-1', pg_temp.id(95), now() - interval '2 hours'),
  (pg_temp.id(94), pg_temp.id(1), pg_temp.id(92), 'R-2', 'posted', now(), 'desde-2', pg_temp.id(96), now() - interval '1 hour');
insert into public.purchase_receipt_lines (tenant_id, receipt_id, purchase_invoice_id, source_line_key, source_line_index, product_name, purchase_treatment, expected_quantity, previously_received_quantity, accepted_quantity, shortage_quantity, remaining_quantity, unit_cost, line_snapshot) values
  (pg_temp.id(1), pg_temp.id(93), pg_temp.id(91), 'a', 0, 'Cámara', 'inventory', 4, 0, 4, 0, 0, 100, '{}'),
  (pg_temp.id(1), pg_temp.id(94), pg_temp.id(92), 'b', 0, 'Cadena', 'inventory', 4, 0, 2, 2, 2, 100, '{}');
insert into public.conversations (id, tenant_id, type, counterparty_type, channel, status) values (pg_temp.id(97), pg_temp.id(1), 'support', 'customer', 'whatsapp', 'active');
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, replay, as_of, closed_from, state, sent_at, from_sequence, to_sequence)
select pg_temp.id(1), pg_temp.id(97), 'whatsapp', reply.mode, reply.replay, now(), now() - reply.n * interval '4 hours', reply.state, reply.at, reply.n, reply.n
  from (values ('on', false, 'sent', now() - interval '2 hours', 1), ('on', false, 'sent', now() - interval '1 hour', 2),
               ('shadow', false, 'drafted', null, 3)) reply(mode, replay, state, at, n);
set local session_replication_role = origin;

update public.today_looks set look_at = clock_timestamp() - interval '6 hours' where true;
select pg_temp.last_seen(11, '3 hours');
create temp table told as select pg_temp.since(11) as said;
select is((select said -> 'money' from told), '{"sales": 2, "amount": 72000}'::jsonb, 'entraron $72.000 en 2 ventas: ni lo borrado, ni lo de otro día, ni lo de antes');
select is((select jsonb_agg(jsonb_build_object('by', one -> 'by', 'bikes', one -> 'bikes', 'what', one #> '{jobs,0,title}') order by one ->> 'by') from told, jsonb_array_elements(said -> 'finished') one),
  '[{"by": "Benito", "bikes": 1, "what": "Elena · Crown Verde"}, {"by": "Camila", "bikes": 1, "what": "Marta · Trek Roja"}]'::jsonb,
  'terminó quien la tenía o quien la movió desde su celular; ni la que volvió al taller ni la que sólo se retiró');
select is((select jsonb_agg(one - 'id') from told, jsonb_array_elements(said -> 'boxes') one),
  '[{"missing": 2, "supplier": "RBX Inventada"}, {"supplier": "RBX Inventada"}]'::jsonb, 'una caja completa y otra a la que le faltan 2');
select is((select said -> 'chats' from told), '1'::jsonb, 'Claude contestó un chat, aunque fueran dos mensajes; lo que quedó en borrador no');

-- Quien no lleva la contabilidad no ve la plata, y lo demás sí.
select pg_temp.last_seen(12, '26 hours');
create temp table his as select pg_temp.since(12) as said;
select ok((select not said ? 'money' and said ? 'finished' and said ? 'boxes' from his), 'sin la plata, para quien no la ve');
select ok((select not said ? 'undone' from his), 'ni la caja que quedó sin contar, para quien no la cuenta');
-- Mirando a las dos de la mañana, tres horas atrás es ayer: ahí sí se dice lo que quedó (2026-12-31).
select is((select said ? 'undone' from told),
  (select ((said ->> 'from')::timestamptz at time zone 'America/Santiago')::date < (now() at time zone 'America/Santiago')::date from told), 'desde hoy, nada quedó sin hacer');
select pg_temp.last_seen(11, '26 hours');
select is(pg_temp.since(11) -> 'undone', '["Contar la caja"]'::jsonb, 'desde ayer: lo que quedó de hacerse y no salió');

-- 4. Cada taller lo suyo -----------------------------------------------------------------------------------------------------
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(2), 'team_chat_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;
select is(pg_temp.since(14), '{"mode": "on"}'::jsonb, 'otro taller parte de cero');
select pg_temp.last_seen(14, '3 hours');
select is((select array(select jsonb_object_keys(pg_temp.since(14)) order by 1)), array['from', 'mode', 'to'], 'y no ve nada de éste');
select ok(not has_table_privilege('authenticated', 'public.today_looks', 'select'), 'la tabla no se lee directo');
select ok(not has_function_privilege('anon', 'public.today_since_v1(timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.today_since_internal(uuid, uuid, timestamptz, timestamptz)', 'execute'), 'ni sin cuenta, ni por dentro');

select * from finish();
rollback;
