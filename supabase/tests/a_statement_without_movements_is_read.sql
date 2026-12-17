-- Una cartola que cierra como abrió se guarda como leída, y una conciliación
-- recibe todas las que llegaron por correo (20261218002000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local timezone = 'UTC';
select plan(11);

insert into public.tenants (id, shop_name, timezone) values
  ('e7000000-0000-4000-8000-000000000001', 'Cartola quieta', 'America/Santiago');
set local session_replication_role = replica;
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'e7000000-0000-4000-8000-000000000002',
  'authenticated', 'authenticated', 'still-statement@example.invalid',
  '', now(), '{"account_type":"erp_staff"}'::jsonb, '{}'::jsonb, now(), now()
);
delete from public.accounts where tenant_id = 'e7000000-0000-4000-8000-000000000001';
insert into public.user_profiles (id, user_id, tenant_id, role, permissions, is_active) values (
  'e7000000-0000-4000-8000-000000000003', 'e7000000-0000-4000-8000-000000000002',
  'e7000000-0000-4000-8000-000000000001', 'accountant', '{"access_accounting":true}'::jsonb, true
);
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('e7000000-0000-4000-8000-000000000004', 'e7000000-0000-4000-8000-000000000001', 'gmail', 'quieta@example.test', true);
-- La clase del correo la pone su lector; aquí se escribe directo.
insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, direction, from_address, subject, kind, received_at) values
  ('e7000000-0000-4000-8000-000000000005', 'e7000000-0000-4000-8000-000000000001',
   'e7000000-0000-4000-8000-000000000004', 'm-quieta', 'in', 'cartola@banco.test',
   'Cartola Cuenta Vista Mensual', 'statement', '2026-12-06T00:08:00Z');
set local session_replication_role = origin;
insert into public.accounts (id, tenant_id, code, name, type, category) values
  ('e7000000-0000-4000-8000-000000000010', 'e7000000-0000-4000-8000-000000000001', '1110', 'Banco', 'asset', 'currentAsset');

select set_config('request.jwt.claims', '{"sub":"e7000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'e7000000-0000-4000-8000-000000000002', true);

create function pg_temp.guarda(p_key text, p_sha text, p_opens bigint, p_closes bigint, p_rows jsonb)
returns jsonb language sql as $$
  select public.save_bank_statement_import_v1(
    p_key, repeat(p_sha, 64), null, 'e7000000-0000-4000-8000-000000000010',
    jsonb_strip_nulls(jsonb_build_object(
      'source_type', 'pdf_text',
      'mail_message_id', 'e7000000-0000-4000-8000-000000000005',
      'opening_balance', p_opens, 'closing_balance', p_closes)), p_rows)
$$;
create function pg_temp.fila(p_id text, p_ordinal integer, p_amount numeric, p_direction text)
returns jsonb language sql as $$
  select jsonb_build_object(
    'source_row_id', p_id, 'ordinal', p_ordinal, 'booking_date', '2026-11-30', 'operation_date', null,
    'direction', p_direction, 'amount', p_amount, 'description', 'Movimiento ' || p_id,
    'normalized_description', 'movimiento ' || p_id, 'counterparty_observed', null, 'document_number', null,
    'balance', null, 'warning_codes', '[]'::jsonb, 'source_page', 1,
    'source_line_start', p_ordinal, 'source_line_end', p_ordinal,
    'fingerprint', encode(extensions.digest(p_id, 'sha256'), 'hex'))
$$;

-- 1. Vacía sólo si la cartola misma lo prueba ---------------------------------

select throws_like(
  $$select pg_temp.guarda('quieta:sin-saldos', 'a', null, null, '[]'::jsonb)$$,
  '%bank_statement_import_payload_invalid%', 'sin los saldos impresos no se guarda vacía');
select throws_like(
  $$select pg_temp.guarda('quieta:distintos', 'a', 640000, 610000, '[]'::jsonb)$$,
  '%bank_statement_import_payload_invalid%', 'si el saldo cambió, faltan movimientos por leer');
select ok(not (public.mail_message_state_parts_internal('e7000000-0000-4000-8000-000000000005')).done,
  'hasta ahí el correo sigue esperando');

create temp table guardada as
select pg_temp.guarda('quieta:1', 'a', 640000, 640000, '[]'::jsonb) as receipt;
select is((select jsonb_build_object('status', receipt->'status', 'rows', receipt->'rows', 'revision', receipt->'revision') from guardada),
  '{"status":"reconciled","rows":[],"revision":1}'::jsonb, 'cierra como abrió: queda leída y sin nada por decidir');
select ok((public.mail_message_state_parts_internal('e7000000-0000-4000-8000-000000000005')).done,
  'y su correo queda hecho');
select is((select pg_temp.guarda('quieta:2', 'a', 640000, 640000, '[]'::jsonb)->>'import_id'),
  (select receipt->>'import_id' from guardada), 'leerla otra vez no la duplica');

-- 2. Si una lectura mejor encuentra algo, vuelve a estar por revisar -----------

select is((select jsonb_build_object('status', r->'status', 'filas', jsonb_array_length(r->'rows'))
             from (select pg_temp.guarda('quieta:3', 'a', 640000, 640000,
               jsonb_build_array(pg_temp.fila('uno', 1, 5000, 'debit'), pg_temp.fila('dos', 2, 5000, 'credit'))) as r) leida),
  '{"status":"review","filas":2}'::jsonb, 'dos que se anulan también son movimientos');

-- 3. Todas las del correo caben en una conciliación ----------------------------

create temp table paginas as
select n, (public.save_bank_statement_import_v1(
    'quieta:pagina-' || n, encode(extensions.digest('pagina-' || n, 'sha256'), 'hex'), null,
    'e7000000-0000-4000-8000-000000000010', '{"source_type":"pdf_text"}'::jsonb,
    jsonb_build_array(pg_temp.fila('p' || n, 1, 1000 + n, 'debit')))->>'import_id')::uuid as import_id
  from generate_series(1, 26) as n;
select is((select count(distinct import_id)::integer from paginas), 26, 'veintiséis páginas guardadas');

create temp table abierta as
select public.open_bank_reconciliation_session_v1('e7000000-0000-4000-8000-000000000010',
  (select array_agg(import_id order by n) from paginas)
    || (select (receipt->>'import_id')::uuid from guardada)) as receipt;
select is((select jsonb_array_length(receipt->'import_ids') from abierta), 27, 'y se revisan juntas');
select is(
  (select jsonb_build_object('cartolas', item->'statement_count', 'movimientos', item->'movement_count')
     from jsonb_array_elements(public.list_bank_reconciliation_sessions_v1('e7000000-0000-4000-8000-000000000010')) item),
  '{"cartolas":27,"movimientos":28}'::jsonb, 'la lista cuenta las dos cosas');
select throws_like(
  format('select public.open_bank_reconciliation_session_v1(%L, %L::uuid[])', 'e7000000-0000-4000-8000-000000000010',
    (select array_agg(gen_random_uuid()) from generate_series(1, 201))),
  '%bank_reconciliation_session_payload_invalid%', 'con un techo, por si acaso');

select * from finish();
rollback;
