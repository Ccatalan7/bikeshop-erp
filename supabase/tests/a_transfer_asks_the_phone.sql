-- Una transferencia le pregunta al teléfono (20261231420000).
--   * Un aviso por transferencia, al dueño y a quien cobra y está en turno; lo ya anotado no suena.
--   * «Confirmar» sólo con una venta que calza; lo demás, «Revisar». Si la venta aparece después, el mismo aviso cambia.
--   * El botón trae una clave de una persona, atada a la venta que vio. Anota como ella; el segundo se entera de que ya está.
--   * La página lee lo de ahora y contesta: esta, otra venta, o no es de una venta.
--   * El correo y la notificación del banco del taller son un solo aviso; lo que es de una persona no le llega a otra.
-- Por el camino de verdad: el correo entra como lo trae `mail-sync` y el teléfono llama como `anon`. Inventado, con rollback.
-- Las ayudas son volátiles: una estable no ve lo que la misma línea acaba de escribir.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ba420000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Taller inventado', 'America/Santiago'), (pg_temp.k(2), 'Otro taller inventado', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'pregunta-' || n || '@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now() from generate_series(3, 9) n;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.k(16), pg_temp.k(1), 'Caja', 'Inventada'), (pg_temp.k(15), pg_temp.k(1), 'Otra', 'Caja'), (pg_temp.k(14), pg_temp.k(1), 'Mecánico', 'Inventado'), (pg_temp.k(19), pg_temp.k(1), 'Dueño', 'Inventado');
delete from public.user_profiles where user_id in (select pg_temp.k(n) from generate_series(3, 9) n);
-- 9, el dueño; 6, cobra y está en turno; 5, cobra y no está; 4, en turno y no cobra; 8, de otro taller; 7, cobra por permiso y no tiene ficha.
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.k(9), pg_temp.k(1), 'admin', '{}', true, pg_temp.k(19)), (pg_temp.k(8), pg_temp.k(2), 'admin', '{}', true, null), (pg_temp.k(6), pg_temp.k(1), 'cashier', '{}', true, pg_temp.k(16)),
  (pg_temp.k(5), pg_temp.k(1), 'cashier', '{}', true, pg_temp.k(15)), (pg_temp.k(4), pg_temp.k(1), 'mechanic', '{}', true, pg_temp.k(14)), (pg_temp.k(7), pg_temp.k(1), 'mechanic', '{"access_pos": true}', true, null);
insert into public.attendances (tenant_id, employee_id, check_in, check_out) select pg_temp.k(1), pg_temp.k(n), clock_timestamp() - interval '2 hours', null from unnest(array[16, 14]) n;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'agent_today_owner', pg_temp.k(9)::text), (pg_temp.k(1), 'bank_notice_payment_mode', 'ask')
on conflict (tenant_id, key) do update set value = excluded.value;
-- El envío: en la base desechable `vault` es una tabla y nada sale por la red.
do $$ begin
  if to_regprocedure('vault.create_secret(text, text, text, uuid)') is not null then
    if not exists (select 1 from vault.decrypted_secrets where name = 'push_notification_webhook_secret') then perform vault.create_secret('de-prueba', 'push_notification_webhook_secret'); end if;
  else
    insert into vault.decrypted_secrets (name, decrypted_secret) values ('push_notification_webhook_secret', 'de-prueba');
  end if;
end $$;
delete from public.message_transcript_runtime;
insert into public.message_transcript_runtime (singleton, enabled, endpoint) values (true, false, 'https://taller.example.invalid/functions/v1/message-transcribe');
delete from net.http_request_queue;

select pg_temp.soy(9);
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_service, track_stock, inventory_qty, stock_quantity) values
  (pg_temp.k(20), pg_temp.k(1), 'Cámara inventada', 'PT-CAM', 5000, 1000, 'product', false, true, 0, 0),
  (pg_temp.k(21), pg_temp.k(1), 'Mantención inventada', 'PT-MAN', 10000, 0, 'service', true, false, 0, 0);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 100, stock_quantity = 100 where id = pg_temp.k(20);
select set_config('app.skip_stock_adjustment_trigger', '', true);
insert into public.website_settings (tenant_id, key, value) select pg_temp.k(n), 'payment_transfer_account_number', '00-000-1234' from unnest(array[1, 2]) n
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.mail_mailboxes (id, tenant_id, provider, address, is_active) values (pg_temp.k(30), pg_temp.k(1), 'gmail', 'taller@example.invalid', true);
insert into public.mail_senders (tenant_id, match_type, match_value, party_type, label) values (pg_temp.k(1), 'domain', 'banco.invalid', 'bank', 'Banco inventado');
create function pg_temp.modo(p text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'bank_notice_payment_mode', p) on conflict (tenant_id, key) do update set value = excluded.value $$;
create function pg_temp.medio(p text) returns uuid language sql stable as $$
  select id from public.payment_methods where tenant_id = pg_temp.k(1) and is_active and code = p order by sort_order limit 1 $$;

-- Un trabajo de esa persona, con dos cámaras y una mantención: $20.000, hecho hace una hora.
create function pg_temp.trabajo(n integer, p_who text, p_status text default 'confirmed') returns void language plpgsql as $$
begin
  perform pg_temp.soy(9);
  insert into public.customers (id, tenant_id, name) values (pg_temp.k(n + 5), pg_temp.k(1), p_who);
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.k(n + 6), pg_temp.k(1), pg_temp.k(n + 5), 'Marca', 'Modelo');
  insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status) values
    (pg_temp.k(n), pg_temp.k(1), pg_temp.k(n + 5), pg_temp.k(n + 6), 'PT-' || n, 'service', 'service', 'bike', 'PENDIENTE');
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_sku, product_name, quantity, unit_price, item_type, system_key, intervention_type, location_key) values
    (pg_temp.k(n + 1), pg_temp.k(1), pg_temp.k(n), pg_temp.k(20), null, 'PT-CAM', 'Cámara inventada', 2, 5000, 'product', 'wheels', 'replacement', 'front'),
    (pg_temp.k(n + 2), pg_temp.k(1), pg_temp.k(n), null, pg_temp.k(21), 'PT-MAN', 'Mantención inventada', 1, 10000, 'service', null, null, 'none');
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
create function pg_temp.saldo(n integer) returns text language sql as $$
  select concat_ws(' ', status, total::integer, paid_amount::integer, balance::integer) from public.sales_invoices where id = pg_temp.venta(n) $$;
create function pg_temp.pagos(n integer) returns text language sql as $$
  select concat_ws(' ', count(*), coalesce(sum(amount), 0)::integer) from public.sales_payments where invoice_id = pg_temp.venta(n) and deleted_at is null $$;
create function pg_temp.libros() returns text language sql as $$
  select case when exists (select 1 from public.journal_lines where tenant_id = pg_temp.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) then 'NO CUADRA' else 'cuadra' end $$;

