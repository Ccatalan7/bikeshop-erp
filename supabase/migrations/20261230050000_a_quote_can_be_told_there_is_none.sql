-- A una cotización se le puede contestar que no hay.
--
-- La tienda deja cotizar 240 productos agotados, y para ésos «no hay» es una de
-- las tres respuestas posibles. Con la primera cotización de un cliente
-- (28-12-2026) se vio que no existía: «Enviar oferta» pide al menos un producto
-- disponible y «Anular» no le avisa a nadie, así que el cliente se quedaba
-- esperando. Ahora una persona marca «No hay», escribe si quiere una alternativa y
-- el cliente lo recibe por donde eligió.

begin;

set local lock_timeout = '3s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('customer_quote_enqueue_message_internal', 'ef299d05a52cc3f8694d62984b08d3bd'),
      ('customer_quote_public_projection_internal', 'e066f585444e45353bc23a88fbd00572'),
      ('list_my_customer_quotes_v1', '85be8d1f9e65b02a04f6f009a6516f2b')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception 'Revisar %: cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

-- 1. El mensaje ---------------------------------------------------------------------

alter table public.customer_quote_messages drop constraint customer_quote_messages_kind;
alter table public.customer_quote_messages add constraint customer_quote_messages_kind check (
  kind = any (array['received', 'offer', 'reminder', 'accepted', 'order_paid', 'order_ready', 'order_shipped', 'unavailable']));

