-- El mes, cerrado y explicado (2026-12-17).
--
-- El resultado del negocio existía en el asistente y en un informe de cuentas: había
-- que saber preguntarlo, y nadie decía por qué un mes quedó distinto del otro ni qué
-- faltaba para creerle.
--
-- Qué hace:
--   1. `business_result_internal` llega a dos años. Pasar stock a consumible del taller
--      deja de contar como costo de lo vendido ese mes: es un ajuste de la bodega,
--      como los conteos. Y lo vendido ya no lleva el IVA de lo cobrado con tarjeta sin
--      factura, que se paga igual.
--   2. `month_details_internal`: cada parte del mes por dentro (qué se vendió, a quién
--      se le pagó, en qué se gastó).
--   3. `month_checks_internal`: lo que falta para creerle al mes: la cartola, lo que el
--      banco muestra y nadie explicó, la caja, el IVA, lo que deben.
--   4. `month_closings`: el mes se cierra solo cuando la cartola lo cubre y están sus
--      sueldos y su arriendo. Cerrar no bloquea nada: guarda las cifras, y lo que se
--      anote después en ese mes se ve como un cambio.
--   5. `month_review_v1`: todo eso en una lectura, y en «Hoy» el aviso del mes que cerró.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- 1. El resultado de cada mes (cuerpos de 20261217220000 y 20261217090000)
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.business_result_internal(p_tenant_id uuid, p_months integer, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_zone text;
  v_today date;
  v_month date;
  v_from date;
  v_day date;
  v_clearing uuid[];
  v_books jsonb;
  v_rows jsonb;
  v_taxes jsonb;
begin
  select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') into strict v_zone
    from public.tenants t where t.id = p_tenant_id;
  v_today := (p_now at time zone v_zone)::date;
  v_month := date_trunc('month', v_today)::date;
  -- Seis meses como mínimo, y lo que falta anotar mira siempre los últimos seis:
  -- no depende de cuántos se pidan.
  v_from := (v_month - make_interval(months => greatest(least(p_months, 24), 6) - 1))::date;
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
           -- Pasar stock a consumible o corregir la apertura es de la bodega: no es
           -- lo que costó lo vendido ese mes (20261218013000).
           coalesce(entry.source_module, '') in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement') as warehouse,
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
           -coalesce(sum(net) filter (where category = 'costOfGoodsSold' and not warehouse), 0) as goods,
           -coalesce(sum(net) filter (where code like '6201%'), 0) as rent,
           -coalesce(sum(net) filter (where code like '6101%' or code like '6102%' or code like '6104%'), 0) as wages,
           -- Sobrantes y faltantes del conteo y de la bodega contra los libros.
           coalesce(sum(net) filter (where code in ('4203', '6198') or warehouse), 0) as stock,
           coalesce(sum(net), 0) as total
      from line group by line.starts
  ), taxed as (
    -- De lo cobrado con tarjeta el banco le informa al SII, aunque la venta no
    -- tenga su factura: ese IVA se paga y el libro lo tenía como vendido.
    select vat.month as starts, greatest(vat.debit - coalesce((
             select sum(posting.credit_amount - posting.debit_amount)
               from public.journal_lines posting
               join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
               join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
              where posting.tenant_id = p_tenant_id and account.code = '2150' and entry.status = 'posted'
                and entry.source_module in ('sales_invoices', 'sales_credit_notes', 'sales_payments')
                and entry.entry_date between vat.month and least((vat.month + interval '1 month')::date - 1, v_today)), 0), 0) as hidden
      from public.vat_months_internal(p_tenant_id, v_from, v_month, p_now) vat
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
               and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)) day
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
           -- Menos de cien pesos es redondeo.
           case when taxed.hidden >= 100 then round(taxed.hidden) else 0 end as card_vat,
           coalesce(clocked.pay, 0) as pay,
           (select last.rent from booked last where last.rent > 0 and last.starts <= month.starts order by last.starts desc limit 1) as last_rent,
           coalesce(sold.amount, 0) as invoiced, coalesce(paid.amount, 0) as collected
      from month
      left join booked on booked.starts = month.starts
      left join taxed on taxed.starts = month.starts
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
           'netSales', round(judged.sales - judged.card_vat), 'goodsCost', round(judged.goods),
           'rent', round(judged.rent), 'rentSource', judged.rent_source,
           'wages', round(judged.wages), 'wagesSource', judged.wages_source,
           'otherExpenses', round(judged.other),
           'result', round(judged.sales - judged.card_vat - judged.goods - judged.rent - judged.wages - judged.other),
           'stockCorrections', round(judged.stock)
         ) order by judged.starts desc) filter (where judged.starts > (v_month - make_interval(months => p_months))::date),
         jsonb_build_object(
           'invoicedSamePointLastMonth', round(coalesce((select sold.same_point from sold where sold.starts = (v_month - interval '1 month')::date), 0)),
           'collectedSamePointLastMonth', round(coalesce((select paid.same_point from paid where paid.starts = (v_month - interval '1 month')::date), 0)),
           'unbookedCosts', round(coalesce(sum(judged.rent) filter (where judged.rent_source = 'estimated' and judged.starts > (v_month - interval '6 months')::date), 0)
             + coalesce(sum(judged.wages - judged.wages_booked)
             filter (where judged.wages_source = 'estimated' and judged.starts > (v_month - interval '6 months')::date), 0))),
         coalesce(jsonb_object_agg(to_char(judged.starts, 'YYYY-MM'), judged.card_vat) filter (where judged.card_vat > 0), '{}'::jsonb)
    into v_rows, v_books, v_taxes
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

  -- El IVA de las tarjetas va aparte: las filas del mes las lee también el
  -- asistente, que espera las claves de siempre.
  return jsonb_build_object('months', coalesce(v_rows, '[]'::jsonb), 'books', v_books, 'cardVat', v_taxes);
