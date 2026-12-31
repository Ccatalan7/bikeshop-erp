-- El aviso del banco anota el pago (20261231390000).
--   * Anota la única venta abierta de quien paga, por su saldo exacto, si el correo es del banco y no nombra otra cuenta.
--   * Firmado por el banco, con la fecha del aviso; se deshace como cualquier pago y no se vuelve a anotar.
--   * En shadow, que es como parte, hace todo y lo deshace: no queda nada en la venta.
--   * Lo que tiene más de una respuesta queda para una persona; lo que todavía puede calzar espera cinco días.
--   * A quien cobra lo que el banco ya anotó se le dice que ya está.
--   * Si la cartola cubre ese día y no trae el abono, el pago sale en «Hoy» para revisarlo.
-- Por el camino de verdad: el correo entra como lo trae `mail-sync` y se decide al terminar la corrida. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ba390000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Taller inventado', 'America/Santiago'), (pg_temp.k(2), 'Otro taller inventado', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'aviso-banco-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[9, 8, 7]) n;
delete from public.user_profiles where user_id in (pg_temp.k(9), pg_temp.k(8), pg_temp.k(7));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.k(9), pg_temp.k(1), 'admin', '{}', true), (pg_temp.k(8), pg_temp.k(2), 'admin', '{}', true), (pg_temp.k(7), pg_temp.k(1), 'mechanic', '{}', true);
select pg_temp.soy(9);
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_service, track_stock, inventory_qty, stock_quantity) values
  (pg_temp.k(20), pg_temp.k(1), 'Cámara inventada', 'AB-CAM', 5000, 1000, 'product', false, true, 0, 0),
  (pg_temp.k(21), pg_temp.k(1), 'Mantención inventada', 'AB-MAN', 10000, 0, 'service', true, false, 0, 0);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 100, stock_quantity = 100 where id = pg_temp.k(20);
select set_config('app.skip_stock_adjustment_trigger', '', true);
insert into public.website_settings (tenant_id, key, value) select pg_temp.k(n), 'payment_transfer_account_number', '00-000-1234' from unnest(array[1, 2]) n
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values (pg_temp.k(30), pg_temp.k(1), 'gmail', 'taller@example.invalid', true);
insert into public.mail_senders (tenant_id, match_type, match_value, party_type, label) values (pg_temp.k(1), 'domain', 'banco.invalid', 'bank', 'Banco inventado');
create function pg_temp.medio(p text) returns uuid language sql stable as $$
  select id from public.payment_methods where tenant_id = pg_temp.k(1) and is_active and code = p order by sort_order limit 1 $$;
create function pg_temp.modo(p text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'bank_notice_payment_mode', p) on conflict (tenant_id, key) do update set value = excluded.value $$;

-- Un trabajo terminado de esa persona, con dos cámaras y una mantención: su venta confirmada, $20.000, hecha hace una hora.
create function pg_temp.trabajo(n integer, p_who text, p_status text default 'confirmed') returns void language plpgsql as $$
begin
  perform pg_temp.soy(9);
  insert into public.customers (id, tenant_id, name) values (pg_temp.k(n + 5), pg_temp.k(1), p_who);
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.k(n + 6), pg_temp.k(1), pg_temp.k(n + 5), 'Marca', 'Modelo');
  insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status) values
    (pg_temp.k(n), pg_temp.k(1), pg_temp.k(n + 5), pg_temp.k(n + 6), 'AB-' || n, 'service', 'service', 'bike', 'PENDIENTE');
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_sku, product_name, quantity, unit_price, item_type, system_key, intervention_type, location_key) values
    (pg_temp.k(n + 1), pg_temp.k(1), pg_temp.k(n), pg_temp.k(20), null, 'AB-CAM', 'Cámara inventada', 2, 5000, 'product', 'wheels', 'replacement', 'front'),
    (pg_temp.k(n + 2), pg_temp.k(1), pg_temp.k(n), null, pg_temp.k(21), 'AB-MAN', 'Mantención inventada', 1, 10000, 'service', null, null, 'none');
  if (select invoice_id from public.mechanic_jobs where id = pg_temp.k(n)) is null then perform public.create_billable_invoice_from_mechanic_job(pg_temp.k(n)); end if;
  if p_status <> 'draft' then update public.sales_invoices set status = p_status where id = (select invoice_id from public.mechanic_jobs where id = pg_temp.k(n)); end if;
  perform pg_temp.hace(n, interval '1 hour');
end $$;
create function pg_temp.venta(n integer) returns uuid language sql stable as $$ select invoice_id from public.mechanic_jobs where id = pg_temp.k(n) $$;
create function pg_temp.hace(n integer, p interval) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  update public.sales_invoices set created_at = clock_timestamp() - p where id = pg_temp.venta(n);
  set local session_replication_role = origin;
end $$;

-- El correo, como lo entrega `mail-sync`. [p_proof] nulo: todavía no se comprueba de quién viene.
create function pg_temp.del_banco() returns jsonb language sql immutable as $$
  select '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "pass", "dmarc_from": "banco.invalid", "dkim": ["banco.invalid"], "spf": "banco.invalid"}'::jsonb $$;
