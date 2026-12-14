-- El costo de lo que se vende a pedido sigue al del proveedor (2026-12-14).
--
-- Un producto que se vende a pedido guarda en `products.cost` lo que costaba
-- el día que se publicó. El archivo del proveedor llega cada 30 minutos con el
-- precio de hoy, pero nadie lo llevaba a la ficha. Medido ese día: de 169
-- productos a pedido, 97 tenían el costo atrasado (28 hoy cuestan más y 69
-- menos) y dos se vendían bajo el costo desde el 9 de diciembre, cuando al
-- proveedor se le acabó la oferta: un motor a $31.990 que costaba $41.033 con
-- IVA y unas pastillas a $24.990 que costaban $27.352. Nadie alcanzó a
-- comprarlos.
--
-- La regla que no deja vender bajo el costo ya existía
-- (`catalog_product_web_block_v1`, `below_cost`: lista, ficha y checkout), pero
-- comparaba el precio con un costo viejo. Con el costo al día vuelve a servir:
-- el producto sale de la venta y aparece en «Catálogo web» › por resolver, con
-- su arreglo. El borrador de pedido al proveedor y la cotización, que copian
-- `products.cost`, también quedan con el de hoy.
--
-- Sólo toca lo que nunca ha entrado a la bodega: un producto con tarjeta de
-- costo (`product_cost_ledger`) tiene su promedio ponderado, y ése lo escribe
-- únicamente la tarjeta (20261212000000).

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Deja el costo de hoy en cada producto a pedido del proveedor de la lectura.
-- El costo es el menor entre el precio de lista con el descuento de la cuenta y
-- la oferta real (la que está bajo el precio de antes): el archivo marca como
-- oferta casi todas las filas. Escribe sólo lo que cambió.
create or replace function private.on_order_cost_follows_feed_v1(p_feed_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_changed integer := 0;
begin
  with today as materialized (
    select p.id, p.tenant_id, today_cost.value as cost
      from public.supplier_catalog_feeds feed
      join public.product_on_order_terms terms
        on terms.tenant_id = feed.tenant_id
       and terms.supplier_id = feed.supplier_id
       and terms.is_active
      join public.products p
        on p.id = terms.product_id
       and p.tenant_id = terms.tenant_id
      cross join lateral (
        -- El mismo cruce con que se vende (product_on_order_offer_internal_v1):
        -- por el código del proveedor y, si no, por un código de barras.
        select item.price_net, item.price_before_net, item.price_offer_net
          from public.supplier_catalog_feed_items item
         where item.tenant_id = feed.tenant_id
           and item.feed_id = feed.id
           and item.is_listed
           and (
             item.supplier_sku = p.supplier_code
             or (
               item.barcode in (p.barcode, p.supplier_code, p.sku)
               and item.barcode not in ('', '0')
             )
           )
         order by (item.supplier_sku = p.supplier_code) desc nulls last,
                  item.stock desc
         limit 1
      ) item
      cross join lateral (
        select round(least(
          item.price_net
            * (1 - coalesce(feed.account_discount_percent, 0) / 100.0),
          case
            when item.price_offer_net > 0
             and item.price_offer_net
                 < coalesce(nullif(item.price_before_net, 0), item.price_net)
              then item.price_offer_net
          end
        )) as value
      ) today_cost
     where feed.id = p_feed_id
       and item.price_net > 0
       and today_cost.value > 0
       and p.cost is distinct from today_cost.value
       and coalesce(p.stock_quantity, p.inventory_qty, 0) <= 0
       and not exists (
         select 1
           from public.product_cost_ledger ledger
          where ledger.tenant_id = p.tenant_id
            and ledger.root_product_id = coalesce(p.merged_into_product_id, p.id)
       )
  )
  update public.products p
     set cost = today.cost
    from today
   where p.id = today.id
     and p.tenant_id = today.tenant_id;
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$$;

revoke all on function private.on_order_cost_follows_feed_v1(uuid)
  from public, anon, authenticated, service_role;

comment on function private.on_order_cost_follows_feed_v1(uuid) is
  'Deja en products.cost lo que el proveedor cobra hoy por cada producto a pedido sin tarjeta de costo ni stock (20261214100000). La llama finish_supplier_catalog_feed_run_v1 al cerrar una lectura completa; sin grant.';

-- Igual que en 20261119183500, más el costo de lo a pedido al cerrar.
create or replace function public.finish_supplier_catalog_feed_run_v1(
  p_run_id uuid,
  p_skus text[],
  p_stats jsonb default '{}'::jsonb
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
  v_row_count integer;
  v_seen integer;
  v_listed integer;
  v_delisted integer := 0;
  v_in_stock integer;
  v_http integer := nullif(p_stats->>'http_status', '')::integer;
  v_bytes bigint := nullif(p_stats->>'bytes', '')::bigint;
  v_duration integer := nullif(p_stats->>'duration_ms', '')::integer;
begin
  if v_role <> 'service_role' then
    raise exception 'Supplier catalog feed runs require service role'
      using errcode = '42501';
  end if;

  select run.feed_id, run.tenant_id, run.row_count
  into v_feed_id, v_tenant_id, v_row_count
  from public.supplier_catalog_feed_runs run
  where run.id = p_run_id
    and run.status = 'running'
    and run.lease_until > v_now
  for update of run;
  if not found then
    raise exception 'Supplier catalog feed run is not open'
      using errcode = '55000';
  end if;

  select count(distinct seen.sku) into v_seen
  from unnest(coalesce(p_skus, '{}'::text[])) as seen(sku)
  where nullif(btrim(seen.sku), '') is not null;
  if v_seen <> v_row_count then
    raise exception 'Supplier catalog feed run closed with % codes after storing %',
      v_seen, v_row_count
      using errcode = '22023';
  end if;

  select count(*) into v_listed
  from public.supplier_catalog_feed_items item
  where item.feed_id = v_feed_id
    and item.tenant_id = v_tenant_id
    and item.is_listed;

  -- A file with nothing, or with less than half of what was listed before
  -- this reading, is a broken answer and not the catalogue shrinking: it
  -- delists nothing and the feed does not get fresher.
  if v_seen = 0 or (v_listed >= 200 and v_seen * 2 < v_listed) then
    update public.supplier_catalog_feed_runs run
    set status = 'suspect',
        error_code = 'too_few_rows',
        http_status = v_http,
        bytes = v_bytes,
        duration_ms = v_duration,
        finished_at = v_now
    where run.id = p_run_id;
    update public.supplier_catalog_feeds feed
    set consecutive_failures = feed.consecutive_failures + 1,
        last_status = 'suspect',
        last_run_id = p_run_id,
        updated_at = v_now
    where feed.id = v_feed_id
      and feed.tenant_id = v_tenant_id;
    return jsonb_build_object('status', 'suspect', 'rows', v_seen, 'listed', v_listed);
  end if;

  update public.supplier_catalog_feed_items item
  set is_listed = false,
      delisted_at = v_now
  where item.feed_id = v_feed_id
    and item.tenant_id = v_tenant_id
    and item.is_listed
    and not exists (
      select 1
      from unnest(p_skus) as seen(sku)
      where btrim(seen.sku) = item.supplier_sku
    );
  get diagnostics v_delisted = row_count;

  select count(*), count(*) filter (where item.stock > 0)
  into v_listed, v_in_stock
  from public.supplier_catalog_feed_items item
  where item.feed_id = v_feed_id
    and item.tenant_id = v_tenant_id
    and item.is_listed;

  update public.supplier_catalog_feed_runs run
  set status = 'ok',
      delisted_count = v_delisted,
      http_status = v_http,
      bytes = v_bytes,
      duration_ms = v_duration,
      finished_at = v_now
  where run.id = p_run_id;
  update public.supplier_catalog_feeds feed
  set last_ok_at = v_now,
      last_status = 'ok',
      last_run_id = p_run_id,
      listed_count = v_listed,
      in_stock_count = v_in_stock,
      consecutive_failures = 0,
      updated_at = v_now
  where feed.id = v_feed_id
    and feed.tenant_id = v_tenant_id;

  -- Lo que se vende a pedido y nunca ha entrado a la bodega cuesta lo que el
  -- proveedor cobra hoy (20261214100000). Si ese paso falla, la lectura queda
  -- cerrada igual: el stock de los demás no espera por un costo.
  begin
    perform private.on_order_cost_follows_feed_v1(v_feed_id);
  exception when others then
    raise warning 'on-order cost did not follow the feed: %', sqlerrm;
  end;

  return jsonb_build_object(
    'status', 'ok',
    'rows', v_seen,
    'listed', v_listed,
    'in_stock', v_in_stock,
    'delisted', v_delisted
  );
end;
$$;

revoke all on function public.finish_supplier_catalog_feed_run_v1(uuid, text[], jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.finish_supplier_catalog_feed_run_v1(uuid, text[], jsonb)
  to service_role;

-- Los atrasados de hoy, con la última lectura completa.
select private.on_order_cost_follows_feed_v1(feed.id)
  from public.supplier_catalog_feeds feed
 where feed.enabled
   and feed.last_ok_at is not null;

commit;
