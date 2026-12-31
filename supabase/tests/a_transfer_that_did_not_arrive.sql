-- La transferencia de un pedido web se confirmó y no llegó (20261231321000).
--   * El pedido vuelve a esperar su pago como estaba; el producto, a la bodega y apartado; los libros, a cero. Sin devolución.
--   * El pago queda anulado, con quién y cuándo; si estaba calzado con el banco, su movimiento vuelve como pregunta.
--   * Se puede confirmar otra vez, y otra, y cada una hace una sola venta, un solo pago y una sola salida.
--   * Ya despachado o entregado, el producto no volvió: la venta queda por cobrar y el pedido donde está.
--   * El correo que no salió no sale; el que ya salió se dice.
--   * No pasa por aquí lo que tiene devolución, ni lo pagado por otro medio, ni un pedido que cambió, ni otro taller.
-- Por los comandos de la app: comprar, confirmar, entregar, conciliar. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('a1320000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Tienda inventada', 'America/Santiago'), (pg_temp.k(2), 'Otra tienda inventada', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'no-llego-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[9, 8, 7]) n;
delete from public.user_profiles where user_id in (pg_temp.k(9), pg_temp.k(8), pg_temp.k(7));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.k(9), pg_temp.k(1), 'admin', '{}', true), (pg_temp.k(8), pg_temp.k(2), 'admin', '{}', true), (pg_temp.k(7), pg_temp.k(1), 'mechanic', '{}', true);
select pg_temp.soy(9);
insert into public.products (id, tenant_id, name, sku, price, website_price, cost, tax_rate, product_type, is_service, purchase_treatment, track_stock, inventory_qty, stock_quantity,
  min_stock_level, max_stock_level, is_active, is_published, show_on_website)
values (pg_temp.k(11), pg_temp.k(1), 'Cámara inventada', 'NL-1', 11900, 11900, 3000, 19, 'product', false, 'inventory', true, 1, 1, 0, 10, true, true, true);
insert into public.website_settings (tenant_id, key, value)
select pg_temp.k(1), 'payment_transfer_' || k, case k when 'contact_email' then 'pagos@example.invalid' when 'account_number' then '00001234' else 'Texto ' || k end
  from unnest(array['bank_name', 'account_type', 'account_number', 'account_holder', 'rut', 'contact_email', 'checkout', 'received_subject', 'received_body', 'confirmed_subject', 'confirmed_body',
    'missing_subject', 'missing_body', 'paid_subject', 'paid_body', 'ready_subject', 'ready_body']) k
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.transactional_email_settings (tenant_id, enabled, delivery_mode, from_name, from_email) values (pg_temp.k(1), true, 'send', 'Prueba', 'tienda@example.invalid')
on conflict (tenant_id) do update set enabled = true, delivery_mode = 'send', from_name = excluded.from_name, from_email = excluded.from_email;
insert into public.online_transfer_settings (tenant_id, mode) values (pg_temp.k(1), 'live') on conflict (tenant_id) do update set mode = 'live';

create temp table pedido (n text primary key, id uuid not null);
create function pg_temp.id(p text) returns uuid language sql stable as $$ select id from pg_temp.pedido where n = p $$;
create function pg_temp.compra(p text) returns void language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.soy();
  v := public.create_public_online_order_with_access(jsonb_build_object('tenant_id', pg_temp.k(1), 'checkout_idempotency_key', gen_random_uuid(), 'customer_email', p || '@example.invalid',
    'customer_name', 'Cliente inventado', 'delivery_type', 'pickup', 'payment_method', 'transfer'), jsonb_build_array(jsonb_build_object('product_id', pg_temp.k(11), 'quantity', 1)));
  perform pg_temp.soy(9);
  insert into pg_temp.pedido values (p, (v ->> 'order_id')::uuid);
end $$;
-- Como lo pide la app: con su cuenta y sus permisos. Entre un comando y otro no queda contexto, como entre dos pedidos.
create function pg_temp.como_la_app(p_sql text) returns text language plpgsql as $$
declare v text; v_code text; v_hint text; v_message text;
begin
  perform set_config('app.inventory_idempotency_key', '', true), set_config('app.inventory_operation_id', '', true);
  set local role authenticated;
  execute p_sql into v;
  reset role;
  return v;
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  return concat_ws(' ', v_code, nullif(v_hint, ''), v_message);
end $$;
create function pg_temp.version(p text) returns bigint language sql as $$ select version from public.online_orders where id = pg_temp.id(p) $$;
create function pg_temp.paga(p text, p_reference text) returns text language sql as $$
  select coalesce(substring(v from '^(?![0-9a-f-]{36}$).*$'), 'pagado') from pg_temp.como_la_app(format('select public.confirm_online_order_payment(%L, %L, clock_timestamp())', pg_temp.id(p), p_reference)) v $$;