create function pg_temp.aviso(p_ref text, p_payer text, p_amount text default '20.000', p_ago interval default interval '10 minutes', p_proof jsonb default pg_temp.del_banco(),
  p_text text default 'Cuenta destino: 00-000-1234', p_from text default 'avisos@banco.invalid') returns void language sql as $$
  select pg_temp.soy();
  select public.mail_upsert_messages_v1(pg_temp.k(30), jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('provider_message_id', p_ref, 'direction', 'in', 'from_address', p_from,
    'subject', 'Aviso de transferencia de fondos', 'body_text', format(E'Le informamos que nuestro cliente %s ha efectuado una transferencia a su cuenta.\nMonto: $%s\n%s', p_payer, p_amount, p_text),
    'received_at', clock_timestamp() - p_ago, 'sender_proof', p_proof)))) $$;
create function pg_temp.corre() returns void language plpgsql as $$
begin
  perform pg_temp.soy();
  perform set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role service_role;
  perform public.finish_mail_sync_run_v1(gen_random_uuid(), '{}'::jsonb, null);
  reset role;
end $$;
create function pg_temp.quedo(p_ref text) returns text language sql stable as $$
  select concat_ws(' ', notice.state, notice.reason) from public.bank_notice_payments notice join public.mail_messages mail on mail.id = notice.message_id where mail.provider_message_id = p_ref $$;
create function pg_temp.saldo(n integer) returns text language sql stable as $$
  select concat_ws(' ', status, total::integer, paid_amount::integer, balance::integer) from public.sales_invoices where id = pg_temp.venta(n) $$;
create function pg_temp.pagos(n integer) returns text language sql stable as $$
  select concat_ws(' ', count(*), coalesce(sum(amount), 0)::integer) from public.sales_payments where invoice_id = pg_temp.venta(n) and deleted_at is null $$;
create function pg_temp.llega(p_ref text, p_payer text default 'ELENA PRUEBA ROJAS', p_amount text default '20.000', p_proof jsonb default pg_temp.del_banco(), p_text text default 'Cuenta destino: 00-000-1234', p_ago interval default interval '10 minutes', p_from text default 'avisos@banco.invalid')
returns text language plpgsql as $$
begin
  perform pg_temp.aviso(p_ref, p_payer, p_amount, p_ago, p_proof, p_text, p_from);
  perform pg_temp.corre();
  return coalesce(pg_temp.quedo(p_ref), 'nada') || ' · ' || pg_temp.pagos(100);
end $$;
create function pg_temp.dice(p_sql text) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  perform pg_temp.soy(9), set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role authenticated;
  execute p_sql;
  reset role;
  return 'bien';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  reset role;
  return concat_ws(' ', v_code, nullif(v_hint, ''), v_message);
end $$;
create function pg_temp.cobra(n integer, p_key text, p_amount numeric default 20000, p_method text default 'transfer') returns text language sql as $$
  select pg_temp.dice(format('select public.register_sales_payment_with_invoice_tax(%L, %L, %L, %s, %L, null, null, %L)', pg_temp.venta(n), pg_temp.medio(p_method), p_key, p_amount, clock_timestamp(), 'no_tax')) $$;
create function pg_temp.todo() returns text language sql stable as $$
  select concat_ws(' ', (select count(*) from public.sales_payments where tenant_id = pg_temp.k(1)), (select count(*) from public.sales_payment_command_receipts where tenant_id = pg_temp.k(1)),
    (select count(*) from public.journal_entries where tenant_id = pg_temp.k(1)), (select count(*) from public.journal_lines where tenant_id = pg_temp.k(1)),
    (select count(*) from public.erp_notifications where tenant_id = pg_temp.k(1)), (select count(*) from public.inventory_accounting_operations where tenant_id = pg_temp.k(1)),
    (select count(*) from public.stock_movements where tenant_id = pg_temp.k(1)), (select md5(string_agg(sale::text, '|' order by sale.id)) from public.sales_invoices sale where sale.tenant_id = pg_temp.k(1)),
    (select md5(string_agg(job::text, '|' order by job.id)) from public.mechanic_jobs job where job.tenant_id = pg_temp.k(1))) $$;
create function pg_temp.libros() returns text language sql stable as $$
  select case when exists (select 1 from public.journal_lines where tenant_id = pg_temp.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) then 'NO CUADRA' else 'cuadra' end $$;

-- 1. Quién puede qué ---------------------------------------------------------------------------------------------------------------
select is((select string_agg(p.proname || ' ' || who, ', ' order by p.proname, who) from pg_proc p, unnest(array['anon', 'authenticated', 'service_role']) who
  where p.pronamespace = 'public'::regnamespace and p.proname in ('mail_sender_proven_internal', 'mail_notices_without_proof_v1', 'mail_sender_proof_v1', 'bank_notice_mode_internal',
    'bank_notice_account_internal', 'bank_notice_look_internal', 'bank_notice_already_noted_internal', 'bank_notice_note_internal', 'bank_notice_work_internal', 'bank_notice_missing_internal', 'sales_payment_note_internal')
    and has_function_privilege(who, p.oid, 'execute')),
  'mail_notices_without_proof_v1 service_role, mail_sender_proof_v1 service_role', 'desde afuera, sólo lo que usa la sincronización del correo');
