-- Cuánto cuesta hoy, puesto en Chile, lo que el taller ya compró en AliExpress.
--
-- La regla de cuánto pedir (20261220120000) dice qué falta; el costo que
-- mostraba era el de la compra anterior. Con la vía oficial conectada
-- (20261228070000) se lee, para cada cosa que falta, la misma variante que ya
-- se compró: si sigue a la venta, precio, stock, envío a Chile y llegada. No
-- busca marcas nuevas ni compra nada.
--
-- También se leen los pedidos cuyo número ya conoce el ERP, los hechos a mano
-- incluidos: en qué van y cuánto costó cada línea.
--
-- El paquete manda: «4 pares» son cuatro, aunque la vez anterior haya entrado
-- como uno (20261220141000). En ese caso se dice.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.aliexpress_quotes (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  item_id text not null,
  sku_id text not null,
  packs integer not null default 1,
  state text not null,
  read_at timestamptz not null default clock_timestamp(),
  title text,
  variant text,
  photo_url text,
  store text,
  store_id text,
  rating numeric,
  sold text,
  currency text,
  price numeric,
  list_price numeric,
  price_has_tax boolean,
  stock integer,
  max_per_order integer,
  sku_attr text,
  shipping numeric,
  shipping_has_tax boolean,
  shipping_code text,
  shipping_name text,
  free_over numeric,
  days_min integer,
  days_max integer,
  properties jsonb not null default '{}'::jsonb,
  others jsonb not null default '[]'::jsonb,
  failed_at timestamptz,
  error text,
  constraint aliexpress_quotes_pkey primary key (tenant_id, item_id, sku_id),
  constraint aliexpress_quotes_state check (state in ('ok', 'out_of_stock', 'sku_gone', 'item_gone', 'not_shipped')),
  constraint aliexpress_quotes_packs check (packs between 1 and 10000)
);
comment on table public.aliexpress_quotes is
  'La última lectura oficial de cada variante ya comprada: precio por paquete, stock y envío a Chile para los paquetes que faltan. No es una compra ni un costo del inventario.';
comment on column public.aliexpress_quotes.others is
  'Las otras variantes de la publicación, para cuando la de siempre ya no está.';
comment on column public.aliexpress_quotes.failed_at is
  'Algo de la última lectura no se pudo (error dice qué): lo demás sigue siendo de read_at.';

create table public.aliexpress_orders (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  order_id text not null,
  status text,
  logistics_status text,
  created_text text,
  paid_text text,
  currency text,
  total numeric,
  store text,
  store_id text,
  lines jsonb not null default '[]'::jsonb,
  packages jsonb not null default '[]'::jsonb,
  read_at timestamptz,
  error text,
  constraint aliexpress_orders_pkey primary key (tenant_id, order_id)
);
comment on table public.aliexpress_orders is
  'Los pedidos de AliExpress cuyo número conoce el ERP, como los cuenta la vía oficial. La compra contable y la recepción siguen en su lugar.';

create table public.aliexpress_reads (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  asked_at timestamptz not null default clock_timestamp(),
  ticket_hash text,
  ticket_until timestamptz,
  run_id uuid,
  finished_at timestamptz,
  error text,
  constraint aliexpress_reads_pkey primary key (tenant_id)
);
comment on table public.aliexpress_reads is
  'La lectura en curso y la última terminada. El boleto sirve una vez y dura cinco minutos.';

alter table public.aliexpress_quotes enable row level security;
alter table public.aliexpress_orders enable row level security;
alter table public.aliexpress_reads enable row level security;
revoke all on public.aliexpress_quotes, public.aliexpress_orders, public.aliexpress_reads from public, anon, authenticated;
grant all on public.aliexpress_quotes, public.aliexpress_orders, public.aliexpress_reads to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''aliexpress_connections''';
begin
  if source like '%aliexpress_quotes%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''aliexpress_quotes'', ''aliexpress_orders'', ''aliexpress_reads''');
end
$policy$;

-- ---------------------------------------------------------------------------
-- Qué variantes se compraron, para qué necesidad y cuánto trae el paquete
-- ---------------------------------------------------------------------------