end;
$function$;

CREATE OR REPLACE FUNCTION public.business_result_cut_internal(p_tenant_id uuid, p_by text, p_from date, p_to date, p_filters jsonb, p_limit integer, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  -- Desde el primer mes del tramo, hasta dos años.
  v_result jsonb := public.business_result_internal(p_tenant_id,
    least(greatest((extract(year from v_today)::integer * 12 + extract(month from v_today)::integer)
                   - (extract(year from p_from)::integer * 12 + extract(month from p_from)::integer) + 1, 6), 24), p_now);
  v_months jsonb := v_result->'months';
  v_first text := to_char(p_from, 'YYYY-MM');
  v_last text := to_char(p_to, 'YYYY-MM');
  v_filters jsonb := case when jsonb_typeof(p_filters) = 'array' then p_filters else '[]'::jsonb end;
  v_part text := (select one->>'key' from jsonb_array_elements(v_filters) one where one->>'by' = 'part' limit 1);
  v_account uuid := (select case when one->>'key' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then (one->>'key')::uuid end
                       from jsonb_array_elements(v_filters) one where one->>'by' = 'account' limit 1);
  v_limit integer := least(greatest(coalesce(p_limit, 12), 1), 62);
  v_month jsonb;
  v_starts date;
  v_ends date;
  v_rows jsonb;
  v_inner jsonb;
  v_total numeric;
  v_card numeric;
  v_base jsonb;
  v_name text;
begin
  -- El último mes del tramo: las partes son de un mes.
  select one into v_month from jsonb_array_elements(v_months) one where one->>'month' between v_first and v_last order by one->>'month' desc limit 1;
  v_starts := to_date((v_month->>'month') || '-01', 'YYYY-MM-DD');
  v_ends := (v_month->>'through')::date;
  v_base := jsonb_build_object('measure', 'result', 'by', p_by, 'split', null, 'today', to_char(v_today, 'YYYY-MM-DD'), 'compare', 'none',
    'start', to_char(coalesce(v_starts, p_from), 'YYYY-MM-DD'), 'end', to_char(coalesce(v_ends, least(p_to, v_today)), 'YYYY-MM-DD'),
    'previousStart', null, 'previousEnd', null, 'previousPeriod', null, 'previousTotal', null, 'filters', '[]'::jsonb, 'series', '[]'::jsonb,
    'rows', '[]'::jsonb, 'total', 0, 'count', 0, 'restGroups', 0, 'restValue', 0, 'records', '[]'::jsonb, 'next', '[]'::jsonb);

  if p_by = 'month' then
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', one->>'month', 'label', public.business_cut_time_label_internal('month', one->>'month', false),
             'value', (one->>'result')::numeric, 'count', 1, 'opens', true,
             'partial', nullif((one->>'partial')::boolean, false),
             'estimated', nullif(one->>'rentSource' <> 'booked' or one->>'wagesSource' <> 'booked', false))) order by one->>'month'), '[]'::jsonb),
           coalesce(sum((one->>'result')::numeric), 0), to_date(min(one->>'month') || '-01', 'YYYY-MM-DD')
      into v_rows, v_total, v_starts
      from jsonb_array_elements(v_months) one where one->>'month' between v_first and v_last;
    return v_base || jsonb_build_object('start', to_char(coalesce(v_starts, p_from), 'YYYY-MM-DD'), 'rows', v_rows, 'total', v_total, 'count', jsonb_array_length(v_rows),
      'next', public.business_cut_choices_internal('next', 'result', 'month', '[]'::jsonb, 31));
  end if;
  if v_month is null then
    return v_base;
  end if;

  if p_by = 'part' then
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', part.key, 'label', part.label, 'value', part.value, 'count', 1, 'opens', true, 'estimated', part.guessed)) order by part.n)
      into v_rows
      from (values (1, 'sales', 'Vendido sin IVA', (v_month->>'netSales')::numeric, null::boolean),
                   (2, 'goods', 'Mercadería', -(v_month->>'goodsCost')::numeric, null),
                   (3, 'wages', 'Sueldos', -(v_month->>'wages')::numeric, nullif(v_month->>'wagesSource' = 'estimated', false)),
                   (4, 'rent', 'Arriendo', -(v_month->>'rent')::numeric, nullif(v_month->>'rentSource' = 'estimated', false)),
                   (5, 'other', 'Otros gastos', -(v_month->>'otherExpenses')::numeric, null)) part(n, key, label, value, guessed)
     where part.value <> 0 or part.key = 'sales';
    return v_base || jsonb_build_object('rows', v_rows, 'total', (v_month->>'result')::numeric, 'count', jsonb_array_length(v_rows),
      'partial', (v_month->>'partial')::boolean, 'next', public.business_cut_choices_internal('next', 'result', 'part', '[]'::jsonb, 31));
  end if;

  if v_part is null or v_part not in ('sales', 'goods', 'wages', 'rent', 'other') then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  v_name := case v_part when 'sales' then 'Vendido sin IVA' when 'goods' then 'Mercadería' when 'wages' then 'Sueldos' when 'rent' then 'Arriendo' else 'Otros gastos' end;
  v_base := v_base || jsonb_build_object('filters', jsonb_build_array(jsonb_build_object('by', 'part', 'key', v_part, 'label', v_name, 'found', true)));

  if p_by = 'record' then
    -- Los movimientos de la cuenta; el que nació de un gasto abre ese gasto.
    select v_base || jsonb_build_object(
        'filters', v_base->'filters' || jsonb_build_array(jsonb_build_object('by', 'account', 'key', v_account, 'label', coalesce(max(one.account_name), v_name), 'found', count(*) > 0)),
        'total', coalesce(sum(one.value), 0), 'count', count(*),
        'restGroups', count(*) filter (where one.n > v_limit), 'restValue', coalesce(sum(one.value) filter (where one.n > v_limit), 0),
        'records', coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', one.kind, 'id', one.id, 'title', one.title, 'detail', one.detail,
          'at', to_char(one.on_day, 'YYYY-MM-DD'), 'value', one.value)) order by one.n) filter (where one.n <= v_limit), '[]'::jsonb))
      into v_inner
      from (select case when expense.id is null then 'journal_entry' else 'expense' end as kind, coalesce(expense.id, entry.id) as id, account.name as account_name,
                   coalesce(nullif(btrim(expense.supplier_name), ''), account.name) as title,
                   public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(expense.notes), ''), nullif(btrim(entry.description), '')), 160) as detail,
                   entry.entry_date as on_day, round(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0))) as value,
                   row_number() over (order by entry.entry_date desc, entry.id) as n
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
              left join public.expenses expense on expense.tenant_id = posting.tenant_id and entry.source_module = 'expenses' and expense.expense_number = entry.source_reference
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and posting.account_id = v_account
               and entry.entry_date between v_starts and v_ends
             group by entry.id, entry.entry_date, entry.description, expense.id, expense.supplier_name, expense.notes, account.name) one;
    return v_inner;
  end if;

  -- El detalle de una parte, en positivo.
  if v_part in ('sales', 'goods') then
    v_inner := public.business_cut_internal(p_tenant_id, case v_part when 'sales' then 'net' else 'goods' end, 'category', null, v_starts, v_ends, '[]'::jsonb, 'none', v_limit, p_now);
    -- Lo que está en los libros y no en una venta: un flete, un insumo cargado al
    -- comprarlo, o al revés. Con esa fila, lo de adentro suma lo de afuera (menos
    -- de diez pesos es redondeo).
    v_total := (v_month->>case v_part when 'sales' then 'netSales' else 'goodsCost' end)::numeric - (v_inner->>'total')::numeric;
    v_card := case v_part when 'sales' then coalesce((v_result->'cardVat'->>(v_month->>'month'))::numeric, 0) else 0 end;
    if v_card > 0 then
      v_total := v_total + v_card;
      v_inner := jsonb_set(v_inner, '{rows}', v_inner->'rows' || jsonb_build_array(jsonb_build_object('key', 'card_vat',
        'label', 'IVA de ventas con tarjeta', 'value', -v_card, 'count', 1, 'opens', false)));
    end if;
    if abs(v_total) >= 10 then
      v_inner := jsonb_set(v_inner, '{rows}', v_inner->'rows' || jsonb_build_array(jsonb_build_object('key', 'books',
        'label', case v_part when 'sales' then 'Ajustes de los libros' else 'Compras directas y ajustes' end, 'value', v_total, 'count', 1, 'opens', false)));
    end if;
  elsif v_part = 'wages' and v_month->>'wagesSource' = 'estimated' then
    v_inner := public.business_cut_internal(p_tenant_id, 'wages', 'person', null, v_starts, v_ends, '[]'::jsonb, 'none', v_limit, p_now);
  elsif v_part = 'rent' and (v_month->>'rentSource' = 'estimated' or (v_month->>'partial')::boolean) then
    -- El mes que va corriendo lleva el arriendo de sus días, no el mes entero.
    v_inner := jsonb_build_object('rows', jsonb_build_array(jsonb_build_object('key', 'rent', 'label',
      case when v_month->>'rentSource' = 'estimated' then 'Según el último arriendo anotado' else 'Lo que va del mes' end, 'value', (v_month->>'rent')::numeric, 'count', 1, 'opens', false)));
  else
    select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('key', one.key, 'label', one.label, 'value', one.value, 'count', one.many, 'opens', true, 'kind', 'account') order by one.value desc, one.label), '[]'::jsonb))
      into v_inner
      from (select account.id::text as key, public.assistant_truncate_utf8_internal_v1(account.name, 90) as label,
                   round(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0))) as value, count(distinct entry.id) as many
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and account.type in ('income', 'expense')
               and entry.entry_date between v_starts and v_ends
               and case v_part when 'rent' then account.code like '6201%'
                               when 'wages' then account.code like '6101%' or account.code like '6102%' or account.code like '6104%'
                               else coalesce(account.category, '') not in ('operatingIncome', 'costOfGoodsSold') and account.code not in ('4203', '6198')
                                    and coalesce(entry.source_module, '') not in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement')
                                    and account.code not like '6201%' and account.code not like '6101%' and account.code not like '6102%' and account.code not like '6104%' end
             group by account.id, account.name) one
     where one.value <> 0;
  end if;
  return v_base || jsonb_build_object(
    'rows', v_inner->'rows', 'restGroups', coalesce((v_inner->>'restGroups')::integer, 0), 'restValue', coalesce((v_inner->>'restValue')::numeric, 0),
    'total', case v_part when 'sales' then (v_month->>'netSales')::numeric when 'goods' then (v_month->>'goodsCost')::numeric
      when 'wages' then (v_month->>'wages')::numeric when 'rent' then (v_month->>'rent')::numeric else (v_month->>'otherExpenses')::numeric end,
    'count', jsonb_array_length(v_inner->'rows'),
    'next', public.business_cut_choices_internal('next', 'result', 'detail', v_base->'filters', 31));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2. Cada parte por dentro
