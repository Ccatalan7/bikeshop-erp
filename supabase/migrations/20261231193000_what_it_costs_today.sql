-- Una compra se decide con lo que las cosas cuestan hoy, y una caja atrasada no tapa lo que falta (R-284).
--
-- La lista, el carro y los pedidos usaban lo que decía la línea de la última compra o, si nunca se compró, la ficha. Al
-- medirlo con las compras del taller salieron tres cosas:
--   * el proveedor que descuenta al pie de su factura salía caro en la lista. La regla que reparte ese descuento existe
--     desde 20261214130000 y la usa la tarjeta de costo; la lista no la leía. En 29 compras repetidas, la lista decía 2,9 %
--     de más, y con el descuento que ese proveedor hace siempre, 0,0 %;
--   * lo que ya se sabía de hoy no se leía: el archivo que un proveedor manda todos los días, lo que cotizó por su chat y
--     lo que mostró su tienda con la cuenta del taller;
--   * el costo de una ficha que nunca se compró no dice de cuándo es. De las que trae el archivo, 2 de 52 estaban bien.
--
-- 1. `stock_prices_known_internal`: el precio más nuevo de cada proveedor. Lo busca la pasada de cada hora y queda en
--    `stock_need_products`. `stock_costs_internal` es el único dueño del costo con que se decide: ese precio y, si no se
--    conoce ninguno, la ficha. Lo leen la lista, el carro, los pedidos, lo que también vende otro, los repuestos de un
--    trabajo, lo pedido que se descuenta del mes y el asistente.
-- 2. Si su archivo dice que hoy no le queda, se propone otra que sirva para lo mismo. Si no hay otra, sigue en «Falta» y no
--    va sola en su pedido (`gone`).
-- 3. `stock_need_incoming_internal`: lo que viene, por necesidad. Lo que pasó en una semana el plazo más largo de ese
--    proveedor deja de contar como que viene. No se le pide solo de nuevo a quien lo debe (`late`); otro lo puede ofrecer.
--
-- Cada regla parte en sombra: decide lo de siempre y una vez al día queda anotado qué cambiaría (`stock_fact_notes`).
-- `company_settings.stock_cost_today` y `stock_late_boxes`: `on` la prende, `off` la apaga y deja de anotar.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «A cuánto sale hoy». Prueba: supabase/tests/what_it_costs_today.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231193000_what_it_costs_today.sql

begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- ---------------------------------------------------------------------------
-- 1. Los interruptores.

create function public.stock_fact_mode_internal(p_tenant_id uuid, p_key text)
returns text
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  -- `vinabike.<clave>` lo pone sólo la sombra, dentro de su transacción, para mirar los dos lados.
  select coalesce(nullif(current_setting('vinabike.' || p_key, true), ''),
                  (select setting.value from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = p_key and setting.value in ('on', 'off')),
                  'shadow')
$$;
comment on function public.stock_fact_mode_internal(uuid, text) is
  'Si una regla de compra decide (on), se anota sin decidir (shadow) o ninguna de las dos (off). Claves: stock_cost_today y stock_late_boxes.';

-- ---------------------------------------------------------------------------
-- 2. Lo que cobra un archivo. Era una cuenta suelta dentro de `on_order_cost_follows_feed_v1`.

