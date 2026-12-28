-- Lo que AliExpress cobra de verdad.
--
-- La primera lectura (2026-12-28) se comparó con la página y con los dieciocho
-- pedidos que el taller ya había pagado:
--
-- · El precio oficial viene sin IVA, y la página pide hasta 16 % menos: la
--   oferta especial y el descuento por cantidad no aparecen en él.
-- · Al pagar, AliExpress descontó 17, 30 y 34 % en las tres compras. Con el
--   precio oficial como costo, esas compras se habrían visto 42 y 51 % más
--   caras de lo que fueron; restando lo que se obtuvo en las anteriores, 14 a 19.
-- · El envío es gratis desde $9.000 por compra completa y no por publicación:
--   de diecinueve líneas ninguna lo pagó, tampoco una de $2.300.
--
-- El costo de hoy es entonces el precio oficial con IVA, menos lo que esa cuenta
-- suele obtener, y a su lado va cuánto sería sin ese descuento (`list_cost`). Se
-- mide con los pedidos del último año, así que se corrige con cada compra. Con
-- menos de tres pedidos conocidos no se descuenta nada.
--
-- Cada lectura deja además el precio del día: con unas semanas se ve cuándo baja.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

create table public.aliexpress_price_days (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  item_id text not null,
  sku_id text not null,
  day date not null,
  state text not null,
  currency text,
  price numeric,
  stock integer,
  constraint aliexpress_price_days_pkey primary key (tenant_id, item_id, sku_id, day)
);
comment on table public.aliexpress_price_days is
  'El precio oficial de cada variante, un renglón por día: para saber si hoy está más barata que de costumbre.';
alter table public.aliexpress_price_days enable row level security;
revoke all on public.aliexpress_price_days from public, anon, authenticated;
grant all on public.aliexpress_price_days to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''aliexpress_reads''';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''aliexpress_price_days''');
end
$policy$;

create function public.keep_aliexpress_price_day_internal()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp as $$
begin
  insert into public.aliexpress_price_days (tenant_id, item_id, sku_id, day, state, currency, price, stock)
  values (new.tenant_id, new.item_id, new.sku_id, (new.read_at at time zone public.workshop_time_zone_internal(new.tenant_id))::date,
          new.state, new.currency, new.price, new.stock)
  on conflict (tenant_id, item_id, sku_id, day) do update
    set state = excluded.state, currency = excluded.currency, price = excluded.price, stock = excluded.stock;
  return null;
end
$$;
revoke all on function public.keep_aliexpress_price_day_internal() from public, anon, authenticated, service_role;
create trigger keep_aliexpress_price_day after insert or update of read_at on public.aliexpress_quotes
  for each row execute function public.keep_aliexpress_price_day_internal();
insert into public.aliexpress_price_days (tenant_id, item_id, sku_id, day, state, currency, price, stock)
select q.tenant_id, q.item_id, q.sku_id, (q.read_at at time zone public.workshop_time_zone_internal(q.tenant_id))::date, q.state, q.currency, q.price, q.stock
  from public.aliexpress_quotes q
on conflict do nothing;

-- Qué parte del precio suele descontarle AliExpress a esta cuenta al pagar.
create function public.aliexpress_discount_internal(p_tenant_id uuid)
returns numeric language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select case when count(distinct known.order_id) >= 3
              then least(greatest(round(sum(line.discount) / sum(line.sale), 2), 0), 0.5) else 0 end
    from public.aliexpress_orders known
    cross join lateral jsonb_to_recordset(known.lines) as line(sale numeric, discount numeric, paid numeric)
   where known.tenant_id = p_tenant_id
     and left(known.created_text, 10) >= to_char(current_date - 365, 'YYYY-MM-DD')
     and line.sale > 0 and line.paid > 0 and line.discount >= 0
$$;
revoke all on function public.aliexpress_discount_internal(uuid) from public, anon, authenticated, service_role;