-- El correo y la corrida, como los hace `mail-sync`.
create function pg_temp.del_banco() returns jsonb language sql immutable as $$
  select '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "pass", "dmarc_from": "banco.invalid"}'::jsonb $$;
create function pg_temp.corre() returns void language plpgsql as $$
begin
  perform pg_temp.soy();
  perform set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  update public.bank_notice_payments set look_at = clock_timestamp() where tenant_id = pg_temp.k(1);
  set local role service_role;
  perform public.finish_mail_sync_run_v1(gen_random_uuid(), '{}'::jsonb, null);
  reset role;
end $$;
create function pg_temp.fila(p_ref text) returns public.bank_notice_payments language sql as $$
  select notice from public.bank_notice_payments notice left join public.mail_messages mail on mail.id = notice.message_id
   where mail.provider_message_id = p_ref or notice.phone_ref = pg_temp.k(9) || ':' || p_ref $$;
-- Llega el correo y corre la sincronización. Contesta cómo quedó la fila y qué muestra.
create function pg_temp.quedo(p_ref text) returns text language sql as $$
  select concat_ws(' ', (f).state, (f).reason, '·', coalesce((f).told->>'show', 'nada'), case when (f).told ? 'private' then 'privado' end) from (select pg_temp.fila(p_ref) as f) x where (f).id is not null $$;
create function pg_temp.llega(p_ref text, p_payer text default 'ELENA PRUEBA ROJAS', p_amount text default '20.000', p_ago interval default interval '10 minutes', p_proof jsonb default pg_temp.del_banco(), p_text text default 'Cuenta destino: 00-000-1234')
returns text language plpgsql as $$
begin
  perform pg_temp.soy();
  perform public.mail_upsert_messages_v1(pg_temp.k(30), jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('provider_message_id', p_ref, 'direction', 'in', 'from_address', 'avisos@banco.invalid',
    'subject', 'Aviso de transferencia de fondos', 'body_text', format(E'Le informamos que nuestro cliente %s ha efectuado una transferencia a su cuenta.\nMonto: $%s\n%s', p_payer, p_amount, p_text),
    'received_at', clock_timestamp() - p_ago, 'sender_proof', p_proof))));
  perform pg_temp.corre();
  return coalesce(pg_temp.quedo(p_ref), 'no entró');
end $$;
-- Lo que pide la base, y lo que leería la función que manda el aviso.
create function pg_temp.pedidos() returns integer language sql as $$
  select count(*)::integer from net.http_request_queue where url = 'https://taller.example.invalid/functions/v1/push-notification' and body->>'type' = 'BANK_TRANSFER' $$;
create function pg_temp.push(p_ref text) returns jsonb language plpgsql as $$
declare v jsonb; v_id uuid := (pg_temp.fila(p_ref)).id;
begin
  perform pg_temp.soy();
  set local role service_role;
  v := public.bank_notice_push_v1(v_id);
  reset role;
  return v;
end $$;
create function pg_temp.dice(p_ref text) returns text language sql as $$
  select concat_ws(' | ', v->>'show', v->>'words', case when (v->>'sound')::boolean then 'suena' end, 'a ' || jsonb_array_length(v->'people')) from (select pg_temp.push(p_ref) as v) x $$;
-- Lo que hace `push-notification` antes de mandar, y el botón en el teléfono, sin sesión.
create function pg_temp.clave(p_ref text, n integer, p_key text) returns boolean language plpgsql as $$
declare v boolean; v_id uuid := (pg_temp.fila(p_ref)).id;
begin
  perform pg_temp.soy();
  set local role service_role;
  v := public.bank_notice_key_v1(v_id, pg_temp.k(n), encode(sha256(convert_to(rpad(p_key, 64, '0'), 'UTF8')), 'hex'));
  reset role;
  return v;
end $$;
create function pg_temp.aprieta(p_ref text, p_key text) returns text language plpgsql as $$
declare v jsonb; v_id uuid := (pg_temp.fila(p_ref)).id;
begin
  perform set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('request.jwt.claim.sub', '', true), set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role anon;
  v := public.bank_notice_confirm_v1(v_id, rpad(p_key, 64, '0'));
  reset role;
  return concat_ws(' | ', v->>'state', v->>'words');
end $$;
create function pg_temp.lee(p_ref text, n integer) returns jsonb language plpgsql as $$
declare v jsonb; v_id uuid := (pg_temp.fila(p_ref)).id;
begin
  perform pg_temp.soy(n);
  set local role authenticated;
  v := public.bank_notice_read_v1(v_id);
  reset role;
  return v;
exception when others then
  reset role;
  return jsonb_build_object('error', sqlstate);
end $$;
create function pg_temp.contesta(p_ref text, n integer, p_answer text, p_sale uuid default null) returns text language plpgsql as $$
declare v jsonb; v_id uuid := (pg_temp.fila(p_ref)).id;
begin
  perform pg_temp.soy(n), set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role authenticated;
  v := public.bank_notice_answer_v1(v_id, p_answer, p_sale);
  reset role;
  return concat_ws(' | ', v->>'state', v->>'words');
exception when others then
  reset role;
  return sqlstate;
end $$;
create function pg_temp.cobra(n integer, p_key text, p_by integer default 6, p_amount numeric default 20000) returns void language plpgsql as $$
begin
  perform pg_temp.soy(p_by), set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role authenticated;
  perform public.register_sales_payment_with_invoice_tax(pg_temp.venta(n), pg_temp.medio('transfer'), p_key, p_amount, clock_timestamp(), null, null, 'no_tax');
  reset role;
end $$;

-- 1. Quién puede qué ---------------------------------------------------------------------------------------------------------------
select is((select string_agg(p.proname || ' ' || who, ', ' order by p.proname, who) from pg_proc p, unnest(array['anon', 'authenticated', 'service_role']) who
  where p.pronamespace = 'public'::regnamespace and (p.proname like 'bank\_notice%' or p.proname = 'can_note_sales_payment_internal') and has_function_privilege(who, p.oid, 'execute')),
  'bank_notice_answer_v1 authenticated, bank_notice_confirm_v1 anon, bank_notice_heard_v1 anon, bank_notice_key_v1 service_role, bank_notice_phone_link_v1 authenticated, bank_notice_phone_unlink_v1 anon, bank_notice_push_v1 service_role, bank_notice_read_v1 authenticated',
  'cada función, sólo para quien la llama');
select is((select count(*)::integer from unnest(array['bank_notice_people', 'bank_notice_keys', 'bank_notice_phones', 'bank_notice_payments']) t, unnest(array['anon', 'authenticated', 'service_role']) who, unnest(array['select', 'insert', 'update', 'delete']) can
  where has_table_privilege(who, 'public.' || t, can)), 0, 'nadie lee ni escribe esas tablas por su cuenta');
