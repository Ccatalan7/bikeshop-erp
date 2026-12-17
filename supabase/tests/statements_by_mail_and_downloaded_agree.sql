-- La cartola que llega por correo y la que se baja del banco traen los mismos
-- movimientos en otro orden (20261218000000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local timezone = 'UTC';
select no_plan();

-- 1. Qué cartola del correo está importada ------------------------------------

select is(public.mail_statement_until_internal('Cartola Cuenta Vista Mensual', '2026-12-06T00:08:00Z'), '2026-11-30'::date,
  'la mensual cierra el mes anterior, con la fecha de Chile');
select is(public.mail_statement_until_internal('Cartola Cuenta Vista Diaria', '2026-12-17T07:33:00Z'), '2026-12-16'::date,
  'la otra cuenta hasta el día anterior');
select is(public.mail_statement_until_internal('Cartola Mensual', '2026-12-01T02:30:00Z'), '2026-10-30'::date,
  'a las 23:30 del 30 de noviembre en Chile todavía es noviembre, y octubre cerró un viernes');
select ok(not has_function_privilege('authenticated', 'public.mail_statement_until_internal(text,timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.bank_statement_row_repeat_internal(uuid,uuid)', 'execute')
      and not has_function_privilege('anon', 'public.bank_statement_row_repeat_internal(uuid,uuid)', 'execute'),
  'las dos reglas las usa la base, no la app');

set local session_replication_role = replica;
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'e6000000-0000-4000-8000-000000000002',
  'authenticated', 'authenticated', 'two-formats@example.invalid',
  '', now(), '{"account_type":"erp_staff"}'::jsonb, '{}'::jsonb, now(), now()
);
set local session_replication_role = origin;

create temp table ids as select
  gen_random_uuid() as tenant, gen_random_uuid() as box, gen_random_uuid() as bank,
  gen_random_uuid() as oct, gen_random_uuid() as nov, gen_random_uuid() as dic;

insert into public.tenants (id, shop_name, owner_email)
select tenant, 'Taller de prueba', 'cartolas@example.test' from ids;
insert into public.accounts (id, tenant_id, code, name, type, category, is_active)
select bank, tenant, '9910', 'Banco de prueba', 'asset', 'currentAsset', true from ids;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active)
select box, tenant, 'gmail', 'cartolas@example.test', true from ids;

-- La clase del correo la pone su lector; aquí se escribe directo.
set local session_replication_role = replica;
insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, direction, from_address, subject, kind, received_at)
select x.id, i.tenant, i.box, x.ref, 'in', 'cartola@banco.test', x.subject, 'statement', x.at
  from ids i cross join lateral (values
    (i.oct, 'm-oct', 'Cartola Cuenta Vista Mensual', '2026-11-06T00:17:00Z'::timestamptz),
    (i.nov, 'm-nov', 'Cartola Cuenta Vista Mensual', '2026-12-06T00:08:00Z'::timestamptz),
    (i.dic, 'm-dic', 'Cartola Cuenta Vista Diaria', '2026-12-17T07:33:00Z'::timestamptz)
  ) as x(id, ref, subject, at);
set local session_replication_role = origin;

create function pg_temp.done(p_message uuid) returns boolean language sql as $$
  select (public.mail_message_state_parts_internal(p_message)).done
$$;
create function pg_temp.bajada(p_sha text, p_days date[]) returns void language sql as $$
  with nueva as (
    insert into public.bank_statement_imports (tenant_id, erp_account_id, file_sha256, created_by)
    select tenant, bank, repeat(p_sha, 64), 'e6000000-0000-4000-8000-000000000002' from ids
    returning tenant_id, id
  )
  insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, booking_date, direction, amount,
                                          description, normalized_description, source_page, source_line_start, source_line_end, fingerprint)
  select n.tenant_id, n.id, 'r' || d.at, d.at::integer, d.day, 'credit', 12000, 'Traspaso De: Persona', 'traspaso de persona',
         1, d.at::integer, d.at::integer, repeat(p_sha, 64)
    from nueva n cross join unnest(p_days) with ordinality as d(day, at)
$$;

select ok(not pg_temp.done(oct), 'sin importar, octubre espera') from ids;

insert into public.bank_statement_imports (tenant_id, erp_account_id, file_sha256, source_metadata, created_by)
select tenant, bank, repeat('a', 64), jsonb_build_object('mail_message_id', dic), 'e6000000-0000-4000-8000-000000000002' from ids;
select ok(pg_temp.done(dic), 'la que se leyó queda importada') from ids;
select ok(not pg_temp.done(oct) and not pg_temp.done(nov),
  'traer la última no da por leídas las anteriores') from ids;

