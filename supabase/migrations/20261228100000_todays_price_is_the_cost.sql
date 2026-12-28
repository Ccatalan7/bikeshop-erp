-- El precio de hoy en AliExpress es el costo de lo que falta pedir.
--
-- Hasta aquí lo que falta se valoraba con la última compra. Para lo que ya se
-- compró en AliExpress se conoce cuánto cobra hoy por la misma variante, con
-- su envío, y cuántas unidades trae el paquete. Una sola función elige la
-- oferta de cada ficha y todo lo demás la hereda en `buy`: qué conviene pedir
-- primero, la lista, el carro, «Hoy» y el asistente.
--
-- Nace apagado: `aliexpress_prices_mode` = 'on' en los ajustes del taller lo
-- enciende y cualquier otro valor lo apaga, sin publicar la app.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function public.aliexpress_prices_on_internal(p_tenant_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select s.value = 'on' from public.company_settings s
                    where s.tenant_id = p_tenant_id and s.key = 'aliexpress_prices_mode'), false)
$$;

-- La cuenta dice también si rigen los precios de hoy, cuándo se leyeron y si se
-- están leyendo ahora: con eso el carro sabe qué mostrar sin otra consulta.
create or replace function public.aliexpress_connection_v1()
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
declare
  v_tenant_id uuid := public.stock_team_tenant_internal();
  v_connection public.aliexpress_connections%rowtype;
begin
  select connection.* into v_connection
    from public.aliexpress_connections connection
   where connection.tenant_id = v_tenant_id;
  return jsonb_strip_nulls(jsonb_build_object(
    'state', case
      when v_connection.access_secret_id is null then 'none'
      when v_connection.access_until > clock_timestamp() then 'active'
      else 'ended' end,
    'account', v_connection.account,
    'connected_at', v_connection.connected_at,
    'until', v_connection.refresh_until,
    'error', v_connection.last_error,
    'can_connect', public.can_edit_tenant_settings(v_tenant_id),
    'prices', nullif(public.aliexpress_prices_on_internal(v_tenant_id), false),
    'read_at', (select max(quote.read_at) from public.aliexpress_quotes quote where quote.tenant_id = v_tenant_id),
    'reading', (select true from public.aliexpress_reads reading
                 where reading.tenant_id = v_tenant_id and reading.asked_at > clock_timestamp() - interval '3 minutes'
                   and (reading.finished_at is null or reading.finished_at < reading.asked_at))));
end;
$$;

-- De las variantes con que ya se compró cada ficha, la que hoy sale más barata
-- puesta acá; si ninguna se puede comprar, el motivo que antes se arregla solo.
-- `unit_cost` es por unidad del taller y sirve para comparar. Para pagar
-- mandan el paquete entero y su envío.
create function public.aliexpress_offers_internal(p_tenant_id uuid)
returns table(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  with read as (
    select v.*, q.packs, q.stock, q.read_at, q.variant, q.photo_url, q.store, q.rating, q.sold, q.days_min, q.days_max,
           case when q.state = 'ok' and (q.price is null or q.shipping is null) then 'unread' else q.state end as state,
           -- Con el IVA, si la vía oficial dice que no viene en el precio.
           round(q.price * case when q.price_has_tax is false then 1.19 else 1 end) as pack_cost,
           round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) as shipping_cost,
           (q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on
      from public.aliexpress_variants_internal(p_tenant_id) v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id
     -- Un precio de hace más de una semana ya no es el de hoy, y en otra moneda no se suma.
     where q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
  ), costed as (
    select read.*, case when read.state = 'ok'
                        then round((read.pack_cost * read.packs + read.shipping_cost) * read.share / (read.packs * read.units), 2) end as cost
      from read
  )
  select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost,
         jsonb_strip_nulls(jsonb_build_object(
           'state', c.state, 'item_id', c.item_id, 'sku_id', c.sku_id, 'units', c.units, 'pack_in_doubt', nullif(c.pack_in_doubt, false),
           'share', nullif(trim_scale(c.share), 1), 'pack_cost', c.pack_cost, 'shipping_cost', c.shipping_cost, 'stock', c.stock,
           'variant', c.variant, 'photo_url', c.photo_url, 'store', c.store, 'rating', c.rating, 'sold', c.sold,
           'unit_cost', c.cost, 'paid', c.paid_unit, 'bought_on', c.bought_on, 'read_at', c.read_at,
           'arrives_from', c.read_on + c.days_min, 'arrives_to', c.read_on + c.days_max))
    from costed c
   order by c.need_key, c.product_id, c.cost,
            array_position(array['unread', 'out_of_stock', 'not_shipped', 'sku_gone', 'item_gone'], c.state), c.turn
$$;

-- Lo que cuesta traer esas unidades. De un paquete no se compra una parte, y
-- de un juego delantero y trasero se pagan los dos.
create function public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
returns numeric language sql immutable
set search_path = pg_catalog as $$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) end
$$;