select ok((select bool_and(relrowsecurity) from pg_class where relname in ('bank_notice_people', 'bank_notice_keys', 'bank_notice_phones') and relnamespace = 'public'::regnamespace), 'con sus filas cerradas');
select is_empty('select * from public.workshop_backup_policy_issues_internal()', 'las tablas nuevas tienen su decisión en el respaldo');
-- La regla de quién cobra se escribió dos veces, porque la otra es para quien llama. Ésta las compara.
create function pg_temp.cobraria(p_role text, p_permissions jsonb) returns boolean language plpgsql as $$
begin
  update public.user_profiles set role = p_role, permissions = p_permissions where user_id = pg_temp.k(7);
  perform pg_temp.soy(7);
  perform public.assert_sales_payment_access_internal(pg_temp.k(1));
  return true;
exception when insufficient_privilege then return false;
end $$;
savepoint reglas;
select is((select string_agg(role || permissions::text, ', ') from unnest(array['admin', 'manager', 'cashier', 'accountant', 'mechanic']) role,
  unnest(array['{}', '{"access_pos": true}', '{"create_invoices": true}', '{"access_accounting": true}', '{"access_pos": false}', '{"access_pos": "true"}', '{"read_mail": true}']::jsonb[]) permissions
  where pg_temp.cobraria(role, permissions) is distinct from public.can_note_sales_payment_internal(role, permissions)), null, 'quien puede cobrar es el mismo en las dos');
rollback to savepoint reglas;

-- 2. Una venta que calza ------------------------------------------------------------------------------------------------------------
select pg_temp.trabajo(100, 'Elena Prueba');
savepoint limpio;
select is(pg_temp.llega('a'), 'asked · confirm', 'llega y se pregunta');
select is(pg_temp.pagos(100) || ' · ' || pg_temp.saldo(100), '0 0 · confirmed 20000 0 20000', 'sin tocar plata');
select is(pg_temp.pedidos(), 1, 'se pide un aviso');
select is(pg_temp.push('a') - 'id' - 'tenant_id' - 'at' - 'clock' - 'today' - 'people', jsonb_build_object('show', 'confirm', 'why', null, 'payer', 'Elena Prueba Rojas', 'amount', 20000, 'money', '$20.000', 'bank', 'Banco inventado',
  'words', 'Calza con PT-100', 'order', null, 'done', null, 'sound', true, 'sale', jsonb_build_object('id', pg_temp.venta(100), 'number', (select invoice_number from public.sales_invoices where id = pg_temp.venta(100)), 'label', 'PT-100',
  'customer', 'Elena Prueba', 'owed', 20000, 'draft', false, 'job_id', pg_temp.k(100), 'created_at', (select created_at from public.sales_invoices where id = pg_temp.venta(100)))),
  'dice quién, cuánto, de qué banco y con qué venta calza, con su día');
select is((select string_agg(coalesce(public.proper_name_internal(said), 'nada'), ', ' order by n) from unnest(array['ANA LUZ QUIROZ', 'JUAN DE LA CRUZ SOTO', ' ELENA  MUÑOZ ÁLVAREZ ', 'Ana Luz de la Cruz', 'De la Cruz Soto', 'LA CASA DEL PEDAL SPA', 'ana luz', '', null]) with ordinality x(said, n)),
  'Ana Luz Quiroz, Juan de la Cruz Soto, Elena Muñoz Álvarez, Ana Luz de la Cruz, De la Cruz Soto, La Casa del Pedal SpA, ana luz, , nada', 'el nombre que el banco manda entero en mayúsculas sale como nombre; el resto, como venía');
select is(pg_temp.push('a')->>'clock', to_char(clock_timestamp() at time zone 'America/Santiago' - interval '10 minutes', 'HH24:MI'), 'con la hora del taller');
select is((select jsonb_agg(person->'user_id' order by person->>'user_id') from jsonb_array_elements(pg_temp.push('a')->'people') person), jsonb_build_array(pg_temp.k(6), pg_temp.k(9)),
  'al dueño y a quien cobra y está en turno: ni al que no está, ni al que no cobra, ni a otro taller');
select pg_temp.corre();
select is(pg_temp.quedo('a') || ' · ' || pg_temp.pedidos(), 'asked · confirm · 1', 'otra corrida no lo repite');
savepoint preguntado;

-- El botón.
select is(pg_temp.clave('a', 5, 'c5'), false, 'no hay clave para quien no lo recibió');
select is(pg_temp.clave('a', 8, 'c8'), false, 'ni para alguien de otro taller');
select is(pg_temp.clave('a', 6, 'c6'), true, 'una para quien está en turno');
select is(pg_temp.clave('a', 9, 'c9'), true, 'y otra para el dueño');
select is(pg_temp.clave('a', 9, 'c9'), false, 'la misma no se guarda dos veces');
select is((select count(*)::integer from public.bank_notice_keys where key_hash in (rpad('c6', 64, '0'), rpad('c9', 64, '0'))), 0, 'de la clave queda sólo su huella');
select is(pg_temp.aprieta('a', 'c7'), 'gone | Este aviso ya no sirve', 'una clave inventada no hace nada');
select is(pg_temp.pagos(100), '0 0', 'ni anota');
select is(pg_temp.aprieta('a', 'c6'), 'noted | Anotado · PT-100', 'un toque y queda anotada');
select is(pg_temp.quedo('a') || ' · ' || pg_temp.saldo(100) || ' · ' || pg_temp.pagos(100) || ' · ' || pg_temp.libros(), 'noted · confirm · paid 20000 20000 0 · 1 20000 · cuadra', 'el pago está, la venta queda pagada y los libros cuadran');
select is((select concat_ws(' ', payment.payment_method_id = pg_temp.medio('transfer'), payment.tax_treatment, payment.date = mail.received_at, payment.notes, receipt.created_by = pg_temp.k(6))
  from public.sales_payments payment join public.sales_payment_command_receipts receipt on receipt.payment_id = payment.id, public.mail_messages mail where payment.invoice_id = pg_temp.venta(100) and mail.provider_message_id = 'a'),
  't no_tax t Aviso del banco t', 'por transferencia, con la hora en que llegó y a nombre de quien apretó');
select is((select concat_ws(' ', change_actor->>'kind', change_actor->>'source', change_actor->>'user_id' = pg_temp.k(6)::text, change_actor->>'name') from public.inventory_accounting_operations
  where tenant_id = pg_temp.k(1) and document_type = 'sales_payment' and action = 'insert'), 'person bank t Caja Inventada', 'la historia dice quién lo confirmó, y que fue con el aviso');
