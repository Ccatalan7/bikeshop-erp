-- «Hoy» muestra la transferencia que falta confirmar (20261231440000).
--   * Le sale a quien puede cobrar, con lo mismo que dice el aviso del teléfono; la que es de una persona, sólo a ella.
--   * Contestada, sale de la lista y se dice quién lo hizo. Dejada para después, vuelve si cambia lo que dice.
--   * La tabla avisa cuando algo cambia, y no cuando la corrida no encontró nada nuevo.
-- Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ba440000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Taller inventado', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'hoy-transferencia-' || n || '@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now() from unnest(array[9, 6, 4]) n;
insert into public.employees (id, tenant_id, user_id, first_name, last_name, status) values
  (pg_temp.k(19), pg_temp.k(1), pg_temp.k(9), 'Dueño', 'Inventado', 'active'), (pg_temp.k(16), pg_temp.k(1), pg_temp.k(6), 'Caja', 'Inventada', 'active'), (pg_temp.k(14), pg_temp.k(1), pg_temp.k(4), 'Mecánico', 'Inventado', 'active');
delete from public.user_profiles where user_id in (pg_temp.k(9), pg_temp.k(6), pg_temp.k(4));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.k(9), pg_temp.k(1), 'admin', '{}', true, pg_temp.k(19)), (pg_temp.k(6), pg_temp.k(1), 'cashier', '{}', true, pg_temp.k(16)), (pg_temp.k(4), pg_temp.k(1), 'mechanic', '{}', true, pg_temp.k(14));
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'agent_today_owner', pg_temp.k(9)::text), (pg_temp.k(1), 'bank_notice_payment_mode', 'ask'), (pg_temp.k(1), 'stock_count_daily', 'off')
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.website_settings (tenant_id, key, value) values (pg_temp.k(1), 'payment_transfer_account_number', '00-000-1234') on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values (pg_temp.k(30), pg_temp.k(1), 'gmail', 'taller@example.invalid', true);
insert into public.mail_senders (tenant_id, match_type, match_value, party_type, label) values (pg_temp.k(1), 'domain', 'banco.invalid', 'bank', 'Banco inventado');
create function pg_temp.vende(n integer, p_who text) returns void language plpgsql as $$
begin
  insert into public.customers (id, tenant_id, name) values (pg_temp.k(n + 5), pg_temp.k(1), p_who);
  insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, date, status, subtotal, total, paid_amount, balance, items, created_at)
  values (pg_temp.k(n), pg_temp.k(1), 'HT-' || n, pg_temp.k(n + 5), p_who, now(), 'confirmed', 20000, 20000, 0, 20000, '[]', now() - interval '1 hour');
end $$;
create function pg_temp.corre() returns void language plpgsql as $$
begin
  perform pg_temp.soy(), set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role service_role;
  perform public.finish_mail_sync_run_v1(gen_random_uuid(), '{}'::jsonb, null);
  reset role;
end $$;
create function pg_temp.llega(p_ref text, p_payer text) returns uuid language plpgsql as $$
begin
  perform pg_temp.soy();
  perform public.mail_upsert_messages_v1(pg_temp.k(30), jsonb_build_array(jsonb_build_object('provider_message_id', p_ref, 'direction', 'in', 'from_address', 'avisos@banco.invalid', 'subject', 'Aviso de transferencia de fondos',
    'body_text', format(E'Le informamos que nuestro cliente %s ha efectuado una transferencia a su cuenta.\nMonto: $20.000\nCuenta destino: 00-000-1234', p_payer), 'received_at', clock_timestamp() - interval '10 minutes',
    'sender_proof', '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "pass", "dmarc_from": "banco.invalid"}'::jsonb)));
  perform pg_temp.corre();
  return (select notice.id from public.bank_notice_payments notice join public.mail_messages mail on mail.id = notice.message_id where mail.provider_message_id = p_ref);
end $$;
-- Lo que ve cada uno en su lista.
create function pg_temp.hoy(n integer) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.soy(n);
  set local role authenticated;
  v := public.agent_today_v1();
  reset role;
  return v;
end $$;
create function pg_temp.fila(n integer) returns jsonb language sql as $$ select (select i.value from jsonb_array_elements(pg_temp.hoy(n)->'items') i where i.value->>'kind' = 'transfer_in' limit 1) $$;
create function pg_temp.marca(n integer, p_id uuid, p_decision text) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.soy(n);
  set local role authenticated;
  v := public.agent_today_mark_v1('transfer_in:' || p_id, 'transfer_in', p_decision)->>'decision';
  reset role;
  return v;
end $$;
create temp table avisado (quien text, id uuid);

