-- Vuelta atrás de 20261216110000_incoming_orders_where_buying_is_decided: los dos
-- cuerpos anteriores y sin las cuatro funciones nuevas. Primero se vuelve al
-- gateway anterior del asistente: el nuevo las llama.
begin;
set local lock_timeout = '5s';

drop function if exists public.assistant_find_inventory_risks_v2(text, text, integer);
drop function if exists public.assistant_list_incoming_orders_v1(integer);
drop function if exists public.products_incoming_v1();
drop function if exists public.supplier_incoming_products_internal(uuid);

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
             'product_id', l.product_id, 'product_name', p.name, 'sku', p.sku)) order by l.line_no) as data
      from public.supplier_order_lines l
      left join public.products p on p.id = l.product_id and p.tenant_id = l.tenant_id
     where l.order_id = (p_order).id
  ), erp_lines as (
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'code', pil.product_sku_snapshot, 'description', pil.description, 'quantity', pil.quantity,
             'unit_net', pil.unit_cost, 'line_net', pil.net_amount,
             'product_id', pil.product_id, 'product_name', p.name, 'sku', p.sku)) order by pil.line_number) as data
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
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;

commit;