create function private.supplier_feed_cost_v1(p_price numeric, p_before numeric, p_offer numeric, p_discount numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select round(least(p_price * (1 - coalesce(p_discount, 0) / 100.0),
                     case when p_offer > 0 and p_offer < coalesce(nullif(p_before, 0), p_price) then p_offer end))
$$;
comment on function private.supplier_feed_cost_v1(numeric, numeric, numeric, numeric) is
  'Lo que nos cobra un proveedor por algo de su archivo, neto: su oferta o su lista menos el descuento de la cuenta, lo que sea menos.';

select pg_temp.patch_function('private.on_order_cost_follows_feed_v1(uuid)', jsonb_build_array(
  jsonb_build_array($old$        select round(least(
          item.price_net
            * (1 - coalesce(feed.account_discount_percent, 0) / 100.0),
          case
            when item.price_offer_net > 0
             and item.price_offer_net
                 < coalesce(nullif(item.price_before_net, 0), item.price_net)
              then item.price_offer_net
          end
        )) as value$old$,
  $new$        select private.supplier_feed_cost_v1(item.price_net, item.price_before_net, item.price_offer_net, feed.account_discount_percent) as value$new$)));

-- ---------------------------------------------------------------------------
-- 3. A cuánto sale hoy cada cosa.

-- El precio más nuevo que se le conoce a un proveedor. Se busca en la pasada de cada hora y queda al lado del producto: la
-- lista, el carro y «Hoy» lo leen muchas veces y cambia pocas.
alter table public.stock_need_products
  add column price_net numeric, add column price_from text, add column price_on date, add column paid_net numeric,
  add column theirs integer, add column theirs_on date;
comment on column public.stock_need_products.price_net is 'El precio neto más nuevo de su proveedor (stock_prices_known_internal). Quién lo usa para decidir: stock_costs_internal.';
comment on column public.stock_need_products.price_from is 'De dónde sale: file (su archivo), store (su tienda con la cuenta), quote (lo cotizó en su chat) o bought (la última compra).';
comment on column public.stock_need_products.price_on is 'De cuándo es.';
comment on column public.stock_need_products.paid_net is 'Lo que se pagó la última vez, con el descuento que ese proveedor hace siempre al pie.';
comment on column public.stock_need_products.theirs is 'Cuántas dice su archivo que le quedan, y theirs_on, de cuándo es el archivo.';

create function public.stock_prices_known_internal(p_tenant_id uuid, p_pairs jsonb default null)
returns table (product_id uuid, supplier_id uuid, price numeric, source text, priced_on date, paid numeric, theirs integer, theirs_on date)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  -- Sin `p_pairs`, cada producto de la lista con quien lo vende siempre. Con ellos, sólo esos, cada uno con su proveedor.
  with zone as materialized (
    select public.workshop_time_zone_internal(p_tenant_id) as name
  ), goods as materialized (
    select product.id as product_id, coalesce(asked.supplier_id, member.supplier_id, product.supplier_id) as supplier_id,
           case when asked.supplier_id is null or member.supplier_id = asked.supplier_id then member.bought_cost end as bought_cost,
           case when asked.supplier_id is null or member.supplier_id = asked.supplier_id then member.bought_on end as bought_on,
           nullif(btrim(product.supplier_code), '') as code, nullif(btrim(product.barcode), '') as barcode, nullif(btrim(product.sku), '') as sku
      from (select member.product_id, null::uuid as supplier_id
              from public.stock_need_products member where p_pairs is null and member.tenant_id = p_tenant_id
            union all
            select distinct pair.product_id, pair.supplier_id from jsonb_to_recordset(p_pairs) as pair(product_id uuid, supplier_id uuid)) asked
      join public.products product on product.id = asked.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = product.id
  ), habit as materialized (
    -- Lo que ese proveedor descuenta siempre al pie de su factura: el del medio de sus últimas seis. El de una sola compra
    -- no se repite, y un recargo no es el precio de la cosa.
    select last.supplier_id,
           least(percentile_cont(0.5) within group (order by private.purchase_invoice_cost_factor_v1(p_tenant_id, last.id))::numeric, 1) as factor
      from (select invoice.id, invoice.supplier_id,
                   row_number() over (partition by invoice.supplier_id order by invoice.date desc, invoice.created_at desc, invoice.id) as turn
              from public.purchase_invoices invoice
             where invoice.tenant_id = p_tenant_id and invoice.supplier_id in (select goods.supplier_id from goods)
               and invoice.status in ('received', 'paid') and invoice.date > clock_timestamp() - interval '2 years') last
     where last.turn <= 6 group by last.supplier_id
  ), files as materialized (
    select goods.product_id, goods.supplier_id, item.stock, (feed.last_ok_at at time zone zone.name)::date as day,
           private.supplier_feed_cost_v1(item.price_net, item.price_before_net, item.price_offer_net, feed.account_discount_percent) as price
      from zone
      join public.supplier_catalog_feeds feed on feed.tenant_id = p_tenant_id and feed.enabled
      join goods on goods.supplier_id = feed.supplier_id
     cross join lateral (
       -- Por el código del proveedor y, si no, por uno de barras: el mismo cruce con que se vende a pedido.
       select line.price_net, line.price_before_net, line.price_offer_net, line.stock
         from public.supplier_catalog_feed_items line
        where line.tenant_id = p_tenant_id and line.feed_id = feed.id and line.is_listed
          and (line.supplier_sku = goods.code or (line.barcode in (goods.barcode, goods.code, goods.sku) and line.barcode not in ('', '0')))
        order by (line.supplier_sku = goods.code) desc nulls last, line.stock desc
        limit 1) item
  ), quotes as materialized (
    -- Lo que cotizó en su chat, con el descuento que puso al pie de esa cotización.
    select distinct on (quote.supplier_id, line.value ->> 'product_id') quote.supplier_id, (line.value ->> 'product_id')::uuid as product_id,
           (quote.said_at at time zone zone.name)::date as day,
           (line.value ->> 'unit')::numeric * case when quote.net_amount / nullif(listed.net, 0) between 0.7 and 1 then quote.net_amount / listed.net
                                                   else coalesce(habit.factor, 1) end as price
      from zone
      join public.supplier_quotes quote on quote.tenant_id = p_tenant_id and quote.dropped_at is null and quote.said_at > clock_timestamp() - interval '1 year'
     cross join lateral (
       select sum((l.value ->> 'unit')::numeric * (l.value ->> 'quantity')::numeric) as net from jsonb_array_elements(quote.lines) l) listed
     cross join lateral jsonb_array_elements(quote.lines) line
      left join habit on habit.supplier_id = quote.supplier_id
     where line.value ->> 'product_id' is not null and (line.value ->> 'unit')::numeric > 0
     order by quote.supplier_id, line.value ->> 'product_id', quote.said_at desc
  ), stores as materialized (
    -- Lo que mostró su tienda con la cuenta del taller, que es el precio que después factura. El público no sirve.
    select distinct on (reading.supplier_id, offer.value ->> 'sku') reading.supplier_id, offer.value ->> 'sku' as code,
           (reading.checked_at at time zone zone.name)::date as day, (offer.value ->> 'price')::numeric * coalesce(habit.factor, 1) as price
      from zone
      join public.supplier_store_readings reading on reading.tenant_id = p_tenant_id and reading.status = 'ok'
       and reading.account_session = 'signed_in' and reading.checked_at > clock_timestamp() - interval '1 year'
     cross join lateral jsonb_array_elements(case when jsonb_typeof(reading.offers) = 'array' then reading.offers else '[]'::jsonb end) offer
      left join habit on habit.supplier_id = reading.supplier_id
     where offer.value ->> 'priceNote' in ('neto', '+ IVA') and jsonb_typeof(offer.value -> 'price') = 'number'
       and (offer.value ->> 'price')::numeric > 0 and nullif(offer.value ->> 'sku', '') is not null
     order by reading.supplier_id, offer.value ->> 'sku', reading.checked_at desc
  ), known as (
    select goods.product_id, goods.supplier_id, goods.bought_on, goods.bought_cost * coalesce(habit.factor, 1) as paid,
           files.stock, files.price as file_price, files.day as file_day, stores.price as store_price, stores.day as store_day,
           quotes.price as quote_price, quotes.day as quote_day,
           greatest(case when files.price > 0 then files.day end, case when goods.bought_cost > 0 then goods.bought_on end, stores.day, quotes.day) as day
      from goods
      left join habit on habit.supplier_id = goods.supplier_id
      left join files on files.product_id = goods.product_id and files.supplier_id = goods.supplier_id
      left join stores on stores.supplier_id = goods.supplier_id and stores.code = goods.code
      left join quotes on quotes.supplier_id = goods.supplier_id and quotes.product_id = goods.product_id
  ), picked as (
    select known.*, case when known.file_price > 0 and known.file_day = known.day then 'file'
                         when known.paid > 0 and known.bought_on = known.day then 'bought'
                         when known.store_day = known.day then 'store'
                         when known.quote_day = known.day then 'quote' end as source
      from known
  )
  select p.product_id, p.supplier_id,
         round(case p.source when 'file' then p.file_price when 'bought' then p.paid when 'store' then p.store_price when 'quote' then p.quote_price end),
         p.source, case when p.source is not null then p.day end, round(nullif(p.paid, 0)), p.stock, p.file_day
    from picked p
$$;
comment on function public.stock_prices_known_internal(uuid, jsonb) is
  'El precio neto más nuevo de cada producto con su proveedor: su archivo, lo que mostró su tienda con la cuenta, lo que cotizó en su chat o la última compra, con el descuento que hace siempre al pie. Nada si no se conoce ninguno.';

create function public.refresh_stock_prices_internal(p_tenant_id uuid)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_changed integer;
begin
  update public.stock_need_products member
     set price_net = known.price, price_from = known.source, price_on = known.priced_on, paid_net = known.paid, theirs = known.theirs, theirs_on = known.theirs_on
    from public.stock_prices_known_internal(p_tenant_id) known
   where member.tenant_id = p_tenant_id and member.product_id = known.product_id
     and (member.price_net, member.price_from, member.price_on, member.paid_net, member.theirs, member.theirs_on)
         is distinct from (known.price, known.source, known.priced_on, known.paid, known.theirs, known.theirs_on);
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$$;

create function public.stock_costs_internal(p_tenant_id uuid, p_pairs jsonb default null)
returns table (product_id uuid, supplier_id uuid, cost numeric, source text, priced_on date, theirs integer, gone boolean, said jsonb, ali jsonb)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  -- Sin `p_pairs`, cada producto de la lista con quien lo vende siempre. Con ellos, sólo esos, cada uno con su proveedor.
  with mode as materialized (
    select public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' as today
  ), sellers as materialized (
    select supplier.id, public.stock_cart_ali_internal(supplier.website, supplier.name) as ali
      from public.suppliers supplier where supplier.tenant_id = p_tenant_id
  ), asked as materialized (
    select pair.product_id, pair.supplier_id, (pair.supplier_id = coalesce(member.supplier_id, product.supplier_id) and member.product_id is not null) is true as usual
      from (select distinct x.product_id, x.supplier_id from jsonb_to_recordset(p_pairs) as x(product_id uuid, supplier_id uuid)) pair
      join public.products product on product.id = pair.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = pair.product_id
  ), prices as (
    -- Con quien lo vende siempre, el precio ya está guardado; con otro, se busca.
    select member.product_id, member.need_key, member.supplier_id, member.bought_cost, member.bought_on,
           member.price_net as price, member.price_from as source, member.price_on as priced_on, member.paid_net as paid, member.theirs, member.theirs_on
      from public.stock_need_products member
     where member.tenant_id = p_tenant_id and (p_pairs is null or member.product_id in (select asked.product_id from asked where asked.usual))
    union all
    select known.product_id, member.need_key, known.supplier_id,
           case when member.supplier_id = known.supplier_id then member.bought_cost end, case when member.supplier_id = known.supplier_id then member.bought_on end,
           known.price, known.source, known.priced_on, known.paid, known.theirs, known.theirs_on
      from (select jsonb_agg(jsonb_build_object('product_id', asked.product_id, 'supplier_id', asked.supplier_id)) as pairs from asked where not asked.usual) other
     cross join lateral public.stock_prices_known_internal(p_tenant_id, other.pairs) known
      left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = known.product_id
     where other.pairs is not null
  ), goods as materialized (
    select prices.*, mode.today, product.cost as card, sellers.id as seller_id, coalesce(sellers.ali, false) as from_ali,
           coalesce(mode.today and prices.theirs <= 0 and prices.theirs_on > current_date - 3, false) as gone
      from mode
     cross join prices
      join public.products product on product.id = prices.product_id and product.tenant_id = p_tenant_id
      left join sellers on sellers.id = coalesce(prices.supplier_id, product.supplier_id)
  ), offers as materialized (
    select offer.need_key, offer.product_id, offer.unit_cost, offer.offer
      from (select 1 where public.aliexpress_prices_on_internal(p_tenant_id) and exists (select 1 from goods where goods.from_ali)) shown
     cross join lateral public.aliexpress_offers_internal(p_tenant_id) offer
  ), picked as (
    -- Lo que AliExpress cobra hoy, y si no, el más nuevo que se le conoce al proveedor. De la ficha no se sabe de cuándo es:
    -- sólo si no hay otro. Apagada, la línea de la última compra o la ficha.
    select goods.*, offers.unit_cost as ali_cost, offers.offer,
           case when offers.unit_cost is not null then 'ali' when goods.today and goods.source is not null then goods.source
                when goods.bought_cost is not null then 'bought' else 'card' end as pick
      from goods
      left join offers on goods.from_ali and offers.need_key = goods.need_key and offers.product_id = goods.product_id
  )
  select p.product_id, p.seller_id,
         case p.pick when 'ali' then p.ali_cost when 'card' then p.card else coalesce(case when p.today then p.price end, p.bought_cost) end,
         p.pick,
         case p.pick when 'ali' then (p.offer ->> 'read_at')::timestamptz::date when 'card' then null else coalesce(case when p.today then p.priced_on end, p.bought_on) end,
         p.theirs, p.gone,
         -- Lo que hay que decir de ese precio: de dónde y de cuándo es, lo que se pagó antes y si hoy no le queda.
         case when p.pick in ('file', 'store', 'quote') then jsonb_strip_nulls(jsonb_build_object('cost_from', p.pick, 'cost_on', p.priced_on, 'paid', p.paid))
              else '{}'::jsonb end || case when p.gone then '{"gone": true}'::jsonb else '{}'::jsonb end,
         p.offer
    from picked p
$$;
comment on function public.stock_costs_internal(uuid, jsonb) is
  'El único dueño del costo con que se decide una compra: lo que AliExpress cobra hoy, el precio más nuevo de ese proveedor y, si no hay ninguno, el de la ficha. Con stock_cost_today apagado o en sombra, lo que decía la línea de la última compra o la ficha.';

-- ---------------------------------------------------------------------------
-- 4. Lo que viene, por necesidad, y si todavía se puede esperar.

create function public.stock_need_incoming_internal(p_tenant_id uuid)
returns table (need_key text, order_id uuid, supplier_id uuid, units numeric, here boolean, late boolean, asked_on date, due_on date)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with lines as materialized (
    select line.order_id, line.supplier_id, line.product_id, line.description, line.quantity, line.delivered
      from public.supplier_incoming_lines_internal(p_tenant_id) line
  ), shop as materialized (
    select zone.name as zone, (clock_timestamp() at time zone zone.name)::date as today
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
     where public.stock_fact_mode_internal(p_tenant_id, 'stock_late_boxes') = 'on'
  ), due as materialized (
    -- Hasta cuándo se espera: lo que dice el pedido o, de lo que sólo se pidió, lo más que ese proveedor ha demorado. Con
    -- menos de tres pedidos suyos no se sabe cuánto demora: al menos diez días. Lo que se pidió fuera del chat y a quien
    -- nunca se le vio llegar un pedido suele venir de afuera.
    select waiting.order_id, waiting.asked_on, waiting.due_on, waiting.due_on + 7 < shop.today as late
      from shop
     cross join lateral (
       select placed.id as order_id, (placed.ordered_at at time zone shop.zone)::date as asked_on,
              greatest((public.supplier_order_arrival_internal(placed) ->> 'latest')::date,
                       (placed.ordered_at at time zone shop.zone)::date + case when days.orders < 3 then 10 else 0 end) as due_on
         from public.supplier_orders placed
        cross join lateral public.supplier_days_internal(p_tenant_id, placed.supplier_id) days
        where placed.tenant_id = p_tenant_id and placed.id in (select lines.order_id from lines where not lines.delivered)
       union all
       select ask.id, (ask.asked_at at time zone shop.zone)::date,
              (ask.asked_at at time zone shop.zone)::date
                + greatest(days.slowest, case when days.orders = 0 and ask.conversation_id is null then 45 when days.orders < 3 then 10 end)
         from public.stock_need_asks ask
        cross join lateral public.supplier_days_internal(p_tenant_id, ask.supplier_id) days
        where ask.tenant_id = p_tenant_id and ask.id in (select lines.order_id from lines where not lines.delivered)) waiting
  )
  select coalesce(ask.need_key, member.need_key, guess.need_key), line.order_id, line.supplier_id, line.quantity, line.delivered,
         not line.delivered and due.late is true, due.asked_on, due.due_on
    from lines line
    left join due on due.order_id = line.order_id
    left join public.stock_need_asks ask on ask.id = line.order_id and ask.tenant_id = p_tenant_id
     and (line.product_id is null or ask.paid_order_ref is not null)
    left join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
    left join public.stock_need_products member
      on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, line.product_id)
    -- Por el texto, sólo lo que no se sabe qué producto es (`offset 0`: si no, la base lo busca para todas las líneas).
    left join lateral (
      select said.need_key
        from (select 1 where coalesce(ask.need_key, member.need_key) is null offset 0) unknown
       cross join lateral public.stock_need_internal(
         public.stock_need_text_family_internal(line.description), line.description, public.stock_need_mode_internal(p_tenant_id)) said) guess on true
