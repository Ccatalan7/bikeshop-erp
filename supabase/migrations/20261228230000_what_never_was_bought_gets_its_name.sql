-- Lo que se compra por primera vez en AliExpress llega con su producto (2026-12-28).
--
-- Una compra entra sola desde 20261228220000, pero la variante que nadie había
-- comprado quedaba «sin producto», con el título que tradujo una máquina
-- («auriculares» por un juego de dirección). Al terminar una lectura, la función
-- `aliexpress-catalog` le pasa esas variantes a Claude con su foto y los nombres
-- del catálogo, y él dice qué producto es, cuántas trae el paquete y cómo se
-- llamaría si hay que crearlo.
--
-- Medido el 2026-12-28 con las 27 variantes ya compradas: acertó todas las que
-- dio por seguras, y de paso mostró que un asiento estaba dos veces en el
-- catálogo. Lo seguro queda puesto y marcado «por confirmar» hasta que alguien
-- revisa la caja; lo dudoso sólo se ofrece primero al elegir. Nada de esto enseña
-- la variante para la próxima vez hasta que una persona la ingresa.

set lock_timeout = '5s';

-- 1. Lo que se sabe de una variante ------------------------------------------------

create table if not exists public.aliexpress_item_names (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  item_id text not null,
  sku_id text not null default '',
  name text,
  units integer not null default 1,
  parts jsonb not null default '[]'::jsonb,
  sure boolean not null default false,
  tries integer not null default 0,
  model text,
  asked_at timestamptz not null default clock_timestamp(),
  read_at timestamptz,
  primary key (tenant_id, item_id, sku_id),
  constraint aliexpress_item_names_units check (units between 1 and 1000),
  constraint aliexpress_item_names_parts check (jsonb_typeof(parts) = 'array')
);
comment on table public.aliexpress_item_names is
  'Qué es una variante de AliExpress que el taller nunca había comprado, según Claude: sus productos, cuántas trae el paquete y con qué nombre crearla.';
alter table public.aliexpress_item_names enable row level security;
revoke all on table public.aliexpress_item_names from public, anon, authenticated;

-- Se vuelve a preguntar: no hace falta recuperarla con el taller.
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''aliexpress_orders''';
begin
  if source like '%aliexpress_item_names%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''aliexpress_item_names''');
end
$policy$;

-- 2. Qué falta reconocer -----------------------------------------------------------

