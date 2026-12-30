-- Dónde está lo que se compró sin que quedara en qué publicación (R-316).
--
-- Casi todo lo que se compra en AliExpress es de fichas hechas antes de que el ERP guardara la opción exacta. De eso no había precio
-- de hoy: el carro sumaba el costo de la ficha, que puede tener años. Y la búsqueda por foto, que sí puede encontrarlo, no alcanzaba:
--
--   - buscaba seis cosas por noche, primero las más caras, y las que no tienen una de siempre volvían a la fila cada día aunque ya se
--     les hubiera encontrado una: a las baratas no les tocaba nunca. → Primero lo que nunca se buscó; lo que ya tiene una con su precio
--     espera la semana; y al terminar sigue con lo que falte hasta vaciar la lista;
--   - lo que no tiene foto no se buscaba. → Por su texto: el título con que se compró o, si no hay, el nombre de la ficha;
--   - lo encontrado decía dónde comprarlo y no contaba en el total. → `counts`: es lo que se pagaría hoy, y el carro, el pedido y el
--     asistente lo suman. Qué se compra y cuánto se sigue decidiendo con el costo de antes hasta que alguien la confirme;
--   - lo dudoso se guardaba y nadie lo veía. → `maybe`: va aparte, dice qué falta saber y no suma nada.
--
-- Una persona dice «es la misma» o «no es» (`aliexpress_find_decide_v1`). Desde ahí es una publicación conocida: se cotiza cada
-- madrugada, vale como precio de hoy y, cuando se compre, entra con su producto. Lo que dijo no lo borra una búsqueda nueva.
--
-- Lo que se ve (`counts` y `maybe`) parte apagado: `company_settings.aliexpress_finds_count` = `on` lo prende.
--
-- Contrato: docs/architecture/aliexpress-connection-contract.md «Lo que nunca se supo dónde se compró».
-- Prueba: supabase/tests/what_was_bought_and_nobody_knew_where.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231238000_what_was_bought_and_nobody_knew_where.sql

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

-- 1. Lo que dijo una persona.
alter table public.aliexpress_finds
  add column if not exists alike numeric(4, 3),
  add column if not exists confirmed boolean,
  add column if not exists confirmed_by uuid,
  add column if not exists confirmed_at timestamptz,
  add column if not exists stands boolean generated always as (coalesce(confirmed, verdict = 'same')) stored;
comment on column public.aliexpress_finds.alike is 'Qué tanto se parece su foto a la del taller, de 0 a 1. No dice que sea lo mismo.';
comment on column public.aliexpress_finds.confirmed is 'Lo que dijo una persona: que es la misma o que no. Manda sobre `verdict` y no lo borra otra búsqueda.';
comment on column public.aliexpress_finds.stands is 'Si vale como la misma cosa: lo que dijo una persona o, si nadie la ha mirado, lo que se leyó sin dudas.';

create function public.aliexpress_finds_count_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select public.aliexpress_finds_mode_internal(p_tenant_id) = 'on'
     and exists (select 1 from public.company_settings s where s.tenant_id = p_tenant_id and s.key = 'aliexpress_finds_count' and s.value = 'on')
$$;

