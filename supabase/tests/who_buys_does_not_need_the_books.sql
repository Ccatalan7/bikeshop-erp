begin;
select no_plan();

-- «Compras y gastos» (20261230110000): quien lleva el mesón compra, ingresa lo que llega y anota un gasto sin
-- alcanzar los sueldos, el banco ni el resultado. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('c0a10000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Mesón', 'duenio-meson@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-meson@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-meson@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 15) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 15) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'cashier', '{"access_pos": true, "access_purchases": true}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{"access_pos": true}', true),
  (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{"access_purchases": true}', true),
  (pg_temp.id(15), pg_temp.id(2), 'cashier', '{"access_pos": true, "access_purchases": true}', true);

create function pg_temp.as_user(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{}' else json_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.id(p_n)::text, ''), true);
$$;

-- Corre una sentencia como esa persona y dice qué pasó: cuántas filas tocó, o el error.
create function pg_temp.attempt(p_who integer, p_sql text) returns text language plpgsql as $$
declare v_rows bigint; v_state text; v_message text;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  begin
    execute p_sql;
    get diagnostics v_rows = row_count;
    reset role;
    perform pg_temp.as_user(null);
    return v_rows::text;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate, v_message = message_text;
    reset role;
    perform pg_temp.as_user(null);
    return v_state || case when v_message ~ '^[a-z_]+$' then ' ' || v_message else '' end;
  end;
end $$;
-- Lo que esa persona lee, como texto.
create function pg_temp.reads(p_who integer, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  execute p_sql into v;
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;

insert into public.suppliers (id, tenant_id, name) values (pg_temp.id(21), pg_temp.id(1), 'Proveedor Prueba');
insert into public.products (id, tenant_id, name, sku, price, cost, stock_quantity) values (pg_temp.id(22), pg_temp.id(1), 'Cámara de prueba', 'MESON-22', 5000, 2000, 0);

-- 1. Un gasto chico, igual que lo guarda la app: la fila, su línea y su asiento -------------------------------

create temp table medio as
select category.id as category_id, method.id as method_id, method.account_id as cash_id, line.id as line_account_id, line.code, line.name
  from public.expense_categories category
  join public.payment_methods method on method.tenant_id = category.tenant_id and method.code = 'cash'
  cross join lateral (select account.id, account.code, account.name from public.accounts account
                       where account.tenant_id = category.tenant_id and account.type = 'expense' and account.is_active
                       order by account.code limit 1) line
 where category.tenant_id = pg_temp.id(1)
 order by category.name limit 1;
grant select on medio to authenticated;

create function pg_temp.expense(p_who integer, p_id integer, p_number text, p_total integer) returns text language sql as $$
  select pg_temp.attempt(p_who, format($q$
    insert into public.expenses (id, tenant_id, expense_number, category_id, supplier_name, document_type, issue_date, posting_status, payment_status,
      payment_method_id, payment_account_id, subtotal, tax_amount, total_amount, amount_paid, balance, notes)
    select pg_temp.id(%1$s), pg_temp.id(1), %2$L, category_id, 'Local del frente', 'receipt', now(), 'posted', 'paid', method_id, cash_id, %3$s, 0, %3$s, %3$s, 0, 'Repuesto' from medio$q$,
    p_id, p_number, p_total))
  || ' ' || pg_temp.attempt(p_who, format($q$
    insert into public.expense_lines (id, tenant_id, expense_id, line_index, account_id, account_code, account_name, description, quantity, unit_price, subtotal, tax_rate, tax_amount, total)
    select pg_temp.id(%1$s + 500), pg_temp.id(1), pg_temp.id(%1$s), 0, line_account_id, code, name, 'Repuesto', 1, %2$s, %2$s, 0, 0, %2$s from medio$q$, p_id, p_total))
  || ' ' || pg_temp.attempt(p_who, format('select public.rebuild_expense_journal_entry(pg_temp.id(%s))', p_id));
$$;

select is(pg_temp.expense(12, 101, 'MESON-101', 3500), '1 1 1', 'el mesón anota un gasto, su línea y su asiento');
select is((select created_by from public.expenses where id = pg_temp.id(101)), pg_temp.id(12), 'queda a su nombre');
select is((select sum(line.debit_amount)::bigint || ' = ' || sum(line.credit_amount)::bigint
             from public.journal_entries entry join public.journal_lines line on line.entry_id = entry.id
            where entry.tenant_id = pg_temp.id(1) and entry.status = 'posted' and entry.source_reference = 'MESON-101'),
  '3500 = 3500', 'con el asiento cuadrado');
select is(pg_temp.expense(13, 102, 'MESON-102', 900), '42501 23503 42501 purchases_access_required', 'el mecánico sin el permiso no anota');
select is(pg_temp.expense(11, 103, 'MESON-103', 187000), '1 1 1', 'el administrador anota otro');
select is(pg_temp.attempt(12, $$insert into public.expenses (tenant_id, expense_number, created_by) values (pg_temp.id(1), 'MESON-X', pg_temp.id(11))$$), '42501',
  'nadie anota un gasto a nombre de otra persona');

-- Ve y corrige el suyo; del otro no sabe nada.
select is(pg_temp.reads(12, 'select string_agg(expense_number, '','') from public.expenses'), 'MESON-101', 've sólo el que anotó');
select is(pg_temp.reads(12, 'select count(*)::text from public.expense_lines'), '1', 'y sólo su línea');
select is(pg_temp.attempt(12, $$update public.expenses set notes = 'otra cosa' where id = pg_temp.id(103)$$), '0', 'el de otra persona no lo cambia');
select is(pg_temp.attempt(12, $$select public.rebuild_expense_journal_entry(pg_temp.id(103))$$), '42501 expense_of_another_person', 'ni rehace su asiento');
select is(pg_temp.attempt(12, format($$insert into public.expense_lines (tenant_id, expense_id, line_index, description, quantity, unit_price) values (pg_temp.id(1), pg_temp.id(103), 9, 'x', 1, 1)$$)),
  '42501', 'ni le agrega una línea');
select is(pg_temp.attempt(12, $$select public.save_expense_aggregate('k-meson-ajeno', pg_temp.id(103), now(), '{}')$$), '42501 expense_of_another_person', 'ni lo guarda por la función');
create function pg_temp.edit(p_who integer, p_id integer, p_total integer) returns text language plpgsql as $$
declare v_at timestamptz := (select updated_at from public.expenses where id = pg_temp.id(p_id));
begin
  return pg_temp.attempt(p_who, format($q$select public.save_expense_aggregate('meson-%s-%s', pg_temp.id(%s), %L, jsonb_build_object(
    'category_id', (select category_id from medio), 'supplier_name', 'Local del frente', 'document_type', 'receipt', 'issue_date', now(),
    'payment_method_id', (select method_id from medio), 'payment_account_id', (select cash_id from medio),
    'account_id', (select line_account_id from medio), 'description', 'Repuesto', 'total_amount', %s))$q$, p_who, p_id, p_id, v_at, p_total));
end $$;
select is(pg_temp.edit(12, 101, 4500), '1', 'el suyo lo corrige');
select is((select total_amount::bigint from public.expenses where id = pg_temp.id(101)), 4500::bigint, 'y queda corregido');
select is(pg_temp.edit(11, 101, 4600), '1', 'quien lleva la contabilidad corrige cualquiera');
select is(pg_temp.attempt(12, 'delete from public.expenses where id = pg_temp.id(103)'), '0', 'no borra el de otra persona');
select is(pg_temp.attempt(14, $$select public.expense_entry_check_v1('camara 29', null, 'Local del frente', 4600, current_date, null, null)$$), '1', 'el aviso de «Ya está anotado» le responde');
select is(pg_temp.attempt(13, $$select public.expense_entry_check_v1('camara 29', null, 'Local del frente', 4600, current_date, null, null)$$), '42501 expense_entry_forbidden', 'y a quien no compra, no');

create function pg_temp.noted(p_who integer, p_total integer) returns text language sql as $$
  select pg_temp.reads(p_who, format($q$select concat_ws(' ', n->>'number', n->>'opens') from (select public.expense_entry_check_v1('Repuesto', null, 'Local del frente', %s, current_date, null, null)->'noted' as n) x$q$, p_total)) $$;
select is(pg_temp.noted(12, 4600), 'MESON-101 true', 'el que anotó él, para abrirlo');
select is(pg_temp.noted(12, 187000), 'MESON-103 false', 'el de otra persona se avisa igual, sin ofrecer abrirlo');
select is(pg_temp.noted(11, 187000), 'MESON-103 true', 'quien lleva la contabilidad lo abre');
set local session_replication_role = replica;
insert into public.payroll_voucher_lines (tenant_id, voucher_id, employee_id, employee_name, expense_id) values (pg_temp.id(1), pg_temp.id(301), pg_temp.id(302), 'Local del frente', pg_temp.id(103));
set local session_replication_role = origin;
select is(pg_temp.noted(12, 187000), '', 'si es un sueldo, no se dice');
select is(pg_temp.noted(11, 187000), 'MESON-103 true', 'y a quien los lleva, sí');

-- Lo que necesita el formulario se lee y no se cambia.
select ok(pg_temp.reads(12, 'select count(*)::text from public.accounts')::integer > 0, 'lee las cuentas de gasto');
select ok(pg_temp.reads(12, 'select count(*)::text from public.expense_categories')::integer > 0, 'y las categorías');
select is(pg_temp.attempt(12, 'update public.accounts set name = name where id = (select line_account_id from medio)'), '42501', 'no cambia una cuenta');
select is(pg_temp.attempt(12, 'delete from public.expense_categories where id = (select category_id from medio)'), '0', 'ni borra una categoría');

-- 2. Una compra entera ------------------------------------------------------------------------------------

select is(pg_temp.attempt(12, $$insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, items, subtotal, tax, total, balance)
  values (pg_temp.id(201), pg_temp.id(1), 'MESON-FC-1', pg_temp.id(21), 'Proveedor Prueba', now(), 'draft',
          jsonb_build_array(jsonb_build_object('id', 'linea-1', 'product_id', pg_temp.id(22), 'product_name', 'Cámara de prueba', 'quantity', 4, 'unit_price', 2000, 'cost', 2000, 'subtotal', 8000, 'total', 8000)),
          8000, 1520, 9520, 9520)$$), '1', 'el mesón anota una compra');
select is(pg_temp.attempt(12, $$update public.purchase_invoices set status = 'sent' where id = pg_temp.id(201)$$), '1', 'la manda');
select is(pg_temp.attempt(12, $$update public.purchase_invoices set status = 'confirmed' where id = pg_temp.id(201)$$), '1', 'la confirma');
select is(pg_temp.attempt(12, $$update public.purchase_invoices set status = 'received' where id = pg_temp.id(201)$$), '1', 'y la recibe');
select is((select stock_quantity::integer from public.products where id = pg_temp.id(22)), 4, 'el stock sube');
select is(pg_temp.attempt(12, $$insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date) select pg_temp.id(1), pg_temp.id(201), method_id, 9520, now() from medio$$),
  '1', 'anota su pago');
select is((select status || ' ' || balance::bigint from public.purchase_invoices where id = pg_temp.id(201)), 'received 0', 'y no debe nada');
select is(
  (select sum(line.debit_amount)::bigint - sum(line.credit_amount)::bigint from public.journal_lines line join public.journal_entries entry on entry.id = line.entry_id
    where line.tenant_id = pg_temp.id(1) and entry.status = 'posted'), 0::bigint, 'los libros siguen cuadrados');

-- La lista le dice lo mismo que al administrador, con el flete que anotó otra persona.
select is(pg_temp.expense(11, 104, 'MESON-104', 6000), '1 1 1', 'el administrador anota el flete');
insert into public.expense_links (tenant_id, expense_id, purchase_invoice_id, link_kind) values (pg_temp.id(1), pg_temp.id(104), pg_temp.id(201), 'freight');
create function pg_temp.purchase_list(p_who integer) returns text language sql as $$
  select pg_temp.reads(p_who, 'select string_agg(concat_ws('' '', invoice_number, status, total::bigint, balance::bigint, transport_carriers::text), '','') from public.purchase_invoice_list_read_model_v2') $$;
select is(pg_temp.purchase_list(12), 'MESON-FC-1 received 9520 0 {"Local del frente"}', 'la compra, su saldo y quién la trajo');
select is(pg_temp.purchase_list(12), pg_temp.purchase_list(11), 'igual que al administrador');
select is(pg_temp.purchase_list(13), null, 'al mecánico, ninguna');
select is(pg_temp.reads(12, 'select string_agg(expense_number, '','' order by expense_number) from public.expenses'), 'MESON-101,MESON-104', 'el flete de una compra se ve aunque lo anotó otra persona');
select is(pg_temp.attempt(12, $$update public.expenses set notes = 'x' where id = pg_temp.id(104)$$), '42501', 'y no se cambia');
select is(pg_temp.attempt(12, 'delete from public.expense_lines where expense_id = pg_temp.id(104)'), '0', 'ni se le borra una línea');
select is(pg_temp.attempt(12, 'delete from public.expense_links where expense_id = pg_temp.id(104)'), '0', 'ni se desata');
select is(pg_temp.reads(15, 'select count(*)::text from public.purchase_invoices'), '0', 'el vecino con el mismo permiso no ve nada de esto');
select is(pg_temp.reads(15, 'select count(*)::text from public.expenses'), '0', 'ni los gastos');

-- 3. Lo que sigue cerrado ---------------------------------------------------------------------------------

select is(pg_temp.reads(12, format('select concat_ws('' '', (select count(*) from public.journal_entries), (select count(*) from public.journal_lines), (select count(*) from public.cash_counts),
  (select count(*) from public.f29_declarations), (select count(*) from public.bank_statement_rows), (select count(*) from public.payroll_vouchers), (select count(*) from public.payroll_voucher_lines),
  (select count(*) from public.employee_advances), (select count(*) from public.mail_messages))')), '0 0 0 0 0 0 0 0 0',
  'ni asientos, ni caja histórica, ni impuestos, ni banco, ni sueldos, ni correo');
create temp table closed (routine text primary key, call text not null);
insert into closed values
  ('cash_ahead_v1', 'select public.cash_ahead_v1()'),
  ('month_review_v1', 'select public.month_review_v1(null)'),
  ('day_close_v1', 'select public.day_close_v1(null)'),
  ('confirm_online_order_payment', $$select public.confirm_online_order_payment(gen_random_uuid(), 'x', now())$$),
  ('create_purchase_credit_note', $$select public.create_purchase_credit_note(pg_temp.id(201), '[]', now(), 'x', 'x', null, 'k')$$),
  ('resolve_purchase_receipt_with_credit_note', $$select public.resolve_purchase_receipt_with_credit_note(pg_temp.id(201), '[]', now(), 'x', 'x', null, 'k')$$),
  ('resolve_purchase_receipt_with_documented_loss', $$select public.resolve_purchase_receipt_with_documented_loss(pg_temp.id(201), '[]', now(), 'x', 'k')$$),
  ('create_purchase_supplier_refund', $$select public.create_purchase_supplier_refund(gen_random_uuid(), now(), gen_random_uuid(), 1, 'x', 'x', 'k')$$),
  ('void_purchase_credit_note', $$select public.void_purchase_credit_note(gen_random_uuid(), 'x', 'k')$$),
  ('void_purchase_supplier_refund', $$select public.void_purchase_supplier_refund(gen_random_uuid(), 'x', 'k')$$);
select is((select string_agg(routine, ', ' order by routine) from closed where pg_temp.attempt(12, call) not like '42501 %'), null, 'estas funciones le siguen pidiendo contabilidad');
select is((select string_agg(routine, ', ' order by routine) from closed where pg_temp.attempt(11, call) like '42501 %'), null, 'y al administrador no');
select isnt(pg_temp.attempt(12, $$select public.void_purchase_goods_receipt(gen_random_uuid(), 'x', 'k')$$), '42501 purchases_access_required', 'corregir lo que recibió, sí puede');
select is(pg_temp.attempt(13, $$select public.void_purchase_goods_receipt(gen_random_uuid(), 'x', 'k')$$), '42501 purchases_access_required', 'el mecánico, no');

-- 4. Cuánto queda para comprar: la cifra, sin de dónde sale ---------------------------------------------------

select is(pg_temp.reads(12, 'select string_agg(key, '','' order by key) from jsonb_object_keys(public.purchase_budget_v1()) key'), 'budget,only_budget,today,weeks', 'al mesón, sólo cuánto y hasta cuándo');
select is(pg_temp.reads(12, 'select jsonb_array_length(public.purchase_budget_v1()->''weeks'')::text'), '1', 'de esta semana');
select ok(pg_temp.reads(12, 'select ((b#>>''{weeks,0,balance}'')::bigint <= 3 * (b->>''budget'')::bigint)::text from public.purchase_budget_v1() b')::boolean, 'y un pedido no pasa de tres semanas');
select ok(pg_temp.reads(11, 'select (public.purchase_budget_v1() ?& array[''funds'', ''bills'', ''cushion''])::text')::boolean, 'quien lleva la contabilidad recibe la cuenta entera');
select is(pg_temp.attempt(13, 'select public.purchase_budget_v1()'), '42501 purchase_budget_forbidden', 'el mecánico, nada');

-- 5. «Hoy», los avisos, el buscador y Claude ----------------------------------------------------------------

create function pg_temp.kind_reaches(p_who integer, p_kind text) returns boolean language plpgsql as $$
declare v boolean;
begin
  perform pg_temp.as_user(p_who);
  v := public.agent_today_kind_reaches_me_internal(pg_temp.id(1), p_kind);
  perform pg_temp.as_user(null);
  return v;
end $$;
select is((select array_agg(pg_temp.kind_reaches(n, 'stock_buy') order by n) from generate_series(11, 14) n), array[true, true, false, true], '«Pedir a …» le llega a quien compra');
select is((select array_agg(pg_temp.kind_reaches(n, 'web_transfer') order by n) from generate_series(11, 14) n), array[true, false, false, false], 'confirmar una transferencia, a contabilidad');

insert into public.erp_notifications (tenant_id, type, title, route) values
  (pg_temp.id(1), 'stock_order_ready', 'Pedido', '/purchases/cart/x'), (pg_temp.id(1), 'expense_recorded', 'Gasto', '/accounting/expenses/x'),
  (pg_temp.id(1), 'web_order', 'Web', '/website/orders?order=x'), (pg_temp.id(1), 'supplier_box', 'Caja', '/purchases/box/x');
select is(pg_temp.reads(12, 'select string_agg(title, '','' order by title) from public.erp_notifications where type in (''stock_order_ready'', ''expense_recorded'', ''web_order'', ''supplier_box'')'),
  'Caja,Pedido,Web', 'los avisos de compras y los pedidos de la web');
select is(pg_temp.reads(13, 'select string_agg(title, '','' order by title) from public.erp_notifications where type in (''stock_order_ready'', ''expense_recorded'', ''web_order'', ''supplier_box'')'),
  'Caja,Web', 'al mecánico, el de la web y la caja que llega');

create function pg_temp.finds(p_who integer) returns text language sql as $$
  select pg_temp.reads(p_who, $q$select public.global_search_v1(pg_temp.id(1), 'MESON-FC-1', 5, null)#>>'{kinds,purchase,total}'$q$) $$;
select is(pg_temp.finds(12), '1', 'el buscador le encuentra la compra');
select is(pg_temp.finds(13), null, 'al mecánico, no');

select is(public.assistant_capabilities_internal_v2('cashier', 'cashier', '{"access_pos": true, "access_purchases": true}'),
  '["ai.read.operational", "ai.read.sales", "ai.read.purchases", "ai.write.workshop"]'::jsonb, 'Claude le lee compras y le ayuda en el taller, sin contabilidad');
select is(public.assistant_capabilities_internal_v2('mechanic', 'mechanic', '{"access_pos": true}'), '["ai.read.operational", "ai.write.workshop"]'::jsonb, 'al mecánico, lo de siempre');

select ok((select bool_and(not has_function_privilege(role_name, routine, 'execute'))
             from unnest(array['anon', 'authenticated', 'service_role']) role_name,
                  unnest(array['public.require_purchases_internal()', 'public.require_expense_internal(uuid)']) routine), 'las piezas internas no se llaman desde afuera');

select * from finish();
rollback;