-- Nulo si no falta nada, que es lo normal: así ninguna lectura paga por mandar el
-- catálogo. Una variante se intenta tres veces; después la elige una persona.
create or replace function public.aliexpress_items_to_name_internal(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_items jsonb;
begin
  with missing as (
    select line.source ->> 'item_id' as item_id, coalesce(line.source ->> 'sku_id', '') as sku_id,
           (array_agg(line.source ->> 'order_id' order by so.ordered_at desc))[1] as number,
           (array_agg(line.source ->> 'variant' order by so.ordered_at desc))[1] as variant,
           (array_agg(line.source ->> 'photo' order by so.ordered_at desc))[1] as photo,
           (array_agg(line.description order by so.ordered_at desc))[1] as description,
           (array_agg(round(line.line_net / greatest(coalesce((line.source ->> 'packs')::numeric, 1), 1)) order by so.ordered_at desc))[1] as price,
           max(so.ordered_at) as bought_at
      from public.supplier_order_lines line
      join public.supplier_orders so on so.id = line.order_id and so.tenant_id = line.tenant_id
     where line.tenant_id = p_tenant_id and line.product_id is null and line.source ->> 'item_id' ~ '^[0-9]+$'
       and so.ordered_at > now() - interval '200 days' and so.closed_reason is distinct from 'cancelled'
     group by 1, 2
  ), chosen as (
    select missing.* from missing
     where not exists (
       select 1 from public.aliexpress_item_names known
        where known.tenant_id = p_tenant_id and known.item_id = missing.item_id and known.sku_id = missing.sku_id
          and (known.name is not null or known.tries >= 3))
     order by missing.bought_at desc, missing.item_id, missing.sku_id
     limit 12
  ), asked as (
    insert into public.aliexpress_item_names as known (tenant_id, item_id, sku_id, tries)
    select p_tenant_id, chosen.item_id, chosen.sku_id, 1 from chosen
    on conflict (tenant_id, item_id, sku_id) do update set tries = known.tries + 1, asked_at = clock_timestamp()
  )
  select jsonb_agg(jsonb_build_object(
           'item_id', chosen.item_id, 'sku_id', chosen.sku_id, 'variant', chosen.variant, 'photo', chosen.photo, 'price', chosen.price,
           'title', coalesce(said.line ->> 'title', chosen.description), 'name', said.line ->> 'name') order by chosen.bought_at desc, chosen.item_id, chosen.sku_id)
    into v_items
    from chosen
    left join lateral (
      select entry as line
        from public.aliexpress_orders o
        cross join lateral jsonb_array_elements(o.lines) entry
       where o.tenant_id = p_tenant_id and o.order_id = chosen.number
         and entry ->> 'item_id' = chosen.item_id and coalesce(entry ->> 'sku_id', '') = chosen.sku_id
       limit 1) said on true;
  if v_items is null then
    return null;
  end if;
  return jsonb_build_object(
    'items', v_items,
    'catalog', (
      select jsonb_agg(jsonb_build_object('id', product.id, 'name', coalesce(nullif(btrim(product.website_name), ''), product.name), 'brand', product.brand) order by product.name, product.id)
        from public.products product
       where product.tenant_id = p_tenant_id and product.is_active and product.merged_into_product_id is null
         and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)),
    -- Cómo cuenta el taller lo que trae un paquete.
    'known', coalesce((
      select jsonb_agg(past.said) from (
        select jsonb_build_object(
                 'title', left(max(split_part(line.description, ' · ', 1)), 90), 'variant', max(line.source ->> 'variant'),
                 'parts', jsonb_agg(jsonb_build_object('name', coalesce(nullif(btrim(product.website_name), ''), product.name), 'units', (line.source ->> 'units')::integer) order by line.line_no)) as said
          from public.supplier_order_lines line
          join public.supplier_orders so on so.id = line.order_id
          join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
         where line.tenant_id = p_tenant_id and line.source ? 'item_id' and not line.source ? 'guess'
         group by line.order_id, line.source ->> 'order_id', line.source ->> 'item_id', line.source ->> 'sku_id'
         order by max(so.ordered_at) desc, max(line.line_no) desc
         limit 30) past), '[]'::jsonb));
end;
$$;

-- 3. Ponerlo en las compras --------------------------------------------------------

-- La compra abierta recibe lo seguro, por confirmar. La que alguien ya registró a
-- mano sólo aprende la variante si ese producto está en su factura.
create or replace function public.aliexpress_names_apply_internal(p_tenant_id uuid)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_pack record;
  v_parts jsonb;
  v_guess boolean;
  v_count integer := 0;
