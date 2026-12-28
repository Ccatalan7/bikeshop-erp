-- Una compra de AliExpress entra sola.
--
-- AliExpress parte cada compra en un pedido por vendedor: diecisiete números
-- para un solo pago. Basta uno. Los de la misma compra se hicieron en el mismo
-- segundo y tienen números vecinos, así que con el primero se leen todos.
-- Juntos son un pedido al proveedor como los que llegan por correo, con sus
-- productos, su total y en qué va, y la caja se ingresa en «Llegó la caja»
-- (20261218020000).
--
-- El primer número llega con el aviso que manda AliExpress al comprar, con un
-- correo, del navegador del ERP o porque alguien lo pega. Un número termina en
-- las cuatro últimas cifras del comprador: así se distingue de una publicación.
--
-- Qué producto es cada variante se dice una vez. La próxima compra lo trae.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- ---------------------------------------------------------------------------
-- 1. Lo que se guarda
-- ---------------------------------------------------------------------------

alter table public.aliexpress_orders
  add column noted_at timestamptz not null default clock_timestamp(),
  add column noted_by text not null default 'purchase',
  add column notice text,
  add column notice_at timestamptz,
  add column family_at timestamptz,
  add column supplier_order_id uuid references public.supplier_orders(id) on delete set null,
  add constraint aliexpress_orders_noted_by check (noted_by in ('purchase', 'notice', 'mail', 'browser', 'person', 'neighbour'));
create index aliexpress_orders_supplier_order on public.aliexpress_orders (supplier_order_id) where supplier_order_id is not null;
comment on column public.aliexpress_orders.noted_by is
  'Cómo se supo de este número: de una compra registrada, del aviso de AliExpress, de un correo, del navegador del ERP, de una persona o por ser vecino de otro.';
comment on column public.aliexpress_orders.family_at is
  'Cuándo se buscaron los demás pedidos de la misma compra.';
comment on column public.aliexpress_orders.supplier_order_id is
  'La compra a la que pertenece, con los demás pedidos del mismo pago.';

alter table public.supplier_orders add column paid_at timestamptz;
comment on column public.supplier_orders.paid_at is
  'Cuándo se pagó, si el proveedor lo dice. Al ingresar la caja, el pago se anota con esa fecha aunque la cartola no haya llegado.';

alter table public.supplier_order_lines
  add column source jsonb,
  add constraint supplier_order_lines_source check (source is null or jsonb_typeof(source) = 'object');
create index supplier_order_lines_item on public.supplier_order_lines (tenant_id, (source ->> 'item_id')) where source is not null;
comment on column public.supplier_order_lines.source is
  'De qué paquete sale la línea: pedido, publicación, variante, foto, paquetes comprados, unidades que trae cada uno y su parte del precio.';

alter table public.aliexpress_reads add column orders_only boolean not null default false;
comment on column public.aliexpress_reads.orders_only is
  'La lectura en curso sólo mira pedidos: la pidió una compra nueva y no la lista de precios.';

-- ---------------------------------------------------------------------------
-- 2. Leer lo que dice un pedido
-- ---------------------------------------------------------------------------

-- «2026-11-14 08:00:21» es la hora de China. El pago viene con su zona escrita.
create function public.aliexpress_moment_internal(p_text text)
returns timestamptz
language plpgsql
stable
set search_path = pg_catalog
as $$
begin
  return case
    when p_text ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$' then p_text::timestamp at time zone 'Asia/Shanghai'
    else substring(p_text from '^\d{4}-\d{2}-\d{2}T[0-9:.]+(?:Z|[+-]\d{2}:\d{2})')::timestamptz end;
exception when datetime_field_overflow or invalid_datetime_format then
  return null;
end;
$$;

-- Terminado sin haber salido nunca: se anuló antes de despacharse.
create function public.aliexpress_order_void_internal(p_order public.aliexpress_orders)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  select coalesce((p_order).status = 'FINISH' and jsonb_array_length((p_order).packages) = 0
                  and coalesce((p_order).logistics_status, '') not in ('SELLER_SEND_GOODS', 'BUYER_ACCEPT_GOODS'), false)
$$;