create or replace function public.customer_quote_answered_none_internal(p_quote_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select exists (select 1 from public.customer_quote_events event
                  where event.quote_id = p_quote_id and event.event_type = 'cancelled' and event.detail ->> 'answer' = 'none')
$function$;
comment on function public.customer_quote_answered_none_internal(uuid) is
  'Si la cotización se cerró contestando que no hay. En la base queda anulada, como la leen todas las versiones de la app.';

create or replace function public.customer_quote_enqueue_message_internal(p_quote_id uuid, p_kind text, p_offer_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_quote public.customer_quotes%rowtype;
  v_count integer := 0;
  v_id uuid;
  v_channels text[];
begin
  select * into v_quote from public.customer_quotes where id = p_quote_id;
  if not found then
    return 0;
  end if;
  v_channels := case
    -- Los hitos del pedido van por WhatsApp sólo a quien lo eligió; por correo
    -- los manda el pedido mismo (20261103010000).
    when p_kind in ('order_paid', 'order_ready', 'order_shipped') then
      case when v_quote.notify_whatsapp and v_quote.customer_phone is not null
           then array['whatsapp'] else array[]::text[] end
    when p_kind in ('offer', 'reminder', 'unavailable') then array_remove(array[
      case when v_quote.notify_whatsapp and v_quote.customer_phone is not null then 'whatsapp' end,
      case when v_quote.notify_email and v_quote.customer_email is not null then 'email' end
    ], null)
    -- «Recibimos» y «aceptada» sólo van por correo: a quien no ha escrito por
    -- WhatsApp no se le puede escribir primero sin plantilla de Meta.
    when v_quote.notify_email and v_quote.customer_email is not null then array['email']
    else array[]::text[]
  end;

  for i in 1 .. coalesce(array_length(v_channels, 1), 0) loop
    insert into public.customer_quote_messages (
      tenant_id, quote_id, offer_id, kind, channel, recipient, state
    ) values (
      v_quote.tenant_id, v_quote.id, p_offer_id, p_kind, v_channels[i],
      case v_channels[i] when 'email' then v_quote.customer_email else v_quote.customer_phone end,
      case v_channels[i] when 'email' then 'pending' else 'needs_staff' end
    )
    on conflict on constraint customer_quote_messages_once do nothing
    returning id into v_id;
    if v_id is not null then
      v_count := v_count + 1;
      perform public.customer_quote_log_internal(
        v_quote.id, 'message_queued', 'system', null, 'system', p_offer_id, null,
        jsonb_build_object('kind', p_kind, 'channel', v_channels[i], 'message_id', v_id)
      );
      if v_channels[i] = 'whatsapp' then
        perform public.customer_quote_notify_internal(
          v_quote.id,
          'customer_quote_whatsapp_pending',
          case p_kind
            when 'reminder' then 'Recordar la oferta por WhatsApp'
            when 'order_paid' then 'Avisar el pago por WhatsApp'
            when 'order_ready' then 'Avisar por WhatsApp que está listo'
            when 'order_shipped' then 'Avisar el despacho por WhatsApp'
            when 'unavailable' then 'Avisar por WhatsApp que no está disponible'
            else 'Enviar la oferta por WhatsApp'
          end,
          'customer_quote_message',
          v_id,
          'warning'
        );
      end if;
    end if;
    v_id := null;
  end loop;
  return v_count;
end;
$function$;

-- 2. La respuesta ------------------------------------------------------------------

create or replace function public.customer_quote_answer_none_v1(
  p_tenant_id uuid, p_quote_id uuid, p_operation_key uuid, p_notes_to_customer text default null
) returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_actor uuid := public.customer_quote_assert_staff_internal(p_tenant_id);
  v_quote public.customer_quotes%rowtype;
  v_offer public.customer_quote_offers%rowtype;
  v_now timestamptz := clock_timestamp();
begin
  if p_operation_key is null then
    raise exception 'An operation key is required' using errcode = '22023';
  end if;
  select * into v_quote from public.customer_quotes q
   where q.id = p_quote_id and q.tenant_id = p_tenant_id
   for update;
  if not found then
    raise exception 'Quote not found or not accessible' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.customer_quote_events e
              where e.quote_id = p_quote_id and e.operation_key = p_operation_key::text) then
    return public.customer_quote_detail_v1(p_tenant_id, p_quote_id) || jsonb_build_object('replay', true);
  end if;
  if v_quote.status <> 'confirming' then
    raise exception 'quote_not_confirming' using errcode = '55000', detail = v_quote.status;
  end if;
  select * into v_offer from public.customer_quote_offers o
   where o.quote_id = p_quote_id and o.status = 'draft'
   for update;
  if not found then
    raise exception 'quote_offer_not_draft' using errcode = '55000';
  end if;
  if exists (select 1 from public.customer_quote_offer_lines l
              where l.offer_id = v_offer.id and l.availability = 'pending') then
    raise exception 'quote_lines_pending' using errcode = '55000';
  end if;
  -- Si algo se puede ofrecer, la respuesta es la oferta.
  if exists (select 1 from public.customer_quote_offer_lines l
              where l.offer_id = v_offer.id and l.quantity_offered > 0) then
    raise exception 'quote_offer_has_lines' using errcode = '55000';
  end if;

  -- Queda enviada y congelada, con lo que se le dijo de cada producto.
  update public.customer_quote_offers
     set status = 'sent', sent_at = v_now, sent_by = v_actor, valid_until = v_now,
         subtotal = 0, tax_amount = 0, total = 0,
         notes_to_customer = nullif(btrim(coalesce(p_notes_to_customer, '')), '')
   where id = v_offer.id;
  update public.customer_quote_supplier_tasks
     set status = 'cancelled', completed_at = v_now, completed_by = v_actor
   where quote_id = p_quote_id and status = 'open';
  update public.customer_quotes
     set status = 'cancelled', current_offer_id = v_offer.id, cancelled_at = v_now,
         closed_reason = 'Sin disponibilidad · avisado al cliente',
         updated_at = v_now, version = version + 1
   where id = p_quote_id;

  perform public.customer_quote_log_internal(
    p_quote_id, 'cancelled', 'staff', v_actor, 'erp', v_offer.id, p_operation_key::text,
    jsonb_build_object('answer', 'none', 'offer_no', v_offer.offer_no)
  );
  perform public.customer_quote_enqueue_message_internal(p_quote_id, 'unavailable', v_offer.id);

  return public.customer_quote_detail_v1(p_tenant_id, p_quote_id) || jsonb_build_object('replay', false);
end;
$function$;
comment on function public.customer_quote_answer_none_v1(uuid, uuid, uuid, text) is
  'Contesta que no hay nada de lo que pidieron: cierra la cotización y avisa por donde eligió el cliente, con la nota de cada línea y una general.';

-- 3. Lo que ve el cliente ------------------------------------------------------------

create or replace function public.customer_quote_public_projection_internal(p_quote_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with q as (
    select * from public.customer_quotes where id = p_quote_id
  ), offer as (
    select o.* from public.customer_quote_offers o, q
     where o.id = q.current_offer_id
  )
  select jsonb_build_object(
    'quote', (select jsonb_strip_nulls(jsonb_build_object(
      'number', q.quote_number,
      'status', q.status,
      'customerName', q.customer_name,
      'notifyEmail', q.notify_email,
      'notifyWhatsapp', q.notify_whatsapp,
      -- Sólo si la cuenta tiene cada dato, nunca el dato: el enlace se puede
      -- reenviar.
      'canEmail', q.customer_email is not null,
      'canWhatsapp', q.customer_phone is not null,
      'requestedAt', q.requested_at,
      'offeredAt', q.offered_at,
      'expiresAt', q.expires_at,
      'acceptedAt', q.accepted_at,
      'rejectedAt', q.rejected_at,
      'expiredAt', q.expired_at,
      'cancelledAt', q.cancelled_at,
      -- Cerrada porque no hay, no porque alguien la anuló (20261230050000).
      'closedAs', case when public.customer_quote_answered_none_internal(q.id) then 'unavailable' end
    )) from q),
    -- El membrete del PDF y dónde se acepta: lo que la tienda ya publica.
    'storefront', (select public.storefront_identity_internal(q.tenant_id)
                          || jsonb_strip_nulls(jsonb_build_object('storeUrl', (
                               select nullif(btrim(s.value), '')
                                 from public.website_settings s
                                where s.tenant_id = q.tenant_id and s.key = 'store_url'
                             )))
                     from q),
    'requested', coalesce((
      select jsonb_agg(jsonb_build_object(
        'lineNo', l.line_no, 'name', l.product_name, 'sku', l.product_sku,
        'quantity', l.quantity, 'kind', l.kind_at_request
      ) order by l.line_no)
        from public.customer_quote_lines l where l.quote_id = p_quote_id
    ), '[]'::jsonb),
    'offer', (select jsonb_strip_nulls(jsonb_build_object(
      'id', offer.id,
      'number', offer.offer_no,
      'status', offer.status,
      'sentAt', offer.sent_at,
      'validUntil', offer.valid_until,
      'subtotal', offer.subtotal,
      'taxAmount', offer.tax_amount,
      'total', offer.total,
      'notes', offer.notes_to_customer,
      'lines', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', ol.id, 'lineNo', ol.line_no, 'productId', ol.product_id, 'name', ol.product_name, 'sku', ol.product_sku,
          'quantityRequested', ol.quantity_requested, 'quantity', ol.quantity_offered,
          'availability', ol.availability, 'unitPrice', ol.unit_price,
          'lineTotal', case when ol.quantity_offered > 0 then ol.unit_price * ol.quantity_offered end,
          'leadDaysMin', ol.lead_days_min, 'leadDaysMax', ol.lead_days_max,
          'note', ol.customer_note
        )) order by ol.line_no)
          from public.customer_quote_offer_lines ol where ol.offer_id = offer.id
      ), '[]'::jsonb)
    )) from offer where offer.status <> 'draft'),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object('type', e.event_type, 'at', e.occurred_at) order by e.id)
        from public.customer_quote_events e
       where e.quote_id = p_quote_id
         and e.event_type in (
           'requested', 'offer_sent', 'accepted', 'changes_requested', 'rejected', 'expired', 'cancelled',
           'order_paid', 'order_sale_issued', 'order_ready', 'order_shipped', 'order_delivered', 'order_cancelled',
           'order_refunded'
         )
    ), '[]'::jsonb),
    -- El pedido que nació al aceptar: estado, entrega y qué viene a pedido.
    -- Sin su acceso: la página lo pide con el enlace (20261103010000).
    'order', (select jsonb_strip_nulls(jsonb_build_object(
      'number', o.order_number,
      'status', o.status,
      'paymentStatus', o.payment_status,
      'paymentMethod', o.payment_method,
      'deliveryType', o.delivery_type,
      'productsTotal', o.subtotal + o.tax_amount,
      'shippingCost', o.shipping_cost,
      'total', o.total,
      'waiting', public.customer_quote_order_waiting_internal(o.id),
      'readyForPickupAt', o.ready_for_pickup_at,
      'shippedAt', o.shipped_at,
      'deliveredAt', o.delivered_at,
      'cancelledAt', o.cancelled_at,
      'trackingCarrier', o.shipping_carrier,
      'trackingNumber', o.tracking_number,
      'lines', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'name', i.product_name,
          'quantity', i.quantity,
          'onOrder', i.fulfillment = 'on_order',
          'arrived', case when i.fulfillment = 'on_order' then i.arrived_at is not null end,
          'leadDaysMin', i.lead_days_min,
          'leadDaysMax', i.lead_days_max
        )) order by i.created_at, i.id)
          from public.online_order_items i
         where i.order_id = o.id
      ), '[]'::jsonb)
    ))
      from public.online_orders o, q
     where o.id = q.online_order_id and o.tenant_id = q.tenant_id)
  );
