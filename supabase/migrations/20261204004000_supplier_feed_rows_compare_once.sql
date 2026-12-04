-- La lectura del catálogo del proveedor compara cada fila una sola vez
-- (2026-12-03).
--
-- Cada 30 minutos la base recibe el catálogo entero de MKR (10.852 productos,
-- en cuatro tandas de 3.000) para guardar sólo lo que cambió: casi siempre
-- menos de diez filas. Cada tanda tardaba ~4,6 s (hasta 21 s), unos 18 s de
-- base por lectura y 48 lecturas al día: cerca de un cuarto de hora diario de
-- una conexión a tope, en una máquina de 904 MB que esa misma tarde había
-- recibido el aviso «Disk IO Budget» de Supabase.
--
-- El trabajo real son ~0,17 s. El resto era cómo comparaba: `incoming` (lo
-- que llega) y `before` (lo que había) eran dos CTE, y la función las cruzaba
-- cuatro veces —lo nuevo, el stock, el precio y el contenido—. Entre dos CTE
-- no hay índice ni estadísticas, y Postgres las recorría una contra la otra:
-- cuatro bucles de 3.000 × 3.000, 36 millones de comparaciones de texto para
-- encontrar un puñado de cambios (medido con `explain analyze` en producción:
-- 6,8 s la mitad de sólo lectura, 97 % en esos cuatro bucles).
--
-- Ahora cada fila que llega se pone una vez al lado de la que la base tiene,
-- por la llave de la tabla (`joined`), y lo nuevo, el stock, el precio y el
-- contenido se leen de ahí. Guarda, cuenta y responde lo mismo que antes.