create function public.aliexpress_find_decide_v1(p_product_id uuid, p_item_id text, p_sku_id text, p_same boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  t uuid := public.stock_team_tenant_internal();
begin
  -- Sin respuesta se olvida lo que se había dicho.
  update public.aliexpress_finds find
     set confirmed = p_same, confirmed_by = case when p_same is not null then auth.uid() end,
         confirmed_at = case when p_same is not null then clock_timestamp() end
   where find.tenant_id = t and find.product_id = p_product_id and find.item_id = p_item_id and find.sku_id = p_sku_id
     and find.verdict in ('same', 'unsure');
  return jsonb_build_object('ok', found);
end;
$$;
comment on function public.aliexpress_find_decide_v1(uuid, text, text, boolean) is
  'Una persona dice si una publicación de AliExpress es la misma cosa que un producto (true), que no es (false), o deja de decirlo (null).';

-- 2. La confirmada es una publicación conocida, aunque ahí todavía no se compre.
select pg_temp.patch_function('public.aliexpress_variants_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$           boxed.on_day, boxed.product_bought_on, boxed.paid_unit from boxed
  )
  select every.need_key,$old$, $new$           boxed.on_day, boxed.product_bought_on, boxed.paid_unit from boxed
  ), known_ones as (
    select every.*, coalesce(every.on_day, every.product_bought_on) as day from every
    union all
    -- Lo que una persona dijo que es la misma. «Antes» sigue siendo la última compra, si la hubo aquí.
    select member.need_key, find.item_id, find.sku_id, find.units, false, 1::numeric, find.product_id,
           (find.confirmed_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date, member.bought_on,
           case when member.supplier_id in (select id from ali)
                then round(member.bought_cost * coalesce(round(private.purchase_invoice_cost_factor_v1(p_tenant_id, last.invoice_id), 4), 1), 2) end,
           member.bought_on
      from public.aliexpress_finds find
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = find.product_id
      left join lateral (
        select invoice.id as invoice_id
          from public.purchase_invoice_lines l
          join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id
         where l.tenant_id = p_tenant_id and l.product_id = find.product_id and l.quantity > 0 and l.net_amount > 0
           and invoice.status in ('received', 'paid') and invoice.date::date = member.bought_on
         order by (round(l.net_amount / l.quantity) = member.bought_cost) desc, invoice.date desc limit 1) last on true
     where find.tenant_id = p_tenant_id and find.confirmed
       and not exists (select 1 from every
                        where every.item_id = find.item_id and every.sku_id = find.sku_id and every.product_id = find.product_id)
  )
  select every.need_key,$new$),
  jsonb_build_array($old$         coalesce(every.on_day, every.product_bought_on), every.paid_unit,$old$, $new$         every.day, every.paid_unit,$new$),
  jsonb_build_array($old$    from every;$old$, $new$    from known_ones every;$new$)));

-- 3. La mejor de las que nadie ha mirado todavía: primero una segura; si no hay, la duda que más se parece, con lo que falta saber.
create or replace function public.aliexpress_better_internal(p_tenant_id uuid)
returns table(product_id uuid, total numeric, share numeric, other jsonb)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount, public.workshop_time_zone_internal(p_tenant_id) as zone
  ), read as (
    select f.product_id, f.item_id, f.sku_id, f.units, f.reviews, f.sold as sales, f.stands, f.alike,
           case when not f.stands then coalesce(f.differs, 'duda') end as doubt, q.packs, q.stock, q.read_at, q.title, q.variant, q.photo_url,
           q.store, q.rating, q.free_over, q.days_min, q.days_max, (q.read_at at time zone usual.zone)::date as read_on,
           round(q.price * case when q.price_has_tax is false then 1.19 else 1 end) as list_cost,
           round(q.price * case when q.price_has_tax is false then 1.19 else 1 end * (1 - usual.discount)) as pack_cost,
           case when q.free_over is not null then 0
                else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost
      from usual
     cross join public.aliexpress_finds f
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
     where f.tenant_id = p_tenant_id and f.confirmed is null and f.verdict in ('same', 'unsure') and q.state = 'ok' and q.price > 0 and q.shipping is not null
       and q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
       and q.rating >= 4.6 and f.reviews >= 20 and f.sold >= 50 and coalesce(q.stock, q.packs) >= q.packs
  )
  select distinct on (read.product_id) read.product_id, read.pack_cost * read.packs + read.shipping_cost, 1::numeric,
         jsonb_strip_nulls(jsonb_build_object(
           'item_id', read.item_id, 'sku_id', read.sku_id, 'units', read.units, 'packs', read.packs, 'title', read.title, 'variant', read.variant,
           'photo_url', read.photo_url, 'store', read.store, 'rating', read.rating, 'reviews', read.reviews, 'sold', read.sales, 'stock', read.stock,
           'pack_cost', read.pack_cost, 'list_cost', nullif(read.list_cost, read.pack_cost), 'shipping_cost', read.shipping_cost,
           'free_over', read.free_over, 'read_at', read.read_at, 'doubt', read.doubt,
           'arrives_from', read.read_on + read.days_min, 'arrives_to', read.read_on + read.days_max))
    from read
   order by read.product_id, read.stands desc, case when not read.stands then read.alike end desc nulls last,
            read.pack_cost * read.packs + read.shipping_cost, read.sales desc
$$;

