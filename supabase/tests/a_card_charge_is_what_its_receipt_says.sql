-- Un cargo con su recibo en el correo se anota solo y como lo que es (20270101210000).
begin;
set local timezone = 'UTC';
select set_config('request.jwt.claims', '{}', true);
select no_plan();

create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('ccc27010-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.recibo(p_usd text, p_dias text) returns text language sql immutable as $$
  select 'Hola:' || E'\n\n' || 'Resumen de la transacciónImporte facturado$' || p_usd || 'Intervalo de fechas' || p_dias
         || 'Subtotal$1,00VAT Amount: $0,19 (Tasa: 19%)Motivo de facturaciónTodos los gastos desde última nota de pago pendiente.'
$$;
create function pg_temp.dia(n integer) returns date language sql stable as $$
  select public.tenant_business_date(pg_temp.k(1), now()) - n
$$;

-- Lo que dice el recibo ---------------------------------------------------------------------------------------
select is(public.mail_service_charge_internal(pg_temp.recibo('11,25', '30 nov. 2026, 12:00 a. m. - 31 dic. 2026, 11:59 p. m.'), 'noreply@business.whatsapp.com'),
  '{"service":"WhatsApp","usd":11.25,"from":"2026-11-30","to":"2026-12-31"}'::jsonb, 'lee los dólares y los días');
select is(public.mail_service_charge_internal(pg_temp.recibo('1.234,56', '1 sept. 2026, 12:00' || chr(8239) || 'a.' || chr(160) || 'm. - 30 sept. 2026, 11:59 p. m.'), 'noreply@business.whatsapp.com')->>'usd',
  '1234.56', 'un monto de miles, con los espacios raros que trae el correo');
select is(public.service_charge_words_internal('{"service":"WhatsApp","usd":5.8,"from":"2026-11-05","to":"2026-11-28"}'),
  'WhatsApp del 5 nov al 28 nov 2026 · US$5,80', 'las palabras del gasto');
select is(public.mail_service_charge_internal(pg_temp.recibo('11,25', '30 nov. 2026, 12:00 a. m. - 31 dic. 2026, 11:59 p. m.'), 'noreply@business.whatsapp.com.example'),
  null, 'otro dominio no dice nada');
select is(public.mail_service_charge_internal(pg_temp.recibo('11,25', '31 feb. 2026, 12:00 a. m. - 31 dic. 2026, 11:59 p. m.'), 'noreply@business.whatsapp.com'),
  null, 'un día que no existe no bota el correo');
select is(public.mail_extract_facts_internal('Tu recibo de WhatsApp', pg_temp.recibo('2,00', '1 oct. 2026, 12:00 a. m. - 31 oct. 2026, 11:59 p. m.'), 'noreply@business.whatsapp.com')->'charge'->>'from',
  '2026-10-01', 'queda en los datos del correo');

-- El taller ---------------------------------------------------------------------------------------------------
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Prueba de recibos', 'America/Santiago'), (pg_temp.k(101), 'Otro taller', 'America/Santiago');
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  (pg_temp.k(10), pg_temp.k(1), '1110', 'Banco', 'asset', 'currentAsset', true),
  (pg_temp.k(11), pg_temp.k(1), '2105', 'Gastos por pagar', 'liability', 'currentLiability', true),
  (pg_temp.k(12), pg_temp.k(1), '6207', 'Servicios Digitales', 'expense', 'operatingExpense', true),
  (pg_temp.k(110), pg_temp.k(101), '1110', 'Banco', 'asset', 'currentAsset', true);
insert into public.expense_categories (id, tenant_id, name, default_account_id) values (pg_temp.k(15), pg_temp.k(1), 'Servicios Digitales', pg_temp.k(12));
insert into public.payment_methods (id, tenant_id, code, name, account_id, is_active, usage_scope, default_tax_treatment) values
  (pg_temp.k(21), pg_temp.k(1), 'transfer', 'Transferencia', pg_temp.k(10), true, 'both', 'no_tax'),
  (pg_temp.k(22), pg_temp.k(1), 'card', 'Tarjeta', pg_temp.k(10), true, 'outbound', 'no_tax');
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values (pg_temp.k(65), pg_temp.k(1), 'gmail', 'finanzas@example.invalid', true);
-- 70 firmado · 71 sin firma · 72 y 73 con dos cargos posibles · 74 ya anotado a mano
insert into public.mail_messages (id, tenant_id, mailbox_id, provider_message_id, direction, from_address, received_at, kind, sender_party_type, sender_proof, facts)
select pg_temp.k(n), pg_temp.k(1), pg_temp.k(65), 'recibo-' || n, 'in', 'noreply@business.whatsapp.com', (pg_temp.dia(d) + time '12:00') at time zone 'America/Santiago',
       'service_invoice', 'platform',
       case when n <> 71 then '{"by":"mx.google.com","via":"mx.google.com","dkim":["business.whatsapp.com"],"dmarc":"pass","dmarc_from":"business.whatsapp.com"}'::jsonb end,
       jsonb_build_object('charge', jsonb_build_object('service', 'WhatsApp', 'usd', usd, 'from', '2026-11-30', 'to', '2026-12-31'))
  from (values (70, 30, 11.25), (71, 60, 5.00), (72, 80, 3.00), (74, 100, 4.00)) r(n, d, usd);
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, source_metadata, status, automatic) values
  (pg_temp.k(30), pg_temp.k(1), pg_temp.k(10), repeat('7', 64), '{}', 'review', true), (pg_temp.k(130), pg_temp.k(101), pg_temp.k(110), repeat('8', 64), '{}', 'review', true);
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, booking_date, direction, amount, description, normalized_description,
  source_page, source_line_start, source_line_end, fingerprint)
