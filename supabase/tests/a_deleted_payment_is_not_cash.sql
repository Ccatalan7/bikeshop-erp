-- Un pago borrado no es plata que salió ni que entró (20261222150000). Datos sintéticos, con rollback.
-- El gráfico por mes y por día, el Estado de Resultados y el detalle dicen lo mismo en efectivo.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, timezone, is_active) values
  ('15150000-0000-4000-8000-000000000001', 'Borrados uno', 'America/Santiago', true),
  ('15150000-0000-4000-8000-000000000002', 'Borrados dos', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('15150000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated',
       '15150000-' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from unnest(array['91', '92']) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('15150000-0000-4000-8000-000000000091', '15150000-0000-4000-8000-000000000001', 'accountant', '{"access_accounting":true}', true),
  ('15150000-0000-4000-8000-000000000092', '15150000-0000-4000-8000-000000000002', 'accountant', '{"access_accounting":true}', true);
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('15150000-0000-4000-8000-000000000012', '15150000-0000-4000-8000-000000000001', '1101', 'Caja', 'asset', 'currentAsset', true);
insert into public.payment_methods (id, tenant_id, code, name, account_id) values
  ('15150000-0000-4000-8000-000000000011', '15150000-0000-4000-8000-000000000001', 'cash', 'Efectivo', '15150000-0000-4000-8000-000000000012');
insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, deleted_at) values
  (gen_random_uuid(), '15150000-0000-4000-8000-000000000001', gen_random_uuid(), '15150000-0000-4000-8000-000000000011', 1000, date_trunc('month', now() at time zone 'America/Santiago') at time zone 'America/Santiago', null),
  (gen_random_uuid(), '15150000-0000-4000-8000-000000000001', gen_random_uuid(), '15150000-0000-4000-8000-000000000011', 77, date_trunc('month', now() at time zone 'America/Santiago') at time zone 'America/Santiago', now());
insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, deleted_at) values
  (gen_random_uuid(), '15150000-0000-4000-8000-000000000001', gen_random_uuid(), '15150000-0000-4000-8000-000000000011', 400, date_trunc('month', now() at time zone 'America/Santiago') at time zone 'America/Santiago', null),
  (gen_random_uuid(), '15150000-0000-4000-8000-000000000001', gen_random_uuid(), '15150000-0000-4000-8000-000000000011', 400, date_trunc('month', now() at time zone 'America/Santiago') at time zone 'America/Santiago', now());
set local session_replication_role = origin;

create temp table span on commit drop as
  select first at time zone 'America/Santiago' as starts, (first + interval '1 month') at time zone 'America/Santiago' as ends
    from (select date_trunc('month', now() at time zone 'America/Santiago') as first) month;
grant select on span to authenticated;
create function pg_temp.be(p_last text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', '15150000-0000-4000-8000-0000000000' || p_last, true);
  perform set_config('request.jwt.claims', json_build_object('sub', '15150000-0000-4000-8000-0000000000' || p_last, 'role', 'authenticated')::text, true);
end $$;
select pg_temp.be('91');
set local role authenticated;

select is((select income::int || '/' || expense::int from public.get_income_expense_timeseries(1, true)),
  '1000/400', 'el gráfico por mes');
select is((select sum(d.income)::int || '/' || sum(d.expense)::int
             from span, public.get_income_expense_daily_timeseries(span.starts, span.starts + interval '1 day', true) d),
  '1000/400', 'el gráfico por día');
select is((select string_agg(s.account_code || '=' || s.amount::int, ' ' order by s.account_code)
             from span, public.get_income_statement_data(span.starts, span.ends - interval '1 microsecond', true) s where s.amount <> 0),
  '4000=1000 5000=400', 'el Estado de Resultados');
select is((select sum(d.amount)::int from span, public.get_expense_period_details(span.starts, span.ends, true) d),
  400, 'el detalle de lo que salió');
select is((select sum(d.amount)::int from span, public.get_income_period_details(span.starts, span.ends, true) d),
  1000, 'y el de lo que entró');

select throws_ok($$select public.normalize_journal_entry_to_clp(gen_random_uuid())$$, '42501', null,
  'una sesión no reescribe asientos');

select * from finish();
rollback;
