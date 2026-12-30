-- Un trabajo antiguo se puede volver a cobrar (20261231320000).
--   * Con la factura confirmada, lo que tiene que calzar con el trabajo es cuánto se cobra; abierta, sigue teniendo que decir lo mismo.
--   * Si no suman lo mismo, se niega con las dos cifras, y se cobra con la que la persona elige.
--   * Cobrar no vuelve a escribir la venta; si cambia el IVA, el asiento se rehace con el costo que ya tenía.
--   * Las líneas del trabajo se quedan como están, y el stock también.
-- Las antiguas se arman como quedaron: la factura dice menos que el trabajo. Inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('ad130000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{}' else jsonb_build_object('sub', pg_temp.k(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.k(n)::text, ''), true) $$;
select pg_temp.soy();
insert into public.tenants (id, shop_name, timezone) values (pg_temp.k(1), 'Taller inventado', 'America/Santiago'), (pg_temp.k(2), 'Otro taller inventado', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(n), 'authenticated', 'authenticated', 'cobro-antiguo-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[9, 8, 7]) n;
delete from public.user_profiles where user_id in (pg_temp.k(9), pg_temp.k(8), pg_temp.k(7));
insert into public.user_profiles (user_id, tenant_id, role, is_active) values (pg_temp.k(9), pg_temp.k(1), 'admin', true), (pg_temp.k(8), pg_temp.k(2), 'admin', true), (pg_temp.k(7), pg_temp.k(1), 'mechanic', true);
select pg_temp.soy(9);
insert into public.customers (id, tenant_id, name) values (pg_temp.k(10), pg_temp.k(1), 'Cliente inventado');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.k(11), pg_temp.k(1), pg_temp.k(10), 'Marca', 'Modelo');
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_service, track_stock, inventory_qty, stock_quantity) values
  (pg_temp.k(20), pg_temp.k(1), 'Cámara inventada', 'CAM-INV', 5000, 1000, 'product', false, true, 0, 0),
  (pg_temp.k(21), pg_temp.k(1), 'Mantención inventada', 'MAN-INV', 10000, 0, 'service', true, false, 0, 0);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 100, stock_quantity = 100 where id = pg_temp.k(20);
select set_config('app.skip_stock_adjustment_trigger', '', true);
create temp table medio as
select (array_agg(id order by sort_order, id) filter (where code = 'transfer'))[1] as banco, (array_agg(id order by sort_order, id) filter (where code = 'cash'))[1] as efectivo
  from public.payment_methods where tenant_id = pg_temp.k(1) and is_active;
grant select on medio to authenticated;

-- Un trabajo con dos cámaras y una mantención ($20.000), su factura confirmada y pagada en efectivo.
create function pg_temp.trabajo(n integer) returns void language plpgsql as $$
begin
  insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status) values (pg_temp.k(n), pg_temp.k(1), pg_temp.k(10), pg_temp.k(11), 'CA-' || n, 'service', 'service', 'bike', 'PENDIENTE');
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, quantity, unit_price, item_type, system_key, intervention_type, location_key) values
    (pg_temp.k(n + 1), pg_temp.k(1), pg_temp.k(n), pg_temp.k(20), null, 'Cámara inventada', 2, 5000, 'product', 'wheels', 'replacement', 'front'),
    (pg_temp.k(n + 2), pg_temp.k(1), pg_temp.k(n), null, pg_temp.k(21), 'Mantención inventada', 1, 10000, 'service', null, null, 'none');
  if (select invoice_id from public.mechanic_jobs where id = pg_temp.k(n)) is null then perform public.create_billable_invoice_from_mechanic_job(pg_temp.k(n)); end if;
  update public.sales_invoices set status = 'confirmed' where id = (select invoice_id from public.mechanic_jobs where id = pg_temp.k(n));
