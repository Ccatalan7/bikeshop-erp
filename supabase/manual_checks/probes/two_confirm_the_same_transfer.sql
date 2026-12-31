-- Dos teléfonos confirman la misma transferencia a la vez, mientras alguien la cobra en el mesón y corre el correo (R-353).
--
-- Deja datos confirmados, porque las otras conexiones tienen que verlos: no va en supabase/tests. Corre en una copia que se bota:
--   scripts/db/test_production_shape.sh --offline supabase/manual_checks/probes/two_confirm_the_same_transfer.sql
-- (con `--apply <migración>` por lo que todavía no está en producción). Abre cuatro conexiones más con `dblink`: dos teléfonos sin
-- sesión, una persona en el mesón y una corrida del correo.
--
-- Qué demuestra: queda un solo pago, a uno solo se le dice «Anotado» y a los demás que ya estaba; nadie espera más que un instante y
-- ninguno se traba con otro.
begin;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
create schema confirma;
create function confirma.k(n integer) returns uuid language sql immutable as $$ select ('e3530000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (confirma.k(1), 'Taller Carrera', 'carrera-confirma@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select confirma.k(n), 'authenticated', 'authenticated', 'carrera-confirma-' || n || '@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now() from unnest(array[91, 92, 93]) n;
insert into public.employees (id, tenant_id, user_id, first_name, last_name, status) select confirma.k(80 + n), confirma.k(1), confirma.k(90 + n), 'Persona' || n, 'Inventada', 'active' from generate_series(1, 3) n;
delete from public.user_profiles where user_id in (select confirma.k(90 + n) from generate_series(1, 3) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) select confirma.k(90 + n), confirma.k(1), 'admin', '{}', true, confirma.k(80 + n) from generate_series(1, 3) n;
insert into public.attendances (tenant_id, employee_id, check_in, check_out) values (confirma.k(1), confirma.k(82), now() - interval '1 hour', null);
insert into public.website_settings (tenant_id, key, value) values (confirma.k(1), 'payment_transfer_account_number', '00001234') on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.company_settings (tenant_id, key, value) values (confirma.k(1), 'bank_notice_payment_mode', 'ask'), (confirma.k(1), 'agent_today_owner', confirma.k(91)::text) on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values (confirma.k(30), confirma.k(1), 'gmail', 'carrera@example.invalid', true);
insert into public.mail_senders (tenant_id, match_type, match_value, party_type, label) values (confirma.k(1), 'domain', 'banco.invalid', 'bank', 'Banco inventado');
insert into public.customers (id, tenant_id, name) select confirma.k(1000 + n), confirma.k(1), format('Nombre%s Apellido%s', n, n) from generate_series(1, 60) n;
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, date, status, subtotal, total, paid_amount, balance, items, created_at)
select confirma.k(2000 + n), confirma.k(1), 'CC-' || n, confirma.k(1000 + n), format('Nombre%s Apellido%s', n, n), now(), 'confirmed', 20000 + n, 20000 + n, 0, 20000 + n, '[]', now() - interval '1 hour' from generate_series(1, 60) n;

create function confirma.corre() returns text language plpgsql as $$
begin
  perform public.finish_mail_sync_run_v1(gen_random_uuid(), '{}'::jsonb, null);
  return 'listo';
end $$;
create function confirma.aviso(n integer) returns uuid language sql stable as $$ select notice.id from public.bank_notice_payments notice join public.mail_messages mail on mail.id = notice.message_id where mail.provider_message_id = 'confirma-' || n $$;
-- Llega el correo, se pregunta y cada teléfono recibe su clave.
create function confirma.avisa(n integer) returns text language plpgsql as $$
begin
  perform public.mail_upsert_messages_v1(confirma.k(30), jsonb_build_array(jsonb_build_object('provider_message_id', 'confirma-' || n, 'direction', 'in', 'from_address', 'avisos@banco.invalid', 'subject', 'Aviso de transferencia de fondos',
    'body_text', format(E'Le informamos que nuestro cliente NOMBRE%s APELLIDO%s ha efectuado una transferencia a su cuenta.\nMonto: $%s\nCuenta destino: 00001234', n, n, 20000 + n), 'received_at', clock_timestamp() - interval '5 minutes',
    'sender_proof', '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "pass", "dmarc_from": "banco.invalid"}'::jsonb)));
  perform confirma.corre();
  return (select state from public.bank_notice_payments where id = confirma.aviso(n)) || ' ' || (select string_agg(public.bank_notice_key_v1(confirma.aviso(n), told.user_id, encode(sha256(convert_to(confirma.clave(n, told.user_id), 'UTF8')), 'hex'))::text, ' ')
    from public.bank_notice_people told where told.notice_id = confirma.aviso(n));
