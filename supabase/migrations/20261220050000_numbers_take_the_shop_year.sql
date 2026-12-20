-- Los números que llevan el año o el mes los toman del día del taller (R-144).
--
-- `to_char(now(), 'YY')` usa la zona de la sesión, que es UTC. La última noche del
-- año, desde las 21:00 de Chile, un pedido web salía con el número del año
-- siguiente, y su factura también; un pedido a proveedor hecho la última noche
-- del mes llevaba el mes que no era. Cambia una expresión en cada función.
-- Los números ya dados no se tocan.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $guard$
declare changed text;
begin
  select string_agg(expected.signature, ', ') into changed
  from (values
    ('public.customer_quote_order_prepare_purchases_internal(uuid)', '70b91f2cd9e73e5f361529ccbc188fd1'),
    ('public.generate_online_order_number(uuid,timestamp with time zone)', '65bced2676e1655689a9f853e8c31d80'),
    ('public.process_online_order_internal(uuid)', 'dcfcf0e5e63d902e069b6b6b0d7de483')
  ) expected(signature, checksum)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(coalesce(p.prosrc, '')) is distinct from expected.checksum
    and md5(coalesce(p.prosrc, '')) not in ('98b73ded4b9ca3d15dcefae7cdaa278f', 'fa2064f586da7c3975163fc8a59f3f65', '1e1cb79f932bf0b13983300dc18c4f2f');
  if changed is not null then
    raise exception 'Estas funciones cambiaron: %', changed;
  end if;
end
$guard$;

