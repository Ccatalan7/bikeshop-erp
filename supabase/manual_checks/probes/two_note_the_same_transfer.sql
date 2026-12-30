-- Una persona cobra una venta mientras el aviso del banco anota la misma transferencia (R-348).
--
-- Deja datos confirmados, porque las otras conexiones tienen que verlos: no va en supabase/tests. Corre en una copia que se bota:
--   scripts/db/test_production_shape.sh --offline supabase/manual_checks/probes/two_note_the_same_transfer.sql
-- (con `--apply <migración>` por lo que todavía no está en producción). Abre cuatro conexiones más con `dblink`: dos personas y dos
-- corridas del correo.
--
-- Qué demuestra: gana uno y queda un solo pago; a la persona se le dice que ya está anotado; el aviso no hace esperar a nadie más de
-- un instante, y ninguno se traba con otro.
begin;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
create schema carrera;
create function carrera.k(n integer) returns uuid language sql immutable as $$ select ('e3480000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (carrera.k(1), 'Taller Carrera', 'carrera-aviso@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select carrera.k(n), 'authenticated', 'authenticated', 'carrera-aviso-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[91, 92]) n;
delete from public.user_profiles where user_id in (carrera.k(91), carrera.k(92));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) select carrera.k(n), carrera.k(1), 'admin', '{}', true from unnest(array[91, 92]) n;
insert into public.website_settings (tenant_id, key, value) values (carrera.k(1), 'payment_transfer_account_number', '00001234') on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.company_settings (tenant_id, key, value) values (carrera.k(1), 'bank_notice_payment_mode', 'on') on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values (carrera.k(30), carrera.k(1), 'gmail', 'carrera@example.invalid', true);
insert into public.mail_senders (tenant_id, match_type, match_value, party_type, label) values (carrera.k(1), 'domain', 'banco.invalid', 'bank', 'Banco inventado');
insert into public.customers (id, tenant_id, name) select carrera.k(1000 + n), carrera.k(1), format('Nombre%s Apellido%s', n, n) from generate_series(1, 40) n;
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, date, status, subtotal, total, paid_amount, balance, items, created_at)
select carrera.k(2000 + n), carrera.k(1), 'CR-' || n, carrera.k(1000 + n), format('Nombre%s Apellido%s', n, n), now(), 'confirmed', 20000 + n, 20000 + n, 0, 20000 + n, '[]', now() - interval '1 hour' from generate_series(1, 40) n;

create function carrera.avisa(n integer) returns void language sql as $$
  select public.mail_upsert_messages_v1(carrera.k(30), jsonb_build_array(jsonb_build_object('provider_message_id', 'aviso-' || n, 'direction', 'in', 'from_address', 'avisos@banco.invalid', 'subject', 'Aviso de transferencia de fondos',
    'body_text', format(E'Le informamos que nuestro cliente NOMBRE%s APELLIDO%s ha efectuado una transferencia a su cuenta.\nMonto: $%s\nCuenta destino: 00001234', n, n, 20000 + n), 'received_at', clock_timestamp() - interval '5 minutes',
    'sender_proof', '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "pass", "dmarc_from": "banco.invalid"}'::jsonb))) $$;
create function carrera.cobra(n integer) returns text language plpgsql as $$
declare v_code text; v_hint text;
begin
  perform public.register_sales_payment_with_invoice_tax(carrera.k(2000 + n), (select id from public.payment_methods where tenant_id = carrera.k(1) and is_active and code = 'transfer' order by sort_order limit 1),
    'mano-' || n, 20000 + n, clock_timestamp(), null, null, 'no_tax');
  return 'bien';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint;
  return concat_ws(' ', v_code, nullif(v_hint, ''));
end $$;
create function carrera.corre() returns text language plpgsql as $$
begin
  perform public.finish_mail_sync_run_v1(gen_random_uuid(), '{}'::jsonb, null);
  return 'listo';