select ok(not has_table_privilege('authenticated', 'public.bank_notice_payments', 'select') and not has_table_privilege('service_role', 'public.bank_notice_payments', 'insert')
  and (select relrowsecurity from pg_class where oid = 'public.bank_notice_payments'::regclass), 'nadie lee ni escribe la lista de avisos por su cuenta');
select ok(has_function_privilege('authenticated', 'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)', 'execute')
  and not has_function_privilege('anon', 'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.finish_mail_sync_run_v1(uuid,jsonb,text)', 'execute'), 'la persona sigue cobrando con el mismo comando');
select is_empty('select * from public.workshop_backup_policy_issues_internal()', 'la tabla nueva tiene su decisión en el respaldo');

-- 2. De quién viene el correo ------------------------------------------------------------------------------------------------------
create function pg_temp.viene(p_change jsonb, p_from text default 'avisos@banco.invalid') returns boolean language sql as $$
  select public.mail_sender_proven_internal(jsonb_strip_nulls(pg_temp.del_banco() || p_change), p_from) $$;
select is(public.mail_sender_proven_internal(null, 'avisos@banco.invalid'), null, 'sin leer, no se sabe');
select is(pg_temp.viene('{}'), true, 'comprobado por Gmail, del dominio que se ve');
select is(pg_temp.viene('{"dmarc": "none", "dmarc_from": null}'), true, 'un banco sin política: basta su firma');
select is(pg_temp.viene('{"dkim": null}'), true, 'o su política, sin firma');
select is(pg_temp.viene('{"dkim": null, "dmarc": "fail"}'), false, 'con la política rechazada, no');
select is(pg_temp.viene('{"dkim": ["envios.invalid"], "dmarc": "none"}'), false, 'firmado por otro, no');
select is(pg_temp.viene('{"dkim": null, "dmarc": "none"}'), false, 'autorizar el envío (SPF) no dice quién se ve');
select is(pg_temp.viene('{}', 'avisos@otrobanco.invalid'), false, 'un nombre que termina igual no es el mismo dominio');
select is(pg_temp.viene('{}', 'avisos@avisos.banco.invalid'), true, 'un subdominio, sí');
select is(pg_temp.viene('{"by": null}'), false, 'sin el veredicto de quien lo recibió, no');
select is(pg_temp.viene('{"by": "mx.otro.invalid"}'), false, 'ni con el de un tercero');
select is(pg_temp.viene('{"via": "mail.otro.invalid"}'), false, 'ni si Gmail no lo recibió directo');
select is(pg_temp.viene('{"via": null}'), false, 'o no se sabe quién lo recibió');
select is(pg_temp.viene('{"by": "mx.zohomail.com", "via": null}'), true, 'Zoho lo anota arriba de todo');
select is(pg_temp.viene('{"dkim": ["invalid"], "dmarc": "none"}'), false, 'una terminación sola no es un dominio');

-- 3. A qué cuenta entró ------------------------------------------------------------------------------------------------------------
select is((select string_agg(public.bank_notice_account_internal(pg_temp.k(1), said), ' ' order by n) from unnest(array[
  'Cuenta destino: 00-000-1234', E'Cuenta Vista\n000001234\nComentario', 'cuenta terminada en ****1234', 'Cuenta de destino 00-000-9999', 'Cta 123456789',
  E'a su cuenta.\nMonto: $45.000', 'a su cuenta. Monto transferido 1.245.000', E'a su cuenta.\nFecha: 30-12-2026 Hora: 15:04', 'a tu cuenta del Banco Inventado / Otro Nombre / Tercer Nombre', '']) with ordinality x(said, n)),
  'ours ours ours other other unsaid unsaid unsaid unsaid unsaid', 'la del taller, otra, o no lo dice');
select is(public.bank_notice_account_internal(pg_temp.k(3), 'Cuenta destino: 00-000-1234'), 'unknown', 'sin la cuenta del taller escrita no se compara');

-- 4. Parte en shadow: todo se hace y se deshace --------------------------------------------------------------------------------------
select pg_temp.trabajo(100, 'Elena Prueba');
select is(pg_temp.saldo(100), 'confirmed 20000 0 20000', 'una venta de $20.000 por cobrar');
select is(public.bank_notice_mode_internal(pg_temp.k(1)), 'shadow', 'sin ajuste, en shadow');
savepoint limpio;
create temp table antes as select pg_temp.todo() as todo;
select pg_temp.aviso('a', 'ELENA PRUEBA ROJAS');
select is((select concat_ws(' ', kind, sender_party_type, facts->>'amount', facts->>'payer') from public.mail_messages where provider_message_id = 'a'), 'transfer bank 20000 ELENA PRUEBA ROJAS', 'el correo se lee como siempre');
select is(pg_temp.quedo('a'), null, 'entra a la fila cuando termina la corrida que lo trajo');
select pg_temp.corre();
select is(pg_temp.quedo('a'), 'shadow', 'al terminar la corrida: se habría anotado');
select is((select invoice_id from public.bank_notice_payments), pg_temp.venta(100), 'en esa venta');
select is(pg_temp.todo(), (select todo from antes), 'y no quedó nada: ni pago, ni asiento, ni aviso, ni una letra distinta en la venta o el trabajo');
select is(coalesce(current_setting('vinabike.change_actor', true), ''), '', 'ni su firma en lo que siga');
select pg_temp.modo('on');
select pg_temp.corre();
select is(pg_temp.quedo('a') || ' · ' || pg_temp.pagos(100), 'shadow · 0 0', 'encenderlo no anota lo que quedó en shadow');
rollback to savepoint limpio;

