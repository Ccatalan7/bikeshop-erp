-- Una transferencia web que se confirmó y no llegó (R-314).
--
-- Confirmar la transferencia de un pedido web hace la venta: descuenta el producto, escribe sus asientos, deja el pedido pagado
-- —y listo, si es con retiro— y le avisa al cliente. Si fue un error, no había vuelta: la venta se negaba a soltar ese pago
-- («se corrige en el pedido») y el pedido sólo ofrecía «Gestionar devolución», que anota plata devuelta que nunca entró. No ha
-- pasado ninguna vez, y las transferencias web están encendidas desde el 23 de diciembre.
--
-- `online_transfer_not_arrived_v1` deshace lo mismo que hizo la confirmación, en una operación y con su rastro:
--   * El pedido vuelve a esperar su pago, con la referencia que tenía antes, y deja de estar listo para retiro.
--   * El pago queda anulado, con quién y cuándo, y sus asientos salen del libro. Si estaba calzado con el banco, ese movimiento
--     vuelve como pregunta. No hay asiento de devolución: no se devolvió nada.
--   * La venta vuelve a «enviada»: el producto regresa a la bodega y queda apartado otra vez, con el plazo de siempre.
--   * Si el pedido ya se despachó o se entregó, el producto no volvió: la venta queda por cobrar, y el pedido donde está.
--   * Si esperaba algo por encargo, lo que nadie mandó al proveedor deja de pedirse: nadie compra para un pedido sin pagar.
--   * El correo que no ha salido no sale. Lo que el cliente ya recibió se dice, y nadie le escribe solo: tampoco el recordatorio.
--
-- Volver a confirmarla es otra confirmación. El pago y el rastro llevaban una llave fija por pedido, y la segunda chocaba.
--
-- Un pedido con devolución, nota de crédito o corrección en curso no pasa por aquí: ahí la plata sí entró.
--
-- Contrato: docs/runbooks/ONLINE_ORDER_OPERATIONS.md, «Se confirmó y la plata no llegó».
-- Prueba: supabase/tests/a_transfer_that_did_not_arrive.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231321000_a_transfer_that_did_not_arrive.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- La primera confirmación conserva su llave de siempre; las que siguen a un «no llegó» llevan su número.
select pg_temp.patch_function('public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_before jsonb;
begin
$old$,
$new$  v_before jsonb;
  v_key text;
begin
$new$),
  jsonb_build_array(
$old$  v_before := jsonb_build_object(
    'order', to_jsonb(v_order),
$old$,
$new$  v_key := 'online_order_manual_payment:' || p_order_id::text || coalesce((
    select ':' || count(*) from public.inventory_accounting_operations seen
     where seen.tenant_id = v_tenant_id and seen.document_type = 'online_order' and seen.document_id = p_order_id
       and seen.action = 'confirm_payment'
    having count(*) > 0), '');
  v_before := jsonb_build_object(
    'order', to_jsonb(v_order),
$new$),
  jsonb_build_array(
$old$    'online_order_manual_payment:' || p_order_id::text,
    case when p_receipt is null then 'online_sale_manual_payment' else 'online_sale_transfer_receipt' end,
    'confirm_payment',
$old$,
$new$    v_key,
    case when p_receipt is null then 'online_sale_manual_payment' else 'online_sale_transfer_receipt' end,
    'confirm_payment',
$new$),
  jsonb_build_array(
$old$    perform set_config('app.inventory_idempotency_key', 'online_order_manual_payment:' || p_order_id::text, true);
    update public.sales_invoices
$old$,
$new$    perform set_config('app.inventory_idempotency_key', v_key, true);
    update public.sales_invoices
$new$),
  jsonb_build_array(
$old$             || ':update:online_order_manual_payment:' || p_order_id::text
$old$,
$new$             || ':update:' || v_key
$new$),
  jsonb_build_array(
$old$  perform set_config('app.inventory_idempotency_key', 'online_order_manual_payment:' || p_order_id::text, true);
  insert into public.sales_payments(
$old$,
$new$  perform set_config('app.inventory_idempotency_key', v_key, true);
  insert into public.sales_payments(
$new$),
  jsonb_build_array(
$old$    'online_order_manual_payment:' || p_order_id::text,
    v_invoice.total, p_payment_date, v_reference,
$old$,
$new$    v_key,
    v_invoice.total, p_payment_date, v_reference,
$new$),
  jsonb_build_array(
$old$           || ':insert:online_order_manual_payment:' || p_order_id::text
$old$,
$new$           || ':insert:' || v_key
$new$)));

-- Lo que la venta tiene afuera son sus salidas menos lo que volvió, como ya lo cuenta el taller. Sumaba sólo las salidas, y la
-- segunda confirmación encontraba dos unidades donde había una.
select pg_temp.patch_function('public.finalize_online_inventory_reservations_for_invoice(uuid,uuid,uuid,boolean)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    select coalesce(-sum(movement.quantity), 0)::integer,
           coalesce(array_agg(movement.id order by movement.id), array[]::uuid[])
$old$,
$new$    select greatest(coalesce(-sum(movement.quantity), 0), 0)::integer,
           coalesce(array_agg(movement.id order by movement.id) filter (where movement.quantity < 0), array[]::uuid[])
$new$),
  jsonb_build_array(
$old$       and movement.reference = 'sales_invoice:' || p_invoice_id::text
       and movement.quantity < 0;
$old$,
$new$       and movement.reference = 'sales_invoice:' || p_invoice_id::text;
$new$)));