create function pg_temp.ve(p text) returns text language sql as $$
  select pg_temp.como_la_app(format('select public.confirm_online_order_stock_v1(%L, false) ->> ''confirmed_at'' is not null', pg_temp.id(p))) $$;
create function pg_temp.pasa(p text, p_status text) returns text language sql as $$
  select pg_temp.como_la_app(format('select public.transition_online_order_status(%L, %L, %s, %L, p_carrier => %L) ->> ''status''', pg_temp.id(p), p_status, pg_temp.version(p), gen_random_uuid(),
    case when p_status = 'shipped' then 'Correo inventado' end)) $$;
create function pg_temp.no_llego(p text, p_key text, p_version bigint default null) returns text language sql as $$
  select pg_temp.como_la_app(format('select r - ''order_id'' - ''order_number'' - ''reserved_until'' from public.online_transfer_not_arrived_v1(%L, %s, %L) r', pg_temp.id(p), coalesce(p_version, pg_temp.version(p)), p_key)) $$;
-- El pedido, su venta, el producto y lo apartado para él.
create function pg_temp.va(p text) returns text language sql as $$
  select concat_ws(' · ', concat_ws(' ', o.status, o.payment_status, coalesce(o.payment_reference, 'sin referencia'), case when o.paid_at is not null then 'con fecha' end, case when o.manual_payment_id is not null then 'con pago' end,
        case when o.payment_confirmation_operation_id is not null then 'con rastro' end, case when o.ready_for_pickup_at is not null then 'listo' end),
      coalesce('venta ' || nullif(concat_ws(' ', i.status, i.paid_amount::integer, i.balance::integer), ''), 'sin venta'),
      'bodega ' || (select stock_quantity from public.products where id = pg_temp.k(11)),
      'apartado ' || (select string_agg(r.state || case when r.state = 'active' and r.expires_at > clock_timestamp() + interval '23 hours' then ' un día' else '' end, ',') from public.online_order_inventory_reservations r where r.order_id = o.id))
    from public.online_orders o left join public.sales_invoices i on i.id = o.sales_invoice_id where o.id = pg_temp.id(p) $$;
create function pg_temp.pagos(p text) returns text language sql as $$
  select concat_ws(' ', count(*) filter (where s.deleted_at is null), 'vigente,', count(*) filter (where s.deleted_at is not null and s.deleted_by = pg_temp.k(9)), 'anulado')
    from public.sales_payments s join public.online_orders o on o.sales_invoice_id = s.invoice_id where o.id = pg_temp.id(p) $$;
-- Cada cuenta con saldo, y si algún asiento no cuadra.
create function pg_temp.libros() returns text language sql as $$
  select concat_ws(' ', coalesce((select string_agg(code || ' ' || saldo, ', ' order by code) from (select l.account_code as code, sum(l.debit_amount - l.credit_amount)::integer as saldo from public.journal_lines l
        join public.journal_entries e on e.id = l.entry_id where l.tenant_id = pg_temp.k(1) and e.status = 'posted' group by 1 having sum(l.debit_amount - l.credit_amount) <> 0) s), 'en cero'),
    case when exists (select 1 from public.journal_lines where tenant_id = pg_temp.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) then 'NO CUADRA' end) $$;
create function pg_temp.correos(p text) returns text language sql as $$
  select string_agg(b.message_kind || ' ' || b.state, ', ' order by b.created_at, b.message_kind) from public.transactional_email_outbox b
   where b.order_id = pg_temp.id(p) and b.message_kind not in ('order_received', 'transfer_stock_confirmed') $$;
create function pg_temp.hoy(p text, p_after interval) returns text language sql as $$
  select max(f.kind) from public.agent_today_transfers_internal(pg_temp.k(1), pg_temp.k(9), clock_timestamp() + p_after) f where f.data #>> '{web,id}' = pg_temp.id(p)::text $$;
-- En qué va, como lo dicen la lista, el chat y el asistente.
create function pg_temp.paso(p text) returns text language sql as $$ select public.online_order_step_internal(o) from public.online_orders o where o.id = pg_temp.id(p) $$;
create function pg_temp.avisos(p text) returns integer language sql as $$
  select count(*)::integer from public.erp_notifications where tenant_id = pg_temp.k(1) and entity_id = pg_temp.id(p) and type = 'online_order_paid' $$;