-- 5. Encendido ----------------------------------------------------------------------------------------------------------------------
select pg_temp.modo('on');
savepoint encendido;
select pg_temp.aviso('b', 'ELENA PRUEBA ROJAS');
select pg_temp.corre();
select is(pg_temp.quedo('b') || ' · ' || pg_temp.saldo(100) || ' · ' || pg_temp.pagos(100), 'noted · paid 20000 20000 0 · 1 20000', 'el pago queda anotado y la venta pagada');
select is((select concat_ws(' ', payment.payment_method_id = pg_temp.medio('transfer'), payment.tax_treatment, payment.iva_amount::integer, payment.date = mail.received_at, payment.notes, payment.idempotency_key = 'bank-notice:' || notice.id)
  from public.sales_payments payment, public.mail_messages mail join public.bank_notice_payments notice on notice.message_id = mail.id
 where payment.invoice_id = pg_temp.venta(100) and mail.provider_message_id = 'b'), 't no_tax 0 t Aviso del banco t', 'por transferencia, con el IVA de ese medio, la hora del aviso y el aviso como llave');
select is((select string_agg(concat_ws(' ', line.account_code, (line.debit_amount - line.credit_amount)::integer), ', ' order by line.account_code) from public.journal_entries entry join public.journal_lines line on line.entry_id = entry.id
  where entry.tenant_id = pg_temp.k(1) and entry.source_module = 'sales_payments' and entry.source_reference = (select id::text from public.sales_payments where invoice_id = pg_temp.venta(100))),
  (select account.code || ' 20000, 1130 -20000' from public.payment_methods method join public.accounts account on account.id = method.account_id where method.id = pg_temp.medio('transfer')), 'entra al banco y baja lo que debía');
select is(pg_temp.libros(), 'cuadra', 'los libros cuadran');
select is((select concat_ws(' ', change_actor->>'kind', change_actor->>'source', change_actor->>'ref' = (select id::text from public.bank_notice_payments), actor_id is null)
  from public.inventory_accounting_operations where tenant_id = pg_temp.k(1) and document_type = 'sales_payment' and action = 'insert'), 'system bank t t', 'lo firma el banco, con su aviso, y ninguna persona');
select is((select concat_ws(' ', type, data->>'recorded_by_name') from public.erp_notifications where tenant_id = pg_temp.k(1) and entity_type = 'sales_payment'), 'sales_payment_received Aviso del banco', 'el aviso de pago dice de dónde salió');
select is((select is_paid from public.mechanic_jobs where id = pg_temp.k(100)), true, 'y el trabajo queda pagado');
select is(coalesce(current_setting('vinabike.change_actor', true), ''), '', 'la firma no se le pega a lo que siga');
select pg_temp.corre();
select is(pg_temp.pagos(100), '1 20000', 'otra corrida no lo repite');
savepoint anotado;

-- Quien lo cobra a mano después.
select is(pg_temp.cobra(100, 'mano-1'), '23514 sale_noted_by_bank_notice Ya está anotado: el banco avisó esta transferencia el '
  || (select to_char(received_at at time zone 'America/Santiago', 'DD/MM" a las "HH24:MI') from public.mail_messages where provider_message_id = 'b') || '.', 'se le dice que ya está, y a qué hora avisó');
select is(pg_temp.cobra(100, 'mano-2', 5000), 'P0001 El pago excede el saldo pendiente de la factura de venta.', 'por otro monto, lo de siempre');
select is(pg_temp.pagos(100), '1 20000', 'y nada queda dos veces');
rollback to savepoint anotado;

-- Deshacer.
select is(pg_temp.dice(format('delete from public.sales_payments where invoice_id = %L', pg_temp.venta(100))), 'bien', '«Deshacer pago», como cualquiera');
select is(pg_temp.saldo(100) || ' · ' || pg_temp.libros(), 'confirmed 20000 0 20000 · cuadra', 'la venta vuelve a deber');
select pg_temp.corre();
select is(pg_temp.quedo('b') || ' · ' || pg_temp.pagos(100), 'noted · 0 0', 'y no se vuelve a anotar solo');
update public.bank_notice_payments set state = 'waiting';
select pg_temp.corre();
select is(pg_temp.quedo('b') || ' · ' || pg_temp.pagos(100), 'waiting refused 23514 · 0 0', 'ni aunque el aviso volviera a la fila: ya se usó');
select is(pg_temp.cobra(100, 'mano-3'), 'bien', 'una persona sí lo puede cobrar');
rollback to savepoint encendido;