$$;
comment on function public.stock_need_incoming_internal(uuid) is
  'Lo pedido que no ha entrado, por necesidad: si ya está en el local (here) y si pasó en una semana el plazo más largo de ese proveedor (late), que deja de contar como que viene.';

select pg_temp.patch_function('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$    select coalesce(ask.need_key, member.need_key, guess.need_key) as need_key,
           coalesce(sum(line.quantity) filter (where not line.delivered), 0) as coming,
           coalesce(sum(line.quantity) filter (where line.delivered), 0) as on_site
      from public.supplier_incoming_lines_internal(p_tenant_id) line
      left join public.stock_need_asks ask on ask.id=line.order_id and ask.tenant_id=p_tenant_id
        and (line.product_id is null or ask.paid_order_ref is not null)
      left join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member
        on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, line.product_id)
      left join lateral public.stock_need_internal(
        public.stock_need_text_family_internal(line.description), line.description, public.stock_need_mode_internal(p_tenant_id)) guess on member.need_key is null
     group by 1$old$,
  $new$    select line.need_key,
           coalesce(sum(line.units) filter (where not line.here and not line.late), 0) as coming,
           coalesce(sum(line.units) filter (where line.here), 0) as on_site,
           array_agg(line.supplier_id::text) filter (where line.late) as owing
      from public.stock_need_incoming_internal(p_tenant_id) line
     group by 1$new$),
  jsonb_build_array($old$  ), offers as materialized (
    select offer.* from (select 1 where public.aliexpress_prices_on_internal(p_tenant_id)) shown
      cross join lateral public.aliexpress_offers_internal(p_tenant_id) offer
  ), buying as ($old$,
  $new$  ), costs as materialized (
    select today.* from public.stock_costs_internal(p_tenant_id) today
  ), buying as ($new$),
  jsonb_build_array($old$    -- año y medio; si nada, entre lo que tiene a quién pedirse.$old$,
  $new$    -- año y medio; si nada, entre lo que tiene a quién pedirse. Lo que su proveedor no tiene va después.$new$),
  jsonb_build_array($old$           case when product.price > 0 and coalesce(offers.unit_cost, member.bought_cost, product.cost) > 0
                then greatest(product.price / 1.19 / coalesce(offers.unit_cost, member.bought_cost, product.cost) - 1, 0) end as ratio,$old$,
  $new$           case when product.price > 0 and costs.cost > 0 then greatest(product.price / 1.19 / costs.cost - 1, 0) end as ratio,$new$),
  jsonb_build_array($old$'cost', coalesce(offers.unit_cost, member.bought_cost, product.cost), 'bought_on'$old$, $new$'cost', costs.cost, 'bought_on'$new$),
  jsonb_build_array($old$'ali', offers.offer, 'out_on', refused.day)) end as buy$old$, $new$'ali', costs.ali, 'out_on', refused.day)) || costs.said end as buy$new$),
  jsonb_build_array($old$      left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id
        and public.stock_cart_ali_internal(supplier.website, supplier.name)
$old$, $new$      join costs on costs.product_id = member.product_id
$new$),
  jsonb_build_array($old$     order by member.need_key, (member.bought_on > current_date - 540 and refused.day is null) desc nulls last, (member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, member.sold_year desc,$old$,
  $new$     order by member.need_key, ((member.bought_on > current_date - 540) is true and refused.day is null and not costs.gone) desc, (member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, (refused.day is null and not costs.gone) desc, member.sold_year desc,$new$),
  jsonb_build_array($old$           case when box.contents > 1 then buying.buy || jsonb_build_object('contents', box.contents) else buying.buy end as buy, mode.enabled,$old$,
  $new$           case when box.contents > 1 then buying.buy || jsonb_build_object('contents', box.contents) else buying.buy end
             -- Ya lo debe de un pedido atrasado.
             || case when buying.buy ->> 'supplier_id' = any (incoming.owing) then '{"late": true}'::jsonb else '{}'::jsonb end as buy, mode.enabled,$new$)));

