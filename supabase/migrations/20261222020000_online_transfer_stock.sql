-- Confirmar existencias es independiente de online_orders.status = confirmed
-- (el checkout ya creó una venta sin contabilizar). Sombra por omisión, por tienda.
begin;
set local lock_timeout = '5s';

create table public.online_transfer_settings (
  tenant_id uuid primary key references public.tenants(id),
  mode text not null default 'shadow' check (mode in ('off','shadow','live'))
);
create table public.online_transfer_stock (
  id uuid generated always as (order_id) stored,
  tenant_id uuid not null references public.tenants(id),
  order_id uuid not null,
  primary key (tenant_id, order_id),
  foreign key (tenant_id, order_id) references public.online_orders(tenant_id,id),
  confirmed_at timestamptz,
  notified_at timestamptz,
  shadow_at timestamptz,
  shadow_missing jsonb,
  shadow_failure text
);
alter table public.online_transfer_settings enable row level security;
alter table public.online_transfer_stock enable row level security;
revoke all on public.online_transfer_settings, public.online_transfer_stock
  from public,anon,authenticated,service_role;
grant select,insert,update on public.online_transfer_settings to service_role;
grant select on public.online_transfer_stock to service_role;

-- Sólo el editor puede aportar el texto y los datos de la cuenta. No hay
-- valores por defecto de la tienda en la base, en el worker ni en la web.
create function public.online_transfer_editor_internal(t uuid) returns jsonb
language sql stable security definer set search_path = pg_catalog, public as $$
  select coalesce(jsonb_object_agg(substr(key,18),btrim(value)), '{}')
    from public.website_settings
   where tenant_id=t and starts_with(key,'payment_transfer_')
     and nullif(btrim(value),'') is not null
$$;

create function public.online_transfer_mode_internal(t uuid) returns text
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare m text; cfg jsonb;
begin
  select mode into m from public.online_transfer_settings where tenant_id=t;
  if m='live' then
    cfg := public.online_transfer_editor_internal(t);
    if not (cfg ?& array['bank_name','account_type','account_number','account_holder','rut','contact_email',
       'checkout','received_subject','received_body','confirmed_subject','confirmed_body',
       'missing_subject','missing_body','paid_subject','paid_body','ready_subject','ready_body'])
       or cfg->>'contact_email' !~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
       or exists (select from jsonb_each_text(cfg) e
                   where right(e.key,8)='_subject' and e.value ~ '[[:cntrl:]]') then
      return 'shadow';
    end if;
  end if;
  return coalesce(m,'shadow');
end
$$;

-- El pedido a proveedor se financia antes de llegar. La cotización tiene
-- su propio consentimiento de avisos. Ninguno es una promesa de retiro.
create function public.online_transfer_applies_internal(o public.online_orders) returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select coalesce(lower(o.payment_method) in ('transfer','transferencia','bank_transfer')
     and not coalesce(o.is_test,false) and o.cancelled_at is null
     and o.status in ('pending','confirmed','processing','ready_for_pickup')
     and not exists (select from public.customer_quotes q
          where q.tenant_id=o.tenant_id and q.online_order_id=o.id)
     and not exists (select from public.online_order_items i
          where i.tenant_id=o.tenant_id and i.order_id=o.id and i.fulfillment='on_order'), false)
$$;

