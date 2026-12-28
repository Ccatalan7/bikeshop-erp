-- Dos publicaciones se comparan por las mismas unidades, y el asistente también lo sabe.
--
-- La otra publicación se callaba si las dos se habían cotizado para cantidades
-- distintas: el 2026-12-28 el disco de siempre estaba leído por ocho y el otro por seis,
-- y los $2.640 de diferencia no se mostraban. Ahora se cuenta lo que se pagaría por la
-- menor de las dos.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

do $guard$
begin
  if (select count(*) from pg_proc
       where (oid = 'public.aliexpress_offers_internal(uuid)'::regprocedure and md5(prosrc) = '061f2679f978500e16d8e5519810a0af')
          or (oid = 'public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure and md5(prosrc) = '0ba17fb183e6ca70b143ad03c69f3a70')) <> 2 then
    raise exception 'Una de estas funciones cambió después de escribir esto: revisarla';
  end if;
end
$guard$;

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
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from chosen
      join better on better.product_id = chosen.product_id
     -- Las dos por las mismas unidades: pudieron cotizarse para cantidades distintas.
     cross join lateral (select least(chosen.packs * chosen.units, (better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)::numeric as units) same
     cross join lateral (select ceil(same.units / chosen.units) as usual, ceil(same.units / (better.other ->> 'units')::integer) as other) packs
     cross join lateral (
       select case when chosen.state = 'ok' then packs.usual * (chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric end as usual,
              packs.other * (better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other,
              packs.usual * coalesce(chosen.offer ->> 'list_cost', chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric as usual_list,
              packs.other * coalesce(better.other ->> 'list_cost', better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other_list) paid
     where chosen.state not in ('ok', 'unread')
        or (paid.usual - paid.other >= greatest(1500, paid.usual * 0.05) and paid.other_list < paid.usual_list)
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

do $patch$
declare
  v_source text := pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure);
  v_anchor text := '             -- Lo que decide si calza. Sin esto buscaba la medida en internet o la suponía.';
  v_other text := $other$             case when r.units > 0 and r.buy #>> '{ali,other,item_id}' is not null then
               'Lo mismo está en otra publicación de AliExpress' || coalesce(' de ' || (r.buy #>> '{ali,other,store}'), '')
               || ' (nota ' || replace(r.buy #>> '{ali,other,rating}', '.', ',') || ', ' || (r.buy #>> '{ali,other,reviews}') || ' reseñas, '
               || (r.buy #>> '{ali,other,sold}') || ' vendidos): ' || (r.buy #>> '{ali,other,packs}') || ' de ' || (r.buy #>> '{ali,other,units}') || ' por '
               || ((r.buy #>> '{ali,other,packs}')::numeric * (r.buy #>> '{ali,other,pack_cost}')::numeric + (r.buy #>> '{ali,other,shipping_cost}')::numeric)
               || ' en total con envío' || coalesce(', ' || (r.buy #>> '{ali,other,saves}') || ' menos', '') || '. Se abre desde el carro de AliExpress' end,
$other$;
begin
  if cardinality(string_to_array(v_source, v_anchor)) <> 2 then
    raise exception 'Revisar lo que lee el asistente de una compra';
  end if;
  execute replace(v_source, v_anchor, v_other || v_anchor);
end
$patch$;

commit;