-- ---------------------------------------------------------------------------
-- 5. Los que ponían su propio costo.

select pg_temp.patch_function('public.stock_cart_rows_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$      'ali',o.offer,'cost',coalesce(o.unit_cost,case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost),$old$, $new$      'ali',o.ali,'cost',coalesce(o.cost,p.cost),$new$),
  jsonb_build_array($old$      'supplier_id',c.supplier_id,'supplier',s.name) end))$old$, $new$      'supplier_id',c.supplier_id,'supplier',s.name)||coalesce(o.said,'{}'::jsonb) end))$new$),
  jsonb_build_array($old$    left join lateral (select x.* from public.aliexpress_offers_internal(p_tenant) x
                        where x.need_key=m.need_key and x.product_id=p.id) o
      on public.aliexpress_prices_on_internal(p_tenant) and public.stock_cart_ali_internal(s.website,s.name)$old$,
  $new$    left join public.stock_costs_internal(p_tenant,(
      select coalesce(jsonb_agg(jsonb_build_object('product_id',x.product_id,'supplier_id',x.supplier_id)),'[]'::jsonb)
        from public.stock_cart_open_internal(p_tenant) x where x.product_id is not null and x.supplier_id is not null)) o
      on o.product_id=c.product_id and o.supplier_id=c.supplier_id$new$)));

