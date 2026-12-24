-- Un pedido por confirmar lo dice en todas partes.
--
-- WEB-26-00027 llevaba más de un día sin que nadie lo confirmara. «Hoy» lo
-- mostraba primero, pero la lista de pedidos decía «Esperando transferencia»,
-- con «Por atender» en cero, y el pedido citado en el asistente, «Confirmado»:
-- el dueño creyó que ya estaba. Qué le falta a un pedido por transferencia vivía
-- dentro de la consulta de «Hoy». Ahora esa regla tiene nombre y la preguntan
-- «Hoy», la lista, el chat y el asistente.
begin;
set local lock_timeout = '5s';

create function public.online_transfer_waits_internal(p_tenant_id uuid)
returns table(order_id uuid, kind text, since timestamptz)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
begin
  if public.online_transfer_mode_internal(p_tenant_id) <> 'live' then return; end if;
  return query
    select o.id,
       case when r.message_id is not null then 'web_receipt'
            when s.confirmed_at is null then 'web_stock' else 'web_transfer' end,
       coalesce(r.received_at, s.confirmed_at, o.created_at)
      from public.online_orders o
      left join public.online_transfer_stock s on s.tenant_id = p_tenant_id and s.order_id = o.id
      left join public.online_transfer_reviews_internal(p_tenant_id) r on r.order_id = o.id
     where o.tenant_id = p_tenant_id and o.payment_status = 'pending'
       and public.online_transfer_applies_internal(o);
end
$$;
comment on function public.online_transfer_waits_internal(uuid) is
  'Qué le falta a cada pedido por transferencia: web_stock, que el taller lo confirme; web_receipt, revisar su comprobante; web_transfer, que llegue la plata.';

create or replace function public.agent_today_transfers_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table(item_key text, kind text, grp text, audience text, rank numeric,
              sort_at timestamptz, fresh_at timestamptz, data jsonb)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
begin
  return query
    select 'web:' || o.id || ':' || w.kind, w.kind, 'first'::text, 'shop'::text,
       case w.kind when 'web_transfer' then 10 else 1 end::numeric,
       w.since, greatest(w.since, s.notified_at, o.updated_at),
       jsonb_strip_nulls(jsonb_build_object(
        'customer', jsonb_build_object('id', o.customer_id, 'name', o.customer_name),
        'web', jsonb_build_object('id', o.id, 'number', o.order_number, 'total', o.total,
                                  'what', public.online_order_what_internal(o.id),
                                  'delivery', o.delivery_type, 'since', w.since)))
      from public.online_transfer_waits_internal(p_tenant_id) w
      join public.online_orders o on o.tenant_id = p_tenant_id and o.id = w.order_id
      left join public.online_transfer_stock s on s.tenant_id = p_tenant_id and s.order_id = o.id
     where w.kind <> 'web_transfer' or w.since + interval '24 hours' <= p_now;
end
$$;

-- Lo que la lista de pedidos no puede saber leyendo sólo el pedido.
create function public.online_orders_waiting_v1() returns table(order_id uuid, kind text)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare t uuid := public.user_tenant_id();
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  return query select w.order_id, w.kind from public.online_transfer_waits_internal(t) w;
end
$$;

-- En qué va un pedido, con las palabras de la lista. `status` sólo dice que la
-- compra se recibió: nace «confirmed» sin que nadie haya mirado el estante.
create function public.online_order_step_internal(o public.online_orders) returns text
language sql stable security definer set search_path = pg_catalog, public as $$
  select case
    when o.status = 'cancelled' then 'Anulado'
    when o.status = 'delivered' then 'Entregado'
    when o.status = 'shipped' then 'Despachado'
    when o.status = 'ready_for_pickup' then 'Para retirar'
    when o.payment_status = 'paid' then case o.status when 'processing' then 'En preparación' else 'Por preparar' end
    when o.payment_status = 'refunded' then 'Reembolsado'
    when o.payment_status = 'failed' then 'Pago rechazado'
    else coalesce(
      (select case w.kind when 'web_stock' then 'Por confirmar' when 'web_receipt' then 'Comprobante por revisar' end
         from public.online_transfer_waits_internal(o.tenant_id) w where w.order_id = o.id),
      case when lower(btrim(o.payment_method)) in ('transfer', 'transferencia', 'bank_transfer')
           then 'Esperando transferencia' else 'Esperando pago' end)
  end
$$;

do $patch$
declare spec record; src text;
begin
  for spec in select * from (values
    ('assistant_reference_rows_internal_v1',
     $old$case web.status when 'pending' then 'Pendiente' when 'confirmed' then 'Confirmado'
             when 'processing' then 'En preparación' when 'ready_for_pickup' then 'Para retirar'
             when 'shipped' then 'Despachado' when 'delivered' then 'Entregado'
             when 'cancelled' then 'Anulado' else web.status end$old$,
     $new$public.online_order_step_internal(web)$new$),
    ('assistant_reference_facts_internal_v1',
     $old$'customer', web.customer_name, 'status', web.status,$old$,
     $new$'customer', web.customer_name, 'status', public.online_order_step_internal(web),$new$)
  ) as x(fn, anchor, replacement)
  loop
    select pg_get_functiondef(p.oid) into strict src
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = spec.fn;
    if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
      raise exception 'Revisar %: ya no dice en qué va el pedido como antes', spec.fn;
    end if;
    execute replace(src, spec.anchor, spec.replacement);
  end loop;
end
$patch$;

revoke all on function public.online_transfer_waits_internal(uuid), public.online_orders_waiting_v1(),
  public.online_order_step_internal(public.online_orders) from public, anon, authenticated;
grant execute on function public.online_orders_waiting_v1() to authenticated;

commit;