-- Uno que salió y no se pagó no está cerrado: lo dicen igual la lista, el chat y el asistente.
select pg_temp.patch_function('public.online_order_step_internal(public.online_orders)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    when o.status = 'delivered' then 'Entregado'
    when o.status = 'shipped' then 'Despachado'
$old$,
$new$    when o.status = 'delivered' then case o.payment_status when 'pending' then 'Entregado, sin pagar' else 'Entregado' end
    when o.status = 'shipped' then case o.payment_status when 'pending' then 'Despachado, sin pagar' else 'Despachado' end
$new$)));

create function public.online_transfer_not_arrived_v1(p_order_id uuid, p_expected_version bigint, p_operation_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  t uuid := public.user_tenant_id();
  v_key text := 'online_transfer_not_arrived:' || btrim(coalesce(p_operation_key, ''));
  o public.online_orders;
  v_seen public.inventory_accounting_operations;
  v_confirmation public.inventory_accounting_operations;
  v_payment uuid;
  v_paid uuid[] := '{}';
  v_reservation public.online_order_inventory_reservations;
  v_operation uuid;
  v_gone boolean;
  v_stays boolean;
  v_told text[];
  v_result jsonb;
begin
  -- Quien confirma un pago es quien puede decir que no llegó.
  perform public.require_accounting_internal();
  if auth.uid() is null or t is null then raise insufficient_privilege; end if;
  if length(v_key) not between 36 and 160 then
    raise exception 'A valid operation key is required' using errcode = '22023';
  end if;

  -- El banco primero, como quien aprueba una transferencia web.
  perform public.bank_lock_internal(t);
  select * into o from public.online_orders where tenant_id = t and id = p_order_id for update;
  if not found then
    raise exception 'Order not found or access denied: %', p_order_id using errcode = 'insufficient_privilege';
  end if;

  select * into v_seen from public.inventory_accounting_operations where tenant_id = t and operation_key = v_key;
  if found then
    if v_seen.document_id is distinct from o.id then
      raise exception 'Operation key already belongs to another order' using errcode = '23505';
    end if;
    return (v_seen.context->'result') || '{"replay": true}'::jsonb;
  end if;

  if lower(coalesce(o.payment_method, '')) not in ('transfer', 'transferencia', 'bank_transfer') then
    raise exception 'El pedido % no es por transferencia.', o.order_number using errcode = 'check_violation', hint = 'order_is_not_a_transfer';
  end if;
  if o.payment_status = 'pending' and o.status <> 'cancelled' then
    -- Otra persona ya lo dijo: no hay nada que deshacer.
    return jsonb_build_object('changed', false, 'order_id', o.id, 'order_number', o.order_number, 'status', o.status, 'payment_status', o.payment_status);
  end if;
  if o.payment_status <> 'paid' or o.status = 'cancelled' or coalesce(o.refund_amount, 0) > 0
     or exists (select 1 from public.online_order_corrections correction
                 where correction.tenant_id = t and correction.order_id = o.id and correction.processing_state <> 'rejected')
     or exists (select 1 from public.sales_credit_notes note
                 where note.tenant_id = t and note.sales_invoice_id = o.sales_invoice_id and note.status = 'posted')
     or exists (select 1 from public.sales_customer_refunds refund
                 where refund.tenant_id = t and refund.sales_invoice_id = o.sales_invoice_id and refund.status = 'posted') then
    raise exception 'El pedido % ya tiene una devolución o está anulado: su plata sí entró.', o.order_number
      using errcode = 'check_violation', hint = 'order_has_a_refund';
  end if;
  if o.version is distinct from p_expected_version then
    raise exception 'El pedido % cambió mientras lo mirabas. Vuelve a abrirlo.', o.order_number using errcode = '40001', hint = 'order_changed';
  end if;

  v_gone := o.status in ('shipped', 'delivered');
  select * into v_confirmation from public.inventory_accounting_operations
   where tenant_id = t and id = o.payment_confirmation_operation_id;

  insert into public.inventory_accounting_operations (tenant_id, operation_key, source_channel, action, document_type, document_id,
    actor_id, executor, old_status, new_status, before_snapshot, context)
  values (t, v_key, 'online_sale_manual_payment', 'payment_not_arrived', 'online_order', o.id, auth.uid(), 'database_rpc', 'paid', 'pending',
    jsonb_build_object('order', to_jsonb(o)),
    jsonb_build_object('invoice_id', o.sales_invoice_id, 'payment_id', o.manual_payment_id, 'transaction_id', txid_current()::text))
  returning id into v_operation;
  perform public.append_inventory_accounting_checkpoint(v_operation, 'accepted', 'started', 'online_order', o.id,
    jsonb_build_object('action', 'payment_not_arrived', 'invoice_id', o.sales_invoice_id));
  perform public.append_inventory_accounting_checkpoint(v_operation, 'source_snapshotted', 'completed', 'online_order', o.id,
    jsonb_build_object('order', to_jsonb(o)));

  -- Lo que el cliente alcanzó a recibir desde que se confirmó. Lo que sigue en cola no sale.
  select array_agg(distinct mail.message_kind order by mail.message_kind) into v_told
    from public.transactional_email_outbox mail
   where mail.tenant_id = t and mail.order_id = o.id
     and mail.message_kind in ('payment_confirmed', 'processing', 'ready_for_pickup', 'shipped', 'delivered')
     and mail.state in ('leased', 'rendered', 'submitted', 'delivery_delayed', 'delivered')
     and mail.created_at >= coalesce(v_confirmation.created_at, o.paid_at, o.created_at);
  perform set_config('app.transactional_email_mutation', 'true', true);
  update public.transactional_email_outbox mail
     set state = 'suppressed', suppression_reason = 'transfer_not_arrived'
   where mail.tenant_id = t and mail.order_id = o.id and mail.state = 'pending'
     and mail.message_kind in ('payment_confirmed', 'processing', 'ready_for_pickup');
  perform set_config('app.transactional_email_mutation', '', true);

  select coalesce(array_agg(payment.id order by payment.id), '{}') into v_paid
    from public.sales_payments payment
    join public.payment_methods method on method.tenant_id = t and method.id = payment.payment_method_id
   where payment.tenant_id = t and payment.invoice_id = o.sales_invoice_id and payment.deleted_at is null
     -- El que alguien confirmó, aunque después se haya corregido; si la venta nació ya pagada, el de la transferencia.
     and (payment.id = o.manual_payment_id
          or (o.manual_payment_id is null and lower(method.code) in ('transfer', 'transferencia', 'bank_transfer')));

  -- 1. El pedido, antes que el pago: mientras diga que ese pago es suyo, nadie lo suelta.
  update public.online_orders orders
     set payment_status = 'pending', paid_at = null, manual_payment_id = null, payment_confirmation_operation_id = null,
         payment_reference = v_confirmation.before_snapshot->'order'->>'payment_reference',
         status = case when v_gone or orders.status = 'pending' then orders.status else 'confirmed' end,
         ready_for_pickup_at = case when v_gone then orders.ready_for_pickup_at end
   where orders.tenant_id = t and orders.id = o.id
  returning * into o;

  -- 2. El pago queda anulado con su historia; sus asientos salen y el banco vuelve a preguntar.
  perform set_config('app.inventory_idempotency_key', v_key, true);
  foreach v_payment in array v_paid
  loop
    perform set_config('app.sales_payment_undone', v_payment::text, true);
    update public.sales_payments payment
       set deleted_at = clock_timestamp(), deleted_by = auth.uid()
     where payment.tenant_id = t and payment.id = v_payment;
    perform set_config('app.sales_payment_undone', '', true);
  end loop;

  -- 3. La venta vuelve a «enviada». Con el producto en manos del cliente, o con otro pago adentro, sigue en pie y debe.
  v_stays := v_gone or exists (select 1 from public.sales_payments payment
                                where payment.tenant_id = t and payment.invoice_id = o.sales_invoice_id and payment.deleted_at is null);
  if o.sales_invoice_id is not null and not v_stays then
    update public.sales_invoices invoice
       set status = 'sent', updated_at = clock_timestamp()
     where invoice.tenant_id = t and invoice.id = o.sales_invoice_id
       and not public.sales_invoice_is_unposted(invoice.status);
    -- Lo que la venta consumió vuelve a estar libre…
    for v_reservation in
      update public.online_order_inventory_reservations reservation
         set state = 'released', released_at = clock_timestamp(), release_reason = 'transfer_not_arrived',
             version = reservation.version + 1, updated_at = clock_timestamp()
       where reservation.tenant_id = t and reservation.order_id = o.id and reservation.state = 'consumed'
      returning reservation.*
    loop
      perform public.append_online_inventory_reservation_event(v_reservation, 'released', 'consumed', 'released', 'transfer_not_arrived',
        'reservation-not-arrived:' || v_reservation.id || ':' || v_reservation.cycle,
        jsonb_build_object('reason', 'transfer_not_arrived', 'sales_invoice_id', o.sales_invoice_id));
    end loop;
  end if;

  -- …y queda apartado para él otra vez, con el plazo de siempre. Si no alcanza, la ficha lo dice.
  if not v_gone then
    begin
      perform public.online_transfer_reserve_internal(o);
    exception when check_violation then
      null;
    end;
    -- La espera parte de nuevo. Sin recordatorio: a este cliente le escribe una persona.
    update public.online_transfer_stock stock
       set confirmed_at = clock_timestamp(), remind_at = null, clock_at = null
     where stock.tenant_id = t and stock.order_id = o.id and stock.confirmed_at is not null;
  end if;

  -- 4. Un comprobante que la cartola había cerrado vuelve a revisión.
  update public.online_transfer_receipts receipt
     set state = 'review', reason = 'Se marcó que la transferencia no llegó', payment_id = null, waiting_bank = false, due = false
   where receipt.tenant_id = t and receipt.order_id = o.id and receipt.state = 'paid';

  -- 5. Por encargo: lo que no se ha mandado al proveedor deja de pedirse, y se arma de nuevo cuando pague.
  if public.customer_quote_order_waiting_internal(o.id) then
    perform public.supplier_open_order_release_order_internal(o.id);
    with alone as (
      delete from public.customer_quote_purchase_orders link
       using public.purchase_invoices draft
       where link.tenant_id = t and link.online_order_id = o.id
         and draft.tenant_id = t and draft.id = link.purchase_invoice_id and draft.status = 'draft'
      returning draft.id
    )
    update public.purchase_invoices draft set status = 'cancelled', updated_at = clock_timestamp()
      from alone where draft.tenant_id = t and draft.id = alone.id;
  end if;

  -- 6. Los avisos que decían que estaba pagado se van: el próximo pago tiene que poder avisar.
  delete from public.erp_notifications notice
   where notice.tenant_id = t and notice.entity_type = 'online_order' and notice.entity_id = o.id
     and notice.type in ('online_order_paid', 'customer_quote_order_to_purchase', 'customer_quote_order_attention');

  select * into o from public.online_orders where tenant_id = t and id = p_order_id;
  v_result := jsonb_strip_nulls(jsonb_build_object('changed', true, 'order_id', o.id, 'order_number', o.order_number, 'status', o.status,
    'payment_status', o.payment_status, 'sale', case when o.sales_invoice_id is not null then case when v_stays then 'owed' else 'waiting' end end,
    'reserved_until', case when not v_gone then public.online_transfer_until_internal(t, o.id) end, 'told', to_jsonb(v_told)));

  perform public.append_inventory_accounting_checkpoint(v_operation, 'inventory_applied', 'completed', 'sales_invoice', o.sales_invoice_id,
    jsonb_build_object('stock_owner', 'sales_invoice', 'sale_stays', v_stays));
  perform public.append_inventory_accounting_checkpoint(v_operation, 'journal_reversed', 'completed', 'sales_payment', v_paid[1],
    jsonb_build_object('payments', to_jsonb(v_paid), 'refund_recorded', false));
  update public.inventory_accounting_operations operation
     set after_snapshot = jsonb_build_object('order', to_jsonb(o)), context = operation.context || jsonb_build_object('result', v_result)
   where operation.tenant_id = t and operation.id = v_operation;
  perform public.complete_inventory_accounting_operation(v_operation, t, v_result);
  perform set_config('app.inventory_idempotency_key', '', true);
  return v_result;
end;
$$;

comment on function public.online_transfer_not_arrived_v1(uuid, bigint, text) is
  'La transferencia de un pedido web se confirmó y no llegó: deshace esa confirmación y el pedido vuelve a esperar su pago (20261231321000).';

revoke all on function public.online_transfer_not_arrived_v1(uuid, bigint, text) from public, anon, authenticated, service_role;
grant execute on function public.online_transfer_not_arrived_v1(uuid, bigint, text) to authenticated;

notify pgrst, 'reload schema';
commit;
