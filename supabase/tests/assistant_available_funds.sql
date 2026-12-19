-- El asistente sabe cuánto hay, qué viene y si una compra alcanza (20261218011000,
-- 20261218012000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

-- 1. Cómo queda el taller con una compra ------------------------------------------
-- Los mismos casos y las mismas respuestas que la app (`test/unit/cash_ahead_test.dart`):
-- la base contesta al asistente y la app, mientras se escribe el monto.
create temp table cuenta on commit drop as
select jsonb_build_object('cushion', 100000, 'budget', 41000, 'weeks', jsonb_build_array(
  jsonb_build_object('to', '2026-12-20', 'balance', 579000), jsonb_build_object('to', '2026-12-27', 'balance', 949000),
  jsonb_build_object('to', '2027-01-03', 'balance', 1349000), jsonb_build_object('to', '2027-01-10', 'balance', 247000))) as ahead;

create function pg_temp.compra(p_ahead jsonb, p_amount numeric) returns text language sql as $$
  select concat_ws(' ', r->>'state', r->>'left', r->>'on', r->>'per_week') from (select public.cash_ahead_spend_internal(p_ahead, p_amount) as r) x
$$;
select is((select array_agg(amount || ': ' || pg_temp.compra(ahead, amount) order by amount) from cuenta, unnest(array[1000, 50000, 147000, 147001, 247000, 247001]) amount),
  array['1000: enough 246000 2027-01-10 41000', '50000: enough 197000 2027-01-10 32000', '147000: enough 100000 2027-01-10 0',
    '147001: tight 99999 2027-01-10', '247000: tight 0 2027-01-10', '247001: short -1 2027-01-10'],
  'alcanza hasta una semana de sueldos, queda justo hasta cero, y bajo cero no alcanza');
select is((select pg_temp.compra(jsonb_set(ahead, '{weeks,2,balance}', '247000'), 200000) from cuenta), 'tight 47000 2027-01-03', 'de dos semanas iguales, la primera');
select is((select pg_temp.compra(ahead #- '{weeks,3}' #- '{weeks,2}' #- '{weeks,1}', 50000) from cuenta), 'enough 529000 2026-12-20 41000', 'con una sola semana, lo de siempre');
select is((select count(*) from cuenta, unnest(array[0, -1, null]::numeric[]) amount where public.cash_ahead_spend_internal(ahead, amount) is not null), 0::bigint, 'sin monto no dice nada');

-- 2. La puerta del asistente ------------------------------------------------------

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('a5f00000-0000-4000-8000-000000000001', 'Taller Asistente', 'asistente-fondos@example.invalid', 'America/Santiago', true),
  ('a5f00000-0000-4000-8000-000000000002', 'Taller Vacío', 'vacio-fondos@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id::uuid, 'authenticated', 'authenticated', mail || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from (values ('a5f00000-0000-4000-8000-000000000091', 'fondos-jefa'), ('a5f00000-0000-4000-8000-000000000092', 'fondos-meson'),
               ('a5f00000-0000-4000-8000-000000000093', 'fondos-vacio')) u(id, mail);
delete from public.user_profiles where user_id::text like 'a5f00000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('a5f00000-0000-4000-8000-000000000091', 'a5f00000-0000-4000-8000-000000000001', 'manager', '{}', true),
  ('a5f00000-0000-4000-8000-000000000092', 'a5f00000-0000-4000-8000-000000000001', 'cashier', '{}', true),
  ('a5f00000-0000-4000-8000-000000000093', 'a5f00000-0000-4000-8000-000000000002', 'manager', '{}', true);

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;
create function pg_temp.hoy() returns date language sql as $$ select (now() at time zone 'America/Santiago')::date $$;

-- $900.000 en la caja, seis planillas de $100.000 ya pagadas, un pago en tres
-- días con una barra en el nombre, y uno que venció hace diez.
set local session_replication_role = replica;
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit) values
  ('a5f00000-0000-4000-8000-000000000021', 'a5f00000-0000-4000-8000-000000000001', 'AF-1', pg_temp.hoy() - 30, 'Prueba', 'adjustment', 'posted', 900000, 900000);
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
select 'a5f00000-0000-4000-8000-000000000001', 'a5f00000-0000-4000-8000-000000000021', public.tenant_cash_account_internal('a5f00000-0000-4000-8000-000000000001'),
       '1101', 'Caja', 'Prueba', 900000, 0;
insert into public.payroll_vouchers (tenant_id, voucher_number, period_start, period_end, total_amount, status, paid_at)
select 'a5f00000-0000-4000-8000-000000000001', 'LIQ-AF-' || n, monday - 7 * n, monday - 7 * n + 6, 100000, 'paid', now()
  from (select date_trunc('week', pg_temp.hoy()::timestamp)::date - 7 as monday) last cross join generate_series(0, 5) n;
insert into public.planned_bills (id, tenant_id, label, amount, first_on) values
  ('a5f00000-0000-4000-8000-000000000031', 'a5f00000-0000-4000-8000-000000000001', 'Luz|agua', 30000, pg_temp.hoy() + 3),
  ('a5f00000-0000-4000-8000-000000000032', 'a5f00000-0000-4000-8000-000000000001', 'Seguro', 20000, pg_temp.hoy() - 10);
set local session_replication_role = origin;

create function pg_temp.fondos(p_spend numeric default null) returns jsonb language sql as $$ select public.assistant_available_funds_v1(p_spend)->'items'->0 $$;

select throws_ok($$select public.assistant_available_funds_v1(null)$$, '28000', null, 'sin sesión no se ve');
select pg_temp.entra('a5f00000-0000-4000-8000-000000000092');
select throws_ok($$select public.assistant_available_funds_v1(null)$$, '42501', 'AI tool is not available', 'quien no ve la contabilidad tampoco');

select pg_temp.entra('a5f00000-0000-4000-8000-000000000091');
set local role authenticated;
select is((select jsonb_build_object('total', j->'total', 'cash', j->'cash', 'bank', j->'bank', 'cards', j->'cardsToArrive', 'wages', j->'weeklyWages',
    'usual', j->'usualWeeklyPurchases', 'counted', j->'cashCountedOn', 'season', j->'season') from (select pg_temp.fondos() as j) x),
  '{"total": 900000, "cash": 900000, "bank": 0, "cards": 0, "wages": 100000, "usual": 0, "counted": null, "season": []}'::jsonb, 'cuánto hay');
select is((select j->'coming' from (select pg_temp.fondos() as j) x),
  (select jsonb_agg(line order by on_day, line) from (values
     (pg_temp.hoy() + 3, (pg_temp.hoy() + 3) || '|Luz agua|30000'),
     (date_trunc('week', pg_temp.hoy()::timestamp)::date + 7, (date_trunc('week', pg_temp.hoy()::timestamp)::date + 7) || '|Sueldos, cada lunes|100000|estimado')) l(on_day, line)),
  'lo que viene, con los sueldos dichos una vez');
select is((select j->'notSeenPaid' from (select pg_temp.fondos() as j) x), jsonb_build_array((pg_temp.hoy() - 10) || '|Seguro|20000'), 'y aparte lo que no aparece pagado');
select is((select array_agg(key order by key) from jsonb_each(pg_temp.fondos()) e where e.key like 'spend%' or e.key = 'weeklyPurchasesAfterSpend'),
  array['spend', 'spendLeaves', 'spendLeavesOn', 'spendState', 'weeklyPurchasesAfterSpend'], 'las mismas claves aunque no se pregunte por una compra');
select is((select count(*) from jsonb_each(pg_temp.fondos()) e where (e.key like 'spend%' or e.key = 'weeklyPurchasesAfterSpend') and e.value <> 'null'), 0::bigint, 'y vacías');
select is((select j->>'spendState' || ' ' || (j->>'spend') || ' ' || ((j->>'spendLeaves')::bigint = 900000 - 30000 - 500000 - 10000)::text from (select pg_temp.fondos(10000) as j) x),
  'enough 10000 true', 'una compra chica alcanza: quedan los sueldos de cinco lunes y el pago que viene');
select is((select pg_temp.fondos(350000)->>'spendState'), 'tight', 'una más grande baja de una semana de sueldos');
select is((select j->>'spendState' || ' ' || (j->>'spendLeaves') from (select pg_temp.fondos(370499) as j) x), 'short 0', 'lo que queda va en miles, y si alcanza se decide al peso');
select is((select pg_temp.fondos(400000)->>'spendState'), 'short', 'y otra no alcanza');
select throws_ok($$select public.assistant_available_funds_v1(0)$$, '22023', null, 'ni cero');
select throws_ok($$select public.assistant_available_funds_v1(10.5)$$, '22023', null, 'ni con decimales');
select throws_ok($$select public.assistant_available_funds_v1(100000000)$$, '22023', null, 'ni cien millones');
select throws_ok($$select public.cash_ahead_spend_internal('{}', 1)$$, '42501', null, 'la regla no se llama desde la app');
reset role;

-- La nómina de esta semana ya está guardada.
set local session_replication_role = replica;
insert into public.payroll_vouchers (tenant_id, voucher_number, period_start, period_end, total_amount, status)
select 'a5f00000-0000-4000-8000-000000000001', 'LIQ-AF-HOY', monday, monday + 6, 200000, 'draft'
  from (select date_trunc('week', pg_temp.hoy()::timestamp)::date as monday) esta;
set local session_replication_role = origin;
set local role authenticated;
select is((select jsonb_agg(line order by n) from jsonb_array_elements(pg_temp.fondos()->'coming') with ordinality x(line, n) where line #>> '{}' like '%Sueldos%'),
  (select jsonb_build_array((monday + 7) || '|Sueldos de la semana|200000', (monday + 14) || '|Sueldos, cada lunes|100000|estimado')
     from (select date_trunc('week', pg_temp.hoy()::timestamp)::date as monday) esta),
  'la semana guardada va con su monto, y las que vienen se dicen una vez');
reset role;

select pg_temp.entra('a5f00000-0000-4000-8000-000000000093');
set local role authenticated;
select is((select jsonb_build_object('status', r->'status', 'total', r#>'{items,0,total}', 'budget', r#>'{items,0,weeklyPurchases}', 'coming', r#>'{items,0,coming}', 'unseen', r#>'{items,0,notSeenPaid}')
    from (select public.assistant_available_funds_v1(null) as r) x),
  '{"status": "success", "total": 0, "budget": 0, "coming": [], "unseen": []}'::jsonb, 'un taller vacío no ve nada del vecino');
reset role;

select is((select risk || ' ' || policy_decision || ' ' || max_result_count from assistant_runtime.assistant_tool_receipt_contract_internal_v1('check_available_funds')),
  'read allowed 1', 'con su recibo');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
    from unnest(array['cash_ahead_spend_internal(jsonb, numeric)', 'assistant_available_funds_v1(numeric)']) f
   cross join unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'assistant_available_funds_v1(numeric): authenticated', 'una sola puerta');

select * from finish();
rollback;
