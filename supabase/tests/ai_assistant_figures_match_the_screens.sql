begin;
select no_plan();

-- 20261215080000: cinco cifras del asistente contra lo que muestra el ERP; y la
-- forma de las ventas de 20261216220000.
-- Todo sintético.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('a1980000-0000-4000-8000-000000000001', 'Cifras A', 'cifras-a@example.invalid', 'America/Santiago', true),
  ('a1980000-0000-4000-8000-000000000002', 'Cifras B', 'cifras-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('a1980000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'cifras-a@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'a1980000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('a1980000-0000-4000-8000-000000000011', 'a1980000-0000-4000-8000-000000000001', 'admin', '{}', true);

-- Los disparadores escriben stock y libro; aquí sólo importa lo que se lee.
set local session_replication_role = replica;

insert into public.products (id, tenant_id, name, sku, category, inventory_qty, stock_quantity,
  min_stock_level, track_stock, is_service, purchase_treatment, is_active, is_set) values
  ('a1980000-0000-4000-8000-000000000101', 'a1980000-0000-4000-8000-000000000001',
   'Cadena de prueba', 'CIF-CADENA', 'parts', 0, 0, 1, true, false, 'inventory', true, false);

insert into public.customers (id, tenant_id, name) values
  ('a1980000-0000-4000-8000-000000000151', 'a1980000-0000-4000-8000-000000000001', 'Persona Cifras');

-- Tres unidades en la factura del trabajo, dos en una anulada y una en otro taller.
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, date, status,
  subtotal, total, balance, items) values
  ('a1980000-0000-4000-8000-000000000201', 'a1980000-0000-4000-8000-000000000001', 'CIF-1', 'Persona Cifras',
   now(), 'paid', 30000, 30000, 0,
   '[{"product_id":"a1980000-0000-4000-8000-000000000101","quantity":3}]'),
  ('a1980000-0000-4000-8000-000000000202', 'a1980000-0000-4000-8000-000000000001', 'CIF-2', 'Persona Cifras',
   now(), 'cancelled', 20000, 20000, 20000,
   '[{"product_id":"a1980000-0000-4000-8000-000000000101","quantity":2}]'),
  ('a1980000-0000-4000-8000-000000000203', 'a1980000-0000-4000-8000-000000000002', 'CIF-3', 'Ajena',
   now(), 'paid', 10000, 10000, 0,
   '[{"product_id":"a1980000-0000-4000-8000-000000000101","quantity":1}]');
-- Ventas de antes, para la forma del período y su comparación (20261216220000).
insert into public.sales_invoices (tenant_id, invoice_number, customer_name, date, status, subtotal, total, balance, items)
select 'a1980000-0000-4000-8000-000000000001', 'CIF-V' || v.days, 'Persona Cifras',
       (public.tenant_business_date('a1980000-0000-4000-8000-000000000001') - v.days + time '12:00') at time zone 'America/Santiago',
       'paid', v.amount, v.amount, 0, '[]'::jsonb
  from (values (1, 5000), (2, 7000), (8, 11000), (9, 13000), (200, 1000)) v(days, amount);
-- La línea del trabajo facturado y un presupuesto que nadie aprobó.
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, status, invoice_id) values
  ('a1980000-0000-4000-8000-000000000301', 'a1980000-0000-4000-8000-000000000001',
   'a1980000-0000-4000-8000-000000000151', 'CIF-PG-1', 'ENTREGADO', 'a1980000-0000-4000-8000-000000000201'),
  ('a1980000-0000-4000-8000-000000000302', 'a1980000-0000-4000-8000-000000000001',
   'a1980000-0000-4000-8000-000000000151', 'CIF-PG-2', 'CANCELADO', null);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, quantity) values
  ('a1980000-0000-4000-8000-000000000001', 'a1980000-0000-4000-8000-000000000301', 'a1980000-0000-4000-8000-000000000101', 'Cadena de prueba', 3),
  ('a1980000-0000-4000-8000-000000000001', 'a1980000-0000-4000-8000-000000000302', 'a1980000-0000-4000-8000-000000000101', 'Cadena de prueba', 7);

insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, date, status,
  subtotal, total, balance) values
  ('a1980000-0000-4000-8000-000000000401', 'a1980000-0000-4000-8000-000000000001', 'CIF-C1', 'Proveedor Cifras', now(), 'paid', 1000, 1000, 0),
  ('a1980000-0000-4000-8000-000000000402', 'a1980000-0000-4000-8000-000000000001', 'CIF-C2', 'Proveedor Cifras', now(), 'draft', 2000, 2000, 2000),
  ('a1980000-0000-4000-8000-000000000403', 'a1980000-0000-4000-8000-000000000001', 'CIF-C3', 'Proveedor Cifras', now(), 'cancelled', 4000, 4000, 4000);