begin
  perform pg_advisory_xact_lock(hashtextextended('supplier_orders:' || p_tenant_id::text, 0));
  for v_pack in
    select line.order_id, line.source ->> 'order_id' as number, line.source ->> 'item_id' as item_id, line.source ->> 'sku_id' as sku_id,
           array_agg(line.id) as ids, sum(line.line_net) as net, min(line.supplier_code) as code, min(line.description) as description,
           max((line.source ->> 'packs')::integer) as packs, (array_agg(line.source order by line.line_no))[1] as source,
           known.name, known.units, known.parts, known.sure,
           (select event.source_id from public.supplier_order_events event
             where event.order_id = line.order_id and event.kind = 'registered' and event.source_type = 'purchase_invoice' order by event.occurred_at limit 1) as invoice_id
      from public.supplier_order_lines line
      join public.supplier_orders so on so.id = line.order_id and so.tenant_id = line.tenant_id
      join public.aliexpress_item_names known on known.tenant_id = p_tenant_id and known.item_id = line.source ->> 'item_id'
       and known.sku_id = coalesce(line.source ->> 'sku_id', '') and known.name is not null
     where line.tenant_id = p_tenant_id and so.closed_reason is distinct from 'cancelled'
     group by line.order_id, 2, 3, 4, known.name, known.units, known.parts, known.sure
    having bool_and(line.product_id is null) and not bool_or(line.source ? 'named')
     order by line.order_id, min(line.line_no)
  loop
    v_guess := false;
    v_parts := null;
    if v_pack.invoice_id is not null then
      if jsonb_array_length(v_pack.parts) > 0 and not exists (
           select 1 from jsonb_array_elements(v_pack.parts) part
            where not exists (
              select 1 from public.purchase_invoice_lines entered
               where entered.tenant_id = p_tenant_id and entered.purchase_invoice_id::text = v_pack.invoice_id
                 and entered.product_id = (part ->> 'product')::uuid
                 and entered.quantity >= coalesce(v_pack.packs, 1) * (part ->> 'units')::numeric)) then
        v_parts := v_pack.parts;
      end if;
    elsif v_pack.sure and jsonb_array_length(v_pack.parts) > 0 then
      v_parts := v_pack.parts;
      v_guess := true;
    else
      v_parts := jsonb_build_array(jsonb_build_object('units', v_pack.units));
    end if;
    if v_parts is null then
      update public.supplier_order_lines line set source = line.source || '{"named":true}' where line.id = any(v_pack.ids);
      continue;
    end if;
    select jsonb_agg(part.value || jsonb_build_object('share', round(1.0 / jsonb_array_length(v_parts), 6)) order by part.ordinality)
      into v_parts from jsonb_array_elements(v_parts) with ordinality part;
    perform public.supplier_order_pack_internal(
      p_tenant_id, v_pack.order_id, (select max(line.line_no) + 1 from public.supplier_order_lines line where line.order_id = v_pack.order_id),
      v_pack.code, v_pack.description, v_pack.net, coalesce(v_pack.packs, 1), v_parts,
      v_pack.source || case when v_guess then '{"named":true,"guess":true}'::jsonb else '{"named":true}'::jsonb end);
    delete from public.supplier_order_lines line where line.id = any(v_pack.ids);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.save_aliexpress_item_names(p_tenant_id uuid, p_model text, p_items jsonb)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_said jsonb;
  v_parts jsonb;
  v_whole boolean;
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) > 12 then
    raise exception 'aliexpress_names_invalid' using errcode = '22023';
  end if;
  for v_said in select value from jsonb_array_elements(p_items) loop
    -- Sólo productos vivos de este taller, cada uno una vez.
    select coalesce(jsonb_agg(jsonb_build_object('product', product.id, 'units', least(greatest((part.value ->> 'units')::integer, 1), 1000)) order by part.ordinality), '[]'::jsonb),
           count(product.id) = coalesce(jsonb_array_length(nullif(v_said -> 'products', 'null'::jsonb)), 0) and count(product.id) = count(distinct product.id) and count(product.id) between 1 and 6
      into v_parts, v_whole
      from jsonb_array_elements(coalesce(nullif(v_said -> 'products', 'null'::jsonb), '[]'::jsonb)) with ordinality part
      left join public.products product on product.id::text = part.value ->> 'id' and product.tenant_id = p_tenant_id and product.is_active
       and product.merged_into_product_id is null and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false);
    update public.aliexpress_item_names known
       set name = left(nullif(btrim(v_said ->> 'name'), ''), 120),
           units = least(greatest(coalesce((v_said ->> 'units')::integer, 1), 1), 1000),
           parts = case when v_whole then v_parts else '[]'::jsonb end,
           sure = v_whole and coalesce((v_said ->> 'sure')::boolean, false),
           model = left(p_model, 80), read_at = clock_timestamp()
     where known.tenant_id = p_tenant_id and known.item_id = v_said ->> 'item_id' and known.sku_id = coalesce(v_said ->> 'sku_id', '');
  end loop;
  return public.aliexpress_names_apply_internal(p_tenant_id);