select pg_temp.k(n), pg_temp.k(1), pg_temp.k(30), 'fila-' || n, n, pg_temp.dia(d), 'debit', amount, 'PAGO:FACEBK *AB12CD' || n, 'facebk', 1, n, n, md5(n::text) || md5('fila' || n)
  from (values (41, 27, 11835), (42, 60, 5250), (43, 79, 3150), (44, 78, 3160), (45, 100, 4200)) f(n, d, amount);
set local session_replication_role = origin;
select lives_ok($$select (public.post_paid_expense_internal((select m from public.payment_methods m where m.id = pg_temp.k(22)), null, (select a from public.accounts a where a.id = pg_temp.k(12)),
  pg_temp.k(15), null, 'Meta', null, 'other', null, null, (pg_temp.dia(100) + time '12:00') at time zone 'America/Santiago', 4200, 0, 'Anotado a mano')).id$$, 'alguien anotó uno antes');

-- Anotar ------------------------------------------------------------------------------------------------------
select is(public.bank_note_service_charges_internal(pg_temp.k(101), pg_temp.k(110)), 0, 'otro taller no ve estos recibos');
select is(public.bank_note_service_charges_internal(pg_temp.k(1), pg_temp.k(10)), 1, 'anota sólo el que tiene una pareja y viene firmado');
select results_eq($$select e.total_amount::int, e.notes, e.supplier_name, e.posting_status::text, e.payment_status::text, c.name, l.account_code, (e.issue_date at time zone 'America/Santiago')::date, e.payment_method_id
    from public.expenses e join public.expense_categories c on c.id = e.category_id join public.expense_lines l on l.expense_id = e.id
    join public.mail_message_links x on x.record_id = e.id and x.record_type = 'expense' where x.message_id = pg_temp.k(70)$$,
  $$values (11835, 'WhatsApp del 30 nov al 31 dic 2026 · US$11,25', 'Meta', 'posted', 'paid', 'Servicios Digitales', '6207', pg_temp.dia(27), pg_temp.k(22))$$,
  'con el monto y el día del banco, en su cuenta y diciendo qué días paga');
select is((select sum(l.debit_amount - l.credit_amount)::int from public.journal_lines l join public.journal_entries j on j.id = l.entry_id and j.status = 'posted' where l.account_id = pg_temp.k(10)),
  -16035, 'sale del banco una vez cada uno');
select is(public.bank_note_service_charges_internal(pg_temp.k(1), pg_temp.k(10)), 0, 'mirar otra vez no lo repite');
select is((select count(*)::int from public.mail_message_links where message_id in (pg_temp.k(71), pg_temp.k(72), pg_temp.k(74))), 0, 'sin firma, con dos cargos posibles o ya anotado: nada');
select is((select count(*)::int from public.expenses where tenant_id = pg_temp.k(1)), 2, 'ningún gasto de más');

-- Un dólar que no calza con el último ya anotado no es ese cobro.
update public.mail_messages set facts = jsonb_set(facts, '{charge,usd}', '2.00') where id = pg_temp.k(72);
select is(public.bank_note_service_charges_internal(pg_temp.k(1), pg_temp.k(10)), 0, 'un dólar a 1.580 no calza con el último, de 1.052');

select isnt(position('bank_note_service_charges_internal' in pg_get_functiondef('public.bank_prepare_internal(public.bank_autopilot_jobs)'::regprocedure)), 0, 'va al preparar cada mirada del banco');
select ok(not has_function_privilege('authenticated', 'public.service_charge_note_internal(uuid,uuid,numeric,date)', 'execute')
  and not has_function_privilege('authenticated', 'public.bank_note_service_charges_internal(uuid,uuid)', 'execute'), 'nadie las llama desde afuera');
select * from finish();
rollback;