$function$;

create or replace function public.list_my_customer_quotes_v1(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(jsonb_agg(mine.item order by mine.requested_at desc), '[]'::jsonb)
    from (
      select q.requested_at, jsonb_strip_nulls(jsonb_build_object(
        'id', q.id,
        'number', q.quote_number,
        'status', q.status,
        'closedAs', case when public.customer_quote_answered_none_internal(q.id) then 'unavailable' end,
        'requestedAt', q.requested_at,
        'expiresAt', case when q.status = 'offered' then q.expires_at end,
        'lines', (select count(*) from public.customer_quote_lines l where l.quote_id = q.id),
        'total', (select o.total from public.customer_quote_offers o
                   where o.id = q.current_offer_id and o.status <> 'draft'),
        'notifyEmail', q.notify_email,
        'notifyWhatsapp', q.notify_whatsapp,
        'orderNumber', (select o.order_number from public.online_orders o
                         where o.id = q.online_order_id and o.tenant_id = q.tenant_id),
        'orderWaiting', case when q.online_order_id is not null
                              and public.customer_quote_order_waiting_internal(q.online_order_id)
                             then true end
      )) as item
        from public.customer_quotes q
        join public.customers c on c.id = q.customer_id and c.tenant_id = q.tenant_id
       where q.tenant_id = p_tenant_id
         and auth.uid() is not null
         and c.auth_user_id = auth.uid()
       order by q.requested_at desc
       limit 50
    ) mine;
$function$;

-- 4. Permisos ------------------------------------------------------------------------

revoke all on function public.customer_quote_answered_none_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.customer_quote_answer_none_v1(uuid, uuid, uuid, text) from public, anon, service_role;
grant execute on function public.customer_quote_answer_none_v1(uuid, uuid, uuid, text) to authenticated;

commit;