-- Entregado: lo dice cada bulto, o el pedido ya se dio por recibido.
create function public.aliexpress_order_here_internal(p_order public.aliexpress_orders)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  select coalesce((p_order).logistics_status = 'BUYER_ACCEPT_GOODS', false)
      or (jsonb_array_length((p_order).packages) > 0 and not exists (
            select 1 from jsonb_array_elements((p_order).packages) parcel
             where coalesce(parcel #>> '{last,text}', '') !~* '^\s*((package|parcel|order) )?(delivered|entregado)\M'))
$$;

-- Los números que son pedidos de esta cuenta, dentro de cualquier texto.
create function public.aliexpress_own_numbers_internal(p_tenant_id uuid, p_text text)
returns setof text
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select distinct found.number[1]
    from public.aliexpress_connections connection
    cross join lateral regexp_matches(coalesce(p_text, ''), '(?<![0-9])([0-9]{15,20})(?![0-9])', 'g') found(number)
   where connection.tenant_id = p_tenant_id and connection.buyer_id ~ '^[0-9]{4,}$'
     and right(found.number[1], 4) = right(connection.buyer_id, 4)
$$;

-- Cuántas trae un paquete, si el texto lo dice una sola vez: «4Pairs»,
-- «10pcs», «1 unidad». «4/10/50pcs» es la lista de opciones y no dice nada.
create function public.supplier_pack_internal(p_text text)
returns integer
language sql
immutable
set search_path = pg_catalog
as $$
  with said as (
    select distinct count.n[1]::integer as units
      from regexp_matches(lower(coalesce(p_text, '')),
        '(?<![0-9/.x,])(?<!(?:^|[^a-z0-9])[0-9]{1,4}-)([0-9]{1,4})\s*-?\s*(?:pcs|pc|pieces?|piezas?|unidades|unidad|uds?|pairs?|pares|par|juegos?|sets?)(?![a-z])', 'g') count(n)
  )
  select case when count(*) = 1 and min(units) between 1 and 1000 and lower(p_text) !~ '[0-9]\s*/\s*[0-9]+\s*(pcs|pc|pieces|piezas|pairs|pares)'
              then min(units) end
    from said
$$;

-- ---------------------------------------------------------------------------
-- 3. Qué productos trae cada variante
-- ---------------------------------------------------------------------------

-- Lo que se dijo la última vez que vino esa variante o, si nunca vino, lo que
-- quedó identificado al registrar una compra (20260812040000). Un juego
-- delantero y trasero son dos productos y su precio se reparte. Nulo si nadie lo
-- ha dicho, o si una de las fichas ya no está.
create function public.aliexpress_line_parts_internal(p_tenant_id uuid, p_item_id text, p_sku_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_parts jsonb;
begin
  select jsonb_agg(jsonb_build_object(
           'product', coalesce(product.merged_into_product_id, product.id),
           'units', greatest(coalesce((line.source ->> 'units')::integer, 1), 1),
           'share', coalesce((line.source ->> 'share')::numeric, 1)) order by line.line_no)
    into v_parts
    from (
      select seen.order_id, seen.source ->> 'order_id' as number
        from public.supplier_order_lines seen
        join public.supplier_orders so on so.id = seen.order_id and so.tenant_id = seen.tenant_id
       where seen.tenant_id = p_tenant_id and seen.source ->> 'item_id' = p_item_id
         and seen.source ->> 'sku_id' is not distinct from p_sku_id
       group by seen.order_id, seen.source ->> 'order_id', so.ordered_at
      having bool_and(seen.product_id is not null)
       order by so.ordered_at desc, seen.order_id, 2
       limit 1) last
    join public.supplier_order_lines line on line.order_id = last.order_id and line.source ->> 'order_id' = last.number
     and line.source ->> 'item_id' = p_item_id and line.source ->> 'sku_id' is not distinct from p_sku_id
    join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id;

  if v_parts is null then
    select jsonb_agg(jsonb_build_object(
             'product', coalesce(product.merged_into_product_id, product.id),
             'units', case when known.resolution_kind = 'single' and known.option_unit_class in ('pair', 'piece')
                           then greatest(edge.catalog_units_per_purchase, coalesce(known.option_pack_count, 1))
                           else edge.catalog_units_per_purchase end,
             'share', edge.allocation_ratio) order by edge.edge_ordinal)
      into v_parts
      from (
        select revision.id, revision.state, revision.resolution_kind, revision.option_unit_class, revision.option_pack_count
          from public.supplier_variant_resolution_revisions revision
          join public.suppliers supplier on supplier.id = revision.supplier_id and supplier.tenant_id = revision.tenant_id
         where revision.tenant_id = p_tenant_id and public.stock_cart_ali_internal(supplier.website, supplier.name)
           and public.stock_cart_item_internal(revision.listing_id) = public.stock_cart_item_internal(p_item_id)
           and revision.variant_key = 'sku:' || p_sku_id
         order by revision.created_at desc, revision.revision_number desc
         limit 1) known
      join public.supplier_variant_resolution_edges edge on edge.revision_id = known.id and edge.tenant_id = p_tenant_id
      join public.products product on product.id = edge.product_id and product.tenant_id = p_tenant_id
     where known.state = 'active';
  end if;

  if v_parts is null or exists (
       select 1 from jsonb_array_elements(v_parts) part
        where not exists (select 1 from public.products product
                           where product.id = (part ->> 'product')::uuid and product.tenant_id = p_tenant_id and product.is_active)) then
    return null;
  end if;
  return v_parts;
end;
$$;

-- Las líneas de un paquete: una por producto, con sus unidades y su parte del
-- precio. La suma es exacta: la última se lleva lo que sobre del redondeo.
create function public.supplier_order_pack_internal(
  p_tenant_id uuid, p_order_id uuid, p_first integer, p_code text, p_description text, p_net numeric, p_packs integer, p_parts jsonb, p_source jsonb)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_part record;
  v_line integer := p_first;
  v_rest numeric := p_net;
  v_net numeric;
  v_units integer;
begin
  for v_part in
    select part.value as said, part.ordinality as place, count(*) over () as parts
      from jsonb_array_elements(p_parts) with ordinality part
     order by part.ordinality
  loop
    v_units := greatest(coalesce((v_part.said ->> 'units')::integer, 1), 1);
    v_net := case when v_part.place = v_part.parts then v_rest else round(p_net * coalesce((v_part.said ->> 'share')::numeric, 1)) end;
    v_rest := v_rest - v_net;
    insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id, source)
    values (p_tenant_id, p_order_id, v_line, p_code, p_description, p_packs * v_units, v_net / (p_packs * v_units), v_net,
            nullif(v_part.said ->> 'product', '')::uuid,
            p_source || jsonb_strip_nulls(jsonb_build_object('packs', p_packs, 'units', v_units, 'share', coalesce((v_part.said ->> 'share')::numeric, 1))));
    v_line := v_line + 1;
  end loop;
  return v_line;
end;
$$;

-- Las líneas de un pedido de AliExpress. El total del pedido manda: el envío
-- cobrado y el redondeo van dentro de lo que costó cada cosa.
create function public.aliexpress_order_lines_internal(p_order public.aliexpress_orders, p_supplier_order uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_line record;
  v_next integer;
  v_rest numeric := (p_order).total;
  v_net numeric;
begin
  select coalesce(max(line.line_no), 0) + 1 into v_next from public.supplier_order_lines line where line.order_id = p_supplier_order;
  for v_line in
    select entry.value as said, entry.ordinality as place, count(*) over () as lines,
           coalesce((entry.value ->> 'paid')::numeric, 0) as paid, sum(coalesce((entry.value ->> 'paid')::numeric, 0)) over () as paid_all
      from jsonb_array_elements((p_order).lines) with ordinality entry
     order by entry.ordinality
  loop
    v_net := case when v_line.place = v_line.lines then v_rest
                  when v_line.paid_all > 0 then round((p_order).total * v_line.paid / v_line.paid_all)
                  else round((p_order).total / v_line.lines) end;
    v_rest := v_rest - v_net;
    v_next := public.supplier_order_pack_internal(
      (p_order).tenant_id, p_supplier_order, v_next, v_line.said ->> 'item_id',
      left(concat_ws(' · ', coalesce(v_line.said ->> 'title', v_line.said ->> 'name', 'Producto'), v_line.said ->> 'variant'), 300),
      v_net, greatest(coalesce((v_line.said ->> 'packs')::integer, 1), 1),
      coalesce(public.aliexpress_line_parts_internal((p_order).tenant_id, v_line.said ->> 'item_id', v_line.said ->> 'sku_id'),
               jsonb_build_array(jsonb_build_object('units',
                 coalesce(public.supplier_pack_internal(v_line.said ->> 'variant'), public.supplier_pack_internal(coalesce(v_line.said ->> 'title', v_line.said ->> 'name')), 1)))),
      jsonb_strip_nulls(jsonb_build_object(
        'order_id', (p_order).order_id, 'item_id', v_line.said ->> 'item_id', 'sku_id', v_line.said ->> 'sku_id',
        'variant', v_line.said ->> 'variant', 'photo', v_line.said ->> 'photo_url', 'store', (p_order).store)));
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. De los pedidos leídos, la compra
-- ---------------------------------------------------------------------------

create function public.aliexpress_purchases_settle_internal(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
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
    having bool_and(o.family_at is not null) or min(o.noted_at) < now() - interval '1 hour'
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
$$;

-- Los números de pedido que lleva una compra registrada.
create function public.aliexpress_invoice_numbers_internal(p_items jsonb)
returns setof text
language sql
immutable
set search_path = pg_catalog
as $$
  select distinct number.value
    from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]'::jsonb end) item
    cross join lateral jsonb_array_elements_text(
      case when jsonb_typeof(item.value -> 'source_order_numbers') = 'array' then item.value -> 'source_order_numbers' else '[]'::jsonb end) number
$$;

create function public.aliexpress_purchase_total_internal(p_order_id uuid)
returns void
language sql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  update public.supplier_orders so
     set net_amount = sums.total, tax_amount = 0, total_amount = sums.total, other_refs = coalesce(sums.numbers, '{}'), updated_at = clock_timestamp()
    from (select coalesce(sum(line.line_net), 0) as total, array_agg(distinct line.source ->> 'order_id') filter (where line.source ? 'order_id') as numbers
            from public.supplier_order_lines line where line.order_id = p_order_id) sums
   where so.id = p_order_id
$$;

-- ---------------------------------------------------------------------------
-- 5. Qué se lee, y guardar lo leído
-- ---------------------------------------------------------------------------

drop function public.aliexpress_reading_list_internal(uuid);
-- `orders`: los que no han terminado. `fresh`: los que se leen por primera vez, con
-- la foto y la variante de cada cosa. `around`: uno por compra, para buscar los demás.
create function public.aliexpress_reading_list_internal(p_tenant_id uuid, p_orders_only boolean default false)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with wanted as (
    select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units
      from (select 1 where not coalesce(p_orders_only, false)) whole
      cross join lateral public.stock_needs_now_internal(p_tenant_id) n
     where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0
  ), variants as (
    select v.item_id, v.sku_id, max(least(greatest(ceil(w.units / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from wanted w
      join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key and v.turn <= 3
     group by v.item_id, v.sku_id
  ), numbers as (
    select number as order_id
      from public.purchase_invoices invoice
      cross join lateral public.aliexpress_invoice_numbers_internal(invoice.items) number
     where invoice.tenant_id = p_tenant_id and invoice.status <> 'cancelled' and invoice.date > now() - interval '200 days'
    union
    select line.paid_order_ref from public.stock_cart_lines line
     where line.tenant_id = p_tenant_id and line.paid_order_ref is not null and line.ordered_on > current_date - 200
    union
    -- El que nunca se pudo leer se deja a los dos días.
    select known.order_id from public.aliexpress_orders known
     where known.tenant_id = p_tenant_id and known.noted_at > now() - interval '200 days'
       and (known.read_at is not null or known.noted_at > now() - interval '2 days')
  ), pending as (
    select numbers.order_id, known.read_at, known.created_text, known.family_at, known.lines
      from numbers
      left join public.aliexpress_orders known on known.tenant_id = p_tenant_id and known.order_id = numbers.order_id
     where numbers.order_id ~ '^\d{10,24}$'
       and (coalesce(known.status, '') not in ('FINISH', 'IN_CANCEL') or known.family_at is null)
     order by numbers.order_id desc
     limit 60
  )
  select jsonb_build_object(
    'variants', coalesce((select jsonb_agg(jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id, 'packs', v.packs)
                                           order by v.turn, v.item_id, v.sku_id)
                            from (select * from variants order by turn, item_id, sku_id limit 60) v), '[]'::jsonb),
    'orders', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending), '[]'::jsonb),
    'fresh', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending
                        where pending.read_at is null or not coalesce(pending.lines -> 0 ? 'title', false)), '[]'::jsonb),
    'around', coalesce((select jsonb_agg(seed.order_id order by seed.order_id desc)
                          from (select distinct on (coalesce(pending.created_text, pending.order_id)) pending.order_id
                                  from pending
                                 where pending.family_at is null
                                 order by coalesce(pending.created_text, pending.order_id), pending.order_id) seed), '[]'::jsonb));
$$;

drop function public.ask_aliexpress_reading_internal(uuid);
create function public.ask_aliexpress_reading_internal(p_tenant_id uuid, p_orders_only boolean default false)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_ticket text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if not exists (select 1 from public.aliexpress_connections connection
                  where connection.tenant_id = p_tenant_id and connection.access_until > clock_timestamp()) then
    return false;
  end if;
  insert into public.aliexpress_reads as reading (tenant_id, ticket_hash, ticket_until, orders_only)
  values (p_tenant_id, encode(extensions.digest(v_ticket, 'sha256'), 'hex'), clock_timestamp() + interval '5 minutes', coalesce(p_orders_only, false))
  on conflict (tenant_id) do update
     set asked_at = clock_timestamp(), ticket_hash = excluded.ticket_hash, ticket_until = excluded.ticket_until, run_id = null,
         orders_only = excluded.orders_only
   -- Dos personas que la piden juntas esperan la misma. Una de sólo pedidos no
   -- hace esperar a la de los precios.
   where reading.asked_at < clock_timestamp() - interval '2 minutes'
      or (reading.orders_only and not excluded.orders_only and reading.finished_at > reading.asked_at);
  if not found then
    return true;
  end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/aliexpress-catalog',
    headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
    body := jsonb_build_object('tenant_id', p_tenant_id, 'ticket', v_ticket),
    timeout_milliseconds := 150000);
  return true;
end;
$$;

create or replace function public.redeem_aliexpress_reading(p_tenant_id uuid, p_ticket text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_run uuid := gen_random_uuid();
  v_orders_only boolean;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_reads reading
     set ticket_hash = null, ticket_until = null, run_id = v_run
   where reading.tenant_id = p_tenant_id
     and reading.ticket_until > clock_timestamp()
     and reading.ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex')
  returning reading.orders_only into v_orders_only;
  if not found then
    return null;
  end if;
  return public.aliexpress_reading_list_internal(p_tenant_id, v_orders_only)
    || jsonb_build_object('run', v_run, 'country', 'CL', 'currency', 'CLP', 'language', 'es_ES');
end;
$$;

-- De una publicación AliExpress cotiza un envío cada tanto: si esta vez sólo vino
-- el precio, el envío sigue siendo el último que se supo. Y al terminar, los
-- pedidos leídos quedan como compra de inmediato.
create or replace function public.store_aliexpress_reading(
  p_tenant_id uuid, p_run uuid, p_quotes jsonb, p_orders jsonb, p_finished boolean, p_error text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading
    where reading.tenant_id = p_tenant_id and reading.run_id = p_run for update;
  if not found then
    return false;
  end if;
  insert into public.aliexpress_quotes as quote (
    tenant_id, item_id, sku_id, packs, state, title, variant, photo_url, store, store_id, rating, sold, currency, price, list_price,
    price_has_tax, stock, max_per_order, sku_attr, shipping, shipping_has_tax, shipping_code, shipping_name, free_over,
    days_min, days_max, properties, others, failed_at, error)
  select p_tenant_id, q.item_id, q.sku_id, q.packs, q.state, left(q.title, 500), left(q.variant, 300), left(q.photo_url, 1000),
         left(q.store, 200), left(q.store_id, 40), q.rating, left(q.sold, 40), q.currency, q.price, q.list_price,
         q.price_has_tax, q.stock, q.max_per_order, left(q.sku_attr, 500), q.shipping, q.shipping_has_tax, left(q.shipping_code, 120),
         left(q.shipping_name, 200), q.free_over, q.days_min, q.days_max, coalesce(q.properties, '{}'::jsonb), coalesce(q.others, '[]'::jsonb),
         case when q.error is not null then clock_timestamp() end, left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(
      item_id text, sku_id text, packs integer, state text, title text, variant text, photo_url text, store text, store_id text,
      rating numeric, sold text, currency text, price numeric, list_price numeric, price_has_tax boolean, stock integer,
      max_per_order integer, sku_attr text, shipping numeric, shipping_has_tax boolean, shipping_code text, shipping_name text,
      free_over numeric, days_min integer, days_max integer, properties jsonb, others jsonb, error text)
   where q.state is not null
  on conflict (tenant_id, item_id, sku_id) do update
     set packs = excluded.packs, state = excluded.state, read_at = clock_timestamp(), title = coalesce(excluded.title, quote.title),
         variant = coalesce(excluded.variant, quote.variant), photo_url = coalesce(excluded.photo_url, quote.photo_url),
         store = coalesce(excluded.store, quote.store), store_id = coalesce(excluded.store_id, quote.store_id),
         rating = excluded.rating, sold = excluded.sold, currency = excluded.currency, price = excluded.price,
         list_price = excluded.list_price, price_has_tax = excluded.price_has_tax, stock = excluded.stock,
         max_per_order = excluded.max_per_order, sku_attr = excluded.sku_attr,
         (shipping, shipping_has_tax, shipping_code, shipping_name, free_over, days_min, days_max) = (
           select case when keep then quote.shipping else excluded.shipping end,
                  case when keep then quote.shipping_has_tax else excluded.shipping_has_tax end,
                  case when keep then quote.shipping_code else excluded.shipping_code end,
                  case when keep then quote.shipping_name else excluded.shipping_name end,
                  case when keep then quote.free_over else excluded.free_over end,
                  case when keep then quote.days_min else excluded.days_min end,
                  case when keep then quote.days_max else excluded.days_max end
             from (select excluded.shipping is null and excluded.error is not null and quote.currency is not distinct from excluded.currency as keep) same),
         properties = excluded.properties, others = excluded.others, failed_at = excluded.failed_at, error = excluded.error;
  update public.aliexpress_quotes quote
     set failed_at = clock_timestamp(), error = left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(item_id text, sku_id text, state text, error text)
   where quote.tenant_id = p_tenant_id and quote.item_id = q.item_id and quote.sku_id = q.sku_id and q.state is null;
  insert into public.aliexpress_orders as known (
    tenant_id, order_id, status, logistics_status, created_text, paid_text, currency, total, store, store_id, lines, packages, read_at, error,
    noted_by, family_at)
  select p_tenant_id, o.order_id, left(o.status, 60), left(o.logistics_status, 60), left(o.created_text, 40), left(o.paid_text, 80),
         o.currency, o.total, left(o.store, 200), left(o.store_id, 40), coalesce(o.lines, '[]'::jsonb), coalesce(o.packages, '[]'::jsonb),
         case when o.error is null then clock_timestamp() end, left(o.error, 120),
         case when o.neighbour then 'neighbour' else 'purchase' end, case when o.family then clock_timestamp() end
    from jsonb_to_recordset(coalesce(p_orders, '[]'::jsonb)) as o(
      order_id text, status text, logistics_status text, created_text text, paid_text text, currency text, total numeric,
      store text, store_id text, lines jsonb, packages jsonb, error text, neighbour boolean, family boolean)
   where o.order_id is not null
  on conflict (tenant_id, order_id) do update
     set status = coalesce(excluded.status, known.status), logistics_status = coalesce(excluded.logistics_status, known.logistics_status),
         created_text = coalesce(excluded.created_text, known.created_text), paid_text = coalesce(excluded.paid_text, known.paid_text),
         currency = coalesce(excluded.currency, known.currency), total = coalesce(excluded.total, known.total),
         store = coalesce(excluded.store, known.store), store_id = coalesce(excluded.store_id, known.store_id),
         -- La foto y la variante se leen una vez.
         lines = case when excluded.error is not null then known.lines else coalesce((
                   select jsonb_agg(coalesce((select old.value from jsonb_array_elements(known.lines) old
                                               where old.value ->> 'item_id' is not distinct from line.value ->> 'item_id'
                                                 and old.value ->> 'sku_id' is not distinct from line.value ->> 'sku_id' limit 1), '{}'::jsonb)
                                    || jsonb_strip_nulls(line.value) order by line.ordinality)
                     from jsonb_array_elements(excluded.lines) with ordinality line), '[]'::jsonb) end,
         packages = case when excluded.error is null then excluded.packages else known.packages end,
         read_at = coalesce(excluded.read_at, known.read_at), error = excluded.error, family_at = coalesce(excluded.family_at, known.family_at);
  if p_finished then
    update public.aliexpress_reads reading
       set finished_at = clock_timestamp(), run_id = null, error = left(p_error, 120)
     where reading.tenant_id = p_tenant_id;
    begin
      perform public.aliexpress_purchases_settle_internal(p_tenant_id);
    exception when others then
      -- Lo leído ya quedó: la pasada de los diez minutos lo vuelve a intentar.
      raise warning 'aliexpress_purchases tenant=% error=%', p_tenant_id, sqlerrm;
    end;
  end if;
  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. El primer número
-- ---------------------------------------------------------------------------

-- El aviso de AliExpress: un pedido de la cuenta conectada cambió. La función que
-- lo recibe ya comprobó su firma. Se lee por la vía oficial: del aviso sólo se usa
-- el número.
create function public.note_aliexpress_notice(p_buyer text, p_order_id text, p_status text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  select connection.tenant_id into v_tenant
    from public.aliexpress_connections connection
   where connection.buyer_id = btrim(p_buyer) and p_order_id ~ '^[0-9]{15,20}$' and right(p_order_id, 4) = right(connection.buyer_id, 4)
   order by connection.connected_at desc
   limit 1;
  if v_tenant is null then
    return false;
  end if;
  insert into public.aliexpress_orders as known (tenant_id, order_id, noted_by, notice, notice_at)
  values (v_tenant, p_order_id, 'notice', left(p_status, 60), clock_timestamp())
  on conflict (tenant_id, order_id) do update set notice = excluded.notice, notice_at = excluded.notice_at;
  perform public.ask_aliexpress_reading_internal(v_tenant, true);
  return true;
end;
$$;

-- Alguien pegó un número, o el navegador del ERP vio la lista de pedidos.
create function public.follow_aliexpress_order_v1(p_text text, p_by text default 'person')
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.stock_team_tenant_internal();
  v_numbers text[];
  v_reading boolean;
begin
  if p_by not in ('person', 'browser') or length(p_text) > 20000 then
    raise exception 'aliexpress_order_invalid' using errcode = '22023';
  end if;
  if not exists (select 1 from public.aliexpress_connections connection
                  where connection.tenant_id = v_tenant and connection.access_until > clock_timestamp()) then
    raise exception 'aliexpress_not_connected' using errcode = '55000';
  end if;
  select array_agg(number order by number) into v_numbers
    from (select number from public.aliexpress_own_numbers_internal(v_tenant, p_text) number order by number limit 60) own;
  if v_numbers is null then
    raise exception '%', case when p_text ~ '[0-9]{15,20}' then 'aliexpress_order_not_ours' else 'aliexpress_order_number_missing' end using errcode = '22023';
  end if;
  insert into public.aliexpress_orders as known (tenant_id, order_id, noted_by)
  select v_tenant, number, p_by from unnest(v_numbers) number
  on conflict (tenant_id, order_id) do update set noted_at = clock_timestamp() where known.read_at is null;
  v_reading := exists (select 1 from public.aliexpress_orders o where o.tenant_id = v_tenant and o.order_id = any(v_numbers) and o.supplier_order_id is null);
  if v_reading then
    perform public.ask_aliexpress_reading_internal(v_tenant, true);
  end if;
  return public.aliexpress_purchase_v1(v_numbers[1]);
end;
$$;

-- En qué quedó la compra de ese número.
create function public.aliexpress_purchase_v1(p_number text)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.stock_team_tenant_internal();
  v_known public.aliexpress_orders%rowtype;
  v_order public.supplier_orders%rowtype;
begin
  select o.* into v_known from public.aliexpress_orders o where o.tenant_id = v_tenant and o.order_id = btrim(p_number);
  if v_known.order_id is null then
    raise exception 'aliexpress_order_not_ours' using errcode = 'P0002';
  end if;
  select so.* into v_order from public.supplier_orders so where so.id = v_known.supplier_order_id and so.tenant_id = v_tenant;
  return jsonb_strip_nulls(jsonb_build_object(
    'number', v_known.order_id,
    'state', case when v_order.id is not null then 'ready'
                  when v_known.read_at is not null and v_known.paid_text is null then 'unpaid'
                  when v_known.read_at is not null and public.aliexpress_order_void_internal(v_known) then 'cancelled'
                  when v_known.error is not null and exists (
                    select 1 from public.aliexpress_reads reading where reading.tenant_id = v_tenant and reading.finished_at > v_known.noted_at) then 'failed'
                  else 'reading' end,
    'order', case when v_order.id is not null then public.supplier_order_json_internal(v_order) end));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Decir qué trae un paquete
-- ---------------------------------------------------------------------------

-- Un paquete puede traer varias unidades, o dos productos distintos. Se dice antes
-- o al abrir la caja, y la próxima compra de esa variante ya lo trae.
create function public.supplier_order_pack_v1(p_line_id uuid, p_parts jsonb)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.stock_team_tenant_internal();
  v_line public.supplier_order_lines%rowtype;
  v_order public.supplier_orders%rowtype;
  v_group uuid[];
  v_net numeric;
  v_packs integer;
  v_shares numeric;
  v_parts jsonb;
  v_first integer;
begin
  if jsonb_typeof(p_parts) is distinct from 'array' or jsonb_array_length(p_parts) not between 1 and 6 then
    raise exception 'supplier_order_pack_invalid' using errcode = '22023';
  end if;
  select line.* into v_line from public.supplier_order_lines line where line.id = p_line_id and line.tenant_id = v_tenant;
  if not found then
    raise exception 'supplier_order_not_found' using errcode = 'P0002';
  end if;
  select so.* into v_order from public.supplier_orders so where so.id = v_line.order_id and so.tenant_id = v_tenant for update;
  if v_order.closed_at is not null or public.supplier_order_purchase_internal(v_order) is not null then
    raise exception 'supplier_order_closed' using errcode = '55000';
  end if;
  -- Las líneas del mismo paquete se escriben de nuevo juntas.
  select array_agg(line.id), sum(line.line_net), min(line.line_no) into v_group, v_net, v_first
    from public.supplier_order_lines line
   where line.order_id = v_order.id
     and (line.id = v_line.id or (v_line.source ? 'item_id' and line.source ->> 'order_id' = v_line.source ->> 'order_id'
          and line.source ->> 'item_id' = v_line.source ->> 'item_id' and line.source ->> 'sku_id' is not distinct from v_line.source ->> 'sku_id'));
  v_packs := coalesce((v_line.source ->> 'packs')::integer, v_line.quantity::integer);
  if v_net is null then
    raise exception 'supplier_order_pack_invalid' using errcode = '22023';
  end if;
  if exists (
       select 1 from jsonb_array_elements(p_parts) part
        where jsonb_typeof(part.value) <> 'object' or coalesce(part.value ->> 'units', '1') !~ '^[1-9][0-9]{0,3}$'
           or coalesce(part.value ->> 'share', '1') !~ '^(0(\.[0-9]{1,6})?|1(\.0{1,6})?)$'
           or (nullif(part.value ->> 'product', '') is not null and not exists (
                 select 1 from public.products product
                  where product.id::text = part.value ->> 'product' and product.tenant_id = v_tenant and product.is_active
                    and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)))) then
    raise exception 'supplier_order_pack_invalid' using errcode = '22023';
  end if;
  -- Sin decir cómo se reparte el precio, partes iguales.
  select sum((part.value ->> 'share')::numeric) into v_shares from jsonb_array_elements(p_parts) part;
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('product', part.value ->> 'product', 'units', coalesce((part.value ->> 'units')::integer, 1),
           'share', case when v_shares > 0 and not exists (select 1 from jsonb_array_elements(p_parts) x where not x.value ? 'share')
                         then round((part.value ->> 'share')::numeric / v_shares, 6)
                         else round(1.0 / jsonb_array_length(p_parts), 6) end)) order by part.ordinality)
    into v_parts from jsonb_array_elements(p_parts) with ordinality part;

  -- El número de línea no se repite: se escriben al final y vuelven a su lugar.
  perform public.supplier_order_pack_internal(
    v_tenant, v_order.id, (select max(line.line_no) + 1 from public.supplier_order_lines line where line.order_id = v_order.id),
    v_line.supplier_code, v_line.description, v_net, v_packs, v_parts, coalesce(v_line.source, '{}'::jsonb));
  delete from public.supplier_order_lines line where line.id = any(v_group);
  update public.supplier_orders so set updated_at = clock_timestamp() where so.id = v_order.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. En camino, y la caja
-- ---------------------------------------------------------------------------

do $lines$
declare
  source text := pg_get_functiondef('public.supplier_order_json_internal(public.supplier_orders)'::regprocedure);
  anchor text := '''unit_net'', l.unit_net, ''line_net'', l.line_net,';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar supplier_order_json_internal';
  end if;
  execute replace(source, anchor, anchor || '
             ''photo'', l.source ->> ''photo'', ''variant'', l.source ->> ''variant'', ''packs'', (l.source ->> ''packs'')::integer, ''units'', (l.source ->> ''units'')::integer,');
end
$lines$;

-- El que se sabe cuándo llega no se estima.
do $arrival$
declare
  source text := pg_get_functiondef('public.supplier_order_arrival_internal(public.supplier_orders,timestamptz)'::regprocedure);
  facts text := 'min(event.occurred_at) filter (where event.kind = ''received'') as received_at';
  due text := 'case when facts.shipped_at is not null then facts.shipped_at';
  latest text := 'greatest((p_order).ordered_at + make_interval(days => coalesce(days.slowest, 10)),';
begin
  if cardinality(string_to_array(source, facts)) <> 2 or cardinality(string_to_array(source, due)) <> 2 or cardinality(string_to_array(source, latest)) <> 2 then
    raise exception 'Revisar supplier_order_arrival_internal';
  end if;
  source := replace(source, facts, facts || ',
           max((event.details ->> ''eta'')::timestamptz) filter (where event.kind = ''shipped'' and event.source_type = ''portal'') as eta');
  source := replace(source, due, 'case when facts.eta is not null then facts.eta
                when facts.shipped_at is not null then facts.shipped_at');
  source := replace(source, latest, 'greatest(facts.eta + interval ''3 days'', (p_order).ordered_at + make_interval(days => coalesce(days.slowest, 10)),');
  execute source;
end
$arrival$;

-- La caja de AliExpress no trae papel: su número y su fecha son los de la compra, y
-- ya está pagada. Cada línea dice de qué paquete sale.
create or replace function public.supplier_order_box_v1(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_order public.supplier_orders%rowtype;
  v_lines jsonb;
  v_paid jsonb;
  v_mail jsonb;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  select so.* into v_order from public.supplier_orders so where so.id = p_order_id and so.tenant_id = v_tenant;
  if not found then
    raise exception 'supplier_order_not_found' using errcode = 'P0002';
  end if;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', l.id, 'code', case when l.source ? 'item_id' then null else l.supplier_code end, 'description', l.description,
           'quantity', l.quantity::integer, 'unit', l.unit_net,
           'photo', l.source ->> 'photo', 'variant', l.source ->> 'variant', 'packs', (l.source ->> 'packs')::integer, 'units', (l.source ->> 'units')::integer,
           'pack', case when l.source ? 'item_id' then concat_ws(':', l.source ->> 'order_id', l.source ->> 'item_id', l.source ->> 'sku_id') end,
           'link', case when l.source ->> 'item_id' ~ '^[0-9]+$' then 'https://es.aliexpress.com/item/' || (l.source ->> 'item_id') || '.html' end,
           -- Un pedido que todavía viaja no va a estar en la caja.
           'coming', (select true from public.aliexpress_orders o
                       where o.tenant_id = v_tenant and o.order_id = l.source ->> 'order_id' and not public.aliexpress_order_here_internal(o)),
           'product', case when p.id is not null then jsonb_strip_nulls(jsonb_build_object(
              'id', p.id, 'name', coalesce(nullif(btrim(p.website_name), ''), p.name), 'sku', p.sku,
              'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
              'stock', coalesce(p.stock_quantity, p.inventory_qty, 0), 'cost', p.cost,
              'supply', case when coalesce(p.purchase_treatment, 'inventory') = 'workshop_consumable' then true end)) end,
           'candidates', case when p.id is null then public.supplier_line_candidates_internal(v_tenant, l.description) end))
           order by l.line_no)
    into v_lines
    from public.supplier_order_lines l
    left join public.products chosen on chosen.id = l.product_id and chosen.tenant_id = v_tenant
    left join public.products p on p.id = coalesce(chosen.merged_into_product_id, chosen.id) and p.tenant_id = v_tenant and p.is_active
   where l.order_id = v_order.id and l.tenant_id = v_tenant;

  select jsonb_build_object('on', paid.booked_on, 'amount', paid.amount) into v_paid
    from public.supplier_order_payment_internal(v_order, null) paid;
  if v_paid is null and v_order.paid_at is not null then
    v_paid := jsonb_build_object('on', public.tenant_business_date(v_tenant, v_order.paid_at), 'amount', v_order.total_amount);
  end if;

  -- El número que el proveedor mandó por correo, si es uno solo.
  select jsonb_build_object('number', min(e.details->>'folio'), 'on', min(public.tenant_business_date(v_tenant, e.occurred_at))) into v_mail
    from public.supplier_order_events e
   where e.order_id = v_order.id and e.kind = 'invoiced' and nullif(btrim(e.details->>'folio'), '') is not null
  having count(distinct e.details->>'folio') = 1;
  if v_mail is null and v_order.paid_at is not null then
    v_mail := jsonb_build_object('number', v_order.order_ref, 'on', public.tenant_business_date(v_tenant, v_order.ordered_at));
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'id', v_order.id, 'supplier_id', v_order.supplier_id,
    'supplier', (select s.name from public.suppliers s where s.id = v_order.supplier_id and s.tenant_id = v_tenant),
    'ref', v_order.order_ref, 'ordered_at', v_order.ordered_at,
    'arrived_at', (select min(e.occurred_at) from public.supplier_order_events e where e.order_id = v_order.id and e.kind = 'delivered'),
    'net', v_order.net_amount, 'total', v_order.total_amount, 'no_tax', nullif(public.supplier_order_no_tax_internal(v_order), false),
    'ready', v_order.lines_state = 'ok' and v_order.origin <> 'erp' and v_lines is not null,
    'closed', case when v_order.closed_at is not null then true end,
    'purchase_id', public.supplier_order_purchase_internal(v_order),
    -- Donde se le reclama lo que cobró y no venía.
    'chat', public.supplier_order_chat_internal(v_tenant, v_order.supplier_id)->>'conversation_id',
    'paid', v_paid, 'document', v_mail, 'lines', coalesce(v_lines, '[]'::jsonb)))
    || jsonb_build_object('waiting', public.supplier_order_boxes_waiting_internal(v_tenant, v_order.id));
end;
$$;

-- El pago de lo que ya se pagó al comprar: el movimiento del banco si la cartola
-- llegó y, si no, con tarjeta el día de la compra. La conciliación lo encuentra
-- después, igual que cuando se anota a mano.
do $receive$
declare
  source text := pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure);
  method text := 'where m.tenant_id = v_tenant and m.is_active and m.code = ''transfer''
     order by m.sort_order, m.id limit 1;';
  receipt text := '  v_receipt := public.create_purchase_goods_receipt(';
  paid text := '''paid_on'', case when v_payment is not null then v_paid.booked_on end';
begin
  if cardinality(string_to_array(source, method)) <> 2 or cardinality(string_to_array(source, receipt)) <> 2 or cardinality(string_to_array(source, paid)) <> 2 then
    raise exception 'Revisar supplier_order_receive_v1';
  end if;
  source := replace(source, method, 'where m.tenant_id = v_tenant and m.is_active and m.code in (''transfer'', ''card'')
     order by (m.code = ''card'') = (v_order.paid_at is not null) desc, m.sort_order, m.id limit 1;');
  source := replace(source, receipt, '  if v_paid.row_id is null and v_order.paid_at is not null then
    select m.id into v_method from public.payment_methods m
     where m.tenant_id = v_tenant and m.is_active and m.code = ''card'' order by m.sort_order, m.id limit 1;
    if v_method is not null then
      begin
        insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
        values (v_tenant, v_invoice.id, v_method, v_total,
                (public.tenant_business_date(v_tenant, v_order.paid_at) + time ''12:00'') at time zone v_zone,
                coalesce(v_number, v_internal), ''supplier-order:'' || v_invoice.id)
        returning id into v_payment;
      exception when insufficient_privilege then
        v_payment := null;
      end;
    end if;
  end if;

' || receipt);
  source := replace(source, paid, '''paid_on'', case when v_payment is not null then coalesce(v_paid.booked_on, public.tenant_business_date(v_tenant, v_order.paid_at)) end');
  execute source;
end
$receive$;

-- ---------------------------------------------------------------------------
-- 9. Los demás que leen pedidos
-- ---------------------------------------------------------------------------

-- Una publicación tiene varias variantes con el mismo código: lo aprendido por el
-- código o por el nombre no vale para ellas. Lo suyo está en el punto 3.
do $settle$
declare
  source text := pg_get_functiondef('public.supplier_orders_settle_internal(uuid)'::regprocedure);
  pending text := 'where so.tenant_id = p_tenant_id and l.product_id is null
  ), bought as (';
  known text := 'where so.tenant_id = p_tenant_id and l.product_id is null
     order by l.id, po.ordered_at desc';
begin
  if cardinality(string_to_array(source, pending)) <> 2 or cardinality(string_to_array(source, known)) <> 2 then
    raise exception 'Revisar supplier_orders_settle_internal';
  end if;
  source := replace(source, pending, 'where so.tenant_id = p_tenant_id and l.product_id is null and not coalesce(l.source ? ''item_id'', false)
  ), bought as (');
  source := replace(source, known, 'where so.tenant_id = p_tenant_id and l.product_id is null and not coalesce(l.source ? ''item_id'', false)
     order by l.id, po.ordered_at desc');
  execute source;
end
$settle$;

create or replace function public.supplier_orders_settle_all_v1()
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid;
  v_done integer := 0;
begin
  for v_tenant in
    select b.tenant_id from public.mail_mailboxes b where b.is_active
    union
    select connection.tenant_id from public.aliexpress_connections connection
  loop
    begin
      perform public.aliexpress_purchases_settle_internal(v_tenant);
    exception when others then
      raise warning 'aliexpress_purchases tenant=% error=%', v_tenant, sqlerrm;
    end;
    perform public.supplier_orders_settle_internal(v_tenant);
    begin
      perform public.job_parts_settle_internal(v_tenant);
      perform public.job_parts_tell_internal(v_tenant, clock_timestamp());
    exception when others then
      raise warning 'job_parts tenant=% error=%', v_tenant, sqlerrm;
    end;
    v_done := v_done + 1;
  end loop;
  return v_done;
end;
$$;

-- Un pedido del carro es uno de los que trae la compra.
do $asks$
declare
  source text := pg_get_functiondef('public.stock_need_asks_open_internal(uuid)'::regprocedure);
  anchor text := 'and so.order_ref=a.paid_order_ref and so.lines_state=''ok''';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar stock_need_asks_open_internal';
  end if;
  execute replace(source, anchor, 'and (so.order_ref=a.paid_order_ref or a.paid_order_ref=any(so.other_refs)) and so.lines_state=''ok''');
end
$asks$;

-- El precio de hoy se busca también en las variantes que se dijeron al ingresar
-- una caja. Si esa línea ya estaba identificada en su compra, vale esa.
create or replace function public.aliexpress_variants_internal(p_tenant_id uuid)
returns table(need_key text, item_id text, sku_id text, units integer, pack_in_doubt boolean, share numeric,
              product_id uuid, bought_on date, paid_unit numeric, turn integer)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with ali as materialized (
    select s.id from public.suppliers s
     where s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)
  ), known as (
    select distinct on (r.listing_id, r.variant_key) r.*
      from public.supplier_variant_resolution_revisions r
     where r.tenant_id = p_tenant_id and r.supplier_id in (select id from ali)
     order by r.listing_id, r.variant_key, r.revision_number desc
  ), parts as (
    select member.need_key, public.stock_cart_item_internal(known.listing_id) as item_id,
           substring(known.variant_key from '^sku:(\d+)$') as sku_id, known.listing_id, known.variant_key,
           edge.catalog_units_per_purchase as entered, edge.allocation_ratio as share, edge.product_id,
           case when known.resolution_kind = 'single' and known.option_unit_class in ('pair', 'piece')
                then greatest(edge.catalog_units_per_purchase, coalesce(known.option_pack_count, 1))
                else edge.catalog_units_per_purchase end as units,
           member.bought_on as product_bought_on, member.bought_cost
      from known
      join public.supplier_variant_resolution_edges edge on edge.revision_id = known.id and edge.tenant_id = p_tenant_id
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = edge.product_id
     where known.state = 'active' and known.variant_key ~ '^sku:\d+$'
  ), priced as (
    select parts.need_key, parts.item_id, parts.sku_id, parts.units::integer as units, parts.units > parts.entered as pack_in_doubt, parts.share,
           parts.product_id, line.on_day, parts.product_bought_on,
           -- Lo pagado por unidad de verdad: si «4 pares» entraron como uno, se divide por cuatro.
           round(case when line.on_day is not null then line.unit_cost * parts.entered / parts.units else parts.bought_cost end, 2) as paid_unit
      from parts
      left join lateral (
        select invoice.date::date as on_day, l.unit_cost
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where l.tenant_id = p_tenant_id and l.product_id = parts.product_id and invoice.status <> 'cancelled'
           and l.source_item ->> 'supplier_listing_id' = parts.listing_id
           and l.source_item ->> 'supplier_variant_key' = parts.variant_key
         order by invoice.date desc limit 1) line on true
  ), boxed as (
    select distinct on (line.source ->> 'item_id', line.source ->> 'sku_id', coalesce(product.merged_into_product_id, product.id))
           member.need_key, line.source ->> 'item_id' as item_id, line.source ->> 'sku_id' as sku_id, (line.source ->> 'units')::integer as units,
           (line.source ->> 'share')::numeric as share, coalesce(product.merged_into_product_id, product.id) as product_id,
           (so.ordered_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as on_day, member.bought_on as product_bought_on,
           round(line.unit_net, 2) as paid_unit
      from public.supplier_order_lines line
      join public.supplier_orders so on so.id = line.order_id and so.tenant_id = line.tenant_id
      join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, product.id)
     where line.tenant_id = p_tenant_id and line.source ->> 'item_id' ~ '^\d+$' and line.source ->> 'sku_id' ~ '^\d+$'
       and so.supplier_id in (select id from ali)
       and not exists (select 1 from priced where priced.item_id = line.source ->> 'item_id' and priced.sku_id = line.source ->> 'sku_id')
       and not exists (select 1 from public.purchase_invoice_lines entered
                        where entered.tenant_id = p_tenant_id and entered.product_id = line.product_id
                          and entered.source_item -> 'source_order_numbers' ? (line.source ->> 'order_id')
                          and entered.source_item ->> 'supplier_variant_key' ~ '^sku:\d+$')
     order by line.source ->> 'item_id', line.source ->> 'sku_id', coalesce(product.merged_into_product_id, product.id), so.ordered_at desc
  ), every as (
    select priced.need_key, priced.item_id, priced.sku_id, priced.units, priced.pack_in_doubt, priced.share, priced.product_id,
           priced.on_day, priced.product_bought_on, priced.paid_unit from priced
    union all
    select boxed.need_key, boxed.item_id, boxed.sku_id, greatest(coalesce(boxed.units, 1), 1), false, coalesce(boxed.share, 1), boxed.product_id,
           boxed.on_day, boxed.product_bought_on, boxed.paid_unit from boxed
  )
  select every.need_key, every.item_id, every.sku_id, every.units, every.pack_in_doubt, every.share, every.product_id,
         coalesce(every.on_day, every.product_bought_on), every.paid_unit,
         (row_number() over (partition by every.need_key
                             order by every.on_day desc nulls last, every.product_bought_on desc nulls last, every.item_id, every.sku_id))::integer
    from every;
$$;

-- Los que ya conocía se vuelven a leer una vez: ahora con su foto, su variante, el
-- primer movimiento del bulto y los demás pedidos de su compra.
update public.aliexpress_orders set noted_at = clock_timestamp();

revoke all on function
  public.aliexpress_moment_internal(text), public.aliexpress_order_void_internal(public.aliexpress_orders),
  public.aliexpress_order_here_internal(public.aliexpress_orders), public.aliexpress_own_numbers_internal(uuid, text),
  public.supplier_pack_internal(text), public.aliexpress_line_parts_internal(uuid, text, text),
  public.supplier_order_pack_internal(uuid, uuid, integer, text, text, numeric, integer, jsonb, jsonb),
  public.aliexpress_order_lines_internal(public.aliexpress_orders, uuid), public.aliexpress_purchases_settle_internal(uuid),
  public.aliexpress_invoice_numbers_internal(jsonb), public.aliexpress_purchase_total_internal(uuid),
  public.aliexpress_reading_list_internal(uuid, boolean), public.ask_aliexpress_reading_internal(uuid, boolean),
  public.note_aliexpress_notice(text, text, text), public.follow_aliexpress_order_v1(text, text),
  public.aliexpress_purchase_v1(text), public.supplier_order_pack_v1(uuid, jsonb)
from public, anon, authenticated, service_role;
grant execute on function public.note_aliexpress_notice(text, text, text) to service_role;
grant execute on function public.follow_aliexpress_order_v1(text, text), public.aliexpress_purchase_v1(text), public.supplier_order_pack_v1(uuid, jsonb)
  to authenticated;

commit;