select pg_temp.bajada('b', array['2026-11-02', '2026-11-26']::date[]);
select ok(not pg_temp.done(nov), 'un archivo que termina antes no la cubre') from ids;
select pg_temp.bajada('c', array['2026-11-20', '2026-12-04']::date[]);
select ok(pg_temp.done(nov), 'uno que pasa por su último día, sí') from ids;
select ok(not pg_temp.done(oct), 'y la que nadie cubre sigue esperando') from ids;

-- 2. El mismo movimiento en las dos --------------------------------------------

insert into public.tenants (id, shop_name, timezone) values
  ('e6000000-0000-4000-8000-000000000001', 'Cartolas de dos formatos', 'America/Santiago');
set local session_replication_role = replica;
delete from public.payment_terminal_terms where tenant_id = 'e6000000-0000-4000-8000-000000000001';
delete from public.payment_terminal_profiles where tenant_id = 'e6000000-0000-4000-8000-000000000001';
delete from public.payment_methods where tenant_id = 'e6000000-0000-4000-8000-000000000001';
delete from public.accounts where tenant_id = 'e6000000-0000-4000-8000-000000000001';
insert into public.user_profiles (id, user_id, tenant_id, role, permissions, is_active) values (
  'e6000000-0000-4000-8000-000000000003', 'e6000000-0000-4000-8000-000000000002',
  'e6000000-0000-4000-8000-000000000001', 'accountant', '{"access_accounting":true}'::jsonb, true
);
set local session_replication_role = origin;

insert into public.accounts (id, tenant_id, code, name, type, category) values
  ('e6000000-0000-4000-8000-000000000010', 'e6000000-0000-4000-8000-000000000001', '1110', 'Banco', 'asset', 'currentAsset'),
  ('e6000000-0000-4000-8000-000000000011', 'e6000000-0000-4000-8000-000000000001', '2105', 'Cuentas por Pagar - Gastos', 'liability', 'currentLiability'),
  ('e6000000-0000-4000-8000-000000000013', 'e6000000-0000-4000-8000-000000000001', '6190', 'Gastos generales', 'expense', 'operatingExpense');
insert into public.payment_methods (id, tenant_id, code, name, account_id, default_tax_treatment) values
  ('e6000000-0000-4000-8000-000000000020', 'e6000000-0000-4000-8000-000000000001', 'transfer', 'Transferencia',
   'e6000000-0000-4000-8000-000000000010', 'no_tax');