end $$;
create function confirma.clave(n integer, p uuid) returns text language sql immutable as $$ select encode(sha256(convert_to(n || ':' || p, 'UTF8')), 'hex') $$;
create function confirma.cobra(n integer) returns text language plpgsql as $$
declare v_code text; v_hint text;
begin
  perform public.register_sales_payment_with_invoice_tax(confirma.k(2000 + n), (select id from public.payment_methods where tenant_id = confirma.k(1) and is_active and code = 'transfer' order by sort_order limit 1),
    'mano-' || n, 20000 + n, clock_timestamp(), null, null, 'no_tax');
  return 'bien';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint;
  return concat_ws(' ', v_code, nullif(v_hint, ''));
end $$;
create function confirma.quedo(n integer) returns text language sql stable as $$
  select (select concat_ws(' ', state, reason) from public.bank_notice_payments where id = confirma.aviso(n))
    || ' · ' || (select count(*) || ' ' || coalesce(string_agg(split_part(idempotency_key, '-', 1), ' '), 'nadie') from public.sales_payments where invoice_id = confirma.k(2000 + n) and deleted_at is null)
    || ' · ' || (select status from public.sales_invoices where id = confirma.k(2000 + n)) $$;
grant usage on schema confirma to anon;
commit;

select no_plan();
create extension if not exists dblink;
select public.dblink_connect(c, format('hostaddr=%s port=%s dbname=%s user=%s password=%s', inet_server_addr(), inet_server_port(), current_database(), current_user, 'postgres')) from unnest(array['a', 'b', 'c', 'd']) c;
-- a y b: los teléfonos, sin sesión y con el tope de tres segundos de `anon`. c: el mesón. d: el correo.
select count(*) from unnest(array['a', 'b']) c cross join lateral public.dblink(c, $q$select set_config('request.jwt.claims', '{"role": "anon"}', false) || set_config('statement_timeout', '3s', false) || set_config('role', 'anon', false)$q$) x(t text);
select count(*) from public.dblink('c', format('select set_config(''request.jwt.claims'', %L, false) || set_config(''request.jwt.claim.sub'', %L, false)', jsonb_build_object('sub', confirma.k(93), 'role', 'authenticated'), confirma.k(93))) x(t text);
select count(*) from public.dblink('d', $q$select set_config('request.jwt.claims', '{"role": "service_role"}', false)$q$) x(t text);
create function pg_temp.pide(c text, p_sql text) returns text language sql as $$ select x.t from public.dblink(c, p_sql) x(t text) $$;
create function pg_temp.contesta(c text) returns text language plpgsql as $$
declare v text;
begin
  select x.t into v from public.dblink_get_result(c, true) x(t text);
  perform 1 from public.dblink_get_result(c, true) x(t text);
  return v;
end $$;
create function pg_temp.boton(n integer, p integer) returns text language sql as $$
  select format('select v->>''state'' from public.bank_notice_confirm_v1(%L, %L) v', confirma.aviso(n), confirma.clave(n, confirma.k(p))) $$;
create function pg_temp.lo_que_dice(n integer, p integer) returns text language sql as $$
  select format('select v->>''words'' from public.bank_notice_confirm_v1(%L, %L) v', confirma.aviso(n), confirma.clave(n, confirma.k(p))) $$;

