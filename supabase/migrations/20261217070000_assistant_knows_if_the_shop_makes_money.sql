-- El asistente sabe si el negocio gana o pierde, y hasta qué día están al día
-- los libros (dueño, 2026-12-16: «puedes ver el análisis financiero que le pedí
-- al agente y decirme si es preciso?»).
--
-- Cada cifra de ese análisis estaba bien y la conclusión, «la caja está sana»,
-- no se podía sacar: ninguna herramienta restaba el arriendo ni los sueldos, y
-- ninguna decía hasta qué día llegaba la última cartola. Además llamaba
-- «esperando que el cliente apruebe» a presupuestos ya terminados, y sumaba
-- aparte lo que cobran los trabajos, que ya va dentro de lo que deben.
--
-- `business_result_internal` es la cuenta del mes: lo vendido sin IVA, lo que
-- costó, el arriendo, los sueldos y el resto. Lo que nadie ha anotado se estima
-- y se dice: el arriendo, con el último anotado; los sueldos, con las horas
-- marcadas por su valor. Los ajustes de inventario van aparte, porque no son
-- plata de ese mes. Nada se escribe: es una lectura.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217070000_assistant_knows_if_the_shop_makes_money.sql

begin;

create or replace function public.business_result_internal(p_tenant_id uuid, p_months integer, p_now timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_zone text;
  v_today date;
  v_month date;
  v_from date;
  v_day date;
  v_clearing uuid[];
  v_books jsonb;
  v_rows jsonb;
begin
  select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') into strict v_zone
    from public.tenants t where t.id = p_tenant_id;
  v_today := (p_now at time zone v_zone)::date;
  v_month := date_trunc('month', v_today)::date;
  -- Siempre seis meses: lo que falta anotar no depende de cuántos se pidan.
  v_from := (v_month - interval '5 months')::date;
  -- La misma altura del mes anterior; el 31 se compara con su último día.
  v_day := least((v_today - interval '1 month')::date, v_month - 1);

  select coalesce(array_agg(distinct terminal.clearing_account_id), '{}') into v_clearing
    from public.payment_terminal_profiles terminal
   where terminal.tenant_id = p_tenant_id and terminal.clearing_account_id is not null;

  with month as (
    select m::date as starts, (m + interval '1 month')::date - 1 as ends
      from generate_series(v_from::timestamp, v_month::timestamp, interval '1 month') m
  ), line as materialized (
    select date_trunc('month', entry.entry_date::timestamp)::date as starts, account.category, account.code,
           coalesce(posting.credit_amount, 0) - coalesce(posting.debit_amount, 0) as net
      from public.journal_lines posting
      join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
      join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
     where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and account.type in ('income', 'expense')
       -- Un año más atrás, sólo para encontrar el último arriendo anotado.
       and entry.entry_date between (v_from - interval '12 months')::date and v_today
  ), booked as (
    select line.starts,
           coalesce(sum(net) filter (where category = 'operatingIncome'), 0) as sales,
           -coalesce(sum(net) filter (where category = 'costOfGoodsSold'), 0) as goods,
           -coalesce(sum(net) filter (where code like '6201%'), 0) as rent,
           -coalesce(sum(net) filter (where code like '6101%' or code like '6102%' or code like '6104%'), 0) as wages,
           -- Sobrantes y faltantes del conteo y de la bodega contra los libros.
           coalesce(sum(net) filter (where code in ('4203', '6198')), 0) as stock,
           coalesce(sum(net), 0) as total
      from line group by line.starts
  ), clocked as (
    select date_trunc('month', shift.check_in at time zone v_zone)::date as starts,
           sum(shift.worked_hours * person.hourly_rate) as pay
      from public.attendances shift
      join public.employees person on person.id = shift.employee_id and person.tenant_id = shift.tenant_id
     where shift.tenant_id = p_tenant_id and shift.worked_hours > 0 and person.hourly_rate > 0
       and shift.check_in >= v_from::timestamp at time zone v_zone and shift.check_in <= p_now
     group by 1
  ), sold as (
    select date_trunc('month', day.on_day::timestamp)::date as starts, sum(day.total) as amount,
           sum(day.total) filter (where day.on_day <= v_day) as same_point
      from (select (invoice.date at time zone v_zone)::date as on_day, invoice.total
              from public.sales_invoices invoice
             where invoice.tenant_id = p_tenant_id and invoice.date >= v_from::timestamp at time zone v_zone
               and lower(coalesce(invoice.status, '')) not in ('draft', 'borrador', 'cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada')) day
     where day.on_day <= v_today group by 1
  ), paid as (
    select date_trunc('month', day.on_day::timestamp)::date as starts, sum(day.amount) as amount,
           sum(day.amount) filter (where day.on_day <= v_day) as same_point
      from (select (payment.date at time zone v_zone)::date as on_day, payment.amount
              from public.sales_payments payment
             where payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount > 0
               and payment.date >= v_from::timestamp at time zone v_zone) day
     where day.on_day <= v_today group by 1
  ), part as (
    select month.starts, month.ends, month.starts = v_month and month.ends > v_today as partial,
           coalesce(booked.sales, 0) as sales, coalesce(booked.goods, 0) as goods,
           coalesce(booked.rent, 0) as rent_booked, coalesce(booked.wages, 0) as wages_booked,
           coalesce(booked.stock, 0) as stock, coalesce(booked.total, 0) as total,
           coalesce(clocked.pay, 0) as pay,
           (select last.rent from booked last where last.rent > 0 and last.starts <= month.starts order by last.starts desc limit 1) as last_rent,
           coalesce(sold.amount, 0) as invoiced, coalesce(paid.amount, 0) as collected
      from month
      left join booked on booked.starts = month.starts
      left join clocked on clocked.starts = month.starts
      left join sold on sold.starts = month.starts
      left join paid on paid.starts = month.starts
  ), judged as (
    select part.*,
           -- El arriendo es del mes entero: en el que va corriendo cuentan sus días.
           coalesce(nullif(part.rent_booked, 0), part.last_rent, 0)
             * case when part.partial then (v_today - part.starts + 1)::numeric / (part.ends - part.starts + 1) else 1 end as rent,
           case when part.rent_booked > 0 then 'booked' when part.last_rent > 0 then 'estimated' else 'unknown' end as rent_source,
           -- Los sueldos se anotan al pagarlos, con unos días de desfase: con
           -- más de la mitad del mes en los libros, los libros mandan.
           case when part.pay > 0 and part.wages_booked < part.pay * 0.6 then part.pay else part.wages_booked end as wages,
           case when part.pay > 0 and part.wages_booked < part.pay * 0.6 then 'estimated'
                when part.wages_booked > 0 then 'booked' else 'unknown' end as wages_source,
           -- Lo demás: lo que queda del resultado de los libros.
           part.sales - part.goods - part.rent_booked - part.wages_booked + part.stock - part.total as other
      from part
  )
  select jsonb_agg(jsonb_build_object(
           'month', to_char(judged.starts, 'YYYY-MM'),
           'through', to_char(least(judged.ends, v_today), 'YYYY-MM-DD'),
           'partial', judged.partial,
           'invoiced', round(judged.invoiced), 'collected', round(judged.collected),
           'netSales', round(judged.sales), 'goodsCost', round(judged.goods),
           'rent', round(judged.rent), 'rentSource', judged.rent_source,
           'wages', round(judged.wages), 'wagesSource', judged.wages_source,
           'otherExpenses', round(judged.other),
           'result', round(judged.sales - judged.goods - judged.rent - judged.wages - judged.other),
           'stockCorrections', round(judged.stock)
         ) order by judged.starts desc) filter (where judged.starts > (v_month - make_interval(months => p_months))::date),
         jsonb_build_object(
           'invoicedSamePointLastMonth', round(coalesce((select sold.same_point from sold where sold.starts = (v_month - interval '1 month')::date), 0)),
           'collectedSamePointLastMonth', round(coalesce((select paid.same_point from paid where paid.starts = (v_month - interval '1 month')::date), 0)),
           'unbookedCosts', round(coalesce(sum(judged.rent) filter (where judged.rent_source = 'estimated'), 0)
             + coalesce(sum(judged.wages - judged.wages_booked) filter (where judged.wages_source = 'estimated'), 0)))
    into v_rows, v_books
    from judged;

  v_books := v_books || jsonb_build_object(
    'bankStatementThrough', (select to_char(max(movement.booking_date), 'YYYY-MM-DD')
      from public.bank_statement_rows movement where movement.tenant_id = p_tenant_id and movement.booking_date <= v_today));

  v_books := v_books || (select jsonb_build_object(
      'lastCardDepositOn', to_char(max(entry.entry_date) filter (where posting.credit_amount > 0), 'YYYY-MM-DD'),
      'cardDepositsPending', round(coalesce(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0)), 0)))
    from public.journal_lines posting
    join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
   where posting.tenant_id = p_tenant_id and posting.account_id = any (v_clearing)
     and lower(entry.status) = 'posted' and entry.entry_date <= v_today);

  -- Lo que deben por una bici que sigue en el taller se cobra al entregarla: no
  -- es una deuda, y ya va dentro de lo por cobrar.
  v_books := v_books || (select jsonb_build_object(
      'owedByBikesInWorkshop', round(coalesce(sum(greatest(active.billed_total - active.billed_paid, 0)), 0)),
      'quotesAwaiting', count(*) filter (where waiting.yes),
      'quotesAwaitingAmount', round(coalesce(sum(active.proposal_total) filter (where waiting.yes), 0)))
    from public.workshop_active_jobs_internal_v1(p_tenant_id) active
    join public.mechanic_jobs job on job.id = active.job_id and job.tenant_id = p_tenant_id
   cross join lateral (select active.workflow_kind = 'quotation' and active.proposal_total > 0 and job.quotation_status = 'pending'
     and upper(coalesce(job.status, '')) = any (public.chat_review_waiting_statuses_internal(p_tenant_id)) as yes) waiting);

  -- Parado es lo que lleva más de un año sin venderse. Lo vendido de una ficha
  -- unida cuenta para la que quedó.
  v_books := v_books || (
    with last_sale as (
      select coalesce(item.merged_into_product_id, item.id) as product_id, max(coalesce(movement.date, movement.created_at)) as at
        from public.stock_movements movement
        join public.products item on item.id = movement.product_id and item.tenant_id = movement.tenant_id
       where movement.tenant_id = p_tenant_id and movement.movement_type in ('sale', 'sales_invoice')
       group by 1
    )
    select jsonb_build_object('idleStockProducts', count(*), 'idleStockCost', round(coalesce(sum(item.inventory_qty * coalesce(item.cost, 0)), 0)))
      from public.products item
      left join last_sale on last_sale.product_id = item.id
     where item.tenant_id = p_tenant_id and item.is_active and not coalesce(item.is_service, false) and coalesce(item.track_stock, true)
       and item.inventory_qty > 0 and item.created_at < p_now - interval '1 year'
       and coalesce(last_sale.at, '-infinity') < p_now - interval '1 year');

  return jsonb_build_object('months', coalesce(v_rows, '[]'::jsonb), 'books', v_books);
