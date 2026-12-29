-- El pedido que ya sale ofrece lo que se acabó y ese proveedor también vende.
--
-- Cada cosa que falta va en el pedido de su proveedor de siempre. Si a ése le toca en un mes y mañana sale un
-- pedido a otro que también la vende, nadie lo dice: el estante sigue vacío y el flete se paga igual. Un pedido
-- aparte por una cosa casi nunca conviene; sumarla al que ya sale, sí.
--
-- `stock_order_offers_internal` mira cada pedido armado y, de lo que falta por otro lado, propone lo que:
--   - llegaría al menos tres días antes que por el proveedor de siempre: cuándo sale el pedido de cada uno
--     (`stock_supplier_turns_internal`) más lo que demora;
--   - en esos días se alcanzaría a vender, con la misma curva que dice cuánto pedir. Lo agotado va primero;
--   - deja más de lo que cuesta de más. Si es más caro que el de siempre, sólo las unidades que lo valen.
-- De lo que ese proveedor tiene para lo mismo elige lo de igual o mejor nota, después lo de precio conocido y
-- después lo que más se ha vendido. Con peor nota que la de siempre van sólo las que pueden hacer falta en la
-- espera; lo que no cumple (menos de 3) no va, y lo peor que además cuesta más, sólo si no queda ninguna.
-- El precio es el que mostrará el carro: el de su última compra, de hasta 400 días, o el de la ficha si nunca se le
-- ha comprado, sin fecha porque hay que confirmarlo. Al que manda su archivo se le mira si le queda.
--
-- No cambia ningún pedido: el equipo lo suma con un toque y la línea pasa de un proveedor al otro. Si la saca,
-- `stock_cart_release_v1` borra esa decisión y la necesidad vuelve a lo que propone la lista, a su proveedor.
-- `company_settings.stock_order_offers_mode` = off lo apaga.
--
-- Probado simulando día por día los pedidos con las ventas reales, cada política con su propio stock: con casi la
-- misma plata se pierden menos ventas, el estante pasa menos días vacío y salen menos pedidos.
--
-- Contrato: docs/architecture/hoy-stock-y-precios.md «El pedido lleva lo que se acabó».
-- Prueba: supabase/tests/an_order_carries_what_ran_out.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231201000_an_order_carries_what_ran_out.sql

begin;

set local lock_timeout = '3s';