-- La lista abría una subconsulta por necesidad para traer sus productos: ahora los trae todos juntos.
select pg_temp.patch_function('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($old$           offers as materialized (select offer.* from (select 1 where public.aliexpress_prices_on_internal(v_tenant)) shown
                                    cross join lateral public.aliexpress_offers_internal(v_tenant) offer)$old$,
  $new$           needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
           costs as materialized (select today.* from public.stock_costs_internal(v_tenant) today),
           listed as materialized (
             select n.need_key, jsonb_agg(jsonb_strip_nulls(costs.said || jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                      'image_url',coalesce(nullif(product.image_url_optimized,''),product.image_url),
                      'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                      'price', product.price, 'ali', costs.ali, 'cost', costs.cost, 'bought_on', member.bought_on,
                      'contents', case when n.by_eye then nullif(public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)), 1) end,
                      'supplier', supplier.name, 'supplier_id', supplier.id,
                      'brand', brand.name, 'brand_id', brand.id, 'brand_logo', nullif(btrim(brand.logo_url), ''),
                      'grade', coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared))))
                    order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name) as products
               from needs n
               join public.stock_need_products member on member.tenant_id = v_tenant and member.need_key = n.need_key
               join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
               left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                 and (member.supplier_id is not null or supplier.is_active)
               left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)
               left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = product.id
               left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = product.brand_id
                 and shared.kind = split_part(n.need_key, ':', 1)
               join costs on costs.product_id = member.product_id
              where (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                     or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0))
              group by n.need_key),
           late as materialized (
             select owed.need_key, jsonb_agg(jsonb_build_object('order_id', owed.order_id, 'units', owed.units, 'supplier', supplier.name,
                      'asked_on', owed.asked_on, 'due_on', owed.due_on) order by owed.due_on, owed.order_id) as orders
               from (select line.need_key, line.order_id, line.supplier_id, line.asked_on, line.due_on, sum(line.units) as units
                       from (select 1 where public.stock_fact_mode_internal(v_tenant, 'stock_late_boxes') = 'on') shown
                      cross join lateral public.stock_need_incoming_internal(v_tenant) line where line.late group by 1, 2, 3, 4, 5) owed
               left join public.suppliers supplier on supplier.id = owed.supplier_id and supplier.tenant_id = v_tenant
              group by owed.need_key)$new$),
  jsonb_build_array($old$               'worth', n.worth, 'suggest', nullif(n.suggest, 0),$old$, $new$               'late', late.orders, 'worth', n.worth, 'suggest', nullif(n.suggest, 0),$new$),
  jsonb_build_array($old$               'products', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                          'image_url',coalesce(nullif(product.image_url_optimized,''),product.image_url),
                          'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                          'price', product.price, 'ali', offers.offer, 'cost', coalesce(offers.unit_cost, member.bought_cost, product.cost), 'bought_on', member.bought_on,
                          'contents', case when n.by_eye then nullif(public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)), 1) end,
                          'supplier', supplier.name, 'supplier_id', supplier.id,
                          'brand', brand.name, 'brand_id', brand.id, 'brand_logo', nullif(btrim(brand.logo_url), ''),
                          'grade', coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared))))
                        order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name)
                   from public.stock_need_products member
                   join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                   left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                     and (member.supplier_id is not null or supplier.is_active)
                   left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)
                   left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = product.id
                   left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = product.brand_id
                     and shared.kind = split_part(n.need_key, ':', 1)
                   left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id
                     and public.stock_cart_ali_internal(supplier.website, supplier.name)
                  where member.tenant_id = v_tenant and member.need_key = n.need_key
                    and (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                         or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0)))))