-- Lo propuesto se completa hasta el paquete: siete, si vienen de a cuatro, son
-- ocho. Así la base, la pantalla y el pedido hablan de lo mismo.
create function public.stock_need_whole_packs_internal(p_buy jsonb, p_units integer)
returns integer language sql immutable
set search_path = pg_catalog as $$
  select case when p_units > 0 and p_buy #>> '{ali,state}' = 'ok'
              then (ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,units}')::integer)::integer
              else p_units end
$$;

create function public.patch_function_internal(p_function regprocedure, p_edits jsonb)
returns void language plpgsql
set search_path = pg_catalog, pg_temp as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
  v_times integer;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    v_times := cardinality(string_to_array(v_source, v_edit ->> 'old')) - 1;
    if v_times <> coalesce((v_edit ->> 'times')::integer, 1) then
      raise exception 'Revisar %: se esperaba % veces y está %: %', p_function, coalesce(v_edit ->> 'times', '1'), v_times, left(v_edit ->> 'old', 80);
    end if;
    v_source := replace(v_source, v_edit ->> 'old', v_edit ->> 'new');
  end loop;
  execute v_source;
end
$$;

-- Qué se propone comprar para cada necesidad y con qué margen.
select public.patch_function_internal('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_object('old', E'  ), buying as (\n', 'new',
    E'  ), offers as materialized (\n'
    '    select offer.* from (select 1 where public.aliexpress_prices_on_internal(p_tenant_id)) shown\n'
    '      cross join lateral public.aliexpress_offers_internal(p_tenant_id) offer\n'
    '  ), buying as (\n'),
  jsonb_build_object('old', 'coalesce(member.bought_cost, product.cost)', 'times', 3,
    'new', 'coalesce(offers.unit_cost, member.bought_cost, product.cost)'),
  jsonb_build_object('old', E'''supplier_id'', supplier.id, ''supplier'', supplier.name)) end as buy',
    'new', E'''supplier_id'', supplier.id, ''supplier'', supplier.name, ''ali'', offers.offer)) end as buy'),
  jsonb_build_object('old', E'     where member.tenant_id = p_tenant_id\n     order by member.need_key, (member.bought_on > current_date - 540)',
    'new', E'      left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id\n'
           '        and public.stock_cart_ali_internal(supplier.website, supplier.name)\n'
           '     where member.tenant_id = p_tenant_id\n     order by member.need_key, (member.bought_on > current_date - 540)')));

select public.patch_function_internal('public.stock_needs_now_internal(uuid)', jsonb_build_array(
  jsonb_build_object('old', E'         case\n           when f.by_eye then\n             case when f.rhythm = ''always''',
    'new', E'         public.stock_need_whole_packs_internal(f.buy, case\n           when f.by_eye then\n             case when f.rhythm = ''always'''),
  jsonb_build_object('old', E'           else 0 end::integer,\n         case\n           when f.enabled then',
    'new', E'           else 0 end::integer),\n         public.stock_need_whole_packs_internal(f.buy, case\n           when f.enabled then'),
  jsonb_build_object('old', E'           else 0 end::integer,\n         f.buy, f.worth',
    'new', E'           else 0 end::integer),\n         f.buy, f.worth')));

-- Las demás fichas que sirven, para elegir otra con su precio de hoy.
select public.patch_function_internal('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_object('old', 'with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant))',
    'new', E'with asks as materialized (select * from public.stock_need_asks_open_internal(v_tenant)),\n'
           '           offers as materialized (select offer.* from (select 1 where public.aliexpress_prices_on_internal(v_tenant)) shown\n'
           '                                    cross join lateral public.aliexpress_offers_internal(v_tenant) offer)'),
  jsonb_build_object('old', '''cost'', coalesce(member.bought_cost, product.cost)',
    'new', '''ali'', offers.offer, ''cost'', coalesce(offers.unit_cost, member.bought_cost, product.cost)'),
  jsonb_build_object('old', 'left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id',
    'new', E'left join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = member.tenant_id\n'
           '                   left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id\n'
           '                     and public.stock_cart_ali_internal(supplier.website, supplier.name)')));