select pg_temp.vende(100, 'Elena Prueba');
select is(pg_temp.fila(9), null, 'sin avisos no hay fila');
insert into avisado select 'elena', pg_temp.llega('a', 'ELENA PRUEBA ROJAS');
select is((pg_temp.fila(6)->'transfer') - 'at', jsonb_build_object('id', (select id from avisado), 'amount', 20000, 'payer', 'Elena Prueba Rojas', 'words', 'Calza con HT-100', 'sure', true), 'a quien cobra le sale, con quién, cuánto y con qué venta calza');
select is(pg_temp.fila(9)#>>'{transfer,words}', public.bank_notice_push_v1((select id from avisado))->>'words', 'y dice lo mismo que el aviso del teléfono');
select is(pg_temp.fila(4), null, 'a quien no cobra, no');
select is((select string_agg(k.kind, ',' order by k.kind) from unnest(array['transfer_in', 'cash_count']) k(kind) where not public.agent_today_kind_reaches_internal('mechanic', '{}', k.kind)), 'cash_count,transfer_in', 'ni se le puede dejar');
select is(public.agent_today_kind_reaches_internal('mechanic', '{"create_invoices": true}', 'transfer_in'), true, 'pero a quien puede vender, sí');
create function pg_temp.lee(n integer) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.soy(n);
  set local role authenticated;
  select string_agg(i.value->>'what', ' / ') into v from jsonb_array_elements(public.assistant_list_today_v1()->'items') i where i.value->>'what' like '%transferencia%';
  reset role;
  return v;
exception when others then
  reset role;
  return sqlstate || ' ' || sqlerrm;
end $$;
savepoint llego;
-- Dejarla para después, y que cambie.
select is(pg_temp.marca(6, (select id from avisado), 'later') || ' ' || coalesce(pg_temp.fila(6)::text, 'no sale'), 'later no sale', 'se deja para después');
select pg_temp.corre();
select is(pg_temp.fila(6), null, 'la corrida que no encuentra nada nuevo no la trae de vuelta');
select pg_temp.soy(9);
update public.sales_invoices set status = 'cancelled' where id = pg_temp.k(100);
select pg_temp.corre();
select is(pg_temp.fila(6)#>>'{transfer,words}', 'Sin venta por cobrar a su nombre', 'si cambia lo que dice, vuelve');
select is(pg_temp.fila(6)#>'{transfer,sure}', null, 'y ya no es de un toque');
rollback to savepoint llego;

-- La confirma alguien: sale, y se dice quién.
create function pg_temp.confirma(n integer, p_id uuid) returns text language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.soy(n), set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role authenticated;
  v := public.bank_notice_answer_v1(p_id, 'confirm', pg_temp.k(100));
  reset role;
  return v->>'words';
end $$;
select pg_temp.hoy(9);
select is(pg_temp.confirma(6, (select id from avisado)), 'Anotado · HT-100', 'la confirma quien está en la caja');
select is(pg_temp.fila(9), null, 'y sale de la lista de todos');
select is((select concat_ws(' | ', d.value->>'title', d.value#>>'{actor,name}') from jsonb_array_elements(pg_temp.hoy(9)->'done') d where d.value->>'kind' = 'transfer_in'), 'Transferencia de Elena Prueba Rojas | Caja Inventada', 'queda como hecha, con quién la hizo');
rollback to savepoint llego;

-- Lo que oyó un teléfono en una cuenta que no se sabe si es del taller: sólo su dueño.
insert into public.bank_notice_payments (id, tenant_id, phone_ref, heard, received_at)
values (pg_temp.k(70), pg_temp.k(1), pg_temp.k(9) || ':uno', jsonb_build_object('payer', 'Nora Prueba Diaz', 'amount', 90000, 'account', 'unsaid', 'by', pg_temp.k(9)), clock_timestamp() - interval '1 minute');
select pg_temp.corre();
select is((select count(*)::integer from jsonb_array_elements(pg_temp.hoy(9)->'items') i where i.value->>'kind' = 'transfer_in'), 2, 'su dueño ve las dos');
select is((select count(*)::integer from jsonb_array_elements(pg_temp.hoy(6)->'items') i where i.value->>'kind' = 'transfer_in'), 1, 'los demás, la del taller');
select is((select count(*)::integer from jsonb_array_elements(pg_temp.hoy(6)->'done') d where d.value->>'kind' = 'transfer_in'), 0, 'sin que la otra se dé por hecha');
select is((select count(*)::integer from jsonb_array_elements(pg_temp.hoy(9)->'items') i where i.value->>'kind' = 'transfer_in'), 2, 'su dueño la sigue viendo');
update public.bank_notice_payments set received_at = clock_timestamp() - interval '6 days' where id = pg_temp.k(70);
select pg_temp.corre();
select is((select count(*)::integer from jsonb_array_elements(pg_temp.hoy(9)->'items') i where i.value->>'kind' = 'transfer_in'), 1, 'a los cinco días sin respuesta se va');
select is((select outcome from public.agent_today_items where item_key = 'transfer_in:' || pg_temp.k(70)), 'moved', 'sin contarse como hecha');
rollback to savepoint llego;

-- El aviso a los demás equipos.
select is((select string_agg(e, ' ' order by e) from unnest(array['insert', 'update']) e where exists (select 1 from pg_trigger t where t.tgrelid = 'public.bank_notice_payments'::regclass
  and t.tgname = 'table_changes_broadcast_' || e and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure and t.tgenabled = 'O')), 'insert update', 'la tabla avisa que cambió');
create temp table marcas as select xmin::text as version from public.bank_notice_payments;
select pg_temp.corre(), pg_temp.corre();
select is((select xmin::text from public.bank_notice_payments), (select version from marcas), 'una corrida sin nada nuevo no escribe la fila: nadie vuelve a leer «Hoy» por eso');
rollback to savepoint llego;
select ok(pg_temp.lee(9) like '%Confirmar la transferencia de Elena Prueba Rojas%$20.000%Calza con HT-100%', 'el asistente también la nombra');

select * from finish();
rollback;