-- 4. Qué se dice de cada cosa: `other`, la misma en otra publicación; `other.counts`, si es la única que se conoce y vale como precio
-- de hoy; `maybe`, una que hay que mirar.
select pg_temp.patch_function('public.aliexpress_offers_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from chosen
$old$, $new$  ), shows as materialized (
    select public.aliexpress_finds_count_internal(p_tenant_id) as counts
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from shows cross join chosen
$new$),
  jsonb_build_array($old$     where chosen.state not in ('ok', 'unread')
        or (paid.usual$old$, $new$     where chosen.state not in ('ok', 'unread') and (shows.counts or not better.other ? 'doubt')
        or (not better.other ? 'doubt' and paid.usual$new$),
  jsonb_build_array($old$         chosen.offer || case when beaten.other is null then '{}'::jsonb else jsonb_build_object('other', beaten.other) end$old$,
  $new$         chosen.offer || case when beaten.other is null then '{}'::jsonb
                              else jsonb_build_object(case when beaten.other ? 'doubt' then 'maybe' else 'other' end, beaten.other) end$new$),
  jsonb_build_array($old$  -- Lo que se compró sin anotar su variante no tiene precio de hoy, pero sí dónde comprarlo.
  select member.need_key, member.product_id, null::numeric, jsonb_build_object('other', better.other)
    from better
$old$, $new$  -- Lo que se compró sin anotar su variante: su costo no cambia solo, pero se sabe dónde está y qué se pagaría.
  select member.need_key, member.product_id, null::numeric,
         case when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join better on shows.counts or not better.other ? 'doubt'
$new$)));