-- Descomponer sets ANTES de sumar. Dos líneas pueden compartir el mismo
-- componente. Se cuentan los compromisos de taller y de los otros pedidos.
-- El producto y su stock viajan para contarlo ahí mismo si está en el estante.
create function public.online_transfer_missing_internal(o public.online_orders) returns jsonb
language sql stable security definer set search_path = pg_catalog, public as $$
  with items as (
    select i.product_id, i.product_name, i.quantity, p.is_set
      from public.online_order_items i
      left join public.products p on p.tenant_id=i.tenant_id and p.id=i.product_id
     where i.tenant_id=o.tenant_id and i.order_id=o.id
       and not coalesce(i.is_service,p.is_service,false)
       and coalesce(i.product_type,p.product_type,'product') <> 'service'
       and coalesce(i.purchase_treatment,p.purchase_treatment,'inventory') <> 'workshop_consumable'
       and coalesce(p.track_stock,true)
  ), needs as (
    select case when i.is_set then c.component_product_id else i.product_id end product_id,
           min(i.product_name) as item_name,
           sum(i.quantity*coalesce(c.quantity_in_set,1)) as units
      from items i
      left join public.product_set_components c on i.is_set
        and c.tenant_id=o.tenant_id and c.set_product_id=i.product_id
     group by 1
  ), shortage as (
    select p.id as product_id, p.stock_quantity::integer as stock, coalesce(p.name,n.item_name) as name,
      n.units - case when p.id is null or not coalesce(p.track_stock,true)
             or coalesce(p.inventory_qty,0) <> coalesce(p.stock_quantity,0)
           then 0 else greatest(0, coalesce(p.stock_quantity,0) - (
             select coalesce(sum(a.quantity),0) from public.active_inventory_commitments_v1 a
              where a.tenant_id=o.tenant_id and a.product_id=p.id
                and not (a.source_kind='online_order' and a.source_id=o.id))) end as quantity
      from needs n left join public.products p on p.id=n.product_id and p.tenant_id=o.tenant_id
  )
  select coalesce(jsonb_agg(to_jsonb(s) order by s.name),'[]') from shortage s where s.quantity>0
$$;

-- El mismo dueño de las reservas revalida y aparta también las vencidas.
-- El plazo de la tienda vuelve a empezar al autorizar la transferencia.
create function public.online_transfer_reserve_internal(o public.online_orders) returns void
language plpgsql security definer set search_path = pg_catalog, public as $$
declare r public.online_order_inventory_reservations; deadline timestamptz;
begin
  perform public.ensure_online_order_inventory_reservations(o.id,'transfer_stock');
  deadline := clock_timestamp()+public.online_order_inventory_reservation_ttl(o.tenant_id,o.payment_method);
  for r in update public.online_order_inventory_reservations
    set expires_at=deadline, version=version+1, updated_at=clock_timestamp()
    where tenant_id=o.tenant_id and order_id=o.id and state='active'
    returning *
  loop
    perform public.append_online_inventory_reservation_event(
      r,'re_reserved','active','active','transfer_stock',
      'transfer-stock:'||r.id||':'||r.version,jsonb_build_object('expires_at',deadline));
  end loop;
end
$$;

create function public.online_transfer_reviews_internal(t uuid)
returns table(order_id uuid,received_at timestamptz,message_id uuid)
language sql stable security definer set search_path = pg_catalog, public as $$
  select null::uuid,null::timestamptz,null::uuid where false
$$;

create function public.get_online_order_transfer_v1(p_order_id uuid) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare
  t uuid := public.user_tenant_id();
  o public.online_orders;
  s public.online_transfer_stock;
  mail uuid;
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  select * into strict o from public.online_orders where tenant_id=t and id=p_order_id;
  if public.online_transfer_mode_internal(t)<>'live' or not public.online_transfer_applies_internal(o)
     or o.payment_status is distinct from 'pending' then
    return jsonb_build_object('active',false);
  end if;
  select * into s from public.online_transfer_stock where tenant_id=t and order_id=o.id;
  select r.message_id into mail from public.online_transfer_reviews_internal(t) r where r.order_id=o.id;
  return jsonb_build_object('active',true,'confirmed_at',s.confirmed_at,'notified_at',s.notified_at,
    'missing',public.online_transfer_missing_internal(o),'review',mail is not null,'review_mail_id',mail);
end
$$;