-- ---------------------------------------------------------------------------

-- Recibe el mes tal como lo entrega `business_result_internal`. Los montos van en
-- positivo, como se leen: lo vendido, lo pagado.
create or replace function public.month_details_internal(p_tenant_id uuid, p_month jsonb, p_now timestamptz default now())
returns table (part text, key text, label text, value numeric)
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_starts date := to_date((p_month->>'month') || '-01', 'YYYY-MM-DD');
  v_ends date := (p_month->>'through')::date;
  v_part text;
  v_cut jsonb;
  v_left numeric;
begin
  if p_month is null then return; end if;
  -- Lo vendido y lo que costó, por grupo. Lo que está en los libros y no en una
  -- venta va en su propia fila: lo de adentro suma lo de afuera.
  foreach v_part in array array['sales', 'goods'] loop
    v_cut := public.business_cut_internal(p_tenant_id, case v_part when 'sales' then 'net' else 'goods' end, 'group', null,
               v_starts, v_ends, '[]'::jsonb, 'none', 20, p_now);
    return query select v_part, one->>'key', one->>'label', round((one->>'value')::numeric)
      from jsonb_array_elements(v_cut->'rows') one where round((one->>'value')::numeric) <> 0;
    -- Lo que se cobró con tarjeta y va al SII: ya viene restado de lo vendido.
    if v_part = 'sales' and coalesce((p_month->>'cardVat')::numeric, 0) > 0 then
      part := v_part; key := 'card_vat'; label := 'IVA de ventas con tarjeta'; value := -(p_month->>'cardVat')::numeric;
      return next;
    end if;
    v_left := (p_month->>case v_part when 'sales' then 'netSales' else 'goodsCost' end)::numeric
              + case v_part when 'sales' then coalesce((p_month->>'cardVat')::numeric, 0) else 0 end
              - coalesce((select sum(round((one->>'value')::numeric)) from jsonb_array_elements(v_cut->'rows') one), 0);
    -- Menos de cien pesos es redondeo.
    if abs(v_left) >= 100 then
      part := v_part; key := 'books'; label := case v_part when 'sales' then 'Ventas sin registrar' else 'Consumibles y ajustes de costo' end; value := v_left;
      return next;
    end if;
  end loop;

  if p_month->>'wagesSource' = 'estimated' then
    v_cut := public.business_cut_internal(p_tenant_id, 'wages', 'person', null, v_starts, v_ends, '[]'::jsonb, 'none', 20, p_now);
    return query select 'wages'::text, one->>'key', one->>'label', round((one->>'value')::numeric)
      from jsonb_array_elements(v_cut->'rows') one where round((one->>'value')::numeric) <> 0;
  end if;

  return query
    select one.part, one.id::text, one.name, one.amount
      from (select case when account.code like '6201%' then 'rent'
                        when account.code like '6101%' or account.code like '6102%' or account.code like '6104%' then 'wages'
                        else 'other' end as part, account.id,
                   regexp_replace(btrim(account.name), '^(salario|sueldo)s?\s*[-·:]\s*', '', 'i') as name,
                   round(sum(coalesce(posting.debit_amount, 0) - coalesce(posting.credit_amount, 0))) as amount
              from public.journal_lines posting
              join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
              join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
             where posting.tenant_id = p_tenant_id and lower(entry.status) = 'posted' and account.type in ('income', 'expense')
               and entry.entry_date between v_starts and v_ends
               and coalesce(account.category, '') not in ('operatingIncome', 'costOfGoodsSold') and account.code not in ('4203', '6198')
               and coalesce(entry.source_module, '') not in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement')
             group by account.id, account.code, account.name) one
     where one.amount <> 0 and not (one.part = 'wages' and p_month->>'wagesSource' = 'estimated')
       -- El arriendo que va corriendo o que nadie anotó lo dice su parte.
       and not (one.part = 'rent' and (p_month->>'rentSource' = 'estimated' or (p_month->>'partial')::boolean));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Lo que falta para creerle al mes
