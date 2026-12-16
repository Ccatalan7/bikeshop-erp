-- Un pedido por chat cuenta cuando sale su texto (2026-12-16).
--
-- Si el proveedor lleva más de un día sin escribir, WhatsApp manda primero un
-- saludo autorizado y el pedido queda esperando su respuesta. Ese saludo también
-- es un mensaje que salió: 20261216190000 lo habría contado como pedido hecho.
-- Ahora se busca el texto del pedido, que lleva «8 × …» en cada línea.
--
-- Además: lo que no se pide por chat (una compra afuera) se espera 60 días en
-- vez de 21, y sólo lo cierra una factura que lo traiga; y la pantalla recibe el
-- proveedor de cada producto y su chat.

begin;

set local lock_timeout = '5s';

create or replace function public.stock_need_ask_sent_internal(p_tenant_id uuid, p_conversation_id uuid, p_since timestamptz)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select exists (
    select 1 from public.messages m
     where m.tenant_id = p_tenant_id and m.conversation_id = p_conversation_id and m.message_direction = 'outbound'
       and m.created_at >= p_since - interval '1 minute' and m.content ~ '\d+ × ')
$function$;

revoke all on function public.stock_need_ask_sent_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

create or replace function public.stock_need_asks_open_internal(p_tenant_id uuid)
returns table (ask_id uuid, supplier_id uuid, product_id uuid, need_key text, quantity integer, asked_at timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select a.id, a.supplier_id, a.product_id, a.need_key, a.quantity, a.asked_at
    from (select ask.*, (ask.asked_at at time zone public.workshop_time_zone_internal(ask.tenant_id))::date as asked_on
            from public.stock_need_asks ask
           where ask.tenant_id = p_tenant_id and ask.cancelled_at is null
             -- Lo que no se pidió por chat suele venir de afuera: demora más.
             and ask.asked_at > clock_timestamp() - case when ask.conversation_id is null then interval '60 days' else interval '21 days' end) a
   where (a.conversation_id is null or public.stock_need_ask_sent_internal(a.tenant_id, a.conversation_id, a.asked_at))
     -- El pedido leído después. O el de ese mismo día con lo mismo: se pidió en
     -- el portal y recién después alguien lo anotó.
     and not exists (
           select 1 from public.supplier_orders so
            where so.tenant_id = a.tenant_id and so.supplier_id = a.supplier_id and so.lines_state = 'ok'
              and (so.ordered_at >= a.asked_at
                   or (so.ordered_at >= a.asked_at - interval '1 day' and exists (
                         select 1 from public.supplier_order_lines l
                          where l.order_id = so.id and l.product_id = a.product_id))))
     -- Su factura, si trae lo pedido. Al que se le escribe, también cualquiera de
     -- después: si no viene ahí, no lo mandó.
     and not exists (
           select 1 from public.purchase_invoices i
            where i.tenant_id = a.tenant_id and i.supplier_id = a.supplier_id
              and lower(coalesce(i.status, '')) not in ('draft', 'cancelled', 'canceled', 'void', 'voided')
              and ((a.conversation_id is not null and i.date::date > a.asked_on)
                   or (i.date::date >= a.asked_on and exists (
                         select 1 from public.purchase_invoice_lines l
                           join public.stock_need_products member on member.tenant_id = a.tenant_id and member.product_id = l.product_id
                          where l.purchase_invoice_id = i.id and member.need_key = a.need_key))))
$function$;

create or replace function public.stock_need_ask_v1(p_supplier_id uuid, p_lines jsonb, p_conversation_id uuid default null)
returns uuid[]
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_ids uuid[];
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 1 and 100
     or not exists (select 1 from public.suppliers s where s.id = p_supplier_id and s.tenant_id = v_tenant)
     or (p_conversation_id is not null and not exists (
           select 1 from public.conversations c where c.id = p_conversation_id and c.tenant_id = v_tenant)) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  -- Un pedido que quedó escrito y nunca salió se reemplaza por el de ahora.
  update public.stock_need_asks a set cancelled_at = clock_timestamp()
   where a.tenant_id = v_tenant and a.supplier_id = p_supplier_id and a.cancelled_at is null and a.conversation_id is not null
     and not public.stock_need_ask_sent_internal(v_tenant, a.conversation_id, a.asked_at);
  with saved as (
    insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, conversation_id, actor)
    select v_tenant, p_supplier_id, member.product_id, member.need_key, line.quantity, p_conversation_id, auth.uid()
      from jsonb_to_recordset(p_lines) line(product_id uuid, quantity integer)
      join public.stock_need_products member on member.tenant_id = v_tenant and member.product_id = line.product_id
    returning id)
  select array_agg(id) into v_ids from saved;
  if coalesce(array_length(v_ids, 1), 0) <> jsonb_array_length(p_lines) then
    raise exception 'stock_need_unknown' using errcode = '22023';
  end if;
  return v_ids;
end;
$function$;

create or replace function public.stock_needs_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'stock_needs_forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'computed_at', (select run.computed_at from public.stock_need_runs run where run.tenant_id = v_tenant),
    -- A quién se le compra y en qué chat se le pide.
    'suppliers', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', s.id, 'name', s.name, 'chat', chat.data->>'conversation_id',
               'window_open', nullif((chat.data->>'last_inbound_at')::timestamptz > clock_timestamp() - interval '24 hours', false)))
               order by s.name)
        from (select distinct member.supplier_id from public.stock_need_products member
               where member.tenant_id = v_tenant and member.bought_on > current_date - 540) used
        join public.suppliers s on s.id = used.supplier_id and s.tenant_id = v_tenant
        cross join lateral (select public.supplier_order_chat_internal(v_tenant, s.id) as data) chat), '[]'::jsonb),
    'needs', coalesce((
      with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant))
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'key', n.need_key, 'label', n.label, 'family', n.family, 'by_eye', n.by_eye, 'rhythm', n.rhythm, 'chosen', n.chosen,
               'min_units', n.min_units, 'note', n.note, 'per_month', n.per_month, 'used_year', n.used_year,
               'last_used_on', n.last_used_on, 'have', n.have, 'negatives', nullif(n.negatives, 0), 'on_site', nullif(n.on_site, 0),
               'coming', nullif(n.coming, 0), 'seen', n.seen, 'seen_at', n.seen_at, 'months', n.months, 'state', n.state,
               'suggest', nullif(n.suggest, 0), 'topup', nullif(n.topup, 0), 'buy', n.buy,
               'asks', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', ask.ask_id, 'quantity', ask.quantity,
                          'asked_at', ask.asked_at, 'supplier', supplier.name)) order by ask.asked_at)
                   from asks ask
                   left join public.suppliers supplier on supplier.id = ask.supplier_id and supplier.tenant_id = v_tenant
                  where ask.need_key = n.need_key),
               'products', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                          'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                          'price', product.price, 'cost', coalesce(member.bought_cost, product.cost), 'bought_on', member.bought_on,
                          'supplier', supplier.name, 'supplier_id', supplier.id))
                        order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name)
                   from public.stock_need_products member
                   join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                   left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id
                  where member.tenant_id = v_tenant and member.need_key = n.need_key
                    and (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                         or member.bought_on > current_date - 540))))
             order by n.used_year desc, n.label)
        from public.stock_needs_now_internal(v_tenant) n), '[]'::jsonb));
end;
$function$;

commit;