create function public.confirm_online_order_stock_v1(p_order_id uuid, p_notify_shortage boolean default false)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  t uuid := public.user_tenant_id();
  o public.online_orders;
  state jsonb;
  notify boolean := coalesce(p_notify_shortage,false);
  kind text := case when notify then 'transfer_stock_missing' else 'transfer_stock_confirmed' end;
  ev uuid;
  at_time timestamptz;
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  select * into strict o from public.online_orders where tenant_id=t and id=p_order_id for update;
  state := public.get_online_order_transfer_v1(o.id);
  if state->>'active'<>'true' or state->>'confirmed_at' is not null
     or (notify and state->>'notified_at' is not null) then return state; end if;

  -- Mismo orden de candados que reserva el carrito. El diagnóstico que
  -- abrió la ficha puede haber quedado obsoleto antes del clic.
  perform pg_advisory_xact_lock(hashtextextended('online_inventory_reservation:'||t,0));
  perform p.id from public.products p
   where p.tenant_id=t and p.id in (
     select i.product_id from public.online_order_items i where i.tenant_id=t and i.order_id=o.id
     union all
     select c.component_product_id from public.online_order_items i
       join public.product_set_components c on c.tenant_id=t and c.set_product_id=i.product_id
      where i.tenant_id=t and i.order_id=o.id)
   order by p.id for update;
  state := public.get_online_order_transfer_v1(o.id);
  if state->>'active'<>'true' or notify <> (jsonb_array_length(state->'missing')>0) then
    return state; -- El aviso de faltantes jamás autoriza una transferencia.
  end if;
  if not notify and (o.total is null or o.total<=0 or o.sales_invoice_id is null or not exists (
      select from public.online_order_items i where i.tenant_id=t and i.order_id=o.id)) then
    raise exception 'transfer_order_incomplete' using errcode='23514';
  end if;
  begin
    if not notify then perform public.online_transfer_reserve_internal(o); end if;
    at_time := clock_timestamp();
    insert into public.online_order_events(tenant_id,order_id,event_type,changed,result_version,
      actor_id,operation_key,request_snapshot,response_snapshot,occurred_at)
    values(t,o.id,kind,true,o.version,auth.uid(),kind||':'||o.id,
      jsonb_build_object('notify_shortage',notify),
      jsonb_build_object('missing',state->'missing'),at_time) returning id into ev;
    if not exists (select from public.transactional_email_outbox b where b.tenant_id=t
        and b.order_id=o.id and b.order_event_id=ev and b.message_kind=kind
        and b.state='pending' and b.delivery_mode='send' and b.render_payload ? 'transfer') then
      raise sqlstate 'P7001';
    end if;
    insert into public.online_transfer_stock(tenant_id,order_id,confirmed_at,notified_at)
    values(t,o.id,case when not notify then at_time end,case when notify then at_time end)
    on conflict(tenant_id,order_id) do update
      set confirmed_at=coalesce(excluded.confirmed_at,online_transfer_stock.confirmed_at),
          notified_at=coalesce(excluded.notified_at,online_transfer_stock.notified_at);
  exception when sqlstate 'P7001' then
    -- Revierte reserva, evento y cola juntos. Sigue visible en Hoy.
    return state || jsonb_build_object('error','email_unavailable');
  end;
  return public.get_online_order_transfer_v1(o.id);
end
$$;

-- Foto de las palabras y la cuenta en el evento. Los otros cuatro mensajes
-- no llevan instrucciones ni datos para transferir.
create function public.online_transfer_copy_internal(t uuid, kind text) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare
  cfg jsonb := public.online_transfer_editor_internal(t);
  k text := case kind when 'order_received' then 'received'
    when 'transfer_stock_confirmed' then 'confirmed' when 'transfer_stock_missing' then 'missing'
    when 'payment_confirmed' then 'paid' when 'ready_for_pickup' then 'ready' end;
  details jsonb;