select is(pg_temp.pedidos(), 2, 'a los demás se les cambia');
select is(pg_temp.dice('a'), 'done | Anotado · PT-100 · Caja Inventada | a 2', 'sin botones, en silencio y con el nombre de quien contestó');
select is((select jsonb_agg(person->'answered' order by person->>'user_id') from jsonb_array_elements(pg_temp.push('a')->'people') person), '[true, false]'::jsonb, 'y se sabe quién fue');
select is((pg_temp.push('a')->'done') - 'payment_id', '{"by": "Caja Inventada", "how": "confirm"}'::jsonb, 'desde el botón');
select is(pg_temp.aprieta('a', 'c6'), 'noted | Anotado · PT-100', 'si la respuesta se perdió, la misma clave contesta lo mismo');
select is(pg_temp.aprieta('a', 'c9'), 'already | Ya estaba anotado · PT-100', 'el segundo se entera de que ya está');
select is(pg_temp.pagos(100), '1 20000', 'y hay un solo pago');
select is(pg_temp.clave('a', 9, 'd9'), false, 'anotado, ya no se dan claves');
select pg_temp.corre();
select is(pg_temp.pedidos(), 2, 'ni se vuelve a avisar');
savepoint anotado;
-- Alguien deshace ese pago: un botón viejo no lo repite.
select pg_temp.soy(9);
delete from public.sales_payments where invoice_id = pg_temp.venta(100);
select is(pg_temp.aprieta('a', 'c9'), 'review | Se anotó y se deshizo: hay que revisarla', 'un botón viejo no vuelve a anotar lo que se deshizo');
select pg_temp.corre();
select is(pg_temp.pagos(100) || ' · ' || pg_temp.pedidos(), '0 0 · 2', 'ni se pregunta de nuevo solo');
select is(pg_temp.lee('a', 9)->>'show', 'confirm', 'la página sí lo ofrece');
select is(pg_temp.contesta('a', 9, 'confirm', pg_temp.venta(100)), 'noted | Anotado · PT-100', 'y una persona lo anota otra vez');
select is(pg_temp.pagos(100) || ' · ' || pg_temp.libros(), '1 20000 · cuadra', 'con su propio pago');
rollback to savepoint preguntado;

-- Lo que cambia entre el aviso y el toque.
select pg_temp.clave('a', 9, 'c9');
select pg_temp.cobra(100, 'mano-1');
select is(pg_temp.aprieta('a', 'c9'), 'already | Ya estaba anotado · PT-100', 'lo cobraron en el mesón antes');
select is(pg_temp.quedo('a') || ' · ' || pg_temp.pagos(100), 'left already_noted · confirm · 1 20000', 'y queda cerrado');
select is(pg_temp.dice('a'), 'done | Ya estaba anotado · PT-100 · Caja Inventada | a 2', 'a los demás se les dice quién lo cobró');
select is(pg_temp.push('a')->'done'->>'how', 'counter', 'en el mesón');
rollback to savepoint preguntado;
select pg_temp.cobra(100, 'mano-2');
select pg_temp.corre();
select is(pg_temp.quedo('a') || ' · ' || pg_temp.pedidos(), 'left already_noted · confirm · 2', 'sin que nadie apriete, la corrida lo cierra y cambia el aviso');
rollback to savepoint preguntado;
select pg_temp.clave('a', 9, 'c9');
select pg_temp.cobra(100, 'mano-3', 6, 5000);
select is(pg_temp.aprieta('a', 'c9'), 'review | Cambió el saldo: hay que revisarla', 'pagaron una parte: ya no calza');
select is(pg_temp.pagos(100), '1 5000', 'y no se anota nada');
select is(pg_temp.dice('a'), 'review | PT-100 debe $15.000 | a 2', 'el aviso queda sólo con «Revisar»');
rollback to savepoint preguntado;
select pg_temp.clave('a', 9, 'c9');
update public.user_profiles set is_active = false where user_id = pg_temp.k(9);
select is(pg_temp.aprieta('a', 'c9'), 'gone | Este aviso ya no sirve', 'quien perdió el acceso no anota');
update public.user_profiles set is_active = true, role = 'mechanic' where user_id = pg_temp.k(9);
select is(pg_temp.aprieta('a', 'c9'), 'gone | Este aviso ya no sirve', 'ni quien ya no puede cobrar');
select is(pg_temp.pagos(100), '0 0', 'nada quedó anotado');
rollback to savepoint preguntado;
select pg_temp.clave('a', 9, 'c9');
update public.bank_notice_keys set created_at = clock_timestamp() - interval '5 days 1 minute';
select is(pg_temp.aprieta('a', 'c9'), 'gone | Este aviso ya no sirve', 'la clave vence a los cinco días');
rollback to savepoint preguntado;
select pg_temp.clave('a', 9, 'c9');
update public.payment_methods set is_active = false where id = pg_temp.medio('transfer');
select is(pg_temp.aprieta('a', 'c9'), 'review | No se pudo anotar en PT-100', 'si la base no quiere, se dice');
select is(pg_temp.dice('a'), 'review | No se pudo anotar en PT-100 | a 2', 'y queda para revisar');
select pg_temp.corre();
select is(pg_temp.quedo('a') || ' · ' || pg_temp.pedidos(), 'asked refused 23514 · review · 2', 'sin volver a proponerla en la corrida que sigue');
rollback to savepoint preguntado;
-- La clave es de la venta que se vio.
select pg_temp.clave('a', 9, 'c9');
select pg_temp.soy(9);
update public.sales_invoices set status = 'cancelled' where id = pg_temp.venta(100);
select pg_temp.trabajo(200, 'Elena Prueba');
select pg_temp.corre();
select is(pg_temp.dice('a'), 'confirm | Calza con PT-200 | a 2', 'la suya se anuló y ahora calza con otra: el aviso cambia, en silencio');
select is(pg_temp.aprieta('a', 'c9'), 'review | Cambió el saldo: hay que revisarla', 'el botón viejo mostraba la otra: no anota en ésta');
select is(pg_temp.pagos(200), '0 0', 'y nada se anota');
select is(pg_temp.clave('a', 9, 'd9') || ' ' || pg_temp.aprieta('a', 'd9'), 'true noted | Anotado · PT-200', 'el nuevo, sí');
rollback to savepoint limpio;