-- `units` son unidades del taller por paquete. Lo que dice la publicación
-- («4 pares») manda sobre lo que entró la vez anterior, y `pack_in_doubt` lo
-- deja a la vista. `share` reparte el precio de un juego delantero y trasero.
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
    select parts.*, line.on_day, line.unit_cost
      from parts
      left join lateral (
        select invoice.date::date as on_day, l.unit_cost
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where l.tenant_id = p_tenant_id and l.product_id = parts.product_id and invoice.status <> 'cancelled'
           and l.source_item ->> 'supplier_listing_id' = parts.listing_id
           and l.source_item ->> 'supplier_variant_key' = parts.variant_key
         order by invoice.date desc limit 1) line on true
  )
  select priced.need_key, priced.item_id, priced.sku_id, priced.units::integer, priced.units > priced.entered,
         priced.share, priced.product_id, coalesce(priced.on_day, priced.product_bought_on),
         -- Lo pagado por unidad de verdad: si «4 pares» entraron como uno, se divide por cuatro.
         round(case when priced.on_day is not null then priced.unit_cost * priced.entered / priced.units
                    else priced.bought_cost end, 2),
         (row_number() over (partition by priced.need_key
                             order by priced.on_day desc nulls last, priced.product_bought_on desc nulls last, priced.item_id))::integer
    from priced;
$$;

