-- R-134 (20261219051000): las lecturas contables preguntan el taller una vez, y suman el período.
--
-- `tenant_id = user_tenant_id()` llama a la función por cada fila que el filtro mira: el gráfico de
-- Inicio la llamaba 25.731 veces, 651 de sus 753 ms. Con `(select …)` se calcula una vez.
-- El balance de comprobación y los saldos por tipo y por categoría sumaban además las líneas de
-- cualquier fecha y de asientos sin contabilizar.
-- Datos sintéticos, con rollback.
begin;
select plan(21);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Las que todavía preguntan por fila el 2026-12-19. La lista sólo puede achicarse: una lectura
-- nueva se escribe con `(select public.user_tenant_id())`.
create temp table still_asking(fn text) on commit drop;
insert into still_asking values
  ('apply_job_bike_memory_v1'), ('assistant_preferences_v1'), ('confirm_payroll_voucher_internal'),
  ('conversation_jobs_v1'), ('convert_product_inventory_to_non_stock'), ('decline_mechanic_job_line_v1'),
  ('ensure_account_internal'), ('ensure_payroll_line_expense'), ('get_mechanic_job_time_metrics'),
  ('get_payroll_voucher_line_settlements_internal'), ('get_product_conversion_status'),
  ('get_product_ids_for_spec_family_v1'), ('get_product_spec_bindings_v1'), ('get_product_spec_contexts_v1'),
  ('get_product_spec_editor_context_v3'), ('get_product_spec_member_profiles_v1'),
  ('get_product_spec_research_application_status_v1'), ('get_product_spec_research_receipt_v1'),
  ('get_product_spec_research_revocation_v1'), ('get_product_spec_research_snapshot_v2'),
  ('get_product_spec_snapshot_v1'), ('get_stock_adjustment_details'), ('mechanic_job_line_approvals_v1'),
  ('mechanic_job_line_stock_v1'), ('mechanic_job_quote_versions_v1'), ('pay_payroll_voucher_internal'),
  ('refresh_payroll_voucher_status'), ('restore_product_conversion_state'), ('revert_payroll_payment_internal'),
  ('revert_payroll_to_draft_internal'), ('smart_task_can_view_v1'), ('smart_task_service_notes_readable_v1'),
  ('workshop_job_tramos_v1');
create temp table asking on commit drop as
  select distinct p.proname::text as fn
    from pg_proc p
    join pg_language l on l.oid = p.prolang
   where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
     and l.lanname in ('sql', 'plpgsql')
     and p.prosrc ~* 'tenant_id\s*=\s*(public\.)?user_tenant_id\s*\(\s*\)';
select is(
  (select coalesce(string_agg(a.fn, ', ' order by a.fn), '') from asking a where not exists (select 1 from still_asking s where s.fn = a.fn)),
  '', 'ninguna función nueva pregunta el taller en cada fila');
select is(
  (select count(*)::integer from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('get_income_expense_timeseries_internal', 'get_income_expense_daily_timeseries_internal',
                        'get_expense_period_details', 'get_income_statement_data_internal', 'get_balance_sheet_data',
                        'get_trial_balance', 'verify_accounting_equation', 'calculate_net_income', 'get_expense_breakdown')
      and p.prosrc ~ '\(select public\.user_tenant_id\(\)\)'),
  9, 'las que muestran los reportes la preguntan una vez');

