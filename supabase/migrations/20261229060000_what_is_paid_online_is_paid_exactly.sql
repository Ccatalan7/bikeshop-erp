-- Lo que se paga en línea se cobra justo.
--
-- Desde 20261229020000 el pago de una caja es el que salió del banco, y lo de más queda a
-- favor. A un mayorista se le transfiere una cifra parecida. Una compra en línea se cobra
-- exacta: un cargo parecido del mismo vendedor es de otra compra, y habría dejado una deuda
-- que no existe.
--
-- Lo cobrado es lo que sumaba al comprar. Si un vendedor anula después lo suyo, o no mandó
-- algo, la diferencia sí queda a favor hasta que la devuelva.
do $online$
declare
  source text;
  pair text[];
begin
  source := pg_get_functiondef('public.supplier_order_payment_internal(public.supplier_orders,numeric)'::regprocedure);
  if source not like '%(p_order).paid_at is null%' then
    if cardinality(string_to_array(source, 'o.credited or o.amount between (p_order).total_amount * 0.5 and greatest((p_order).total_amount, coalesce((p_order).ordered_total, 0)) * 1.1)')) <> 2 then
      raise exception 'Revisar el pago del pedido';
    end if;
    execute replace(source,
      'o.credited or o.amount between (p_order).total_amount * 0.5 and greatest((p_order).total_amount, coalesce((p_order).ordered_total, 0)) * 1.1)',
      'o.credited or ((p_order).paid_at is null and o.amount between (p_order).total_amount * 0.5 and greatest((p_order).total_amount, coalesce((p_order).ordered_total, 0)) * 1.1))');
  end if;

  source := pg_get_functiondef('public.aliexpress_purchase_total_internal(uuid)'::regprocedure);
  if source not like '%ordered_total%' then
    if cardinality(string_to_array(source, 'total_amount = sums.total,')) <> 2 then raise exception 'Revisar el total de la compra en línea'; end if;
    execute replace(source, 'total_amount = sums.total,',
      'total_amount = sums.total,
         ordered_total = nullif(greatest(coalesce(so.ordered_total, 0), coalesce(so.total_amount, 0), sums.total), 0),');
  end if;

  source := pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure);
  if source not like '%v_order.ordered_total%' then
    foreach pair slice 1 in array array[
      ['      begin
        insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
        values (v_tenant, v_invoice.id, v_method, v_total,
                (public.tenant_business_date(v_tenant, v_order.paid_at)',
       '      begin
        perform set_config(''app.supplier_overpayment'', v_invoice.id::text, true);
        insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
        values (v_tenant, v_invoice.id, v_method, greatest(v_total, coalesce(v_order.ordered_total, 0)),
                (public.tenant_business_date(v_tenant, v_order.paid_at)'],
      ['      exception when insufficient_privilege then
        v_payment := null;
      end;
    end if;
  end if;

  v_receipt :=',
       '      exception when insufficient_privilege then
        v_payment := null;
      end;
      perform set_config(''app.supplier_overpayment'', '''', true);
    end if;
  end if;

  v_receipt :=']]
    loop
      if cardinality(string_to_array(source, pair[1])) <> 2 then raise exception 'Revisar el ingreso de la caja: %', left(pair[1], 90); end if;
      source := replace(source, pair[1], pair[2]);
    end loop;
    execute source;
  end if;

  source := pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure);
  if source not like '%v_order.ordered_total%' then
    if cardinality(string_to_array(source, '''amount'', v_order.total_amount);')) <> 2 then raise exception 'Revisar la caja del proveedor'; end if;
    execute replace(source, '''amount'', v_order.total_amount);', '''amount'', coalesce(v_order.ordered_total, v_order.total_amount));');
  end if;
end
$online$;

-- Las que ya estaban: lo que suman hoy es lo que se cobró.
update public.supplier_orders so
   set ordered_total = so.total_amount
 where so.origin = 'portal' and so.paid_at is not null and so.ordered_total is null and so.total_amount > 0;
