-- Los pedidos de Mercado Pago, como en cualquier tienda seria (dueño, 2026-12-01).
--
-- WEB-26-00023 quedó días en «Pago pendiente · Esperando que el cliente pague»
-- aunque su enlace de pago venció a los 30 minutos sin pago, y al cliente le
-- había llegado «Recibimos tu pedido» antes de pagar. El dueño: «Hazlo como
-- chucha lo hacen todas las empresas… propón algo serio». Así funcionan
-- Shopify y WooCommerce con un pago en línea:
--
--   * El cliente sabe de nosotros una vez, cuando el pago está aprobado: el
--     correo «Confirmamos tu compra» (`payment_confirmed`, con los productos,
--     la entrega y el total pagado). Un pedido de Mercado Pago ya no manda
--     «Recibimos tu pedido» al crearse, ni la anulación de un pedido que nunca
--     se pagó. La transferencia sigue igual: ahí el pedido existe antes del
--     pago. Tampoco nace el aviso «Nueva venta online» en el ERP para un
--     pedido de Mercado Pago sin pagar: el pago trae «Venta online pagada».
--
--   * Un pedido que nadie pagó se cierra solo cuando termina su plazo de pago
--     (el enlace vencido hace 10 minutos y la reserva de stock ya devuelta),
--     sin correo al cliente. Antes de cerrarlo, el trabajador de Mercado Pago
--     le pregunta a Mercado Pago por los pagos de ese pedido (conciliación):
--     un pago aprobado se registra aunque su aviso se haya perdido, uno en
--     revisión hace esperar, y sólo sin ninguno el pedido se anula con el
--     motivo «Sin pago». El pedido de una cotización no cambia: lo gobierna
--     su cotización, y su «Recibimos tu pedido» es el aviso de que se aceptó.
--
-- Piezas, todas del servicio:
--   * `online_order_payment_settlements`: cada revisión de un pedido sin
--     pagar (arriendo, reintentos, qué dijo Mercado Pago).
--   * `claim_mercadopago_order_settlements_v1`: los pedidos cuyo plazo
--     terminó, con sus referencias de pago.
--   * `complete_mercadopago_order_settlement_v1`: el veredicto de la
--     conciliación; con «ninguno», cierra el pedido
--     (`private.close_unpaid_mercadopago_order_v1`), que vuelve a comprobar
--     todo bajo bloqueo.