end $$;
create function pg_temp.venta(n integer) returns uuid language sql stable as $$ select invoice_id from public.mechanic_jobs where id = pg_temp.k(n) $$;
-- Y como quedaron las de antes: sin el código, con otro nombre y sin decir que la cámara es un producto.
create function pg_temp.envejece(n integer) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  update public.sales_invoices set items = jsonb_build_array(
      jsonb_build_object('product_id', pg_temp.k(20), 'product_name', 'Camara', 'quantity', 2, 'unit_price', 5000, 'is_catalog_product', false),
      jsonb_build_object('product_id', pg_temp.k(21), 'product_name', 'Mantencion', 'quantity', 1, 'unit_price', 10000, 'is_service', true))
   where id = pg_temp.venta(n);
  set local session_replication_role = origin;
end $$;
create function pg_temp.dice(p_sql text) returns text language plpgsql as $$
declare v_code text; v_hint text; v_message text;
begin
  set local role authenticated;
  execute p_sql;
  reset role;
  return 'bien';
exception when others then
  get stacked diagnostics v_code = returned_sqlstate, v_hint = pg_exception_hint, v_message = message_text;
  reset role;
  return concat_ws(' ', v_code, nullif(v_hint, ''), v_message);
end $$;
create function pg_temp.cobra(n integer, p_key text, p_amount numeric, p_method text default 'efectivo', p_tax text default 'no_tax') returns text language sql as $$
  select pg_temp.dice(format('select public.register_sales_payment_with_invoice_tax(%L, %L, %L, %s, %L, null, null, %L)', pg_temp.venta(n),
    case p_method when 'banco' then medio.banco else medio.efectivo end, p_key, p_amount, now() - interval '1 day', p_tax)) from medio $$;
create function pg_temp.elige(n integer, p_key text, p_amount numeric, p_from text, p_seen_invoice numeric, p_seen_job numeric) returns text language sql as $$
  select pg_temp.dice(format('select public.charge_job_invoice_v1(%L, %L, %L, %s, %L, null, null, %L, %L, %s, %s)', pg_temp.venta(n), medio.efectivo, p_key, p_amount,
    '2026-12-01 15:00+00', 'no_tax', p_from, p_seen_invoice, p_seen_job)) from medio $$;
create function pg_temp.deshace(n integer) returns text language sql as $$
  select pg_temp.dice(format('delete from public.sales_payments where invoice_id = %L and deleted_at is null', pg_temp.venta(n))) $$;
create function pg_temp.saldo(n integer) returns text language sql as $$
  select concat_ws(' ', status, total::integer, paid_amount::integer, balance::integer) from public.sales_invoices where id = pg_temp.venta(n) $$;
create function pg_temp.lineas(n integer) returns text language sql as $$
  select md5(string_agg((to_jsonb(line) - 'updated_at')::text, '|' order by line.id)) from public.mechanic_job_items line where line.job_id = pg_temp.k(n) $$;
-- El asiento de la venta, por cuenta, y si es el mismo de antes o uno nuevo.
create function pg_temp.asiento(n integer) returns text language sql as $$
  select string_agg(concat_ws(' ', line.account_code, (line.debit_amount - line.credit_amount)::integer), ', ' order by line.account_code) from public.sales_invoices invoice
    join public.journal_entries entry on entry.tenant_id = invoice.tenant_id and entry.source_module = 'sales_invoices' and entry.source_reference = invoice.invoice_number
    join public.journal_lines line on line.entry_id = entry.id where invoice.id = pg_temp.venta(n) $$;
create function pg_temp.asiento_id(n integer) returns uuid language sql as $$
  select entry.id from public.sales_invoices invoice join public.journal_entries entry on entry.tenant_id = invoice.tenant_id and entry.source_module = 'sales_invoices' and entry.source_reference = invoice.invoice_number where invoice.id = pg_temp.venta(n) $$;
create function pg_temp.bodega() returns text language sql as $$
  select concat_ws(' ', (select stock_quantity from public.products where id = pg_temp.k(20)), (select count(*) from public.stock_movements where product_id = pg_temp.k(20) and reference like 'sales_invoice:%')) $$;
create function pg_temp.libros() returns text language sql as $$
  select case when exists (select 1 from public.journal_lines where tenant_id = pg_temp.k(1) group by entry_id having sum(debit_amount) <> sum(credit_amount)) then 'NO CUADRA' else 'cuadra' end $$;