-- Lo que toca leer: para lo que falta, hasta tres variantes ya compradas, con
-- los paquetes que cubren lo que falta; y los pedidos que no han terminado.
create or replace function public.aliexpress_reading_list_internal(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with wanted as (
    select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units
      from public.stock_needs_now_internal(p_tenant_id) n
     where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0
  ), variants as (
    select v.item_id, v.sku_id, max(least(greatest(ceil(w.units / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from wanted w
      join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key and v.turn <= 3
     group by v.item_id, v.sku_id
  ), numbers as (
    select distinct number.value as order_id
      from public.purchase_invoices invoice
      cross join lateral jsonb_array_elements(case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end) item
      cross join lateral jsonb_array_elements_text(
        case when jsonb_typeof(item.value -> 'source_order_numbers') = 'array' then item.value -> 'source_order_numbers' else '[]'::jsonb end) number
     where invoice.tenant_id = p_tenant_id and invoice.status <> 'cancelled' and invoice.date > now() - interval '200 days'
    union
    select line.paid_order_ref from public.stock_cart_lines line
     where line.tenant_id = p_tenant_id and line.paid_order_ref is not null and line.ordered_on > current_date - 200
  )
  select jsonb_build_object(
    'variants', coalesce((select jsonb_agg(jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id, 'packs', v.packs)
                                           order by v.turn, v.item_id, v.sku_id)
                            from (select * from variants order by turn, item_id, sku_id limit 60) v), '[]'::jsonb),
    'orders', coalesce((select jsonb_agg(n.order_id order by n.order_id desc)
                          from (select numbers.order_id from numbers
                                  left join public.aliexpress_orders known on known.tenant_id = p_tenant_id and known.order_id = numbers.order_id
                                 where numbers.order_id ~ '^\d{10,24}$'
                                   and coalesce(known.status, '') not in ('FINISH', 'IN_CANCEL')
                                 order by numbers.order_id desc limit 40) n), '[]'::jsonb));
$$;

-- ---------------------------------------------------------------------------
-- La lectura
-- ---------------------------------------------------------------------------

create or replace function public.ask_aliexpress_reading_internal(p_tenant_id uuid)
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
  insert into public.aliexpress_reads as reading (tenant_id, ticket_hash, ticket_until)
  values (p_tenant_id, encode(extensions.digest(v_ticket, 'sha256'), 'hex'), clock_timestamp() + interval '5 minutes')
  on conflict (tenant_id) do update
     set asked_at = clock_timestamp(), ticket_hash = excluded.ticket_hash, ticket_until = excluded.ticket_until, run_id = null
   -- Dos personas que la piden juntas esperan la misma.
   where reading.asked_at < clock_timestamp() - interval '2 minutes';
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
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_reads reading
     set ticket_hash = null, ticket_until = null, run_id = v_run
   where reading.tenant_id = p_tenant_id
     and reading.ticket_until > clock_timestamp()
     and reading.ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex');
  if not found then
    return null;
  end if;
  return public.aliexpress_reading_list_internal(p_tenant_id)
    || jsonb_build_object('run', v_run, 'country', 'CL', 'currency', 'CLP', 'language', 'es_ES');
end;
$$;

-- Lo leído. Una variante que no se pudo leer conserva la lectura anterior con
-- su fecha, y dice por qué. Lo que llega de una lectura vieja se descarta.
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
         max_per_order = excluded.max_per_order, sku_attr = excluded.sku_attr, shipping = excluded.shipping,
         shipping_has_tax = excluded.shipping_has_tax, shipping_code = excluded.shipping_code, shipping_name = excluded.shipping_name,
         free_over = excluded.free_over, days_min = excluded.days_min, days_max = excluded.days_max,
         properties = excluded.properties, others = excluded.others, failed_at = excluded.failed_at, error = excluded.error;
  update public.aliexpress_quotes quote
     set failed_at = clock_timestamp(), error = left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(item_id text, sku_id text, state text, error text)
   where quote.tenant_id = p_tenant_id and quote.item_id = q.item_id and quote.sku_id = q.sku_id and q.state is null;
  insert into public.aliexpress_orders as known (
    tenant_id, order_id, status, logistics_status, created_text, paid_text, currency, total, store, store_id, lines, packages, read_at, error)
  select p_tenant_id, o.order_id, left(o.status, 60), left(o.logistics_status, 60), left(o.created_text, 40), left(o.paid_text, 40),
         o.currency, o.total, left(o.store, 200), left(o.store_id, 40), coalesce(o.lines, '[]'::jsonb), coalesce(o.packages, '[]'::jsonb),
         case when o.error is null then clock_timestamp() end, left(o.error, 120)
    from jsonb_to_recordset(coalesce(p_orders, '[]'::jsonb)) as o(
      order_id text, status text, logistics_status text, created_text text, paid_text text, currency text, total numeric,
      store text, store_id text, lines jsonb, packages jsonb, error text)
   where o.order_id is not null
  on conflict (tenant_id, order_id) do update
     set status = coalesce(excluded.status, known.status), logistics_status = coalesce(excluded.logistics_status, known.logistics_status),
         created_text = coalesce(excluded.created_text, known.created_text), paid_text = coalesce(excluded.paid_text, known.paid_text),
         currency = coalesce(excluded.currency, known.currency), total = coalesce(excluded.total, known.total),
         store = coalesce(excluded.store, known.store), store_id = coalesce(excluded.store_id, known.store_id),
         lines = case when excluded.error is null then excluded.lines else known.lines end,
         packages = case when excluded.error is null then excluded.packages else known.packages end,
         read_at = coalesce(excluded.read_at, known.read_at), error = excluded.error;
  if p_finished then
    update public.aliexpress_reads reading
       set finished_at = clock_timestamp(), run_id = null, error = left(p_error, 120)
     where reading.tenant_id = p_tenant_id;
  end if;
  return true;
end;
$$;

-- De madrugada en Chile, para que la lista del día parta con el precio del día.
create or replace function public.read_aliexpress_every_day()
returns integer
language sql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select count(*) filter (where public.ask_aliexpress_reading_internal(connection.tenant_id))::integer
    from public.aliexpress_connections connection
   where connection.access_until > clock_timestamp();
$$;

-- ---------------------------------------------------------------------------
-- Lo que ve el equipo
-- ---------------------------------------------------------------------------

-- El costo por unidad del taller, puesto acá: paquetes, envío e IVA si la vía
-- oficial dice que no viene en el precio. Si no lo dice, `tax` queda sin
-- respuesta y no se inventa.
create or replace function public.aliexpress_prices_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant_id uuid := public.stock_team_tenant_internal();
begin
  return jsonb_build_object(
    'connection', public.aliexpress_connection_v1(),
    'read_at', (select max(quote.read_at) from public.aliexpress_quotes quote where quote.tenant_id = v_tenant_id),
    'reading', coalesce((select reading.asked_at > clock_timestamp() - interval '3 minutes'
        and (reading.finished_at is null or reading.finished_at < reading.asked_at)
      from public.aliexpress_reads reading where reading.tenant_id = v_tenant_id), false),
    'error', (select reading.error from public.aliexpress_reads reading where reading.tenant_id = v_tenant_id),
    'variants', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'need', v.need_key, 'turn', v.turn, 'item_id', v.item_id, 'sku_id', v.sku_id, 'units', v.units,
               'pack_in_doubt', nullif(v.pack_in_doubt, false), 'product_id', v.product_id, 'bought_on', v.bought_on, 'paid', v.paid_unit,
               'state', q.state, 'read_at', q.read_at, 'failed_at', q.failed_at, 'title', q.title, 'variant', q.variant,
               'photo_url', q.photo_url, 'store', q.store, 'rating', q.rating, 'sold', q.sold, 'currency', q.currency,
               'price', q.price, 'packs', q.packs, 'stock', q.stock, 'shipping', q.shipping, 'free_over', q.free_over,
               'tax', case when q.price_has_tax is null then null when q.price_has_tax then 'in' else 'added' end,
               -- Sin el envío leído no hay costo: se vería más barato de lo que es.
               'unit_cost', round((q.price * q.packs * case when q.price_has_tax is false then 1.19 else 1 end
                                   + q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end)
                                  * v.share / (q.packs * v.units), 2),
               'arrives_from', (q.read_at at time zone 'America/Santiago')::date + q.days_min,
               'arrives_to', (q.read_at at time zone 'America/Santiago')::date + q.days_max,
               'others', nullif(q.others, '[]'::jsonb)))
             order by v.need_key, v.turn)
        from public.aliexpress_variants_internal(v_tenant_id) v
        left join public.aliexpress_quotes q on q.tenant_id = v_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id
       where v.turn <= 3), '[]'::jsonb));
