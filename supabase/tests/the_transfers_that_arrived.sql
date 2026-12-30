-- ¿Llegó una transferencia? La cartola, el aviso del banco y lo que sólo está anotado (20261231380000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local timezone = 'UTC';
select no_plan();

-- 1. Con qué día la muestra el banco -------------------------------------------

set local session_replication_role = replica;
insert into public.chile_public_holidays (holiday_date, name, source) values ('2027-01-01', 'Año Nuevo', 'prueba') on conflict do nothing;
set local session_replication_role = origin;

select is(public.transfer_bank_day_internal('2026-12-29 13:59'), '2026-12-29'::date, 'antes de las 14:00, el mismo día');
select is(public.transfer_bank_day_internal('2026-12-29 14:00'), '2026-12-30'::date, 'desde las 14:00, el hábil siguiente');
select is(public.transfer_bank_day_internal('2026-12-26 11:00'), '2026-12-28'::date, 'un sábado, el lunes');
select is(public.transfer_bank_day_internal('2026-12-30 15:04'), '2027-01-04'::date,
  'el 31 de diciembre el banco no abre, y después vienen el feriado y el fin de semana');

-- 2. Un taller con las tres fuentes --------------------------------------------

set local session_replication_role = replica;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id::uuid, 'authenticated', 'authenticated', mail, '', now(), '{"account_type":"erp_staff"}'::jsonb, '{}'::jsonb, now(), now()
  from (values ('e7000000-0000-4000-8000-000000000002', 'llego-dueno@example.invalid'),
               ('e7000000-0000-4000-8000-000000000003', 'llego-mecanico@example.invalid'),
               ('e7000000-0000-4000-8000-000000000004', 'llego-contador@example.invalid'),
               ('e7000000-0000-4000-8000-000000000005', 'llego-otro@example.invalid')) x(id, mail);
insert into public.tenants (id, shop_name, timezone, is_active) values
  ('e7000000-0000-4000-8000-000000000001', 'Transferencias de prueba', 'America/Santiago', true),
  ('e7000000-0000-4000-8000-000000000009', 'Otro taller', 'America/Santiago', true);
delete from public.payment_terminal_terms where tenant_id in ('e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000009');
delete from public.payment_terminal_profiles where tenant_id in ('e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000009');
delete from public.payment_methods where tenant_id in ('e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000009');
delete from public.accounts where tenant_id in ('e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000009');
insert into public.user_profiles (id, user_id, tenant_id, role, permissions, is_active) values
  (gen_random_uuid(), 'e7000000-0000-4000-8000-000000000002', 'e7000000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true),
  (gen_random_uuid(), 'e7000000-0000-4000-8000-000000000003', 'e7000000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb, true),
  (gen_random_uuid(), 'e7000000-0000-4000-8000-000000000004', 'e7000000-0000-4000-8000-000000000001', 'mechanic', '{"read_mail":true}'::jsonb, true),
  (gen_random_uuid(), 'e7000000-0000-4000-8000-000000000005', 'e7000000-0000-4000-8000-000000000009', 'admin', '{}'::jsonb, true);
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('e7000000-0000-4000-8000-000000000010', 'e7000000-0000-4000-8000-000000000001', '1110', 'Banco', 'asset', 'currentAsset', true);
insert into public.payment_methods (id, tenant_id, code, name, account_id, default_tax_treatment) values
  ('e7000000-0000-4000-8000-000000000020', 'e7000000-0000-4000-8000-000000000001', 'transfer', 'Transferencia', 'e7000000-0000-4000-8000-000000000010', 'no_tax'),
  ('e7000000-0000-4000-8000-000000000021', 'e7000000-0000-4000-8000-000000000001', 'cash', 'Efectivo', 'e7000000-0000-4000-8000-000000000010', 'no_tax');
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values
  ('e7000000-0000-4000-8000-000000000030', 'e7000000-0000-4000-8000-000000000001', 'gmail', 'llego@example.test', true);

create function pg_temp.venta(p_n integer, p_quien text, p_monto numeric, p_cuando timestamptz, p_medio uuid) returns uuid language sql as $$
  with v as (
    insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, date, status, subtotal, total, paid_amount, balance, items)
    values (('e7000000-0000-4000-8000-0000000001' || lpad(p_n::text, 2, '0'))::uuid, 'e7000000-0000-4000-8000-000000000001',
            'FV-9000' || p_n, p_quien, p_cuando, 'paid', p_monto, p_monto, p_monto, 0, '[]'::jsonb) returning id)
  insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, net_amount, iva_amount, tax_treatment, date)
  select ('e7000000-0000-4000-8000-0000000002' || lpad(p_n::text, 2, '0'))::uuid, 'e7000000-0000-4000-8000-000000000001', v.id, p_medio,
         p_monto, p_monto, 0, 'no_tax', p_cuando from v
  returning id
$$;
create function pg_temp.aviso(p_ref text, p_quien text, p_monto text, p_cuando timestamptz, p_direccion text default 'in') returns void language sql as $$
  insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, direction, from_address, subject, kind, facts, received_at)
  values (gen_random_uuid(), 'e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000030', p_ref, p_direccion,
          'avisos@banco.test', 'Aviso de transferencia', 'transfer', jsonb_strip_nulls(jsonb_build_object('payer', p_quien, 'amount', p_monto)), p_cuando)