create function public.stock_order_offers_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns table(supplier_id uuid, place integer, due boolean, need_key text, label text, state text, have integer, units integer, sooner integer,
              usual_supplier text, usual_cost numeric, usual_grade numeric, cost_on date, kept numeric, worth numeric, buy jsonb, brand jsonb, grade jsonb)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with needs as materialized (
    select n.* from public.stock_needs_now_internal(p_tenant_id) n
  ), shop as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), goes as materialized (
    -- Cuándo sale el pedido de cada proveedor y cuánto demora. Al que no le toca, desde que se cumple su plazo y
    -- se junta la mitad de lo que se le suele comprar.
    select t.supplier_id, t.supplier, t.due, coalesce(chosen.lead_days, rhythm.lead_days, 7) as lead_days,
           case when t.due then shop.today
                when t.waits then greatest((t.sale ->> 'starts_on')::date, shop.today)
                else greatest(coalesce(t.last_on + t.every_days, shop.today + 14),
                              shop.today + coalesce(ceil(greatest(t.usual * 0.5 - coalesce(t.payable, t.net * 1.19), 0) * t.every_days
                                                         / nullif(t.usual, 0))::integer, 14)) end as leaves_on
      from public.stock_supplier_turns_internal(p_tenant_id, p_now, (select coalesce(jsonb_agg(to_jsonb(needs)), '[]'::jsonb) from needs)) t
     cross join shop
      left join public.stock_supplier_cycles chosen on chosen.tenant_id = p_tenant_id and chosen.supplier_id = t.supplier_id
      left join public.stock_supplier_rhythm_internal(p_tenant_id) rhythm on rhythm.supplier_id = t.supplier_id
  ), wanted as materialized (
    -- Lo que falta y nadie ha decidido todavía. Un insumo no se compara: no se sabe cuánto trae cada caja.
    select n.need_key, n.label, n.state, n.have, n.have + n.on_site + n.coming as pos, n.suggest,
           (n.buy ->> 'supplier_id')::uuid as usual_id, nullif((n.buy ->> 'cost')::numeric, 0) as usual_cost, (n.buy ->> 'product_id')::uuid as usual_product,
           need.weekly_mean as mean, need.weekly_variance as variance
      from needs n
      join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = n.need_key
     where n.suggest > 0 and not n.by_eye and n.rhythm <> 'order' and need.weekly_mean > 0
       and not exists (select 1 from public.stock_cart_open_internal(p_tenant_id) line where line.need_key = n.need_key)
  ), sellers as (
    select w.need_key, goes.supplier_id, goes.supplier, goes.due, goes.lead_days, member.sold_year, product.id as product_id, product.name, product.sku, product.price,
           coalesce(nullif(product.image_url_optimized, ''), product.image_url) as image_url,
           coalesce(product.stock_quantity, product.inventory_qty, 0) as stock,
           coalesce(member.bought_cost, product.cost) as cost, member.bought_on as cost_on,
           jsonb_strip_nulls(jsonb_build_object('id', brand.id, 'name', brand.name, 'logo', nullif(btrim(brand.logo_url), ''))) as brand,
           coalesce(own.grade, shared.grade) as note, coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared)) as grade
      from wanted w
     cross join shop
      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.need_key = w.need_key
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
      join goes on goes.supplier_id = coalesce(member.supplier_id, product.supplier_id) and goes.supplier_id <> w.usual_id
      -- A AliExpress no: desde su carro sólo se puede comprar una publicación ya leída.
      join public.suppliers supplier on supplier.id = goes.supplier_id and supplier.tenant_id = p_tenant_id and supplier.is_active
       and not public.stock_cart_ali_internal(supplier.website, supplier.name)
      left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
      left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
      left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id
        and shared.kind = split_part(w.need_key, ':', 1)
      -- El proveedor que manda su archivo dice si hoy lo tiene.
      left join lateral (
        select item.stock
          from public.supplier_catalog_feeds feed
          join public.supplier_catalog_feed_items item on item.tenant_id = feed.tenant_id and item.feed_id = feed.id
         where feed.tenant_id = p_tenant_id and feed.supplier_id = goes.supplier_id and feed.enabled and item.is_listed
           and (item.supplier_sku = nullif(btrim(product.supplier_code), '')
                or (item.barcode not in ('', '0') and item.barcode in (btrim(product.barcode), btrim(product.supplier_code), btrim(product.sku))))
         order by item.supplier_sku = nullif(btrim(product.supplier_code), '') desc nulls last limit 1) theirs on true
     where coalesce(theirs.stock, 1) > 0
       and (member.bought_on is null or member.bought_on > shop.today - 400)
       and not exists (select 1 from public.stock_need_asks said
                        where said.tenant_id = p_tenant_id and said.product_id = product.id and said.supplier_id = goes.supplier_id
                          and said.offered < said.quantity and said.answered_at > p_now - interval '21 days')
  ), usual as (
    select w.need_key, coalesce(own.grade, shared.grade) as note
      from wanted w
      join public.products product on product.id = w.usual_product and product.tenant_id = p_tenant_id
      left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
      left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id
        and shared.kind = split_part(w.need_key, ':', 1)
  ), waits as (
    -- Lo que se deja de vender entre que llegaría con este pedido y que llega con el de siempre.
    select pair.need_key, pair.supplier_id, always.supplier as usual_supplier, gap.days as sooner,
           public.stock_demand_tails_internal((w.mean * gap.days / 7)::float8, (w.variance * gap.days / 7)::float8,
             greatest(floor(w.pos - w.mean * pair.lead_days / 7), 0)::integer, 60) as tails
      from (select distinct s.need_key, s.supplier_id, s.lead_days from sellers s) pair
     cross join shop
      join wanted w on w.need_key = pair.need_key
      join goes always on always.supplier_id = w.usual_id
     cross join lateral (select always.leaves_on + always.lead_days - shop.today - pair.lead_days as days) gap
     where gap.days >= 3
  ), sized as (
    -- Cuántas: todas las que faltan si es tan buena y no cuesta más. Más cara, las que pagan la diferencia. Peor, las
    -- que tienen al menos una posibilidad en cuatro de hacer falta en la espera.
    select s.*, w.label, w.state, w.have, w.usual_cost, waits.usual_supplier, waits.sooner, waits.tails, worth.margin, worth.dearer,
           usual.note as usual_note, (s.note >= usual.note) is true as as_good,
           case when worth.dearer = 0 and not worth.worse then w.suggest
                else least(w.suggest, (select count(*) from unnest(waits.tails) t(p)
                                        where t.p * worth.margin >= worth.dearer and (t.p >= 0.25 or not worth.worse)))::integer end as units
      from sellers s
      join waits on waits.need_key = s.need_key and waits.supplier_id = s.supplier_id
      join wanted w on w.need_key = s.need_key
      left join usual on usual.need_key = s.need_key
     cross join lateral (select greatest(s.price / 1.19 - s.cost, 0) as margin, greatest(s.cost - w.usual_cost, 0) as dearer,
                                (s.note < usual.note) is true as worse) worth
     where s.cost > 0 and s.price > 0 and not (worth.worse and (s.note < 3 or (worth.dearer > 0 and w.have > 0)))
  ), valued as (
    select z.*, sold.kept, sold.kept * z.margin - z.dearer * z.units as gain
      from sized z
     cross join lateral (select coalesce(sum(t.p), 0)::numeric as kept from unnest(z.tails) with ordinality t(p, k) where t.k <= z.units) sold
     where z.units > 0
  ), best as (
    -- De lo que tiene para lo mismo: lo de igual o mejor nota, lo de precio conocido, lo que más se ha vendido.
    select distinct on (v.need_key, v.supplier_id) v.*
      from valued v
     where v.gain > 0 and v.kept >= case when v.state = 'none' then 0.15 else 0.25 end
     order by v.need_key, v.supplier_id, v.as_good desc, case when not v.as_good then v.note end desc nulls last,
              v.cost_on is not null desc, v.sold_year desc, v.cost, v.product_id
  )
  select b.supplier_id, (row_number() over (partition by b.supplier_id order by b.state = 'none' desc, b.gain desc, b.need_key))::integer, b.due,
         b.need_key, b.label, b.state, b.have, b.units, b.sooner, b.usual_supplier, b.usual_cost, b.usual_note, b.cost_on, round(b.kept, 2), round(b.gain),
         jsonb_strip_nulls(jsonb_build_object('product_id', b.product_id, 'name', b.name, 'sku', b.sku, 'image_url', b.image_url, 'stock', b.stock,
           'price', b.price, 'cost', b.cost, 'bought_on', b.cost_on, 'supplier_id', b.supplier_id, 'supplier', b.supplier)),
         nullif(b.brand, '{}'::jsonb), b.grade
    from best b