end;
$$;

create or replace function public.refresh_aliexpress_prices_v1()
returns boolean
language sql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select public.ask_aliexpress_reading_internal(public.stock_team_tenant_internal());
$$;

-- Al autorizar se lee de inmediato: es la primera prueba de que sirve.
create or replace function public.store_aliexpress_connection(
  p_tenant_id uuid, p_actor uuid, p_renewal_id uuid,
  p_access_token text, p_access_until timestamptz,
  p_refresh_token text, p_refresh_until timestamptz,
  p_account text, p_buyer_id text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_connection public.aliexpress_connections%rowtype;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  if p_tenant_id is null or nullif(p_access_token, '') is null or nullif(p_refresh_token, '') is null
     or p_access_until is null or p_refresh_until is null then
    raise exception 'aliexpress_tokens_missing' using errcode = '22023';
  end if;
  insert into public.aliexpress_connections (tenant_id) values (p_tenant_id) on conflict (tenant_id) do nothing;
  select connection.* into strict v_connection
    from public.aliexpress_connections connection
   where connection.tenant_id = p_tenant_id
     for update;
  if p_renewal_id is not null and v_connection.renewal_id is distinct from p_renewal_id then
    return false;
  end if;
  update public.aliexpress_connections connection
     set access_secret_id = public.keep_aliexpress_secret_internal(
           v_connection.access_secret_id, p_tenant_id, 'access', p_access_token),
         refresh_secret_id = public.keep_aliexpress_secret_internal(
           v_connection.refresh_secret_id, p_tenant_id, 'refresh', p_refresh_token),
         access_until = p_access_until,
         refresh_until = p_refresh_until,
         renewed_at = clock_timestamp(),
         connected_at = case when p_renewal_id is null then clock_timestamp() else connection.connected_at end,
         connected_by = case when p_renewal_id is null then p_actor else connection.connected_by end,
         account = coalesce(nullif(btrim(p_account), ''), case when p_renewal_id is not null then connection.account end),
         buyer_id = coalesce(nullif(btrim(p_buyer_id), ''), case when p_renewal_id is not null then connection.buyer_id end),
         last_error = null,
         ticket_hash = null,
         ticket_until = null,
         renewal_id = null
   where connection.tenant_id = p_tenant_id;
  perform public.tell_aliexpress_connection_end_internal(p_tenant_id);
  if p_renewal_id is null then
    perform public.ask_aliexpress_reading_internal(p_tenant_id);
  end if;
  return true;
end;
$$;

revoke all on function public.aliexpress_variants_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.aliexpress_reading_list_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.ask_aliexpress_reading_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.read_aliexpress_every_day() from public, anon, authenticated, service_role;
revoke all on function public.redeem_aliexpress_reading(uuid, text) from public, anon, authenticated;
revoke all on function public.store_aliexpress_reading(uuid, uuid, jsonb, jsonb, boolean, text) from public, anon, authenticated;
revoke all on function public.aliexpress_prices_v1() from public, anon, service_role;
revoke all on function public.refresh_aliexpress_prices_v1() from public, anon, service_role;
grant execute on function public.redeem_aliexpress_reading(uuid, text) to service_role;
grant execute on function public.store_aliexpress_reading(uuid, uuid, jsonb, jsonb, boolean, text) to service_role;
grant execute on function public.aliexpress_prices_v1() to authenticated;
grant execute on function public.refresh_aliexpress_prices_v1() to authenticated;

do $cron$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    -- 10:50 UTC: antes de las 8 en Chile, invierno y verano.
    perform cron.schedule('vinabike_aliexpress_prices', '50 10 * * *', 'select public.read_aliexpress_every_day();');
  end if;
end
$cron$;

commit;