-- 3. Lo que no tiene una sola respuesta ------------------------------------------------------------------------------------------------
select is(pg_temp.llega('b1', 'NORA PRUEBA DIAZ') || ' · ' || pg_temp.dice('b1'), 'asked no_sale · review · review | Sin venta por cobrar a su nombre | suena | a 2', 'no debe nada: se avisa igual, sin «Confirmar»');
select is(pg_temp.clave('b1', 9, 'c9'), false, 'y sin clave');
select pg_temp.trabajo(300, 'Nora Prueba');
select pg_temp.corre();
select is(pg_temp.dice('b1') || ' · ' || pg_temp.pedidos(), 'confirm | Calza con PT-300 | a 2 · 2', 'cuando aparece su venta, el mismo aviso cambia a «Confirmar», sin sonar otra vez');
select is(pg_temp.clave('b1', 6, 'c6') || ' ' || pg_temp.aprieta('b1', 'c6'), 'true noted | Anotado · PT-300', 'y se anota');
rollback to savepoint limpio;
select is(pg_temp.llega('b2', p_amount => '15.000') || ' · ' || pg_temp.dice('b2'), 'asked other_amount · review · review | PT-100 debe $20.000 | suena | a 2', 'por otro monto');
rollback to savepoint limpio;
select pg_temp.trabajo(200, 'Elena Prueba');
select is(pg_temp.llega('b3') || ' · ' || pg_temp.dice('b3'), 'asked several_sales · review · review | 2 ventas por cobrar | suena | a 2', 'debe dos ventas');
rollback to savepoint limpio;
update public.customers set name = 'Elena Prueba Soto' where id = pg_temp.k(105);
select is(pg_temp.llega('b4') || ' · ' || pg_temp.dice('b4'), 'asked other_name · review · review | PT-100 es de Elena Prueba Soto | suena | a 2', 'podría ser otra persona');
rollback to savepoint limpio;
select is(pg_temp.llega('b5', 'ELENA') || ' · ' || pg_temp.dice('b5'), 'asked no_payer · review · review | El banco no dice quién | suena | a 2', 'sin el nombre completo');
rollback to savepoint limpio;
set local session_replication_role = replica;
update public.mechanic_jobs set discount_amount = 2000 where id = pg_temp.k(100);
update public.sales_invoices set discount_amount = 2000 where id = pg_temp.venta(100);
set local session_replication_role = origin;
select is(pg_temp.llega('b6') || ' · ' || pg_temp.dice('b6'), 'asked totals_differ · review · review | PT-100 y su factura no suman lo mismo | suena | a 2', 'la factura y el trabajo no suman lo mismo');
rollback to savepoint limpio;
set local session_replication_role = replica;
insert into public.online_orders (id, tenant_id, order_number, customer_email, customer_name, status, payment_status, payment_method, total, created_at)
values (pg_temp.k(50), pg_temp.k(1), 'WEB-99-00001', 'nora@example.invalid', 'Nora Prueba', 'confirmed', 'pending', 'transfer', 20000, clock_timestamp() - interval '2 hours');
set local session_replication_role = origin;
select is(pg_temp.llega('b7', 'NORA PRUEBA DIAZ') || ' · ' || pg_temp.dice('b7'), 'asked web_order · review · review | Pedido WEB-99-00001 | suena | a 2', 'un pedido web: se revisa en su pedido');
select is(pg_temp.push('b7')->'order', jsonb_build_object('id', pg_temp.k(50), 'number', 'WEB-99-00001'), 'y dice cuál');
set local session_replication_role = replica;
update public.online_orders set payment_status = 'paid' where id = pg_temp.k(50);
set local session_replication_role = origin;
select pg_temp.corre();
select is(pg_temp.dice('b7'), 'gone | a 2', 'pagado el pedido, el aviso se retira');
rollback to savepoint limpio;
-- Un borrador: el servidor solo no lo paga; una persona sí, como en el mesón.
select pg_temp.trabajo(300, 'Nora Prueba', 'draft');
select is(pg_temp.llega('b8', 'NORA PRUEBA DIAZ') || ' · ' || pg_temp.dice('b8'), 'asked · confirm · confirm | Calza con PT-300 · en borrador | suena | a 2', 'un borrador que calza se puede confirmar, y se dice que lo es');
select is(pg_temp.clave('b8', 9, 'c9') || ' ' || pg_temp.aprieta('b8', 'c9') || ' · ' || pg_temp.saldo(300) || ' · ' || pg_temp.libros(), 'true noted | Anotado · PT-300 · paid 20000 20000 0 · cuadra', 'confirmarlo lo cobra como en el mesón');
rollback to savepoint limpio;
-- Dos transferencias iguales de la misma persona.
select is(pg_temp.llega('b9', p_ago => interval '1 day'), 'asked · confirm', 'la primera');
select is(pg_temp.clave('b9', 9, 'c9') || ' ' || pg_temp.aprieta('b9', 'c9'), 'true noted | Anotado · PT-100', 'se anota');
select is(pg_temp.llega('b10') || ' · ' || (pg_temp.push('b10')->>'words' like 'Otra igual el __/__ a las __:__'), 'asked twice · review · true', 'la segunda se avisa: puede ser otro pago o el mismo');
select is(pg_temp.pagos(100), '1 20000', 'sin anotar nada');
rollback to savepoint limpio;
select pg_temp.llega('b9', p_ago => interval '1 day');
select is(pg_temp.llega('b10') || ' · ' || pg_temp.quedo('b9'), 'asked twice · review · asked · confirm', 'con las dos sin contestar, sólo la primera se puede confirmar');
rollback to savepoint limpio;

-- 4. Lo que no suena -----------------------------------------------------------------------------------------------------------------------
select pg_temp.cobra(100, 'mano-4');
select is(pg_temp.llega('c1') || ' · ' || pg_temp.pedidos(), 'left already_noted · nada · 0', 'ya estaba anotado');
rollback to savepoint limpio;
select pg_temp.trabajo(300, 'Nora Prueba');
select pg_temp.cobra(300, 'mano-5');
select is(pg_temp.llega('c2', 'CARLA INVENTADA DIAZ') || ' · ' || pg_temp.pedidos(), 'left noted_to_other · nada · 0', 'pagó por otra persona, y ya se anotó en la de ella');
select is(pg_temp.llega('c3') || ' · ' || pg_temp.dice('c3'), 'asked · confirm · confirm | Calza con PT-100 | suena | a 2', 'pero si calza justo con la suya, se pregunta: decide una persona');
select is(pg_temp.llega('c3b', 'NORA PRUEBA DIAZ', p_ago => interval '40 minutes') || ' · ' || pg_temp.pedidos(), 'left already_noted · nada · 1', 'y si el aviso de ella llega después, ese pago es el suyo');
rollback to savepoint limpio;
select is(pg_temp.llega('c4', p_proof => null) || ' · ' || pg_temp.pedidos(), 'waiting proof_unread · nada · 0', 'todavía no se comprueba de quién viene el correo');
select public.mail_sender_proof_v1((select id from public.mail_messages where provider_message_id = 'c4'), pg_temp.del_banco());
select pg_temp.corre();
select is(pg_temp.quedo('c4') || ' · ' || pg_temp.pedidos(), 'asked · confirm · 1', 'comprobado, se pregunta');
rollback to savepoint limpio;
select is(pg_temp.llega('c5', p_proof => '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "fail"}') || ' · ' || pg_temp.pedidos(), 'left not_proven · nada · 0', 'el que no viene del banco no suena');
rollback to savepoint limpio;
select is(pg_temp.llega('c5', 'NORA PRUEBA DIAZ', p_proof => '{"by": "mx.google.com", "via": "mx.google.com", "dmarc": "fail"}') || ' · ' || pg_temp.pedidos(), 'left not_proven · nada · 0', 'tampoco para revisar');
rollback to savepoint limpio;
select is(pg_temp.llega('c6', p_text => 'Cuenta destino: 00-000-9999') || ' · ' || pg_temp.pedidos(), 'left other_account · nada · 0', 'el que entró a otra cuenta');
rollback to savepoint limpio;
select is(pg_temp.llega('c7', p_text => E'Cuenta destino: 00-000-1234\nComentario: saldo pendiente del cambio'), 'asked · confirm', 'lo que escribió quien paga no dice que esté pendiente');
rollback to savepoint limpio;
select is(pg_temp.llega('c8', p_text => 'La transferencia quedó pendiente. Cuenta destino: 00-000-1234'), 'left not_done · nada', 'lo que dice el banco, sí');
rollback to savepoint limpio;
select pg_temp.hace(100, interval '1 minute');
select is(pg_temp.llega('c9') || ' · ' || pg_temp.pedidos(), 'waiting just_made · nada · 0', 'una venta recién hecha la está cobrando alguien: espera');
select is(pg_temp.contesta('c9', 6, 'confirm', pg_temp.venta(100)), 'noted | Anotado · PT-100', 'pero quien la tenga abierta la puede confirmar');
rollback to savepoint limpio;
select pg_temp.llega('c10', 'NORA PRUEBA DIAZ');
select pg_temp.clave('c10', 9, 'c9');
update public.bank_notice_payments set received_at = clock_timestamp() - interval '5 days 1 minute';
select pg_temp.corre();
select is(pg_temp.quedo('c10') || ' · ' || pg_temp.dice('c10') || ' · ' || pg_temp.pedidos(), 'left unanswered · review · gone | a 2 · 2', 'a los cinco días sin respuesta, el aviso se retira');
rollback to savepoint limpio;