select pg_temp.trabajo(100);
select is(pg_temp.saldo(100) || ' · ' || pg_temp.asiento(100) || ' · ' || pg_temp.bodega(), 'confirmed 20000 0 20000 · 1105 -2000, 1130 20000, 4100 -20000, 5100 2000 · 98 1', 'un trabajo con su factura confirmada');
savepoint limpio;

-- 1. Uno antiguo, por la misma plata ------------------------------------------------------------------------------------------
select pg_temp.envejece(100);
select isnt(public.workshop_job_commercial_snapshot(pg_temp.k(100)), public.workshop_invoice_commercial_snapshot(pg_temp.venta(100)), 'su factura dice menos que el trabajo');
create temp table antes as select pg_temp.lineas(100) as lineas, pg_temp.asiento_id(100) as asiento, pg_temp.bodega() as bodega;
savepoint antiguo;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'job_charge_exact', 'on');
select is(pg_temp.cobra(100, 'exacto', 20000), '40001 El trabajo cambió mientras se preparaba el pago. Guarda o recarga el trabajo y vuelve a cobrar; no se registró ningún pago.', 'con el ajuste, como antes: no se cobra');
rollback to savepoint antiguo;
select is(pg_temp.cobra(100, 'primero', 20000), 'bien', 'se cobra');
select is(pg_temp.saldo(100), 'paid 20000 20000 0', 'y queda pagada');
select is(pg_temp.deshace(100) || ' ' || pg_temp.saldo(100), 'bien confirmed 20000 0 20000', 'se deshace el pago');
select is(pg_temp.cobra(100, 'segundo', 20000), 'bien', 'y se vuelve a cobrar');
select is(pg_temp.saldo(100), 'paid 20000 20000 0', 'una sola vez');
select is(pg_temp.lineas(100), (select lineas from antes), 'el trabajo conserva sus líneas: producto, sistema y lado');
select is(pg_temp.asiento_id(100), (select asiento from antes), 'el asiento de la venta es el mismo: cobrar no lo vuelve a escribir');
select is(pg_temp.bodega(), (select bodega from antes), 'y de la bodega no se movió nada');
select is((select concat_ws(' ', is_invoiced, is_paid, total_cost::integer) from public.mechanic_jobs where id = pg_temp.k(100)), 't t 20000', 'el trabajo queda pagado');

-- Con otro medio, que lleva IVA. El costo de hoy es otro: la venta conserva el suyo.
select is(pg_temp.deshace(100), 'bien', 'se deshace otra vez');
update public.products set cost = 3000 where id = pg_temp.k(20);
update public.product_cost_ledger set unit_cost = 3000 where tenant_id = pg_temp.k(1) and product_id = pg_temp.k(20);
select is(pg_temp.cobra(100, 'con-iva', 20000, 'banco', 'tax_included'), 'bien', 'se cobra por otro medio, con IVA');
select is(pg_temp.asiento(100), '1105 -2000, 1130 20000, 2150 -3193, 4100 -16807, 5100 2000', 'el asiento separa el IVA y conserva su costo');
select is(pg_temp.lineas(100) || ' ' || pg_temp.bodega(), (select lineas || ' ' || bodega from antes), 'las líneas del trabajo y la bodega siguen igual');
select is(pg_temp.libros(), 'cuadra', 'y los libros cuadran');
-- Volver atrás la venta tampoco le cambia las líneas al trabajo.
select is(pg_temp.deshace(100), 'bien', 'sin su pago');
update public.sales_invoices set status = 'draft' where id = pg_temp.venta(100);
select is(pg_temp.lineas(100) || ' ' || coalesce(pg_temp.asiento(100), 'sin asiento'), (select lineas from antes) || ' sin asiento', 'vuelve a borrador y el trabajo conserva las suyas');
rollback to savepoint limpio;

