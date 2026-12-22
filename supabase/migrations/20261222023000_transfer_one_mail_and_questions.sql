-- Un cliente que responde el correo de su pedido casi siempre pregunta algo.
-- 20261222021000 lo dejaba como «Revisar comprobante» y le quitaba el
-- «Responder» de Correo. Ahora se lee siempre qué dice y sólo queda para
-- revisar lo que habla de un pago hecho; lo demás sigue su camino en Correo.
-- El cierre exige lo mismo que antes para pagar: remitente, cuenta y stock.
--
-- Y un solo correo al pagar un retiro. Con el pago el pedido pasa a «listo» en
-- la misma transacción, y salían «Pago confirmado» y «Listo para retiro» en el
-- mismo minuto. El de «listo» dice las dos cosas; el de pago queda para
-- despacho, que todavía no tiene nada que retirar.
begin;
set local lock_timeout = '5s';

create or replace function public.online_transfer_ready_now_internal(o public.online_orders) returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select coalesce(o.delivery_type='pickup' and o.status in ('confirmed','processing')
     and o.payment_status='paid' and o.manual_payment_id is not null
     and public.online_transfer_mode_internal(o.tenant_id)='live'
     and public.online_transfer_applies_internal(o)
     and exists (select from public.sales_invoices i
          where i.tenant_id=o.tenant_id and i.id=o.sales_invoice_id
            and lower(i.status) in ('paid','pagado','pagada') and coalesce(i.balance,i.total)=0), false)
$$;
revoke all on function public.online_transfer_ready_now_internal(public.online_orders)
  from public, anon, authenticated, service_role;

create or replace function public.online_transfer_pickup_internal() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  update public.online_orders o set status='ready_for_pickup',ready_for_pickup_at=clock_timestamp()
   where o.tenant_id=new.tenant_id and o.id=new.order_id and public.online_transfer_ready_now_internal(o);
  return new;
end
$$;

do $patch$
declare spec record; src text;
begin
  for spec in select * from (values
    -- El correo se decide antes de pasar el pedido a «listo», con la misma
    -- condición: si uno no sale, el otro sí.
    ('public.enqueue_transactional_email_from_order_event_id(uuid)',
     $old$  if v_message_kind in ('transfer_stock_confirmed','transfer_stock_missing') and v_transfer is null then$old$,
     $new$  if (v_message_kind in ('transfer_stock_confirmed','transfer_stock_missing') and v_transfer is null)
     or (v_message_kind='payment_confirmed' and v_transfer is not null
         and public.online_transfer_ready_now_internal(v_order)) then$new$),
    -- Sin código, el pedido es el único pendiente de quien escribe. Nunca paga
    -- solo (el cierre exige el código), pero se ve en su pedido y en Hoy.
    ('public.online_transfer_receipt_queue_internal()',
     $old$    if candidate is null then return null; end if;
  end if;$old$,
     $new$    if candidate is null then return null; end if;
  elsif numbers is null then
    select case when count(*)=1 then (array_agg(o.id))[1] end into candidate
      from public.online_orders o
     where o.tenant_id=t and o.payment_status='pending' and o.created_at<=new.received_at
       and nullif(lower(btrim(o.customer_email)),'')=lower(btrim(new.from_address))
       and public.online_transfer_applies_internal(o);
  end if;$new$),
    ('public.claim_online_transfer_receipt_v1()',
     $old$      and o.payment_status='pending' and o.status='confirmed' and not coalesce(o.is_test,false)
      and o.created_at<=m.received_at
      and public.online_transfer_applies_internal(o)
      and (r.mode='shadow' or public.online_transfer_destination_internal(r.tenant_id,o.id,m))
      and lower(btrim(o.customer_email))=lower(btrim(m.from_address)) and btrim(m.from_address)<>'');$old$,
     $new$      and o.payment_status='pending' and not coalesce(o.is_test,false)
      and o.created_at<=m.received_at
      and public.online_transfer_applies_internal(o)
      -- El aviso del banco no necesita lectura: monto y nombre ya están.
      and not (m.kind='transfer' and m.sender_party_type is not distinct from 'bank'));$new$),
    ('public.finish_online_transfer_receipt_v1(uuid,jsonb)',
     $old$    r.reason := 'No hay un único pedido en el comprobante';$old$,
     $new$    if not bank and (proof->'completed')='false'::jsonb and (proof->'about_payment')='false'::jsonb then
      r.state:='closed'; r.reason := 'No habla de un pago'; exit check_receipt;
    end if;
    r.reason := 'No hay un único pedido en el comprobante';$new$)
  ) as x(fn,anchor,replacement)
  loop
    src := pg_get_functiondef(spec.fn::regprocedure);
    continue when position(spec.replacement in src)>0;
    if (length(src)-length(replace(src,spec.anchor,'')))/length(spec.anchor)<>1 then
      raise exception 'Revisar % antes de cambiar los correos de transferencia',spec.fn;
    end if;
    execute replace(src,spec.anchor,spec.replacement);
  end loop;
end
$patch$;

commit;