-- 5. El interruptor --------------------------------------------------------------------------------------------------------------------------
select pg_temp.modo('shadow');
select is(pg_temp.llega('d1') || ' · ' || pg_temp.pedidos(), 'shadow · nada · 0', 'en shadow no suena nada');
select pg_temp.modo('ask');
-- Sin `corre()`, que adelanta el turno de todos: el de shadow no espera el suyo.
update public.bank_notice_payments set look_at = clock_timestamp() + interval '14 minutes';
select public.finish_mail_sync_run_v1(gen_random_uuid(), '{}'::jsonb, null);
select is(pg_temp.quedo('d1') || ' · ' || pg_temp.pedidos(), 'asked · confirm · 1', 'al pasar a preguntar, también por lo de estos días, en la primera corrida');
select pg_temp.modo('off');
select pg_temp.cobra(100, 'mano-6');
select pg_temp.corre();
select is(pg_temp.quedo('d1') || ' · ' || pg_temp.pedidos(), 'left already_noted · confirm · 2', 'apagado, lo que se preguntó igual se termina');
select is(pg_temp.llega('d2', 'NORA PRUEBA DIAZ'), 'no entró', 'y no entra nada nuevo');
rollback to savepoint limpio;

-- 6. La página ----------------------------------------------------------------------------------------------------------------------------------
select pg_temp.trabajo(300, 'Nora Prueba');
select pg_temp.trabajo(400, 'Carla Inventada', 'draft');
select pg_temp.soy(9);
update public.sales_invoices set status = 'cancelled' where id = pg_temp.venta(100);
select pg_temp.llega('e1', 'ELENA PRUEBA ROJAS');
savepoint pagina;
select is(pg_temp.lee('e1', 9) - 'id' - 'tenant_id' - 'at' - 'clock' - 'today' - 'others' - 'mail_id', '{"show": "review", "why": "no_sale", "payer": "Elena Prueba Rojas", "amount": 20000, "money": "$20.000", "bank": "Banco inventado",
  "words": "Sin venta por cobrar a su nombre", "sale": null, "order": null, "done": null, "source": "mail"}'::jsonb, 'dice lo mismo que el aviso');
select is((select string_agg(concat_ws(' ', other->>'label', other->>'owed', other->>'why', case when (other->>'draft')::boolean then 'borrador' end), ', ' order by n) from jsonb_array_elements(pg_temp.lee('e1', 6)->'others') with ordinality x(other, n)),
  'PT-400 20000 ["amount"] borrador, PT-300 20000 ["amount"]', 'y las otras ventas por ese monto');
