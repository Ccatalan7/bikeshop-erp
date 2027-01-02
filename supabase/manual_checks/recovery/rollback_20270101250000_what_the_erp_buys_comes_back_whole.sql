-- Vuelta atrás de 20270101250000. Lo que ya se anotó queda: sólo dice qué producto es cada opción.
begin;
set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.aliexpress_purchases_settle_internal(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_ali uuid;
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_buy record;
  v_bill record;
  v_told text[];
  v_numbers text[];
  v_apart text;
  v_order public.supplier_orders%rowtype;
  v_ref text;
  v_turn integer;
  v_row public.aliexpress_orders%rowtype;
  v_state record;
  v_new integer := 0;
  v_known integer := 0;
begin
  select supplier.id into v_ali
    from public.suppliers supplier
   where supplier.tenant_id = p_tenant_id and supplier.is_active and public.stock_cart_ali_internal(supplier.website, supplier.name)
   order by (select count(*) from public.purchase_invoices invoice
              where invoice.tenant_id = p_tenant_id and invoice.supplier_id = supplier.id) desc, supplier.id
   limit 1;
  if v_ali is null or not exists (select 1 from public.aliexpress_connections connection where connection.tenant_id = p_tenant_id) then
    return jsonb_build_object('skipped', 'not_connected');
  end if;
  -- El mismo turno que los demás pedidos a proveedores.
  perform pg_advisory_xact_lock(hashtextextended('supplier_orders:' || p_tenant_id::text, 0));

  -- 4.1 Los números que llegaron por correo.
  insert into public.aliexpress_orders (tenant_id, order_id, noted_by)
  select distinct p_tenant_id, number.value, 'mail'
    from public.mail_messages message
    cross join lateral public.aliexpress_own_numbers_internal(p_tenant_id, concat_ws(' ', message.subject, message.body_text)) number(value)
   where message.tenant_id = p_tenant_id and message.direction = 'in' and message.received_at > now() - interval '3 days'
     and (message.sender_party_id = v_ali or message.from_address ~* '@([a-z0-9-]+\.)*aliexpress\.com$')
  on conflict (tenant_id, order_id) do nothing;

  -- 4.2 Los pedidos pagados en el mismo segundo son una compra.
  for v_buy in
    select o.created_text, public.aliexpress_moment_internal(o.created_text) as bought_at,
           min(public.aliexpress_moment_internal(o.paid_text)) as paid_at, array_agg(o.order_id order by o.order_id) as numbers, sum(o.total) as total
      from public.aliexpress_orders o
     where o.tenant_id = p_tenant_id and o.supplier_order_id is null and o.read_at is not null
       and o.total > 0 and o.currency = 'CLP' and jsonb_array_length(o.lines) > 0
       and o.paid_text is not null and not public.aliexpress_order_void_internal(o)
       and public.aliexpress_moment_internal(o.created_text) > now() - interval '200 days'
     group by o.created_text
    -- Primero se buscan los demás: la mitad de una compra parece otra menor.
    having (bool_and(o.family_at is not null) or min(o.noted_at) < now() - interval '1 hour')
       and (not bool_or(o.noted_by = 'browser') or public.aliexpress_moment_internal(o.created_text) > now() - interval '30 days')
     order by 2, 1
  loop
    v_numbers := v_buy.numbers;
    v_apart := null;
    -- La que alguien ya registró a mano se reconoce por sus números.
    select invoice.id, invoice.total, invoice.created_at, invoice.invoice_number into v_bill
      from public.purchase_invoices invoice
     where invoice.tenant_id = p_tenant_id and invoice.supplier_id = v_ali and invoice.status not in ('draft', 'cancelled')
       and exists (select 1 from public.aliexpress_invoice_numbers_internal(invoice.items) number where number = any(v_numbers))
     order by invoice.created_at, invoice.id
     limit 1;
    if v_bill.id is not null and v_buy.total - v_bill.total > 1 then
      -- Lo que se pagó y no quedó en esa compra va aparte: falta ingresarlo.
      select array_agg(number) into v_told
        from public.purchase_invoices invoice
        cross join lateral public.aliexpress_invoice_numbers_internal(invoice.items) number
       where invoice.id = v_bill.id and invoice.tenant_id = p_tenant_id;
      select min(o.order_id) into v_apart
        from public.aliexpress_orders o
       where o.tenant_id = p_tenant_id and o.order_id = any(v_numbers) and o.order_id <> all(v_told)
         and abs(o.total - (v_buy.total - v_bill.total)) <= 1
      having count(*) = 1;
      v_numbers := array_remove(v_numbers, v_apart);
    end if;

    select so.* into v_order
      from public.supplier_orders so
     where so.tenant_id = p_tenant_id and so.supplier_id = v_ali and so.origin = 'portal' and so.ordered_at = v_buy.bought_at
       and so.closed_at is null
       and not exists (select 1 from public.supplier_order_events event where event.order_id = so.id and event.kind in ('registered', 'received'))
     order by so.created_at, so.id
     limit 1;
    if v_order.id is null then
      -- «AE» y el día, como las nombra el taller. La segunda del día lleva «-2».
      v_ref := 'AE' || to_char(v_buy.bought_at at time zone v_zone, 'DDMMYY');
      v_turn := 1;
      while exists (select 1 from public.supplier_orders so
                     where so.tenant_id = p_tenant_id and so.supplier_id = v_ali and so.origin <> 'erp'
                       and so.order_ref = v_ref || case when v_turn > 1 then '-' || v_turn else '' end)
      loop
        v_turn := v_turn + 1;
      end loop;
      insert into public.supplier_orders (tenant_id, supplier_id, origin, order_ref, ordered_at, paid_at, lines_state)
      values (p_tenant_id, v_ali, 'portal', v_ref || case when v_turn > 1 then '-' || v_turn else '' end, v_buy.bought_at, v_buy.paid_at, 'ok')
      returning * into v_order;
      insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
      values (p_tenant_id, v_ali, v_order.id, 'ordered', v_buy.bought_at, 'portal', v_order.id::text, jsonb_build_object('orders', cardinality(v_numbers)));
      v_new := v_new + 1;
    end if;
    for v_row in
      select o.* from public.aliexpress_orders o where o.tenant_id = p_tenant_id and o.order_id = any(v_numbers) order by o.order_id
    loop
      perform public.aliexpress_order_lines_internal(v_row, v_order.id);
    end loop;
    update public.aliexpress_orders o set supplier_order_id = v_order.id where o.tenant_id = p_tenant_id and o.order_id = any(v_numbers);
    perform public.aliexpress_purchase_total_internal(v_order.id);
    if v_bill.id is not null then
      insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
      values (p_tenant_id, v_ali, v_order.id, 'registered', v_bill.created_at, 'purchase_invoice', v_bill.id::text,
              jsonb_build_object('folio', v_bill.invoice_number, 'total', v_bill.total))
      on conflict (tenant_id, source_type, source_id, kind) do nothing;
      v_known := v_known + 1;
    end if;
  end loop;

  -- 4.3 En qué va cada una.
  for v_order in
    select so.* from public.supplier_orders so
     where so.tenant_id = p_tenant_id and so.supplier_id = v_ali and so.origin = 'portal' and so.closed_at is null
       and exists (select 1 from public.aliexpress_orders o where o.supplier_order_id = so.id and o.tenant_id = p_tenant_id)
       and not exists (select 1 from public.supplier_order_events event where event.order_id = so.id and event.kind = 'received')
  loop
    -- Un vendedor anuló el suyo: esa línea ya no viene ni se paga.
    if not exists (select 1 from public.supplier_order_events event where event.order_id = v_order.id and event.kind = 'registered') then
      delete from public.supplier_order_lines line
       using public.aliexpress_orders o
       where line.order_id = v_order.id and o.tenant_id = p_tenant_id and o.supplier_order_id = v_order.id
         and o.order_id = line.source ->> 'order_id' and public.aliexpress_order_void_internal(o);
      if found then
        perform public.aliexpress_purchase_total_internal(v_order.id);
        update public.supplier_orders so
           set closed_at = clock_timestamp(), closed_reason = 'cancelled', closed_note = 'AliExpress anuló la compra', updated_at = clock_timestamp()
         where so.id = v_order.id and not exists (select 1 from public.supplier_order_lines line where line.order_id = so.id);
      end if;
    end if;
    select min(parcel.first_at) as shipped_at, max(parcel.last_at) as last_at, max(parcel.eta) as eta,
           bool_or(jsonb_array_length(o.packages) > 0 or o.logistics_status in ('SELLER_SEND_GOODS', 'BUYER_ACCEPT_GOODS')) as shipped,
           bool_and(public.aliexpress_order_here_internal(o)) as here, count(distinct parcel.number) as parcels,
           count(distinct o.order_id) filter (where public.aliexpress_order_here_internal(o)) as arrived, count(distinct o.order_id) as orders,
           max(o.read_at) as read_at
      into v_state
      from public.aliexpress_orders o
      left join lateral (
        select entry ->> 'number' as number, (entry #>> '{first,at}')::timestamptz as first_at, (entry #>> '{last,at}')::timestamptz as last_at,
               (entry ->> 'eta')::timestamptz as eta
          from jsonb_array_elements(o.packages) entry) parcel on true
     where o.tenant_id = p_tenant_id and o.supplier_order_id = v_order.id and not public.aliexpress_order_void_internal(o);
    if v_state.shipped then
      insert into public.supplier_order_events as told (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
      values (p_tenant_id, v_ali, v_order.id, 'shipped', coalesce(v_state.shipped_at, least(v_state.last_at, v_state.read_at), v_state.read_at),
              'portal', v_order.id::text, jsonb_strip_nulls(jsonb_build_object(
                'eta', v_state.eta, 'parcels', nullif(v_state.parcels, 0), 'arrived', nullif(v_state.arrived, 0), 'orders', v_state.orders)))
      on conflict (tenant_id, source_type, source_id, kind) do update
        set details = excluded.details, occurred_at = least(told.occurred_at, excluded.occurred_at);
    end if;
    if v_state.here then
      insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
      values (p_tenant_id, v_ali, v_order.id, 'delivered', coalesce(v_state.last_at, v_state.read_at), 'portal', v_order.id::text, '{}'::jsonb)
      on conflict (tenant_id, source_type, source_id, kind) do nothing;
    end if;
  end loop;

  -- 4.4 Lo que falta leer. Uno que falla se vuelve a pedir cada vez más de tarde
  -- en tarde, y a los dos días se deja.
  if exists (
       select 1 from public.aliexpress_orders o
        left join public.aliexpress_reads reading on reading.tenant_id = o.tenant_id
        where o.tenant_id = p_tenant_id
          and ((o.read_at is null or o.family_at is null or (o.paid_text is null and o.error is null and not public.aliexpress_order_void_internal(o)))
                 and o.noted_at > now() - interval '2 days'
                 and (o.noted_at > now() - interval '1 hour' or reading.asked_at is null or reading.asked_at < now() - interval '3 hours')
               or o.notice_at > coalesce(o.read_at, '-infinity') and o.notice_at > now() - interval '2 days'
                 and (o.notice_at > now() - interval '1 hour' or reading.asked_at < now() - interval '3 hours')
               or o.read_at < now() - interval '6 hours' and reading.asked_at < now() - interval '3 hours' and exists (
                 select 1 from public.supplier_orders so
                  where so.id = o.supplier_order_id and so.closed_at is null and not exists (
                    select 1 from public.supplier_order_events event
                     where event.order_id = so.id and event.kind in ('delivered', 'received'))))) then
    perform public.ask_aliexpress_reading_internal(p_tenant_id, true);
  end if;
  return jsonb_build_object('new', v_new, 'registered', v_known);
end;
$function$;

drop function public.stock_cart_bought_internal(uuid, uuid);
drop function public.note_aliexpress_checkout_v1(jsonb);

commit;