-- ---------------------------------------------------------------------------

-- `look`: alguien tiene que mirarlo. `wait`: llega solo, o todavía no vence.
create or replace function public.month_checks_internal(p_tenant_id uuid, p_month jsonb, p_now timestamptz default now())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_starts date := to_date((p_month->>'month') || '-01', 'YYYY-MM-DD');
  v_ends date := (v_starts + interval '1 month')::date - 1;
  v_bank uuid;
  v_through date;
  v_row record;
  v_checks jsonb := '[]'::jsonb;
begin
  select method.account_id into v_bank from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'transfer' and method.account_id is not null
   order by method.is_active desc, method.sort_order limit 1;
  select max(statement.booking_date) into v_through
    from public.bank_statement_rows statement
    join public.bank_statement_imports source on source.id = statement.import_id and source.erp_account_id = v_bank
   where statement.tenant_id = p_tenant_id and statement.booking_date <= v_today;
  if v_through < least(v_ends, v_today - 4) then
    v_checks := v_checks || jsonb_build_object('key', 'statement', 'state', case when v_through < v_today - 10 then 'look' else 'wait' end, 'on', v_through);
  end if;

  -- Lo que el banco muestra y nadie explicó. Dos cartolas que repiten días traen
  -- la misma fila con el mismo saldo: basta con que una esté resuelta.
  select count(*) as many, sum(bank.amount) as amount, min(bank.booking_date) as first_on,
         jsonb_agg(jsonb_build_object('title', public.assistant_truncate_utf8_internal_v1(btrim(bank.title), 120), 'on', bank.booking_date,
           'amount', round(case bank.direction when 'credit' then bank.amount else -bank.amount end)) order by bank.n) filter (where bank.n <= 12) as rows
    into v_row
    from (select statement.booking_date, statement.direction, statement.amount, statement.balance, min(statement.description) as title,
                 row_number() over (order by statement.booking_date, statement.amount desc) as n
            from public.bank_statement_rows statement
            join public.bank_statement_imports source on source.id = statement.import_id and source.erp_account_id = v_bank
           where statement.tenant_id = p_tenant_id and statement.booking_date between v_starts and v_ends
           group by 1, 2, 3, 4
          having not bool_or(
                   exists (select 1 from public.bank_reconciliation_allocations allocation where allocation.row_id = statement.id)
                   or coalesce((select decision.disposition from public.bank_reconciliation_row_decisions decision
                                 where decision.row_id = statement.id order by decision.decided_at desc limit 1), 'pending') not in ('pending', 'held'))) bank;
  if v_row.many > 0 then
    v_checks := v_checks || jsonb_build_object('key', 'bank', 'state', 'look', 'count', v_row.many, 'amount', round(v_row.amount), 'on', v_row.first_on, 'rows', v_row.rows);
  end if;

  -- Lo que faltó en la caja y nadie explicó. Positivo es lo que faltó.
  select round(coalesce(sum(posting.debit_amount - posting.credit_amount), 0)) as amount into v_row
    from public.accounts account
    join public.journal_lines posting on posting.account_id = account.id and posting.tenant_id = account.tenant_id
    join public.journal_entries entry on entry.id = posting.entry_id and entry.tenant_id = posting.tenant_id
   where account.tenant_id = p_tenant_id and account.code = '6199' and entry.status = 'posted'
     and entry.entry_date between v_starts and v_ends;
  if abs(v_row.amount) >= 1000 then
    v_checks := v_checks || jsonb_build_object('key', 'cash', 'state', 'look', 'amount', v_row.amount);
  end if;

  -- Los sueldos y el arriendo que nadie ha anotado.
  if p_month->>'wagesSource' <> 'booked' and not (p_month->>'partial')::boolean then
    v_checks := v_checks || jsonb_build_object('key', 'wages', 'state', 'look');
  end if;
  if p_month->>'rentSource' <> 'booked' and not (p_month->>'partial')::boolean then
    v_checks := v_checks || jsonb_build_object('key', 'rent', 'state', 'look');
  end if;

  -- El IVA de ese mes y los pagos que vencían en él, si no aparecen pagados.
  for v_row in
    select bill.bill_key, bill.kind, bill.amount, bill.due_on, public.bill_title_internal(bill.kind, bill.label, bill.month) as title
      from public.bills_ahead_internal(p_tenant_id, v_ends + 20, p_now) bill
     where (bill.kind = 'vat' and bill.month = v_starts)
        or (bill.kind in ('monthly', 'planned') and bill.due_on between v_starts and v_ends)
     order by bill.due_on, bill.bill_key
  loop
    v_checks := v_checks || jsonb_build_object('key', 'bill', 'state', case when v_row.due_on < v_today - 3 then 'look' else 'wait' end,
      'bill', v_row.bill_key, 'title', v_row.title, 'amount', round(v_row.amount), 'on', v_row.due_on);
  end loop;

  -- Lo que se vendió ese mes y todavía deben.
  select count(*) as many, sum(owed.balance) as amount,
         jsonb_agg(jsonb_build_object('id', owed.id, 'title', coalesce(nullif(btrim(owed.customer_name), ''), 'Cliente'), 'number', owed.invoice_number,
           'on', owed.on_day, 'amount', round(owed.balance)) order by owed.n) filter (where owed.n <= 12) as rows
    into v_row
    from (select invoice.id, invoice.customer_name, invoice.invoice_number, invoice.balance, (invoice.date at time zone v_zone)::date as on_day,
                 row_number() over (order by invoice.balance desc, invoice.date) as n
            from public.sales_invoices invoice
           where invoice.tenant_id = p_tenant_id and invoice.balance > 0 and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
             and invoice.date >= v_starts::timestamp at time zone v_zone and invoice.date < (v_ends + 1)::timestamp at time zone v_zone) owed;
  if v_row.many > 0 then
    v_checks := v_checks || jsonb_build_object('key', 'owed', 'state', 'look', 'count', v_row.many, 'amount', round(v_row.amount), 'rows', v_row.rows);
  end if;
  return v_checks;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. El mes se cierra solo
