-- Un pedido por transferencia no se queda esperando un clic (R-186).
--
-- Encendido, el cliente recibe la cuenta cuando alguien confirma el stock. Si
-- nadie lo hace, no la recibe nunca: peor que antes, cuando iba en el primer
-- correo. Tres cosas que faltaban para poder encenderlo:
--
--  1. Pasada una hora con el taller abierto, el reloj confirma solo, por el
--     mismo camino de la persona. Nadie miró el estante, así que pide una
--     unidad de sobra de cada cosa: de 162 conteos en que no quedaba nada, 106
--     decían 1. Lo que no puede confirmar avisa y queda en «Hoy».
--  2. «Listo para retirar» sale solo al pagar únicamente si una persona vio el
--     producto. Si lo confirmó el reloj, primero se prepara.
--  3. Quien compró con esto apagado ya tiene la cuenta: su página la sigue
--     mostrando y el reloj no le escribe. Confirmarlo sí se puede, y le llega
--     que hay stock.
begin;
set local lock_timeout = '5s';

alter table public.online_transfer_stock
  -- Al comprar se le dijo al cliente que esperara. Sin esto, ya tenía la cuenta.
  add column waiting_since timestamptz,
  -- Cuándo puede confirmarlo el reloj. Se vacía al confirmar, avisar o intentar.
  add column clock_at timestamptz,
  add column confirmed_by_clock boolean not null default false;
create index online_transfer_clock on public.online_transfer_stock(clock_at)
  where clock_at is not null;

-- El momento en que se cumplen [p_minutes] con el taller abierto desde
-- [p_from]. Nulo si en dos semanas no se juntan (o no hay horario escrito).
create function public.workshop_open_moment_internal(p_tenant_id uuid, p_from timestamptz, p_minutes integer)
returns timestamptz language sql stable security definer set search_path = pg_catalog, public as $$
  with spans as (
    select greatest(period.opens_at, p_from) as starts, period.closes_at as ends
      from public.workshop_open_periods_internal(p_tenant_id,
             (p_from at time zone 'UTC')::date - 1, (p_from at time zone 'UTC')::date + 14) period
     where period.closes_at > p_from
  ), running as (
    select starts, ends, coalesce(sum(extract(epoch from ends - starts))
             over (order by starts rows between unbounded preceding and 1 preceding), 0) as before
      from spans
  )
  select starts + make_interval(secs => (p_minutes * 60 - before)::double precision)
    from running
   where before + extract(epoch from ends - starts) >= p_minutes * 60
   order by starts
   limit 1
$$;

-- La cuenta de lo que falta, con [p_spare] unidades de sobra por producto.
do $patch$
declare src text := pg_get_functiondef('public.online_transfer_missing_internal(public.online_orders)'::regprocedure);
begin
  if (length(src) - length(replace(src, 'n.units - case when', ''))) / length('n.units - case when') <> 1
     or position('online_transfer_missing_internal(o online_orders)' in src) = 0 then
    raise exception 'Revisar online_transfer_missing_internal';
  end if;
  src := replace(src, 'online_transfer_missing_internal(o online_orders)',
                      'online_transfer_short_internal(o online_orders, p_spare integer)');
  execute replace(src, 'n.units - case when', 'n.units + p_spare - case when');
end
$patch$;
create or replace function public.online_transfer_missing_internal(o public.online_orders) returns jsonb
language sql stable security definer set search_path = pg_catalog, public as $$
  select public.online_transfer_short_internal(o, 0)
$$;

-- Lo que el reloj puede afirmar sin mirar el estante. Un comprobante que ya
-- llegó, leído o por leer, es de una persona: no se pide pagar dos veces.
create function public.online_transfer_clock_may_internal(o public.online_orders) returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select public.online_transfer_short_internal(o, 1) = '[]'::jsonb
     and not exists (
       select from public.online_order_items i
         left join public.products p on p.tenant_id = i.tenant_id and p.id = i.product_id
        where i.tenant_id = o.tenant_id and i.order_id = o.id
          and not coalesce(i.is_service, p.is_service, false)
          and (p.id is null or not coalesce(p.track_stock, true)
               or coalesce(i.purchase_treatment, p.purchase_treatment, 'inventory') = 'workshop_consumable'))
     and not exists (
       select from public.online_transfer_receipts r
        where r.tenant_id = o.tenant_id and r.order_id = o.id and r.state in ('queued', 'review'))
$$;

create function public.online_transfer_state_internal(o public.online_orders) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare
  s public.online_transfer_stock;
  mail uuid;