select is((select count(*)::integer from jsonb_array_elements(pg_temp.lee('e1', 6)->'others') other join public.sales_invoices sale on sale.id = (other->>'id')::uuid and sale.created_at = (other->>'created_at')::timestamptz), 2, 'cada una con su día');
select is(pg_temp.lee('e1', 7)->>'show', 'review', 'la abre quien puede cobrar, aunque no le haya llegado');
select is(pg_temp.lee('e1', 4), '{"error": "42501"}'::jsonb, 'quien no cobra, no');
select is(pg_temp.lee('e1', 8), null, 'y para otro taller no existe');
select is(pg_temp.contesta('e1', 4, 'not_a_sale'), '42501', 'ni la contesta');
select is(pg_temp.contesta('e1', 8, 'not_a_sale'), 'gone | Este aviso ya no está', 'ni desde otro taller');
select is(pg_temp.contesta('e1', 9, 'cualquiera'), '22023', 'una respuesta que no existe');
-- Pagó por otra persona.
select is(pg_temp.contesta('e1', 9, 'other_sale', pg_temp.venta(300)), 'noted | Anotado · PT-300', 'es de otra venta: se anota ahí');
select is(pg_temp.saldo(300) || ' · ' || (select notes from public.sales_payments where invoice_id = pg_temp.venta(300)), 'paid 20000 20000 0 · Aviso del banco · transfirió Elena Prueba Rojas', 'con el nombre de quien pagó');
select is((pg_temp.push('e1')->'done') - 'payment_id', '{"by": "Dueño Inventado", "how": "other_sale"}'::jsonb, 'y a los demás se les dice');
rollback to savepoint pagina;
select is(pg_temp.contesta('e1', 9, 'other_sale', pg_temp.venta(100)), 'review | Esa venta no está', 'una anulada, no');
select is(pg_temp.contesta('e1', 9, 'other_sale'), 'review | Esa venta no está', 'ni sin decir cuál');
select is(pg_temp.contesta('e1', 9, 'confirm', pg_temp.venta(300)), 'review | Cambió el saldo: hay que revisarla', '«Confirmar» es sólo para la que calza');
select pg_temp.cobra(300, 'mano-7', 6, 5000);
select is(pg_temp.contesta('e1', 9, 'other_sale', pg_temp.venta(300)), 'review | PT-300 debe sólo $15.000', 'si debe menos, se anota desde la venta');
select pg_temp.cobra(300, 'mano-8', 6, 15000);
select is(pg_temp.contesta('e1', 9, 'other_sale', pg_temp.venta(300)), 'review | PT-300 ya está pagada', 'ni una pagada');
select pg_temp.soy(8);
insert into public.customers (id, tenant_id, name) values (pg_temp.k(700), pg_temp.k(2), 'Nora Prueba');
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, customer_name, date, status, subtotal, total, paid_amount, balance, items) values (pg_temp.k(701), pg_temp.k(2), 'AJ-1', pg_temp.k(700), 'Nora Prueba', now(), 'confirmed', 20000, 20000, 0, 20000, '[]');
select is(pg_temp.contesta('e1', 9, 'other_sale', pg_temp.k(701)), 'review | Esa venta no está', 'ni la de otro taller');
select is((select balance::integer from public.sales_invoices where id = pg_temp.k(701)), 20000, 'que queda igual');
rollback to savepoint pagina;
-- Un abono: la transferencia es por menos.
select pg_temp.llega('e2', 'ELENA PRUEBA ROJAS', '8.000');
select is(pg_temp.contesta('e2', 9, 'other_sale', pg_temp.venta(300)) || ' · ' || pg_temp.saldo(300), 'noted | Anotado · PT-300 · confirmed 20000 8000 12000', 'si debe más, queda como abono');
rollback to savepoint pagina;
-- No es de una venta.
select pg_temp.trabajo(500, 'Elena Prueba');
select pg_temp.corre();
select pg_temp.clave('e1', 6, 'c6');
select is(pg_temp.contesta('e1', 9, 'not_a_sale'), 'closed | No es de una venta', 'no es de una venta');
select is(pg_temp.quedo('e1') || ' · ' || pg_temp.dice('e1'), 'left not_a_sale · confirm · gone | No es de una venta · Dueño Inventado | a 2', 'se cierra y a los demás se les retira');
select is(pg_temp.aprieta('e1', 'c6'), 'review | No es de una venta · Dueño Inventado', 'el botón de otro no la anota');
select pg_temp.corre();
select is(pg_temp.quedo('e1') || ' · ' || pg_temp.pagos(500), 'left not_a_sale · confirm · 0 0', 'ni se vuelve a preguntar');
select is(pg_temp.lee('e1', 6)->>'show' || ' ' || (pg_temp.lee('e1', 6)->>'words'), 'gone No es de una venta · Dueño Inventado', 'la página lo dice');
select is(pg_temp.contesta('e1', 6, 'other_sale', pg_temp.venta(500)), 'noted | Anotado · PT-500', 'y si se equivocó, se corrige ahí mismo');
rollback to savepoint limpio;
-- La página mira lo de ahora, no lo que decía el aviso.
select pg_temp.llega('e3');
select pg_temp.cobra(100, 'mano-9');
select is(pg_temp.lee('e3', 9)->>'show' || ' ' || (pg_temp.lee('e3', 9)->>'words'), 'done Ya estaba anotado · PT-100 · Caja Inventada', 'recién cobrada en el mesón, la página ya lo sabe');
rollback to savepoint limpio;

-- 7. El teléfono que lee la notificación del banco -----------------------------------------------------------------------------------------------------
create function pg_temp.vincula(n integer, p_device integer default 90) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.soy(n);
  set local role authenticated;
  v := public.bank_notice_phone_link_v1(pg_temp.k(p_device));
  reset role;
  return v;
exception when others then
  reset role;
  return sqlstate;
end $$;
create temp table telefono (clave text);
create function pg_temp.oye(p_ref text, p_text text, p_title text default 'Banco inventado', p_ago interval default interval '1 minute') returns integer language plpgsql as $$
declare v integer; v_key text := (select clave from telefono);
begin
  perform set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('request.jwt.claim.sub', '', true);
  set local role anon;
  v := (public.bank_notice_heard_v1(v_key, jsonb_build_array(jsonb_build_object('ref', p_ref, 'at', clock_timestamp() - p_ago, 'title', p_title, 'text', p_text)))->>'taken')::integer;
  reset role;
  return v;
end $$;
select is((select string_agg(concat_ws(' ', heard->>'payer', heard->>'amount', heard->>'account', heard->>'stop'), ', ' order by n) from unnest(array[
  'Recibiste una transferencia de Ana Luz Quiroz por $20.000 en tu cuenta ****1234', 'ANA LUZ QUIROZ te ha transferido $1.250.000', 'Transferencia de fondos recibida de Ana Luz Quiroz. Monto $20.000. Cuenta 00-000-1234',
  'Recibiste $20.000 por transferencia. Origen: Ana Luz Quiroz', 'Recibiste una transferencia de $20.000 desde la cuenta de Juan de la Cruz Soto', 'Recibiste una transferencia por $20.000',
  'Recibiste una transferencia de Ana Luz Quiroz por $20.000 en tu cuenta ****9999', 'Recibiste una transferencia de Ana Luz Quiroz por $20.000. Comentario: compra de una cámara pendiente']) with ordinality x(said, n)
  cross join lateral public.bank_notice_heard_internal(pg_temp.k(1), 'Banco inventado', said) heard),
  'Ana Luz Quiroz 20000 ours, ANA LUZ QUIROZ 1250000 unsaid, Ana Luz Quiroz 20000 ours, Ana Luz Quiroz 20000 unsaid, Juan de la Cruz Soto 20000 unsaid, 20000 unsaid, Ana Luz Quiroz 20000 other other_account, Ana Luz Quiroz 20000 unsaid',
  'lee quién, cuánto y a qué cuenta');
select is((select count(*)::integer from unnest(array['Tu clave dinámica es 123456', 'Compra por $20.000 en Supermercado', 'Realizaste una transferencia a Ana Luz Quiroz por $20.000', 'Giro por $20.000 en cajero', 'Transferencia enviada a Ana Luz Quiroz', 'Código de seguridad para tu transferencia: 1234', 'Recibiste una oferta', '']) said
  where public.bank_notice_heard_internal(pg_temp.k(1), 'Banco inventado', said) is not null), 0, 'lo que no es plata que entró no se guarda');