$$;
create function pg_temp.cartola(p_n integer, p_dia date, p_monto numeric, p_texto text, p_pago uuid default null) returns void language sql as $$
  with f as (
    insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, booking_date, direction, amount,
                                            description, normalized_description, source_page, source_line_start, source_line_end, fingerprint)
    values (gen_random_uuid(), 'e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000040', 'r' || p_n, p_n, p_dia, 'credit',
            p_monto, p_texto, lower(p_texto), 1, p_n, p_n, encode(extensions.digest('r' || p_n, 'sha256'), 'hex')) returning id)
  insert into public.bank_reconciliation_allocations (id, tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount,
                                                      match_kind, confidence, created_by)
  select gen_random_uuid(), 'e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000040', f.id, 'sales_payment', p_pago,
         p_monto, p_monto, 'direct', 'high', 'e7000000-0000-4000-8000-000000000002' from f where p_pago is not null
$$;
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by) values
  ('e7000000-0000-4000-8000-000000000040', 'e7000000-0000-4000-8000-000000000001', 'e7000000-0000-4000-8000-000000000010', repeat('7', 64),
   'e7000000-0000-4000-8000-000000000002');

-- A: avisada a las 15:34 y en la cartola del día siguiente, ya calzada.
select pg_temp.venta(1, 'Elena Prueba', 64000, '2026-12-02 18:40Z', 'e7000000-0000-4000-8000-000000000020');
select pg_temp.aviso('a', 'ELENA PRUEBA ROJAS', '64000', '2026-12-02 18:34Z');
select pg_temp.cartola(1, '2026-12-03', 64000, 'Traspaso De: Elena Prueba Rojas', 'e7000000-0000-4000-8000-000000000201');
-- B: sólo en la cartola. Un abono de tarjetas no es una transferencia.
select pg_temp.cartola(2, '2026-12-04', 12000, 'TRASPASO DE:MARIO PRUEBA SOTO');
select pg_temp.cartola(3, '2026-12-04', 90000, 'PAGO:Abonos Debito y Credito Transbank');
-- C: sólo avisada, con la cartola vieja, y nadie la anotó.
select pg_temp.aviso('c', 'NORA PRUEBA DIAZ', '100000', '2026-12-30 18:04Z');
-- D: anotada como transferencia, sin aviso ni cartola. En efectivo, no se busca.
select pg_temp.venta(4, 'Pedro Prueba', 44000, '2026-12-29 20:41Z', 'e7000000-0000-4000-8000-000000000020');
select pg_temp.venta(5, 'Julia Prueba', 9000, '2026-12-29 20:45Z', 'e7000000-0000-4000-8000-000000000021');
-- E: avisada y anotada, todavía sin cartola.
select pg_temp.venta(6, 'Ines Prueba', 25000, '2026-12-29 15:20Z', 'e7000000-0000-4000-8000-000000000020');
select pg_temp.aviso('e', 'INES PRUEBA LEON', '25000', '2026-12-29 15:10Z');
-- F: un aviso sin monto y uno que mandó el taller no cuentan.
select pg_temp.aviso('f', 'SIN MONTO', null, '2026-12-29 16:00Z');
select pg_temp.aviso('g', 'LO MANDAMOS', '7000', '2026-12-29 16:00Z', 'out');
set local session_replication_role = origin;