end;
$$;

-- 4. La próxima vez ----------------------------------------------------------------

-- Lo que puso Claude no enseña la variante hasta que una persona ingresa la caja.
do $learn$
declare
  source text := pg_get_functiondef('public.aliexpress_line_parts_internal(uuid,text,text)'::regprocedure);
  whole text := 'having bool_and(seen.product_id is not null)';
begin
  if source like '%seen.source ? ''guess''%' then return; end if;
  if cardinality(string_to_array(source, whole)) <> 2 then
    raise exception 'Revisar aliexpress_line_parts_internal';
  end if;
  execute replace(source, whole, whole || ' and not bool_or(seen.source ? ''guess'')');
  source := pg_get_functiondef('public.aliexpress_variants_internal(uuid)'::regprocedure);
  whole := 'and so.supplier_id in (select id from ali)';
  if cardinality(string_to_array(source, whole)) <> 2 then
    raise exception 'Revisar aliexpress_variants_internal';
  end if;
  execute replace(source, whole, whole || ' and not line.source ? ''guess''');
end
$learn$;

-- Si vuelve a venir antes de eso, se propone de nuevo sin preguntarle a nadie.
create or replace function public.aliexpress_order_lines_internal(p_order public.aliexpress_orders, p_supplier_order uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_line record;
  v_known public.aliexpress_item_names%rowtype;
  v_parts jsonb;
  v_more jsonb;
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
    v_more := '{}'::jsonb;
    v_parts := public.aliexpress_line_parts_internal((p_order).tenant_id, v_line.said ->> 'item_id', v_line.said ->> 'sku_id');
    if v_parts is null then
      select known.* into v_known from public.aliexpress_item_names known
       where known.tenant_id = (p_order).tenant_id and known.item_id = v_line.said ->> 'item_id'
         and known.sku_id = coalesce(v_line.said ->> 'sku_id', '') and known.name is not null;
      if v_known.name is not null then
        v_more := '{"named":true}'::jsonb;
        if v_known.sure and not exists (
             select 1 from jsonb_array_elements(v_known.parts) part
              where not exists (select 1 from public.products product
                                 where product.id = (part ->> 'product')::uuid and product.tenant_id = (p_order).tenant_id and product.is_active
                                   and product.merged_into_product_id is null)) then
          v_more := '{"named":true,"guess":true}'::jsonb;
          select jsonb_agg(part.value || jsonb_build_object('share', round(1.0 / jsonb_array_length(v_known.parts), 6)) order by part.ordinality)
            into v_parts from jsonb_array_elements(v_known.parts) with ordinality part;
        end if;
      end if;
    end if;
    v_next := public.supplier_order_pack_internal(
      (p_order).tenant_id, p_supplier_order, v_next, v_line.said ->> 'item_id',
      left(concat_ws(' · ', coalesce(v_line.said ->> 'title', v_line.said ->> 'name', 'Producto'), v_line.said ->> 'variant'), 300),
      v_net, greatest(coalesce((v_line.said ->> 'packs')::integer, 1), 1),
      coalesce(v_parts,
               jsonb_build_array(jsonb_build_object('units',
                 coalesce(v_known.units, public.supplier_pack_internal(v_line.said ->> 'variant'), public.supplier_pack_internal(coalesce(v_line.said ->> 'title', v_line.said ->> 'name')), 1)))),
      v_more || jsonb_strip_nulls(jsonb_build_object(
        'order_id', (p_order).order_id, 'item_id', v_line.said ->> 'item_id', 'sku_id', v_line.said ->> 'sku_id',
        'variant', v_line.said ->> 'variant', 'photo', v_line.said ->> 'photo_url', 'store', (p_order).store)));
    v_known := null;
  end loop;
end;
$$;

-- Decir qué trae el paquete, o ingresar la caja, es confirmarlo.
do $confirm$
declare
  pack text := pg_get_functiondef('public.supplier_order_pack_v1(uuid,jsonb)'::regprocedure);
  pack_old text := 'v_packs, v_parts, coalesce(v_line.source, ''{}''::jsonb));';
  receive text := pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure);
  receive_old text := 'update public.supplier_order_lines l set product_id = v_product
       where l.id = v_line.id and l.product_id is distinct from v_product;';