end $$;
create function carrera.quedo(n integer) returns text language sql stable as $$
  select (select concat_ws(' ', notice.state, notice.reason) from public.bank_notice_payments notice join public.mail_messages mail on mail.id = notice.message_id where mail.provider_message_id = 'aviso-' || n)
    || ' · ' || (select count(*) || ' ' || coalesce(string_agg(split_part(idempotency_key, '-', 1), ' '), 'nadie') from public.sales_payments where invoice_id = carrera.k(2000 + n) and deleted_at is null)
    || ' · ' || (select status from public.sales_invoices where id = carrera.k(2000 + n)) $$;
commit;

select no_plan();
create extension if not exists dblink;
select public.dblink_connect(c, format('hostaddr=%s port=%s dbname=%s user=%s password=%s', inet_server_addr(), inet_server_port(), current_database(), current_user, 'postgres')) from unnest(array['a', 'b', 'c', 'd']) c;
select count(*) from (values ('a', '91'), ('c', '92'), ('b', null), ('d', null)) q(c, n) cross join lateral public.dblink(q.c, format('select set_config(''request.jwt.claims'', %L, false) || set_config(''request.jwt.claim.sub'', %L, false)',
  case when q.n is null then '{"role": "service_role"}' else jsonb_build_object('sub', carrera.k(q.n::integer), 'role', 'authenticated')::text end, coalesce(carrera.k(q.n::integer)::text, ''))) x(t text);
create function pg_temp.pide(c text, p_sql text) returns text language sql as $$ select x.t from public.dblink(c, p_sql) x(t text) $$;
create function pg_temp.contesta(c text) returns text language plpgsql as $$
declare v text;
begin
  select x.t into v from public.dblink_get_result(c, true) x(t text);
  perform 1 from public.dblink_get_result(c, true) x(t text);
  return v;
end $$;

-- 1. La persona llegó primero y todavía no confirma ------------------------------------------------------------------------------
select carrera.avisa(1);
select public.dblink_exec('a', 'begin');
select is(pg_temp.pide('a', 'select carrera.cobra(1)'), 'bien', 'una persona está cobrando');
select is(pg_temp.pide('b', 'select carrera.corre()'), 'listo', 'la corrida del correo no se queda esperándola');
select is(carrera.quedo(1), 'waiting refused 55P03 · 0 nadie · confirmed', 'el aviso espera su turno');
select public.dblink_exec('a', 'commit');
select pg_temp.pide('b', 'select carrera.corre()');
select is(carrera.quedo(1), 'left already_noted · 1 mano · paid', 'y después lo encuentra anotado: un solo pago, el de la persona');