create table public.online_order_payment_settlements (
  order_id uuid primary key
    references public.online_orders(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  state text not null
    check (state in ('checking', 'retry', 'in_review', 'closed', 'paid', 'skipped')),
  attempt_count integer not null default 0 check (attempt_count >= 0),
  next_attempt_at timestamptz not null default clock_timestamp(),
  lease_token uuid,
  lease_owner text
    check (lease_owner is null or length(lease_owner) between 1 and 160),
  lease_expires_at timestamptz,
  checked_at timestamptz,
  provider_payments jsonb not null default '[]'::jsonb
    check (jsonb_typeof(provider_payments) = 'array'),
  last_error text check (last_error is null or length(last_error) <= 200),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (state <> 'checking' or (lease_token is not null and lease_expires_at is not null))
);

comment on table public.online_order_payment_settlements is
  'Each check of an unpaid Mercado Pago order against Mercado Pago before it closes by itself (20261201120000). Service only.';

create index online_order_payment_settlements_due_idx
  on public.online_order_payment_settlements (next_attempt_at)
  where state in ('retry', 'in_review');

alter table public.online_order_payment_settlements enable row level security;
revoke all on public.online_order_payment_settlements from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- The orders whose payment window is over.
-- ---------------------------------------------------------------------------
create or replace function public.claim_mercadopago_order_settlements_v1(
  p_worker_id text,
  p_limit integer default 5,
  p_lease_seconds integer default 120
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_order record;
  v_token uuid;
  v_references text[];
  v_claims jsonb := '[]'::jsonb;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'Only the payment worker settles orders'
      using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_worker_id, '')), '') is null
     or length(btrim(p_worker_id)) > 160
     or p_limit is null or p_limit not between 1 and 20
     or p_lease_seconds is null or p_lease_seconds not between 30 and 600 then
    raise exception 'Invalid settlement claim'
      using errcode = '22023';
  end if;

  for v_order in
    select o.id, o.tenant_id
      from public.online_orders o
      left join public.online_order_payment_settlements s
        on s.order_id = o.id
     where o.payment_method = 'mercadopago'
       and o.status = 'pending'
       and o.payment_status in ('pending', 'failed')
       and o.paid_at is null
       and o.sales_invoice_id is null
       and o.created_at <= v_now - interval '40 minutes'
       and (
         s.order_id is null
         or (s.state in ('retry', 'in_review') and s.next_attempt_at <= v_now)
         or (s.state = 'checking' and s.lease_expires_at <= v_now)
       )
       and not exists (
         select 1
           from public.customer_quotes quote
          where quote.online_order_id = o.id
            and quote.tenant_id = o.tenant_id
       )
       -- The link is over: none is being created, none expires within the
       -- last ten minutes or later (a late payment notice still has time).
       and not exists (
         select 1
           from public.online_order_payment_preferences preference
          where preference.order_id = o.id
            and preference.tenant_id = o.tenant_id
            and (
              preference.state = 'creating'
              or preference.expires_at > v_now - interval '10 minutes'
            )
       )
       and not exists (
         select 1
           from public.online_order_inventory_reservations reservation
          where reservation.order_id = o.id
            and reservation.tenant_id = o.tenant_id
            and reservation.state in ('active', 'consuming')
       )
     order by o.created_at, o.id
     limit p_limit
     for update of o skip locked
  loop
    v_token := gen_random_uuid();

    insert into public.online_order_payment_settlements as settlement (
      order_id, tenant_id, state, attempt_count, lease_token, lease_owner,
      lease_expires_at, updated_at
    ) values (
      v_order.id, v_order.tenant_id, 'checking', 1, v_token, btrim(p_worker_id),
      v_now + make_interval(secs => p_lease_seconds), v_now
    )
    on conflict on constraint online_order_payment_settlements_pkey do update
      set state = 'checking',
          attempt_count = settlement.attempt_count + 1,
          lease_token = excluded.lease_token,
          lease_owner = excluded.lease_owner,
          lease_expires_at = excluded.lease_expires_at,
          updated_at = excluded.updated_at;

    -- Every generation's reference, and the order itself (the references of
    -- the oldest checkouts were the bare order id).
    select coalesce(
             array_agg(distinct preference.external_reference)
               filter (where nullif(btrim(preference.external_reference), '') is not null),
             '{}'::text[]
           )
      into v_references
      from public.online_order_payment_preferences preference
     where preference.order_id = v_order.id
       and preference.tenant_id = v_order.tenant_id;

    v_claims := v_claims || jsonb_build_array(jsonb_build_object(
      'order_id', v_order.id,
      'tenant_id', v_order.tenant_id,
      'lease_token', v_token,
      'external_references', to_jsonb(v_references || array[v_order.id::text])
    ));
  end loop;

  return v_claims;
end;
$$;

