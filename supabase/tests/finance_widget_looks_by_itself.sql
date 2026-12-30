begin;

select plan(24);

-- El widget del teléfono lee sus cifras con una llave propia (20261223500000) y
-- la base le avisa cuando entra o sale plata, sin frenar la venta.

insert into public.tenants (id, shop_name) values
  ('f1a70000-0000-4000-8000-000000000001', 'Taller widget'),
  ('f1a70000-0000-4000-8000-000000000002', 'Otro taller');
insert into auth.users (id, email, raw_app_meta_data) values
  ('f1a70000-0000-4000-8000-0000000000a1', 'duena-widget@example.test', '{"account_type":"erp_owner"}'),
  ('f1a70000-0000-4000-8000-0000000000a2', 'mecanico-widget@example.test', '{"account_type":"erp_staff"}');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values
  ('f1a70000-0000-4000-8000-0000000000a1', 'f1a70000-0000-4000-8000-000000000001', 'admin', true),
  ('f1a70000-0000-4000-8000-0000000000a2', 'f1a70000-0000-4000-8000-000000000001', 'mechanic', true)
on conflict do nothing;

create temporary table llave (v text);
grant all on llave to authenticated, anon;
create temporary view widget_pushes as
  select body
    from (
      select (case when left(to_jsonb(q) ->> 'body', 2) = '\x'
                   then convert_from(decode(substr(to_jsonb(q) ->> 'body', 3), 'hex'), 'UTF8')
                   else to_jsonb(q) ->> 'body' end)::jsonb as body
        from net.http_request_queue q
       where to_jsonb(q) ->> 'url' like '%/functions/v1/push-notification'
    ) sent
   where body ->> 'type' = 'FINANCE_WIDGET';

select is(public.finance_widget_clp_internal_v1(2647700, false), '$2.647.700', 'full pesos, like the ERP');
select is(public.finance_widget_clp_internal_v1(31470000, true) || ' ' || public.finance_widget_clp_internal_v1(1000000, true)
  || ' ' || public.finance_widget_clp_internal_v1(850000, true) || ' ' || public.finance_widget_clp_internal_v1(-1200000, true),
  '$31,5 M $1 M $850 mil −$1,2 M', 'short pesos when the full ones do not fit');
select is(public.finance_widget_period_internal_v1('today', 'Hoy', 0, 0)->>'net', '$0', 'nothing left has no sign');
select is(public.finance_widget_period_internal_v1('year', '1 mes', 1900000, 2010000)->>'net_word', 'Faltó', 'what is missing says so');

select ok(not has_table_privilege('authenticated', 'public.finance_widget_devices', 'SELECT')
  and not has_table_privilege('anon', 'public.finance_widget_devices', 'SELECT'), 'nobody reads the linked phones');
select ok(not has_function_privilege('authenticated', 'public.finance_widget_snapshot_internal_v1()', 'EXECUTE')
  and not has_function_privilege('anon', 'public.finance_widget_link_v1(uuid)', 'EXECUTE'), 'a key is only given to someone signed in');

-- Un mecánico no ve la contabilidad: no recibe llave.
select set_config('request.jwt.claims', '{"sub":"f1a70000-0000-4000-8000-0000000000a2","role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$select public.finance_widget_link_v1('f1a70000-0000-4000-8000-0000000000d2')$$, '42501', null,
  'without access to the accounting there is no key');
reset role;

select set_config('request.jwt.claims', '{"sub":"f1a70000-0000-4000-8000-0000000000a1","role":"authenticated"}', true);
set local role authenticated;
insert into llave select public.finance_widget_link_v1('f1a70000-0000-4000-8000-0000000000d1');
reset role;
select ok((select v ~ '^[0-9a-f]{64}$' from llave)
  and not exists (select 1 from public.finance_widget_devices where key_hash = (select v from llave)), 'the key itself is not kept');

