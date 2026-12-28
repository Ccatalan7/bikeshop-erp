-- La misma cosa en otra tienda.
--
-- Hasta aquí el ERP sólo sabía cuánto cuesta hoy lo que ya se compró: la misma
-- variante, en la misma publicación. En AliExpress la misma pieza está en cien, y
-- encontrar la buena toma años: hay que mirar la nota, las ventas y sobre todo el
-- envío. El 2026-12-28 los frenos de $29.900 cobraban $20.779 por traerlos y salían
-- más caros que los de siempre, a $47.700 con el envío gratis.
--
-- Una vez por semana, y al tiro si la de siempre ya no se puede comprar, se busca por
-- su foto cada cosa que falta. Claude dice qué variantes son la misma y cuántas trae
-- cada paquete; el código comprueba la medida y la cuenta, y desde ahí se cotizan todas
-- las madrugadas junto con las conocidas. Se propone sólo si vende una tienda con
-- reseñas y ventas, con su envío leído, y si con ella se paga menos de verdad por lo que
-- falta. Otra marca no es la misma cosa.
--
-- `aliexpress_finds_mode` en los ajustes del taller: 'shadow' busca y guarda sin
-- mostrar, 'on' la muestra, cualquier otro valor lo apaga.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.aliexpress_finds (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null,
  item_id text not null,
  sku_id text not null,
  verdict text not null,
  units integer not null default 1,
  differs text,
  reviews integer,
  sold integer,
  seen text not null,
  model text,
  judged_at timestamptz not null default clock_timestamp(),
  constraint aliexpress_finds_pkey primary key (tenant_id, product_id, item_id, sku_id),
  constraint aliexpress_finds_verdict check (verdict in ('same', 'unsure', 'other')),
  constraint aliexpress_finds_units check (units between 1 and 10000)
);
comment on table public.aliexpress_finds is
  'Publicaciones de AliExpress que venden lo mismo que un producto del catálogo y todavía no se compran. Sin variante (sku_id vacío) es la publicación entera, ya mirada y descartada. El precio y el envío van en aliexpress_quotes.';
comment on column public.aliexpress_finds.seen is
  'Huella del título y las variantes que se leyeron: mientras no cambien no se vuelve a preguntar.';

create table public.aliexpress_searches (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  product_id uuid not null,
  searched_at timestamptz not null default clock_timestamp(),
  looked integer not null default 0,
  error text,
  constraint aliexpress_searches_pkey primary key (tenant_id, product_id)
);
comment on table public.aliexpress_searches is
  'Cuándo se buscó por última vez cada producto en otras tiendas de AliExpress y cuántas publicaciones se miraron.';

alter table public.aliexpress_reads
  add column search_asked_at timestamptz,
  add column search_ticket_hash text,
  add column search_ticket_until timestamptz,
  add column search_run_id uuid,
  add column search_finished_at timestamptz,
  add column search_error text;

alter table public.aliexpress_finds enable row level security;
alter table public.aliexpress_searches enable row level security;
revoke all on public.aliexpress_finds, public.aliexpress_searches from public, anon, authenticated;
grant all on public.aliexpress_finds, public.aliexpress_searches to service_role;

-- Un taller con una necesidad que se va borra lo suyo con el producto.
create index aliexpress_finds_product on public.aliexpress_finds (product_id);

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''aliexpress_reads''';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''aliexpress_finds'', ''aliexpress_searches''');
end
$policy$;

create function public.aliexpress_finds_mode_internal(p_tenant_id uuid)
returns text language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select s.value from public.company_settings s
                    where s.tenant_id = p_tenant_id and s.key = 'aliexpress_finds_mode' and s.value in ('shadow', 'on')), 'off')
$$;

-- ---------------------------------------------------------------------------
-- Qué se busca
-- ---------------------------------------------------------------------------

