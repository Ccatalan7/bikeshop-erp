-- Lo que viene en camino, donde se decide comprar (2026-12-16).
--
-- 20261216104123 dejó cada pedido a proveedor en la base desde que se hace.
-- Aquí se lee donde hace falta saberlo:
--
-- * El asistente lo ve con `list_incoming_orders`, y «qué hay que reponer»
--   (`assistant_find_inventory_risks_v2`) descuenta lo que ya viene. Sin eso
--   recomendaba pedir otra vez lo que iba en el transporte.
-- * La app lee cuánto viene de cada producto (`products_incoming_v1`) y el stock
--   de hoy al lado de cada línea del pedido.
--
-- La fila del recibo va en la misma migración: una herramienta sin ella deja el
-- turno muerto después de gastar la llamada (20261213040000).

begin;

set local lock_timeout = '5s';

-- Cuerpo de 20261216104123 con el stock de hoy en cada línea.
create or replace function public.supplier_order_json_internal(p_order public.supplier_orders)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with ev as (
    select e.* from public.supplier_order_events e where e.order_id = (p_order).id
  ), moments as (
    select min(occurred_at) filter (where kind = 'ready') as ready_at,
           min(occurred_at) filter (where kind = 'invoiced') as invoiced_at,
           min(occurred_at) filter (where kind = 'shipped') as shipped_at,
           min(occurred_at) filter (where kind = 'out_for_delivery') as out_at,
           min(occurred_at) filter (where kind = 'delivered') as delivered_at,
           min(occurred_at) filter (where kind = 'registered') as registered_at,
           min(occurred_at) filter (where kind = 'received') as received_at
      from ev
  ), freight as (
    select jsonb_strip_nulls(jsonb_build_object(
             'carrier', max(details->>'carrier'),
             'freight_order', max(details->>'freight_order'),
             'due', max((details->>'due')::numeric),
             'packages', max((details->>'packages')::integer),
             'received_by', max(details->>'received_by'))) as data,
           count(*) as n
      from ev where details ? 'freight_order'
  ), lines as (
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'code', l.supplier_code, 'description', l.description, 'quantity', l.quantity,
             'unit_net', l.unit_net, 'line_net', l.line_net,
             'product_id', l.product_id, 'product_name', p.name, 'sku', p.sku, 'stock', coalesce(p.stock_quantity, p.inventory_qty, 0))) order by l.line_no) as data
      from public.supplier_order_lines l
      left join public.products p on p.id = l.product_id and p.tenant_id = l.tenant_id
     where l.order_id = (p_order).id
  ), erp_lines as (
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'code', pil.product_sku_snapshot, 'description', pil.description, 'quantity', pil.quantity,
             'unit_net', pil.unit_cost, 'line_net', pil.net_amount,
             'product_id', pil.product_id, 'product_name', p.name, 'sku', p.sku, 'stock', coalesce(p.stock_quantity, p.inventory_qty, 0))) order by pil.line_number) as data
      from public.purchase_invoice_lines pil
      left join public.products p on p.id = pil.product_id and p.tenant_id = pil.tenant_id
     where (p_order).origin = 'erp' and pil.purchase_invoice_id = (p_order).purchase_invoice_id
       and pil.tenant_id = (p_order).tenant_id and coalesce(pil.quantity, 0) > 0
  ), purchases as (
    select jsonb_agg(jsonb_build_object(
             'id', pi.id, 'number', coalesce(nullif(pi.supplier_invoice_number, ''), pi.invoice_number),
             'status', pi.status, 'total', pi.total) order by pi.created_at) as data
      from public.purchase_invoices pi
     where pi.tenant_id = (p_order).tenant_id
       and (pi.id = (p_order).purchase_invoice_id
            or pi.id in (select ev.source_id::uuid from ev where ev.source_type = 'purchase_invoice'))
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_order).id,
    'supplier_id', (p_order).supplier_id,
    'supplier_name', (select s.name from public.suppliers s
                       where s.id = (p_order).supplier_id and s.tenant_id = (p_order).tenant_id),
    'ref', (p_order).order_ref,
    'origin', (p_order).origin,
    'ordered_at', (p_order).ordered_at,
    'state', case
      when (p_order).closed_at is not null then 'closed'
      when m.received_at is not null then 'received'
      when m.delivered_at is not null then 'arrived'
      when m.shipped_at is not null or m.out_at is not null then 'shipping'
      when m.invoiced_at is not null then 'invoiced'
      when m.ready_at is not null then 'ready'
      else 'ordered' end,
    'ready_at', m.ready_at, 'invoiced_at', m.invoiced_at,
    'shipped_at', coalesce(m.shipped_at, m.out_at), 'delivered_at', m.delivered_at,
    'registered_at', case when (p_order).origin = 'erp' then (p_order).ordered_at else m.registered_at end,
    'received_at', m.received_at,
    -- Un mes sin ninguna señal: o no se pagó, o ya no viene.
    'stale', case when m.invoiced_at is null and m.shipped_at is null and m.out_at is null
                   and m.delivered_at is null and m.registered_at is null and (p_order).origin <> 'erp'
                   and (p_order).ordered_at < now() - interval '30 days' then true end,
    'net', (p_order).net_amount, 'total', (p_order).total_amount,
    'lines_state', case when (p_order).origin = 'erp' then 'ok' else (p_order).lines_state end,
    'lines', coalesce(lines.data, erp_lines.data, '[]'::jsonb),
    'freight', case when freight.n > 0 then freight.data end,
    'purchases', purchases.data,
    'closed_reason', (p_order).closed_reason,
    'closed_note', (p_order).closed_note))
    from moments m, freight, lines, erp_lines, purchases