-- 6. Una persona llegó primero ------------------------------------------------------------------------------------------------------
select is(pg_temp.cobra(100, 'mano-4'), 'bien', 'alguien lo cobra antes de que llegue el aviso');
select pg_temp.aviso('c', 'ELENA PRUEBA ROJAS');
select pg_temp.corre();
select is(pg_temp.quedo('c') || ' · ' || pg_temp.pagos(100), 'left already_noted · 1 20000', 'el aviso lo encuentra anotado');
rollback to savepoint encendido;
select is(pg_temp.cobra(100, 'mano-5', 20000, 'cash'), 'bien', 'lo anotan en efectivo por error');
select pg_temp.aviso('c2', 'ELENA PRUEBA ROJAS');
select pg_temp.corre();
select is(pg_temp.quedo('c2') || ' · ' || pg_temp.pagos(100), 'left already_noted · 1 20000', 'tampoco se suma otro');
rollback to savepoint encendido;

-- 7. Lo que queda para una persona ----------------------------------------------------------------------------------------------------
select is(pg_temp.llega('d1', p_proof => pg_temp.del_banco() || '{"dkim": ["otro.invalid"], "dmarc": "fail"}'), 'left not_proven · 0 0', 'no se comprobó que viniera del banco');
rollback to savepoint encendido;
select is(pg_temp.llega('d2', p_proof => null), 'waiting proof_unread · 0 0', 'todavía no se comprueba: espera');
select results_eq('select provider_message_id from public.mail_notices_without_proof_v1(5) where tenant_id = pg_temp.k(1)', $$values ('d2'::text)$$, 'la sincronización lo encuentra');
select public.mail_sender_proof_v1((select id from public.mail_messages where provider_message_id = 'd2'), pg_temp.del_banco());
select is_empty('select 1 from public.mail_notices_without_proof_v1(5) where tenant_id = pg_temp.k(1)', 'una sola vez');
select pg_temp.corre();
select is(pg_temp.quedo('d2') || ' · ' || pg_temp.pagos(100), 'noted · 1 20000', 'comprobado, se anota');
select public.mail_sender_proof_v1((select id from public.mail_messages where provider_message_id = 'd2'), '{"by": null}');
select is((select sender_proof from public.mail_messages where provider_message_id = 'd2'), pg_temp.del_banco(), 'y lo comprobado no se reescribe');
rollback to savepoint encendido;
select is(pg_temp.llega('d3', p_text => 'Cuenta destino: 00-000-9999'), 'left other_account · 0 0', 'entró a otra cuenta');
rollback to savepoint encendido;
select is(pg_temp.llega('d4', p_text => 'Su banco: Banco Inventado / Otro Nombre'), 'noted · 1 20000', 'el que no dice la cuenta se anota: lo revisa la cartola');
rollback to savepoint encendido;
select is(pg_temp.llega('d5', p_text => 'La transferencia quedó pendiente. Cuenta destino: 00-000-1234'), 'left not_done · 0 0', 'todavía no es una transferencia hecha');
rollback to savepoint encendido;
select is(pg_temp.llega('d6', 'ELENA'), 'left no_payer · 0 0', 'con un solo nombre no se sabe quién es');
rollback to savepoint encendido;
select is(pg_temp.llega('d7', 'ELENA OTRA PERSONA'), 'waiting no_sale · 0 0', 'una sola palabra en común no basta');
rollback to savepoint encendido;
select is(pg_temp.llega('d8', p_amount => '15.000'), 'waiting other_amount · 0 0', 'por menos del saldo puede ser un abono: lo ve una persona');
rollback to savepoint encendido;
select pg_temp.trabajo(200, 'Elena Prueba');
select is(pg_temp.llega('d9'), 'left several_sales · 0 0', 'debe dos ventas');
rollback to savepoint encendido;
select is(pg_temp.llega('d10', 'ELENA PRUEBA'), 'noted · 1 20000', 'el mismo nombre, sin el segundo apellido');
rollback to savepoint encendido;
update public.customers set name = 'Elena Prueba Soto' where id = pg_temp.k(105);
select is(pg_temp.llega('d11'), 'waiting other_name · 0 0', 'dos palabras iguales y un apellido distinto en cada una: puede ser otra persona');
rollback to savepoint encendido;
-- Elena paga lo de Carla, y también debe lo mismo.
select pg_temp.trabajo(200, 'Carla Inventada');
select is(pg_temp.cobra(200, 'mano-6'), 'bien', 'lo de Carla se anota al mostrar la transferencia');
savepoint de_carla;
select is(pg_temp.llega('d12'), 'left noted_to_other · 0 0', 'y el aviso que llega después no paga además lo de Elena');
rollback to savepoint de_carla;
select pg_temp.aviso('d13', 'CARLA INVENTADA', '20.000', interval '20 minutes');
select is(pg_temp.llega('d14'), 'noted · 1 20000', 'si lo de Carla tiene su propio aviso, éste es de Elena');
rollback to savepoint encendido;
select pg_temp.trabajo(200, 'Elena');
select is(pg_temp.llega('d10'), 'left several_sales · 0 0', 'ni si la otra es de alguien que podría ser la misma');
rollback to savepoint encendido;
select pg_temp.aviso('d11', 'ELENA PRUEBA ROJAS', p_ago => interval '2 days');
select is(pg_temp.llega('d12'), 'left twice · 0 0', 'dos avisos iguales: puede ser el mismo');
select is(pg_temp.quedo('d11'), 'left twice', 'ninguno de los dos');
rollback to savepoint encendido;
select pg_temp.aviso('d13', 'ELENA PRUEBA ROJAS');
update public.mail_messages set done_at = clock_timestamp(), done_by = pg_temp.k(9) where provider_message_id = 'd13';
select pg_temp.corre();
select is(pg_temp.quedo('d13') || ' · ' || pg_temp.pagos(100), 'left by_hand · 0 0', 'alguien ya marcó ese correo como hecho');
rollback to savepoint encendido;
select is(pg_temp.llega('d14', p_from => 'avisos@otracosa.invalid'), 'nada · 0 0', 'quien no es un banco del taller no entra a la fila');
rollback to savepoint encendido;
delete from public.website_settings where tenant_id = pg_temp.k(1) and key = 'payment_transfer_account_number';
select is(pg_temp.llega('d15'), 'left account_unknown · 0 0', 'sin la cuenta del taller escrita no se compara');
rollback to savepoint encendido;
select is(pg_temp.llega('d16', p_proof => null), 'waiting proof_unread · 0 0', 'uno que esperaba');
update public.mail_mailboxes set is_active = false where id = pg_temp.k(30);
select is(pg_temp.llega('d18'), 'nada · 0 0', 'el de una casilla apagada no entra');
select is(pg_temp.quedo('d16'), 'left not_a_notice', 'y el que esperaba ya no cuenta');
rollback to savepoint encendido;
set local session_replication_role = replica;
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, status, payment_status, payment_method, total, created_at)
values (pg_temp.k(50), pg_temp.k(1), 'WEB-99-00001', 'elena@example.invalid', 'Elena Prueba', 'confirmed', 'pending', 'transfer', 20000, clock_timestamp() - interval '2 hours');
set local session_replication_role = origin;
select is(pg_temp.llega('d17'), 'left web_order · 0 0', 'un pedido web pendiente por lo mismo tiene su propio camino');
rollback to savepoint encendido;