-- Lo que falta y se compra en AliExpress, y lo que alguien ya puso en ese carro: el
-- producto, cómo lo cuenta el taller y la publicación con que se compara. Lo que nunca
-- se compró con su variante anotada se busca por la foto del catálogo.
create function public.aliexpress_search_list_internal(p_tenant_id uuid)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  with ali as materialized (
    select s.id from public.suppliers s
     where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), wanted as (
    select n.need_key, (n.buy ->> 'product_id')::uuid as product_id, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units
      from public.stock_needs_now_internal(p_tenant_id) n
     where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0 and (n.buy ->> 'supplier_id')::uuid in (select id from ali)
    union all
    select line.need_key, line.product_id, line.quantity
      from public.stock_cart_open_internal(p_tenant_id) line
     where line.kind = 'need' and line.quantity > 0 and line.product_id is not null and line.supplier_id in (select id from ali)
  ), things as (
    select wanted.product_id, min(wanted.need_key) as need_key, max(wanted.units)::integer as units from wanted group by wanted.product_id
  ), variants as materialized (
    select v.* from public.aliexpress_variants_internal(p_tenant_id) v
  ), usual as (
    select distinct on (v.product_id) v.product_id, v.item_id, v.sku_id, v.units, v.share, q.title, q.variant, q.photo_url, q.price, q.properties,
           q.state = 'ok' and q.read_at > clock_timestamp() - interval '3 days' as buyable
      from variants v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id and q.title is not null
     order by v.product_id, (q.state = 'ok') desc, q.price / v.units, v.turn
  )
  select coalesce(jsonb_agg(thing.data order by thing.stake desc), '[]'::jsonb)
    from (
      select product.cost * things.units as stake, jsonb_strip_nulls(jsonb_build_object(
               'product_id', product.id, 'need', need.need_key, 'label', need.label, 'name', product.name, 'units', things.units,
               -- Cómo se cuenta: por par, por juego, por caja o de a una.
               'count', case when need.need_key ~ '^(pastillas|patines):' then 'par'
                             when coalesce(usual.share, 1) < 1 then 'juego'
                             when need.by_eye and box.contents > 1 then 'caja de ' || box.contents
                             else 'unidad' end,
               'item_id', usual.item_id, 'title', usual.title, 'variant', usual.variant, 'pack', usual.units, 'price', usual.price,
               'buyable', usual.buyable,
               'photo', coalesce(usual.photo_url, nullif(product.image_url_optimized, ''), product.image_url),
               'properties', usual.properties,
               'known', (select jsonb_agg(distinct jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id))
                           from variants v where v.need_key = need.need_key),
               'judged', (select jsonb_agg(distinct jsonb_build_object('item_id', f.item_id, 'seen', f.seen))
                            from public.aliexpress_finds f where f.tenant_id = p_tenant_id and f.product_id = product.id))) as data
        from things
        join public.products product on product.id = things.product_id and product.tenant_id = p_tenant_id and product.is_active
        join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = things.need_key
        left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = product.id
        cross join lateral (select public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)) as contents) box
        left join usual on usual.product_id = product.id
        left join public.aliexpress_searches done on done.tenant_id = p_tenant_id and done.product_id = product.id
       where coalesce(usual.photo_url, nullif(product.image_url_optimized, ''), product.image_url) is not null
         and (done.searched_at is null
              or done.searched_at < clock_timestamp() - interval '7 days'
              or done.searched_at < clock_timestamp() - interval '20 hours' and (done.error is not null or not coalesce(usual.buyable, false)))
       order by product.cost * things.units desc
       limit 6) thing
$$;

-- ---------------------------------------------------------------------------
-- La búsqueda
-- ---------------------------------------------------------------------------

create function public.ask_aliexpress_search_internal(p_tenant_id uuid)
returns boolean language plpgsql security definer
set search_path = pg_catalog, public, pg_temp as $$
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
     and coalesce(reading.search_asked_at, '-infinity') < clock_timestamp() - interval '4 minutes';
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
$$;

create function public.redeem_aliexpress_search(p_tenant_id uuid, p_ticket text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp as $$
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
$$;

-- Lo cotizado se guarda en un solo lugar, venga de la lectura diaria o de una búsqueda.
do $quotes$
declare
  v_source text := pg_get_functiondef('public.store_aliexpress_reading(uuid,uuid,jsonb,jsonb,boolean,text)'::regprocedure);
  v_from integer := strpos(v_source, '  insert into public.aliexpress_quotes as quote (');
  v_to integer := strpos(v_source, '  insert into public.aliexpress_orders as known (');
  v_keep text := 'from (select excluded.shipping is null and excluded.error is not null and quote.currency is not distinct from excluded.currency as keep) same)';
  v_body text;
begin
  v_body := substr(v_source, v_from, v_to - v_from);
  if v_from = 0 or v_to < v_from or cardinality(string_to_array(v_body, v_keep)) <> 2 then
    raise exception 'Revisar cómo se guardan los precios de AliExpress';
  end if;
  -- El envío anterior sirve si era para los mismos paquetes, o si es gratis por monto.
  v_body := replace(v_body, v_keep,
    'from (select excluded.shipping is null and excluded.error is not null and quote.currency is not distinct from excluded.currency
                         and (quote.packs = excluded.packs or quote.free_over is not null) as keep) same)');
  execute 'create function public.keep_aliexpress_quotes_internal(p_tenant_id uuid, p_quotes jsonb) returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $keep$