begin
  if k is null then return null; end if;
  details := jsonb_build_object('body',cfg->>(k||'_body'));
  if k='confirmed' then
    details := details || jsonb_strip_nulls(jsonb_build_object(
      'bankName',cfg->>'bank_name','accountType',cfg->>'account_type',
      'accountNumber',cfg->>'account_number','accountHolder',cfg->>'account_holder',
      'rut',cfg->>'rut','contactEmail',lower(cfg->>'contact_email'),'instructions',cfg->>'instructions'));
  end if;
  return jsonb_build_object('subject',cfg->>(k||'_subject'),'transfer',details);
end
$$;

create function public.online_transfer_public_internal(o public.online_orders) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public as $$
declare
  s public.online_transfer_stock;
  kind text;
  copy jsonb;
begin
  if not public.online_transfer_applies_internal(o) or public.online_transfer_mode_internal(o.tenant_id)<>'live'
    then return '{}'; end if;
  select * into s from public.online_transfer_stock where tenant_id=o.tenant_id and order_id=o.id;
  kind := case when o.payment_status='pending' then
        case when s.confirmed_at is not null then 'transfer_stock_confirmed'
             when s.notified_at is not null then 'transfer_stock_missing' else 'order_received' end
      when o.payment_status='paid' and o.status='ready_for_pickup' then 'ready_for_pickup'
      when o.payment_status='paid' and o.status='confirmed' then 'payment_confirmed' end;
  if kind is null then return '{}'; end if;
  if kind='transfer_stock_confirmed' then
    -- La misma cuenta que quedó en su correo. Sin el correo guardado manda el
    -- editor: la página del pedido no puede dejar de abrir por eso.
    select jsonb_build_object('transfer',b.render_payload->'transfer',
                              'subject',b.render_payload#>>'{transfer,subject}')
      into copy from public.transactional_email_outbox b
     where b.tenant_id=o.tenant_id and b.order_id=o.id and b.message_kind=kind
     order by b.created_at desc limit 1;
  end if;
  copy := coalesce(copy,public.online_transfer_copy_internal(o.tenant_id,kind));
  return jsonb_strip_nulls(jsonb_build_object(
    'transferSubject',copy->>'subject','transferNotice',copy#>>'{transfer,body}',
    'transferStockConfirmed',kind='transfer_stock_confirmed',
    'transferDetails',case when kind='transfer_stock_confirmed' then copy->'transfer' end));
end
$$;

-- Extender los dos dueños existentes, manteniendo supresiones, consentimiento,
-- modo de entrega, marca e idempotencia, y el acceso por token en la tienda.
do $patch$
declare
  src text := pg_get_functiondef('public.enqueue_transactional_email_from_order_event_id(uuid)'::regprocedure);
  spec record;
begin
  for spec in select * from (values
    ('v_message_kind := case', $new$v_message_kind := case
    when v_event.event_type in ('transfer_stock_confirmed','transfer_stock_missing')
      and v_order.payment_status='pending' then v_event.event_type$new$),
    ('v_payload jsonb;', 'v_payload jsonb; v_transfer jsonb;'),
    ('v_payload := public.transactional_email_render_payload(v_order, v_message_kind, v_shipment);',
     $new$v_payload := public.transactional_email_render_payload(v_order, v_message_kind, v_shipment);
  if v_message_kind in ('order_received','transfer_stock_confirmed','transfer_stock_missing',
                        'payment_confirmed','ready_for_pickup')
     and v_event.request_snapshot->>'source' is distinct from 'customer_quote'
     and public.online_transfer_applies_internal(v_order)
     and public.online_transfer_mode_internal(v_order.tenant_id)='live' then
    v_transfer := public.online_transfer_copy_internal(v_order.tenant_id,v_message_kind);
    v_subject := (v_transfer->>'subject') || ' · ' || v_order.order_number;
    v_payload := v_payload || jsonb_build_object('transfer',
      (v_transfer->'transfer') || jsonb_build_object('subject',v_transfer->>'subject'));
  end if;
  if v_message_kind in ('transfer_stock_confirmed','transfer_stock_missing') and v_transfer is null then
    return null;
  end if;$new$),
    ($old$nullif(lower(btrim(v_settings.reply_to_email)), '')$old$,
     $new$coalesce(v_transfer#>>'{transfer,contactEmail}',nullif(lower(btrim(v_settings.reply_to_email)), ''))$new$)
  ) as x(anchor,replacement)
  loop
    if position(spec.anchor in src)=0 then raise exception 'Revisar cola de pedidos: %',spec.anchor; end if;
    src := replace(src,spec.anchor,spec.replacement);
  end loop;
  execute src;
  -- Antes de crear el pedido sólo viaja la explicación del medio de pago.
  src := pg_get_functiondef('public.get_public_checkout_capabilities(uuid)'::regprocedure);
  if position('return public.resolve_public_checkout_capabilities(p_tenant_id);' in src)=0 then
    raise exception 'Revisar medios de pago del checkout';
  end if;
  execute replace(src,'return public.resolve_public_checkout_capabilities(p_tenant_id);',
    $new$return public.resolve_public_checkout_capabilities(p_tenant_id) ||
      case when public.online_transfer_mode_internal(p_tenant_id)='live' then
        jsonb_build_object('transferNotice',public.online_transfer_editor_internal(p_tenant_id)->>'checkout')
      else '{}'::jsonb end;$new$);
  src := pg_get_functiondef('public.get_public_online_order_by_access_token(text)'::regprocedure);
  if position($old$    )),
    'items', order_items,$old$ in src)=0 then raise exception 'Revisar proyección pública del pedido'; end if;
  execute replace(src,$old$    )),
    'items', order_items,$old$,$new$    )) || public.online_transfer_public_internal(order_row),
    'items', order_items,$new$);

  -- La cola puede tener reintentos. No pedir una transferencia ya recibida
  -- ni anunciar una falta que el taller ya resolvió. El lease en curso se
  -- respeta igual que ante una supresión del proveedor.
  src := pg_get_functiondef(
    'public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)'::regprocedure);
  if position('return query' in src)=0 then raise exception 'Revisar toma de correos'; end if;
  execute replace(src,'return query',$new$
  update public.transactional_email_outbox b
     set state='suppressed',suppression_reason='transfer_superseded',
         lease_owner=null,lease_token=null,lease_expires_at=null
    from public.online_orders o
   where b.tenant_id=p_tenant_id and b.delivery_mode=p_delivery_mode
     and (b.state='pending' or (b.state='leased' and b.lease_expires_at<clock_timestamp()))
     and b.message_kind in ('order_received','transfer_stock_missing','transfer_stock_confirmed')
     and b.render_payload ? 'transfer'
     and o.id=b.order_id and o.tenant_id=p_tenant_id
     and (o.payment_status<>'pending' or not public.online_transfer_applies_internal(o)
       or public.online_transfer_mode_internal(p_tenant_id)<>'live'
       or (b.message_kind<>'transfer_stock_confirmed' and exists (
           select from public.online_transfer_stock s
            where s.tenant_id=p_tenant_id and s.order_id=o.id and
             (s.confirmed_at is not null or (s.notified_at is not null and b.message_kind='order_received')))));
  return query$new$);