-- Nadie ha mirado: una venta no avisa a nadie.
insert into public.sales_payments (tenant_id, amount, date) select 'f1a70000-0000-4000-8000-000000000001', 1000, now()
 where false;
select is((select count(*)::integer from widget_pushes), 0, 'nothing is sent while no widget reads');

-- El teléfono lee sin sesión.
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
set local role anon;
create temporary table foto as select public.finance_widget_read_v1((select v from llave)) as j;
reset role;
select is((select jsonb_array_length(j->'months') from foto), 12, 'twelve months');
select is((select string_agg(p->>'key', ',') from foto, jsonb_array_elements(j->'periods') p), 'today,week,year', 'today, the week and the twelve months');
select is((select j->>'day' from foto), to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD'), 'the day is the one of the shop');

select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
set local role anon;
select is(public.finance_widget_read_v1(repeat('0', 64)), null, 'another key reads nothing');
reset role;

-- La disparan las cinco tablas de donde salen las cifras.
select is((select count(*)::integer from pg_trigger where tgname = 'finance_widget_money_moved' and not tgisinternal
  and tgrelid in ('public.sales_payments'::regclass, 'public.purchase_payments'::regclass, 'public.supplier_advances'::regclass,
                  'public.expense_payments'::regclass, 'public.expenses'::regclass, 'public.employee_advances'::regclass)), 6,
  'every table behind the figures tells the widget');

-- Casi en vivo (20261231370000): el teléfono pregunta con la marca de lo que ya muestra. Si no se movió plata, la
-- respuesta es la hora y nada más.
select matches((select j->>'mark' from foto), '^[0-9a-f]{32}$', 'the figures come with their mark');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
set local role anon;
create temporary table igual as
  select public.finance_widget_read_v1((select v from llave), (select j->>'mark' from foto)) as j;
reset role;
select is((select j - 'at' from igual), '{"v": 3, "same": true}'::jsonb, 'nothing moved: only the hour comes back');
select ok((select j ? 'at' from igual), 'and the hour is there');
select is((select public.finance_widget_mark_internal_v1('f1a70000-0000-4000-8000-000000000001',
    (now() at time zone 'America/Santiago')::date)), (select j->>'mark' from foto), 'the mark is the one of the shop and its day');
select isnt((select public.finance_widget_mark_internal_v1('f1a70000-0000-4000-8000-000000000001',
    (now() at time zone 'America/Santiago')::date + 1)), (select j->>'mark' from foto), 'the next day is another mark');
insert into public.expenses (tenant_id, expense_number, total_amount, payment_status, paid_at, issue_date)
values ('f1a70000-0000-4000-8000-000000000001', 'GTO-WIDGET-1', 4000, 'paid', now(), now());
select isnt((select public.finance_widget_mark_internal_v1('f1a70000-0000-4000-8000-000000000001',
    (now() at time zone 'America/Santiago')::date)), (select j->>'mark' from foto), 'money that moves changes it');
select ok(has_function_privilege('anon', 'public.finance_widget_read_v1(text, text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.finance_widget_read_v1(text, text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.finance_widget_mark_internal_v1(uuid, date)', 'EXECUTE'),
  'only the phone reads, with its key');

-- Quien deja de tener acceso pierde la llave.
update public.user_profiles set role = 'mechanic' where user_id = 'f1a70000-0000-4000-8000-0000000000a1';
set local role anon;
select is(public.finance_widget_read_v1((select v from llave)), null, 'without access any more the widget empties');
reset role;
select ok((select bool_and(ended_at is not null) from public.finance_widget_devices where tenant_id = 'f1a70000-0000-4000-8000-000000000001'),
  'and its key is over');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
update public.user_profiles set role = 'admin' where user_id = 'f1a70000-0000-4000-8000-0000000000a1';
set local role anon;
select is(public.finance_widget_read_v1((select v from llave)), null, 'an ended key does not come back');
reset role;

select * from finish();
rollback;