-- Dos talleres. En el uno: diciembre con una venta de 1.000 y un arriendo de 300, noviembre con una
-- venta de 50, y un asiento de diciembre sin contabilizar por 7. En el dos: 9.000.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, timezone, is_active) values
  ('13405100-0000-4000-8000-000000000001', 'Cuentas uno', 'America/Santiago', true),
  ('13405100-0000-4000-8000-000000000002', 'Cuentas dos', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('13405100-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated',
       'cuentas-' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from unnest(array['91', '92', '93']) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('13405100-0000-4000-8000-000000000091', '13405100-0000-4000-8000-000000000001', 'accountant', '{"access_accounting":true}', true),
  ('13405100-0000-4000-8000-000000000092', '13405100-0000-4000-8000-000000000002', 'accountant', '{"access_accounting":true}', true),
  ('13405100-0000-4000-8000-000000000093', '13405100-0000-4000-8000-000000000001', 'mechanic', '{}', true);
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('13405100-0000-4000-8000-000000000011', '13405100-0000-4000-8000-000000000001', '1101', 'Caja', 'asset', 'currentAsset', true),
  ('13405100-0000-4000-8000-000000000012', '13405100-0000-4000-8000-000000000001', '4101', 'Ventas', 'income', 'operatingIncome', true),
  ('13405100-0000-4000-8000-000000000013', '13405100-0000-4000-8000-000000000001', '5101', 'Arriendo', 'expense', 'operatingExpense', true),
  ('13405100-0000-4000-8000-000000000014', '13405100-0000-4000-8000-000000000001', '1102', 'Banco sin uso', 'asset', 'currentAsset', true),
  ('13405100-0000-4000-8000-000000000021', '13405100-0000-4000-8000-000000000002', '1101', 'Caja', 'asset', 'currentAsset', true),
  ('13405100-0000-4000-8000-000000000022', '13405100-0000-4000-8000-000000000002', '4101', 'Ventas', 'income', 'operatingIncome', true);
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit) values
  ('13405100-0000-4000-8000-000000000031', '13405100-0000-4000-8000-000000000001', 'C-1', '2026-12-05', 'Venta', 'sale', 'posted', 1000, 1000),
  ('13405100-0000-4000-8000-000000000032', '13405100-0000-4000-8000-000000000001', 'C-2', '2026-12-10', 'Arriendo', 'expense', 'posted', 300, 300),
  ('13405100-0000-4000-8000-000000000033', '13405100-0000-4000-8000-000000000001', 'C-3', '2026-11-20', 'Venta', 'sale', 'posted', 50, 50),
  ('13405100-0000-4000-8000-000000000034', '13405100-0000-4000-8000-000000000001', 'C-4', '2026-12-12', 'Borrador', 'sale', 'draft', 7, 7),
  ('13405100-0000-4000-8000-000000000035', '13405100-0000-4000-8000-000000000002', 'C-1', '2026-12-05', 'Venta', 'sale', 'posted', 9000, 9000);
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
select a.tenant_id, v.entry::uuid, a.id, a.code, a.name, 'Prueba', v.debit, v.credit
  from (values
    ('13405100-0000-4000-8000-000000000031', '13405100-0000-4000-8000-000000000011', 1000, 0),
    ('13405100-0000-4000-8000-000000000031', '13405100-0000-4000-8000-000000000012', 0, 1000),
    ('13405100-0000-4000-8000-000000000032', '13405100-0000-4000-8000-000000000013', 300, 0),
    ('13405100-0000-4000-8000-000000000032', '13405100-0000-4000-8000-000000000011', 0, 300),
    ('13405100-0000-4000-8000-000000000033', '13405100-0000-4000-8000-000000000011', 50, 0),
    ('13405100-0000-4000-8000-000000000033', '13405100-0000-4000-8000-000000000012', 0, 50),
    ('13405100-0000-4000-8000-000000000034', '13405100-0000-4000-8000-000000000011', 7, 0),
    ('13405100-0000-4000-8000-000000000034', '13405100-0000-4000-8000-000000000012', 0, 7),
    ('13405100-0000-4000-8000-000000000035', '13405100-0000-4000-8000-000000000021', 9000, 0),
    ('13405100-0000-4000-8000-000000000035', '13405100-0000-4000-8000-000000000022', 0, 9000)
  ) v(entry, account, debit, credit)
  join public.accounts a on a.id = v.account::uuid;
set local session_replication_role = origin;

create function pg_temp.be(p_last text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', '13405100-0000-4000-8000-0000000000' || p_last, true);
  perform set_config('request.jwt.claims', json_build_object('sub', '13405100-0000-4000-8000-0000000000' || p_last, 'role', 'authenticated')::text, true);
end $$;
create function pg_temp.trial(p_from text, p_to text) returns text language sql as $$
  select coalesce(string_agg(t.account_code || '=' || t.debit_total::integer || '/' || t.credit_total::integer || '/' || t.balance::integer, ' ' order by t.account_code), '')
    from public.get_trial_balance(p_from::timestamptz, p_to::timestamptz) t
$$;
select pg_temp.be('91');

-- El balance de comprobación: sólo el período, sólo lo contabilizado --------------------

select is(pg_temp.trial('2026-12-01', '2026-12-31'), '1101=1000/300/700 4101=0/1000/1000 5101=300/0/300',
  'diciembre es diciembre: ni la venta de noviembre ni el borrador');
select is(pg_temp.trial('2026-11-01', '2026-11-30'), '1101=50/0/50 4101=0/50/50', 'noviembre, lo suyo, y sin la cuenta que no se movió');
select is(pg_temp.trial('2026-11-01', '2026-12-31'), '1101=1050/300/750 4101=0/1050/1050 5101=300/0/300', 'los dos meses juntos');
select is(pg_temp.trial('2025-01-01', '2025-01-31'), '', 'un mes sin asientos no tiene nada');
select is(
  (select sum(t.debit_total) - sum(t.credit_total) from public.get_trial_balance('2026-12-01', '2026-12-31') t),
  0::numeric, 'y el debe es igual al haber');

-- Los saldos por tipo y por categoría ----------------------------------------------------

select is(
  (select string_agg(b.account_code || '=' || b.balance::integer, ' ' order by b.account_code)
     from public.get_balances_by_type('asset', '2026-11-01', '2026-11-30') b),
  '1101=50 1102=0', 'por tipo: noviembre, y la cuenta sin uso en cero');
select is(
  (select string_agg(b.account_code || '=' || b.balance::integer, ' ' order by b.account_code)
     from public.get_balances_by_category('operatingIncome', '2026-12-01', '2026-12-31') b),
  '4101=1000', 'por categoría: diciembre, sin el borrador');
select is(
  (select string_agg(b.account_code || '=' || b.balance::integer, ' ' order by b.account_code)
     from public.get_cumulative_balances_by_type('asset', '2026-11-30') b),
  '1101=50 1102=0', 'acumulado al 30 de noviembre: sin lo de diciembre');
select is(
  (select b.balance from public.get_cumulative_balances_by_type('asset', '2026-12-31') b where b.account_code = '1101'),
  public.get_cumulative_balance('13405100-0000-4000-8000-000000000011', '2026-12-31'),
  'y es el mismo saldo que la cuenta por sí sola');

-- Las demás responden lo de siempre ------------------------------------------------------

select is(public.calculate_net_income('2026-12-01', '2026-12-31'), 700::numeric, 'el resultado de diciembre');
select is(public.get_account_balance('13405100-0000-4000-8000-000000000012', '2026-12-01', '2026-12-31'), 1000::numeric, 'las ventas de diciembre');
select is(
  (select string_agg(s.account_code || '=' || s.amount::integer, ' ' order by s.account_code) from public.get_balance_sheet_data('2026-12-31') s),
  '1101=750', 'el balance al cierre');
select is(
  (select string_agg(e.account_name || '=' || e.amount::integer, ' ') from public.get_expense_breakdown('2026-12-01', '2026-12-31', 10) e),
  'Arriendo=300', 'los gastos de diciembre');
select is(
  (select string_agg(d.income::integer || '/' || d.expense::integer, ' ' order by d.period_start)
     from public.get_income_expense_daily_timeseries('2026-12-05 12:00-03', '2026-12-10 12:00-03', false) d where d.income <> 0 or d.expense <> 0),
  '1000/0 0/300', 'el gráfico por día');
select is(
  (select v.total_assets::integer || '/' || v.difference::integer from public.verify_accounting_equation('2026-12-31') v),
  '750/750', 'la ecuación, con el resultado todavía sin cerrar');

-- Cada taller lo suyo, también con el plan ya hecho --------------------------------------

select pg_temp.be('92');
select is(pg_temp.trial('2026-12-01', '2026-12-31'), '1101=9000/0/9000 4101=0/9000/9000', 'el otro taller ve sólo lo suyo');
select is(public.calculate_net_income('2026-12-01', '2026-12-31'), 9000::numeric, 'y su resultado');
select pg_temp.be('91');
select is(public.calculate_net_income('2026-12-01', '2026-12-31'), 700::numeric, 'y al volver, el primero ve el suyo');
select pg_temp.be('93');
select throws_ok($$select * from public.get_trial_balance('2026-12-01', '2026-12-31')$$, '42501', 'Accounting access denied',
  'quien no lleva la contabilidad no la lee');

select * from finish();
rollback;