-- Mediodía de Chile de hoy y de ayer: ninguna hora de la corrida los corre de día.
insert into public.smart_tasks (tenant_id, title, status, priority, visibility, created_by, due_date) values
  ('a1980000-0000-4000-8000-000000000001', 'Cifras vence hoy', 'pending', 'normal', 'team',
   'a1980000-0000-4000-8000-000000000011',
   (public.tenant_business_date('a1980000-0000-4000-8000-000000000001') + time '12:00') at time zone 'America/Santiago'),
  ('a1980000-0000-4000-8000-000000000001', 'Cifras venció ayer', 'pending', 'normal', 'team',
   'a1980000-0000-4000-8000-000000000011',
   (public.tenant_business_date('a1980000-0000-4000-8000-000000000001') - 1 + time '12:00') at time zone 'America/Santiago');

-- Caja con 500 y la cuenta puente de la máquina con 900 sin depositar.
insert into public.accounts (id, tenant_id, code, name, type, is_active) values
  ('a1980000-0000-4000-8000-000000000501', 'a1980000-0000-4000-8000-000000000001', 'CIF-1101', 'Caja cifras', 'asset', true),
  ('a1980000-0000-4000-8000-000000000502', 'a1980000-0000-4000-8000-000000000001', 'CIF-1140', 'Por recibir cifras', 'asset', true),
  ('a1980000-0000-4000-8000-000000000503', 'a1980000-0000-4000-8000-000000000001', 'CIF-5', 'Comisión cifras', 'expense', true);
delete from public.payment_methods where tenant_id = 'a1980000-0000-4000-8000-000000000001';
insert into public.payment_methods (tenant_id, code, name, account_id, is_active) values
  ('a1980000-0000-4000-8000-000000000001', 'cif-cash', 'Efectivo', 'a1980000-0000-4000-8000-000000000501', true),
  ('a1980000-0000-4000-8000-000000000001', 'cif-card', 'Tarjeta', 'a1980000-0000-4000-8000-000000000502', true);
delete from public.payment_terminal_profiles where tenant_id = 'a1980000-0000-4000-8000-000000000001';
insert into public.payment_terminal_profiles (tenant_id, provider_code, provider_name, terminal_name,
  clearing_account_id, commission_expense_account_id, settlement_account_id,
  descriptor_patterns) values
  ('a1980000-0000-4000-8000-000000000001', 'cifras', 'Cifras', 'Máquina cifras',
   'a1980000-0000-4000-8000-000000000502', 'a1980000-0000-4000-8000-000000000503',
   'a1980000-0000-4000-8000-000000000501', array['cifras']);
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit) values
  ('a1980000-0000-4000-8000-000000000601', 'a1980000-0000-4000-8000-000000000001', 'CIF-AS-1', current_date - 1, 'cifras', 'general', 'posted', 1400, 1400);
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, debit_amount, credit_amount) values
  ('a1980000-0000-4000-8000-000000000001', 'a1980000-0000-4000-8000-000000000601', 'a1980000-0000-4000-8000-000000000501', 'CIF-1101', 'Caja', 500, 0),
  ('a1980000-0000-4000-8000-000000000001', 'a1980000-0000-4000-8000-000000000601', 'a1980000-0000-4000-8000-000000000502', 'CIF-1140', 'Por recibir', 900, 0);

set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1980000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1980000-0000-4000-8000-000000000011', true);
set local role authenticated;

select is(public.assistant_find_inventory_risks_v1('CIF CADENA', 'any', 5)#>>'{items,0,soldRecently}', '3',
  'la reposición cuenta cada pieza una vez: la factura vigente del taller');
select is(public.assistant_search_inventory_v7('CIF CADENA', null, 'any', '[]', '[]', 'sold_recently', 'desc', 5, 'top_n')
    #>>'{items,0,soldRecently}', '3',
  'el buscador de inventario usa la misma demanda');