-- 8. Lo que puede calzar después --------------------------------------------------------------------------------------------------------
select pg_temp.hace(100, interval '1 minute');
select is(pg_temp.llega('e1'), 'waiting just_made · 0 0', 'recién hecha: la está cobrando alguien');
select pg_temp.hace(100, interval '4 minutes');
select pg_temp.corre();
select is(pg_temp.quedo('e1') || ' · ' || pg_temp.pagos(100), 'noted · 1 20000', 'a los tres minutos, si nadie la cobró');
rollback to savepoint encendido;
select pg_temp.aviso('e2', 'NORA PRUEBA DIAZ', p_ago => interval '2 days');
select pg_temp.corre();
select is(pg_temp.quedo('e2'), 'waiting no_sale', 'pagó antes de que existiera su venta');
select pg_temp.trabajo(300, 'Nora Prueba');
update public.bank_notice_payments set look_at = clock_timestamp();
select pg_temp.corre();
select is(pg_temp.quedo('e2') || ' · ' || pg_temp.saldo(300) || ' · ' || pg_temp.pagos(100), 'noted · paid 20000 20000 0 · 0 0', 'al nacer, se anota en la suya');
select is((select look_at > clock_timestamp() + interval '14 minutes' from public.bank_notice_payments), true, 'después de la primera hora se mira cada quince minutos');
rollback to savepoint encendido;
select pg_temp.aviso('e3', 'NORA PRUEBA DIAZ', p_ago => interval '4 days 23 hours');
select pg_temp.corre();
update public.bank_notice_payments set received_at = clock_timestamp() - interval '5 days 1 minute', look_at = clock_timestamp();
select pg_temp.corre();
select is(pg_temp.quedo('e3'), 'left no_sale', 'a los cinco días queda para una persona');
select pg_temp.aviso('e4', 'NORA PRUEBA DIAZ', '30.000', interval '6 days');
select pg_temp.corre();
select is(pg_temp.quedo('e4'), null, 'uno viejo no entra a la fila');
rollback to savepoint encendido;
select pg_temp.trabajo(300, 'Nora Prueba', 'draft');
select pg_temp.aviso('e5', 'NORA PRUEBA DIAZ');
select pg_temp.corre();
select is(pg_temp.quedo('e5') || ' · ' || pg_temp.saldo(300), 'waiting draft · draft 20000 0 20000', 'un borrador no se paga solo: pagarlo lo confirma y mueve stock');
update public.sales_invoices set status = 'confirmed' where id = pg_temp.venta(300);
select pg_temp.corre();
select is(pg_temp.quedo('e5') || ' · ' || pg_temp.saldo(300), 'noted · paid 20000 20000 0', 'terminado el trabajo, sí');
rollback to savepoint encendido;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'job_deposits_mode', 'on') on conflict (tenant_id, key) do update set value = 'on';
select pg_temp.trabajo(300, 'Nora Prueba', 'draft');
savepoint sin_terminar;
select pg_temp.aviso('e6', 'NORA PRUEBA DIAZ');
select pg_temp.corre();
select is(pg_temp.quedo('e6') || ' · ' || (select concat_ws(' ', status, paid_amount::integer, balance::integer) from public.sales_invoices where id = pg_temp.venta(300)), 'noted · draft 20000 0', 'con los abonos encendidos, lo de un trabajo sin terminar entra como abono y sigue en borrador');
select is(pg_temp.libros(), 'cuadra', 'y los libros cuadran');
rollback to savepoint sin_terminar;
set local session_replication_role = replica;
update public.mechanic_job_items set unit_price = 6000 where id = pg_temp.k(301);
set local session_replication_role = origin;
select pg_temp.aviso('e6', 'NORA PRUEBA DIAZ');
select pg_temp.corre();
select is(pg_temp.quedo('e6') || ' · ' || pg_temp.saldo(300), 'waiting refused 40001 · draft 20000 0 20000', 'si el trabajo cambió y su borrador no, el comando lo niega y el aviso espera');
rollback to savepoint encendido;
set local session_replication_role = replica;
update public.mechanic_jobs set discount_amount = 2000 where id = pg_temp.k(100);
update public.sales_invoices set discount_amount = 2000 where id = pg_temp.venta(100);
set local session_replication_role = origin;
select is(pg_temp.llega('e7'), 'waiting totals_differ · 0 0', 'la factura y el trabajo no suman lo mismo: se elige a mano');
rollback to savepoint encendido;

