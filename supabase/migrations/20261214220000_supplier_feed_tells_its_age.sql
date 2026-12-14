-- Un segundo proveedor entregó su catálogo (2026-12-14): un archivo con una
-- fila por variante (talla, hoyos, núcleo), su precio neto, sus fotos y su
-- stock cortado en un tope de 10, o de 5 en lo que se arma por encargo.
--
-- Dos reglas de lo que se vende a pedido estaban escritas para el primero:
--
-- 1. Al proveedor se le dejan 5 unidades en todo lo de hasta $200.000. Con un
--    stock que nunca dice más de 5, una rueda armada no se podría vender nunca.
--    Cada feed puede llevar ahora su propia reserva (`reserve_units`).
-- 2. Lo fresco se medía por la hora de nuestra lectura. Este proveedor dice en
--    el archivo cuándo lo escribió, y la dirección contesta igual con uno viejo:
--    prometía cada 3 horas, y en las 37 versiones de 19 días pasaron 11 en la
--    mediana y 26 en la más larga. La lectura guarda esa hora
--    (`source_written_at`) y el feed dice cuánto se le aguanta
--    (`max_source_age_hours`).
--
-- Sin esos valores, un feed se comporta igual que antes. Además, lo que describe
-- una fila y no tiene columna (modelo, opciones, tipo, peso, plazo) queda en
-- `attributes`, para agrupar las variantes de un modelo al publicarlas.

begin;

set local lock_timeout = '5s';

alter table public.supplier_catalog_feeds
  add column reserve_units smallint
    constraint supplier_catalog_feeds_reserve_units_check
    check (reserve_units between 0 and 100),
  add column max_source_age_hours smallint
    constraint supplier_catalog_feeds_max_source_age_hours_check
    check (max_source_age_hours between 1 and 168),
  add column source_written_at timestamptz;
alter table public.supplier_catalog_feeds
  drop constraint supplier_catalog_feeds_format_check,
  add constraint supplier_catalog_feeds_format_check
    check (format in ('mkr_csv_v1', 'variants_csv_v1'));
alter table public.supplier_catalog_feed_runs
  add column source_written_at timestamptz;
alter table public.supplier_catalog_feed_items
  add column attributes jsonb
    constraint supplier_catalog_feed_items_attributes_check
    check (attributes is null or jsonb_typeof(attributes) = 'object');

comment on column public.supplier_catalog_feeds.reserve_units is
  'Unidades que se le dejan a este proveedor antes de vender a pedido. Vacío: la regla por precio de product_on_order_offer_internal_v1.';
comment on column public.supplier_catalog_feeds.max_source_age_hours is
  'Horas que se aguanta un archivo desde que el proveedor lo escribió. Vacío: el formato no dice su hora y sólo cuenta nuestra lectura.';
comment on column public.supplier_catalog_feeds.source_written_at is
  'Cuándo escribió el proveedor el archivo de la última lectura buena.';
comment on column public.supplier_catalog_feed_items.attributes is
  'Lo que describe la fila y no tiene columna: model, title, kind, options [[nombre, valor]], lead_time, weight_kg, parts.';