select is(public.assistant_analyze_sales_period_v2('issued', 'relative', 'today', null, null, 'any')
    #>>'{items,0,totalAmount}', '30000.00', 'lo emitido sin estado no suma la anulada');
select is(public.assistant_analyze_sales_period_v2('collected', 'relative', 'today', null, null, 'any')
    #>>'{items,0,otherBasisInvoiceCount}', '1', 'la otra base del período tampoco la cuenta');
select is(public.assistant_analyze_sales_period_v2('issued', 'relative', 'today', null, null, 'cancelled')
    #>>'{items,0,totalAmount}', '20000.00', 'la anulada sigue saliendo cuando se pide');

create function pg_temp.ventas(p_days integer, p_status text default 'any') returns jsonb language sql as $$
  select public.assistant_analyze_sales_period_v3('issued', 'absolute', null,
    (public.tenant_business_date('a1980000-0000-4000-8000-000000000001') - p_days)::text,
    public.tenant_business_date('a1980000-0000-4000-8000-000000000001')::text, p_status)#>'{items,0}' $$;
select is((select string_agg(split_part(p, '|', 2), ' ') from jsonb_array_elements_text(pg_temp.ventas(2)->'chartPoints') p), '7000 5000 30000',
  'la forma del período: cada día con lo suyo, sin la anulada');
select is((select sum(split_part(p, '|', 2)::numeric) from jsonb_array_elements_text(pg_temp.ventas(2)->'chartPoints') p),
  (pg_temp.ventas(2)->>'totalAmount')::numeric, 'y suma lo mismo que el total');
select is((pg_temp.ventas(2)->>'previousTotalAmount')::numeric, 24000::numeric, 'contra los mismos días de la semana anterior');
select is(pg_temp.ventas(2, 'cancelled')->>'previousTotalAmount', '0', 'con el mismo filtro');
select is(public.assistant_analyze_sales_period_v3('issued', 'relative', 'today', null, null, 'any')#>>'{items,0,totalAmount}',
  public.assistant_analyze_sales_period_v2('issued', 'relative', 'today', null, null, 'any')#>>'{items,0,totalAmount}', 'las cifras de siempre no cambian');
select is(pg_temp.ventas(200)->>'previousTotalAmount', null, 'antes de la primera venta anotada no hay con qué comparar');

select is((public.assistant_search_purchase_invoices_v1('', 5, 'today')#>>'{items,0,matchedTotal}')::numeric, 1000::numeric,
  'el total de compras no suma el borrador ni la anulada');
select is((public.assistant_search_purchase_invoices_v1('', 5, 'today')#>>'{items,0,matchedBalance}')::numeric, 0::numeric,
  'ni cuentan como saldo por pagar');
select is((public.assistant_search_purchase_invoices_v1('', 5, 'today')->>'resultCount')::int, 3,
  'las filas siguen saliendo las tres, con su estado');
select is((public.assistant_search_purchase_invoices_v1('draft', 5, 'today')#>>'{items,0,matchedTotal}')::numeric, 2000::numeric,
  'buscar los borradores sí los totaliza');

select is((select string_agg((item->>'title') || '=' || (item->>'reason'), ', ' order by item->>'title')
    from jsonb_array_elements(public.assistant_list_attention_items_v1('tomorrow')->'items') item),
  'Cifras vence hoy=due, Cifras venció ayer=overdue',
  'mirando hasta mañana, lo que vence hoy no está vencido');

select is((public.assistant_analyze_cash_and_receivables_v3('today', 1)#>>'{items,0,bookLiquidFundsBalance}')::numeric, 500::numeric,
  'la caja no incluye lo que la máquina no ha depositado');
select is((public.assistant_analyze_cash_and_receivables_v3('today', 1)#>>'{items,0,fundsToReceiveBalance}')::numeric, 900::numeric,
  'que se dice aparte');
-- De lo vencido, primero la más grande (20261217081000). Confirmadas: una
-- «enviada» no es deuda desde 20261218040000.
reset role;
set local session_replication_role = replica;
insert into public.sales_invoices (tenant_id, invoice_number, customer_name, date, due_date, status, subtotal, total, paid_amount, balance, items)
select 'a1980000-0000-4000-8000-000000000001', 'DEUDA-' || v.n, 'X', now() - interval '60 days', now() + v.vence, 'confirmed', v.monto, v.monto, 0, v.monto, '[]'
  from (values (1, interval '-40 days', 1000), (2, interval '-10 days', 9000), (3, interval '5 days', 700), (4, interval '3 days', 600)) v(n, vence, monto);
set local session_replication_role = origin;
set local role authenticated;
select is((select string_agg(i->>'invoiceNumber', ' ' order by n) from jsonb_array_elements(
    public.assistant_analyze_cash_and_receivables_v3('next_7_days', 8)->'items') with ordinality x(i, n) where i->>'invoiceNumber' like 'DEUDA-%'),
  'DEUDA-2 DEUDA-1 DEUDA-4 DEUDA-3', 'de lo vencido, primero la deuda más grande; lo que viene, por fecha');

select throws_ok(
  $$select * from public.product_units_sold_internal_v1('a1980000-0000-4000-8000-000000000002', 90)$$,
  '42501', null, 'la demanda interna no se llama desde la app');
reset role;
select * from finish();
rollback;
