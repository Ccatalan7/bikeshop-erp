-- El mayor de una cuenta suma todas sus líneas y el Libro se busca entero (20261222151000).
-- Datos sintéticos, con rollback.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, timezone, is_active) values
  ('15151000-0000-4000-8000-000000000001', 'Mayor uno', 'America/Santiago', true),
  ('15151000-0000-4000-8000-000000000002', 'Mayor dos', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('15151000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated',
       '15151000-' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from unnest(array['91', '92']) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('15151000-0000-4000-8000-000000000091', '15151000-0000-4000-8000-000000000001', 'accountant', '{"access_accounting":true}', true),
  ('15151000-0000-4000-8000-000000000092', '15151000-0000-4000-8000-000000000002', 'accountant', '{"access_accounting":true}', true);
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('15151000-0000-4000-8000-000000000011', '15151000-0000-4000-8000-000000000001', '1101', 'Caja', 'asset', 'currentAsset', true),
  ('15151000-0000-4000-8000-000000000012', '15151000-0000-4000-8000-000000000001', '4100', 'Ventas', 'income', 'operatingIncome', true),
  ('15151000-0000-4000-8000-000000000021', '15151000-0000-4000-8000-000000000002', '1101', 'Caja', 'asset', 'currentAsset', true);
-- 150 ventas de 10, una por día desde el 1 de enero; un borrador que no cuenta.
create function pg_temp.entry(n int) returns uuid language sql immutable as $$
  select ('15151000-0000-4000-8000-000000001' || lpad(n::text, 3, '0'))::uuid $$;
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, status, total_debit, total_credit)
select pg_temp.entry(n), '15151000-0000-4000-8000-000000000001', 'AC-' || lpad(n::text, 5, '0'), date '2026-01-01' + n - 1,
       case when n = 3 then 'Arriendo del galpón' else 'Venta ' || n end, 'sales', 'sales_invoices',
       case when n = 151 then 'draft' else 'posted' end, 10, 10
  from generate_series(1, 151) n;
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
select '15151000-0000-4000-8000-000000000001', pg_temp.entry(n), a.id, a.code, a.name, '',
       case when a.code = '1101' then 10 else 0 end, case when a.code = '1101' then 0 else 10 end
  from generate_series(1, 151) n
  join public.accounts a on a.tenant_id = '15151000-0000-4000-8000-000000000001';
set local session_replication_role = origin;

create function pg_temp.be(p_last text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', '15151000-0000-4000-8000-0000000000' || p_last, true);
  perform set_config('request.jwt.claims', json_build_object('sub', '15151000-0000-4000-8000-0000000000' || p_last, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.book(p_code text, p_from date default null, p_to date default null, p_offset int default 0) returns jsonb language sql as $$
  select public.account_ledger_v1(a.id, p_from, p_to, 100, p_offset) from public.accounts a where a.code = p_code $$;
create function pg_temp.sums(p jsonb) returns text language sql as $$
  select concat_ws('/', p->>'total', (p->>'debit')::numeric::int, (p->>'credit')::numeric::int, (p->>'balance')::numeric::int, jsonb_array_length(p->'rows')) $$;
select pg_temp.be('91');
set local role authenticated;

select is(pg_temp.sums(pg_temp.book('1101')), '150/1500/0/1500/100', 'el saldo es de las 150 líneas, no de las 100 que se ven');
select is(pg_temp.sums(pg_temp.book('1101', p_offset => 100)), '150/1500/0/1500/50', 'la página siguiente trae las que faltan');
select is(pg_temp.sums(pg_temp.book('4100')), '150/0/1500/1500/100', 'un ingreso se lee por el haber, como en el balance');
select is(pg_temp.sums(pg_temp.book('1101', '2026-01-11', '2026-01-20')), '10/100/0/200/10',
  'con fechas: el movimiento del período y el saldo al último día');
select is(pg_temp.book('1101')#>>'{rows,0,entry_number}' || ' ' || (pg_temp.book('1101')#>>'{rows,0,entry_date}'), 'AC-00150 2026-05-30',
  'lo más nuevo primero, con su número y su fecha');
select is(pg_temp.book('1101', '2026-01-03', '2026-01-03')#>>'{rows,0,description}', 'Arriendo del galpón', 'sin glosa en la línea, la del asiento');

select is((select string_agg(e.entry_number, ' ') from public.journal_entries e where e.search_text ~ 'galpon'), 'AC-00003',
  'el Libro se busca sin tildes, también lo más antiguo');
select is((select count(*)::int from public.journal_entries e where e.search_text ~ 'ac-?00007'), 1, 'y por su número');

select throws_ok($$select public.account_ledger_v1('15151000-0000-4000-8000-000000000021')$$, 'P0002', 'La cuenta no existe',
  'la cuenta de otro taller no existe');
select pg_temp.be('92');
select is(pg_temp.sums(pg_temp.book('1101')), '0/0/0/0/0', 'el otro taller ve la suya, vacía');
select is((select count(*)::int from public.journal_entries e where e.search_text ~ 'galpon'), 0, 'y no encuentra asientos ajenos');

reset role;
select ok(not has_function_privilege('anon', 'public.account_ledger_v1(uuid,date,date,integer,integer)', 'execute'), 'sólo con sesión');

select * from finish();
rollback;