$old$, $new$               'products', listed.products))
$new$),
  jsonb_build_array($old$        from public.stock_needs_now_internal(v_tenant) n
       where n.chosen$old$, $new$        from needs n
        left join listed on listed.need_key = n.need_key
        left join late on late.need_key = n.need_key
       where n.chosen$new$)));

select pg_temp.patch_function('public.stock_order_offers_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($old$(n.buy ->> 'product_id')::uuid as usual_product,$old$, $new$(n.buy ->> 'product_id')::uuid as usual_product,
           n.buy ->> 'supplier' as usual_name, n.buy ?| array['gone', 'late'] as held,$new$),
  jsonb_build_array($old$  ), sellers as ($old$, $new$  ), costs as materialized (
    select today.* from public.stock_costs_internal(p_tenant_id) today
  ), sellers as ($new$),
  jsonb_build_array($old$           coalesce(member.bought_cost, product.cost) as cost, member.bought_on as cost_on,$old$,
  $new$           costs.cost, case when costs.source = 'card' then member.bought_on else costs.priced_on end as cost_on, member.bought_on, costs.said,$new$),
  jsonb_build_array($old$      -- El proveedor que manda su archivo dice si hoy lo tiene.
      left join lateral (
        select item.stock
          from public.supplier_catalog_feeds feed
          join public.supplier_catalog_feed_items item on item.tenant_id = feed.tenant_id and item.feed_id = feed.id
         where feed.tenant_id = p_tenant_id and feed.supplier_id = goes.supplier_id and feed.enabled and item.is_listed
           and (item.supplier_sku = nullif(btrim(product.supplier_code), '')
                or (item.barcode not in ('', '0') and item.barcode in (btrim(product.barcode), btrim(product.supplier_code), btrim(product.sku))))
         order by item.supplier_sku = nullif(btrim(product.supplier_code), '') desc nulls last limit 1) theirs on true
     where coalesce(theirs.stock, 1) > 0$old$,
  $new$      -- El proveedor que manda su archivo dice si hoy lo tiene.
      join costs on costs.product_id = product.id
     where coalesce(costs.theirs, 1) > 0$new$),
  jsonb_build_array($old$    select pair.need_key, pair.supplier_id, always.supplier as usual_supplier, gap.days as sooner,$old$,
  $new$    select pair.need_key, pair.supplier_id, coalesce(always.supplier, w.usual_name) as usual_supplier, gap.days as sooner,$new$),
  jsonb_build_array($old$      join goes always on always.supplier_id = w.usual_id
     cross join lateral (select always.leaves_on + always.lead_days - shop.today - pair.lead_days as days) gap$old$,
  $new$      left join goes always on always.supplier_id = w.usual_id
     -- El de siempre no lo tiene o ya lo debe: no va en su pedido, y no se sabe cuándo llegaría. Se cuenta un mes.
     cross join lateral (select case when w.held then 30 else always.leaves_on + always.lead_days - shop.today - pair.lead_days end as days) gap$new$),
  jsonb_build_array($old$           'price', b.price, 'cost', b.cost, 'bought_on', b.cost_on, 'supplier_id', b.supplier_id, 'supplier', b.supplier)),$old$,
  $new$           'price', b.price, 'cost', b.cost, 'bought_on', b.bought_on, 'supplier_id', b.supplier_id, 'supplier', b.supplier)) || b.said,$new$)));

select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($old$           case when choice.kind is not null then choice.quantity
                else$old$, $new$           case when choice.kind is not null then choice.quantity
                -- Su proveedor hoy no lo tiene, o ya lo debe: pedírselo igual lo decide una persona.
                when n.buy ?| array['gone', 'late'] then 0
                else$new$)));

select pg_temp.patch_function('public.purchases_on_order_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$  ), asked as (
    -- Lo pedido sin respuesta todavía, a lo que costó la última vez.
    select ask.quantity * coalesce(member.bought_cost, product.cost, 0)$old$,
  $new$  ), pending as materialized (
    select ask.supplier_id, ask.product_id, ask.quantity, ask.asked_at from public.stock_need_asks_open_internal(p_tenant_id) ask
  ), asked as (
    -- Lo pedido sin respuesta todavía, a lo que cuesta hoy.
    select ask.quantity * coalesce(costs.cost, 0)$new$),
  jsonb_build_array($old$      from public.stock_need_asks_open_internal(p_tenant_id) ask
      left join public.products product on product.id = ask.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = ask.product_id$old$,
  $new$      from pending ask
      left join public.stock_costs_internal(p_tenant_id, (
        select coalesce(jsonb_agg(jsonb_build_object('product_id', pending.product_id, 'supplier_id', pending.supplier_id)), '[]'::jsonb)
          from pending where pending.product_id is not null and pending.supplier_id is not null)) costs
        on costs.product_id = ask.product_id and costs.supplier_id = ask.supplier_id$new$)));