revoke all on function public.claim_mercadopago_order_settlements_v1(text, integer, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.claim_mercadopago_order_settlements_v1(text, integer, integer)
  to service_role;

-- ---------------------------------------------------------------------------
-- Closing an order nobody paid. Every condition is checked again under the
-- order's lock: a payment that arrived meanwhile always wins.
-- ---------------------------------------------------------------------------
create or replace function private.close_unpaid_mercadopago_order_v1(
  p_order_id uuid,
  p_tenant_id uuid,
  p_provider_payments jsonb
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.online_orders%rowtype;
begin
  select * into v_order
    from public.online_orders
   where id = p_order_id
     and tenant_id = p_tenant_id
   for update;

  if not found
     or v_order.payment_method is distinct from 'mercadopago'
     or v_order.status is distinct from 'pending'
     or v_order.payment_status not in ('pending', 'failed')
     or v_order.paid_at is not null
     or v_order.sales_invoice_id is not null
     or exists (
       select 1
         from public.customer_quotes quote
        where quote.online_order_id = p_order_id
          and quote.tenant_id = p_tenant_id
     ) then
    return 'not_pending';
  end if;

  -- The customer came back for a new link, the stock is held again, or a
  -- payment exists whose last word is not a refusal: not now.
  if exists (
       select 1
         from public.online_order_payment_preferences preference
        where preference.order_id = p_order_id
          and preference.tenant_id = p_tenant_id
          and (
            preference.state = 'creating'
            or preference.expires_at > clock_timestamp()
          )
     )
     or exists (
       select 1
         from public.online_order_inventory_reservations reservation
        where reservation.order_id = p_order_id
          and reservation.tenant_id = p_tenant_id
          and reservation.state in ('active', 'consuming')
     )
     or exists (
       select 1
         from (
           select distinct on (payment_event.external_payment_id)
                  payment_event.provider_status
             from public.sales_channel_payment_events payment_event
            where payment_event.tenant_id = p_tenant_id
              and payment_event.provider = 'mercadopago'
              and payment_event.order_id = p_order_id
            order by payment_event.external_payment_id, payment_event.id desc
         ) latest
        where latest.provider_status in (
          'approved', 'authorized', 'in_process', 'pending', 'in_mediation'
        )
     ) then
    return 'busy';
  end if;

  perform set_config(
    'app.online_order_operation_key',
    'mercadopago_unpaid_close:' || p_order_id::text,
    true
  );
  perform set_config(
    'app.online_order_request_snapshot',
    jsonb_build_object(
      'source', 'mercadopago_settlement',
      'reason', 'payment_window_expired',
      'provider_payments', coalesce(p_provider_payments, '[]'::jsonb)
    )::text,
    true
  );

  update public.online_orders
     set status = 'cancelled',
         cancelled_at = clock_timestamp(),
         cancelled_reason = 'Sin pago: venció el plazo para pagar con Mercado Pago y Mercado Pago no tiene ningún pago aprobado de este pedido.',
         cancelled_by = null,
         refund_amount = 0,
         refunded_at = null,
         updated_at = clock_timestamp()
   where id = p_order_id
     and tenant_id = p_tenant_id;

  perform set_config('app.online_order_operation_key', '', true);
  perform set_config('app.online_order_request_snapshot', '', true);
  return 'closed';
end;
$$;

revoke all on function private.close_unpaid_mercadopago_order_v1(uuid, uuid, jsonb)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- The verdict of one check.
-- ---------------------------------------------------------------------------
create or replace function public.complete_mercadopago_order_settlement_v1(
  p_order_id uuid,
  p_lease_token uuid,
  p_verdict text,
  p_provider_payments jsonb default '[]'::jsonb,
  p_error text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_settlement public.online_order_payment_settlements%rowtype;
  v_payments jsonb;
  v_close text;
  v_state text;
begin
  if coalesce(auth.jwt()->>'role', auth.role(), '') <> 'service_role' then
    raise exception 'Only the payment worker settles orders'
      using errcode = '42501';
  end if;
  if p_order_id is null or p_lease_token is null
     or p_verdict is null or p_verdict not in ('none', 'paid', 'in_review', 'retry')
     or p_provider_payments is null
     or jsonb_typeof(p_provider_payments) <> 'array'
     or jsonb_array_length(p_provider_payments) > 50 then
    raise exception 'Invalid settlement verdict'
      using errcode = '22023';
  end if;

  -- What Mercado Pago had, reduced to identifiers and states.
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', left(item->>'id', 40),
           'status', left(item->>'status', 40)
         )), '[]'::jsonb)
    into v_payments
    from jsonb_array_elements(p_provider_payments) item
   where jsonb_typeof(item) = 'object';

  select * into v_settlement
    from public.online_order_payment_settlements
   where order_id = p_order_id
   for update;

  if not found
     or v_settlement.state <> 'checking'
     or v_settlement.lease_token is distinct from p_lease_token then
    return jsonb_build_object('accepted', false, 'reason', 'lease_lost');
  end if;

  if p_verdict = 'none' then
    v_close := private.close_unpaid_mercadopago_order_v1(
      p_order_id, v_settlement.tenant_id, v_payments
    );
    v_state := case v_close
      when 'closed' then 'closed'
      when 'busy' then 'retry'
      else 'skipped'
    end;
  elsif p_verdict = 'paid' then
    v_state := 'paid';
  elsif p_verdict = 'in_review' then
    v_state := 'in_review';
  else
    v_state := 'retry';
  end if;

  update public.online_order_payment_settlements
     set state = v_state,
         lease_token = null,
         lease_owner = null,
         lease_expires_at = null,
         checked_at = case when p_verdict = 'retry' then checked_at else v_now end,
         provider_payments = case
           when p_verdict = 'retry' then provider_payments
           else v_payments
         end,
         last_error = case
           when p_verdict = 'retry'
             then left(coalesce(nullif(btrim(coalesce(p_error, '')), ''), 'retry'), 200)
           when v_close = 'busy' then 'busy'
           else null
         end,
         next_attempt_at = case
           when v_state = 'in_review' then v_now + interval '30 minutes'
           when v_close = 'busy' then v_now + interval '10 minutes'
           when v_state = 'retry' then v_now + least(
             interval '6 hours',
             interval '5 minutes' * power(2, least(greatest(attempt_count - 1, 0), 7))
           )
           else next_attempt_at
         end,
         updated_at = v_now
   where order_id = p_order_id;

  return jsonb_build_object(
    'accepted', true,
    'state', v_state,
    'closed', v_close = 'closed'
  );