-- ---------------------------------------------------------------------------

create table if not exists public.month_closings (
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  month date not null,
  -- Las cifras de ese día: contra ellas se ve lo que cambió después.
  figures jsonb not null,
  closed_at timestamptz not null default now(),
  -- Nulo: se cerró solo. Si alguien aceptó un cambio posterior, quién.
  closed_by uuid,
  primary key (tenant_id, month),
  constraint month_closings_month check (extract(day from month) = 1)
);
alter table public.month_closings enable row level security;
drop policy if exists month_closings_read on public.month_closings;
create policy month_closings_read on public.month_closings for select to authenticated
  using (tenant_id = (select public.user_tenant_id()) and (select public.can_manage_tenant_accounting(month_closings.tenant_id)));
revoke all on public.month_closings from anon, authenticated;
grant select on public.month_closings to authenticated;
grant all on public.month_closings to service_role;

create or replace function public.month_figures_internal(p_month jsonb)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_build_object('sales', (p_month->>'netSales')::bigint, 'goods', (p_month->>'goodsCost')::bigint, 'wages', (p_month->>'wages')::bigint,
    'rent', (p_month->>'rent')::bigint, 'other', (p_month->>'otherExpenses')::bigint, 'result', (p_month->>'result')::bigint)
$function$;

-- Cierra cada mes terminado cuando la cartola lo cubre y están sus sueldos y su
-- arriendo, o a los diez días aunque falte algo: lo que llegue después se ve.
create or replace function public.close_months_internal(p_now timestamptz default now())
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant record;
  v_today date;
  v_through date;
  v_closed integer := 0;
  v_many integer;