$$;
revoke all on function public.stock_order_offers_internal(uuid, timestamptz) from public, anon, authenticated, service_role;

create function public.stock_order_offers_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  t uuid := public.stock_team_tenant_internal();
begin
  if coalesce((select s.value from public.company_settings s where s.tenant_id = t and s.key = 'stock_order_offers_mode'), 'on') = 'off' then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'key', o.need_key, 'supplier_id', o.supplier_id, 'due', nullif(o.due, false), 'units', o.units, 'sooner', o.sooner, 'usual_supplier', o.usual_supplier,
             'usual_cost', o.usual_cost, 'usual_grade', o.usual_grade, 'cost_on', o.cost_on, 'buy', o.buy, 'brand', o.brand, 'grade', o.grade))
             order by o.supplier_id, o.place)
      from public.stock_order_offers_internal(t) o), '[]'::jsonb);
end;
$$;
revoke all on function public.stock_order_offers_v1() from public, anon, service_role;
grant execute on function public.stock_order_offers_v1() to authenticated;

-- Sacar de un pedido lo que era de otro proveedor no es decidir que no se pide: es dejar de decidir. Guardar ahí un cero
-- lo borraba de todos los pedidos por tres semanas; volver a guardarlo en el de siempre congelaba la cantidad de hoy.
create function public.stock_cart_release_v1(p_need_key text, p_revision integer)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  t uuid := public.stock_team_tenant_internal();
  prior public.stock_cart_lines;
  seen jsonb;
begin
  if nullif(p_need_key, '') is null or p_revision is null then
    raise exception 'stock_cart_invalid' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('stock-cart:' || t, 0));
  select c.* into prior from public.stock_cart_lines c
   where c.tenant_id = t and c.line_key = 'need:' || p_need_key and not c.superseded for update;
  if not found then
    return jsonb_build_object('ok', true);
  end if;
  select r.data into seen from public.stock_cart_rows_internal(t) r where r.id = prior.id;
  if (seen ->> 'revision')::integer is distinct from p_revision then
    return jsonb_strip_nulls(jsonb_build_object('ok', false, 'line', seen));
  end if;
  update public.stock_need_asks a set cancelled_at = clock_timestamp()
   where a.tenant_id = t and a.id = prior.ask_id and a.cancelled_at is null and a.conversation_id is not null;
  update public.stock_cart_lines c set superseded = true, actor_id = auth.uid(), updated_at = clock_timestamp()
   where c.tenant_id = t and c.id = prior.id;
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.stock_cart_release_v1(text, integer) from public, anon, service_role;
grant execute on function public.stock_cart_release_v1(text, integer) to authenticated;

commit;