begin
' || v_body || 'end;
$keep$';
  execute replace(v_source, substr(v_source, v_from, v_to - v_from), E'  perform public.keep_aliexpress_quotes_internal(p_tenant_id, p_quotes);\n');
end
$quotes$;

-- Lo que se encontró de un producto. Con `p_finished` termina la búsqueda.
create function public.save_aliexpress_search(
  p_tenant_id uuid, p_run uuid, p_product_id uuid, p_looked integer, p_finds jsonb, p_quotes jsonb, p_model text, p_error text, p_finished boolean)
returns boolean language plpgsql security definer
set search_path = pg_catalog, public, pg_temp as $$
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
     where old.tenant_id = p_tenant_id and old.product_id = p_product_id and old.item_id = fresh.item_id;
    insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, differs, reviews, sold, seen, model)
    select p_tenant_id, p_product_id, f.item_id, coalesce(f.sku_id, ''), f.verdict, coalesce(f.units, 1), left(f.differs, 40), f.reviews, f.sold,
           left(f.seen, 64), left(p_model, 80)
      from jsonb_to_recordset(coalesce(p_finds, '[]'::jsonb)) as f(
        item_id text, sku_id text, verdict text, units integer, differs text, reviews integer, sold integer, seen text)
     where f.item_id is not null and f.seen is not null
    on conflict do nothing;
    perform public.keep_aliexpress_quotes_internal(p_tenant_id, p_quotes);
  end if;
  if p_finished then
    update public.aliexpress_reads reading
       set search_finished_at = clock_timestamp(), search_run_id = null, search_error = left(p_error, 120)
     where reading.tenant_id = p_tenant_id;
  end if;
  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- Con quién se compara
-- ---------------------------------------------------------------------------

-- La mejor de otra tienda para cada producto: se paga menos por lo mismo, o la de
-- siempre no se puede comprar. Nada bajo lo que el taller aceptaría a mano: cuatro
-- estrellas y media larga, veinte reseñas y cincuenta ventas.
create function public.aliexpress_better_internal(p_tenant_id uuid)
returns table(product_id uuid, total numeric, share numeric, other jsonb)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount, public.workshop_time_zone_internal(p_tenant_id) as zone
  ), read as (
    select f.product_id, f.item_id, f.sku_id, f.units, f.reviews, f.sold as sales, q.packs, q.stock, q.read_at, q.title, q.variant, q.photo_url,
           q.store, q.rating, q.free_over, q.days_min, q.days_max, (q.read_at at time zone usual.zone)::date as read_on,
           round(q.price * case when q.price_has_tax is false then 1.19 else 1 end) as list_cost,
           round(q.price * case when q.price_has_tax is false then 1.19 else 1 end * (1 - usual.discount)) as pack_cost,
           case when q.free_over is not null then 0
                else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost
      from usual
     cross join public.aliexpress_finds f
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
     where f.tenant_id = p_tenant_id and f.verdict = 'same' and q.state = 'ok' and q.price > 0 and q.shipping is not null
       and q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
       and q.rating >= 4.6 and f.reviews >= 20 and f.sold >= 50 and coalesce(q.stock, q.packs) >= q.packs
  )
  select distinct on (read.product_id) read.product_id, read.pack_cost * read.packs + read.shipping_cost, 1::numeric,
         jsonb_strip_nulls(jsonb_build_object(
           'item_id', read.item_id, 'sku_id', read.sku_id, 'units', read.units, 'packs', read.packs, 'title', read.title, 'variant', read.variant,
           'photo_url', read.photo_url, 'store', read.store, 'rating', read.rating, 'reviews', read.reviews, 'sold', read.sales, 'stock', read.stock,
           'pack_cost', read.pack_cost, 'list_cost', nullif(read.list_cost, read.pack_cost), 'shipping_cost', read.shipping_cost,
           'free_over', read.free_over, 'read_at', read.read_at,
           'arrives_from', read.read_on + read.days_min, 'arrives_to', read.read_on + read.days_max))
    from read
   order by read.product_id, read.pack_cost * read.packs + read.shipping_cost, read.sales desc
$$;