-- 2. Menos de un peso no es otra plata ------------------------------------------------------------------------------------------
select pg_temp.envejece(100);
set local session_replication_role = replica;
update public.mechanic_job_items set unit_price = 3333.30, quantity = 3, total_price = 9999.90 where id = pg_temp.k(101);
set local session_replication_role = origin;
select is(public.job_invoice_difference_internal(pg_temp.k(1), pg_temp.venta(100)), null, '$19.999,90 y $20.000 son lo mismo');
select is(pg_temp.cobra(100, 'redondeo', 20000), 'bien', 'y se cobra');
rollback to savepoint limpio;

-- 3. La factura no restó un descuento del trabajo -----------------------------------------------------------------------------------
select pg_temp.envejece(100);
set local session_replication_role = replica;
update public.mechanic_jobs set discount_amount = 2000 where id = pg_temp.k(100);
update public.sales_invoices set discount_amount = 2000 where id = pg_temp.venta(100);
set local session_replication_role = origin;
create temp table con_descuento as select pg_temp.lineas(100) as lineas, pg_temp.asiento_id(100) as asiento, pg_temp.bodega() as bodega;
select is(pg_temp.cobra(100, 'descuento', 20000), '23514 job_invoice_differs La factura ' || (select invoice_number from public.sales_invoices where id = pg_temp.venta(100)) || ' suma $20.000 y el trabajo CA-100, $18.000. No se registró ningún pago: al cobrar desde la factura se elige cuál vale.', 'dice las dos cifras y no cobra');
select is((select concat_ws(' ', fact->>'invoice_total', fact->>'job_total', fact->>'paid', fact->>'can_update') from public.job_invoice_difference_internal(pg_temp.k(1), pg_temp.venta(100)) fact), '20000 18000 0 true', 'el detalle dice que se puede poner al día');
select is(pg_temp.saldo(100), 'confirmed 20000 0 20000', 'la factura sigue igual');
savepoint descuento;
select is(pg_temp.elige(100, 'como-factura', 20000, 'invoice', 20000, 18000), 'bien', 'se cobra lo que dice la factura');
select is(pg_temp.saldo(100) || ' ' || pg_temp.asiento(100), 'paid 20000 20000 0 1105 -2000, 1130 20000, 4100 -20000, 5100 2000', 'queda pagada y su asiento no cambia');
select is(pg_temp.asiento_id(100)::text || pg_temp.lineas(100) || pg_temp.bodega(), (select asiento::text || lineas || bodega from con_descuento), 'ni el trabajo ni la bodega');
select is(pg_temp.elige(100, 'como-factura', 20000, 'invoice', 20000, 18000), 'bien', 'repetir la misma llave');
select is((select concat_ws(' ', count(*), sum(amount)::integer) from public.sales_payments where invoice_id = pg_temp.venta(100)), '1 20000', 'no cobra dos veces');
rollback to savepoint descuento;
select is(pg_temp.elige(100, 'al-dia', 18000, 'job', 20000, 18000), 'bien', 'o se pone al día y se cobra lo del trabajo');
select is(pg_temp.saldo(100) || ' ' || pg_temp.asiento(100), 'paid 18000 18000 0 1105 -2000, 1130 18000, 4100 -18000, 5100 2000', 'la venta y su asiento dicen $18.000, con el mismo costo');
select is(pg_temp.lineas(100) || pg_temp.bodega() || pg_temp.libros(), (select lineas || bodega from con_descuento) || 'cuadra', 'las líneas y la bodega, igual; los libros cuadran');
select is(pg_temp.elige(100, 'al-dia', 18000, 'job', 20000, 18000), 'bien', 'repetir la misma llave');
select is((select concat_ws(' ', count(*), sum(amount)::integer) from public.sales_payments where invoice_id = pg_temp.venta(100)), '1 18000', 'no cobra dos veces');
select is(pg_temp.elige(100, 'al-dia', 17000, 'job', 20000, 18000), '23000 La clave idempotente ya fue usada con otro contenido de pago.', 'ni acepta otro monto con esa llave');
rollback to savepoint descuento;
select is(pg_temp.elige(100, 'parte', 5000, 'job', 20000, 18000) || ' ' || pg_temp.saldo(100), 'bien confirmed 18000 5000 13000', 'también se cobra una parte');
select is(pg_temp.cobra(100, 'resto', 13000) || ' ' || pg_temp.saldo(100), 'bien paid 18000 18000 0', 'y el resto ya calza solo');
rollback to savepoint descuento;
select alike(pg_temp.elige(100, 'visto', 20000, 'invoice', 20000, 19000), '23514 job_invoice_differs %$20.000%$18.000. Cambiaron mientras se cobraba; no se registró ningún pago.', 'si la persona vio otras cifras, se le muestran las de ahora');
select alike(pg_temp.elige(100, 'mas', 20000, 'job', 20000, 18000), '% El pago excede el saldo pendiente de la factura de venta.', 'no se cobra más que lo que queda');
select is(pg_temp.saldo(100), 'confirmed 20000 0 20000', 'y la factura queda como estaba');
select is(pg_temp.elige(100, 'nada', 20000, 'otra', 20000, 18000), '22023 Falta decir con qué total se cobra.', 'hay que elegir');
select pg_temp.soy(8);
select is(pg_temp.elige(100, 'ajeno', 20000, 'invoice', 20000, 18000), '42501 Factura no encontrada para el tenant activo.', 'otro taller no la cobra');
select pg_temp.soy(7);
select alike(pg_temp.elige(100, 'mecanico', 20000, 'invoice', 20000, 18000), '42501 %', 'ni quien no cobra');
select pg_temp.soy(9);
rollback to savepoint limpio;