begin
  if public.online_transfer_mode_internal(o.tenant_id) <> 'live' or not public.online_transfer_applies_internal(o)
     or o.payment_status is distinct from 'pending' then
    return jsonb_build_object('active', false);
  end if;
  select * into s from public.online_transfer_stock where tenant_id = o.tenant_id and order_id = o.id;
  select r.message_id into mail from public.online_transfer_reviews_internal(o.tenant_id) r where r.order_id = o.id;
  return jsonb_build_object('active', true, 'confirmed_at', s.confirmed_at, 'notified_at', s.notified_at,
    'automatic', coalesce(s.confirmed_by_clock, false), 'missing', public.online_transfer_missing_internal(o),
    'review', mail is not null, 'review_mail_id', mail);
end
$$;

create or replace function public.get_online_order_transfer_v1(p_order_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare
  t uuid := public.user_tenant_id();
  o public.online_orders;
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  select * into strict o from public.online_orders where tenant_id = t and id = p_order_id;
  return public.online_transfer_state_internal(o);
end
$$;

-- El único camino que autoriza transferir. Sin persona es el reloj, que
-- repite adentro del bloqueo todo lo que le falta mirar.
create function public.online_transfer_confirm_internal(
  p_tenant_id uuid, p_order_id uuid, p_notify_shortage boolean, p_actor uuid
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  t uuid := p_tenant_id;
  o public.online_orders;
  state jsonb;
  clock boolean := p_actor is null;
  notify boolean := coalesce(p_notify_shortage, false) and not clock;
  kind text := case when notify then 'transfer_stock_missing' else 'transfer_stock_confirmed' end;
  ev uuid;
  at_time timestamptz;
begin
  select * into strict o from public.online_orders where tenant_id = t and id = p_order_id for update;
  state := public.online_transfer_state_internal(o);
  if state->>'active' <> 'true' or state->>'confirmed_at' is not null
     or (notify and state->>'notified_at' is not null) then return state; end if;

  -- Mismo orden de candados que reserva el carrito. El diagnóstico que
  -- abrió la ficha puede haber quedado obsoleto antes del clic.
  perform pg_advisory_xact_lock(hashtextextended('online_inventory_reservation:' || t, 0));
  perform p.id from public.products p
   where p.tenant_id = t and p.id in (
     select i.product_id from public.online_order_items i where i.tenant_id = t and i.order_id = o.id
     union all
     select c.component_product_id from public.online_order_items i
       join public.product_set_components c on c.tenant_id = t and c.set_product_id = i.product_id
      where i.tenant_id = t and i.order_id = o.id)
   order by p.id for update;
  state := public.online_transfer_state_internal(o);
  if state->>'active' <> 'true' or notify <> (jsonb_array_length(state->'missing') > 0) then
    return state; -- El aviso de faltantes jamás autoriza una transferencia.
  end if;
  if clock and (state->>'notified_at' is not null or not public.online_transfer_clock_may_internal(o)) then
    return state;
  end if;
  if not notify and (o.total is null or o.total <= 0 or o.sales_invoice_id is null or not exists (
      select from public.online_order_items i where i.tenant_id = t and i.order_id = o.id)) then
    raise exception 'transfer_order_incomplete' using errcode = '23514';
  end if;
  begin
    if not notify then perform public.online_transfer_reserve_internal(o); end if;
    at_time := clock_timestamp();
    insert into public.online_order_events(tenant_id, order_id, event_type, changed, result_version,
      actor_id, operation_key, request_snapshot, response_snapshot, occurred_at)
    values (t, o.id, kind, true, o.version, p_actor, kind || ':' || o.id,
      jsonb_strip_nulls(jsonb_build_object('notify_shortage', notify, 'source', case when clock then 'clock' end)),
      jsonb_build_object('missing', state->'missing'), at_time) returning id into ev;
    if not exists (select from public.transactional_email_outbox b where b.tenant_id = t
        and b.order_id = o.id and b.order_event_id = ev and b.message_kind = kind
        and b.state = 'pending' and b.delivery_mode = 'send' and b.render_payload ? 'transfer') then
      raise sqlstate 'P7001';
    end if;
    insert into public.online_transfer_stock as s (tenant_id, order_id, confirmed_at, notified_at, confirmed_by_clock)
    values (t, o.id, case when not notify then at_time end, case when notify then at_time end, clock)
    on conflict (tenant_id, order_id) do update
      set confirmed_at = coalesce(excluded.confirmed_at, s.confirmed_at),
          notified_at = coalesce(excluded.notified_at, s.notified_at),
          confirmed_by_clock = excluded.confirmed_by_clock, clock_at = null;
  exception when sqlstate 'P7001' then
    -- Revierte reserva, evento y cola juntos. Sigue visible en Hoy.
    return state || jsonb_build_object('error', 'email_unavailable');
  end;
  return public.online_transfer_state_internal(o);
end
$$;

create or replace function public.confirm_online_order_stock_v1(p_order_id uuid, p_notify_shortage boolean default false)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare t uuid := public.user_tenant_id();
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  return public.online_transfer_confirm_internal(t, p_order_id, p_notify_shortage, auth.uid());
end
$$;

-- Lo que se le dijo al cliente al comprar queda escrito con la compra.
create or replace function public.online_transfer_shadow_internal() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
declare o public.online_orders; missing jsonb; mode text;
begin
  if new.request_snapshot->>'source' = 'customer_quote' then return new; end if;
  select * into o from public.online_orders where tenant_id = new.tenant_id and id = new.order_id;
  if not public.online_transfer_applies_internal(o) or o.payment_status is distinct from 'pending' then return new; end if;
  mode := public.online_transfer_mode_internal(o.tenant_id);
  if mode = 'live' then
    insert into public.online_transfer_stock(tenant_id, order_id, waiting_since, clock_at)
      values (o.tenant_id, o.id, clock_timestamp(),
              public.workshop_open_moment_internal(o.tenant_id, clock_timestamp(), 60))
      on conflict do nothing;
  elsif mode = 'shadow' then
    begin
      missing := public.online_transfer_missing_internal(o);
      insert into public.online_transfer_stock(tenant_id, order_id, shadow_at, shadow_missing)
        values (o.tenant_id, o.id, case when missing = '[]'::jsonb then clock_timestamp() end, missing)
        on conflict do nothing;
    exception when others then
      insert into public.online_transfer_stock(tenant_id, order_id, shadow_failure)
        values (o.tenant_id, o.id, sqlstate) on conflict do nothing;
    end;
  end if;
  return new;
exception when others then
  raise warning 'online_transfer_shadow: %', sqlstate;
  return new;
end
$$;

-- «Ya puede retirar» lo promete quien vio el producto.
create or replace function public.online_transfer_ready_now_internal(o public.online_orders) returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select coalesce(o.delivery_type = 'pickup' and o.status in ('confirmed', 'processing')
     and o.payment_status = 'paid' and o.manual_payment_id is not null
     and public.online_transfer_mode_internal(o.tenant_id) = 'live'
     and public.online_transfer_applies_internal(o)
     and exists (select from public.online_transfer_stock s
          where s.tenant_id = o.tenant_id and s.order_id = o.id
            and s.confirmed_at is not null and not s.confirmed_by_clock)
     and exists (select from public.sales_invoices i
          where i.tenant_id = o.tenant_id and i.id = o.sales_invoice_id
            and lower(i.status) in ('paid', 'pagado', 'pagada') and coalesce(i.balance, i.total) = 0), false)
$$;

create or replace function public.agent_today_transfers_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table(item_key text, kind text, grp text, audience text, rank numeric,
              sort_at timestamptz, fresh_at timestamptz, data jsonb)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
begin
  if public.online_transfer_mode_internal(p_tenant_id) <> 'live' then return; end if;
  return query
    select 'web:' || o.id || ':' || action.kind, action.kind, 'first'::text, 'shop'::text, 10::numeric,
       action.since, greatest(action.since, s.notified_at, o.updated_at),
       jsonb_strip_nulls(jsonb_build_object(
        'customer', jsonb_build_object('id', o.customer_id, 'name', o.customer_name),
        'web', jsonb_build_object('id', o.id, 'number', o.order_number, 'total', o.total,
                                  'delivery', o.delivery_type, 'since', action.since)))
      from public.online_orders o
      left join public.online_transfer_stock s on s.tenant_id = p_tenant_id and s.order_id = o.id
      left join public.online_transfer_reviews_internal(p_tenant_id) r on r.order_id = o.id
      cross join lateral (select
        case when r.message_id is not null then 'web_receipt'
             when s.confirmed_at is null then 'web_stock' else 'web_transfer' end as kind,
        coalesce(r.received_at, s.confirmed_at, o.created_at) as since) action
     where o.tenant_id = p_tenant_id and o.payment_status = 'pending'
       and public.online_transfer_applies_internal(o)
       and (action.kind <> 'web_transfer' or action.since + interval '24 hours' <= p_now);
end
$$;

do $patch$
declare spec record; src text;
begin
  for spec in select * from (values
    -- Quien compró con la cuenta a la vista la sigue viendo.
    ('public.online_transfer_public_internal(public.online_orders)',
     $old$  kind := case when o.payment_status='pending' then$old$,
     $new$  if o.payment_status='pending' and s.waiting_since is null and s.confirmed_at is null then return '{}'; end if;
  kind := case when o.payment_status='pending' then$new$),
    -- Un pago que cerró el servidor no lo hizo nadie del taller: se avisa,
    -- como el de Mercado Pago.
    ('public.create_online_order_paid_erp_notification()',
     $old$  if new.payment_method is distinct from 'mercadopago'
     or new.payment_status$old$,
     $new$  if (new.payment_method is distinct from 'mercadopago'
       and not (auth.uid() is null and lower(new.payment_method) in ('transfer', 'transferencia', 'bank_transfer')))
     or new.payment_status$new$),
    ('public.work_workers_internal()', $old$    'transactional_email',$old$,
     $new$    'transactional_email',
    'web_transfers',$new$),
    ('public.work_next_due_internal(text,timestamptz)', $old$    when 'whatsapp_outbox' then$old$,
     $new$    when 'web_transfers' then
      return public.online_transfers_next_due_internal(p_now);
    when 'whatsapp_outbox' then$new$),
    ('public.work_run_internal(text)', $old$    when 'whatsapp_outbox' then$old$,
     $new$    when 'web_transfers' then
      return public.online_transfers_run_internal(clock_timestamp());
    when 'whatsapp_outbox' then$new$)
  ) as x(fn, anchor, replacement)
  loop
    src := pg_get_functiondef(spec.fn::regprocedure);
    if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
      raise exception 'Revisar % antes de encender las transferencias', spec.fn;
    end if;
    execute replace(src, spec.anchor, spec.replacement);
  end loop;
end
$patch$;

create function public.online_transfers_next_due_internal(p_now timestamptz) returns timestamptz
language sql stable security definer set search_path = pg_catalog, public as $$
  select min(s.clock_at) from public.online_transfer_stock s where s.clock_at is not null
$$;

-- Un intento por pedido. Una falla técnica se repite a los diez minutos, un
-- día como máximo; lo que no corresponde confirmar pasa a una persona.
create function public.online_transfers_run_internal(p_now timestamptz) returns jsonb
language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  due record;
  state jsonb;
  done integer := 0;
  held integer := 0;
begin
  update public.online_transfer_stock s set clock_at = null where s.clock_at <= p_now and s.confirmed_at is not null;
  for due in select s.tenant_id, s.order_id, s.waiting_since from public.online_transfer_stock s
              where s.clock_at <= p_now order by s.clock_at, s.order_id limit 20
  loop
    begin
      state := public.online_transfer_confirm_internal(due.tenant_id, due.order_id, false, null);
    exception when others then
      raise warning 'online_transfers_run: %', sqlstate;
      update public.online_transfer_stock s
         set clock_at = case when due.waiting_since > p_now - interval '1 day' then p_now + interval '10 minutes' end
       where s.tenant_id = due.tenant_id and s.order_id = due.order_id;
      continue;
    end;
    if state->>'automatic' = 'true' and state->>'confirmed_at' is not null then
      done := done + 1;
      continue;
    end if;
    update public.online_transfer_stock s set clock_at = null
     where s.tenant_id = due.tenant_id and s.order_id = due.order_id;
    continue when state->>'active' <> 'true' or state->>'confirmed_at' is not null;
    held := held + 1;
    insert into public.erp_notifications(tenant_id, type, title, body, route, entity_type, entity_id, severity, data)
      select o.tenant_id, 'online_order_waiting', 'Pedido web sin confirmar',
             concat_ws(' · ', o.order_number, nullif(btrim(o.customer_name), ''),
                       '$' || replace(to_char(o.total, 'FM999,999,999,990'), ',', '.'),
                       case when jsonb_array_length(state->'missing') > 0 then 'falta stock'
                            when public.online_transfer_short_internal(o, 1) <> '[]'::jsonb then 'queda la última'
                            else 'por revisar' end),
             '/website/orders?order=' || o.id, 'online_order', o.id, 'warning',
             jsonb_build_object('order_id', o.id, 'order_number', o.order_number)
        from public.online_orders o where o.tenant_id = due.tenant_id and o.id = due.order_id
      on conflict (tenant_id, type, entity_type, entity_id) do nothing;
  end loop;
  return jsonb_build_object('confirmed', done, 'held', held);
end
$$;

-- Qué necesita el pedido, para el aviso del teléfono.
create function public.online_order_waits_for_stock_v1(p_order_id uuid) returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select coalesce((select state->>'active' = 'true' and state->>'confirmed_at' is null
    from public.online_orders o cross join lateral public.online_transfer_state_internal(o) state
   where o.id = p_order_id), false)
$$;

create trigger work_wake_web_transfers after insert or update of clock_at on public.online_transfer_stock
  for each row when (new.clock_at is not null) execute function public.work_wake_from_row('web_transfers');

revoke all on function public.workshop_open_moment_internal(uuid, timestamptz, integer),
  public.online_transfer_short_internal(public.online_orders, integer),
  public.online_transfer_clock_may_internal(public.online_orders),
  public.online_transfer_state_internal(public.online_orders),
  public.online_transfer_confirm_internal(uuid, uuid, boolean, uuid),
  public.online_transfers_next_due_internal(timestamptz),
  public.online_transfers_run_internal(timestamptz),
  public.online_order_waits_for_stock_v1(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.online_order_waits_for_stock_v1(uuid) to service_role;

commit;