end;
$$;

comment on function public.business_result_internal(uuid, integer, timestamptz) is
  'Si el negocio gana o pierde, mes a mes, con arriendo y sueldos estimados cuando nadie los anotó, y hasta qué día están al día los libros. Sólo lee.';

-- Lo mismo para el asistente: una fila por mes, del más nuevo al más viejo. El
-- estado de los libros va sólo en la primera.
create or replace function public.assistant_business_result_v1(p_months integer)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $$
declare
  v_tenant uuid;
  v_result jsonb;
  v_blank jsonb;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.accounting') authority;
  if p_months is null or p_months not between 1 and 6 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_result := public.business_result_internal(v_tenant, p_months, statement_timestamp());
  select jsonb_object_agg(key, null::text) into v_blank from jsonb_object_keys(v_result->'books') key;
  return public.assistant_tool_envelope_internal_v1(v_tenant, (
    select jsonb_agg(row_item.item || case when row_item.n = 1 then v_result->'books' else v_blank end order by row_item.n)
      from jsonb_array_elements(v_result->'months') with ordinality row_item(item, n)), false);
end;
$$;

comment on function public.assistant_business_result_v1(integer) is
  'El resultado del negocio por mes para el asistente, con el estado de los libros en la primera fila.';

-- Los recibos: una herramienta nueva (cuerpo de 20261216220000).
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
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
    ('find_inventory_risks', 'read', 'allowed', 10),
    ('list_recent_expenses', 'read', 'allowed', 10),
    ('analyze_business_result', 'read', 'allowed', 6),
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

revoke all on function public.business_result_internal(uuid, integer, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.assistant_business_result_v1(integer) from public, anon, authenticated, service_role;
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.assistant_business_result_v1(integer) to authenticated;

commit;