-- 9. De a uno, y sin romper la sincronización ---------------------------------------------------------------------------------------------
select pg_temp.trabajo(300, 'Nora Prueba');
select pg_temp.aviso('f1', 'ELENA PRUEBA ROJAS', p_ago => interval '20 minutes');
select pg_temp.aviso('f2', 'NORA PRUEBA DIAZ');
select pg_temp.corre();
select is(pg_temp.quedo('f1') || ' · ' || pg_temp.quedo('f2'), 'noted · waiting', 'un pago por corrida, el primero que llegó');
select pg_temp.corre();
select is(pg_temp.quedo('f2') || ' · ' || pg_temp.saldo(300), 'noted · paid 20000 20000 0', 'el otro, en la siguiente');
rollback to savepoint encendido;
update public.payment_methods set is_active = false where id = pg_temp.medio('transfer');
select is(pg_temp.llega('f3'), 'waiting refused 23514 · 0 0', 'sin medio de transferencia no se anota nada, y queda dicho');
rollback to savepoint encendido;
insert into public.mail_sync_runs (id, reason, token_hash) values (pg_temp.k(60), 'prueba', repeat('0', 64));
select pg_temp.aviso('f4', 'ELENA PRUEBA ROJAS');
alter table public.bank_notice_payments rename to se_movio;
set local role service_role;
select lives_ok(format('select public.finish_mail_sync_run_v1(%L, %L, null)', pg_temp.k(60), '{"mailboxes": []}'), 'si anotar falla, la traída igual termina');
reset role;
select ok((select finished_at is not null from public.mail_sync_runs where id = pg_temp.k(60)), 'y queda terminada');
rollback to savepoint encendido;
select pg_temp.modo('off');
select is(pg_temp.llega('f5'), 'nada · 0 0', 'apagado, ni entra a la fila');
rollback to savepoint encendido;
select pg_temp.llega('f6', p_proof => null);
select public.mail_sender_proof_v1((select id from public.mail_messages where provider_message_id = 'f6'), pg_temp.del_banco());
select pg_temp.modo('off');
select pg_temp.corre();
select is(pg_temp.quedo('f6') || ' · ' || pg_temp.pagos(100), 'waiting off · 0 0', 'apagarlo detiene lo que estaba en la fila');
select pg_temp.modo('on');
select pg_temp.corre();
select is(pg_temp.quedo('f6') || ' · ' || pg_temp.pagos(100), 'noted · 1 20000', 'y al volver a encenderlo sigue');
rollback to savepoint encendido;
select pg_temp.modo('off');
select pg_temp.llega('f7');
select pg_temp.modo('on');
select pg_temp.corre();
select is(pg_temp.quedo('f7') || ' · ' || pg_temp.pagos(100), 'noted · 1 20000', 'el que llegó con el interruptor apagado también entra');
rollback to savepoint encendido;

-- 10. Otro taller ---------------------------------------------------------------------------------------------------------------------------
select pg_temp.soy(8);
insert into public.customers (id, tenant_id, name) values (pg_temp.k(700), pg_temp.k(2), 'Nora Prueba');
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, date, status, subtotal, total, paid_amount, balance, items, created_at)
values (pg_temp.k(701), pg_temp.k(2), 'AJ-1', pg_temp.k(700), 'Nora Prueba', now(), 'confirmed', 20000, 20000, 0, 20000, '[]', clock_timestamp() - interval '1 hour');
select is(pg_temp.llega('g1', 'NORA PRUEBA DIAZ'), 'waiting no_sale · 0 0', 'la venta de otro taller no se ve');
select is((select balance::integer from public.sales_invoices where id = pg_temp.k(701)), 20000, 'ni se toca');
rollback to savepoint encendido;