CREATE OR REPLACE FUNCTION public.customer_quote_order_prepare_purchases_internal(p_order_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_order public.online_orders%rowtype;
  v_quote public.customer_quotes%rowtype;
  v_has_quote boolean;
  v_group record;
  v_supplier public.suppliers%rowtype;
  v_open public.purchase_invoices%rowtype;
  v_net numeric;
  v_iva numeric;
  v_number text;
  v_invoice_id uuid;
  v_count integer := 0;
begin
  select * into v_order from public.online_orders where id = p_order_id;
  if not found then
    return 0;
  end if;
  select * into v_quote from public.customer_quotes
   where online_order_id = p_order_id and tenant_id = v_order.tenant_id;
  v_has_quote := found;

  for v_group in
    select item.on_order_supplier_id as supplier_id,
           jsonb_agg(jsonb_build_object(
             'product_id', item.product_id,
             'product_name', item.product_name,
             'product_sku', item.product_sku,
             'quantity', item.quantity,
             'unit_cost', coalesce(line.unit_cost_net, item.unit_cost, product.cost, 0),
             'iva_rate', 0.19,
             'discount', 0,
             'description', null,
             'purchase_treatment', 'inventory',
             'created_at', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
           ) order by item.product_name) as items,
           sum(item.quantity * coalesce(line.unit_cost_net, item.unit_cost, product.cost, 0)) as net
      from public.online_order_items item
      left join public.customer_quote_offer_lines line on line.id = item.customer_quote_offer_line_id
      left join public.products product on product.id = item.product_id and product.tenant_id = item.tenant_id
     where item.order_id = p_order_id
       and item.tenant_id = v_order.tenant_id
       and item.fulfillment = 'on_order'
       and item.arrived_at is null
       and item.on_order_supplier_id is not null
       and not exists (
         select 1 from public.customer_quote_purchase_orders po
          where po.online_order_id = p_order_id and po.supplier_id = item.on_order_supplier_id
       )
     group by item.on_order_supplier_id
  loop
    select * into v_supplier from public.suppliers
     where id = v_group.supplier_id and tenant_id = v_order.tenant_id;
    if not found then
      continue;
    end if;

    -- Un pedido a la vez por proveedor: dos pagos juntos no abren dos.
    perform pg_advisory_xact_lock(
      hashtextextended('supplier-open-order:' || v_order.tenant_id::text || ':' || v_supplier.id::text, 0)
    );

    -- El pedido abierto: el borrador que ya lleva una venta web viva y nadie
    -- envió.
    select pi.* into v_open
      from public.purchase_invoices pi
     where pi.tenant_id = v_order.tenant_id
       and pi.supplier_id = v_supplier.id
       and pi.status = 'draft'
       and exists (
         select 1
           from public.customer_quote_purchase_orders po
           join public.online_orders live
             on live.id = po.online_order_id
            and live.tenant_id = po.tenant_id
          where po.purchase_invoice_id = pi.id
            and po.tenant_id = pi.tenant_id
            and live.status <> 'cancelled'
       )
     order by pi.created_at, pi.id
     limit 1
     for update;

    if found then
      v_net := public.clp_round(coalesce(v_open.net_amount, v_open.subtotal, 0) + v_group.net);
      v_iva := public.clp_round(v_net * 0.19);
      update public.purchase_invoices
         set items = public.supplier_open_order_items_apply_internal(v_open.items, v_group.items, 1),
             subtotal = v_net,
             net_amount = v_net,
             iva_amount = v_iva,
             total = v_net + v_iva,
             updated_at = clock_timestamp()
       where id = v_open.id
         and tenant_id = v_order.tenant_id;
      v_invoice_id := v_open.id;
    else
      v_net := public.clp_round(v_group.net);
      v_iva := public.clp_round(v_net * 0.19);
      -- El número provisorio del asistente de compras: cuando llegue la
      -- factura, el campo pasa a llevar el folio del proveedor.
      loop
        v_number := 'PED-' || to_char(clock_timestamp() at time zone public.workshop_time_zone_internal(v_order.tenant_id), 'YYYYMM') || '-'
          || lpad((floor(random() * 100000))::integer::text, 5, '0');
        exit when not exists (
          select 1 from public.purchase_invoices pi
           where pi.tenant_id = v_order.tenant_id
             and pi.supplier_id = v_supplier.id
             and pi.invoice_number = v_number
        );
      end loop;
      insert into public.purchase_invoices (
        tenant_id, invoice_number, supplier_id, supplier_name, supplier_rut, date,
        status, subtotal, iva_amount, total, net_amount, tax_treatment,
        source_document_kind, items
      ) values (
        v_order.tenant_id, v_number, v_supplier.id, v_supplier.name, v_supplier.rut, clock_timestamp(),
        'draft', v_net, v_iva, v_net + v_iva, v_net, 'tax_included',
        'tax_invoice', v_group.items
      ) returning id into v_invoice_id;
    end if;

    insert into public.customer_quote_purchase_orders (
      tenant_id, quote_id, online_order_id, supplier_id, purchase_invoice_id
    ) values (
      v_order.tenant_id,
      case when v_has_quote then v_quote.id end,
      p_order_id,
      v_supplier.id,
      v_invoice_id
    );

    update public.purchase_invoices
       set notes = public.supplier_open_order_note_internal(v_invoice_id)
     where id = v_invoice_id
       and tenant_id = v_order.tenant_id;

    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.generate_online_order_number(p_tenant_id uuid, p_at timestamp with time zone DEFAULT clock_timestamp())
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_year text;
  v_next bigint;
begin
  if p_tenant_id is null or not exists (
    select 1 from public.tenants tenant where tenant.id = p_tenant_id
  ) then
    raise exception 'A valid tenant is required to generate an online order number'
      using errcode = '23503';
  end if;

  v_year := to_char(coalesce(p_at, clock_timestamp()) at time zone public.workshop_time_zone_internal(p_tenant_id), 'YY');
  perform pg_advisory_xact_lock(
    hashtextextended(
      'online_order_number:' || p_tenant_id::text || ':' || v_year,
      0
    )
  );

  select coalesce(max(
    substring(order_number from ('^WEB-' || v_year || '-([0-9]+)$'))::bigint
  ), 0) + 1
    into v_next
    from public.online_orders
   where tenant_id = p_tenant_id
     and order_number ~ ('^WEB-' || v_year || '-[0-9]+$');

  return 'WEB-' || v_year || '-' || lpad(
    v_next::text,
    greatest(5, length(v_next::text)),
    '0'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_online_order_internal(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order record;
  v_invoice_id uuid;
  v_invoice_number text;
  v_items jsonb;
  v_next_number integer;
  v_year text;
  v_payment_method record;
  v_tenant_id uuid;
  v_net_amount numeric(12,2);
  v_iva_amount numeric(12,2);
  v_gross_amount numeric(12,2);
  v_item_net_amount numeric(12,2);
  v_item_tax_amount numeric(12,2);
  v_item_gross_amount numeric(12,2);
  v_tax_treatment text;
  v_tax_snapshot jsonb;
  v_invoice_status text;
  v_should_create_payment boolean;
  v_invoice_date timestamp with time zone;
begin
  select * into v_order
    from public.online_orders
   where id = p_order_id
   for update;

  if not found then
    raise exception 'Order not found: %', p_order_id;
  end if;

  v_tenant_id := v_order.tenant_id;
  if v_tenant_id is null then
    raise exception 'Order has no tenant_id: %', p_order_id;
  end if;

  -- A linked invoice is immutable. This branch only settles it once the
  -- provider payment becomes durable.
  if v_order.sales_invoice_id is not null then
    perform 1
      from public.sales_invoices invoice
     where invoice.id = v_order.sales_invoice_id
       and invoice.tenant_id = v_tenant_id;
    if not found then
      raise exception 'Linked sales invoice is missing or belongs to another tenant: %',
        v_order.sales_invoice_id
        using errcode = '23503';
    end if;

    if v_order.payment_status = 'paid' then
      select * into v_payment_method
        from public.payment_methods
       where tenant_id = v_tenant_id
         and lower(code) = lower(coalesce(v_order.payment_method, 'mercadopago'))
         and is_active = true
       limit 1;

      if v_payment_method is null then
        select * into v_payment_method
          from public.payment_methods
         where tenant_id = v_tenant_id
           and is_active = true
         order by sort_order
         limit 1;
      end if;

      perform 1
        from public.sales_invoices
       where id = v_order.sales_invoice_id
         and tenant_id = v_tenant_id
         and status != 'paid';

      if found then
        update public.sales_invoices
           set status = 'paid',
               paid_amount = total,
               balance = 0,
               updated_at = now()
         where id = v_order.sales_invoice_id
           and tenant_id = v_tenant_id;

        if not exists (
          select 1
            from public.sales_payments
           where invoice_id = v_order.sales_invoice_id
             and tenant_id = v_tenant_id
        ) and v_payment_method.id is not null then
          insert into public.sales_payments (
            tenant_id,
            invoice_id,
            invoice_reference,
            payment_method_id,
            amount,
            date,
            reference,
            notes
          ) values (
            v_tenant_id,
            v_order.sales_invoice_id,
            (
              select invoice_number
                from public.sales_invoices
               where id = v_order.sales_invoice_id
                 and tenant_id = v_tenant_id
            ),
            v_payment_method.id,
            v_order.total,
            coalesce(v_order.paid_at, now()),
            v_order.payment_reference,
            'Pago automático - Pedido online #' || v_order.order_number
              || ' (' || coalesce(v_payment_method.name, v_order.payment_method)
              || ')'
          );
        end if;
      end if;
    end if;

    return v_order.sales_invoice_id;
  end if;

  -- Un pedido de cotización con productos a pedido espera a que lleguen: la
  -- venta (stock, asientos y el pago) se emite cuando está todo. El pago ya
  -- recibido queda en el pedido (20261103010000).
  if public.customer_quote_order_waiting_internal(p_order_id) then
    if v_order.payment_status = 'paid' then
      perform public.customer_quote_order_paid_internal(p_order_id);
    end if;
    if public.customer_quote_order_waiting_internal(p_order_id) then
      return null;
    end if;
    select * into v_order
      from public.online_orders
     where id = p_order_id
     for update;
  end if;

  if coalesce(v_order.discount_amount, 0) <> 0 then
    raise exception 'Online order discount lacks an immutable tax classification'
      using errcode = '23514';
  end if;

  v_tax_snapshot := public.calculate_online_order_tax_snapshot(
    p_order_id,
    v_tenant_id
  );
  v_item_gross_amount := (v_tax_snapshot->>'gross_amount')::numeric;
  v_item_net_amount := (v_tax_snapshot->>'net_amount')::numeric;
  v_item_tax_amount := (v_tax_snapshot->>'tax_amount')::numeric;
  v_items := v_tax_snapshot->'items';

  -- Item and shipping tax snapshots are independently immutable. Their sum
  -- must reconcile exactly to the gross amount accepted by the customer.
  if v_order.subtotal is distinct from v_item_net_amount
     or v_order.tax_amount is distinct from v_item_tax_amount then
    raise exception 'Online order item monetary snapshot does not reconcile'
      using errcode = '23514';
  end if;
  if v_order.shipping_cost is null
     or v_order.shipping_net_amount is null
     or v_order.shipping_tax_amount is null
     or v_order.shipping_tax_rate is null
     or v_order.shipping_cost
          <> v_order.shipping_net_amount + v_order.shipping_tax_amount then
    raise exception 'Online order shipping monetary snapshot does not reconcile'
      using errcode = '23514';
  end if;
  if v_order.shipping_cost > 0 and (
       v_order.delivery_type <> 'shipping'
       or v_order.shipping_tax_rate <> 19
       or v_order.shipping_rate_tier_id is null
       or coalesce(v_order.shipping_rate_snapshot, '{}'::jsonb) = '{}'::jsonb
     ) then
    raise exception 'Online order shipping evidence is incomplete'
      using errcode = '23514';
  end if;
  if v_order.shipping_cost = 0 and (
       v_order.shipping_net_amount <> 0
       or v_order.shipping_tax_amount <> 0
     ) then
    raise exception 'Zero-cost shipping has a non-zero tax breakdown'
      using errcode = '23514';
  end if;

  v_gross_amount := v_item_gross_amount + v_order.shipping_cost;
  v_net_amount := v_item_net_amount + v_order.shipping_net_amount;
  v_iva_amount := v_item_tax_amount + v_order.shipping_tax_amount;
  if v_order.total is distinct from v_gross_amount
     or v_gross_amount <> v_net_amount + v_iva_amount then
    raise exception 'Online order total does not reconcile to item and shipping snapshots'
      using errcode = '23514';
  end if;

  if v_order.shipping_cost > 0 then
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'line_kind', 'shipping',
      'product_id', null,
      'product_name', 'Despacho a domicilio',
      'product_sku', 'ENVIO',
      'quantity', 1,
      'unit_price', v_order.shipping_cost,
      'price', v_order.shipping_cost,
      'subtotal', v_order.shipping_cost,
      'line_total', v_order.shipping_cost,
      'gross_amount', v_order.shipping_cost,
      'net_amount', v_order.shipping_net_amount,
      'tax_amount', v_order.shipping_tax_amount,
      'tax_rate', v_order.shipping_tax_rate,
      'discount', 0,
      'cost', null,
      'is_service', true,
      'purchase_treatment', 'service',
      'product_type', 'service',
      'is_catalog_product', false,
      'shipping_rate_tier_id', v_order.shipping_rate_tier_id,
      'shipping_rate_snapshot', v_order.shipping_rate_snapshot
    ));
  end if;
  v_tax_treatment := case
    when v_iva_amount > 0 then 'tax_included'
    else 'no_tax'
  end;

  select * into v_payment_method
    from public.payment_methods
   where tenant_id = v_tenant_id
     and lower(code) = lower(coalesce(v_order.payment_method, 'mercadopago'))
     and is_active = true
   limit 1;

  if v_payment_method is null then
    select * into v_payment_method
      from public.payment_methods
     where tenant_id = v_tenant_id
       and is_active = true
     order by sort_order
     limit 1;
  end if;

  if v_order.payment_status = 'paid' then
    v_invoice_status := 'paid';
    v_should_create_payment := true;
  elsif lower(v_order.payment_method) = 'mercadopago'
        and v_order.payment_status = 'pending' then
    v_invoice_status := 'confirmed';
    v_should_create_payment := false;
  else
    v_invoice_status := 'sent';
    v_should_create_payment := false;
  end if;

  -- Lo que vino a pedido se vende el día que llega todo: la venta nace con
  -- la entrega y el pago conserva su fecha (20261103010000).
  v_invoice_date := case
    when exists (
      select 1
        from public.online_order_items item
       where item.order_id = p_order_id
         and item.fulfillment = 'on_order'
    ) then now()
    when v_order.payment_status = 'paid' then
      coalesce(v_order.paid_at, v_order.created_at, now())
    else coalesce(v_order.created_at, now())
  end;
  v_year := to_char(v_invoice_date at time zone public.workshop_time_zone_internal(v_tenant_id), 'YY');

  perform pg_advisory_xact_lock(hashtextextended(
    'online_order_invoice_number:' || v_tenant_id::text || ':' || v_year,
    0
  ));
  select coalesce(
    max(cast(substring(invoice_number from '\d+$') as integer)),
    0
  ) + 1
    into v_next_number
    from public.sales_invoices
   where tenant_id = v_tenant_id
     and invoice_number ~ ('^INV-' || v_year || '-\d+$');

  v_invoice_number := 'INV-' || v_year || '-'
    || lpad(
      v_next_number::text,
      greatest(5, length(v_next_number::text)),
      '0'
    );

  insert into public.sales_invoices (
    tenant_id,
    invoice_number,
    customer_id,
    customer_name,
    date,
    due_date,
    status,
    tax_treatment,
    net_amount,
    subtotal,
    iva_amount,
    total,
    paid_amount,
    balance,
    items,
    reference,
    source
  ) values (
    v_tenant_id,
    v_invoice_number,
    v_order.customer_id,
    v_order.customer_name,
    v_invoice_date,
    v_invoice_date + interval '30 days',
    v_invoice_status,
    v_tax_treatment,
    v_net_amount,
    v_gross_amount,
    v_iva_amount,
    v_order.total,
    case when v_should_create_payment then v_order.total else 0 end,
    case when v_should_create_payment then 0 else v_order.total end,
    v_items,
    'Pedido online #' || v_order.order_number || case
      when v_order.delivery_type = 'pickup' then ' (Retiro en tienda)'
      else ' (Envío)'
    end,
    'ecommerce'
  ) returning id into v_invoice_id;

  if v_invoice_status in ('paid', 'confirmed') then
    declare
      v_invoice_record public.sales_invoices%rowtype;
    begin
      select * into v_invoice_record
        from public.sales_invoices
       where id = v_invoice_id
         and tenant_id = v_tenant_id;
      perform public.consume_sales_invoice_inventory(v_invoice_record);
      perform public.create_sales_invoice_journal_entry(v_invoice_record);
    end;
  end if;

  update public.online_orders
     set sales_invoice_id = v_invoice_id,
         status = case
           when status = 'pending' then 'confirmed'
           else status
         end
   where id = p_order_id
     and tenant_id = v_tenant_id;

  if v_should_create_payment and v_payment_method.id is not null then
    insert into public.sales_payments (
      tenant_id,
      invoice_id,
      invoice_reference,
      payment_method_id,
      amount,
      date,
      reference,
      notes
    ) values (
      v_tenant_id,
      v_invoice_id,
      v_invoice_number,
      v_payment_method.id,
      v_order.total,
      coalesce(v_order.paid_at, v_invoice_date),
      v_order.payment_reference,
      'Pago automático - Pedido online #' || v_order.order_number
        || ' (' || coalesce(v_payment_method.name, v_order.payment_method) || ')'
    );
  end if;

  return v_invoice_id;
end;
$function$;

commit;