savepoint limpio;

-- 1. Retiro: ida, vuelta e ida otra vez --------------------------------------------------------------------------------------
select pg_temp.compra('a');
select is(pg_temp.ve('a'), 'true', 'el equipo confirma que está y el cliente recibe la cuenta');
create temp table antes as select pg_temp.va('a') as va, pg_temp.libros() as libros, pg_temp.version('a') as version;
select is((select va || ' · ' || libros from antes), 'confirmed pending sin referencia · venta sent 0 11900 · bodega 1 · apartado active un día · en cero', 'espera su transferencia');
select is(pg_temp.paga('a', 'ERROR-1'), 'pagado', 'se confirma por error');
select is(pg_temp.va('a'), 'ready_for_pickup paid ERROR-1 con fecha con pago con rastro listo · venta paid 11900 0 · bodega 0 · apartado consumed', 'hizo la venta entera');
create temp table vendido as select pg_temp.libros() as libros, pg_temp.avisos('a') as avisos;
select isnt((select libros from vendido), 'en cero', 'con sus asientos');
select is(pg_temp.correos('a'), 'ready_for_pickup pending', 'y el aviso de retiro en la cola');
select is(pg_temp.no_llego('a', 'prueba-1')::jsonb, '{"changed": true, "status": "confirmed", "payment_status": "pending", "sale": "waiting"}', 'no llegó');
select is(pg_temp.va('a') || ' · ' || pg_temp.libros(), (select va || ' · ' || libros from antes), 'queda igual que antes de confirmarla');
select is(pg_temp.pagos('a'), '0 vigente, 1 anulado', 'el pago, anulado con su nombre');
select is(pg_temp.correos('a'), 'ready_for_pickup suppressed', 'y el correo que no salió, no sale');
select is(concat_ws(' ', (select count(*) from public.sales_customer_refunds where tenant_id = pg_temp.k(1)), (select count(*) from public.sales_credit_notes where tenant_id = pg_temp.k(1)),
  (select count(*) from public.online_order_corrections where tenant_id = pg_temp.k(1))), '0 0 0', 'sin devolución ni nota de crédito');
select is(pg_temp.avisos('a'), 0, 'ni el aviso de pagado');
select is(concat_ws(' ', pg_temp.hoy('a', '23 hours'), pg_temp.hoy('a', '25 hours')), 'web_transfer', 'en Hoy vuelve a esperar un día, no más');
select is((select concat_ws(' ', confirmed_at is not null, remind_at is null, clock_at is null) from public.online_transfer_stock where order_id = pg_temp.id('a')), 't t t', 'y al cliente no le escribe nadie solo');
select is((select string_agg(concat_ws(' ', outcome, old_status, new_status, actor_id = pg_temp.k(9)), ', ') from public.inventory_accounting_operations where document_id = pg_temp.id('a') and action = 'payment_not_arrived'),
  'completed paid pending t', 'con su rastro');
select is(pg_temp.no_llego('a', 'prueba-1', (select version from antes))::jsonb, '{"changed": true, "status": "confirmed", "payment_status": "pending", "sale": "waiting", "replay": true}', 'repetir la misma orden contesta lo mismo');
select is(pg_temp.no_llego('a', 'prueba-otra')::jsonb, '{"changed": false, "status": "confirmed", "payment_status": "pending"}', 'y otra persona a la vez no deshace nada más');
select is(pg_temp.va('a') || ' · ' || pg_temp.pagos('a'), (select va from antes) || ' · 0 vigente, 1 anulado', 'todo sigue igual');