select pg_temp.patch_function('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array($old$'supplier', seller.name, 'cost', last.cost, 'on', last.bought_on,$old$, $new$'supplier', seller.name, 'cost', coalesce(today.cost, last.cost), 'on', last.bought_on,$new$),
  jsonb_build_array($old$            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought$old$,
  $new$            left join lateral (
              select costs.cost
                from public.stock_costs_internal(p_tenant_id, jsonb_build_array(jsonb_build_object('product_id', parts.product_id, 'supplier_id', last.supplier_id))) costs
               where public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' and costs.source <> 'card') today on true
            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought$new$)));

-- ---------------------------------------------------------------------------
-- 6. El asistente lo dice igual.

select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($old$           sum(public.stock_need_order_cost_internal(buy, suggest)) over () as must_net,
           count(*) filter (where suggest > 0) over () as must_count$old$,
  $new$           sum(public.stock_need_order_cost_internal(buy, suggest)) filter (where (buy ?| array['gone', 'late']) is not true) over () as must_net,
           count(*) filter (where suggest > 0 and (buy ?| array['gone', 'late']) is not true) over () as must_count$new$),
  jsonb_build_array($old$             case when r.waits then 'Vale la pena,$old$,
  $new$             (select string_agg(owed.units::integer || case when owed.units = 1 then ' atrasada' else ' atrasadas' end || coalesce(' de ' || owed.supplier, '')
                       || ', pedidas el ' || to_char(owed.asked_on, 'DD-MM') || ' y esperadas a más tardar el ' || to_char(owed.due_on, 'DD-MM'), '; ' order by owed.due_on)
                       || ': ya no se cuentan como que vienen'
                from (select line.order_id, supplier.name as supplier, line.asked_on, line.due_on, sum(line.units) as units
                        from public.stock_need_incoming_internal(v_tenant) line
                        left join public.suppliers supplier on supplier.id = line.supplier_id and supplier.tenant_id = v_tenant
                       where line.late and line.need_key = r.need_key group by 1, 2, 3, 4) owed),
             case when r.units > 0 then case when r.buy ? 'gone' then (r.buy ->> 'supplier') || ' hoy no lo tiene: no va en su pedido hasta que vuelva a tener'
               when r.buy ? 'late' then 'A ' || (r.buy ->> 'supplier') || ' no se le pide solo de nuevo: ya lo debe' end end,
             case when r.waits then 'Vale la pena,$new$),
  jsonb_build_array($old$             -- El precio de hoy ya está en el costo: aquí, de dónde sale y cuándo llegaría.$old$,
  $new$             case when r.units > 0 then case r.buy ->> 'cost_from'
               when 'file' then 'El costo es el de hoy en el archivo de ' || (r.buy ->> 'supplier')
               when 'store' then 'El costo es el que mostró la tienda de ' || (r.buy ->> 'supplier') || ' el ' || to_char((r.buy ->> 'cost_on')::date, 'DD-MM')
               when 'quote' then 'El costo es el que cotizó ' || (r.buy ->> 'supplier') || ' el ' || to_char((r.buy ->> 'cost_on')::date, 'DD-MM') end
               || coalesce(' (la última compra salió a ' || (r.buy ->> 'paid') || ')', '') end,
             -- El precio de hoy ya está en el costo: aquí, de dónde sale y cuándo llegaría.$new$)));

-- ---------------------------------------------------------------------------
-- 7. La sombra: qué cambiaría, una vez al día, sin decidir nada.

create table public.stock_fact_notes (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  noted_at timestamptz not null default clock_timestamp(),
  data jsonb not null,
  primary key (tenant_id, day)
);
alter table public.stock_fact_notes enable row level security;
revoke all on table public.stock_fact_notes from public, anon, authenticated;
comment on table public.stock_fact_notes is
  'Lo que cambiaría en la lista y en cada pedido con el costo de hoy y sin contar las cajas atrasadas, mientras esas reglas están en sombra. Una fila por día.';

do $policy$
declare
  v_source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  v_anchor text := '''stock_order_presentations''';