end;
$$;

revoke all on function public.complete_mercadopago_order_settlement_v1(uuid, uuid, text, jsonb, text)
  from public, anon, authenticated, service_role;
grant execute on function public.complete_mercadopago_order_settlement_v1(uuid, uuid, text, jsonb, text)
  to service_role;

-- ---------------------------------------------------------------------------
-- The customer's emails: a Mercado Pago order speaks once it is paid.
-- (Body of 20261103010000 with the two Mercado Pago conditions.)
-- ---------------------------------------------------------------------------
create or replace function public.enqueue_transactional_email_from_order_event_id(p_event_id uuid)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  v_event public.online_order_events%rowtype;
  v_order public.online_orders%rowtype;
  v_tenant public.tenants%rowtype;
  v_settings public.transactional_email_settings%rowtype;
  v_message_kind text;
  v_subject text;
  v_recipient text;
  v_source_event_key text;
  v_idempotency_key text;
  v_delivery_mode text := 'dry_run';
  v_state text := 'pending';
  v_suppression_reason text;
  v_shipment public.online_order_shipments%rowtype;
  v_payload jsonb;
  v_outbox_id uuid;
  v_quote_order boolean;
  v_never_paid_mercadopago boolean;
begin
  select * into v_event
  from public.online_order_events
  where id = p_event_id;

  if not found or not coalesce(v_event.changed, false) then
    return null;
  end if;

  select * into v_order
  from public.online_orders
  where id = v_event.order_id
    and tenant_id = v_event.tenant_id;

  if not found then
    raise exception 'Online order event % has no matching order', p_event_id;
  end if;

  -- An online payment the customer never completed is not a purchase: no
  -- «recibimos tu pedido» before paying, no cancellation after (20261201120000).
  -- A quote's order keeps its «recibimos tu pedido»: it is the notice that
  -- the quote was accepted, and its quote governs it (20261103010000).
  v_quote_order := exists (
    select 1
      from public.customer_quotes q
     where q.online_order_id = v_order.id
       and q.tenant_id = v_order.tenant_id
  );
  v_never_paid_mercadopago := v_order.payment_method = 'mercadopago'
    and not v_quote_order
    and v_order.paid_at is null
    and v_order.payment_status in ('pending', 'failed');

  v_message_kind := case
    when v_event.event_type = 'order_created'
      and (v_order.payment_method is distinct from 'mercadopago' or v_quote_order)
      then 'order_received'
    when v_event.event_type = 'payment_transition'
      and v_event.to_payment_status = 'paid'
      and v_order.payment_status = 'paid' then 'payment_confirmed'
    when v_event.event_type = 'payment_transition'
      and v_event.to_payment_status = 'refunded'
      and v_order.payment_status = 'refunded'
      and v_order.refunded_at is not null
      and coalesce(v_order.refund_amount, 0) > 0 then 'refund_completed'
    when v_event.event_type = 'status_transition'
      and v_event.to_status = 'processing'
      and v_order.status = 'processing' then 'processing'
    when v_event.event_type = 'status_transition'
      and v_event.to_status = 'ready_for_pickup'
      and v_order.status = 'ready_for_pickup' then 'ready_for_pickup'
    when v_event.event_type = 'status_transition'
      and v_event.to_status = 'shipped'
      and v_order.status = 'shipped' then 'shipped'
    when v_event.event_type = 'status_transition'
      and v_event.to_status = 'delivered'
      and v_order.status = 'delivered' then 'delivered'
    when v_event.event_type = 'status_transition'
      and v_event.to_status = 'cancelled'
      and v_order.status = 'cancelled'
      and not v_never_paid_mercadopago then 'cancelled'
    else null
  end;

  -- There are intentionally no automatic payment_voucher_available or
  -- tax_document_issued branches. A Mercado Pago status is payment evidence,
  -- not by itself an immutable official voucher artifact, and internal
  -- sales_invoices are not Chilean DTE evidence.
  if v_message_kind is null then
    return null;
  end if;

  -- El cliente de una cotización eligió por dónde le avisamos: si no eligió
  -- correo, su pedido no le manda los correos de avance. Cancelación y
  -- reembolso salen igual: son su plata (20261103010000).
  if v_message_kind not in ('cancelled', 'refund_completed') and exists (
    select 1
      from public.customer_quotes q
     where q.online_order_id = v_order.id
       and q.tenant_id = v_order.tenant_id
       and not q.notify_email
  ) then
    return null;
  end if;

  v_recipient := lower(btrim(coalesce(v_order.customer_email, '')));
  if v_recipient !~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    return null;
  end if;

  select * into v_tenant
  from public.tenants
  where id = v_order.tenant_id;

  select * into v_settings
  from public.transactional_email_settings
  where tenant_id = v_order.tenant_id;

  if found and v_settings.enabled and v_settings.delivery_mode = 'send' then
    v_delivery_mode := 'send';
  end if;

  if v_message_kind = 'shipped' then
    select shipment.* into v_shipment
      from public.online_order_shipments shipment
     where shipment.tenant_id = v_order.tenant_id
       and shipment.order_id = v_order.id
     order by shipment.created_at desc
     limit 1;
  end if;

  v_subject := public.transactional_email_subject(v_message_kind, v_order.order_number);
  v_payload := public.transactional_email_render_payload(v_order, v_message_kind, v_shipment);

  v_source_event_key := 'online_order_event:' || v_event.id::text;
  v_idempotency_key := 'txn-email:v1:' || encode(extensions.digest(
    convert_to(
      v_event.tenant_id::text || ':' || v_event.order_id::text || ':' ||
      v_source_event_key || ':' || v_message_kind || ':' || v_recipient,
      'UTF8'
    ),
    'sha256'
  ), 'hex');

  select suppression.reason into v_suppression_reason
  from public.transactional_email_suppressions suppression
  where suppression.tenant_id = v_event.tenant_id
    and suppression.email_sha256 = encode(
      extensions.digest(convert_to(v_recipient, 'UTF8'), 'sha256'),
      'hex'
    )
    and suppression.lifted_at is null
  order by suppression.suppressed_at desc
  limit 1;

  if v_suppression_reason is not null then
    v_state := 'suppressed';
  end if;

  insert into public.transactional_email_outbox (
    tenant_id,
    order_id,
    order_event_id,
    source_event_key,
    message_kind,
    template_key,
    template_version,
    recipient_email,
    recipient_name,
    sender_name,
    sender_email,
    reply_to_email,
    subject,
    render_payload,
    idempotency_key,
    delivery_mode,
    state,
    suppression_reason
  ) values (
    v_event.tenant_id,
    v_event.order_id,
    v_event.id,
    v_source_event_key,
    v_message_kind,
    v_message_kind,
    1,
    v_recipient,
    nullif(btrim(v_order.customer_name), ''),
    nullif(btrim(coalesce(v_settings.from_name, v_tenant.shop_name)), ''),
    nullif(lower(btrim(v_settings.from_email)), ''),
    nullif(lower(btrim(v_settings.reply_to_email)), ''),
    v_subject,
    v_payload,
    v_idempotency_key,
    v_delivery_mode,
    v_state,
    v_suppression_reason
  )
  on conflict (idempotency_key) do nothing
  returning id into v_outbox_id;

  if v_outbox_id is null then
    select id into v_outbox_id
    from public.transactional_email_outbox
    where idempotency_key = v_idempotency_key;
  end if;

  return v_outbox_id;