-- 11. Un aviso no es la plata -----------------------------------------------------------------------------------------------------------------
create function pg_temp.cartola(p_from date, p_to date, p_n integer) returns void language sql as $$
  insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by, source_metadata)
  select pg_temp.k(800 + p_n), pg_temp.k(1), method.account_id, repeat(p_n::text, 64), pg_temp.k(9), jsonb_build_object('period_from', p_from, 'period_to', p_to) from public.payment_methods method where method.id = pg_temp.medio('transfer') $$;
create function pg_temp.abono(p_n integer, p_day date, p_amount numeric, p_payment uuid default null) returns void language sql as $$
  with f as (
    insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, booking_date, direction, amount, description, normalized_description, source_page, source_line_start, source_line_end, fingerprint)
    values (pg_temp.k(850 + p_n), pg_temp.k(1), pg_temp.k(801), 'r' || p_n, p_n, p_day, 'credit', p_amount, 'Traspaso De: Elena Prueba', 'traspaso de elena prueba', 1, p_n, p_n, encode(extensions.digest('ab' || p_n, 'sha256'), 'hex')) returning id)
  insert into public.bank_reconciliation_allocations (id, tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount, match_kind, confidence, created_by)
  select gen_random_uuid(), pg_temp.k(1), pg_temp.k(801), f.id, 'sales_payment', p_payment, p_amount, p_amount, 'direct', 'high', pg_temp.k(9) from f where p_payment is not null $$;
create function pg_temp.falta() returns text language sql stable as $$ select coalesce(string_agg(concat_ws(' ', amount::integer, customer, through - noticed_on), ', '), 'nada') from public.bank_notice_missing_internal(pg_temp.k(1)) $$;
select pg_temp.aviso('h1', 'ELENA PRUEBA ROJAS');
select pg_temp.corre();
-- El aviso llegó un miércoles a las 11:00: el banco lo muestra ese mismo día.
set local session_replication_role = replica;
update public.bank_notice_payments set received_at = '2026-11-18 14:00Z';
set local session_replication_role = origin;
create temp table pago as select id from public.sales_payments where invoice_id = pg_temp.venta(100);
savepoint avisado;
select is(pg_temp.falta(), 'nada', 'sin cartola no se sabe');
select pg_temp.cartola('2026-11-01', '2026-11-18', 1);
select is(pg_temp.falta(), 'nada', 'la que termina ese día todavía puede no traerlo');
rollback to savepoint avisado;
select pg_temp.cartola('2026-11-19', '2026-11-30', 1);
select is(pg_temp.falta(), 'nada', 'ni la que parte al día siguiente');
rollback to savepoint avisado;
select pg_temp.cartola('2026-11-01', '2026-11-30', 1);
select is(pg_temp.falta(), '20000 Elena Prueba 12', 'cubre ese día y no lo trae');
savepoint cubierta;
insert into public.bank_autopilot_runtime (endpoint, enabled) values (null, true) on conflict (singleton) do update set endpoint = null, enabled = true;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'bank_autopilot_mode', 'on') on conflict (tenant_id, key) do update set value = 'on';
select pg_temp.soy(9);
select results_eq($$select kind, grp, audience, data->>'title', data->>'detail', data->>'invoice_id' from public.agent_today_bank_internal(pg_temp.k(1), pg_temp.k(9), now()) where kind = 'bank_missing'$$,
  $$select 'bank_missing'::text, 'calm'::text, 'owner'::text, 'Pago sin abono en la cartola'::text, (select invoice_number from public.sales_invoices where id = pg_temp.venta(100)) || ' · Elena Prueba · $20.000 · aviso del 18/11', pg_temp.venta(100)::text$$, 'sale en «Hoy», con su venta');
select pg_temp.soy(7);
select is_empty($$select 1 from public.agent_today_bank_internal(pg_temp.k(1), pg_temp.k(7), now())$$, 'sólo para quien lleva la contabilidad');
rollback to savepoint cubierta;
select pg_temp.abono(1, '2026-11-18', 20000);
select is(pg_temp.falta(), 'nada', 'está en la cartola y sin explicar: la pregunta es ésa');
rollback to savepoint cubierta;
select pg_temp.abono(1, '2026-11-18', 20000, (select id from pago));
select is(pg_temp.falta(), 'nada', 'ya calzado');
rollback to savepoint cubierta;
select pg_temp.abono(1, '2026-11-25', 20000);
select is(pg_temp.falta(), '20000 Elena Prueba 12', 'otro igual una semana después no es éste');
rollback to savepoint cubierta;
select is(pg_temp.dice(format('delete from public.sales_payments where id = %L', (select id from pago))), 'bien', 'si no llegó, se deshace');
select is(pg_temp.falta(), 'nada', 'y sale de la lista');
rollback to savepoint avisado;
-- Un viernes a las 16:00: el banco lo muestra el lunes. El fin de semana no está en ninguna cartola.
update public.bank_notice_payments set received_at = '2026-11-20 19:00Z';
select pg_temp.cartola('2026-11-01', '2026-11-20', 1);
select is(pg_temp.falta(), 'nada', 'la que llega hasta el viernes no alcanza');
select pg_temp.cartola('2026-11-23', '2026-11-30', 2);
select is(pg_temp.falta(), '20000 Elena Prueba 10', 'la siguiente parte el lunes y no lo trae: el fin de semana sin cartola no lo esconde');

select * from finish();
rollback;