select is(pg_temp.vincula(6), '42501', 'sólo quien lleva la contabilidad deja su teléfono escuchando');
insert into telefono select pg_temp.vincula(9);
select ok((select clave ~ '^[0-9a-f]{64}$' from telefono) and not exists (select 1 from public.bank_notice_phones where key_hash = (select clave from telefono)), 'recibe una clave, y aquí queda su huella');
savepoint escucha;
select is(pg_temp.oye('n1', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****1234'), 1, 'suena la app del banco');
select is(pg_temp.quedo('n1') || ' · ' || pg_temp.dice('n1'), 'asked · confirm · confirm | Calza con PT-100 | suena | a 2', 'y se pregunta al tiro, sin esperar el correo');
select is(pg_temp.push('n1')->'bank', 'null'::jsonb, 'sin el banco de quien paga, que no lo dice');
select is(pg_temp.oye('n1', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****1234'), 0, 'mandarla dos veces no la repite');
select is(pg_temp.llega('n2', p_ago => interval '20 seconds') || ' · ' || (select count(*) from public.bank_notice_payments) || ' · ' || pg_temp.pedidos(), 'asked · confirm · 1 · 1', 'el correo de la misma transferencia no hace otro aviso');
select is(pg_temp.push('n2')->>'bank', 'Banco inventado', 'y ahora sí se sabe de qué banco');
select is(pg_temp.clave('n2', 9, 'c9') || ' ' || pg_temp.aprieta('n2', 'c9') || ' · ' || pg_temp.pagos(100), 'true noted | Anotado · PT-100 · 1 20000', 'se anota una vez');
rollback to savepoint escucha;
select is(pg_temp.oye('n3', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****1234') || ' ' || pg_temp.clave('n3', 9, 'c9') || ' ' || pg_temp.aprieta('n3', 'c9'), '1 true noted | Anotado · PT-100', 'confirmada antes de que llegue el correo');
select is(pg_temp.llega('n4', p_ago => interval '10 seconds') || ' · ' || pg_temp.pedidos() || ' · ' || pg_temp.pagos(100), 'noted · confirm · 2 · 1 20000', 'el correo que llega después se le suma y no pregunta de nuevo');
rollback to savepoint escucha;
select is(pg_temp.llega('n5', p_ago => interval '3 minutes'), 'asked · confirm', 'primero el correo');
select is(pg_temp.oye('n6', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000') || ' · ' || (select count(*) from public.bank_notice_payments) || ' · ' || pg_temp.pedidos(), '1 · 1 · 1', 'y la notificación después: tampoco hace otro');
rollback to savepoint escucha;
-- Sin el nombre, el correo lo completa.
select is(pg_temp.oye('n7', 'Recibiste una transferencia por $20.000 en tu cuenta ****1234') || ' ' || pg_temp.quedo('n7'), '1 asked no_payer · review', 'la notificación no dice quién');
select is(pg_temp.llega('n8', p_ago => interval '20 seconds') || ' · ' || pg_temp.dice('n8'), 'asked · confirm · confirm | Calza con PT-100 | a 2', 'el correo lo dice y el mismo aviso cambia');
rollback to savepoint escucha;
-- Puede ser plata suya: la cuenta no se sabe.
select is(pg_temp.oye('n9', 'Recibiste una transferencia de Nora Prueba Diaz por $90.000') || ' ' || pg_temp.quedo('n9') || ' · ' || pg_temp.dice('n9'), '1 asked no_sale · review privado · review | Sin venta por cobrar a su nombre | suena | a 1', 'sin saber la cuenta, le suena sólo a quien la recibió');
select is((select person->>'user_id' from jsonb_array_elements(pg_temp.push('n9')->'people') person), pg_temp.k(9)::text, 'al dueño de ese teléfono');
select is(pg_temp.lee('n9', 6), null, 'nadie más la abre');
select is(pg_temp.contesta('n9', 6, 'not_a_sale'), 'gone | Este aviso ya no está', 'ni la contesta');
select is(pg_temp.lee('n9', 9)->>'source', 'phone', 'ella sí');
select is(pg_temp.llega('n10', 'NORA PRUEBA DIAZ', '90.000', interval '10 seconds') || ' · ' || pg_temp.dice('n10'), 'asked no_sale · review · review | Sin venta por cobrar a su nombre | suena | a 2', 'si además llega el correo al taller, es del taller: les suena a todos');
rollback to savepoint escucha;
select is(pg_temp.oye('n11', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000') || ' ' || pg_temp.dice('n11'), '1 confirm | Calza con PT-100 | suena | a 2', 'si calza con una venta, también');
rollback to savepoint escucha;
select is(pg_temp.oye('n12', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****9999') || ' ' || pg_temp.quedo('n12') || ' ' || pg_temp.pedidos(), '1 left other_account · nada 0', 'la que entró a otra cuenta no suena');
select is(pg_temp.oye('n13', 'Compra por $20.000 en Supermercado') || ' ' || (select count(*) from public.bank_notice_payments), '0 1', 'una compra ni se guarda');
select is(pg_temp.oye('n14', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000', p_ago => interval '6 days'), 0, 'ni una vieja');
rollback to savepoint escucha;
-- Dos transferencias iguales y seguidas, cada una por las dos vías.
select pg_temp.oye('n15', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****1234', p_ago => interval '9 minutes'), pg_temp.oye('n16', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****1234', p_ago => interval '4 minutes');
select pg_temp.llega('n17', p_ago => interval '8 minutes'), pg_temp.llega('n18', p_ago => interval '3 minutes');
select is((select count(*) || ' ' || count(message_id) || ' ' || count(phone_ref) from public.bank_notice_payments), '2 2 2', 'cada correo con su notificación');
select is(pg_temp.quedo('n15') || ' · ' || pg_temp.quedo('n16'), 'asked · confirm · asked twice · review', 'la primera se confirma y la segunda se revisa');
rollback to savepoint escucha;
select pg_temp.modo('shadow');
select is(pg_temp.oye('n19', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000 en tu cuenta ****1234') || ' ' || pg_temp.quedo('n19') || ' ' || pg_temp.pedidos(), '1 waiting · nada 0', 'en shadow queda en la fila sin sonar');
select pg_temp.corre();
select is(pg_temp.quedo('n19') || ' ' || pg_temp.pagos(100), 'shadow · nada 0 0', 'y la corrida la examina');
select pg_temp.modo('off');
select is(pg_temp.oye('n20', 'Recibiste una transferencia de Nora Prueba Diaz por $30.000'), 0, 'apagado no se guarda');
rollback to savepoint escucha;
update public.user_profiles set role = 'mechanic' where user_id = pg_temp.k(9);
select is(pg_temp.oye('n21', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000'), 0, 'quien dejó de llevar la contabilidad ya no manda');
select ok((select ended_at is not null from public.bank_notice_phones), 'y su clave termina');
rollback to savepoint escucha;
create temp table otra as select pg_temp.vincula(9) as clave;
select is(pg_temp.oye('n22', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000'), 0, 'un teléfono, una clave: la anterior deja de servir');
update telefono set clave = (select clave from otra);
select is(pg_temp.oye('n22', 'Recibiste una transferencia de Elena Prueba Rojas por $20.000'), 1, 'la nueva, sí');
do $$ declare v_key text := (select clave from telefono); begin
  set local role anon;
  perform public.bank_notice_phone_unlink_v1(v_key);
  reset role;
end $$;
select is(pg_temp.oye('n23', 'Recibiste una transferencia de Nora Prueba Diaz por $30.000'), 0, 'y al cerrar la sesión, ninguna');
rollback to savepoint limpio;
select is((select count(*)::integer from public.bank_notice_payments), 0, 'cada caso partió de cero');

select * from finish();
rollback;
