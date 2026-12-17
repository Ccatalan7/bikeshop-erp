-- Un asiento manual se escribe entero, no se duplica y se deshace con su
-- reverso (20261218006000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local timezone = 'UTC';
select plan(18);

insert into public.tenants (id, shop_name, timezone) values
  ('e8000000-0000-4000-8000-000000000001', 'Taller del asiento', 'America/Santiago'),
  ('e8000000-0000-4000-8000-000000000101', 'Taller vecino', 'America/Santiago');
set local session_replication_role = replica;
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('e8000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'libro@example.invalid',
   '', now(), '{"account_type":"erp_staff"}'::jsonb, '{}'::jsonb, now(), now()),
  ('e8000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'meson@example.invalid',
   '', now(), '{"account_type":"erp_staff"}'::jsonb, '{}'::jsonb, now(), now());
delete from public.accounts where tenant_id in (
  'e8000000-0000-4000-8000-000000000001', 'e8000000-0000-4000-8000-000000000101');
insert into public.user_profiles (id, user_id, tenant_id, role, permissions, is_active) values
  ('e8000000-0000-4000-8000-000000000004', 'e8000000-0000-4000-8000-000000000002',
   'e8000000-0000-4000-8000-000000000001', 'accountant', '{"access_accounting":true}'::jsonb, true),
  ('e8000000-0000-4000-8000-000000000005', 'e8000000-0000-4000-8000-000000000003',
   'e8000000-0000-4000-8000-000000000001', 'cashier', '{}'::jsonb, true);
set local session_replication_role = origin;
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('e8000000-0000-4000-8000-000000000010', 'e8000000-0000-4000-8000-000000000001', '1110', 'Banco', 'asset', 'currentAsset', true),
  ('e8000000-0000-4000-8000-000000000011', 'e8000000-0000-4000-8000-000000000001', '3201', 'Utilidades retenidas', 'equity', 'capital', true),
  ('e8000000-0000-4000-8000-000000000012', 'e8000000-0000-4000-8000-000000000001', '6601', 'Comisiones', 'expense', 'financialExpense', true),
  ('e8000000-0000-4000-8000-000000000013', 'e8000000-0000-4000-8000-000000000001', '9999', 'Cuenta cerrada', 'asset', 'currentAsset', false),
  ('e8000000-0000-4000-8000-000000000110', 'e8000000-0000-4000-8000-000000000101', '1110', 'Banco del vecino', 'asset', 'currentAsset', true);

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;
create function pg_temp.saldo(p_code text) returns bigint language sql as $$
  select coalesce(sum(line.debit_amount - line.credit_amount), 0)::bigint
    from public.journal_lines line
   where line.tenant_id = 'e8000000-0000-4000-8000-000000000001' and line.account_code = p_code
$$;

select pg_temp.entra('e8000000-0000-4000-8000-000000000002');

-- 1. Entero, cuadrado y numerado por la base ----------------------------------

create temp table hecho as
select public.post_manual_journal_v1(
  'libro:1', '2026-01-31', 'adjustment', 'Comisión de enero', 'La cartola la muestra y nadie la anotó',
  '[{"account_code":"6601","debit":1500},{"account_code":"1110","credit":1500}]'::jsonb) as recibo;

select is((select recibo - 'entry_id' - 'entry_number' from hecho),
  '{"total":1500,"replayed":false}'::jsonb, 'el recibo dice cuánto y que es nuevo');
select is(
  (select jsonb_build_object('fecha', entry.entry_date, 'tipo', entry.type, 'motivo', entry.notes,
     'estado', entry.status, 'quien', entry.created_by, 'modulo', entry.source_module,
     'debe', entry.total_debit::bigint, 'haber', entry.total_credit::bigint)
     from public.journal_entries entry, hecho where entry.id = (recibo->>'entry_id')::uuid),
  '{"fecha":"2026-01-31","tipo":"adjustment","motivo":"La cartola la muestra y nadie la anotó","estado":"posted","quien":"e8000000-0000-4000-8000-000000000002","modulo":"Manual","debe":1500,"haber":1500}'::jsonb,
  'queda con fecha, motivo, estado y quién lo hizo');
select isnt((select recibo->>'entry_number' from hecho), null, 'el número lo pone la base');
select is(pg_temp.saldo('1110'), -1500::bigint, 'el banco baja');
select is(pg_temp.saldo('6601'), 1500::bigint, 'el gasto sube');

-- 2. Repetir el envío no lo duplica -------------------------------------------

select is(
  (select public.post_manual_journal_v1(
     'libro:1', '2026-01-31', 'adjustment', 'Comisión de enero', 'La cartola la muestra y nadie la anotó',
     '[{"account_code":"6601","debit":1500},{"account_code":"1110","credit":1500}]'::jsonb) - 'entry_number'),
  (select recibo - 'entry_number' || '{"replayed":true}'::jsonb from hecho), 'el mismo envío devuelve el mismo asiento');
select is(pg_temp.saldo('1110'), -1500::bigint, 'y el banco no se mueve otra vez');
select throws_like(
  $$select public.post_manual_journal_v1('libro:1', '2026-01-31', 'adjustment', 'Comisión de enero', null,
    '[{"account_code":"6601","debit":1600},{"account_code":"1110","credit":1600}]'::jsonb)$$,
  '%manual_journal_key_reused%', 'la misma clave con otro contenido no pisa lo guardado');

-- 3. Lo que no entra ----------------------------------------------------------

select throws_like(
  $$select public.post_manual_journal_v1('libro:2', '2026-01-31', 'manual', 'Descuadrado', null,
    '[{"account_code":"6601","debit":1500},{"account_code":"1110","credit":1400}]'::jsonb)$$,
  '%manual_journal_not_balanced%', 'descuadrado no');
select throws_like(
  $$select public.post_manual_journal_v1('libro:3', '2026-01-31', 'manual', 'Dos lados', null,
    '[{"account_code":"6601","debit":1500,"credit":1500},{"account_code":"1110","credit":1500}]'::jsonb)$$,
  '%manual_journal_amount_invalid%', 'una línea va al debe o al haber, no a los dos');
select throws_like(
  $$select public.post_manual_journal_v1('libro:4', '2026-01-31', 'manual', 'Cuenta ajena', null,
    '[{"account_id":"e8000000-0000-4000-8000-000000000110","debit":1500},{"account_code":"1110","credit":1500}]'::jsonb)$$,
  '%manual_journal_account_unknown%', 'la cuenta de otro taller no existe aquí');
select throws_like(
  $$select public.post_manual_journal_v1('libro:5', '2026-01-31', 'manual', 'Cuenta cerrada', null,
    '[{"account_code":"9999","debit":1500},{"account_code":"1110","credit":1500}]'::jsonb)$$,
  '%manual_journal_account_unknown%', 'ni una cuenta apagada');

-- 4. Se deshace con su reverso -------------------------------------------------

create temp table vuelto as
select public.reverse_manual_journal_v1('libro:1:reverso', (select (recibo->>'entry_id')::uuid from hecho), 'Ya estaba anotada') as recibo;
select is(pg_temp.saldo('1110'), 0::bigint, 'el reverso deja el banco como estaba');
select is(
  (select jsonb_build_object('reversa', entry.reversal_of_id, 'fecha', entry.entry_date)
     from public.journal_entries entry, vuelto where entry.id = (recibo->>'entry_id')::uuid),
  (select jsonb_build_object('reversa', recibo->'entry_id', 'fecha', '2026-01-31') from hecho),
  'dice a cuál da vuelta y queda en su mes');
select throws_like(
  format($$select public.reverse_manual_journal_v1('libro:1:otro', %L::uuid, 'Otra vez')$$,
    (select recibo->>'entry_id' from hecho)),
  '%manual_journal_already_reversed%', 'sólo se da vuelta una vez');
select throws_like(
  format($$select public.reverse_manual_journal_v1('libro:1:del-reverso', %L::uuid, 'Deshacer el reverso')$$,
    (select recibo->>'entry_id' from vuelto)),
  '%manual_journal_not_found%', 'un reverso no se reversa');

-- 5. Sólo quien lleva las cuentas ----------------------------------------------

select pg_temp.entra('e8000000-0000-4000-8000-000000000003');
select throws_like(
  $$select public.post_manual_journal_v1('libro:6', '2026-01-31', 'manual', 'Desde el mesón', null,
    '[{"account_code":"6601","debit":1500},{"account_code":"1110","credit":1500}]'::jsonb)$$,
  '%accounting_access_required%', 'sin acceso a contabilidad no se anota');
select ok(
  not has_function_privilege('anon', 'public.post_manual_journal_v1(text, date, text, text, text, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.reverse_manual_journal_v1(text, uuid, text, date)', 'execute')
  and not has_function_privilege('authenticated', 'public.manual_journal_content_internal(uuid)', 'execute'),
  'nadie sin sesión, y la lectura interna no se llama desde afuera');

select * from finish();
rollback;
