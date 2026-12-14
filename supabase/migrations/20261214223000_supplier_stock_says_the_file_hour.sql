-- «Leído hace 12 minutos» tiene que hablar del stock, no de nosotros
-- (2026-12-14).
--
-- El asistente contesta el stock de un proveedor con los minutos que tiene la
-- lectura. El segundo feed es un archivo que el proveedor reescribe cada 11
-- horas en la mediana, y a veces 26: leerlo hace 12 minutos no lo hace de hace
-- 12 minutos. Cuando el archivo dice su hora (`source_written_at`,
-- 20261214220000), esa es la hora del stock. Un feed que no la dice sigue
-- contestando con la de la lectura.

begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION private.supplier_feed_stock_v1(p_tenant_id uuid, p_tokens text[], p_supplier_ids uuid[], p_limit integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select coalesce(jsonb_agg(feed_item order by feed_item ->> 'supplierName'), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'entityId', feed.supplier_id,
      'source', 'feed',
      'supplierName', supplier.name,
      -- De cuándo es el stock: la hora en que el proveedor escribió el archivo,
      -- si la dice; si no, la de nuestra lectura (20261214223000).
      'readAt', coalesce(feed.source_written_at, feed.last_ok_at),
      'feedStatus', coalesce(feed.last_status, 'unknown'),
      'accountDiscountPercent', feed.account_discount_percent,
      'totalMatches', coalesce(matches.total, 0),
      'offers', coalesce(matches.offers, '[]'::jsonb)
    ) as feed_item
    from public.supplier_catalog_feeds feed
    join public.suppliers supplier
      on supplier.tenant_id = feed.tenant_id and supplier.id = feed.supplier_id
    cross join lateral (
      select
        count(*)::integer as total,
        jsonb_agg(
          jsonb_build_object(
            'name', left(found.name, 140),
            'brand', nullif(left(found.brand, 60), ''),
            'sku', found.supplier_sku,
            'stock', found.stock,
            'listNet', found.price_net,
            'offerNet', found.price_offer_net,
            'stockChangedAt', found.stock_changed_at
          )
          order by found.rank_in_stock desc, found.stock desc, char_length(found.name)
        ) filter (where found.position <= p_limit) as offers
      from (
        select
          item.*,
          (item.stock > 0)::integer as rank_in_stock,
          row_number() over (
            order by (item.stock > 0) desc, item.stock desc, char_length(item.name)
          ) as position
        from public.supplier_catalog_feed_items item
        where item.tenant_id = feed.tenant_id
          and item.feed_id = feed.id
          and item.is_listed
          and not exists (
            select 1 from unnest(p_tokens) token
            where not public.supplier_stock_token_in_internal_v1(
              token,
              lower(public.unaccent(
                item.name || ' ' || item.brand || ' ' || item.supplier_sku || ' ' ||
                coalesce(item.product_code, '')
              ))
            )
          )
      ) found
    ) matches
    where feed.tenant_id = p_tenant_id
      and feed.enabled
      and (p_supplier_ids is null or feed.supplier_id = any(p_supplier_ids))
  ) feeds;
$function$;

do $$
begin
  if pg_get_functiondef('private.supplier_feed_stock_v1(uuid, text[], uuid[], integer)'::regprocedure)
       not like '%coalesce(feed.source_written_at, feed.last_ok_at)%' then
    raise exception 'El asistente no recibe la hora del archivo';
  end if;
end;
$$;

commit;