end;
$function$;

-- The payment email is the purchase confirmation: for Mercado Pago it is the
-- first and only one before the order moves.
create or replace function public.transactional_email_subject(
  p_message_kind text,
  p_order_number text
)
returns text
language sql
immutable
set search_path to 'public'
as $function$
  select case p_message_kind
    when 'order_received' then format('Recibimos tu pedido %s', p_order_number)
    when 'payment_confirmed' then format('Confirmamos tu compra %s', p_order_number)
    when 'processing' then format('Estamos preparando tu pedido %s', p_order_number)
    when 'ready_for_pickup' then format('Tu pedido %s está listo para retiro', p_order_number)
    when 'shipped' then format('Tu pedido %s ya fue enviado', p_order_number)
    when 'delivered' then format('Tu pedido %s fue entregado', p_order_number)
    when 'cancelled' then format('Actualización de tu pedido %s', p_order_number)
    when 'refund_completed' then format('Reembolso completado · %s', p_order_number)
  end;
$function$;

-- ---------------------------------------------------------------------------
-- The ERP's «Nueva venta online»: a Mercado Pago order becomes a sale when it
-- is paid, and then «Venta online pagada» says so.
-- ---------------------------------------------------------------------------
create or replace function public.create_online_order_erp_notification()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_body text;
begin
  if NEW.payment_method = 'mercadopago'
     and NEW.payment_status is distinct from 'paid' then
    return NEW;
  end if;

  v_body := coalesce(nullif(NEW.order_number, ''), 'Pedido web')
    || ' · '
    || coalesce(nullif(NEW.customer_name, ''), 'Cliente');

  if coalesce(NEW.total, 0) > 0 then
    v_body := v_body || ' · $' || trim(to_char(NEW.total, 'FM999G999G999G990'));
  end if;

  insert into public.erp_notifications (
    tenant_id,
    type,
    title,
    body,
    route,
    entity_type,
    entity_id,
    severity,
    data
  ) values (
    NEW.tenant_id,
    'online_order_created',
    'Nueva venta online',
    v_body,
    '/website/orders?order=' || NEW.id::text,
    'online_order',
    NEW.id,
    'success',
    jsonb_build_object(
      'order_id', NEW.id,
      'order_number', NEW.order_number,
      'customer_name', NEW.customer_name,
      'total', NEW.total,
      'payment_status', NEW.payment_status,
      'delivery_type', NEW.delivery_type
    )
  ) on conflict (tenant_id, type, entity_type, entity_id) do update
    set title = excluded.title,
        body = excluded.body,
        route = excluded.route,
        severity = excluded.severity,
        data = excluded.data,
        read_at = null,
        updated_at = now();

  return NEW;
end;
$function$;
