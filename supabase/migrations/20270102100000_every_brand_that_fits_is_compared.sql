-- Se compara cada marca que calza, no sólo la que siempre se compra.
--
-- Hasta aquí, de cada cosa que falta se buscaba en AliExpress la misma: su marca y su modelo. El 2027-01-01 eso había
-- descartado 44 publicaciones sólo por la marca, 21 de ellas con más de cien reseñas. El dueño pidió elegir por lo que la
-- pieza tiene que cumplir («pastillas compatibles B01», «neumático 26 de gama media») y que eso se aprenda.
--
-- Cada concepto tiene su ficha de compra: cómo se busca, qué tiene que cumplir, con qué códigos se prueba y qué se
-- evita. La escribe Claude una vez, con la ficha técnica y la guía de calces; lo que dice el equipo queda como lección y
-- manda. Compite toda marca que calza, por lo que cuesta cada unidad que se alcanza a vender más lo que pesan la tienda y
-- la calidad. Sola entra la marca que el taller ya vende en ese concepto: una nueva la acepta una persona, una vez.
--
-- `purchase_concepts_mode` en los ajustes del taller: 'shadow' busca y guarda sin tocar el carro, 'on' lo usa, otro valor
-- lo apaga. `purchase_concepts_daily_usd` es su tope del día en Claude.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Lo que una publicación dice de quien la vende.
alter table public.aliexpress_quotes
  add column reviews integer,
  add column choice boolean,
  add column described numeric,
  add column ships numeric;
comment on column public.aliexpress_quotes.described is 'Nota de la tienda en «producto como se describe», de 1 a 5.';
comment on column public.aliexpress_quotes.ships is 'Nota de la tienda en velocidad de envío, de 1 a 5.';

create table public.purchase_cards (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  need_key text not null,
  words text[] not null default '{}',
  must jsonb not null default '[]'::jsonb,
  proof text[] not null default '{}',
  avoid jsonb not null default '[]'::jsonb,
  model text,
  written_at timestamptz,
  looked_at timestamptz,
  looked integer not null default 0,
  error text,
  constraint purchase_cards_pkey primary key (tenant_id, need_key)
);
comment on table public.purchase_cards is
  'La ficha de compra de cada concepto de stock_needs: con qué palabras se busca, qué tiene que cumplir, qué códigos lo prueban y qué se evita.';

create table public.purchase_options (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  need_key text not null,
  item_id text not null,
  sku_id text not null,
  fits text not null,
  why text,
  units integer not null default 1,
  brand text,
  product_id uuid,
  grade numeric(2, 1),
  grade_why text,
  material text,
  proof text,
  reviews integer,
  sold integer,
  seen text not null,
  model text,
  judged_at timestamptz not null default clock_timestamp(),
  constraint purchase_options_pkey primary key (tenant_id, need_key, item_id, sku_id),
  constraint purchase_options_fits check (fits in ('yes', 'doubt', 'no')),
  constraint purchase_options_units check (units between 1 and 10000)
);
comment on table public.purchase_options is
  'Publicaciones de AliExpress de cualquier marca, juzgadas contra la ficha de compra de un concepto. Sin variante (sku_id vacío) es la publicación entera, mirada y descartada. El precio va en aliexpress_quotes.';
comment on column public.purchase_options.product_id is
  'El producto del taller que es éste mismo: marca, modelo y material. Nulo si el taller no lo tiene.';
create index purchase_options_listing on public.purchase_options (tenant_id, item_id, sku_id);

create table public.purchase_lessons (
  id uuid not null default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  need_key text,
  rule text not null,
  target text,
  value numeric,
  says text not null,
  source text not null default 'team',
  basis jsonb not null default '{}'::jsonb,
  actor uuid,
  created_at timestamptz not null default clock_timestamp(),
  retired_at timestamptz,
  retired_by uuid,
  constraint purchase_lessons_pkey primary key (id),
  constraint purchase_lessons_rule check (rule in ('brand_yes', 'brand_no', 'listing_no', 'store_no', 'grade_min', 'says')),
  constraint purchase_lessons_says check (length(btrim(says)) between 1 and 300),
  constraint purchase_lessons_source check (source in ('team', 'claude', 'result')),
  constraint purchase_lessons_target check (rule in ('grade_min', 'says') or nullif(btrim(target), '') is not null)
);
comment on table public.purchase_lessons is
  'Lo aprendido al comprar: qué marca se acepta o no en un concepto, qué publicación o tienda no se usa, qué nota mínima se pide. Sin concepto vale para todos. Una retirada se conserva.';
create unique index purchase_lessons_live on public.purchase_lessons (tenant_id, coalesce(need_key, ''), rule, coalesce(target, ''))
  where retired_at is null and rule <> 'says';