begin
  if receive like '%l.source ? ''guess''%' then return; end if;
  if cardinality(string_to_array(pack, pack_old)) <> 2 then
    raise exception 'Revisar supplier_order_pack_v1';
  end if;
  if cardinality(string_to_array(receive, receive_old)) <> 2 then
    raise exception 'Revisar supplier_order_receive_v1';
  end if;
  execute replace(pack, pack_old, 'v_packs, v_parts, coalesce(v_line.source, ''{}''::jsonb) - ''guess''::text);');
  execute replace(receive, receive_old, 'update public.supplier_order_lines l set product_id = v_product, source = l.source - ''guess''::text
       where l.id = v_line.id and (l.product_id is distinct from v_product or l.source ? ''guess'');');
end
$confirm$;

-- 5. En la caja --------------------------------------------------------------------

-- Los que se le parecen, para elegir: primero lo que dijo Claude, y se busca con
-- el nombre que le daría el taller y no con el título de la publicación.
create or replace function public.supplier_line_options_internal(p_tenant_id uuid, p_description text, p_source jsonb)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  with known as (
    select said.name, said.parts from public.aliexpress_item_names said
     where said.tenant_id = p_tenant_id and said.item_id = p_source ->> 'item_id' and said.sku_id = coalesce(p_source ->> 'sku_id', '') and said.name is not null
  ), told as (
    select part.ordinality as turn, jsonb_strip_nulls(jsonb_build_object(
             'id', p.id, 'name', coalesce(nullif(btrim(p.website_name), ''), p.name), 'sku', p.sku,
             'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
             'stock', coalesce(p.stock_quantity, p.inventory_qty, 0), 'cost', p.cost,
             'supply', case when coalesce(p.purchase_treatment, 'inventory') = 'workshop_consumable' then true end)) as option
      from known
      cross join lateral jsonb_array_elements(known.parts) with ordinality part
      join public.products p on p.id = (part.value ->> 'product')::uuid and p.tenant_id = p_tenant_id and p.is_active and p.merged_into_product_id is null
  ), alike as (
    select 100 + entry.ordinality as turn, entry.value as option
      from jsonb_array_elements(public.supplier_line_candidates_internal(p_tenant_id, coalesce((select known.name from known), p_description))) with ordinality entry
     where not exists (select 1 from told where told.option ->> 'id' = entry.value ->> 'id')
  )
  select coalesce(jsonb_agg(best.option order by best.turn), '[]'::jsonb)
    from (select * from told union all select * from alike order by turn limit 4) best
$$;

do $box$
declare
  source text := pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure);
  options text := '''candidates'', case when p.id is null then public.supplier_line_candidates_internal(v_tenant, l.description) end))';
  arrived text := '''net'', v_order.net_amount,';