$function$;

-- Cuánto viene de cada producto. `on_site` es lo que ya llegó al local en una
-- caja que nadie ha ingresado. Un pedido con un mes sin ninguna señal no
-- cuenta: lo más probable es que no se haya pagado.
create or replace function public.supplier_incoming_products_internal(p_tenant_id uuid)
returns table (product_id uuid, coming numeric, on_site numeric)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with orders as (
    select so.id, so.origin, so.purchase_invoice_id,
           coalesce(bool_or(e.kind = 'delivered'), false) as delivered
      from public.supplier_orders so
      left join public.supplier_order_events e on e.order_id = so.id
     where so.tenant_id = p_tenant_id and so.closed_at is null
     group by so.id
    having not coalesce(bool_or(e.kind = 'received'), false)
       and (so.origin = 'erp' or so.ordered_at >= now() - interval '30 days'
            or coalesce(bool_or(e.kind in ('invoiced', 'shipped', 'out_for_delivery', 'delivered', 'registered')), false))
  ), lines as (
    select o.delivered, l.product_id, l.quantity
      from orders o
      join public.supplier_order_lines l on l.order_id = o.id and l.product_id is not null
    union all
    select o.delivered, pil.product_id, pil.quantity
      from orders o
      join public.purchase_invoice_lines pil
        on o.origin = 'erp' and pil.tenant_id = p_tenant_id and pil.purchase_invoice_id = o.purchase_invoice_id
       and pil.product_id is not null and pil.quantity > 0
  )
  select l.product_id, coalesce(sum(l.quantity) filter (where not l.delivered), 0),
         coalesce(sum(l.quantity) filter (where l.delivered), 0)
    from lines l
   group by l.product_id
$function$;

create or replace function public.products_incoming_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'product_id', i.product_id, 'coming', i.coming, 'on_site', i.on_site) order by i.product_id), '[]'::jsonb)
      from public.supplier_incoming_products_internal(v_tenant) i);
end;
$function$;