-- Lo que se pagaría por esas unidades. Con una encontrada que cuenta, sus paquetes y su envío, si le alcanza el stock.
create or replace function public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    when p_buy #> '{ali,other,counts}' = 'true'::jsonb and coalesce(ceil(p_units / (p_buy #>> '{ali,other,units}')::numeric) <= (p_buy #>> '{ali,other,stock}')::numeric, true)
      then ceil(p_units / (p_buy #>> '{ali,other,units}')::numeric) * (p_buy #>> '{ali,other,pack_cost}')::numeric + (p_buy #>> '{ali,other,shipping_cost}')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) / coalesce((p_buy #>> '{ali,share}')::numeric, 1) end
$$;

-- 5. Cada madrugada se cotiza también lo dudoso que ya tiene precio, si no hay una segura; y la única que se conoce, antes que las demás.
select pg_temp.patch_function('public.aliexpress_reading_list_internal(uuid,boolean)', jsonb_build_array(
  jsonb_build_array($old$            -- De lo mismo en otras tiendas, las cuatro que salen menos.
            select found.item_id, found.sku_id, found.units, found.wanted, 4
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           row_number() over (partition by f.product_id
                                              order by q.price$old$, $new$            -- De lo mismo en otras tiendas, las cuatro que salen menos. De lo dudoso, lo que alguien puede mirar.
            select found.item_id, found.sku_id, found.units, found.wanted, case when found.alone and found.place = 1 then 1 else 4 end
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           not exists (select 1 from public.aliexpress_variants_internal(p_tenant_id) v where v.product_id = f.product_id) as alone,
                           row_number() over (partition by f.product_id
                                              order by f.stands desc, q.price$new$),
  jsonb_build_array($old$ and f.product_id = member.product_id and f.verdict = 'same'
                      left join$old$, $new$ and f.product_id = member.product_id and f.confirmed is null
                       and f.verdict in ('same', 'unsure')
                      left join$new$),
  jsonb_build_array($old$ and coalesce(q.state, 'ok') <> 'item_gone') found$old$, $new$ and coalesce(q.state, 'ok') <> 'item_gone'
                       and (f.stands or q.item_id is not null and not exists (
                              select 1 from public.aliexpress_finds sure where sure.tenant_id = p_tenant_id and sure.product_id = f.product_id and sure.stands))) found$new$)));

select pg_temp.patch_function('public.aliexpress_same_thing_internal(uuid,uuid)', jsonb_build_array(
  jsonb_build_array($old$ and found.verdict = 'same'$old$, $new$ and found.stands$new$)));

-- La franja del navegador reconoce lo que dijo una persona, y no lo que descartó.
select pg_temp.patch_function('public.stock_cart_identify_v1(text,text,text,text)', jsonb_build_array(
  jsonb_build_array($old$ and f.verdict='same'
     order by f.judged_at desc,$old$, $new$ and f.stands
     order by f.confirmed desc nulls last, f.judged_at desc,$new$)));

-- 6. Qué se busca.
create or replace function public.aliexpress_search_list_internal(p_tenant_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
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
  ), asked as materialized (
    -- Lo que un cliente pidió cotizar en la web va primero, aunque el taller no lo tenga por reponer.
    select web.product_id, web.units from public.aliexpress_asked_on_web_internal(p_tenant_id) web
  ), things as (
    select every.product_id, min(every.need_key) as need_key, max(every.units)::integer as units, bool_or(every.asked) as asked
      from (select wanted.product_id, wanted.need_key, wanted.units, false as asked from wanted
            union all
            select asked.product_id, (select member.need_key from public.stock_need_products member
                                       where member.tenant_id = p_tenant_id and member.product_id = asked.product_id), asked.units, true
              from asked) every
     group by every.product_id
  ), variants as materialized (
    select v.* from public.aliexpress_variants_internal(p_tenant_id) v
  ), usual as (
    select distinct on (v.product_id) v.product_id, v.item_id, v.sku_id, v.units, v.share, q.title, q.variant, q.photo_url, q.price, q.properties,
           q.state = 'ok' and q.read_at > clock_timestamp() - interval '3 days' as buyable
      from variants v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id and q.title is not null
     order by v.product_id, (q.state = 'ok') desc, q.price / v.units, v.turn
  ), found_today as (
    -- Ya se encontró una que hoy se puede comprar: hasta la semana no hace falta otra.
    select f.product_id
      from public.aliexpress_finds f
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
     where f.tenant_id = p_tenant_id and f.stands and q.state = 'ok' and q.shipping is not null and q.read_at > clock_timestamp() - interval '3 days'
     group by f.product_id
  )
  select coalesce(jsonb_agg(thing.data order by thing.asked desc, thing.searched_at is not null, thing.stake desc), '[]'::jsonb)
    from (
      select things.asked, done.searched_at, product.cost * things.units as stake, jsonb_strip_nulls(jsonb_build_object(
               'product_id', product.id, 'need', coalesce(need.need_key, 'web'), 'label', need.label, 'name', product.name, 'units', things.units,
               -- Cómo se cuenta: por par, por juego, por caja o de a una.
               'count', case when need.need_key ~ '^(pastillas|patines|missinglink):' or product.name ~* '\mpar\M' then 'par'
                             when coalesce(usual.share, 1) < 1 then 'juego'
                             when need.by_eye and box.contents > 1 then 'caja de ' || box.contents
                             else 'unidad' end,
               'item_id', usual.item_id, 'title', usual.title, 'variant', usual.variant, 'pack', usual.units, 'price', usual.price,
               'buyable', usual.buyable, 'photo', picture.url,
               -- Si la de siempre no se puede comprar, también por el título con que se compró; sin foto, por el nombre de la ficha.
               'query', case when not coalesce(usual.buyable, false)
                             then coalesce(usual.title, bought.title, case when picture.url is null then product.name end) end,
               'properties', usual.properties,
               'known', (select jsonb_agg(distinct jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id))
                           from variants v where v.need_key = need.need_key),
               'judged', (select jsonb_agg(distinct jsonb_build_object('item_id', f.item_id, 'seen', f.seen))
                            from public.aliexpress_finds f where f.tenant_id = p_tenant_id and f.product_id = product.id))) as data
        from things
        join public.products product on product.id = things.product_id and product.tenant_id = p_tenant_id and product.is_active
        left join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = things.need_key
        left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = product.id
        cross join lateral (select public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)) as contents) box
        left join usual on usual.product_id = product.id
        cross join lateral (select coalesce(usual.photo_url, nullif(product.image_url_optimized, ''), nullif(product.image_url, '')) as url) picture
        left join lateral (
          select l.source_item ->> 'source_title' as title
            from public.purchase_invoice_lines l
            join public.purchase_invoices invoice on invoice.id = l.purchase_invoice_id and invoice.tenant_id = l.tenant_id and invoice.status <> 'cancelled'
           where usual.title is null and l.tenant_id = p_tenant_id and l.product_id = product.id and nullif(btrim(l.source_item ->> 'source_title'), '') is not null
             and invoice.supplier_id in (select id from ali)
           order by invoice.date desc limit 1) bought on true
        left join public.aliexpress_searches done on done.tenant_id = p_tenant_id and done.product_id = product.id
       where (things.asked or need.need_key is not null)
         and (done.searched_at is null
              or done.searched_at < clock_timestamp() - interval '7 days'
              or done.searched_at < clock_timestamp() - interval '20 hours'
                 and (done.error is not null or not coalesce(usual.buyable, false) and product.id not in (select found_today.product_id from found_today)))
       -- Primero lo que nunca se buscó, y de eso lo que más pesa en el pedido.
       order by things.asked desc, done.searched_at is not null, product.cost * things.units desc
       limit 6) thing