begin
  for v_tenant in
    select tenant.id, public.workshop_time_zone_internal(tenant.id) as zone from public.tenants tenant where tenant.is_active
  loop
    begin
      v_today := (p_now at time zone v_tenant.zone)::date;
      select max(statement.booking_date) into v_through from public.bank_statement_rows statement
       where statement.tenant_id = v_tenant.id and statement.booking_date <= v_today;
      insert into public.month_closings (tenant_id, month, figures, closed_at)
      select v_tenant.id, ended.month, public.month_figures_internal(ended.one), p_now
        from (select one, to_date((one->>'month') || '-01', 'YYYY-MM-DD') as month, (one->>'through')::date as ends
                from jsonb_array_elements(public.business_result_internal(v_tenant.id, 13, p_now)->'months') one
               where not (one->>'partial')::boolean and (one->>'netSales')::numeric > 0) ended
       where (v_today > ended.ends + 2 and ended.one->>'wagesSource' = 'booked' and ended.one->>'rentSource' = 'booked'
              and (v_through is null or v_through >= ended.ends))
          or v_today > ended.ends + 10
      on conflict (tenant_id, month) do nothing;
      get diagnostics v_many = row_count;
      v_closed := v_closed + v_many;
    exception when others then
      -- Un taller que falla no deja a los demás sin cerrar.
      raise warning 'close_months: % %', v_tenant.id, sqlerrm;
    end;
  end loop;
  return v_closed;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Todo en una lectura
-- ---------------------------------------------------------------------------

create or replace function public.month_review_internal(p_tenant_id uuid, p_month date default null, p_now timestamptz default now())
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_result jsonb := public.business_result_internal(p_tenant_id, 13, p_now);
  v_months jsonb;
  v_name text;
  v_month jsonb;
  v_before jsonb;
  v_starts date;
  v_closing public.month_closings%rowtype;
  v_parts jsonb;
  v_changes jsonb := '[]'::jsonb;
  v_later jsonb := '[]'::jsonb;