begin
  if v_source like '%stock_fact_notes%' then return; end if;
  if cardinality(string_to_array(v_source, v_anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(v_source, v_anchor, v_anchor || ', ''stock_fact_notes''');
end
$policy$;

create function public.stock_facts_compared_internal(p_tenant_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_cost text := coalesce(current_setting('vinabike.stock_cost_today', true), '');
  v_late text := coalesce(current_setting('vinabike.stock_late_boxes', true), '');
  v_side text;
  v_needs jsonb;
  v_orders jsonb;
  v_sides jsonb := '{}'::jsonb;
  v_owed jsonb;
begin
  foreach v_side in array array['off', 'on'] loop
    perform set_config('vinabike.stock_cost_today', v_side, true), set_config('vinabike.stock_late_boxes', v_side, true);
    select jsonb_agg(jsonb_build_object('key', n.need_key, 'label', n.label, 'units', n.suggest, 'supplier', n.buy ->> 'supplier', 'product', n.buy ->> 'name',
             'cost', (n.buy ->> 'cost')::numeric, 'held', case when n.buy ? 'gone' then 'gone' when n.buy ? 'late' then 'late' end,
             'from', coalesce(n.buy ->> 'cost_from', case when n.buy #>> '{ali,state}' = 'ok' then 'ali' when n.buy ? 'bought_on' then 'bought' else 'card' end),
             'on', coalesce(n.buy ->> 'cost_on', n.buy ->> 'bought_on')))
      into v_needs from public.stock_needs_now_internal(p_tenant_id) n where n.buy is not null;
    select jsonb_agg(jsonb_build_object('supplier', o.supplier, 'things', o.things, 'units', o.units, 'pays', o.counted)) into v_orders
      from public.stock_orders_internal(p_tenant_id) o;
    v_sides := v_sides || jsonb_build_object(v_side, jsonb_build_object('needs', coalesce(v_needs, '[]'::jsonb), 'orders', coalesce(v_orders, '[]'::jsonb)));
  end loop;
  -- Con las dos prendidas todavía.
  select jsonb_agg(jsonb_build_object('need', line.need_key, 'units', line.units, 'asked_on', line.asked_on, 'due_on', line.due_on)) into v_owed
    from public.stock_need_incoming_internal(p_tenant_id) line where line.late;
  perform set_config('vinabike.stock_cost_today', v_cost, true), set_config('vinabike.stock_late_boxes', v_late, true);
  return jsonb_strip_nulls(jsonb_build_object(
    'list', (select jsonb_build_object('things', count(*), 'priced_today', count(*) filter (where n.source not in ('bought', 'card')),
                      'older_than_180_days', count(*) filter (where n.source = 'bought' and n.priced_on < current_date - 180), 'never_bought', count(*) filter (where n.source = 'card'))
               from (select x.value ->> 'from' as source, (x.value ->> 'on')::date as priced_on
                       from jsonb_array_elements(v_sides #> '{on,needs}') x where (x.value ->> 'units')::integer > 0) n),
    'orders', (select jsonb_agg(jsonb_build_object('supplier', coalesce(a.supplier, b.supplier), 'things', jsonb_build_array(a.things, b.things), 'pays', jsonb_build_array(a.pays, b.pays))
                                order by coalesce(b.pays, a.pays) desc)
                 from jsonb_to_recordset(v_sides #> '{off,orders}') as a(supplier text, things integer, pays numeric)
                 full join jsonb_to_recordset(v_sides #> '{on,orders}') as b(supplier text, things integer, pays numeric) on b.supplier = a.supplier),
    -- Lo que cambia qué, cuánto o a quién, y lo que cambia de precio en más de un 5 %.
    'changes', (select jsonb_agg(jsonb_build_object('need', b.label, 'units', jsonb_build_array(a.units, b.units), 'supplier', jsonb_build_array(a.supplier, b.supplier),
                         'product', b.product, 'cost', jsonb_build_array(a.cost, b.cost), 'from', b."from", 'on', b."on", 'held', b.held) order by b.units desc, b.label)
                  from jsonb_to_recordset(v_sides #> '{off,needs}') as a(key text, units integer, supplier text, product text, cost numeric)
                  join jsonb_to_recordset(v_sides #> '{on,needs}') as b(key text, label text, units integer, supplier text, product text, cost numeric, "from" text, "on" date, held text)
                    on b.key = a.key
                 where a.units <> b.units or b.held is not null
                    or (greatest(a.units, b.units) > 0 and (a.supplier is distinct from b.supplier or a.product is distinct from b.product
                                                            or abs(b.cost / nullif(a.cost, 0) - 1) > 0.05))),
    'late', v_owed));
end;
$$;
comment on function public.stock_facts_compared_internal(uuid) is
  'La lista y cada pedido de los dos lados: como se decide hoy, y con el costo de hoy y sin contar las cajas atrasadas. No guarda ni cambia nada.';

create function public.note_stock_facts_internal(p_tenant_id uuid)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_today date := public.tenant_business_date(p_tenant_id, clock_timestamp());
begin
  if 'shadow' not in (public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today'), public.stock_fact_mode_internal(p_tenant_id, 'stock_late_boxes')) then
    return;
  end if;
  -- Es una anotación: si falla, la lista se calcula igual.
  begin
    insert into public.stock_fact_notes as note (tenant_id, day, noted_at, data)
    values (p_tenant_id, v_today, clock_timestamp(), public.stock_facts_compared_internal(p_tenant_id))
    on conflict (tenant_id, day) do update set noted_at = excluded.noted_at, data = excluded.data;
    delete from public.stock_fact_notes note where note.tenant_id = p_tenant_id and note.day < v_today - 90;
  exception when others then
    raise warning 'stock_fact_notes: %', sqlerrm;
  end;
end;
$$;

-- La vara sale de estos costos: primero los precios.
select pg_temp.patch_function('public.refresh_stock_needs_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$  perform public.stock_lines_follow_product_internal(p_tenant_id);$old$,
  $new$  perform public.stock_lines_follow_product_internal(p_tenant_id);
  perform public.refresh_stock_prices_internal(p_tenant_id);$new$)));

select pg_temp.patch_function('public.refresh_stock_needs_all_internal()', jsonb_build_array(
  jsonb_build_array($old$      perform public.refresh_stock_needs_internal(v_tenant);
      v_done := v_done + 1;
    end if;$old$,
  $new$      perform public.refresh_stock_needs_internal(v_tenant);
      v_done := v_done + 1;
    else
      -- Lo que cobra un proveedor cambia aunque en el taller no haya cambiado nada.
      perform public.refresh_stock_prices_internal(v_tenant);
    end if;
    perform public.note_stock_facts_internal(v_tenant);$new$)));

select public.refresh_stock_prices_internal(run.tenant_id) from public.stock_need_runs run;

-- ---------------------------------------------------------------------------
-- 8. Permisos: todo esto es de adentro.

revoke all on function public.stock_fact_mode_internal(uuid, text) from public, anon, authenticated, service_role;
revoke all on function private.supplier_feed_cost_v1(numeric, numeric, numeric, numeric) from public, anon, authenticated, service_role;
revoke all on function public.stock_prices_known_internal(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.refresh_stock_prices_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.stock_costs_internal(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.stock_need_incoming_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.stock_facts_compared_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.note_stock_facts_internal(uuid) from public, anon, authenticated, service_role;

commit;
