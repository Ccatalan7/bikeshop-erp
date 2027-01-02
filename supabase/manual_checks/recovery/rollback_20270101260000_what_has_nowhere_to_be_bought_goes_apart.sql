-- Vuelta atrás de 20270101260000: las funciones como estaban antes, leídas de producción el 2027-01-01.

begin;

set local lock_timeout = '3s';

drop function public.stock_orders_internal(uuid, jsonb, timestamptz);

CREATE OR REPLACE FUNCTION public.aliexpress_found_cost_internal(p_ali jsonb)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case when p_ali #> '{other,counts}' = 'true'::jsonb then
           round(((p_ali #>> '{other,pack_cost}')::numeric * greatest(coalesce((p_ali #>> '{other,packs}')::numeric, 1), 1) + (p_ali #>> '{other,shipping_cost}')::numeric)
                 / (greatest(coalesce((p_ali #>> '{other,packs}')::numeric, 1), 1) * (p_ali #>> '{other,units}')::numeric), 2) end
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_pack_internal(p_buy jsonb)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select greatest(case when p_buy #>> '{ali,state}' = 'ok' then (p_buy #>> '{ali,units}')::integer
                       when p_buy #> '{ali,other,counts}' = 'true'::jsonb then (p_buy #>> '{ali,other,units}')::integer end, 1)
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    when p_buy #> '{ali,other,counts}' = 'true'::jsonb and coalesce(ceil(p_units / (p_buy #>> '{ali,other,units}')::numeric) <= (p_buy #>> '{ali,other,stock}')::numeric, true)
      then ceil(p_units / (p_buy #>> '{ali,other,units}')::numeric) * (p_buy #>> '{ali,other,pack_cost}')::numeric + (p_buy #>> '{ali,other,shipping_cost}')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) / coalesce((p_buy #>> '{ali,share}')::numeric, 1) end
$function$;

CREATE OR REPLACE FUNCTION public.stock_need_order_list_internal(p_buy jsonb, p_units numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select public.stock_need_order_cost_internal(
    case when p_buy #>> '{ali,state}' = 'ok' and p_buy #> '{ali,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,pack_cost}', p_buy #> '{ali,list_cost}')
         when p_buy #> '{ali,other,counts}' = 'true'::jsonb and p_buy #> '{ali,other,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,other,pack_cost}', p_buy #> '{ali,other,list_cost}')
         else p_buy end, p_units)
$function$;

CREATE OR REPLACE FUNCTION public.job_parts_display_internal(p_tenant_id uuid, p_job_ids uuid[], p_now timestamp with time zone, p_include_waiters boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
begin
  return (
    with left_brands as materialized (
      -- Lo que cada proveedor dejó de traer (20261231630000).
      select left_off.supplier_id, left_off.brand_id, left_off.brand from public.supplier_left_brands_internal(p_tenant_id) left_off
    ), zone as (
      select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
    ), jobs as (
      select job.id, job.job_number, job.status_updated_at, upper(btrim(coalesce(status.code, job.status, ''))) as code,
             nullif(split_part(btrim(customer.name), ' ', 1), '') as who,
             -- Sólo a un celular chileno se le escribe.
             case when right(regexp_replace(coalesce(customer.phone, ''), '\D', '', 'g'), 9) ~ '^9\d{8}$' then customer.id end as reach,
             nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '') as bike
        from public.mechanic_jobs job
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind <> 'sale'
         and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
         and (p_job_ids is null or job.id = any (p_job_ids))
    ), heard as materialized (
      -- El taller le contó al cliente que ya lo pidió y nadie lo ha confirmado (20261231710000).
      select distinct on (named.need) named.need, jsonb_strip_nulls(jsonb_build_object(
               'id', action.id, 'on', action.payload->>'llega', 'when', action.payload->>'llega_dicho',
               'supplier_id', action.payload#>>'{proveedor,id}', 'supplier', action.payload#>>'{proveedor,nombre}',
               'text', left(action.quote, 280), 'at', message.created_at,
               'by', nullif(split_part(btrim(coalesce(public.erp_actor_display_name(message.sender_id, p_tenant_id), '')), ' ', 1), ''),
               'conversation_id', action.conversation_id, 'message_id', message.id)) as item
        from jobs
        join public.chat_review_actions action on action.tenant_id = p_tenant_id and action.job_id = jobs.id
         and action.kind = 'task' and action.state = 'proposed' and action.payload->>'paso' = 'part_ordered'
       cross join lateral (
         select (part.value->>'need')::uuid as need from jsonb_array_elements(action.payload->'repuestos') part) named
        left join public.messages message on message.tenant_id = p_tenant_id
         and message.id = public.chat_review_quoted_message_internal(p_tenant_id, action.evidence_message_ids, action.quote)
       where public.chat_part_ordered_mode_internal(p_tenant_id) = 'on'
       order by named.need, action.created_at desc
    ), parts as (
      select need.id, need.mechanic_job_id as job_id, need.product_id, need.quantity, need.supply_state, need.created_at, need.updated_at,
             need.version, need.created_by, need.original_description, need.job_bike_id,
             link.id as link_id, link.order_id, link.ask_id, link.supplier_id, link.source, link.asked_at, link.expected_on, link.product_id as brings_id,
             case when p_include_waiters and link.order_id is not null
               then public.job_part_key_internal(p_tenant_id, need.product_id) end as part_key
        from jobs
        join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = jobs.id
         and need.usage_state = 'pending' and need.supply_state <> 'cancelled'
        left join public.supply_need_links link on link.supply_need_id = need.id and link.undone_at is null
    ), orders as materialized (
      select so.id, so.supplier_id, public.supplier_order_json_internal(so) as o, public.supplier_order_arrival_internal(so, p_now) as arrival
        from public.supplier_orders so
       where so.tenant_id = p_tenant_id and so.id in (select parts.order_id from parts where parts.order_id is not null)
    ), waiting_links as materialized (
      -- Los demás trabajos de un pedido compartido sólo aparecen en el detalle.
      select other.order_id, need.mechanic_job_id, need.tenant_id,
             public.job_part_key_internal(p_tenant_id, need.product_id) as part_key
        from public.supply_need_links other
        join public.supply_needs need on need.id = other.supply_need_id
         and need.tenant_id = other.tenant_id and need.usage_state = 'pending'
       where p_include_waiters and other.tenant_id = p_tenant_id and other.undone_at is null
         and other.order_id in (select order_id from parts where order_id is not null)
    ), waiters as materialized (
      -- Comprobar cada trabajo a lo sumo una vez aunque espere varias piezas.
      select job.id, customer.name
        from (select distinct tenant_id, mechanic_job_id from waiting_links) waiting
        join public.mechanic_jobs job on job.id = waiting.mechanic_job_id and job.tenant_id = waiting.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
        left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
       where not public.mechanic_job_is_test_fixture_internal(job.job_number, job.client_request, job.diagnosis,
         job.work_performed, job.notes, customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
    ), shown as (
      select parts.job_id, parts.created_at, parts.id,
             case when parts.supply_state = 'covered' then 'here'
                  when parts.supply_state = 'received' then 'here'
                  when parts.link_id is null then 'missing'
                  when orders.o ? 'delivered_at' then 'arrived'
                  when orders.o ? 'shipped_at' then 'coming'
                  else 'ordered' end as step,
             jsonb_strip_nulls(jsonb_build_object(
               'id', parts.id, 'version', parts.version, 'quantity', parts.quantity, 'since', parts.created_at, 'bike_id', parts.job_bike_id,
               'name', coalesce(nullif(btrim(product.website_name), ''), product.name, parts.original_description),
               'short', called.short, 'spoken', public.job_part_spoken_internal(called.short),
               'by_hand', nullif(parts.created_by is not null, false),
               'here_at', case when parts.supply_state in ('received', 'covered') then parts.updated_at end,
               'said', nullif(parts.supply_state = 'covered', false),
               'product', case when product.id is not null then jsonb_strip_nulls(jsonb_build_object('id', product.id, 'sku', product.sku,
                 'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')))) end,
               -- Viene otra marca que sirve para lo mismo.
               'instead', case when brings.id is not null and brings.id <> parts.product_id
                 then coalesce(nullif(btrim(brings.website_name), ''), brings.name) end,
               'order', case when parts.link_id is not null then jsonb_strip_nulls(jsonb_build_object(
                 'id', parts.order_id, 'ref', orders.o->>'ref', 'supplier_id', parts.supplier_id, 'supplier', supplier.name,
                 'asked_at', coalesce((orders.o->>'ordered_at')::timestamptz, parts.asked_at), 'ready_at', orders.o->>'ready_at',
                 'shipped_at', orders.o->>'shipped_at', 'carrier', orders.o#>>'{freight,carrier}', 'freight', orders.o#>>'{freight,freight_order}',
                 'arrived_at', orders.o->>'delivered_at', 'entered_at', orders.o->>'received_at', 'purchase_id', orders.o#>>'{purchases,0,id}',
                 'by_person', nullif(parts.source = 'person', false), 'seen', nullif(parts.order_id is not null, false),
                 'on', coalesce(parts.expected_on::text, orders.arrival->>'on',
                                case when parts.order_id is null and days.typical is not null
                                  then public.workshop_next_open_day_internal(p_tenant_id, (parts.asked_at at time zone zone.z)::date + days.typical)::text end),
                 'latest', coalesce(parts.expected_on::text, orders.arrival->>'latest'),
                 'late_days', coalesce((orders.arrival->>'late_days')::integer, nullif(greatest(zone.today - parts.expected_on, 0), 0)),
                 'units', units.units, 'for', others.who)) end,
               'buy', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then bought.item end,
               'left', case when parts.link_id is null and parts.supply_state in ('open', 'committed') and bought.item is null then stopped.item end,
               'heard', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then heard.item end)) as item
        from parts
        cross join zone
        left join public.products product on product.id = parts.product_id and product.tenant_id = p_tenant_id
        left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
        cross join lateral (
          select public.job_part_short_internal(category.full_path, coalesce(product.name, parts.original_description)) as short) called
        left join public.products brings on brings.id = parts.brings_id and brings.tenant_id = p_tenant_id
        left join public.suppliers supplier on supplier.id = parts.supplier_id and supplier.tenant_id = p_tenant_id
        left join orders on orders.id = parts.order_id
        left join heard on heard.need = parts.id
        left join lateral public.supplier_days_internal(p_tenant_id, parts.supplier_id) days on parts.supplier_id is not null
        left join lateral (
          -- Cuántas vienen de eso, y quién más espera una.
          select sum(brought.units) as units
            from public.supplier_orders so
            cross join lateral public.supplier_order_units_internal(so) brought
           where so.id = parts.order_id and brought.product_id = parts.brings_id) units on parts.order_id is not null
        left join lateral (
          select jsonb_agg(distinct nullif(split_part(btrim(customer.name), ' ', 1), '')) filter (where customer.name is not null) as who
            from waiting_links need
            join waiters customer on customer.id = need.mechanic_job_id
           where need.order_id = parts.order_id and need.mechanic_job_id <> parts.job_id
             and need.part_key = parts.part_key) others on parts.order_id is not null
        left join lateral (
          -- La última vez que se compró a quien todavía la trae: a quién, a cuánto y cuánto demora.
          select jsonb_strip_nulls(jsonb_build_object('supplier_id', last.supplier_id, 'supplier', seller.name, 'cost', coalesce(today.cost, last.cost), 'on', last.bought_on,
                   'fastest', waited.fastest, 'slowest', waited.slowest)) as item
            from (
              select invoice.supplier_id, line.unit_cost as cost, invoice.date::date as bought_on
                from public.purchase_invoice_lines line
                join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
               where line.tenant_id = p_tenant_id and line.product_id = parts.product_id and invoice.supplier_id is not null
                 and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
                 and not exists (select 1 from left_brands where left_brands.supplier_id = invoice.supplier_id and left_brands.brand_id = product.brand_id)
               order by invoice.date desc, invoice.created_at desc
               limit 1) last
            left join public.suppliers seller on seller.id = last.supplier_id and seller.tenant_id = p_tenant_id
            left join lateral (
              select costs.cost
                from public.stock_costs_internal(p_tenant_id, jsonb_build_array(jsonb_build_object('product_id', parts.product_id, 'supplier_id', last.supplier_id))) costs
               where public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' and costs.source <> 'card') today on true
            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought on parts.product_id is not null and parts.link_id is null
        left join lateral (
          -- Se le compraba a quien ya no la trae.
          select jsonb_build_object('supplier', seller.name, 'brand', left_brands.brand) as item
            from public.purchase_invoice_lines line
            join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
            join left_brands on left_brands.supplier_id = invoice.supplier_id and left_brands.brand_id = product.brand_id
            join public.suppliers seller on seller.id = invoice.supplier_id and seller.tenant_id = p_tenant_id
           where line.tenant_id = p_tenant_id and line.product_id = parts.product_id
             and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
           order by invoice.date desc, invoice.created_at desc
           limit 1) stopped on parts.product_id is not null and parts.link_id is null
    )
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'job_id', jobs.id, 'number', jobs.job_number, 'who', jobs.who, 'reach', jobs.reach, 'bike', jobs.bike,
             'told', public.job_part_told_internal(p_tenant_id, jobs.id, mine.waiting_since),
             -- En REPUESTOS sin decir cuál.
             'unknown', nullif(jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null, false),
             'lines', case when jobs.code = 'ESPERANDO_REPUESTOS' and mine.parts is null then (
               select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', coalesce(nullif(btrim(product.website_name), ''), product.name),
                        'image', coalesce(nullif(btrim(product.image_url_optimized), ''), nullif(btrim(product.image_url), '')),
                        'quantity', item.quantity, 'stock', product.stock_quantity)) order by item.created_at, item.id)
                 from public.mechanic_job_items item
                 join public.products product on product.id = item.product_id and product.tenant_id = item.tenant_id
                where item.tenant_id = p_tenant_id and item.job_id = jobs.id and item.quantity > 0
                  and public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)) end,
             'paused', nullif(jobs.code = 'ESPERANDO_REPUESTOS', false),
             'since', case when jobs.code = 'ESPERANDO_REPUESTOS' then jobs.status_updated_at end,
             'parts', coalesce(mine.parts, '[]'::jsonb))) order by mine.first_at nulls last, jobs.job_number), '[]'::jsonb)
      from jobs
      left join lateral (
        select jsonb_agg(shown.item || jsonb_build_object('step', shown.step)
                         order by array_position(array['missing', 'ordered', 'coming', 'arrived', 'here'], shown.step), shown.created_at, shown.id) as parts,
               min(shown.created_at) as first_at, min(shown.created_at) filter (where shown.step <> 'here') as waiting_since
          from shown where shown.job_id = jobs.id) mine on true
     where mine.parts is not null or jobs.code = 'ESPERANDO_REPUESTOS'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb, p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric, gone integer, jobs integer, loses numeric, needs jsonb, listed numeric, coupon jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- La misma cuenta de `StockNeedsController.orders`: lo que decidió el equipo manda sobre
  -- lo que se propone, una publicación o una ficha elegida cubre su necesidad, y lo que
  -- espera un trabajo va en el mismo pedido. Quien ya leyó las necesidades las pasa.
  with needs as materialized (
    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.loses, n.per_month,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from (select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x where p_needs is null
            union all
            select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from jsonb_to_recordset(p_needs) as x(need_key text, label text, state text, rhythm text, suggest integer, coming numeric,
                                                    on_site numeric, buy jsonb, worth numeric, loses numeric, per_month numeric)) n
  ), cart as materialized (
    select c.*
      from public.stock_cart_rows_internal(p_tenant_id) r
     cross join lateral jsonb_to_record(r.data) as c(kind text, supplier_id uuid, need_key text, product_id text, job_part_id text,
                                                     quantity integer, listing jsonb, official jsonb, buy jsonb)
  ), decided as (
    select n.need_key, n.label, n.state, n.gone, n.worth, n.loses, n.per_month,
           case when choice.buy is not null then choice.buy
                when choice.supplier_id is not null then jsonb_build_object('supplier_id', choice.supplier_id)
                else n.buy end as buy,
           case when choice.kind is not null then choice.quantity
                -- Su proveedor hoy no lo tiene, o ya lo debe: pedírselo igual lo decide una persona.
                when n.buy ?| array['gone', 'late'] then 0
                else greatest(n.suggest - coalesce(covered.units, 0), 0) end as quantity
      from needs n
      left join cart choice on choice.kind = 'need' and choice.need_key = n.need_key
      left join lateral (
        select sum(other.quantity) as units
          from cart other
         where (other.kind = 'product'
                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1))
           and (other.need_key = n.need_key or other.product_id = n.buy ->> 'product_id')) covered on n.suggest > 0
  ), waiting as (
    -- Los repuestos que espera un trabajo y nadie ha pedido.
    select part.value as part, ceil((part.value ->> 'quantity')::numeric)::integer as quantity
      from (select 1 where public.job_parts_wait_mode(p_tenant_id) <> 'off') shown
     cross join lateral jsonb_array_elements(public.job_parts_display_internal(p_tenant_id, null, clock_timestamp(), false)) job
     cross join lateral jsonb_array_elements(job.value -> 'parts') part
     where part.value ->> 'step' = 'missing' and part.value #>> '{product,id}' is not null and part.value #>> '{buy,supplier_id}' is not null
       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
       and (part.value -> 'heard' is null
            or exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity > 0))
  ), lines as (
    select 'job' as kind, (w.part #>> '{buy,supplier_id}')::uuid as supplier_id, 'job:' || (w.part ->> 'id') as key, w.part ->> 'name' as label,
           w.quantity, (w.part #>> '{buy,cost}')::numeric * w.quantity as net, (w.part #>> '{buy,cost}')::numeric * w.quantity as listed, null::text as state, false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), public.stock_need_order_list_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.loses, d.per_month
      from decided d
     where d.quantity > 0 and d.buy ->> 'supplier_id' is not null
    union all
    select c.kind, c.supplier_id, coalesce(n.need_key, c.kind || ':' || coalesce(c.product_id, c.listing ->> 'item_id')),
           coalesce(n.label, c.buy ->> 'name', c.listing ->> 'title'), c.quantity,
           case when c.kind <> 'listing' then public.stock_need_order_cost_internal(c.buy, c.quantity)
                -- La cotización de hoy; si no hay, lo que decía la página, en pesos.
                else coalesce(nullif(public.stock_need_order_cost_internal(jsonb_build_object('ali', c.official), c.quantity), 0), page.total) end,
           case when c.kind <> 'listing' then public.stock_need_order_list_internal(c.buy, c.quantity)
                else coalesce(nullif(public.stock_need_order_list_internal(jsonb_build_object('ali', c.official), c.quantity), 0), page.total) end,
           n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month
      from cart c
      left join needs n on n.need_key = c.need_key
     cross join lateral (
       select case when upper(c.listing ->> 'currency') = 'CLP' and said.pack >= 1 and c.quantity % said.pack = 0 and said.price > 0 and said.shipping >= 0
                   then said.price * (c.quantity / said.pack) + said.shipping end as total
         from (select (c.listing ->> 'pack_size')::numeric::integer as pack,
                      case when jsonb_typeof(c.listing -> 'price') = 'number' then (c.listing ->> 'price')::numeric end as price,
                      case when jsonb_typeof(c.listing -> 'shipping') = 'number' then (c.listing ->> 'shipping')::numeric end as shipping) said) page
     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  ), campaign as materialized (
    -- Abierta y con sus códigos a la vista, cada cosa va a su precio y el cupón aparte, como en la página de AliExpress.
    select sale.coupons
      from (select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day) shop
     cross join lateral public.aliexpress_sale_internal(shop.day) sale
     where sale.starts_on <= shop.day and sale.coupons <> '[]'::jsonb and public.aliexpress_prices_on_internal(p_tenant_id)
  ), sums as (
    select s.id, s.name, s.website, count(*)::integer as things, sum(l.quantity)::integer as units, sum(l.net) as net,
           bool_and(coalesce(l.net, 0) > 0) as whole, coalesce(sum(l.net * paid.times), 0) as averaged, coalesce(sum(l.listed * paid.times), 0) as listed,
           (count(*) filter (where l.gone))::integer as gone, (count(*) filter (where l.kind = 'job'))::integer as jobs,
           -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
           round(coalesce(sum(l.loses * l.net / l.quantity), 0)) as loses,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', s.name))
                     order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key) as needs
      from lines l
      join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
     cross join lateral (select s.is_active and public.supplier_no_tax_internal(p_tenant_id, s.id) as no_tax) taxed
     -- El precio de una publicación ya es el final.
     cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
     group by s.id, s.name, s.website
  )
  select sums.id, sums.name, sums.things, sums.units, sums.net,
         -- Sin el costo de algo no se dice un total a medias.
         case when sums.whole then round(pay.total) end, round(pay.total), sums.gone, sums.jobs, sums.loses, sums.needs, round(sums.listed), best.coupon
    from sums
    left join campaign on public.stock_cart_ali_internal(sums.website, sums.name)
    -- El mínimo de un código se mira sin IVA, y así también se resta.
    left join lateral public.aliexpress_coupon_for_internal(campaign.coupons, sums.listed / 1.19) as best(coupon) on true
   cross join lateral (
     select case when campaign.coupons is null then sums.averaged
                 else sums.listed - coalesce((best.coupon ->> 'off')::numeric, 0) * 1.19 end as total) pay
$function$;

CREATE OR REPLACE FUNCTION public.assistant_supplier_carts_internal(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- Lo mismo que Compras y «Hoy» (`stock_orders_internal`), con a quién le toca.
  with carts as materialized (
    select o.*, row_number() over (order by coalesce(t.due, false) desc, o.loses desc, o.supplier) as ord,
           coalesce(t.due, false) as due, coalesce(t.waits, false) as waits
      from public.stock_orders_internal(p_tenant_id) o
      left join public.stock_supplier_turns_internal(p_tenant_id, statement_timestamp()) t on t.supplier_id = o.supplier_id
  )
  select jsonb_build_object(
    'cartCount', (select count(*) from carts),
    'carts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'supplier', left(c.supplier, 80), 'things', c.things, 'units', c.units,
               -- Sin el costo de algo, el total no se dice.
               'total', c.payable, 'soldOut', c.gone, 'forJobs', c.jobs, 'due', c.due, 'waitsForSale', c.waits,
               'lines', (select coalesce(string_agg((n.value->>'label') || ' × ' || (n.value->>'suggest'), '; ' order by n.ord), '')
                           from jsonb_array_elements(c.needs) with ordinality n(value, ord) where n.ord <= 15)
                        || case when c.things > 15 then '; y ' || (c.things - 15) || ' más' else '' end) order by c.ord)
        from carts c where c.ord <= 10), '[]'::jsonb));
$function$;

CREATE OR REPLACE FUNCTION public.assistant_list_stock_needs_v1(p_query text, p_scope text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_tenant uuid;
  v_words text[];
  v_items jsonb;
  v_total integer;
  v_calendar jsonb;
  v_day date;
  v_forecast boolean;
  v_headers jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_scope is null or p_scope not in ('to_order', 'running_out', 'shelf', 'surplus', 'all')
     or p_limit is null or p_limit not between 1 and 20
     or (p_query is not null and (btrim(p_query) = '' or octet_length(p_query) > 240)) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  -- «cámaras 27,5» encuentra «Cámara 27.5, válvula auto».
  select coalesce(array_agg(distinct public.search_word_pattern_internal(w)), '{}')
    into v_words
    from regexp_split_to_table(public.stock_need_fold_internal(p_query), '[^a-z0-9.]+') w
   where length(w) > 1 and w not in ('de', 'del', 'la', 'las', 'el', 'los', 'para', 'con', 'que', 'hay', 'nos', 'me', 'falta', 'faltan', 'queda', 'quedan');
  v_day := public.tenant_business_date(v_tenant, statement_timestamp());
  v_forecast := public.stock_forecast_enabled_internal(v_tenant);
  with needs as materialized (
    select n.*, case
             when n.suggest > 0 then 1
             when n.topup > 0 then 2
             when n.by_eye and n.state = 'unseen' then 3
             when n.state in ('none', 'low') then 4
             when n.state = 'over' then 5 else 6 end as place,
           greatest(n.suggest, n.topup) as units
      from public.stock_needs_now_internal(v_tenant) n
     where case p_scope
             when 'to_order' then n.suggest > 0 or n.topup > 0
             when 'running_out' then not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
             when 'shelf' then n.by_eye
             when 'surplus' then n.state = 'over'
             else true end
       and not exists (
             select 1 from unnest(v_words) w
              where public.stock_need_fold_internal(concat_ws(' ', n.label, n.family, n.buy->>'supplier',
                      (select string_agg(p.name, ' ') from public.stock_need_products m
                         join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                        where m.tenant_id = v_tenant and m.need_key = n.need_key))) !~ w)
  ), cycles as materialized (
    -- Cada cuánto se le pide a ese proveedor y cuánto demora: con eso salió la cantidad.
    select p.need_key, p.every_days, p.lead_days, round(p.m * (p.every_days + p.lead_days) / 7.0) as uses
      from public.stock_need_position_internal(v_tenant) p where v_forecast
  ), turns as materialized (
    select t.supplier_id, t.supplier, t.last_on, t.every_days, t.waits, t.sale
      from (select 1 where p_scope = 'to_order') asked
     cross join lateral public.stock_supplier_turns_internal(v_tenant, statement_timestamp()) t where t.due or t.waits
  ), ranked as (
    select needs.*, row_number() over (order by place,
             case when place in (1, 2) then worth end desc nulls last,
             (state = 'none') desc,
             case when p_scope = 'surplus' then -months end, per_month desc, label, need_key) as ordinal,
           sum(public.stock_need_order_cost_internal(buy, suggest)) filter (where (buy ?| array['gone', 'late']) is not true) over () as must_net,
           count(*) filter (where suggest > 0 and (buy ?| array['gone', 'late']) is not true) over () as must_count
      from needs
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'need', r.label,
           'group', case when r.waits then 'espera por plata' else (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place] end,
           'detail', concat_ws('. ', concat_ws(', ',
             case when r.by_eye then case r.seen when 'plenty' then 'visto: harto' when 'low' then 'visto: poco' when 'none' then 'visto: nada'
                                                 else 'nadie lo ha mirado este mes' end
                  when r.have <= 0 then 'no queda' when r.have = 1 then 'queda 1' else 'quedan ' || r.have || coalesce((
                    select ' entre ' || count(*) || ' modelos' from public.stock_need_products m
                      join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                     where m.tenant_id = v_tenant and m.need_key = r.need_key
                       and coalesce(p.stock_quantity, p.inventory_qty, 0) > 0 having count(*) > 1), '') end,
             case when r.coming > 0 then 'vienen ' || r.coming::integer end,
             case when r.on_site > 0 then r.on_site::integer || ' en una caja sin ingresar' end,
             (select case
                       when r.per_month > 0 then 'se van ' || replace(trim_scale(round(r.per_month, 2))::text, '.', ',') || ' al mes'
                         || case when e.names is not null and s.raw_weekly_mean > s.weekly_mean * 1.2
                                 then ' (' || replace(trim_scale(round(s.raw_weekly_mean * 4.345, 2))::text, '.', ',') || ' contando ' || e.names || ')' else '' end
                       when e.names is not null then 'sólo se vende en ' || e.names end
                  from public.stock_needs s
                  cross join lateral (
                    select string_agg(distinct w->>'event', ', ') as names from jsonb_array_elements(s.week_history) w
                     where v_forecast and w ? 'event' and (w->>'units')::numeric > 0) e
                 where s.tenant_id = v_tenant and s.need_key = r.need_key),
             case when r.months >= 24 then 'alcanza para ' || round(r.months / 12) || ' años'
                  when r.months >= 2 then 'alcanza para ' || round(r.months) || ' meses'
                  when r.months * 4.3 >= 1.5 then 'alcanza para ' || round(r.months * 4.3) || ' semanas'
                  when r.months > 0 then 'alcanza para una semana' end,
             case r.rhythm when 'sometimes' then 'se usa a veces' when 'order' then 'sólo a pedido' end,
             case when r.min_units > 0 then 'el equipo puso un mínimo de ' || r.min_units end),
             -- Puede haber más de lo que dice: se vendió algo que no figuraba.
             case when r.negatives > 0 then case when r.negatives = 1 then 'Una ficha está' else r.negatives || ' fichas están' end
                    || ' bajo cero en el ERP: conviene contar el estante antes de pedir' end,
             (select string_agg(owed.units::integer || case when owed.units = 1 then ' atrasada' else ' atrasadas' end || coalesce(' de ' || owed.supplier, '')
                       || ', pedidas el ' || to_char(owed.asked_on, 'DD-MM') || ' y esperadas a más tardar el ' || to_char(owed.due_on, 'DD-MM'), '; ' order by owed.due_on)
                       || ': ya no se cuentan como que vienen'
                from (select line.order_id, supplier.name as supplier, line.asked_on, line.due_on, sum(line.units) as units
                        from public.stock_need_incoming_internal(v_tenant) line
                        left join public.suppliers supplier on supplier.id = line.supplier_id and supplier.tenant_id = v_tenant
                       where line.late and line.need_key = r.need_key group by 1, 2, 3, 4) owed),
             case when r.units > 0 then case when r.buy ? 'gone_brand' then (r.buy ->> 'supplier') || ' ya no trae ' || (r.buy ->> 'gone_brand') || ': no va en su pedido'
               when r.buy ? 'gone' then (r.buy ->> 'supplier') || ' hoy no lo tiene: no va en su pedido hasta que vuelva a tener'
               when r.buy ? 'late' then 'A ' || (r.buy ->> 'supplier') || ' no se le pide solo de nuevo: ya lo debe' end end,
             case when r.waits then 'Vale la pena, pero la plata del mes alcanza para lo que la devuelve antes: espera' end,
             case when r.units > 0 and not r.by_eye then (
               select 'Pedir ' || r.units || ' ya cuenta ' || c.every_days || ' días hasta la compra siguiente y '
                      || c.lead_days || ' de demora' || case when c.uses >= 1 and r.have + r.coming + r.on_site + r.units > c.uses
                        then ': en ese tiempo se va' || case when c.uses = 1 then ' una' else 'n unas ' || c.uses end
                             || ', y lo demás es reserva por si se vende más de lo normal' else '' end from cycles c where c.need_key = r.need_key) end,
             (select case when t.waits
                then 'Conviene esperar para pedirle a ' || t.supplier || ': su próxima campaña con cupones '
                       || case when (t.sale ->> 'expected')::boolean then 'sería ' else 'es ' end || public.aliexpress_sale_words_internal(t.sale)
                       || ', y sin cupón su carro saldría cerca de ' || public.agent_money_internal(round((t.sale ->> 'saves')::numeric, -3)) || ' más'
                else 'Le toca pedido a ' || t.supplier || ': la última compra fue hace ' || (v_day - t.last_on) || ' días y se le compra cada '
                       || t.every_days || '; su carro ya está armado'
                       || case when (t.sale ->> 'open')::boolean then ' y hay campaña con cupones ' || public.aliexpress_sale_words_internal(t.sale) else '' end end
                from turns t where r.units > 0 and t.supplier_id::text = r.buy->>'supplier_id'),
             case when r.units > 0 and r.buy->>'supplier_id' in (
               select offer->>'id' from jsonb_array_elements(public.stock_cart_suppliers_internal(v_tenant)) offer
                where (offer->>'no_tax')::boolean)
                  then 'Ese costo es lo que se paga: no lleva IVA aparte' end,
             case when r.units > 0 then case r.buy ->> 'cost_from'
               when 'file' then 'El costo es el de hoy en el archivo de ' || (r.buy ->> 'supplier')
               when 'store' then 'El costo es el que mostró la tienda de ' || (r.buy ->> 'supplier') || ' el ' || to_char((r.buy ->> 'cost_on')::date, 'DD-MM')
               when 'quote' then 'El costo es el que cotizó ' || (r.buy ->> 'supplier') || ' el ' || to_char((r.buy ->> 'cost_on')::date, 'DD-MM') end
               || coalesce(' (la última compra salió a ' || (r.buy ->> 'paid') || ')', '') end,
             -- El precio de hoy ya está en el costo: aquí, de dónde sale y cuándo llegaría.
             case when r.units > 0 then case r.buy #>> '{ali,state}'
               when 'ok' then concat_ws(', ', 'Precio de hoy en AliExpress con IVA y envío'
                 || coalesce(', menos el ' || round(100 - 100 * (r.buy #>> '{ali,pack_cost}')::numeric / nullif((r.buy #>> '{ali,list_cost}')::numeric, 0))
                             || ' % que suele bajar al pagar en una campaña con cupones', '') || ': '
                 || ceil(r.units / (r.buy #>> '{ali,units}')::numeric) || case when r.buy #>> '{ali,units}' = '1' then ' de una unidad' else ' de ' || (r.buy #>> '{ali,units}') end,
                 'antes ' || round((r.buy #>> '{ali,paid}')::numeric) || ' cada una y hoy ' || round((r.buy ->> 'cost')::numeric)
                 || coalesce(' (sin ese descuento, ' || round((r.buy ->> 'cost')::numeric * (r.buy #>> '{ali,list_cost}')::numeric
                             / nullif((r.buy #>> '{ali,pack_cost}')::numeric, 0)) || ')', ''),
                 'llegaría entre el ' || to_char((r.buy #>> '{ali,arrives_from}')::date, 'DD-MM') || ' y el ' || to_char((r.buy #>> '{ali,arrives_to}')::date, 'DD-MM'))
               when 'out_of_stock' then 'AliExpress hoy no tiene stock de la que se compró: el costo es el de la compra anterior'
               when 'sku_gone' then 'AliExpress ya no tiene esa opción: el costo es el de la compra anterior'
               when 'item_gone' then 'La publicación que se compró ya no está: el costo es el de la compra anterior'
               when 'not_shipped' then 'Esa publicación ya no la mandan a Chile: el costo es el de la compra anterior' end end,
             case when r.units > 0 and r.buy #>> '{ali,other,item_id}' is not null then
               case when r.buy #> '{ali,other,counts}' = 'true'::jsonb
                    then 'No quedó en qué publicación se compró antes. La búsqueda encontró la misma y falta confirmarla en el carro: la publicación'
                    else 'Lo mismo está en otra publicación de AliExpress' end || coalesce(' de ' || (r.buy #>> '{ali,other,store}'), '')
               || ' (nota ' || replace(r.buy #>> '{ali,other,rating}', '.', ',') || ', ' || (r.buy #>> '{ali,other,reviews}') || ' reseñas, '
               || (r.buy #>> '{ali,other,sold}') || ' vendidos): ' || (r.buy #>> '{ali,other,packs}') || ' de ' || (r.buy #>> '{ali,other,units}') || ' por '
               || ((r.buy #>> '{ali,other,packs}')::numeric * (r.buy #>> '{ali,other,pack_cost}')::numeric + (r.buy #>> '{ali,other,shipping_cost}')::numeric)
               || ' en total con envío' || coalesce(', ' || (r.buy #>> '{ali,other,saves}') || ' menos', '') || '. Se abre desde el carro de AliExpress' end,
             case when r.units > 0 and r.buy #>> '{ali,maybe,item_id}' is not null then
               'Hay una publicación de AliExpress que puede ser la misma, sin confirmar (falta saber: ' || (r.buy #>> '{ali,maybe,doubt}') || '): '
               || (r.buy #>> '{ali,maybe,packs}') || ' de ' || (r.buy #>> '{ali,maybe,units}') || ' por '
               || ((r.buy #>> '{ali,maybe,packs}')::numeric * (r.buy #>> '{ali,maybe,pack_cost}')::numeric + (r.buy #>> '{ali,maybe,shipping_cost}')::numeric)
               || ' en total con envío. Se mira y se confirma en el carro de AliExpress' end,
             -- Lo que decide si calza. Sin esto buscaba la medida en internet o la suponía.
             public.stock_need_fit_text_internal(public.stock_need_fit_internal(v_tenant, r.need_key)),
             -- Las fichas del grupo, con lo que queda de cada una: dos códigos distintos son
             -- la misma pieza salvo en lo que no coinciden.
             case when p_query is not null then (
               select 'Fichas del grupo (cuántas hay, nota de calidad y último costo): ' || string_agg(m.name || ' (' || concat_ws(', ', m.units,
                        'nota ' || replace(trim_scale(m.grade)::text, '.', ','), m.cost || ' en ' || m.supplier) || ')', '; ' order by m.n)
                      || case when max(m.total) > 8 then ' y ' || (max(m.total) - 8) || ' más' else '' end
                 from (select regexp_replace(btrim(p.name), '\s+', ' ', 'g') as name,
                              coalesce(p.stock_quantity, p.inventory_qty, 0) as units, count(*) over () as total,
                              coalesce(own.grade, shared.grade) as grade, supplier.name as supplier,
                              case when s.bought_on > v_day - 540 then round(nullif(s.bought_cost, 0)) end as cost,
                              row_number() over (order by coalesce(p.stock_quantity, p.inventory_qty, 0) > 0 desc, (s.bought_on > v_day - 540) is true desc,
                                coalesce(p.stock_quantity, p.inventory_qty, 0) desc, s.sold_year desc nulls last, p.name, p.id) as n
                         from public.stock_need_products s
                         join public.products p on p.id = s.product_id and p.tenant_id = s.tenant_id
                         left join public.suppliers supplier on supplier.id = s.supplier_id and supplier.tenant_id = s.tenant_id
                         left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = p.id
                         left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = p.brand_id
                           and shared.kind = split_part(r.need_key, ':', 1)
                        where s.tenant_id = v_tenant and s.need_key = r.need_key
                          and p.is_active and p.merged_into_product_id is null) m
                where m.n <= 8 having max(m.total) > 1) end),
           'worth', r.worth,
           'orderUnits', r.units,
           'orderNet', round(public.stock_need_order_cost_internal(r.buy, r.units)),
           'product', r.buy->>'name',
           'supplierName', r.buy->>'supplier',
           'mustOrderCount', case when r.ordinal = 1 then r.must_count end,
           'mustOrderNet', case when r.ordinal = 1 then round(r.must_net) end) order by r.ordinal)
           filter (where r.ordinal <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from ranked r;
  -- La base se publica antes del gateway. El anterior exige el sobre
  -- exacto y sus nueve campos. Esta cabecera sólo negocia la proyección.
  if v_headers is not null and coalesce(v_headers ->> 'x-vinabike-stock-calendar', '') not in ('1', '2') then
    select coalesce(jsonb_agg(i - 'worth' order by ord), '[]'::jsonb) into v_items
      from jsonb_array_elements(v_items) with ordinality t(i,ord);
    return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
  end if;
  -- El calendario cubre todo el taller, incluso si lo buscado no necesita
  -- reposición. Los totales y el límite de las filas siguen contando necesidades.
  with upcoming as (
    select c.*, row_number() over (order by c.day, c.name, c.id) as ord
      from public.stock_event_calendar_internal(v_tenant, v_day, v_day + 365) c
  ), orders as (
    select o.*, n.label,
           row_number() over (order by o.order_by, o.day, o.name, o.need_key) as ord
      from public.stock_event_orders_internal(v_tenant) o
      join public.stock_needs n on n.tenant_id = v_tenant and n.need_key = o.need_key
     where v_forecast and o.units > 0
  ), anomalies as (
    select a.*, row_number() over (order by a.week_start desc, a.probability, a.need_key) as ord
      from public.stock_event_candidates_internal(v_tenant) a where v_forecast
  )
  select jsonb_build_object(
    'priority', case when v_forecast then 'worth_desc' else 'legacy' end,
    'upcomingCount', (select count(*) from upcoming),
    'upcoming', coalesce((select jsonb_agg(jsonb_build_object(
        'event', e.name, 'day', e.day, 'startsOn', e.starts_on, 'endsOn', e.ends_on, 'annual', e.annual)
        order by e.ord) from upcoming e where e.ord <= 10), '[]'::jsonb),
    'orderCount', (select count(*) from orders),
    'orders', coalesce((select jsonb_agg(jsonb_build_object(
        'event', o.name, 'day', o.day, 'need', left(o.label, 120), 'orderBy', o.order_by,
        'units', o.units, 'due', o.due) order by o.ord) from orders o where o.ord <= 10), '[]'::jsonb),
    'unexplainedCount', (select count(*) from anomalies),
    'unexplained', coalesce((select jsonb_agg(jsonb_build_object(
        'need', left(a.label, 120), 'startsOn', a.week_start, 'units', a.units, 'receipts', a.receipts)
        order by a.ord) from anomalies a where a.ord <= 10), '[]'::jsonb)
  ) into v_calendar;
  -- El gateway que ya los entiende los pide con «2».
  if v_headers is null or v_headers ->> 'x-vinabike-stock-calendar' = '2' then
    v_calendar := v_calendar || public.assistant_supplier_carts_internal(v_tenant);
  end if;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total)
    || jsonb_build_object('stockCalendar', v_calendar);
end;
$function$;

drop function public.aliexpress_buyable_internal(jsonb, numeric);

drop function public.aliexpress_instead_internal(jsonb, numeric);

revoke all on function public.aliexpress_found_cost_internal(jsonb), public.stock_need_pack_internal(jsonb), public.stock_need_order_list_internal(jsonb, numeric),
  public.stock_orders_internal(uuid, jsonb, timestamptz) from public, anon, authenticated, service_role;

commit;