begin
  select coalesce(jsonb_agg(one || jsonb_build_object('cardVat', coalesce(v_result->'cardVat'->(one->>'month'), '0'::jsonb)) order by one->>'month'), '[]'::jsonb)
    into v_months
    from jsonb_array_elements(v_result->'months') one
   -- Desde el primer mes con ventas.
   where one->>'month' >= (select min(sold->>'month') from jsonb_array_elements(v_result->'months') sold where (sold->>'netSales')::numeric > 0);
  if jsonb_array_length(v_months) = 0 then
    return jsonb_build_object('today', v_today, 'months', '[]'::jsonb);
  end if;

  -- Sin pedir uno, el último que terminó; en el primer mes de un taller, ése.
  v_name := coalesce(to_char(p_month, 'YYYY-MM'),
    (select max(one->>'month') from jsonb_array_elements(v_months) one where not (one->>'partial')::boolean),
    (select max(one->>'month') from jsonb_array_elements(v_months) one));
  select one into v_month from jsonb_array_elements(v_months) one where one->>'month' = v_name;
  if v_month is null then
    raise exception using errcode = 'P0002', message = 'month_not_found';
  end if;
  v_starts := to_date(v_name || '-01', 'YYYY-MM-DD');
  -- El mes que va corriendo no se compara con uno entero.
  if not (v_month->>'partial')::boolean then
    select one into v_before from jsonb_array_elements(v_months) one where one->>'month' = to_char(v_starts - interval '1 month', 'YYYY-MM');
  end if;

  with facts(n, key, field, source) as (
    values (1, 'sales', 'netSales', null), (2, 'goods', 'goodsCost', null), (3, 'wages', 'wages', 'wagesSource'),
           (4, 'rent', 'rent', 'rentSource'), (5, 'other', 'otherExpenses', null)
  ), inside as (
    select coalesce(here.part, there.part) as part, coalesce(here.key, there.key) as key, coalesce(here.label, there.label) as label,
           coalesce(here.value, 0) as value, there.value as before
      from public.month_details_internal(p_tenant_id, v_month, p_now) here
      full join public.month_details_internal(p_tenant_id, v_before, p_now) there on there.part = here.part and there.key = here.key
  )
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', facts.key, 'value', (v_month->>facts.field)::bigint, 'before', (v_before->>facts.field)::bigint,
           'estimated', case when v_month->>facts.source = 'estimated' then true end,
           'rows', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', inside.key, 'label', inside.label, 'value', inside.value::bigint,
                             'before', case when v_before is not null then coalesce(inside.before, 0)::bigint end))
                             order by inside.value desc, inside.before desc nulls last, inside.label)
                      from inside where inside.part = facts.key))) order by facts.n)
    into v_parts from facts;

  select closing.* into v_closing from public.month_closings closing where closing.tenant_id = p_tenant_id and closing.month = v_starts;
  if found then
    select coalesce(jsonb_agg(jsonb_build_object('key', was.key, 'was', was.value::bigint, 'now', (public.month_figures_internal(v_month)->>was.key)::bigint)), '[]'::jsonb)
      into v_changes
      from jsonb_each_text(v_closing.figures) was
     where was.key <> 'result' and abs(was.value::numeric - (public.month_figures_internal(v_month)->>was.key)::numeric) >= 100;
    if jsonb_array_length(v_changes) > 0 then
      -- Lo que se anotó en ese mes después de cerrarlo, con su efecto en lo que quedó.
      select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', late.kind, 'id', late.id, 'title', late.title, 'on', late.on_day,
               'amount', late.effect)) order by abs(late.effect) desc, late.on_day), '[]'::jsonb)
        into v_later
        from (select case when expense.id is null then 'journal_entry' else 'expense' end as kind, coalesce(expense.id, entry.id) as id,
                     public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(expense.supplier_name), ''), nullif(btrim(entry.description), ''), entry.entry_number), 160) as title,
                     entry.entry_date as on_day, round(sum(posting.credit_amount - posting.debit_amount))::bigint as effect
                from public.journal_entries entry
                join public.journal_lines posting on posting.entry_id = entry.id and posting.tenant_id = entry.tenant_id
                join public.accounts account on account.id = posting.account_id and account.tenant_id = posting.tenant_id
                left join public.expenses expense on expense.tenant_id = entry.tenant_id and entry.source_module = 'expenses' and expense.expense_number = entry.source_reference
               where entry.tenant_id = p_tenant_id and entry.status = 'posted' and entry.created_at > v_closing.closed_at
                 and entry.entry_date between v_starts and (v_month->>'through')::date
                 and account.type in ('income', 'expense') and account.code not in ('4203', '6198')
                 and coalesce(entry.source_module, '') not in ('product_conversion', 'inventory_regularization', 'inventory_cost_settlement')
               group by expense.id, expense.supplier_name, entry.id, entry.description, entry.entry_number, entry.entry_date
              having round(sum(posting.credit_amount - posting.debit_amount)) <> 0
               order by abs(sum(posting.credit_amount - posting.debit_amount)) desc limit 12) late;
    end if;
  end if;

  return jsonb_build_object(
    'today', v_today,
    'months', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('month', one->>'month', 'result', (one->>'result')::bigint,
                  'partial', case when (one->>'partial')::boolean then true end,
                  'estimated', case when one->>'rentSource' = 'estimated' or one->>'wagesSource' = 'estimated' then true end)) order by one->>'month')
                 from jsonb_array_elements(v_months) one),
    'month', jsonb_strip_nulls(jsonb_build_object(
      'month', v_name, 'through', v_month->>'through', 'partial', case when (v_month->>'partial')::boolean then true end,
      'result', (v_month->>'result')::bigint, 'before', (v_before->>'result')::bigint, 'previous', v_before->>'month',
      'parts', v_parts, 'warehouse', nullif((v_month->>'stockCorrections')::bigint, 0),
      'checks', public.month_checks_internal(p_tenant_id, v_month, p_now),
      'closed_at', v_closing.closed_at, 'changes', v_changes, 'later', v_later)));
end;
$function$;

create or replace function public.month_review_v1(p_month date default null)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
set statement_timeout to '8s'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'month_review_forbidden';
  end if;
  return public.month_review_internal(v_tenant, date_trunc('month', p_month::timestamp)::date, clock_timestamp());
end;
$function$;

-- «Dejar así»: lo que cambió después de cerrar queda aceptado.
create or replace function public.accept_month_v1(p_month date)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_month date := date_trunc('month', p_month::timestamp)::date;
  v_now jsonb;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'month_review_forbidden';
  end if;
  select one into v_now from jsonb_array_elements(public.business_result_internal(v_tenant, 24, clock_timestamp())->'months') one
   where one->>'month' = to_char(v_month, 'YYYY-MM') and not (one->>'partial')::boolean;
  update public.month_closings closing
     set figures = public.month_figures_internal(v_now), closed_at = clock_timestamp(), closed_by = v_actor
   where closing.tenant_id = v_tenant and closing.month = v_month and v_now is not null;
  if not found then
    raise exception using errcode = 'P0002', message = 'month_not_found';
  end if;
  return jsonb_build_object('month', to_char(v_month, 'YYYY-MM'));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. En «Hoy», a quien manda: el mes que cerró
-- ---------------------------------------------------------------------------

create or replace function public.month_name_internal(p_month date)
returns text
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from p_month)::integer]
$function$;