alter table public.purchase_cards enable row level security;
alter table public.purchase_options enable row level security;
alter table public.purchase_lessons enable row level security;
revoke all on public.purchase_cards, public.purchase_options, public.purchase_lessons from public, anon, authenticated;
grant all on public.purchase_cards, public.purchase_options, public.purchase_lessons to service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  seen text := $a$'aliexpress_reads'$a$;
  kept text := $a$'part_grades'$a$;
begin
  if cardinality(string_to_array(source, seen)) <> 2 or cardinality(string_to_array(source, kept)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(replace(source, seen, seen || $a$, 'purchase_options'$a$), kept, kept || $a$, 'purchase_cards', 'purchase_lessons'$a$);
end
$policy$;

create function public.purchase_concepts_mode_internal(p_tenant_id uuid)
returns text
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select coalesce((select setting.value from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'purchase_concepts_mode' and setting.value in ('shadow', 'on')), 'off')
$function$;

create function public.purchase_brand_key_internal(p_name text)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  select case when said.key !~ '^(none|noname|sinmarca|generic|oem|other|otr[oa]s?|na|null|unbranded|aliexpress)' then nullif(said.key, '') end
    from (select regexp_replace(translate(lower(coalesce(p_name, '')), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]', '', 'g') as key) said
$function$;

-- Lo que pesa comprarle a esa publicación, como parte de su precio. Veinte reseñas de 4,6 van puestas de partida: con pocas
-- propias una nota alta todavía no dice nada. Cada pedido que llegó de esa tienda la acerca a cero. La calidad pesa contra la
-- de lo que más vende el taller: media nota menos tiene que salir un 6 % más barata.
create function public.purchase_worry_internal(p_rating numeric, p_reviews integer, p_described numeric, p_arrived bigint, p_grade numeric, p_usual_grade numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  select round((least(greatest((5 - (coalesce(p_reviews, 0) * coalesce(p_rating, 4.6) + 20 * 4.6) / (coalesce(p_reviews, 0) + 20)) * 0.3, 0.02), 0.4)
                + greatest(4.6 - coalesce(p_described, 4.6), 0) * 0.5) * 10 / (10 + coalesce(p_arrived, 0))
               + greatest(coalesce(p_usual_grade, p_grade, 3) - coalesce(p_grade, 3), 0) * 0.12
               - least(greatest(coalesce(p_grade, 3) - coalesce(p_usual_grade, p_grade, 3), 0), 1.5) * 0.05, 4)
$function$;

-- Lo que se puede comprar hoy para cada concepto, de mejor a peor.
create function public.purchase_options_internal(p_tenant_id uuid, p_need_key text default null)
returns table(need_key text, item_id text, sku_id text, units integer, product_id uuid, trusted boolean, unit_cost numeric, worry numeric, weighed numeric,
              place integer, said jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount, public.workshop_time_zone_internal(p_tenant_id) as zone
  ), rules as materialized (
    select lesson.need_key, lesson.rule, lesson.target, lesson.value
      from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and lesson.rule <> 'says'
  ), stores as materialized (
    select bought.store_id, count(*) filter (where bought.status = 'FINISH') as arrived
      from public.aliexpress_orders bought where bought.tenant_id = p_tenant_id and bought.store_id is not null group by bought.store_id
  ), ours as materialized (
    -- Las marcas que el taller vende en cada concepto, con su nota.
    select member.need_key, public.purchase_brand_key_internal(coalesce(brand.name, product.brand)) as brand_key,
           max(coalesce(own.grade, shared.grade)) as grade, sum(member.sold_year) as sold
      from public.stock_need_products member
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id and product.is_active
      left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
      left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
      left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id and shared.kind = split_part(member.need_key, ':', 1)
     where member.tenant_id = p_tenant_id and (p_need_key is null or member.need_key = p_need_key)
     group by 1, 2
  ), standard as (
    select distinct on (ours.need_key) ours.need_key, ours.grade from ours where ours.grade is not null order by ours.need_key, ours.sold desc nulls last, ours.grade desc
  ), read as (
    select o.need_key, o.item_id, o.sku_id, o.units, o.product_id, o.fits, o.why, o.brand, o.grade_why, o.material, o.proof, q.packs, q.stock, q.title, q.variant,
           q.photo_url, q.store, q.store_id, q.rating, q.choice, q.described, coalesce(q.reviews, o.reviews) as reviews, o.sold, q.free_over, q.read_at,
           (q.read_at at time zone usual.zone)::date as read_on, q.days_min, q.days_max, coalesce(known.grade, o.grade, 3) as grade, standard.grade as usual_grade,
           known.brand_key is not null or o.product_id is not null as sells, coalesce(stores.arrived, 0) as arrived,
           public.purchase_brand_key_internal(o.brand) as brand_key,
           round(q.price * tax.times) as list_cost, round(q.price * tax.times * (1 - usual.discount)) as pack_cost,
           case when q.free_over is not null then 0 else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           -- De un paquete grande cuenta lo que se alcanza a vender en cuatro meses, y lo que falta hoy.
           least(q.packs * o.units, greatest(ceil(coalesce(need.weekly_mean * 4.345, need.used_year / 12, 0) * 4), (q.packs - 1) * o.units + 1)) as useful
      from usual
     cross join public.purchase_options o
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
     cross join lateral (select case when q.price_has_tax is false then 1.19 else 1 end as times) tax
      join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = o.need_key
      left join standard on standard.need_key = o.need_key
      left join ours known on known.need_key = o.need_key and known.brand_key = public.purchase_brand_key_internal(o.brand)
      left join stores on stores.store_id = q.store_id
     where o.tenant_id = p_tenant_id and (p_need_key is null or o.need_key = p_need_key) and o.fits in ('yes', 'doubt') and o.sku_id <> ''
       and q.state = 'ok' and q.price > 0 and q.shipping is not null and q.read_at > clock_timestamp() - interval '7 days'
       and coalesce(q.currency, 'CLP') = 'CLP' and coalesce(q.stock, q.packs) >= q.packs and q.rating >= 4.5
  ), ruled as (
    select read.*, (read.pack_cost * read.packs + read.shipping_cost) / read.useful as useful_cost,
           round((read.pack_cost * read.packs + read.shipping_cost) / (read.packs * read.units), 2) as cost,
           public.purchase_worry_internal(read.rating, read.reviews, read.described, read.arrived, read.grade, read.usual_grade) as worry,
           exists (select 1 from rules where (rules.need_key is null or rules.need_key = read.need_key)
                      and (rules.rule = 'brand_no' and rules.target = read.brand_key or rules.rule = 'listing_no' and rules.target = read.item_id
                           or rules.rule = 'store_no' and rules.target = read.store_id)) as refused,
           exists (select 1 from rules where (rules.need_key is null or rules.need_key = read.need_key)
                      and rules.rule = 'brand_yes' and rules.target = coalesce(read.brand_key, 'sin marca')) as accepted,
           coalesce((select max(rules.value) from rules where rules.rule = 'grade_min' and (rules.need_key is null or rules.need_key = read.need_key)),
                    read.usual_grade - 0.5, 2.5) as least_grade
      from read
  ), weighed as (
    select ruled.*, ruled.fits = 'yes' and not ruled.refused and (ruled.sells or ruled.accepted) and ruled.grade >= ruled.least_grade as trusted,
           round(ruled.useful_cost * (1 + ruled.worry), 2) as weighed
      from ruled
  )
  select w.need_key, w.item_id, w.sku_id, w.units, w.product_id, w.trusted, w.cost, w.worry, w.weighed,
         (row_number() over (partition by w.need_key order by w.trusted desc, w.refused, w.fits desc, w.weighed, w.sold desc nulls last, w.item_id, w.sku_id))::integer,
         jsonb_strip_nulls(jsonb_build_object(
           'item_id', w.item_id, 'sku_id', w.sku_id, 'units', w.units, 'packs', w.packs, 'title', w.title, 'variant', w.variant, 'photo_url', w.photo_url,
           'store', w.store, 'rating', w.rating, 'reviews', w.reviews, 'sold', w.sold, 'stock', w.stock, 'pack_cost', w.pack_cost,
           'list_cost', nullif(w.list_cost, w.pack_cost), 'shipping_cost', w.shipping_cost, 'free_over', w.free_over, 'read_at', w.read_at,
           'arrives_from', w.read_on + w.days_min, 'arrives_to', w.read_on + w.days_max, 'unit_cost', w.cost,
           'brand', w.brand, 'grade', w.grade, 'grade_why', w.grade_why, 'material', w.material, 'proof', w.proof, 'product_id', w.product_id,
           'choice', nullif(w.choice, false), 'arrived', nullif(w.arrived, 0), 'worry', w.worry, 'doubt', case when w.fits = 'doubt' then coalesce(w.why, 'duda') end,
           'trusted', nullif(w.trusted, false), 'refused', nullif(w.refused, false)))
    from weighed w
$function$;

-- Cuántos conceptos caben en la vuelta que sigue: cada uno son unos 15 centavos de dólar.
create function public.purchase_concept_room_internal(p_tenant_id uuid)
returns integer
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select case
           when least((month.facts #>> '{workspaceCap,remainingMicrousd}')::bigint, (month.facts ->> 'remainingMicrousd')::bigint) < 5000000 then 0
           else least(ceil(greatest(day.allowed - day.spent, 0) / 150000), 3)::integer end
    from (select private.ai_credit_standing(p_tenant_id) as facts) month
   cross join (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
   cross join lateral (
     select coalesce((select setting.value::numeric from public.company_settings setting
                       where setting.tenant_id = p_tenant_id and setting.key = 'purchase_concepts_daily_usd'
                         and setting.value ~ '^[0-9]{1,4}([.][0-9]{1,4})?$'), 1.5) * 1000000 as allowed,
            (select coalesce(sum(event.cost_microusd), 0) from public.ai_usage_events event
              where event.tenant_id = p_tenant_id and event.task = 'purchase_concepts'
                and event.created_at >= date_trunc('day', clock_timestamp() at time zone zone.name) at time zone zone.name) as spent) day
$function$;

create function public.purchase_concept_list_internal(p_tenant_id uuid)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with ali as materialized (
    select s.id from public.suppliers s where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), wanted as materialized (
    select every.need_key, max(every.units)::integer as units, max(every.buy::text)::jsonb as buy
      from (select 1 where public.purchase_concepts_mode_internal(p_tenant_id) <> 'off') shown
     cross join lateral (
       select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units, n.buy
         from public.stock_needs_now_internal(p_tenant_id) n
        where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0 and (n.buy ->> 'supplier_id')::uuid in (select id from ali)
       union all
       select line.need_key, line.quantity, null::jsonb
         from public.stock_cart_open_internal(p_tenant_id) line
        where line.kind in ('need', 'listing') and line.quantity > 0 and line.need_key is not null and line.supplier_id in (select id from ali)) every
     group by every.need_key
  )
  select coalesce(jsonb_agg(concept.data order by concept.place), '[]'::jsonb)
    from (
      select row_number() over (order by card.looked_at is not null, coalesce((wanted.buy ->> 'cost')::numeric, 0) * wanted.units desc, need.need_key) as place,
             jsonb_strip_nulls(jsonb_build_object(
               'need', need.need_key, 'label', need.label, 'family', need.family, 'units', wanted.units, 'per_year', round(need.used_year, 1),
               'count', case when need.need_key ~ '^(pastillas|patines|missinglink):' then 'par'
                             when need.need_key ~ '^(patines|punos|pedales)' then 'par'
                             when coalesce((wanted.buy #>> '{ali,share}')::numeric, 1) < 1 then 'juego'
                             when need.by_eye and coalesce((wanted.buy ->> 'contents')::integer, 1) > 1 then 'caja de ' || (wanted.buy ->> 'contents')
                             else 'unidad' end,
               'facts', fit.data -> 'facts', 'differs', fit.data -> 'differs',
               'sells', (select jsonb_agg(row.data) from (
                           select jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'brand', coalesce(brand.name, product.brand),
                                    'price', product.price, 'sold_year', member.sold_year, 'grade', coalesce(own.grade, shared.grade))) as data
                             from public.stock_need_products member
                             join public.products product on product.id = member.product_id and product.tenant_id = p_tenant_id and product.is_active
                             left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                             left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
                             left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id
                               and shared.kind = split_part(need.need_key, ':', 1)
                            where member.tenant_id = p_tenant_id and member.need_key = need.need_key
                            order by member.sold_year desc nulls last, member.bought_on desc nulls last, product.name limit 10) row),
               'usual', (select jsonb_build_object('item_id', q.item_id, 'title', q.title, 'variant', q.variant)
                           from public.aliexpress_quotes q
                          where q.tenant_id = p_tenant_id and q.item_id = wanted.buy #>> '{ali,item_id}' and q.sku_id = wanted.buy #>> '{ali,sku_id}'),
               'photo', coalesce(wanted.buy #>> '{ali,photo_url}', wanted.buy ->> 'image_url'),
               'card', case when cardinality(card.words) > 0 then jsonb_build_object('words', card.words, 'must', card.must, 'proof', card.proof, 'avoid', card.avoid) end,
               'lessons', (select jsonb_agg(lesson.says order by lesson.created_at)
                             from public.purchase_lessons lesson
                            where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and (lesson.need_key is null or lesson.need_key = need.need_key)),
               'judged', (select jsonb_agg(distinct jsonb_build_object('item_id', o.item_id, 'seen', o.seen))
                            from public.purchase_options o where o.tenant_id = p_tenant_id and o.need_key = need.need_key))) as data
        from wanted
        join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = wanted.need_key
        left join public.purchase_cards card on card.tenant_id = p_tenant_id and card.need_key = need.need_key
       cross join lateral (select public.stock_need_fit_internal(p_tenant_id, need.need_key) as data) fit
       where card.looked_at is null
          or card.looked_at < clock_timestamp() - interval '7 days'
          or card.looked_at < clock_timestamp() - interval '20 hours'
             and (card.error is not null
                  or exists (select 1 from public.purchase_lessons lesson
                              where lesson.tenant_id = p_tenant_id and lesson.need_key = need.need_key
                                and greatest(lesson.created_at, lesson.retired_at) > card.looked_at))
       order by place limit 3) concept
   where concept.place <= (select public.purchase_concept_room_internal(p_tenant_id))
$function$;

create function public.save_purchase_concept(p_tenant_id uuid, p_run uuid, p_need_key text, p_card jsonb, p_looked integer, p_options jsonb, p_quotes jsonb,
                                             p_model text, p_error text)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading
    where reading.tenant_id = p_tenant_id and reading.search_run_id = p_run for update;
  if not found or not exists (select 1 from public.stock_needs need where need.tenant_id = p_tenant_id and need.need_key = p_need_key) then
    return false;
  end if;
  insert into public.purchase_cards as card (tenant_id, need_key, words, must, proof, avoid, model, written_at, looked_at, looked, error)
  select p_tenant_id, p_need_key,
         coalesce((select array_agg(left(w.value, 120)) from jsonb_array_elements_text(coalesce(p_card -> 'words', '[]'::jsonb)) w), '{}'),
         coalesce(p_card -> 'must', '[]'::jsonb),
         coalesce((select array_agg(left(w.value, 40)) from jsonb_array_elements_text(coalesce(p_card -> 'proof', '[]'::jsonb)) w), '{}'),
         coalesce(p_card -> 'avoid', '[]'::jsonb), case when p_card is not null then left(p_model, 80) end, case when p_card is not null then clock_timestamp() end,
         clock_timestamp(), coalesce(p_looked, 0), left(p_error, 120)
  on conflict (tenant_id, need_key) do update
     set words = case when p_card is null then card.words else excluded.words end, must = case when p_card is null then card.must else excluded.must end,
         proof = case when p_card is null then card.proof else excluded.proof end, avoid = case when p_card is null then card.avoid else excluded.avoid end,
         model = coalesce(excluded.model, card.model), written_at = coalesce(excluded.written_at, card.written_at),
         looked_at = excluded.looked_at, looked = excluded.looked, error = excluded.error;
  -- De una publicación que cambió vale sólo lo que se acaba de ver.
  delete from public.purchase_options old
   using jsonb_to_recordset(coalesce(p_options, '[]'::jsonb)) as fresh(item_id text)
   where old.tenant_id = p_tenant_id and old.need_key = p_need_key and old.item_id = fresh.item_id;
  insert into public.purchase_options (tenant_id, need_key, item_id, sku_id, fits, why, units, brand, product_id, grade, grade_why, material, proof, reviews, sold, seen, model)
  select p_tenant_id, p_need_key, o.item_id, coalesce(o.sku_id, ''), o.fits, left(o.why, 120), coalesce(o.units, 1), nullif(left(btrim(o.brand), 60), ''), product.id,
         least(greatest(o.grade, 1), 5), left(o.grade_why, 160), left(o.material, 60), left(o.proof, 120), o.reviews, o.sold, left(o.seen, 64), left(p_model, 80)
    from jsonb_to_recordset(coalesce(p_options, '[]'::jsonb)) as o(
      item_id text, sku_id text, fits text, why text, units integer, brand text, product_id uuid, grade numeric, grade_why text, material text, proof text,
      reviews integer, sold integer, seen text)
    left join public.stock_need_products product_of on product_of.tenant_id = p_tenant_id and product_of.need_key = p_need_key and product_of.product_id = o.product_id
    left join public.products product on product.id = product_of.product_id and product.tenant_id = p_tenant_id and product.is_active
   where o.item_id is not null and o.seen is not null and o.fits in ('yes', 'doubt', 'no')
  on conflict do nothing;
  perform public.keep_aliexpress_quotes_internal(p_tenant_id, p_quotes);
  return true;
end;
$function$;

-- La lectura de cada noche guarda también cuántas reseñas tiene, si es Choice y las notas de la tienda.
create or replace function public.keep_aliexpress_quotes_internal(p_tenant_id uuid, p_quotes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  insert into public.aliexpress_quotes as quote (
    tenant_id, item_id, sku_id, packs, state, title, variant, photo_url, store, store_id, rating, sold, currency, price, list_price,
    price_has_tax, stock, max_per_order, sku_attr, shipping, shipping_has_tax, shipping_code, shipping_name, free_over,
    days_min, days_max, properties, others, failed_at, error, reviews, choice, described, ships)
  select p_tenant_id, q.item_id, q.sku_id, q.packs, q.state, left(q.title, 500), left(q.variant, 300), left(q.photo_url, 1000),
         left(q.store, 200), left(q.store_id, 40), q.rating, left(q.sold, 40), q.currency, q.price, q.list_price,
         q.price_has_tax, q.stock, q.max_per_order, left(q.sku_attr, 500), q.shipping, q.shipping_has_tax, left(q.shipping_code, 120),
         left(q.shipping_name, 200), q.free_over, q.days_min, q.days_max, coalesce(q.properties, '{}'::jsonb), coalesce(q.others, '[]'::jsonb),
         case when q.error is not null then clock_timestamp() end, left(q.error, 120), q.reviews, q.choice, q.described, q.ships
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(
      item_id text, sku_id text, packs integer, state text, title text, variant text, photo_url text, store text, store_id text,
      rating numeric, sold text, currency text, price numeric, list_price numeric, price_has_tax boolean, stock integer,
      max_per_order integer, sku_attr text, shipping numeric, shipping_has_tax boolean, shipping_code text, shipping_name text,
      free_over numeric, days_min integer, days_max integer, properties jsonb, others jsonb, error text, reviews integer, choice boolean, described numeric,
      ships numeric)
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
         properties = excluded.properties, others = excluded.others, failed_at = excluded.failed_at, error = excluded.error,
         reviews = coalesce(excluded.reviews, quote.reviews), choice = coalesce(excluded.choice, quote.choice),
         described = coalesce(excluded.described, quote.described), ships = coalesce(excluded.ships, quote.ships);
  update public.aliexpress_quotes quote
     set failed_at = clock_timestamp(), error = left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(item_id text, sku_id text, state text, error text)
   where quote.tenant_id = p_tenant_id and quote.item_id = q.item_id and quote.sku_id = q.sku_id and q.state is null;
end;
$function$;

-- Lo que cobra hoy AliExpress por cada cosa: la de siempre o, si pesa menos, la mejor de las marcas que calzan.
create or replace function public.aliexpress_offers_internal(p_tenant_id uuid)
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
  ), options as materialized (
    select f.* from (select 1 where public.purchase_concepts_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.purchase_options_internal(p_tenant_id) f
  ), taken as materialized (
    -- Entre todas las marcas que calzan, la mejor de una que el taller vende o aceptó. Cambia la de siempre si ésa hoy no se
    -- puede comprar, o si pesa 5 % menos y se ahorran $1.000.
    select chosen.need_key, chosen.product_id, chosen.packs, chosen.units, best.item_id is not null as swapped,
           case when best.item_id is null then chosen.state else 'ok' end as state,
           case when best.item_id is null then chosen.cost else best.unit_cost end as cost,
           case when best.item_id is null then chosen.offer
                else (best.said - 'packs' - 'trusted' - 'refused') || jsonb_strip_nulls(jsonb_build_object(
                       'state', 'ok', 'paid', chosen.offer -> 'paid', 'bought_on', chosen.offer -> 'bought_on',
                       'usual', jsonb_build_object('state', chosen.state, 'item_id', chosen.offer -> 'item_id', 'sku_id', chosen.offer -> 'sku_id',
                                                   'store', chosen.offer -> 'store', 'unit_cost', chosen.cost))) end as offer
      from chosen
      left join options mine on mine.need_key = chosen.need_key and mine.item_id = chosen.offer ->> 'item_id' and mine.sku_id = chosen.offer ->> 'sku_id'
      left join options best on best.need_key = chosen.need_key and best.place = 1 and best.trusted
       and (best.item_id <> chosen.offer ->> 'item_id' or best.sku_id <> chosen.offer ->> 'sku_id')
       -- De la que no se alcanzó a leer no se sabe nada, y un juego no se parte.
       and chosen.state <> 'unread' and not chosen.offer ? 'share'
       and (chosen.state <> 'ok'
            or best.weighed <= coalesce(mine.weighed, chosen.cost * 1.05) * 0.95
               and (chosen.cost - best.unit_cost) * greatest(chosen.packs * chosen.units, (best.said ->> 'packs')::integer * best.units) >= 1000)
  ), better as materialized (
    select b.* from (select 1 where public.aliexpress_finds_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.aliexpress_better_internal(p_tenant_id) b
  ), shows as materialized (
    select public.aliexpress_finds_count_internal(p_tenant_id) as counts
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from shows cross join taken chosen
      join better on better.product_id = chosen.product_id and not chosen.swapped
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
    from taken chosen left join beaten using (need_key, product_id)
  union all
  -- Lo que se compró sin anotar su variante: su costo no cambia solo, pero se sabe dónde está y qué se pagaría.
  select member.need_key, member.product_id, null::numeric,
         case when pick.fits then jsonb_build_object('other', (best.said - 'trusted' - 'refused') || '{"counts": true}'::jsonb)
              when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join public.stock_need_products member on member.tenant_id = p_tenant_id
    left join better on better.product_id = member.product_id and (shows.counts or not better.other ? 'doubt')
    left join options best on shows.counts and best.need_key = member.need_key and best.place = 1 and best.trusted
   cross join lateral (
     select best.item_id is not null
            and (better.product_id is null or better.other ? 'doubt'
                 or best.unit_cost <= 0.95 * ((better.other ->> 'pack_cost')::numeric * (better.other ->> 'packs')::integer + (better.other ->> 'shipping_cost')::numeric)
                                      / ((better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)) as fits) pick
   where (better.product_id is not null or best.item_id is not null)
     and not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$function$;

-- Lo que calza en cada concepto se cotiza cada noche con lo demás.
create or replace function public.aliexpress_reading_list_internal(p_tenant_id uuid, p_orders_only boolean DEFAULT false)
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
            -- De las que calzan en cada concepto, de cualquier marca, las cinco que salen menos.
            select fit.item_id, fit.sku_id, fit.units, fit.wanted, 3
              from (select o.item_id, o.sku_id, o.units, w.units as wanted,
                           row_number() over (partition by o.need_key order by o.fits desc, q.price * ceil(w.units / o.units::numeric)
                                              / (ceil(w.units / o.units::numeric) * o.units) nulls last, o.item_id, o.sku_id) as place
                      from wanted w
                      join public.purchase_options o on o.tenant_id = p_tenant_id and o.need_key = w.need_key and o.fits in ('yes', 'doubt') and o.sku_id <> ''
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
                     where public.purchase_concepts_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') not in ('item_gone', 'not_shipped')) fit
             where fit.place <= 5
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

-- El mismo boleto lleva las cosas y los conceptos por buscar.
create or replace function public.redeem_aliexpress_search(p_tenant_id uuid, p_ticket text)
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
                            'things', public.aliexpress_search_list_internal(p_tenant_id),
                            'concepts', public.purchase_concept_list_internal(p_tenant_id));
end;
$function$;


create or replace function public.ask_aliexpress_search_internal(p_tenant_id uuid)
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
     or public.aliexpress_search_list_internal(p_tenant_id) = '[]'::jsonb and public.purchase_concept_list_internal(p_tenant_id) = '[]'::jsonb then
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


create or replace function public.save_aliexpress_search(p_tenant_id uuid, p_run uuid, p_product_id uuid, p_looked integer, p_finds jsonb, p_quotes jsonb, p_model text, p_error text, p_finished boolean)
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
                  where done.tenant_id = p_tenant_id and done.error is null and done.searched_at >= reading.search_asked_at)
         or exists (select 1 from public.purchase_cards card
                      join public.aliexpress_reads reading on reading.tenant_id = card.tenant_id
                     where card.tenant_id = p_tenant_id and card.error is null and card.looked_at >= reading.search_asked_at) then
        perform public.ask_aliexpress_search_internal(p_tenant_id);
      end if;
    exception when others then
      raise warning 'aliexpress_search tenant=% error=%', p_tenant_id, sqlerrm;
    end;
  end if;
  return true;
end;
$function$;

-- Qué producto llega con cada opción: el de la marca que se compró.
create or replace function public.note_aliexpress_checkout_v1(p_items jsonb)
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
    left join lateral (
      select o.product_id, public.purchase_brand_key_internal(o.brand) as brand_key
        from public.purchase_options o
       where o.tenant_id = t and o.item_id = said.item_id and o.sku_id = said.sku_id and o.fits <> 'no'
       order by o.product_id is null, o.judged_at desc limit 1) fit on true
    left join lateral (
      select public.purchase_brand_key_internal(coalesce(brand.name, own.brand)) as brand_key
        from public.products own left join public.product_brands brand on brand.id = own.brand_id
       where own.id = said.product_id and own.tenant_id = t) usual on true
    -- Si se compra otra marca que calza, entra esa y no la de siempre. Sin ficha propia, se reconoce cuando llega.
    join public.products product on product.tenant_id = t and product.is_active and product.merged_into_product_id is null
     and product.id = case when fit.brand_key is not null and fit.brand_key is distinct from usual.brand_key then fit.product_id else said.product_id end
     and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)
   where public.aliexpress_line_parts_internal(t, said.item_id, said.sku_id) is null
  on conflict (tenant_id, item_id, sku_id) do update
     set name = excluded.name, units = excluded.units, parts = excluded.parts, sure = true, model = excluded.model, read_at = excluded.read_at;
  get diagnostics v_noted = row_count;
  return v_noted;
end;
$function$;

-- La ficha de compra de un concepto, con lo que se puede elegir hoy y lo aprendido.
create function public.purchase_card_v1(p_key text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  t uuid := public.stock_team_tenant_internal();
  card jsonb;
begin
  select jsonb_build_object(
    'key', need.need_key, 'label', need.label, 'mode', public.purchase_concepts_mode_internal(t),
    'words', to_jsonb(coalesce(written.words, '{}')), 'must', coalesce(written.must, '[]'::jsonb), 'proof', to_jsonb(coalesce(written.proof, '{}')),
    'avoid', coalesce(written.avoid, '[]'::jsonb), 'looked_at', written.looked_at, 'looked', coalesce(written.looked, 0),
    'options', coalesce((select jsonb_agg(o.said || jsonb_build_object('weighed', o.weighed, 'place', o.place) order by o.place)
                           from public.purchase_options_internal(t, p_key) o where o.place <= 12), '[]'::jsonb),
    'refused', (select count(distinct o.item_id) from public.purchase_options o where o.tenant_id = t and o.need_key = p_key and o.fits = 'no'),
    'lessons', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', lesson.id, 'rule', lesson.rule, 'target', lesson.target, 'says', lesson.says,
                                            'source', lesson.source, 'on', lesson.created_at, 'everywhere', nullif(lesson.need_key is null, false),
                                            'by', nullif(btrim(person.first_name), ''))) order by lesson.created_at desc)
                           from public.purchase_lessons lesson
                           left join public.user_profiles profile on profile.user_id = lesson.actor and profile.tenant_id = t
                           left join public.employees person on person.id = profile.employee_id and person.tenant_id = t
                          where lesson.tenant_id = t and lesson.retired_at is null and (lesson.need_key = p_key or lesson.need_key is null)), '[]'::jsonb))
    into card
    from public.stock_needs need
    left join public.purchase_cards written on written.tenant_id = t and written.need_key = need.need_key
   where need.tenant_id = t and need.need_key = p_key;
  if card is null then raise exception 'stock_need_unknown' using errcode = '22023'; end if;
  return card;
end
$function$;

-- Lo que una persona dice de una opción queda como lección de ese concepto. Repetirla no la duplica, y la contraria la retira.
create function public.purchase_option_say_v1(p_key text, p_item_id text, p_sku_id text, p_rule text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  t uuid := public.stock_team_tenant_internal();
  v_option public.purchase_options;
  v_store text;
  v_store_id text;
  v_target text;
  v_says text;
begin
  if p_rule not in ('brand_yes', 'brand_no', 'listing_no', 'store_no') then
    raise exception 'purchase_lesson_invalid' using errcode = '22023';
  end if;
  select o.* into v_option from public.purchase_options o
   where o.tenant_id = t and o.need_key = p_key and o.item_id = p_item_id and o.sku_id = p_sku_id;
  if not found then raise exception 'purchase_option_unknown' using errcode = '22023'; end if;
  select q.store, q.store_id into v_store, v_store_id from public.aliexpress_quotes q
   where q.tenant_id = t and q.item_id = p_item_id and q.sku_id = p_sku_id;
  v_target := case p_rule when 'listing_no' then p_item_id when 'store_no' then v_store_id
                else coalesce(public.purchase_brand_key_internal(v_option.brand), 'sin marca') end;
  if v_target is null then raise exception 'purchase_option_unknown' using errcode = '22023'; end if;
  v_says := case p_rule when 'brand_yes' then 'Sirve ' || coalesce(v_option.brand, 'sin marca') when 'brand_no' then 'No comprar ' || coalesce(v_option.brand, 'sin marca')
              when 'store_no' then 'No comprarle a ' || coalesce(v_store, 'esa tienda') else 'No esta publicación' end;
  update public.purchase_lessons lesson set retired_at = clock_timestamp(), retired_by = auth.uid()
   where lesson.tenant_id = t and lesson.retired_at is null and lesson.need_key = p_key and lesson.target = v_target
     and lesson.rule = case p_rule when 'brand_yes' then 'brand_no' when 'brand_no' then 'brand_yes' end;
  insert into public.purchase_lessons (tenant_id, need_key, rule, target, says, actor, basis)
  values (t, p_key, p_rule, v_target, left(v_says, 300), auth.uid(), jsonb_strip_nulls(jsonb_build_object('item_id', p_item_id, 'sku_id', p_sku_id)))
  on conflict do nothing;
  return public.purchase_card_v1(p_key);
end
$function$;

create function public.purchase_lesson_retire_v1(p_id uuid, p_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  t uuid := public.stock_team_tenant_internal();
begin
  update public.purchase_lessons lesson set retired_at = clock_timestamp(), retired_by = auth.uid()
   where lesson.tenant_id = t and lesson.id = p_id and lesson.retired_at is null;
  return public.purchase_card_v1(p_key);
end
$function$;

revoke all on function public.purchase_concepts_mode_internal(uuid), public.purchase_brand_key_internal(text),
  public.purchase_worry_internal(numeric, integer, numeric, bigint, numeric, numeric), public.purchase_options_internal(uuid, text),
  public.purchase_concept_room_internal(uuid), public.purchase_concept_list_internal(uuid),
  public.save_purchase_concept(uuid, uuid, text, jsonb, integer, jsonb, jsonb, text, text),
  public.purchase_card_v1(text), public.purchase_option_say_v1(text, text, text, text), public.purchase_lesson_retire_v1(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.save_purchase_concept(uuid, uuid, text, jsonb, integer, jsonb, jsonb, text, text) to service_role;
grant execute on function public.purchase_card_v1(text), public.purchase_option_say_v1(text, text, text, text), public.purchase_lesson_retire_v1(uuid, text)
  to authenticated;

-- Parte en sombra: busca y guarda, y el carro sigue igual hasta que la app lo muestre.
insert into public.company_settings (tenant_id, key, value)
select connection.tenant_id, 'purchase_concepts_mode', 'shadow' from public.aliexpress_connections connection
on conflict do nothing;

commit;
