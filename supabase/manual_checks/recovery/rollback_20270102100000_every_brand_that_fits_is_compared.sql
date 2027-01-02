-- Vuelta atrás de 20270102100000: las funciones como estaban antes, leídas de producción el 2027-01-01. Lo aprendido y lo
-- mirado se conserva en sus tablas; para borrarlas hace falta decirlo aparte. Sin volver atrás, basta con
-- `purchase_concepts_mode` en otro valor: el carro vuelve a la de siempre.

begin;

set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.keep_aliexpress_quotes_internal(p_tenant_id uuid, p_quotes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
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
             from (select excluded.shipping is null and excluded.error is not null and quote.currency is not distinct from excluded.currency
                         and (quote.packs = excluded.packs or quote.free_over is not null) as keep) same),
         properties = excluded.properties, others = excluded.others, failed_at = excluded.failed_at, error = excluded.error;
  update public.aliexpress_quotes quote
     set failed_at = clock_timestamp(), error = left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(item_id text, sku_id text, state text, error text)
   where quote.tenant_id = p_tenant_id and quote.item_id = q.item_id and quote.sku_id = q.sku_id and q.state is null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_offers_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
  ), chosen as (
    select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost, c.state, c.packs, c.units,
           jsonb_strip_nulls(jsonb_build_object(
           'state', c.state, 'item_id', c.item_id, 'sku_id', c.sku_id, 'units', c.units, 'pack_in_doubt', nullif(c.pack_in_doubt, false),
           'share', nullif(trim_scale(c.share), 1), 'pack_cost', round(c.pack_cost), 'shipping_cost', c.shipping_cost, 'stock', c.stock,
           -- Lo que se pagaría sin el descuento habitual, y desde cuánto el envío es gratis.
           'list_cost', nullif(round(c.list_cost), round(c.pack_cost)), 'free_over', c.free_over,
           'variant', c.variant, 'photo_url', c.photo_url, 'store', c.store, 'rating', c.rating, 'sold', c.sold,
           'unit_cost', c.cost, 'paid', c.paid_unit, 'bought_on', c.bought_on, 'read_at', c.read_at,
           'arrives_from', c.read_on + c.days_min, 'arrives_to', c.read_on + c.days_max)) as offer
      from costed c
     order by c.need_key, c.product_id, c.cost,
              array_position(array['unread', 'out_of_stock', 'not_shipped', 'sku_gone', 'item_gone'], c.state), c.turn
  ), better as materialized (
    select b.* from (select 1 where public.aliexpress_finds_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.aliexpress_better_internal(p_tenant_id) b
  ), shows as materialized (
    select public.aliexpress_finds_count_internal(p_tenant_id) as counts
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from shows cross join chosen
      join better on better.product_id = chosen.product_id
     -- Las dos por las mismas unidades: pudieron cotizarse para cantidades distintas.
     cross join lateral (select least(chosen.packs * chosen.units, (better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)::numeric as units) same
     cross join lateral (select ceil(same.units / chosen.units) as usual, ceil(same.units / (better.other ->> 'units')::integer) as other) packs
     cross join lateral (
       select case when chosen.state = 'ok' then packs.usual * (chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric end as usual,
              packs.other * (better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other,
              packs.usual * coalesce(chosen.offer ->> 'list_cost', chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric as usual_list,
              packs.other * coalesce(better.other ->> 'list_cost', better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other_list) paid
     where chosen.state not in ('ok', 'unread') and (shows.counts or not better.other ? 'doubt')
        or (not better.other ? 'doubt' and paid.usual - paid.other >= greatest(1500, paid.usual * 0.05) and paid.other_list < paid.usual_list)
  )
  select chosen.need_key, chosen.product_id, chosen.cost,
         chosen.offer || case when beaten.other is null then '{}'::jsonb
                              else jsonb_build_object(case when beaten.other ? 'doubt' then 'maybe' else 'other' end, beaten.other) end
    from chosen left join beaten using (need_key, product_id)
  union all
  -- Lo que se compró sin anotar su variante: su costo no cambia solo, pero se sabe dónde está y qué se pagaría.
  select member.need_key, member.product_id, null::numeric,
         case when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join better on shows.counts or not better.other ? 'doubt'
    join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = better.product_id
   where not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_reading_list_internal(p_tenant_id uuid, p_orders_only boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with wanted as (
    select every.need_key, max(every.units) as units, max(every.proposed) as proposed
      from (select 1 where not coalesce(p_orders_only, false)) whole
      cross join lateral (
        select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units,
               (n.buy #>> '{ali,item_id}') || ' ' || (n.buy #>> '{ali,sku_id}') as proposed
          from public.stock_needs_now_internal(p_tenant_id) n
        union all
        select line.need_key, line.quantity, null
          from public.stock_cart_open_internal(p_tenant_id) line
          join public.suppliers s on s.id = line.supplier_id and s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)
         where line.kind = 'need' and line.quantity > 0) every
     group by every.need_key
    having max(every.units) > 0
  ), variants as (
    select v.item_id, v.sku_id, max(least(greatest(ceil(v.wanted / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from (select known.item_id, known.sku_id, known.units, known.wanted, known.turn
              from (select v.item_id, v.sku_id, v.units, w.units as wanted,
                           (row_number() over (partition by v.need_key
                                               order by coalesce(q.state = 'item_gone', false), (v.item_id || ' ' || v.sku_id) is distinct from w.proposed, v.turn))::integer as turn
                      from wanted w
                      join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id) known
             where known.turn <= 3
            union all
            -- Lo que alguien eligió de una publicación, aunque nunca se haya comprado.
            select chosen.item_id, chosen.sku_id, chosen.units, chosen.quantity, 0
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen
             where chosen.sku_id is not null
            union all
            -- De lo mismo en otras tiendas, las cuatro que salen menos. De lo dudoso, lo que alguien puede mirar.
            select found.item_id, found.sku_id, found.units, found.wanted, case when found.alone and found.place = 1 then 1 else 4 end
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           not exists (select 1 from public.aliexpress_variants_internal(p_tenant_id) v where v.product_id = f.product_id) as alone,
                           row_number() over (partition by f.product_id
                                              order by f.stands desc, q.price * ceil(w.units / f.units::numeric) nulls last, f.judged_at desc, f.item_id, f.sku_id) as place
                      from wanted w
                      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.need_key = w.need_key
                      join public.aliexpress_finds f on f.tenant_id = p_tenant_id and f.product_id = member.product_id and f.confirmed is null
                       and f.verdict in ('same', 'unsure')
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
                     where public.aliexpress_finds_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') <> 'item_gone'
                       and (f.stands or q.item_id is not null and not exists (
                              select 1 from public.aliexpress_finds sure where sure.tenant_id = p_tenant_id and sure.product_id = f.product_id and sure.stands))) found
             where found.place <= 4
            union all
            -- Lo que un cliente pidió cotizar en la web: lo ya comprado y lo mismo en otras tiendas.
            select own.item_id, own.sku_id, own.units, asked.units, 1
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.aliexpress_asked_on_web_internal(p_tenant_id) asked
              cross join lateral public.aliexpress_same_thing_internal(p_tenant_id, asked.product_id) own) v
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
    -- Lo recién elegido, por el código de sus propiedades: al leerlo se sabe su número.
    'chosen', coalesce((select jsonb_agg(jsonb_build_object('item_id', chosen.item_id, 'props', chosen.props,
                                                          'packs', greatest(ceil(chosen.quantity / chosen.units::numeric), 1)::integer) order by chosen.item_id, chosen.props)
                           from (select 1 where not coalesce(p_orders_only, false)) whole
                           cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen where chosen.sku_id is null), '[]'::jsonb),
    'orders', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending), '[]'::jsonb),
    'fresh', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending
                        where pending.read_at is null or not coalesce(pending.lines -> 0 ? 'title', false)), '[]'::jsonb),
    'around', coalesce((select jsonb_agg(seed.order_id order by seed.order_id desc)
                          from (select distinct on (coalesce(pending.created_text, pending.order_id)) pending.order_id
                                  from pending
                                 where pending.family_at is null
                                 order by coalesce(pending.created_text, pending.order_id), pending.order_id) seed), '[]'::jsonb));
$function$;

CREATE OR REPLACE FUNCTION public.redeem_aliexpress_search(p_tenant_id uuid, p_ticket text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_run uuid := gen_random_uuid();
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_reads reading
     set search_ticket_hash = null, search_ticket_until = null, search_run_id = v_run
   where reading.tenant_id = p_tenant_id
     and reading.search_ticket_until > clock_timestamp()
     and reading.search_ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex');
  if not found then
    return null;
  end if;
  return jsonb_build_object('run', v_run, 'country', 'CL', 'currency', 'CLP', 'language', 'es_ES',
                            'things', public.aliexpress_search_list_internal(p_tenant_id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.ask_aliexpress_search_internal(p_tenant_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_ticket text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if public.aliexpress_finds_mode_internal(p_tenant_id) = 'off'
     or not exists (select 1 from public.aliexpress_connections connection
                     where connection.tenant_id = p_tenant_id and connection.access_until > clock_timestamp())
     or public.aliexpress_search_list_internal(p_tenant_id) = '[]'::jsonb then
    return false;
  end if;
  update public.aliexpress_reads reading
     set search_asked_at = clock_timestamp(), search_ticket_hash = encode(extensions.digest(v_ticket, 'sha256'), 'hex'),
         search_ticket_until = clock_timestamp() + interval '5 minutes', search_run_id = null
   where reading.tenant_id = p_tenant_id
     and (coalesce(reading.search_asked_at, '-infinity') < clock_timestamp() - interval '4 minutes'
          or reading.search_finished_at >= reading.search_asked_at);
  if not found then
    return false;
  end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/aliexpress-search',
    headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
    body := jsonb_build_object('tenant_id', p_tenant_id, 'ticket', v_ticket),
    timeout_milliseconds := 150000);
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.save_aliexpress_search(p_tenant_id uuid, p_run uuid, p_product_id uuid, p_looked integer, p_finds jsonb, p_quotes jsonb, p_model text, p_error text, p_finished boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading
    where reading.tenant_id = p_tenant_id and reading.search_run_id = p_run for update;
  if not found then
    return false;
  end if;
  if p_product_id is not null and exists (
       select 1 from public.products product where product.id = p_product_id and product.tenant_id = p_tenant_id) then
    insert into public.aliexpress_searches as done (tenant_id, product_id, looked, error)
    values (p_tenant_id, p_product_id, coalesce(p_looked, 0), left(p_error, 120))
    on conflict (tenant_id, product_id) do update
      set searched_at = clock_timestamp(), looked = excluded.looked, error = excluded.error;
    -- De una publicación que cambió vale sólo lo que se acaba de ver.
    delete from public.aliexpress_finds old
     using jsonb_to_recordset(coalesce(p_finds, '[]'::jsonb)) as fresh(item_id text)
     where old.tenant_id = p_tenant_id and old.product_id = p_product_id and old.item_id = fresh.item_id and old.confirmed is null;
    insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, differs, reviews, sold, alike, seen, model)
    select p_tenant_id, p_product_id, f.item_id, coalesce(f.sku_id, ''), f.verdict, coalesce(f.units, 1), left(f.differs, 40), f.reviews, f.sold, f.alike,
           left(f.seen, 64), left(p_model, 80)
      from jsonb_to_recordset(coalesce(p_finds, '[]'::jsonb)) as f(
        item_id text, sku_id text, verdict text, units integer, differs text, reviews integer, sold integer, seen text, alike numeric)
     where f.item_id is not null and f.seen is not null
    on conflict do nothing;
    perform public.keep_aliexpress_quotes_internal(p_tenant_id, p_quotes);
  end if;
  if p_finished then
    update public.aliexpress_reads reading
       set search_finished_at = clock_timestamp(), search_run_id = null, search_error = left(p_error, 120)
     where reading.tenant_id = p_tenant_id;
    begin
      perform public.customer_quote_price_ali_lines_internal(p_tenant_id);
    exception when others then
      raise warning 'customer_quote_ali tenant=% error=%', p_tenant_id, sqlerrm;
    end;
    -- Sigue con lo que falte, si en ésta se pudo buscar algo: lo buscado sale de la lista, así que se acaba sola.
    begin
      if exists (select 1 from public.aliexpress_searches done
                   join public.aliexpress_reads reading on reading.tenant_id = done.tenant_id
                  where done.tenant_id = p_tenant_id and done.error is null and done.searched_at >= reading.search_asked_at) then
        perform public.ask_aliexpress_search_internal(p_tenant_id);
      end if;
    exception when others then
      raise warning 'aliexpress_search tenant=% error=%', p_tenant_id, sqlerrm;
    end;
  end if;
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.note_aliexpress_checkout_v1(p_items jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  t uuid := public.stock_team_tenant_internal();
  v_noted integer;
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 100 then
    raise exception 'aliexpress_checkout_invalid' using errcode = '22023';
  end if;
  insert into public.aliexpress_item_names as known (tenant_id, item_id, sku_id, name, units, parts, sure, tries, model, read_at)
  select t, said.item_id, said.sku_id, left(coalesce(nullif(btrim(product.website_name), ''), product.name), 120), said.units,
         jsonb_build_array(jsonb_build_object('product', product.id, 'units', said.units)), true, 0, 'carro del ERP', clock_timestamp()
    from (
      select public.stock_cart_item_internal(x.item_id) as item_id, x.sku_id, min(x.product_id::text)::uuid as product_id, min(x.units) as units
        from jsonb_to_recordset(p_items) as x(item_id text, sku_id text, product_id uuid, units integer)
       where x.item_id ~ '^[0-9]{5,24}$' and x.sku_id ~ '^[0-9]{5,24}$' and x.units between 1 and 1000
       group by 1, 2
      -- La misma opción para dos productos no dice cuál llega.
      having count(distinct x.product_id) = 1 and count(distinct x.units) = 1) said
    join public.products product on product.id = said.product_id and product.tenant_id = t and product.is_active and product.merged_into_product_id is null
     and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)
   where public.aliexpress_line_parts_internal(t, said.item_id, said.sku_id) is null
  on conflict (tenant_id, item_id, sku_id) do update
     set name = excluded.name, units = excluded.units, parts = excluded.parts, sure = true, model = excluded.model, read_at = excluded.read_at;
  get diagnostics v_noted = row_count;
  return v_noted;
end;
$function$;

delete from public.company_settings where key = 'purchase_concepts_mode';

commit;