select is(pg_temp.paga('a', 'CIERTA-2'), 'pagado', 'cuando llega de verdad, se confirma');
select is(pg_temp.va('a'), 'ready_for_pickup paid CIERTA-2 con fecha con pago con rastro listo · venta paid 11900 0 · bodega 0 · apartado consumed', 'una sola salida');
select is(pg_temp.libros(), (select libros from vendido), 'los mismos libros que la primera vez');
select is(pg_temp.pagos('a'), '1 vigente, 1 anulado', 'un pago vigente');
select is(pg_temp.correos('a'), 'ready_for_pickup suppressed, ready_for_pickup pending', 'y el aviso de retiro sale ahora');
select is(pg_temp.avisos('a'), (select avisos from vendido), 'el equipo se entera igual que la primera vez');
select is(pg_temp.paga('a', 'CIERTA-2') || ' · ' || pg_temp.pagos('a'), 'pagado · 1 vigente, 1 anulado', 'confirmarla dos veces sigue siendo una');
select is(pg_temp.no_llego('a', 'prueba-1')::jsonb ->> 'replay' || ' ' || pg_temp.pagos('a'), 'true 1 vigente, 1 anulado', 'la orden vieja, repetida tarde, no deshace el pago nuevo');
select is(pg_temp.no_llego('a', 'prueba-3')::jsonb ->> 'changed' || ' · ' || pg_temp.va('a') || ' · ' || pg_temp.libros(), 'true · ' || (select va || ' · ' || libros from antes), 'y si tampoco llegó, se dice otra vez');
select is(pg_temp.paga('a', 'CIERTA-3') || ' · ' || pg_temp.pagos('a') || ' · ' || pg_temp.libros(), 'pagado · 1 vigente, 2 anulado · ' || (select libros from vendido), 'y otra vez se confirma');
select is((select count(distinct operation_key)::integer from public.inventory_accounting_operations where document_id = pg_temp.id('a') and action = 'confirm_payment'), 3, 'tres confirmaciones, tres rastros');
rollback to savepoint limpio;

-- 2. El correo ya había salido ------------------------------------------------------------------------------------------------
select pg_temp.compra('b');
select is(pg_temp.ve('b') || ' ' || pg_temp.paga('b', 'ERROR-1'), 'true pagado', 'otro, confirmado por error');
select set_config('app.transactional_email_mutation', 'true', true);
update public.transactional_email_outbox set state = 'delivered' where order_id = pg_temp.id('b') and message_kind = 'ready_for_pickup';
select set_config('app.transactional_email_mutation', '', true);
select is(pg_temp.no_llego('b', 'prueba-1')::jsonb -> 'told', '["ready_for_pickup"]', 'dice que el cliente ya sabe que puede venir');
select is(pg_temp.correos('b'), 'ready_for_pickup delivered', 'lo enviado queda como estaba');
select is(pg_temp.paga('b', 'CIERTA-2') || ' · ' || pg_temp.va('b'), 'pagado · ready_for_pickup paid CIERTA-2 con fecha con pago con rastro listo · venta paid 11900 0 · bodega 0 · apartado consumed', 'y confirmarla después no se atasca en ese correo');
rollback to savepoint limpio;
-- Uno que nadie había mirado en el estante: sigue sin mirar.
select pg_temp.compra('i');
create temp table sin_mirar as select pg_temp.va('i') as va, pg_temp.hoy('i', '0') as hoy;
select is((select hoy from sin_mirar), 'web_stock', 'espera que alguien confirme que está');
select is(pg_temp.paga('i', 'ERROR-1') || ' ' || (pg_temp.no_llego('i', 'prueba-1')::jsonb ->> 'changed'), 'pagado true', 'se confirmó el pago igual, y no llegó');
select is(pg_temp.va('i') || ' ' || pg_temp.hoy('i', '0'), (select va || ' ' || hoy from sin_mirar), 'y vuelve a esperar que alguien lo mire');
rollback to savepoint limpio;

-- 3. Despacho -------------------------------------------------------------------------------------------------------------------
select pg_temp.compra('c');
update public.online_orders set delivery_type = 'shipping' where id = pg_temp.id('c');
select is(pg_temp.paga('c', 'ERROR-1'), 'pagado', 'con despacho');
select is(pg_temp.pasa('c', 'processing'), 'processing', 'ya se estaba preparando');
savepoint preparando;
select is(pg_temp.no_llego('c', 'prueba-1')::jsonb ->> 'status', 'confirmed', 'deja de prepararse');
select is(pg_temp.va('c') || ' · ' || pg_temp.libros(), 'confirmed pending sin referencia · venta sent 0 11900 · bodega 1 · apartado active un día · en cero', 'y el producto vuelve');
rollback to savepoint preparando;
-- Despachado: el producto no volvió.
select is(pg_temp.pasa('c', 'shipped'), 'shipped', 'se despachó');
create temp table despachado as select pg_temp.va('c') as va, pg_temp.libros() as libros;
select is(pg_temp.no_llego('c', 'prueba-1')::jsonb, '{"changed": true, "status": "shipped", "payment_status": "pending", "sale": "owed"}', 'la venta queda por cobrar');
select is(pg_temp.va('c'), 'shipped pending sin referencia · venta confirmed 0 11900 · bodega 0 · apartado consumed', 'y el pedido donde está');
select is(pg_temp.paso('c'), 'Despachado, sin pagar', 'y todos lo dicen');
select is(pg_temp.libros(), (select replace(libros, (regexp_match(libros, '11\d\d 11900'))[1], '1130 11900') from despachado), 'lo que estaba en el banco se debe');
select is(pg_temp.paga('c', 'CIERTA-2'), 'pagado', 'cuando paga, se confirma igual');
select is(replace(pg_temp.va('c'), 'CIERTA-2', 'ERROR-1') || ' · ' || pg_temp.libros(), (select va || ' · ' || libros from despachado), 'sin sacar otra unidad');
select is(pg_temp.pasa('c', 'delivered'), 'delivered', 'y se entrega');
select is(pg_temp.no_llego('c', 'prueba-2')::jsonb, '{"changed": true, "status": "delivered", "payment_status": "pending", "sale": "owed"}', 'entregado, es igual');
select is(pg_temp.va('c') || ' · ' || pg_temp.paso('c'), 'delivered pending sin referencia · venta confirmed 0 11900 · bodega 0 · apartado consumed · Entregado, sin pagar', 'sigue entregado y se debe');
rollback to savepoint limpio;