begin
  if source like '%supplier_line_options_internal%' then return; end if;
  if cardinality(string_to_array(source, options)) <> 2 or cardinality(string_to_array(source, arrived)) <> 2 then
    raise exception 'Revisar supplier_order_box_v1';
  end if;
  source := replace(source, arrived, '''arrival'', public.supplier_order_arrival_internal(v_order), ' || arrived);
  execute replace(source, options, '''guess'', case when p.id is not null and l.source ? ''guess'' then true end,
           ''name'', case when l.source ? ''item_id'' then (
              select said.name from public.aliexpress_item_names said
               where said.tenant_id = v_tenant and said.item_id = l.source ->> ''item_id'' and said.sku_id = coalesce(l.source ->> ''sku_id'', '''')) end,
           ''candidates'', case when p.id is null then public.supplier_line_options_internal(v_tenant, l.description, l.source) end))');
end
$box$;

-- 6. Lo que viene en camino dice cuándo llega ----------------------------------------

do $transit$
declare
  source text := pg_get_functiondef('public.supplier_orders_in_transit_internal(uuid)'::regprocedure);
  orders text := 'jsonb_agg(public.supplier_order_json_internal(so) order by so.ordered_at desc)';
  assistant text := pg_get_functiondef('public.assistant_list_incoming_orders_v1(integer)'::regprocedure);
  arrived text := '''arrivedOn'', ((o->>''delivered_at'')::timestamptz at time zone v_timezone)::date::text,';
  loose text := '''arrivedOn'', ((s->>''delivered_at'')::timestamptz at time zone v_timezone)::date::text,';
begin
  if assistant like '%expectedBy%' then return; end if;
  if cardinality(string_to_array(source, orders)) <> 2 then
    raise exception 'Revisar supplier_orders_in_transit_internal';
  end if;
  if cardinality(string_to_array(assistant, arrived)) <> 2 or cardinality(string_to_array(assistant, loose)) <> 2 then
    raise exception 'Revisar assistant_list_incoming_orders_v1';
  end if;
  execute replace(source, orders, 'jsonb_agg(public.supplier_order_json_internal(so)
               || jsonb_strip_nulls(jsonb_build_object(''arrival'', public.supplier_order_arrival_internal(so))) order by so.ordered_at desc)');
  assistant := replace(assistant, arrived, arrived || '
             ''expectedOn'', o #>> ''{arrival,on}'', ''expectedBy'', o #>> ''{arrival,latest}'',');
  execute replace(assistant, loose, loose || '
             ''expectedOn'', null, ''expectedBy'', null,');
end
$transit$;

-- 7. El navegador ------------------------------------------------------------------

-- Abrir un pedido en el navegador del ERP basta para que entre su compra. Mirar uno
-- de hace meses no la trae de vuelta.
do $browser$
declare
  source text := pg_get_functiondef('public.aliexpress_purchases_settle_internal(uuid)'::regprocedure);
  ready text := 'having bool_and(o.family_at is not null) or min(o.noted_at) < now() - interval ''1 hour''';
begin
  if source like '%o.noted_by = ''browser''%' then return; end if;
  if cardinality(string_to_array(source, ready)) <> 2 then
    raise exception 'Revisar aliexpress_purchases_settle_internal';
  end if;
  execute replace(source, ready, 'having (bool_and(o.family_at is not null) or min(o.noted_at) < now() - interval ''1 hour'')
       and (not bool_or(o.noted_by = ''browser'') or public.aliexpress_moment_internal(o.created_text) > now() - interval ''30 days'')');
end
$browser$;

-- 8. Permisos ----------------------------------------------------------------------

revoke all on function
  public.aliexpress_items_to_name_internal(uuid), public.aliexpress_names_apply_internal(uuid), public.save_aliexpress_item_names(uuid, text, jsonb),
  public.aliexpress_order_lines_internal(public.aliexpress_orders, uuid), public.supplier_line_options_internal(uuid, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.aliexpress_items_to_name_internal(uuid), public.save_aliexpress_item_names(uuid, text, jsonb) to service_role;

comment on function public.aliexpress_items_to_name_internal(uuid) is
  'Lo comprado en AliExpress que todavía no tiene producto, con el catálogo para reconocerlo. Nulo si no falta nada.';
comment on function public.save_aliexpress_item_names(uuid, text, jsonb) is
  'Guarda qué dijo Claude que es cada variante y pone lo seguro en las compras abiertas, por confirmar.';