-- 1. Un teléfono está anotando y el otro aprieta -------------------------------------------------------------------------------------
select is(confirma.avisa(1), 'asked true true', 'se pregunta, con una clave para cada uno');
select public.dblink_exec('a', 'begin');
select is(pg_temp.pide('a', pg_temp.boton(1, 91)), 'noted', 'el dueño confirma');
select public.dblink_send_query('b', pg_temp.boton(1, 92));
select pg_sleep(0.3);
select is((select count(*)::integer from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock'), 1, 'el otro espera a que termine');
select is(pg_temp.pide('d', 'select confirma.corre()'), 'listo', 'la corrida del correo no se queda esperando');
select public.dblink_exec('a', 'commit');
select is(pg_temp.contesta('b'), 'already', 'y se entera de que ya está');
select is(confirma.quedo(1), 'noted · 1 bank · paid', 'un solo pago');

-- 2. Alguien la cobra en el mesón y todavía no termina ----------------------------------------------------------------------------------
select confirma.avisa(2);
select public.dblink_exec('c', 'begin');
select is(pg_temp.pide('c', 'select confirma.cobra(2)'), 'bien', 'la están cobrando en el mesón');
select is(pg_temp.pide('b', pg_temp.boton(2, 92)), 'retry', 'el teléfono no se queda pegado');
select is(pg_temp.pide('b', pg_temp.lo_que_dice(2, 92)), 'No se pudo anotar · falta confirmar', 'y dice en qué quedó');
select public.dblink_exec('c', 'commit');
select is(pg_temp.pide('b', pg_temp.boton(2, 92)), 'already', 'y al segundo toque ya está anotada');
select is(confirma.quedo(2), 'left already_noted · 1 mano · paid', 'un solo pago, el del mesón');

-- 3. El teléfono está anotando y alguien cobra en el mesón ---------------------------------------------------------------------------------
select confirma.avisa(3);
select public.dblink_exec('a', 'begin');
select is(pg_temp.pide('a', pg_temp.boton(3, 91)), 'noted', 'se confirma desde el teléfono');
select public.dblink_send_query('c', 'select confirma.cobra(3)');
select pg_sleep(0.3);
select public.dblink_exec('a', 'commit');
select is(pg_temp.contesta('c'), '23514 sale_noted_by_bank_notice', 'en el mesón se le dice que ya está');
select is(confirma.quedo(3), 'noted · 1 bank · paid', 'un solo pago');

-- 4. Todos a la vez, cuarenta veces ----------------------------------------------------------------------------------------------------------
create temp table vueltas (n integer, uno text, otro text, meson text, demora numeric);
do $$
declare v_from timestamptz; v_uno text; v_otro text; v_meson text; v_slow numeric; v_order integer;
begin
  for i in 4..43 loop
    perform confirma.avisa(i);
    commit;
    v_order := i % 4;
    v_from := clock_timestamp();
    -- Cada vez parte otro, con unos milisegundos de distancia. En una de cada cuatro no hay nadie en el mesón.
    if v_order = 0 then perform public.dblink_send_query('c', format('select confirma.cobra(%s)', i)); perform pg_sleep((i % 7) * 0.003); end if;
    perform public.dblink_send_query('a', pg_temp.boton(i, 91));
    if v_order = 1 then perform public.dblink_send_query('c', format('select confirma.cobra(%s)', i)); end if;
    perform pg_sleep((i % 5) * 0.004);
    perform public.dblink_send_query('b', pg_temp.boton(i, 92));
    perform public.dblink_send_query('d', 'select confirma.corre()');
    if v_order = 2 then perform public.dblink_send_query('c', format('select confirma.cobra(%s)', i)); end if;
    v_uno := pg_temp.contesta('a'); v_otro := pg_temp.contesta('b');
    v_slow := extract(epoch from clock_timestamp() - v_from) * 1000;
    v_meson := case when v_order < 3 then pg_temp.contesta('c') end;
    perform pg_temp.contesta('d');
    -- Quien recibió «prueba de nuevo», prueba de nuevo.
    if v_uno = 'retry' then v_uno := 'retry ' || pg_temp.pide('a', pg_temp.boton(i, 91)); end if;
    if v_otro = 'retry' then v_otro := 'retry ' || pg_temp.pide('b', pg_temp.boton(i, 92)); end if;
    insert into vueltas values (i, v_uno, v_otro, v_meson, v_slow);
    commit;
    perform pg_temp.pide('d', 'select confirma.corre()');
    commit;
  end loop;
end $$;
select is((select count(*)::integer from vueltas v where confirma.quedo(v.n) !~ ' · 1 (bank|mano) · paid$'), 0, 'cada venta queda con un solo pago');
select is((select count(*)::integer from vueltas where (uno ~ 'noted$')::integer + (otro ~ 'noted$')::integer + (meson is not distinct from 'bien')::integer <> 1), 0, 'y uno solo recibe «Anotado»');
select is((select string_agg(distinct x, ', ' order by x) from vueltas, unnest(array[uno, otro]) x where x !~ 'noted$'), 'already', 'a los demás se les dice que ya estaba')
 where not exists (select 1 from vueltas where uno like 'retry%' or otro like 'retry%');
select is((select count(*)::integer from vueltas, unnest(array[uno, otro]) x where x !~ '^(retry )?(noted|already)$'), 0, 'ninguno recibe otra cosa');
select is((select count(*)::integer from vueltas where meson not in ('bien', '23514 sale_noted_by_bank_notice')), 0, 'y en el mesón se cobra o se sabe que ya está');
select is((select count(*)::integer from public.bank_notice_payments where tenant_id = confirma.k(1) and state not in ('noted', 'left')), 0, 'ningún aviso quedó a medias');
select is((select count(*)::integer from public.sales_payments p where p.tenant_id = confirma.k(1) and p.deleted_at is null
  and (select count(*) from public.journal_entries e where e.tenant_id = p.tenant_id and e.source_module = 'sales_payments' and e.source_reference = p.id::text) <> 1), 0, 'cada pago con su asiento');
select is((select count(*)::integer from (select entry_id from public.journal_lines where tenant_id = confirma.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) x), 0, 'y los libros cuadran');
select is((select count(*)::integer from pg_locks l join pg_stat_activity a on a.pid = l.pid where not l.granted and a.datname = current_database()), 0, 'nadie quedó esperando');
select is((select deadlocks::integer from pg_stat_database where datname = current_database()), 0, 'y ninguno se trabó con otro');
select diag(format('%s vueltas: anotó el dueño %s, el otro teléfono %s, el mesón %s; la más lenta, %s ms', count(*), count(*) filter (where uno ~ 'noted$'), count(*) filter (where otro ~ 'noted$'), count(*) filter (where meson = 'bien'), round(max(demora)))) from vueltas;
select public.dblink_disconnect(c) from unnest(array['a', 'b', 'c', 'd']) c;
select * from finish();