$$;

-- Seis por vuelta es lo que alcanza una función. Al terminar una se pide la que sigue, sin esperar a mañana.
select pg_temp.patch_function('public.ask_aliexpress_search_internal(uuid)', jsonb_build_array(
  jsonb_build_array($old$     and coalesce(reading.search_asked_at, '-infinity') < clock_timestamp() - interval '4 minutes';$old$,
  $new$     and (coalesce(reading.search_asked_at, '-infinity') < clock_timestamp() - interval '4 minutes'
          or reading.search_finished_at >= reading.search_asked_at);$new$)));

select pg_temp.patch_function('public.save_aliexpress_search(uuid,uuid,uuid,integer,jsonb,jsonb,text,text,boolean)', jsonb_build_array(
  jsonb_build_array($old$     where old.tenant_id = p_tenant_id and old.product_id = p_product_id and old.item_id = fresh.item_id;
    insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, differs, reviews, sold, seen, model)$old$,
  $new$     where old.tenant_id = p_tenant_id and old.product_id = p_product_id and old.item_id = fresh.item_id and old.confirmed is null;
    insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, differs, reviews, sold, alike, seen, model)$new$),
  jsonb_build_array($old$left(f.differs, 40), f.reviews, f.sold,
$old$, $new$left(f.differs, 40), f.reviews, f.sold, f.alike,
$new$),
  jsonb_build_array($old$reviews integer, sold integer, seen text)$old$, $new$reviews integer, sold integer, seen text, alike numeric)$new$),
  jsonb_build_array($old$      raise warning 'customer_quote_ali tenant=% error=%', p_tenant_id, sqlerrm;
    end;$old$, $new$      raise warning 'customer_quote_ali tenant=% error=%', p_tenant_id, sqlerrm;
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
    end;$new$)));

-- 7. Lo que se compra en una confirmada entra con su producto, como cualquiera que ya se ingresó una vez.
select pg_temp.patch_function('public.aliexpress_line_parts_internal(uuid,text,text)', jsonb_build_array(
  jsonb_build_array($old$     where known.state = 'active';
  end if;$old$, $new$     where known.state = 'active';
  end if;

  if v_parts is null then
    select jsonb_build_array(jsonb_build_object('product', min(find.product_id::text)::uuid, 'units', min(find.units), 'share', 1))
      into v_parts
      from public.aliexpress_finds find
     where find.tenant_id = p_tenant_id and find.item_id = public.stock_cart_item_internal(p_item_id) and find.sku_id = p_sku_id and find.confirmed
    having count(*) = 1;
  end if;$new$)));

-- 8. El asistente lo cuenta igual que el carro.
select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text,text,integer)', jsonb_build_array(
  jsonb_build_array($old$               'Lo mismo está en otra publicación de AliExpress'$old$,
  $new$               case when r.buy #> '{ali,other,counts}' = 'true'::jsonb
                    then 'No quedó en qué publicación se compró antes. La búsqueda encontró la misma y falta confirmarla en el carro: la publicación'
                    else 'Lo mismo está en otra publicación de AliExpress' end$new$),
  jsonb_build_array($old$|| ' menos', '') || '. Se abre desde el carro de AliExpress' end,$old$, $new$|| ' menos', '') || '. Se abre desde el carro de AliExpress' end,
             case when r.units > 0 and r.buy #>> '{ali,maybe,item_id}' is not null then
               'Hay una publicación de AliExpress que puede ser la misma, sin confirmar (falta saber: ' || (r.buy #>> '{ali,maybe,doubt}') || '): '
               || (r.buy #>> '{ali,maybe,packs}') || ' de ' || (r.buy #>> '{ali,maybe,units}') || ' por '
               || ((r.buy #>> '{ali,maybe,packs}')::numeric * (r.buy #>> '{ali,maybe,pack_cost}')::numeric + (r.buy #>> '{ali,maybe,shipping_cost}')::numeric)
               || ' en total con envío. Se mira y se confirma en el carro de AliExpress' end,$new$)));

-- Las reglas con que se juzga cambiaron: todo se busca de nuevo, una vez.
delete from public.aliexpress_searches;

revoke all on function public.aliexpress_finds_count_internal(uuid), public.aliexpress_find_decide_v1(uuid, text, text, boolean) from public, anon, authenticated, service_role;
grant execute on function public.aliexpress_find_decide_v1(uuid, text, text, boolean) to authenticated;

commit;