create or replace function public.aliexpress_offers_internal(p_tenant_id uuid)
returns table(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount
  ), read as (
    select v.*, q.packs, q.stock, q.read_at, q.variant, q.photo_url, q.store, q.rating, q.sold, q.days_min, q.days_max, q.free_over,
           case when q.state = 'ok' and (q.price is null or q.shipping is null) then 'unread' else q.state end as state,
           -- Con el IVA, si la vía oficial dice que no viene en el precio.
           q.price * case when q.price_has_tax is false then 1.19 else 1 end as list_cost,
           q.price * case when q.price_has_tax is false then 1.19 else 1 end * (1 - usual.discount) as pack_cost,
           -- Gratis desde un monto por compra completa: con el resto del pedido se pasa.
           case when q.free_over is not null then 0
                else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           (q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on
      from usual
     cross join public.aliexpress_variants_internal(p_tenant_id) v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id
     -- Un precio de hace más de una semana ya no es el de hoy, y en otra moneda no se suma.
     where q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
  ), costed as (
    select read.*, case when read.state = 'ok'
                        then round((round(read.pack_cost) * read.packs + read.shipping_cost) * read.share / (read.packs * read.units), 2) end as cost
      from read
  )
  select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost,
         jsonb_strip_nulls(jsonb_build_object(
           'state', c.state, 'item_id', c.item_id, 'sku_id', c.sku_id, 'units', c.units, 'pack_in_doubt', nullif(c.pack_in_doubt, false),
           'share', nullif(trim_scale(c.share), 1), 'pack_cost', round(c.pack_cost), 'shipping_cost', c.shipping_cost, 'stock', c.stock,
           -- Lo que se pagaría sin el descuento habitual, y desde cuánto el envío es gratis.
           'list_cost', nullif(round(c.list_cost), round(c.pack_cost)), 'free_over', c.free_over,
           'variant', c.variant, 'photo_url', c.photo_url, 'store', c.store, 'rating', c.rating, 'sold', c.sold,
           'unit_cost', c.cost, 'paid', c.paid_unit, 'bought_on', c.bought_on, 'read_at', c.read_at,
           'arrives_from', c.read_on + c.days_min, 'arrives_to', c.read_on + c.days_max))
    from costed c
   order by c.need_key, c.product_id, c.cost,
            array_position(array['unread', 'out_of_stock', 'not_shipped', 'sku_gone', 'item_gone'], c.state), c.turn
$$;

-- Era la misma cuenta escrita otra vez, y nadie la llamaba: el carro y las demás
-- pantallas leen `buy.ali`.
drop function public.aliexpress_prices_v1();

-- El asistente dice que descuenta lo habitual y cuánto sería sin eso.
do $patch$
declare
  v_source text := pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure);
  v_edit text[];
begin
  foreach v_edit slice 1 in array array[
    [$old$'Precio de hoy en AliExpress con envío: '$old$,
     $new$'Precio de hoy en AliExpress con IVA y envío'
                 || coalesce(', menos el ' || round(100 - 100 * (r.buy #>> '{ali,pack_cost}')::numeric / nullif((r.buy #>> '{ali,list_cost}')::numeric, 0))
                             || ' % que suele descontar al pagar', '') || ': '$new$],
    [$old$' cada una y hoy ' || round((r.buy ->> 'cost')::numeric),$old$,
     $new$' cada una y hoy ' || round((r.buy ->> 'cost')::numeric)
                 || coalesce(' (sin ese descuento, ' || round((r.buy ->> 'cost')::numeric * (r.buy #>> '{ali,list_cost}')::numeric
                             / nullif((r.buy #>> '{ali,pack_cost}')::numeric, 0)) || ')', ''),$new$]
  ] loop
    if cardinality(string_to_array(v_source, v_edit[1])) <> 2 then
      raise exception 'Revisar lo que lee el asistente: %', left(v_edit[1], 60);
    end if;
    v_source := replace(v_source, v_edit[1], v_edit[2]);
  end loop;
  execute v_source;
end
$patch$;

commit;