create or replace function public.apply_supplier_catalog_feed_content_v1(p_run_id uuid, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_now timestamptz := clock_timestamp();
  v_feed_id uuid;
  v_tenant_id uuid;
  v_count integer;
begin
  if v_role <> 'service_role' then
    raise exception 'Supplier catalog feed runs require service role'
      using errcode = '42501';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' then
    raise exception 'Supplier catalog feed content must be an array'
      using errcode = '22023';
  end if;

  select run.feed_id, run.tenant_id into v_feed_id, v_tenant_id
  from public.supplier_catalog_feed_runs run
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
      raw.sku, raw.name, raw.brand, raw.description_html, raw.photo_urls,
      raw.content_hash, raw.attributes
    from (
      select
        nullif(btrim(item.value->>0), '') as sku,
        left(coalesce(btrim(item.value->>1), ''), 400) as name,
        left(coalesce(btrim(item.value->>2), ''), 120) as brand,
        nullif(left(coalesce(item.value->>3, ''), 100000), '') as description_html,
        case
          when jsonb_typeof(item.value->4) = 'array' then array(
            select photo.url
            from jsonb_array_elements_text(item.value->4)
              with ordinality as photo(url, position)
            where photo.url ~ '^https://[^[:space:]]+$'
              and length(photo.url) <= 500
              and photo.position <= 12
            order by photo.position
          )
          else '{}'::text[]
        end as photo_urls,
        nullif(item.value->>5, '') as content_hash,
        -- Lo que describe la fila y no tiene columna propia (20261214220000).
        case
          when jsonb_typeof(item.value->6) = 'object'
           and length((item.value->6)::text) <= 8000 then item.value->6
        end as attributes,
        item.ordinality as position
      from jsonb_array_elements(p_rows) with ordinality as item(value, ordinality)
      where jsonb_typeof(item.value) = 'array'
    ) raw
    where raw.sku is not null
      and raw.content_hash is not null
    order by raw.sku, raw.position desc
  )
  update public.supplier_catalog_feed_items item
  set name = incoming.name,
      brand = incoming.brand,
      description_html = incoming.description_html,
      photo_urls = incoming.photo_urls,
      content_hash = incoming.content_hash,
      attributes = incoming.attributes,
      content_changed_at = v_now
  from incoming
  where item.feed_id = v_feed_id
    and item.tenant_id = v_tenant_id
    and item.supplier_sku = incoming.sku
    and item.content_hash is distinct from incoming.content_hash;
  get diagnostics v_count = row_count;

  update public.supplier_catalog_feed_runs run
  set content_changes = run.content_changes + v_count
  where run.id = p_run_id;
  return v_count;
end;
$function$;