-- 4. Con otras líneas se corrige en la factura --------------------------------------------------------------------------------------
select pg_temp.envejece(100);
set local session_replication_role = replica;
update public.mechanic_job_items set quantity = 3, total_price = 15000 where id = pg_temp.k(101);
set local session_replication_role = origin;
select alike(pg_temp.elige(100, 'editor', 25000, 'job', 20000, 25000), '23514 job_invoice_needs_editor La factura % se corrige en su editor%', 'poner al día otras cantidades movería stock: se corrige allá');
select is(pg_temp.elige(100, 'editor-factura', 20000, 'invoice', 20000, 25000) || ' ' || pg_temp.saldo(100), 'bien paid 20000 20000 0', 'pero se cobra lo que dice la factura');
select is((select quantity::integer from public.mechanic_job_items where id = pg_temp.k(101)), 3, 'y el trabajo sigue diciendo lo suyo');
rollback to savepoint limpio;

-- 5. Abierta, la factura sigue teniendo que decir lo mismo que el trabajo --------------------------------------------------------------
update public.sales_invoices set status = 'draft' where id = pg_temp.venta(100);
select pg_temp.envejece(100);
select alike(pg_temp.cobra(100, 'abierta', 20000), '40001 El trabajo cambió mientras se preparaba el pago.%', 'guardar el trabajo la pone al día, y eso se pide');
rollback to savepoint limpio;

-- 6. Una de hoy: cambiar una línea en la factura sigue llegando al trabajo ---------------------------------------------------------------
update public.sales_invoices set items = jsonb_set(jsonb_set(items, '{0,quantity}', '3'), '{0,line_total}', case when items->0->>'product_id' = pg_temp.k(20)::text then '15000'::jsonb else '30000'::jsonb end),
  total = case when items->0->>'product_id' = pg_temp.k(20)::text then 25000 else 40000 end where id = pg_temp.venta(100);
select is((select max(quantity)::integer from public.mechanic_job_items where job_id = pg_temp.k(100)), 3, 'la factura cambia una línea y el trabajo la recibe');
select is(pg_temp.libros(), 'cuadra', 'los libros cuadran');

select ok(not has_function_privilege('anon', 'public.charge_job_invoice_v1(uuid,uuid,text,numeric,timestamptz,text,text,text,text,numeric,numeric)', 'execute')
  and has_function_privilege('authenticated', 'public.charge_job_invoice_v1(uuid,uuid,text,numeric,timestamptz,text,text,text,text,numeric,numeric)', 'execute')
  and not has_function_privilege('authenticated', 'public.job_invoice_difference_internal(uuid,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.job_charge_exact_internal(uuid)', 'execute'), 'sólo se llama el comando');
select * from finish();
rollback;