-- La oferta de siempre, con la otra adentro (`other`) cuando conviene de verdad: con
-- el descuento habitual y sin él, porque ese descuento no toca el envío.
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
  ), chosen as (
    select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost, c.state, c.packs, c.units,
           case when c.state = 'ok' then round(c.pack_cost) * c.packs + c.shipping_cost end as total,
           case when c.state = 'ok' then round(c.list_cost) * c.packs + c.shipping_cost end as list_total,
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
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', chosen.total - better.total)) as other
      from chosen
      join better on better.product_id = chosen.product_id
     cross join lateral (select coalesce((better.other ->> 'list_cost')::numeric, (better.other ->> 'pack_cost')::numeric) * (better.other ->> 'packs')::numeric
                                + (better.other ->> 'shipping_cost')::numeric as list_total) other
     where chosen.state not in ('ok', 'unread')
        or (chosen.packs * chosen.units <= (better.other ->> 'packs')::numeric * (better.other ->> 'units')::numeric + chosen.units - 1
            and chosen.total - better.total >= greatest(1500, chosen.total * 0.05) and other.list_total < chosen.list_total)
  )
  select chosen.need_key, chosen.product_id, chosen.cost,
         chosen.offer || case when beaten.other is null then '{}'::jsonb else jsonb_build_object('other', beaten.other) end
    from chosen left join beaten using (need_key, product_id)
  union all
  -- Lo que se compró sin anotar su variante no tiene precio de hoy, pero sí dónde comprarlo.
  select member.need_key, member.product_id, null::numeric, jsonb_build_object('other', better.other)
    from better
    join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = better.product_id
   where not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$$;

-- Lo comprobado se cotiza cada madrugada con lo conocido, y al terminar esa lectura se
-- busca lo que toque.
do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.aliexpress_reading_list_internal(uuid,boolean)',
       '    select v.item_id, v.sku_id, max(least(greatest(ceil(w.units / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from wanted w
      join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key and v.turn <= 3
     group by v.item_id, v.sku_id
  ), numbers as (',
       '    select v.item_id, v.sku_id, max(least(greatest(ceil(v.wanted / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from (select v.item_id, v.sku_id, v.units, w.units as wanted, v.turn
              from wanted w
              join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key and v.turn <= 3
            union all
            -- De lo mismo en otras tiendas, las cuatro que salen menos.
            select found.item_id, found.sku_id, found.units, found.wanted, 4
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           row_number() over (partition by f.product_id
                                              order by q.price * ceil(w.units / f.units::numeric) nulls last, f.judged_at desc, f.item_id, f.sku_id) as place
                      from wanted w
                      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.need_key = w.need_key
                      join public.aliexpress_finds f on f.tenant_id = p_tenant_id and f.product_id = member.product_id and f.verdict = ''same''
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
                     where public.aliexpress_finds_mode_internal(p_tenant_id) <> ''off'' and coalesce(q.state, ''ok'') <> ''item_gone'') found
             where found.place <= 4) v
     group by v.item_id, v.sku_id
  ), numbers as ('),
      (2, 'public.store_aliexpress_reading(uuid,uuid,jsonb,jsonb,boolean,text)',
       '      raise warning ''aliexpress_purchases tenant=% error=%'', p_tenant_id, sqlerrm;
    end;',
       '      raise warning ''aliexpress_purchases tenant=% error=%'', p_tenant_id, sqlerrm;
    end;
    begin
      perform public.ask_aliexpress_search_internal(p_tenant_id);
    exception when others then
      raise warning ''aliexpress_search tenant=% error=%'', p_tenant_id, sqlerrm;
    end;')) as t(turn, fn, old, new)
     order by turn
  loop
    v_source := pg_get_functiondef(v_edit.fn::regprocedure);
    if cardinality(string_to_array(v_source, v_edit.old)) <> 2 then
      raise exception 'Revisar %: %', v_edit.fn, left(v_edit.old, 60);
    end if;
    execute replace(v_source, v_edit.old, v_edit.new);
  end loop;
end
$patch$;

revoke all on function public.aliexpress_finds_mode_internal(uuid), public.aliexpress_search_list_internal(uuid),
  public.ask_aliexpress_search_internal(uuid), public.keep_aliexpress_quotes_internal(uuid, jsonb), public.aliexpress_better_internal(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.redeem_aliexpress_search(uuid, text),
  public.save_aliexpress_search(uuid, uuid, uuid, integer, jsonb, jsonb, text, text, boolean) from public, anon, authenticated;
grant execute on function public.redeem_aliexpress_search(uuid, text),
  public.save_aliexpress_search(uuid, uuid, uuid, integer, jsonb, jsonb, text, text, boolean) to service_role;

commit;