end
$patch$;

-- Las transferencias se agregan en la fuente común, antes de las marcas de
-- «Después» y de los filtros de audiencia. Un comprobante dudoso tiene prioridad.
create function public.agent_today_transfers_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table(item_key text, kind text, grp text, audience text, rank numeric,
              sort_at timestamptz, fresh_at timestamptz, data jsonb)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
begin
  if public.online_transfer_mode_internal(p_tenant_id)<>'live' then return; end if;
  return query
    select 'web:'||o.id||':'||action.kind, action.kind, 'first'::text,'shop'::text,10::numeric,
       action.since, greatest(action.since,s.notified_at,o.updated_at),
       jsonb_strip_nulls(jsonb_build_object(
        'customer',jsonb_build_object('id',o.customer_id,'name',o.customer_name),
        'web',jsonb_build_object('id',o.id,'number',o.order_number,'total',o.total,
                                  'delivery',o.delivery_type,'since',action.since)))
      from public.online_orders o
      left join public.online_transfer_stock s on s.tenant_id=p_tenant_id and s.order_id=o.id
      left join public.online_transfer_reviews_internal(p_tenant_id) r on r.order_id=o.id
      cross join lateral (select
        case when r.message_id is not null then 'web_receipt'
             when s.confirmed_at is null then 'web_stock' else 'web_transfer' end as kind,
        coalesce(r.received_at,s.confirmed_at,o.created_at) as since) action
     where o.tenant_id=p_tenant_id and o.payment_status='pending'
       and public.online_transfer_applies_internal(o)
       and (r.message_id is not null or s.confirmed_at is null or s.confirmed_at+interval '24 hours'<=p_now);