-- Lo que el equipo dejó decidido en el carro.
select public.patch_function_internal('public.stock_cart_rows_internal(uuid)', jsonb_build_array(
  jsonb_build_object('old', '''cost'',coalesce(case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost),',
    'new', '''ali'',o.offer,''cost'',coalesce(o.unit_cost,case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost),'),
  jsonb_build_object('old', 'left join public.stock_need_products m on m.product_id=p.id and m.tenant_id=c.tenant_id',
    'new', E'left join public.stock_need_products m on m.product_id=p.id and m.tenant_id=c.tenant_id\n'
           '    left join lateral (select x.* from public.aliexpress_offers_internal(p_tenant) x\n'
           '                        where x.need_key=m.need_key and x.product_id=p.id) o\n'
           '      on public.aliexpress_prices_on_internal(p_tenant) and public.stock_cart_ali_internal(s.website,s.name)')));

-- «Hoy» y el asistente suman lo mismo que el carro.
select public.patch_function_internal('public.agent_today_stock_internal(uuid,uuid,timestamptz)', jsonb_build_array(
  jsonb_build_object('old', 'n.suggest * coalesce((n.buy->>''cost'')::numeric, 0) as net',
    'new', 'public.stock_need_order_cost_internal(n.buy, n.suggest) as net')));

select public.patch_function_internal('public.assistant_list_stock_needs_v1(text,text,integer)', jsonb_build_array(
  jsonb_build_object('old', 'sum(suggest * coalesce((buy->>''cost'')::numeric, 0)) over () as must_net',
    'new', 'sum(public.stock_need_order_cost_internal(buy, suggest)) over () as must_net'),
  jsonb_build_object('old', '''orderNet'', round(r.units * coalesce((r.buy->>''cost'')::numeric, 0))',
    'new', '''orderNet'', round(public.stock_need_order_cost_internal(r.buy, r.units))'),
  jsonb_build_object('old', 'then ''Ese costo es lo que se paga: no lleva IVA aparte'' end,', 'new',
    E'then ''Ese costo es lo que se paga: no lleva IVA aparte'' end,\n'
    '             -- El precio de hoy ya está en el costo: aquí, de dónde sale y cuándo llegaría.\n'
    '             case when r.units > 0 then case r.buy #>> ''{ali,state}''\n'
    '               when ''ok'' then concat_ws('', '', ''Precio de hoy en AliExpress con envío: ''\n'
    '                 || ceil(r.units / (r.buy #>> ''{ali,units}'')::numeric) || case when r.buy #>> ''{ali,units}'' = ''1'' then '' de una unidad'' else '' de '' || (r.buy #>> ''{ali,units}'') end,\n'
    '                 ''antes '' || round((r.buy #>> ''{ali,paid}'')::numeric) || '' cada una y hoy '' || round((r.buy ->> ''cost'')::numeric),\n'
    '                 ''llegaría entre el '' || to_char((r.buy #>> ''{ali,arrives_from}'')::date, ''DD-MM'') || '' y el '' || to_char((r.buy #>> ''{ali,arrives_to}'')::date, ''DD-MM''))\n'
    '               when ''out_of_stock'' then ''AliExpress hoy no tiene stock de la que se compró: el costo es el de la compra anterior''\n'
    '               when ''sku_gone'' then ''AliExpress ya no tiene esa opción: el costo es el de la compra anterior''\n'
    '               when ''item_gone'' then ''La publicación que se compró ya no está: el costo es el de la compra anterior''\n'
    '               when ''not_shipped'' then ''Esa publicación ya no la mandan a Chile: el costo es el de la compra anterior'' end end,')));

drop function public.patch_function_internal(regprocedure, jsonb);

revoke all on function public.aliexpress_prices_on_internal(uuid), public.aliexpress_offers_internal(uuid),
  public.stock_need_order_cost_internal(jsonb, numeric), public.stock_need_whole_packs_internal(jsonb, integer)
  from public, anon, authenticated, service_role;

commit;