create function pg_temp.como(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  select set_config('request.jwt.claim.sub', p_user::text, true);
$$;
create function pg_temp.lista(p_desde date, p_hasta date, p_monto numeric default null) returns text language sql as $$
  select string_agg(concat_ws(' ', r->>'day', r->>'hour', r->>'amount', r->>'proof', r->>'bankDay', r->>'sale'), E'\n' order by n)
    from jsonb_array_elements(public.transfers_received_v1(p_desde, p_hasta, p_monto)->'received') with ordinality x(r, n)
$$;

select pg_temp.como('e7000000-0000-4000-8000-000000000002');
select is(pg_temp.lista('2026-12-01', '2026-12-10'),
  E'2026-12-04 12000 statement 2026-12-04\n2026-12-02 15:34 64000 statement 2026-12-03 FV-90001',
  'la avisada y en la cartola sale una vez, con su hora, su día en el banco y su venta; las tarjetas no entran');
select is(pg_temp.lista('2026-12-29', '2026-12-30'),
  E'2026-12-30 15:04 100000 bank_notice 2027-01-04\n2026-12-29 12:10 25000 bank_notice 2026-12-29 FV-90006',
  'lo que la cartola todavía no trae sale por su aviso, y dice con qué fecha buscarlo en el banco');
select is(pg_temp.lista('2026-12-29', '2026-12-30', 44000), null, 'por monto: de ésa no hay prueba');
select is((select string_agg(r->>'sale' || ' ' || (r->>'amount'), ',')
             from jsonb_array_elements(public.transfers_received_v1('2026-12-29', '2026-12-30')->'notedWithoutProof') r),
  'FV-90004 44000', 'anotada sin prueba, sólo la que no tiene aviso ni cartola: ni el efectivo ni la avisada');
select is(public.transfers_received_v1('2026-12-29', '2026-12-30')->>'statementUntil', '2026-12-04', 'dice hasta qué día llega la cartola');

-- 3. Quién la ve ---------------------------------------------------------------

select pg_temp.como('e7000000-0000-4000-8000-000000000004');
select is(pg_temp.lista('2026-12-01', '2026-12-30'),
  E'2026-12-30 15:04 100000 bank_notice 2027-01-04\n2026-12-29 12:10 25000 bank_notice 2026-12-29 FV-90006\n2026-12-02 15:34 64000 bank_notice 2026-12-03 FV-90001',
  'quien sólo lee el correo ve los avisos, no la cartola');
select ok(public.transfers_received_v1('2026-12-01', '2026-12-30')->'statementUntil' = 'null'::jsonb, 'y no se le dice de ella');
select pg_temp.como('e7000000-0000-4000-8000-000000000003');
select throws_ok($$ select public.transfers_received_v1('2026-12-01', '2026-12-30') $$, '42501', null, 'sin ninguna de las dos, no');
select pg_temp.como('e7000000-0000-4000-8000-000000000005');
select is(public.transfers_received_v1('2026-12-01', '2026-12-30')->'received', '[]'::jsonb, 'otro taller no ve nada de éste');
select throws_ok($$ select public.transfers_received_v1('2026-01-01', '2026-12-30') $$, '22023', null, 'un año entero no se pide de una vez');
select ok(not has_function_privilege('anon', 'public.transfers_received_v1(date,date,numeric)', 'execute')
      and has_function_privilege('authenticated', 'public.transfers_received_v1(date,date,numeric)', 'execute')
      and not has_function_privilege('authenticated', 'public.transfer_bank_day_internal(timestamp)', 'execute'), 'los permisos');
select is((select provolatile::text from pg_proc where oid = 'public.transfers_received_v1(date,date,numeric)'::regprocedure), 's', 'sólo lee');
select ok(length(obj_description('public.transfers_received_v1(date,date,numeric)'::regprocedure, 'pg_proc')) <= 600,
  'el asistente alcanza a leer entera la explicación');

select * from finish();
rollback;