-- Sale de lo guardado al cerrar: la lista del día no rehace la cuenta.
create or replace function public.agent_today_month_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with last as (
    select closing.month, closing.figures,
           (select before.figures from public.month_closings before
             where before.tenant_id = p_tenant_id and before.month = (closing.month - interval '1 month')::date) as before
      from public.month_closings closing
     where closing.tenant_id = p_tenant_id and closing.closed_by is null and closing.closed_at > p_now - interval '20 days'
       and closing.month = (date_trunc('month', p_now at time zone public.workshop_time_zone_internal(p_tenant_id)) - interval '1 month')::date
  )
  select 'month:' || to_char(last.month, 'YYYY-MM'), 'month_review', 'calm', 'owner', 6::numeric, null::timestamptz, null::timestamptz,
         jsonb_build_object('month', jsonb_strip_nulls(jsonb_build_object('month', to_char(last.month, 'YYYY-MM'),
           'title', initcap(public.month_name_internal(last.month)), 'result', (last.figures->>'result')::bigint, 'before', (last.before->>'result')::bigint)))
    from last
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week', 'apps', 'cash', 'bills', 'month'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;

  with rows as (
    select r.item, r.n, r.item#>>'{data,job,id}' as job_id, (r.item->>'rank')::numeric as rank,
           (r.item->>'sort_at')::timestamptz as sort_at,
           array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], r.item->>'grp') as part
      from jsonb_array_elements(v_all) with ordinality r(item, n)
  ), active as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), jobs as (
    -- En su grupo, el trabajo va a la altura de lo que más apura de él.
    select active.n, active.item, active.job_id, active.part,
           coalesce(first.rank, active.rank) as rank, case when first.rank is null then active.sort_at else first.sort_at end as sort_at,
           first.rank is not null as raised
      from active
      left join lateral (
        select task.rank, task.sort_at
          from rows task
         where task.job_id = active.job_id and task.item->>'kind' = 'task' and task.part = active.part and task.rank < active.rank
         order by task.rank, task.sort_at
         limit 1
      ) first on true
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when up.raised then jsonb_build_object('rank', up.rank, 'sort_at', up.sort_at) else '{}'::jsonb end
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join jobs up on up.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_title_internal(p_kind text, p_data jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}',
    'Flete de ' || (p_data#>>'{freight,supplier}'), p_data#>>'{bill,title}', p_data#>>'{month,title}', p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'Programa atrasado'
      when 'cash_count' then 'Contar la caja'
      when 'freight_pay' then 'Flete por anotar'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_kind = 'job_reply' and p_data#>>'{said,step}' = 'adjust_quote' then 'Ajustar el presupuesto de ' || coalesce(who, number)
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'cash_count' then 'Contar la caja'
      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'bill_due' then 'Pagar ' || (p_data#>>'{bill,title}')
      when 'bill_unclear' then (p_data#>>'{bill,title}') || ' no aparece pagado'
      when 'month_review' then (p_data#>>'{month,title}') || ' cerró'
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'cash_count' then 'la última ' || public.agent_today_ago_internal((p_data#>>'{cash,last_at}')::timestamptz, p_now, p_zone)
           || ', ' || public.agent_money_internal((p_data#>>'{cash,last}')::numeric) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
           || ' en efectivo a ' || (p_data#>>'{freight,carrier}') end,
    case when p_kind in ('bill_due', 'bill_unclear') then public.agent_money_internal((p_data#>>'{bill,amount}')::numeric)
           || case when (p_data#>>'{bill,estimated}')::boolean then ' estimado' else '' end
           || case when p_kind = 'bill_due' then ', vence el ' else ', venció el ' end
           || to_char((p_data#>>'{bill,on}')::date, 'DD-MM') end,
    case when p_kind = 'month_review' then case when (p_data#>>'{month,result}')::numeric < 0 then 'faltaron ' else 'quedaron ' end
           || public.agent_money_internal(abs((p_data#>>'{month,result}')::numeric)) || ' después de pagar todo' end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

-- ---------------------------------------------------------------------------
-- 7. Permisos y agenda
-- ---------------------------------------------------------------------------

revoke all on function public.business_result_internal(uuid, integer, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.business_result_cut_internal(uuid, text, date, date, jsonb, integer, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.month_details_internal(uuid, jsonb, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.month_checks_internal(uuid, jsonb, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.month_figures_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.month_name_internal(date) from public, anon, authenticated, service_role;
revoke all on function public.close_months_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.month_review_internal(uuid, date, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.agent_today_month_internal(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.month_review_v1(date) from public, anon, authenticated, service_role;
revoke all on function public.accept_month_v1(date) from public, anon, authenticated, service_role;
grant execute on function public.month_review_v1(date) to authenticated;
grant execute on function public.accept_month_v1(date) to authenticated;

comment on table public.month_closings is 'Las cifras de cada mes el día en que se cerró. Lo que cambie después se ve contra ellas (2026-12-17).';
comment on function public.month_review_v1(date) is
  'Un mes contra el anterior, por dentro, con lo que falta para creerle y lo que cambió después de cerrarlo. Sin mes, el último que terminó. Sólo para quien lleva la contabilidad.';

-- Cada mañana, después de que el correo trajo la cartola.
do $agenda$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_close_months';
    perform cron.schedule('vinabike_close_months', '9 10 * * *', 'select public.close_months_internal()');
  end if;
end;
$agenda$;
select public.close_months_internal();

notify pgrst, 'reload schema';

commit;