select set_config('request.jwt.claims', '{"sub":"e6000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'e6000000-0000-4000-8000-000000000002', true);

create function pg_temp.fila(p_id text, p_ordinal integer, p_day date, p_amount numeric, p_balance numeric, p_text text)
returns jsonb language sql as $$
  select jsonb_build_object(
    'source_row_id', p_id, 'ordinal', p_ordinal, 'booking_date', p_day, 'operation_date', null,
    'direction', 'debit', 'amount', p_amount, 'description', p_text, 'normalized_description', lower(p_text),
    'counterparty_observed', null, 'document_number', null, 'balance', p_balance,
    'warning_codes', '[]'::jsonb, 'source_page', 1, 'source_line_start', p_ordinal, 'source_line_end', p_ordinal,
    'fingerprint', encode(extensions.digest(p_id || p_text, 'sha256'), 'hex'))
$$;
create function pg_temp.guarda(p_key text, p_sha text, p_mail text, p_rows jsonb)
returns jsonb language sql as $$
  select public.save_bank_statement_import_v1(
    p_key, repeat(p_sha, 64), null, 'e6000000-0000-4000-8000-000000000010',
    jsonb_strip_nulls(jsonb_build_object('source_type', 'pdf_text', 'mail_message_id', p_mail)), p_rows)
$$;
create function pg_temp.fila_id(p_id text) returns uuid language sql as $$
  select id from public.bank_statement_rows
   where tenant_id = 'e6000000-0000-4000-8000-000000000001' and source_row_id = p_id
$$;
create function pg_temp.gasto(p_id text) returns jsonb language sql as $$
  select jsonb_build_object('row_id', pg_temp.fila_id(p_id), 'action', 'create_expense',
    'expense', jsonb_build_object('account_id', 'e6000000-0000-4000-8000-000000000013',
      'payment_method_id', 'e6000000-0000-4000-8000-000000000020', 'description', 'Gasto ' || p_id))
$$;
create function pg_temp.alla(p_id text) returns jsonb language sql as $$
  select jsonb_build_object('row_id', pg_temp.fila_id(p_id), 'action', 'dismiss',
    'reason', 'Conciliado en otra cartola', 'settled_elsewhere', true)
$$;
create function pg_temp.queda(p_id text) returns jsonb language sql as $$
  select jsonb_build_object('row_id', pg_temp.fila_id(p_id), 'action', 'pending')
$$;
create function pg_temp.aplica(p_key text, p_sha text, p_actions jsonb) returns text language sql as $$
  select format('select public.apply_bank_reconciliation_actions_v3(%L, %s, %L, %L)',
                i.id, i.revision, p_key, p_actions)
    from public.bank_statement_imports i
   where i.tenant_id = 'e6000000-0000-4000-8000-000000000001' and i.file_sha256 = repeat(p_sha, 64)
$$;

-- La bajada del banco, a mediodía del 16: el arriendo, un sueldo y la primera de
-- dos transferencias de 4.000.
select pg_temp.guarda('dos:bajada', 'd', null, jsonb_build_array(
  pg_temp.fila('w1', 1, '2026-03-16', 4000, 323000, 'App-traspaso A: Elena Rojas Internet'),
  pg_temp.fila('w2', 2, '2026-03-16', 500000, 327000, 'App-traspaso A: Arriendos Del Sur Internet'),
  pg_temp.fila('w3', 3, '2026-03-16', 73000, 827000, 'App-traspaso A: Hernan Ibanez Internet')));
select lives_ok(pg_temp.aplica('dos:bajada-1', 'd',
    jsonb_build_array(pg_temp.gasto('w1'), pg_temp.gasto('w2'), pg_temp.gasto('w3'))),
  'la cartola bajada se concilia');

-- La del correo trae el día entero y en otro orden.
select pg_temp.guarda('dos:correo', 'e', 'correo-1', jsonb_build_array(
  pg_temp.fila('m1', 1, '2026-03-16', 500000, 400000, 'APP-TRASPASO A:Arriendos Del Sur'),
  pg_temp.fila('m2', 2, '2026-03-16', 73000, 327000, 'APP-TRASPASO A:Hernan Ibanez'),
  pg_temp.fila('m3', 3, '2026-03-16', 4000, 322000, 'APP-TRASPASO A:Otra Persona'),
  pg_temp.fila('m4', 4, '2026-03-16', 4000, 318000, 'APP-TRASPASO A:Elena Rojas')));

select throws_like(pg_temp.aplica('dos:correo-arriendo', 'e',
    jsonb_build_array(pg_temp.gasto('m1'), pg_temp.queda('m2'), pg_temp.queda('m3'), pg_temp.queda('m4'))),
  '%bank_reconciliation_row_settled_elsewhere%',
  'el arriendo no se contabiliza otra vez aunque el saldo impreso sea otro');
select throws_like(pg_temp.aplica('dos:correo-las-dos', 'e',
    jsonb_build_array(pg_temp.queda('m1'), pg_temp.queda('m2'), pg_temp.gasto('m3'), pg_temp.gasto('m4'))),
  '%bank_reconciliation_row_settled_elsewhere%',
  'de dos iguales, sólo una es nueva');
select throws_like(pg_temp.aplica('dos:correo-ninguna', 'e',
    jsonb_build_array(pg_temp.queda('m1'), pg_temp.queda('m2'), pg_temp.alla('m3'), pg_temp.alla('m4'))),
  '%bank_reconciliation_settled_elsewhere_unproven%',
  'y sólo una es la repetida');
select lives_ok(pg_temp.aplica('dos:correo-1', 'e',
    jsonb_build_array(pg_temp.alla('m1'), pg_temp.alla('m2'), pg_temp.gasto('m3'), pg_temp.alla('m4'))),
  'lo repetido queda anotado allá y lo nuevo se contabiliza');
select is((select count(*)::integer from public.expenses where tenant_id = 'e6000000-0000-4000-8000-000000000001'), 4,
  'cuatro movimientos, cuatro gastos');

-- La página siguiente parte el mismo día: otro de 4.000 no es el anterior.
select pg_temp.guarda('dos:correo-sigue', 'f', 'correo-2', jsonb_build_array(
  pg_temp.fila('n1', 1, '2026-03-16', 4000, 314000, 'APP-TRASPASO A:Elena Rojas'),
  pg_temp.fila('n2', 2, '2026-03-17', 9000, 305000, 'APP-TRASPASO A:Elena Rojas')));
-- Contra la bajada sí se compara: ella ya tiene uno de ese día.
select ok((select is_repeat and is_settled from public.bank_statement_row_repeat_internal(
    'e6000000-0000-4000-8000-000000000001', pg_temp.fila_id('n1'))),
  'una página del correo se compara con lo que se bajó del banco');
select ok((select not is_repeat and not is_settled from public.bank_statement_row_repeat_internal(
    'e6000000-0000-4000-8000-000000000001', pg_temp.fila_id('n2'))),
  'lo que nadie trajo antes es nuevo');
update public.bank_statement_imports set source_metadata = source_metadata || '{"mail_message_id":"correo-0"}'
 where tenant_id = 'e6000000-0000-4000-8000-000000000001' and file_sha256 = repeat('d', 64);
select ok((select not is_repeat and not is_settled from public.bank_statement_row_repeat_internal(
    'e6000000-0000-4000-8000-000000000001', pg_temp.fila_id('n1'))),
  'dos páginas seguidas del correo no se repiten entre sí');

create temp table catalogo on commit drop as
select public.get_bank_reconciliation_candidates_v2(
  'e6000000-0000-4000-8000-000000000010', '2026-03-01', '2026-03-31') as payload;
select is(
  (select jsonb_build_object('texto', item->>'description', 'correo', item->'mailed')
     from catalogo, jsonb_array_elements(payload->'reconciled_rows') item where item->>'source_row_id' = 'm3'),
  '{"texto":"APP-TRASPASO A:Otra Persona","correo":true}'::jsonb,
  'el catálogo dice qué imprimió el banco y si vino por correo');

-- Conciliar después una cartola más vieja no la vuelve lo último.
select pg_temp.guarda('dos:vieja', '9', 'correo-viejo', jsonb_build_array(
  pg_temp.fila('v1', 1, '2025-12-10', 480000, 900000, 'APP-TRASPASO A:Arriendos Del Sur')));
select lives_ok(pg_temp.aplica('dos:vieja-1', '9', jsonb_build_array(pg_temp.gasto('v1'))),
  'se concilia una de meses atrás');
select is(
  (select array_agg(item->>'booked_on') from (
     select item from jsonb_array_elements(public.get_bank_reconciliation_candidates_v2(
       'e6000000-0000-4000-8000-000000000010', '2025-12-01', '2026-03-31')->'decisions') with ordinality d(item, at)
      where item->>'description' ilike '%Arriendos Del Sur%' order by at) x),
  array['2026-03-16', '2025-12-10'],
  'y la decisión que se propone repetir sigue siendo la del movimiento más nuevo');

-- 3. El mismo archivo, leído mejor -------------------------------------------

select is(
  jsonb_array_length(pg_temp.guarda('dos:relee', 'f', 'correo-2', jsonb_build_array(
    pg_temp.fila('n1', 1, '2026-03-16', 4000, 314000, 'APP-TRASPASO A:Elena Rojas'),
    pg_temp.fila('n2', 2, '2026-03-17', 9000, 305000, 'APP-TRASPASO A:Elena Rojas'),
    pg_temp.fila('n3', 3, '2026-03-18', 1000, 304000, 'COMISION')))->'rows'),
  3, 'sin nada decidido, la lectura nueva reemplaza a la guardada');
select is(
  (select count(*)::integer from public.bank_statement_rows r join public.bank_statement_imports i on i.id = r.import_id
    where i.tenant_id = 'e6000000-0000-4000-8000-000000000001' and i.file_sha256 = repeat('f', 64)),
  3, 'y no deja las filas viejas');
select is(
  pg_temp.guarda('dos:relee-igual', 'f', 'correo-2', jsonb_build_array(
    pg_temp.fila('n1', 1, '2026-03-16', 4000, 314000, 'APP-TRASPASO A:Elena Rojas'),
    pg_temp.fila('n2', 2, '2026-03-17', 9000, 305000, 'APP-TRASPASO A:Elena Rojas'),
    pg_temp.fila('n3', 3, '2026-03-18', 1000, 304000, 'COMISION')))->'revision',
  (select to_jsonb(revision) from public.bank_statement_imports
    where tenant_id = 'e6000000-0000-4000-8000-000000000001' and file_sha256 = repeat('f', 64)),
  'la misma lectura no cambia nada');
select throws_like(
  $$select pg_temp.guarda('dos:relee-decidida', 'e', 'correo-1', jsonb_build_array(
    pg_temp.fila('m1', 1, '2026-03-16', 500000, 400000, 'APP-TRASPASO A:Arriendos Del Sur')))$$,
  '%bank_statement_import_shape_conflict%',
  'con algo decidido, lo guardado es lo que vale');

select * from finish();
rollback;