-- Lo que viene, para el asistente: una fila por pedido, primero lo que ya está
-- en el local sin ingresar. Las líneas van escritas para leerse.
create or replace function public.assistant_list_incoming_orders_v1(p_limit integer default 10)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_tenant uuid;
  v_timezone text;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.purchases') authority;
  if p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago') into strict v_timezone
    from public.tenants tenant where tenant.id = v_tenant and tenant.is_active is true;

  with transit as materialized (
    select public.supplier_orders_in_transit_internal(v_tenant) as data
  ), listed as (
    select case when o->>'state' = 'arrived' then 0 else 1 end as rank, ord,
           jsonb_build_object(
             'entityId', o->>'id',
             'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(o->>'supplier_name', ''), 160), ''),
             'orderNumber', public.assistant_truncate_utf8_internal_v1(o->>'ref', 60),
             'state', o->>'state',
             'orderedOn', ((o->>'ordered_at')::timestamptz at time zone v_timezone)::date::text,
             'shippedOn', ((o->>'shipped_at')::timestamptz at time zone v_timezone)::date::text,
             'arrivedOn', ((o->>'delivered_at')::timestamptz at time zone v_timezone)::date::text,
             'carrier', public.assistant_truncate_utf8_internal_v1(o#>>'{freight,carrier}', 80),
             'freightNumber', public.assistant_truncate_utf8_internal_v1(o#>>'{freight,freight_order}', 40),
             'freightDue', (o#>>'{freight,due}')::numeric,
             'total', (o->>'total')::numeric,
             'purchaseRegistered', o ? 'registered_at',
             'noNewsForAMonth', coalesce((o->>'stale')::boolean, false),
             'linesComplete', coalesce(o->>'lines_state', 'none') = 'ok',
             'lineCount', jsonb_array_length(o->'lines'),
             'lines', coalesce((
               select jsonb_agg(public.assistant_truncate_utf8_internal_v1(
                        trim_scale((l->>'quantity')::numeric)::text || ' × '
                        || regexp_replace(btrim(coalesce(l->>'product_name', l->>'description', '')), '\s+', ' ', 'g')
                        || case when l ? 'product_id' then ' · stock hoy ' || coalesce(l->>'stock', '0')
                                else ' · sin ficha en el ERP' end
                        || case when l ? 'unit_net'
                                then ' · $' || replace(to_char((l->>'unit_net')::numeric, 'FM999,999,990'), ',', '.') || ' neto c/u'
                                else '' end, 300) order by n)
                 from jsonb_array_elements(o->'lines') with ordinality as e(l, n)
                where n <= 40), '[]'::jsonb)) as item
      from transit, jsonb_array_elements(transit.data->'orders') with ordinality as r(o, ord)
    union all
    -- Un bulto que el transporte avisó y cuyo pedido todavía no se conoce.
    select 2, ord,
           jsonb_build_object(
             'entityId', (select ev.id from public.supplier_order_events ev
                           where ev.tenant_id = v_tenant and ev.order_id is null
                             and ev.details->>'freight_order' = s->>'freight_order'
                           order by ev.occurred_at, ev.id limit 1),
             'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(s->>'supplier_name', ''), 160), ''),
             'orderNumber', null,
             'state', case when s ? 'delivered_at' then 'arrived' else 'shipping' end,
             'orderedOn', null,
             'shippedOn', ((s->>'shipped_at')::timestamptz at time zone v_timezone)::date::text,
             'arrivedOn', ((s->>'delivered_at')::timestamptz at time zone v_timezone)::date::text,
             'carrier', public.assistant_truncate_utf8_internal_v1(s->>'carrier', 80),
             'freightNumber', public.assistant_truncate_utf8_internal_v1(s->>'freight_order', 40),
             'freightDue', (s->>'due')::numeric,
             'total', null, 'purchaseRegistered', false, 'noNewsForAMonth', false,
             'linesComplete', false, 'lineCount', 0, 'lines', '[]'::jsonb)
      from transit, jsonb_array_elements(transit.data->'loose_shipments') with ordinality as r(s, ord)
  ), numbered as (
    select item, row_number() over (order by rank, ord) as n from listed
  )
  select coalesce(jsonb_agg(item order by n) filter (where n <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from numbered;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
end;
$function$;

-- «Qué hay que reponer», con lo que ya viene. Cuerpo vivo de v1 más esas dos
-- cifras; la v1 queda para el gateway anterior.
CREATE OR REPLACE FUNCTION public.assistant_find_inventory_risks_v2(p_query text, p_risk text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_query text;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.operational'
  ) authority;
  if octet_length(coalesce(p_query, '')) > 240
     or p_risk is null
     or p_risk not in ('any', 'low_stock', 'out_of_stock')
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := nullif(public.assistant_normalize_query_internal_v1(p_query), '');

  with demanda as materialized (
    select sold.product_id, sold.units
    from public.product_units_sold_internal_v1(v_authority.tenant_id, 90) sold
  ), ultimo_proveedor as materialized (
    select distinct on ((item ->> 'product_id')::uuid)
      (item ->> 'product_id')::uuid product_id,
      supplier.name supplier_name
    from public.purchase_invoices invoice
      cross join lateral jsonb_array_elements(invoice.items) item
      left join public.suppliers supplier
        on supplier.id = invoice.supplier_id
       and supplier.tenant_id = invoice.tenant_id
    where invoice.tenant_id = v_authority.tenant_id
      -- Un borrador o una compra anulada no es una compra a ese proveedor.
      and lower(coalesce(invoice.status, '')) not in (
        'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
      and jsonb_typeof(invoice.items) = 'array'
      and (item ->> 'product_id') ~ '^[0-9a-f-]{36}$'
    order by (item ->> 'product_id')::uuid, invoice.date desc nulls last
  ), en_camino as materialized (
    -- Lo ya pedido a un proveedor que todavía no entra al stock.
    select incoming.product_id,
      floor(incoming.coming + incoming.on_site)::integer incoming_quantity,
      floor(incoming.on_site)::integer arrived_not_entered
    from public.supplier_incoming_products_internal(v_authority.tenant_id) incoming
  ), candidates as materialized (
    select product.id entity_id, product.name, product.sku,
      coalesce(product.category_name, product.category) category,
      case when coalesce(product.is_set, false)
        then public.get_full_sets_count(product.id)
        else coalesce(product.stock_quantity, product.inventory_qty, 0)
      end stock,
      greatest(coalesce(product.min_stock_level, 0), 0) minimum_stock,
      coalesce(product.is_set, false) is_set,
      product.updated_at,
      concat_ws(' ', product.name, product.sku, product.brand,
        product.category_name, product.category) searchable
    from public.products product
    where product.tenant_id = v_authority.tenant_id
      and product.is_active is true
      and coalesce(product.track_stock, true) is true
      and coalesce(product.is_service, false) is false
      and coalesce(product.purchase_treatment, 'inventory') = 'inventory'
  ), classified as materialized (
    select candidate.*, 
      case when candidate.stock <= 0 then 'out_of_stock' else 'low_stock' end risk,
      floor(coalesce(demanda.units, 0))::integer sold_recently,
      coalesce(en_camino.incoming_quantity, 0) incoming_quantity,
      coalesce(en_camino.arrived_not_entered, 0) arrived_not_entered,
      ultimo_proveedor.supplier_name
    from candidates candidate
      left join demanda on demanda.product_id = candidate.entity_id
      left join en_camino on en_camino.product_id = candidate.entity_id
      left join ultimo_proveedor on ultimo_proveedor.product_id = candidate.entity_id
    where candidate.stock <= 0 or candidate.stock <= candidate.minimum_stock
  ), matched as materialized (
    select classified.*,
      -- Para llegar al mínimo, o un mes de lo que se movió, lo que sea mayor,
      -- menos lo que ya viene.
      greatest(
        greatest(
          classified.minimum_stock - classified.stock,
          ceil(classified.sold_recently / 3.0)::integer
        ) - classified.incoming_quantity,
        0
      ) suggested_order
    from classified
    where (p_risk = 'any' or classified.risk = p_risk)
      and (v_query is null or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          classified.searchable
        )) = 0
      ))
  ), page as (
    -- El corte va ANTES de construir el resultado. Contando por ventana, el
    -- plan tenía que materializar, ordenar y numerar las 1.013 filas en cada
    -- llamada; en producción eso subió de ~400 ms a 2.5 s y una llamada murió
    -- a los 5.003 ms con `tool_source_unavailable`. El total se cuenta aparte,
    -- que es una agregación sin orden sobre el mismo CTE ya materializado.
    select matched.entity_id, matched.name, matched.sku, matched.category,
      matched.stock, matched.minimum_stock, matched.risk, matched.is_set,
      matched.updated_at, matched.sold_recently, matched.suggested_order,
      matched.incoming_quantity, matched.arrived_not_entered,
      matched.supplier_name
    from matched
    order by
      case when matched.sold_recently > 0 then 0 else 1 end,
      case matched.risk when 'out_of_stock' then 0 else 1 end,
      matched.sold_recently desc,
      matched.stock,
      matched.minimum_stock desc,
      matched.updated_at desc nulls last,
      matched.name,
      matched.entity_id
    limit p_limit
  )
  select
    (
      select coalesce(jsonb_agg(jsonb_build_object(
        'entityId', page.entity_id,
        'name', public.assistant_truncate_utf8_internal_v1(page.name, 160),
        'sku', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(page.sku, ''), 80), ''),
        'category', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(page.category, ''), 100), ''),
        'stock', page.stock,
        'minimumStock', page.minimum_stock,
        'risk', page.risk,
        'isSet', page.is_set,
        'updatedAt', page.updated_at,
        'soldRecently', page.sold_recently,
        'suggestedOrder', page.suggested_order,
        'incomingQuantity', page.incoming_quantity,
        'arrivedNotEntered', page.arrived_not_entered,
        'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(page.supplier_name, ''), 120), '')
      )), '[]'::jsonb)
      from page
    ),
    (select count(*) from matched)
  into v_items, v_total;

  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > p_limit, v_total
  );
end;
$function$;

-- La fila del recibo de la herramienta nueva. Cuerpo vivo del 2026-12-16.
CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

revoke all on function public.supplier_order_json_internal(public.supplier_orders) from public, anon, authenticated, service_role;
revoke all on function public.supplier_incoming_products_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.products_incoming_v1() from public, anon, authenticated, service_role;
revoke all on function public.assistant_list_incoming_orders_v1(integer) from public, anon, authenticated, service_role;
revoke all on function public.assistant_find_inventory_risks_v2(text, text, integer) from public, anon, authenticated, service_role;
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.supplier_incoming_products_internal(uuid) to service_role;
grant execute on function public.products_incoming_v1() to authenticated;
grant execute on function public.assistant_list_incoming_orders_v1(integer) to authenticated;
grant execute on function public.assistant_find_inventory_risks_v2(text, text, integer) to authenticated;

comment on function public.assistant_list_incoming_orders_v1(integer) is
  'Lo que viene en camino para el asistente: cada pedido a proveedor sin ingresar, con sus líneas (20261216110000).';
comment on function public.assistant_find_inventory_risks_v2(text, text, integer) is
  'Qué hay que reponer, descontando lo que ya viene en camino (20261216110000).';

commit;
