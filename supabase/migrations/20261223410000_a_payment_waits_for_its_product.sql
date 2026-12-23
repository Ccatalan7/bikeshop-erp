-- La plata de una transferencia llegó y la unidad no está: se contó y no había, o
-- venció lo apartado y se vendió en el mesón. «Confirmar transferencia» se
-- rechazaba en inglés y el pago no quedaba en ninguna parte (R-161). Ahora queda
-- en el pedido, y la línea que falta espera como lo que se vende a pedido: la
-- venta sale sola cuando llega, y mientras tanto se puede devolver.
--
-- Va sin proveedor: con uno, el pedido de compra se arma y puede salir solo, y
-- traerlo o devolver la plata lo decide una persona.
begin;
set local lock_timeout = '5s';

-- Dice si falta algo y, si falta, deja el pedido esperándolo. La venta que nació
-- con la compra todavía no movió stock ni asientos: se anula, y la de verdad se
-- emite con la entrega.
create function public.online_transfer_wait_for_stock_internal(o public.online_orders) returns boolean
language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  missing jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended('online_inventory_reservation:' || o.tenant_id, 0));
  missing := public.online_transfer_missing_internal(o);
  if missing = '[]'::jsonb then return false; end if;
  perform public.release_online_order_inventory_reservations(o.id, 'paid_short', 'transfer_stock', 'paid-short:' || gen_random_uuid());
  update public.online_order_items i set fulfillment = 'on_order', arrived_at = null, on_order_supplier_id = null
   where i.tenant_id = o.tenant_id and i.order_id = o.id and i.fulfillment = 'stock'
     and exists (
       select from jsonb_array_elements(missing) item
        where (item->>'product_id')::uuid = i.product_id
           or exists (select from public.product_set_components c
                       where c.tenant_id = o.tenant_id and c.set_product_id = i.product_id
                         and c.component_product_id = (item->>'product_id')::uuid));
  if not found then return false; end if;
  update public.online_orders set sales_invoice_id = null where tenant_id = o.tenant_id and id = o.id;
  update public.sales_invoices set status = 'cancelled', updated_at = clock_timestamp()
   where tenant_id = o.tenant_id and id = o.sales_invoice_id;
  perform public.online_order_on_order_notify_internal(o.id, 'customer_quote_order_to_purchase', 'Pagado y falta stock', 'warning');
  return true;
end
$$;
revoke all on function public.online_transfer_wait_for_stock_internal(public.online_orders) from public, anon, authenticated, service_role;

do $patch$
declare
  src text;
  spec record;
  fn text;
begin
  foreach fn in array array[
    'public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)',
    'public.customer_quote_order_fill_line_internal(uuid)',
    'public.customer_quote_orders_check_arrivals_v1()']
  loop
    src := pg_get_functiondef(fn::regprocedure);
    for spec in select * from (values
      -- Con comprobante y cartola lo registra el cruce, que ya exige el stock.
      ('public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)',
       $a$  v_before := jsonb_build_object(
    'order', to_jsonb(v_order),$a$,
       $n$  if p_receipt is null
     and lower(v_invoice.status) in ('draft','borrador','sent','enviado','enviada','issued','emitido','emitida')
     and public.online_transfer_wait_for_stock_internal(v_order) then
    return public.customer_quote_order_record_transfer_internal(v_order.id, v_reference, p_payment_date);
  end if;

  v_before := jsonb_build_object(
    'order', to_jsonb(v_order),$n$),
      -- Un set no lleva stock propio: llegó cuando alcanza cada parte.
      ('public.customer_quote_order_fill_line_internal(uuid)',
       $a$  select coalesce(p.stock_quantity, p.inventory_qty, 0)::integer into v_physical$a$,
       $n$  select case when coalesce(p.is_set, false) then public.online_product_available_quantity(p.tenant_id, p.id)
              else coalesce(p.stock_quantity, p.inventory_qty, 0) end::integer into v_physical$n$),
      ('public.customer_quote_orders_check_arrivals_v1()',
       $a$and coalesce(p.stock_quantity, p.inventory_qty, 0) >= item.quantity$a$,
       $n$and case when coalesce(p.is_set, false) then public.online_product_available_quantity(p.tenant_id, p.id)
                    else coalesce(p.stock_quantity, p.inventory_qty, 0) end >= item.quantity$n$)
    ) as x(target, anchor, replacement) where target = fn
    loop
      if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
        raise exception 'Revisar % · %', fn, left(spec.anchor, 50);
      end if;
      src := replace(src, spec.anchor, spec.replacement);
    end loop;
    execute src;
  end loop;
end
$patch$;

commit;