-- 4. Calzado con el banco ---------------------------------------------------------------------------------------------------------
select pg_temp.compra('d');
select is(pg_temp.paga('d', 'ERROR-1'), 'pagado', 'confirmado');
create temp table cartola as
select public.save_bank_statement_import_v1('no-llego:leer', repeat('c', 64), repeat('d', 64), (select account_id from public.payment_methods where tenant_id = pg_temp.k(1) and code = 'transfer' limit 1),
  '{"source_type":"pdf_text","parser_name":"banco_chile_statement","filename_extension":"pdf"}',
  jsonb_build_array(jsonb_build_object('source_row_id', 'uno', 'ordinal', 1, 'booking_date', now()::date, 'direction', 'credit', 'amount', 11900, 'description', 'Traspaso De: Otra persona',
    'normalized_description', 'traspaso de: otra persona', 'source_page', 1, 'source_line_start', 1, 'source_line_end', 1, 'fingerprint', repeat('1', 64)))) as recibo;
create function pg_temp.movimiento() returns text language sql as $$
  select concat_ws(' ', d.disposition, (select count(*) from public.bank_reconciliation_allocations a where a.row_id = d.row_id)) from public.bank_reconciliation_row_decisions d where d.tenant_id = pg_temp.k(1) $$;
select public.apply_bank_reconciliation_actions_v3(imported.id, imported.revision, 'no-llego:calza', jsonb_build_array(jsonb_build_object('row_id', recibo #>> '{rows,0,row_id}', 'action', 'associate_existing', 'allocations',
    jsonb_build_array(jsonb_build_object('row_id', recibo #>> '{rows,0,row_id}', 'target_kind', 'sales_payment', 'target_id', o.manual_payment_id, 'bank_amount', 11900, 'target_amount', 11900,
      'match_kind', 'direct', 'confidence', 'high', 'provider', 'none', 'instrument', 'unknown')))))
  from cartola, public.bank_statement_imports imported, public.online_orders o where imported.id = (recibo ->> 'import_id')::uuid and o.id = pg_temp.id('d');
select is(pg_temp.movimiento(), 'reconciled 1', 'con el abono de otra persona');
select is(pg_temp.no_llego('d', 'prueba-1')::jsonb ->> 'changed', 'true', 'no era ése');
select is(pg_temp.movimiento(), 'pending 0', 'el movimiento vuelve como pregunta');
select is(pg_temp.va('d') || ' · ' || pg_temp.libros(), 'confirmed pending sin referencia · venta sent 0 11900 · bodega 1 · apartado active un día · en cero', 'y el pedido espera el suyo');
rollback to savepoint limpio;

-- 5. Un pago que después se corrigió --------------------------------------------------------------------------------------------
select pg_temp.compra('e');
select is(pg_temp.paga('e', 'ERROR-1'), 'pagado', 'confirmado');
select public.correct_sales_payment(s.id, s.updated_at, 'no-llego-corrige', s.payment_method_id, s.amount, s.date, s.reference, 'Otra nota', 'Faltaba la nota')
  from public.sales_payments s join public.online_orders o on o.manual_payment_id = s.id where o.id = pg_temp.id('e');