end
$$;

create function public.online_transfer_schedule_internal(t uuid, at_time timestamptz)
returns jsonb language sql stable security definer set search_path = pg_catalog, public as $$
  select case when public.online_transfer_mode_internal(t)='live' then
    jsonb_build_object('transfer_active',true,'next_transfer_at',(
      select min(s.confirmed_at)+interval '24 hours'
        from public.online_transfer_stock s join public.online_orders o
          on o.tenant_id=s.tenant_id and o.id=s.order_id
       where s.tenant_id=t and s.confirmed_at>at_time-interval '24 hours'
         and o.payment_status='pending' and public.online_transfer_applies_internal(o)))
    else '{}'::jsonb end
$$;

do $patch$
declare spec record; src text;
begin
  for spec in select * from (values
    ('public.agent_today_list_internal(uuid,uuid,timestamptz)',
     $old$'orders', 'parts'$old$, $new$'orders', 'transfers', 'parts'$new$),
    ('public.agent_today_line_internal(text,jsonb,timestamptz,text)',
     $old$when 'web_prepare' then$old$,
     $new$when 'web_stock' then 'Confirmar stock · ' || (p_data#>>'{web,number}')
      when 'web_transfer' then 'Transferencia sin llegar · ' || (p_data#>>'{web,number}')
      when 'web_receipt' then 'Revisar comprobante · ' || (p_data#>>'{web,number}')
      when 'web_prepare' then$new$),
    ('public.agent_today_v1()', $old$return v_result || public.agent_today_closing_internal$old$,
     $new$return v_result || public.online_transfer_schedule_internal(v_tenant,v_now)
      || public.agent_today_closing_internal$new$),
    ('public.workshop_backup_policy_internal()',
     $old$'online_order_inventory_reservation_events', 'online_order_inventory_reservations',$old$,
     $new$'online_transfer_settings', 'online_transfer_stock',
      'online_order_inventory_reservation_events', 'online_order_inventory_reservations',$new$)
  ) as x(fn,anchor,replacement)
  loop
    src := pg_get_functiondef(spec.fn::regprocedure);
    if position(spec.anchor in src)=0 then raise exception 'Revisar % antes de agregar transferencias',spec.fn; end if;
    execute replace(src,spec.anchor,spec.replacement);
  end loop;
end
$patch$;

-- En la creación se conocen todas las líneas. Un fallo de observación nunca
-- cambia el resultado del checkout. El pedido creado antes de activar el
-- interruptor también sale en Hoy, aunque no tenga fila de observación.
create function public.online_transfer_shadow_internal() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
declare o public.online_orders; missing jsonb;
begin
  if new.request_snapshot->>'source'='customer_quote' then return new; end if;
  select * into o from public.online_orders where tenant_id=new.tenant_id and id=new.order_id;
  if public.online_transfer_applies_internal(o) and o.payment_status='pending'
     and public.online_transfer_mode_internal(o.tenant_id)='shadow' then
    begin
      missing := public.online_transfer_missing_internal(o);
      insert into public.online_transfer_stock(tenant_id,order_id,shadow_at,shadow_missing)
        values(o.tenant_id,o.id,case when missing='[]'::jsonb then clock_timestamp() end,missing)
        on conflict do nothing;
    exception when others then
      insert into public.online_transfer_stock(tenant_id,order_id,shadow_failure)
        values(o.tenant_id,o.id,sqlstate) on conflict do nothing;
    end;
  end if;
  return new;
exception when others then
  raise warning 'online_transfer_shadow: %',sqlstate;
  return new;
end
$$;

-- La venta ya hizo el movimiento físico y registró el pago. El evento es
-- común a la persona y a Correo (sin JWT de una persona). Se conserva el
-- disparador de transición y su correo, sin inventar un paso «en preparación».
create function public.online_transfer_pickup_internal() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if public.online_transfer_mode_internal(new.tenant_id)<>'live' then return new; end if;
  update public.online_orders o set status='ready_for_pickup',ready_for_pickup_at=clock_timestamp()
    from public.sales_invoices i
   where o.tenant_id=new.tenant_id and o.id=new.order_id
     and o.delivery_type='pickup' and o.status in ('confirmed','processing')
     and o.payment_status='paid' and o.manual_payment_id is not null
     and public.online_transfer_applies_internal(o)
     and i.tenant_id=o.tenant_id and i.id=o.sales_invoice_id
     and lower(i.status) in ('paid','pagado','pagada') and coalesce(i.balance,i.total)=0;
  return new;
end
$$;

revoke all on function public.online_transfer_editor_internal(uuid),
  public.online_transfer_mode_internal(uuid),public.online_transfer_applies_internal(public.online_orders),
  public.online_transfer_missing_internal(public.online_orders),
  public.online_transfer_reserve_internal(public.online_orders),
  public.online_transfer_reviews_internal(uuid),public.online_transfer_copy_internal(uuid,text),
  public.online_transfer_public_internal(public.online_orders),
  public.agent_today_transfers_internal(uuid,uuid,timestamptz),
  public.online_transfer_schedule_internal(uuid,timestamptz),
  public.online_transfer_shadow_internal(), public.online_transfer_pickup_internal(),
  public.get_online_order_transfer_v1(uuid),public.confirm_online_order_stock_v1(uuid,boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.get_online_order_transfer_v1(uuid),
  public.confirm_online_order_stock_v1(uuid,boolean) to authenticated;

-- Conservar las taxonomías de prueba y voucher. Sólo se agregan los dos eventos.
alter table public.online_order_events
  drop constraint online_order_events_event_type_check,
  drop constraint online_order_events_check,
  add constraint online_order_events_event_type_check check (event_type in
    ('order_created','status_transition','payment_transition','internal_note_updated',
     'test_flag_changed','transfer_stock_confirmed','transfer_stock_missing')),
  add constraint online_order_events_check check (
    (event_type='status_transition' and to_status is not null) or
    (event_type='payment_transition' and to_payment_status is not null) or
    event_type in ('order_created','internal_note_updated','test_flag_changed',
                   'transfer_stock_confirmed','transfer_stock_missing'));
alter table public.transactional_email_outbox
  drop constraint transactional_email_outbox_message_kind_check,
  add constraint transactional_email_outbox_message_kind_check check (message_kind in
    ('order_received','payment_confirmed','processing','ready_for_pickup','shipped','delivered',
     'cancelled','refund_completed','mercadopago_payment_voucher_available','payment_voucher_available',
     'tax_document_issued','transfer_stock_confirmed','transfer_stock_missing'));

create trigger transfer_shadow after insert on public.online_order_events
  for each row when (new.event_type='order_created' and new.changed)
  execute function public.online_transfer_shadow_internal();
-- El pago se encola primero (trg_enqueue_transactional_email_from_order_event).
create trigger zz_transfer_pickup after insert on public.online_order_events
  for each row when (new.event_type='payment_transition' and new.to_payment_status='paid' and new.changed)
  execute function public.online_transfer_pickup_internal();
create trigger table_changes_broadcast_insert after insert on public.online_transfer_stock
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.online_transfer_stock
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

commit;