create or replace function public.apply_supplier_catalog_feed_rows_v1(
  p_run_id uuid,
  p_rows jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_now timestamptz := clock_timestamp();
  v_feed_id uuid;
  v_tenant_id uuid;
  v_supplier_id uuid;
  v_rows integer;
  v_new integer;
  v_stock integer;
  v_price integer;
  v_need jsonb;
begin
  if v_role <> 'service_role' then
    raise exception 'Supplier catalog feed runs require service role'
      using errcode = '42501';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then
    raise exception 'Supplier catalog feed rows must be an array'
      using errcode = '22023';
  end if;

  select run.feed_id, run.tenant_id, feed.supplier_id
  into v_feed_id, v_tenant_id, v_supplier_id
  from public.supplier_catalog_feed_runs run
  join public.supplier_catalog_feeds feed
    on feed.id = run.feed_id
   and feed.tenant_id = run.tenant_id
  where run.id = p_run_id
    and run.status = 'running'
    and run.lease_until > v_now
  for update of run;
  if not found then
    raise exception 'Supplier catalog feed run is not open'
      using errcode = '55000';
  end if;

  with incoming as (
    select distinct on (raw.sku)
      raw.sku,
      raw.product_code,
      raw.barcode,
      raw.stock,
      raw.price_net,
      raw.price_before_net,
      raw.price_offer_net,
      raw.suggested_retail_net,
      raw.content_hash
    from (
      select
        nullif(btrim(item.value->>0), '') as sku,
        nullif(btrim(item.value->>1), '') as product_code,
        nullif(btrim(item.value->>2), '') as barcode,
        coalesce((item.value->>3)::integer, 0) as stock,
        (item.value->>4)::numeric(14, 2) as price_net,
        (item.value->>5)::numeric(14, 2) as price_before_net,
        (item.value->>6)::numeric(14, 2) as price_offer_net,
        (item.value->>7)::numeric(14, 2) as suggested_retail_net,
        nullif(item.value->>8, '') as content_hash,
        item.ordinality as position
      from jsonb_array_elements(p_rows) with ordinality as item(value, ordinality)
      where jsonb_typeof(item.value) = 'array'
    ) raw
    where raw.sku is not null
      and length(raw.sku) <= 64
    order by raw.sku, raw.position desc
  ),
  -- Each incoming row beside the row the feed already has, read once by the
  -- table's key.
  joined as materialized (
    select
      incoming.sku,
      incoming.product_code,
      incoming.barcode,
      incoming.stock,
      incoming.price_net,
      incoming.price_before_net,
      incoming.price_offer_net,
      incoming.suggested_retail_net,
      incoming.content_hash,
      item.supplier_sku is not null as known,
      item.stock as old_stock,
      item.price_net as old_price_net,
      item.price_before_net as old_price_before_net,
      item.price_offer_net as old_price_offer_net,
      item.suggested_retail_net as old_suggested_retail_net,
      item.content_hash as old_content_hash
    from incoming
    left join public.supplier_catalog_feed_items item
      on item.feed_id = v_feed_id
     and item.tenant_id = v_tenant_id
     and item.supplier_sku = incoming.sku
  ),
  inserted as (
    insert into public.supplier_catalog_feed_items (
      tenant_id, feed_id, supplier_id, supplier_sku, product_code, barcode,
      stock, price_net, price_before_net, price_offer_net,
      suggested_retail_net, first_seen_at
    )
    select
      v_tenant_id, v_feed_id, v_supplier_id, joined.sku,
      joined.product_code, joined.barcode, joined.stock,
      joined.price_net, joined.price_before_net, joined.price_offer_net,
      joined.suggested_retail_net, v_now
    from joined
    where not joined.known
    on conflict (feed_id, supplier_sku) do nothing
    returning supplier_sku
  ),
  updated as (
    update public.supplier_catalog_feed_items item
    set product_code = incoming.product_code,
        barcode = incoming.barcode,
        stock = incoming.stock,
        price_net = incoming.price_net,
        price_before_net = incoming.price_before_net,
        price_offer_net = incoming.price_offer_net,
        suggested_retail_net = incoming.suggested_retail_net,
        is_listed = true,
        delisted_at = null,
        stock_changed_at = case
          when item.stock is distinct from incoming.stock then v_now
          else item.stock_changed_at
        end,
        price_changed_at = case
          when (item.price_net, item.price_before_net, item.price_offer_net,
                item.suggested_retail_net)
            is distinct from
               (incoming.price_net, incoming.price_before_net,
                incoming.price_offer_net, incoming.suggested_retail_net)
          then v_now
          else item.price_changed_at
        end
    from incoming
    where item.feed_id = v_feed_id
      and item.tenant_id = v_tenant_id
      and item.supplier_sku = incoming.sku
      and (item.product_code, item.barcode, item.stock, item.price_net,
           item.price_before_net, item.price_offer_net,
           item.suggested_retail_net, item.is_listed)
        is distinct from
          (incoming.product_code, incoming.barcode, incoming.stock,
           incoming.price_net, incoming.price_before_net,
           incoming.price_offer_net, incoming.suggested_retail_net, true)
    returning item.supplier_sku
  ),
  moved as (
    insert into public.supplier_catalog_feed_stock_events (
      tenant_id, feed_id, supplier_sku, observed_at, stock_before, stock_after
    )
    select
      v_tenant_id, v_feed_id, joined.sku, v_now, joined.old_stock, joined.stock
    from joined
    where joined.known
      and joined.old_stock is distinct from joined.stock
    returning 1
  )
  select
    (select count(*) from incoming),
    (select count(*) from inserted),
    (select count(*) from moved),
    (
      select count(*)
      from joined
      where joined.known
        and (joined.old_price_net, joined.old_price_before_net,
             joined.old_price_offer_net, joined.old_suggested_retail_net)
          is distinct from
            (joined.price_net, joined.price_before_net,
             joined.price_offer_net, joined.suggested_retail_net)
    ),
    (
      select coalesce(jsonb_agg(joined.sku order by joined.sku), '[]'::jsonb)
      from joined
      where joined.content_hash is not null
        and (
          not joined.known
          or joined.old_content_hash is distinct from joined.content_hash
        )
    )
  into v_rows, v_new, v_stock, v_price, v_need;

  update public.supplier_catalog_feed_runs run
  set row_count = run.row_count + v_rows,
      new_count = run.new_count + v_new,
      stock_changes = run.stock_changes + v_stock,
      price_changes = run.price_changes + v_price
  where run.id = p_run_id;

  return jsonb_build_object(
    'rows', v_rows,
    'new', v_new,
    'stock_changes', v_stock,
    'price_changes', v_price,
    'need_content', v_need
  );
end;
$$;

comment on function public.apply_supplier_catalog_feed_rows_v1(uuid, jsonb) is
  'Service only: stores stock and prices of an open reading, writing only what changed and recording each stock movement. Answers the codes whose content must be sent. Each incoming row is compared once, beside the stored one.';