select is(pg_temp.no_llego('e', 'prueba-1')::jsonb ->> 'changed', 'true', 'corregido, también se deshace');
select is(pg_temp.va('e') || ' · ' || pg_temp.pagos('e') || ' · ' || pg_temp.libros(), 'confirmed pending sin referencia · venta sent 0 11900 · bodega 1 · apartado active un día · 0 vigente, 1 anulado · en cero', 'entero');
rollback to savepoint limpio;

-- 6. Se confirmó cuando otro ya se había llevado la última -------------------------------------------------------------------
-- La plata queda en el pedido, sin venta: la hace cuando llega el producto.
select pg_temp.compra('f');
update public.online_order_inventory_reservations set reserved_at = now() - interval '2 hours', expires_at = now() - interval '1 hour' where order_id = pg_temp.id('f');
select public.expire_online_order_inventory_reservations(pg_temp.k(1), 100);
update public.products set inventory_qty = 0, stock_quantity = 0 where id = pg_temp.k(11);
select pg_temp.paga('f', 'ERROR-1');
select is((select payment_status from public.online_orders where id = pg_temp.id('f')), 'paid', 'se confirma igual, y queda pagado');
select is(pg_temp.no_llego('f', 'prueba-1')::jsonb ->> 'changed', 'true', 'no llegó');
select is(pg_temp.va('f') || ' · ' || pg_temp.libros(), 'confirmed pending sin referencia · sin venta · bodega 0 · apartado expired · en cero', 'vuelve a esperar, sin apartar lo que no hay');
select is(pg_temp.paso('f'), 'Esperando transferencia', 'y todos dicen que espera su transferencia');
select is(pg_temp.como_la_app(format('select public.get_online_order_transfer_v1(%L) ->> ''active''', pg_temp.id('f'))), 'false', 'su ficha ofrece confirmar el pago, no mirar el estante');
select pg_temp.paga('f', 'CIERTA-2');
select is((select payment_status || ' ' || payment_reference from public.online_orders where id = pg_temp.id('f')), 'paid CIERTA-2', 'cuando llega, se confirma');
rollback to savepoint limpio;

-- 7. Lo que no pasa por aquí --------------------------------------------------------------------------------------------------------
select pg_temp.compra('g');
select is(pg_temp.paga('g', 'ERROR-1'), 'pagado', 'uno pagado');
create temp table pagado as select pg_temp.va('g') as va, pg_temp.libros() as libros;
savepoint con_pago;
select matches(pg_temp.no_llego('g', 'prueba-1', 1), '^PT409 order_changed El pedido WEB-.* cambió mientras lo mirabas', 'si cambió, se mira de nuevo');
select pg_temp.soy(8);
select matches(pg_temp.no_llego('g', 'prueba-1', 1), '^42501 ', 'otro taller no lo toca');
select pg_temp.soy(7);
select matches(pg_temp.no_llego('g', 'prueba-1', 1), '^42501 ', 'ni quien no confirma pagos');
select pg_temp.soy(9);
select is(pg_temp.no_llego('g', 'corta'), '22023 A valid operation key is required', 'ni una orden sin su llave');
select is(pg_temp.va('g') || ' · ' || pg_temp.libros(), (select va || ' · ' || libros from pagado), 'y no se movió nada');
set local session_replication_role = replica;
update public.online_orders set payment_method = 'mercadopago' where id = pg_temp.id('g');
set local session_replication_role = origin;
select matches(pg_temp.no_llego('g', 'prueba-1'), '^23514 order_is_not_a_transfer El pedido WEB-.* no es por transferencia', 'uno pagado con tarjeta no es una transferencia');
rollback to savepoint con_pago;
set local session_replication_role = replica;
update public.online_orders set refund_amount = 11900 where id = pg_temp.id('g');
set local session_replication_role = origin;
select matches(pg_temp.no_llego('g', 'prueba-1'), '^23514 order_has_a_refund El pedido WEB-.* ya tiene una devolución', 'con plata devuelta, la plata sí entró');
rollback to savepoint limpio;

-- 8. Quién puede llamar qué ---------------------------------------------------------------------------------------------------------
select is(concat_ws(' ', has_function_privilege('authenticated', 'public.online_transfer_not_arrived_v1(uuid,bigint,text)', 'execute'), has_function_privilege('anon', 'public.online_transfer_not_arrived_v1(uuid,bigint,text)', 'execute'),
  has_function_privilege('service_role', 'public.online_transfer_not_arrived_v1(uuid,bigint,text)', 'execute')), 't f f', 'sólo una persona con su cuenta');

select * from finish();
rollback;