create or replace function public.finish_supplier_catalog_feed_run_v1(p_run_id uuid, p_skus text[], p_stats jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  v_written_at timestamptz;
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

  -- Cuándo escribió el proveedor su archivo, en la hora del taller. La
  -- dirección contesta igual con uno viejo: la hora de nuestra lectura no dice
  -- nada de eso (20261214220000). Una hora del futuro es un reloj corrido.
  if (p_stats->>'written_at_local') ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' then
    begin
      select least(
               (p_stats->>'written_at_local')::timestamp
                 at time zone coalesce(nullif(tenant.timezone, ''), 'America/Santiago'),
               v_now)
        into v_written_at
        from public.tenants tenant
       where tenant.id = v_tenant_id;
    exception when others then
      v_written_at := null;
    end;
  end if;

  update public.supplier_catalog_feed_runs run
  set status = 'ok',
      source_written_at = v_written_at,
      delisted_count = v_delisted,
      http_status = v_http,
      bytes = v_bytes,
      duration_ms = v_duration,
      finished_at = v_now
  where run.id = p_run_id;
  update public.supplier_catalog_feeds feed
  set last_ok_at = v_now,
      source_written_at = v_written_at,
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
$function$;

create or replace function public.product_on_order_offer_internal_v1(p_tenant_id uuid, p_product_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS TABLE(product_id uuid, supplier_id uuid, lead_days_min smallint, lead_days_max smallint, max_quantity integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with terms as (
    select t.product_id,
           t.supplier_id,
           t.lead_days_min,
           t.lead_days_max,
           coalesce(p.website_price, p.price, 0) as price,
           nullif(btrim(coalesce(p.supplier_code, '')), '') as supplier_code,
           array_remove(array[
             nullif(btrim(coalesce(p.barcode, '')), ''),
             nullif(btrim(coalesce(p.supplier_code, '')), ''),
             nullif(btrim(coalesce(p.sku, '')), '')
           ], null) as codes
      from public.product_on_order_terms t
      join public.products p
        on p.id = t.product_id
       and p.tenant_id = t.tenant_id
     where t.tenant_id = p_tenant_id
       and t.is_active
       and t.supplier_id is not null
       and (p_product_ids is null or t.product_id = any (p_product_ids))
  ), sized as (
    select terms.*,
           feed.id as feed_id,
           feed.last_ok_at,
           feed.max_source_age_hours,
           feed.source_written_at,
           item.stock as supplier_stock,
           coalesce(pending.quantity, 0) as pending,
           case
             when terms.price <= 50000 then 5
             when terms.price <= 200000 then 3
             else 2
           end as per_order,
           -- Lo que se le deja al proveedor (20261124230000): 5 en lo de hasta
           -- $200.000, que otros talleres le compran todos los días; 1 en lo
           -- caro (horquillas, ruedas), que el distribuidor tiene de a 1 a 8
           -- y se vende de a una.
           -- Un proveedor que corta su stock en un tope («10 o más») lleva su
           -- propia reserva: 5 de 10 no es la mitad de lo que tiene
           -- (20261214220000).
           coalesce(
             feed.reserve_units,
             case
               when terms.price <= 200000 then 5
               else 1
             end
           )::integer as reserve
      from terms
      left join lateral (
        select f.id, f.last_ok_at, f.reserve_units, f.max_source_age_hours,
               f.source_written_at
          from public.supplier_catalog_feeds f
         where f.tenant_id = p_tenant_id
           and f.supplier_id = terms.supplier_id
           and f.enabled
         order by f.last_ok_at desc nulls last
         limit 1
      ) feed on true
      left join lateral (
        -- El producto en la lectura del proveedor: por su código del
        -- proveedor y, si no, por un código de barras (los del local llevan
        -- el código de barras en el SKU o en el código del proveedor).
        select fi.stock
          from public.supplier_catalog_feed_items fi
         where fi.tenant_id = p_tenant_id
           and fi.supplier_id = terms.supplier_id
           and fi.feed_id = feed.id
           and fi.is_listed
           and (
             fi.supplier_sku = terms.supplier_code
             or (fi.barcode = any (terms.codes) and fi.barcode not in ('', '0'))
           )
         order by (fi.supplier_sku = terms.supplier_code) desc nulls last,
                  fi.stock desc
         limit 1
      ) item on feed.id is not null
      left join lateral (
        -- Lo vendido que todavía no llega: la lectura del proveedor recién lo
        -- descuenta cuando se le compra. Mientras el pedido al proveedor no
        -- sale cuenta siempre; enviado, 2 días más; sin pedido todavía (un
        -- pago que no llega), 2 días desde la venta (20261122010000).
        select sum(i.quantity)::integer as quantity
          from public.online_order_items i
          join public.online_orders o
            on o.id = i.order_id
           and o.tenant_id = i.tenant_id
          left join public.customer_quote_purchase_orders po
            on po.online_order_id = o.id
           and po.tenant_id = o.tenant_id
           and po.supplier_id = i.on_order_supplier_id
          left join public.purchase_invoices pi
            on pi.id = po.purchase_invoice_id
           and pi.tenant_id = po.tenant_id
         where i.tenant_id = p_tenant_id
           and i.product_id = terms.product_id
           and i.fulfillment = 'on_order'
           and i.arrived_at is null
           and o.status <> 'cancelled'
           and case
                 when pi.id is null then o.created_at > clock_timestamp() - interval '2 days'
                 when pi.status = 'draft' then true
                 when pi.status = 'cancelled' then false
                 else coalesce(pi.sent_date, pi.updated_at) > clock_timestamp() - interval '2 days'
               end
      ) pending on true
  )
  select sized.product_id,
         sized.supplier_id,
         sized.lead_days_min,
         sized.lead_days_max,
         (case
            when sized.feed_id is null then sized.per_order
            else least(sized.per_order, sized.supplier_stock - sized.reserve - sized.pending)
          end)::integer as max_quantity
    from sized
   where sized.feed_id is null
      or (
        sized.last_ok_at > clock_timestamp() - interval '3 hours'
        -- El archivo que dice su hora también vence (20261214220000).
        and (
          sized.max_source_age_hours is null
          or sized.source_written_at
               > clock_timestamp() - make_interval(hours => sized.max_source_age_hours)
        )
        and sized.supplier_stock is not null
        and sized.supplier_stock - sized.reserve - sized.pending >= 1
      );
$function$;

do $$
declare
  v_body text := pg_get_functiondef('public.product_on_order_offer_internal_v1(uuid, uuid[])'::regprocedure);
begin
  if v_body not like '%feed.reserve_units%' or v_body not like '%max_source_age_hours%' then
    raise exception 'La oferta a pedido no lee la reserva ni la edad del feed';
  end if;
end;
$$;

commit;