-- 2. El aviso llegó primero y todavía no confirma --------------------------------------------------------------------------------
select carrera.avisa(2);
select public.dblink_exec('b', 'begin');
select is(pg_temp.pide('b', 'select carrera.corre()'), 'listo', 'el aviso lo está anotando');
select is(public.dblink_send_query('a', 'select carrera.cobra(2)'), 1, 'una persona aprieta «Cobrar» en ese instante');
select pg_sleep(0.4);
select is((select count(*)::integer from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock'), 1, 'espera a que termine');
select public.dblink_exec('b', 'commit');
select is(pg_temp.contesta('a'), '23514 sale_noted_by_bank_notice', 'y se le dice que ya está anotado');
select is(carrera.quedo(2), 'noted · 1 bank · paid', 'un solo pago, el del aviso');

-- 3. Dos corridas del correo a la vez ----------------------------------------------------------------------------------------------
select carrera.avisa(3);
select public.dblink_exec('b', 'begin');
select pg_temp.pide('b', 'select carrera.corre()');
select is(pg_temp.pide('d', 'select carrera.corre()'), 'listo', 'la segunda no espera a la primera');
select public.dblink_exec('b', 'commit');
select is(carrera.quedo(3), 'noted · 1 bank · paid', 'un solo pago');

-- 4. Todos a la vez, treinta veces ---------------------------------------------------------------------------------------------------
create temp table vueltas (n integer, persona text);
do $$
declare v_persona text;
begin
  for i in 4..33 loop
    perform carrera.avisa(i);
    commit;
    -- A veces parte la persona y a veces el correo, con unos milisegundos de distancia. La otra persona deshace un pago de antes.
    if i % 2 = 0 then
      perform public.dblink_send_query('a', format('select carrera.cobra(%s)', i)); perform pg_sleep((i % 5) * 0.004); perform public.dblink_send_query('b', 'select carrera.corre()');
    else
      perform public.dblink_send_query('b', 'select carrera.corre()'); perform pg_sleep((i % 5) * 0.004); perform public.dblink_send_query('a', format('select carrera.cobra(%s)', i));
    end if;
    perform public.dblink_send_query('d', 'select carrera.corre()');
    if i % 3 = 0 then perform public.dblink_send_query('c', format('with d as (delete from public.sales_payments where invoice_id = %L returning 1) select count(*)::text from d', carrera.k(2000 + i - 3))); end if;
    v_persona := pg_temp.contesta('a');
    perform pg_temp.contesta('b'), pg_temp.contesta('d');
    if i % 3 = 0 then perform pg_temp.contesta('c'); end if;
    insert into vueltas values (i, v_persona);
    commit;
    -- Las dos corridas que siguen.
    perform pg_temp.pide('b', 'select carrera.corre()'), pg_temp.pide('d', 'select carrera.corre()');
    commit;
  end loop;
end $$;
create temp view final as select v.n, v.persona, carrera.quedo(v.n) as quedo, v.n % 3 = 0 and v.n < 33 as deshecho from vueltas v;
select is((select count(*)::integer from final where not deshecho and quedo !~ ' · 1 (bank|mano) · paid$'), 0, 'cada venta queda con un solo pago');
select is((select count(*)::integer from final where deshecho and quedo !~ ' · 0 nadie · confirmed$'), 0, 'lo que alguien deshizo sigue deshecho: el aviso no lo repite');
select is((select string_agg(distinct persona, ', ' order by persona) from vueltas), '23514 sale_noted_by_bank_notice, bien', 'a la persona se le cobra o se le dice que ya está; nada más');
select is((select count(*)::integer from final where not deshecho and (persona = 'bien') is distinct from (quedo ~ ' · 1 mano ')), 0, 'y lo que se le dijo es lo que quedó');
select is((select count(*)::integer from public.bank_notice_payments where tenant_id = carrera.k(1) and state = 'waiting'), 0, 'ningún aviso quedó a medias');
select is((select count(*)::integer from public.sales_payments p where p.tenant_id = carrera.k(1) and p.deleted_at is null
  and (select count(*) from public.journal_entries e where e.tenant_id = p.tenant_id and e.source_module = 'sales_payments' and e.source_reference = p.id::text) <> 1), 0, 'cada pago con su asiento');
select is((select count(*)::integer from (select entry_id from public.journal_lines where tenant_id = carrera.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) x), 0, 'y los libros cuadran');
select cmp_ok((select count(*)::integer from vueltas where persona = 'bien'), '>', 3, 'varias veces ganó la persona');
select cmp_ok((select count(*)::integer from vueltas where persona <> 'bien'), '>', 3, 'y varias, el aviso');
select is((select count(*)::integer from pg_locks l join pg_stat_activity a on a.pid = l.pid where not l.granted and a.datname = current_database()), 0, 'nadie quedó esperando');
select is((select deadlocks::integer from pg_stat_database where datname = current_database()), 0, 'y ninguno se trabó con otro');
select diag(format('%s vueltas: ganó la persona %s, el aviso %s', count(*), count(*) filter (where persona = 'bien'), count(*) filter (where persona <> 'bien'))) from vueltas;
select public.dblink_disconnect(c) from unnest(array['a', 'b', 'c', 'd']) c;
select * from finish();
