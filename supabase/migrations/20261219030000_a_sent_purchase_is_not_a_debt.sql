-- Compra enviada no es deuda, y un gasto pagado al registrarlo no se revisa.
--
-- Inspección nocturna del 2026-12-19, área «Compras y proveedores».
-- 1. `handle_purchase_invoice_change` asienta una compra sólo en `confirmed`,
--    `received` o `paid`. Lo que viene por pagar, lo comprado y el saldo que
--    contesta el asistente daban por deuda todo lo que no fuera borrador ni
--    anulado, o sea también la compra «enviada» al proveedor, que desde el
--    envío automático de pedidos es un estado vivo.
-- 2. `supplier_economic_read_model` sólo aceptaba como pago las filas de
--    `expense_payments`, que el gasto pagado al momento no tiene: la ficha del
--    proveedor marcaba «revisar» en gastos bien pagados y asentados.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.purchase_invoice_is_posted_internal(p_status text)
returns boolean
language sql
immutable
parallel safe
as $$
  -- La lista de handle_purchase_invoice_change: lo que está en el libro.
  select lower(btrim(coalesce(p_status, ''))) in ('confirmed', 'received', 'paid')
$$;
revoke all on function public.purchase_invoice_is_posted_internal(text) from public, anon;
grant execute on function public.purchase_invoice_is_posted_internal(text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.bills_ahead_internal(p_tenant_id uuid, p_until date, p_now timestamp with time zone DEFAULT now())
 RETURNS TABLE(bill_key text, kind text, label text, month date, amount numeric, due_on date, estimated boolean, unclear boolean, ref_id uuid, account_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with place as (
    select zone.name as zone, (p_now at time zone zone.name)::date as today,
           date_trunc('month', p_now at time zone zone.name)::date as this_month
      from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
  ), bills as (
    -- El IVA de los meses ya cerrados. Se miran seis para que un pago viejo
    -- encuentre su mes, y se preguntan los cuatro últimos.
    select 'vat:' || to_char(vat.month, 'YYYY-MM') as bill_key, 'vat' as kind, null::text as label, vat.month, vat.due as amount,
           vat.due_on, true as estimated, null::uuid as ref_id, null::uuid as account_id
      from place
      cross join lateral public.vat_months_internal(p_tenant_id, (place.this_month - interval '6 months')::date,
                                                    (place.this_month - interval '1 month')::date, p_now) vat
     where vat.paid_on is null and vat.due > 0 and vat.month >= place.this_month - interval '4 months'
    union all
    select 'monthly:' || md5(learned.payee) || ':' || to_char(turn.month, 'YYYY-MM'), 'monthly', learned.label, turn.month::date, learned.amount,
           least(turn.month::date + learned.due_day - 1, (turn.month + interval '1 month')::date - 1), true, null, learned.account_id
      from place
      cross join public.learned_monthly_bills_internal(p_tenant_id, p_now) learned
      cross join lateral generate_series(place.this_month::timestamp, date_trunc('month', p_until::timestamp), interval '1 month') turn(month)
     where date_trunc('month', learned.last_on::timestamp) < turn.month
    union all
    select 'planned:' || bill.id || ':' || turn.due_on, 'planned', bill.label, date_trunc('month', turn.due_on::timestamp)::date, bill.amount,
           turn.due_on, false, bill.id, bill.account_id
      from place
      join public.planned_bills bill on bill.tenant_id = p_tenant_id and bill.is_active
      cross join lateral (
        select (bill.first_on + make_interval(months => n * coalesce(bill.every_months, 0)))::date as due_on
          from generate_series(0, case when bill.every_months is null then 0 else 600 / bill.every_months end) n
      ) turn
     where turn.due_on <= p_until and turn.due_on > place.today - 75
       -- Su gasto ya está en el libro.
       and not exists (
         select 1 from public.expense_lines line
           join public.expenses expense on expense.id = line.expense_id and expense.tenant_id = p_tenant_id
          where line.account_id = bill.account_id and expense.posting_status = 'posted' and expense.total_amount >= bill.amount * 0.6
            and (expense.issue_date at time zone place.zone)::date between turn.due_on - 20 and turn.due_on + 20)
    union all
    -- Compras recibidas que se deben, y pedidos que el proveedor espera que se
    -- transfieran.
    select 'purchase:' || invoice.id, 'purchase', invoice.supplier_name, null, invoice.balance,
           coalesce(invoice.due_date, invoice.date)::date, false, invoice.id, null
      from public.purchase_invoices invoice
     where invoice.tenant_id = p_tenant_id and invoice.balance > 0
       and public.purchase_invoice_is_posted_internal(invoice.status)
    union all
    select 'order:' || (pending.data#>>'{order,id}'), 'order', pending.data#>>'{order,supplier}', null,
           (pending.data#>>'{order,total}')::numeric, place.today, false, (pending.data#>>'{order,id}')::uuid, null
      from place cross join lateral public.agent_today_orders_internal(p_tenant_id, null, p_now) pending
     where pending.kind = 'order_pay'
  )
  select bills.bill_key, bills.kind, bills.label, bills.month, round(bills.amount), bills.due_on, bills.estimated,
         -- Venció y no aparece pagado: se pregunta, no se descuenta.
         bills.kind in ('vat', 'monthly', 'planned') and bills.due_on < place.today - 3,
         bills.ref_id, bills.account_id
    from bills cross join place
   where bills.due_on <= p_until and bills.amount >= 1
     and not exists (
       select 1 from public.bill_settlements settled
        where settled.tenant_id = p_tenant_id and settled.bill_key = bills.bill_key
          -- Si su asiento se revirtió o su gasto se borró, vuelve a deberse.
          and (settled.source in ('bank', 'none')
               or exists (select 1 from public.journal_entries entry
                           where entry.id = settled.journal_entry_id and entry.status = 'posted'
                             and not exists (select 1 from public.journal_entries undone
                                              where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id and undone.status = 'posted'))
               or exists (select 1 from public.expenses expense
                           where expense.id = settled.expense_id and expense.posting_status <> 'void')))
$function$;

CREATE OR REPLACE FUNCTION public.business_cut_internal(p_tenant_id uuid, p_measure text, p_by text, p_split text, p_from date, p_to date, p_filters jsonb, p_compare text, p_limit integer, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
  v_today date := (p_now at time zone v_zone)::date;
  v_from date := p_from;
  v_to date := least(p_to, v_today);
  v_by text := p_by;
  v_split text := nullif(p_split, '');
  v_before_from date;
  v_before_to date;
  v_read_from timestamptz;
  v_read_to timestamptz;
  v_limit integer := least(greatest(coalesce(p_limit, 12), 1), 62);
  -- Lo que se cuenta en documentos, no en plata.
  v_counts boolean := p_measure in ('tickets', 'jobs', 'delivered');
  v_digits integer := case when p_measure in ('hours', 'units') then 1 else 0 end;
  v_by_time boolean;
  v_ordered boolean;
  v_step interval;
  v_years boolean;
  v_result jsonb;
begin
  if p_measure is null or p_by is null or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100
     or coalesce(p_compare, 'none') not in ('none', 'previous', 'year')
     or not p_by = any (public.business_cut_dimensions_internal(p_measure))
     -- Una venta con tres categorías no se reparte entre ellas.
     or v_split is not null and (v_split = p_by or p_by = 'record' or v_split in ('day', 'week', 'month', 'hour', 'record', 'part', 'detail')
                                 or not v_split = any (public.business_cut_dimensions_internal(p_measure))
                                 or p_measure = 'tickets' and v_split in ('group', 'category', 'subcategory', 'product')) then
    raise exception 'business_cut_invalid' using errcode = '22023';
  end if;
  if p_measure = 'result' then
    return public.business_result_cut_internal(p_tenant_id, p_by, v_from, v_to, p_filters, p_limit, p_now);
  end if;

  -- Más de dos meses por día, o más de un año por semana, no se lee.
  if v_by = 'day' and v_to - v_from > 61 then v_by := 'week'; end if;
  if v_by = 'week' and v_to - v_from > 371 then v_by := 'month'; end if;
  v_by_time := v_by in ('day', 'week', 'month');
  v_ordered := v_by_time or v_by in ('weekday', 'hour');
  v_step := case v_by when 'month' then interval '1 month' when 'week' then interval '1 week' else interval '1 day' end;

  -- Contra qué: el mismo tramo del año pasado, o el anterior a la misma altura
  -- (la regla de `assistant_analyze_sales_period_v3`).
  if p_compare = 'year' then
    v_before_from := (v_from - interval '1 year')::date;
    v_before_to := (v_to - interval '1 year')::date;
  elsif p_compare = 'previous' then
    if v_from = date_trunc('month', v_from)::date and v_to < (date_trunc('month', v_from) + interval '1 month')::date
       and (v_to = v_today or v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1) then
      v_before_from := (v_from - interval '1 month')::date;
      v_before_to := case when v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1 then v_from - 1
                          else least((v_to - interval '1 month')::date, v_from - 1) end;
    else
      v_before_from := v_from - greatest(v_to - v_from + 1, 7);
      v_before_to := v_before_from + (v_to - v_from);
    end if;
  end if;
  v_read_from := least(v_from, coalesce(v_before_from, v_from))::timestamp at time zone v_zone;
  v_read_to := (v_to + 1)::timestamp at time zone v_zone;
  v_years := extract(year from v_from) <> extract(year from v_to);

  with raw as materialized (
    -- Cada línea vendida, con su parte del neto y su costo. Lo que las líneas
    -- no explican del total, o una factura sin líneas, va como «Sin detalle».
    select 'sales_invoice'::text as kind, invoice.id, invoice.invoice_number as title,
           coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado') as detail,
           invoice.date at time zone v_zone as at,
           case p_measure when 'sold' then line.gross when 'units' then line.units when 'goods' then line.cost
             when 'net' then line.gross * share.net when 'margin' then line.gross * share.net - line.cost else line.gross end as amount,
           jsonb_build_object(
             'group', coalesce(nullif(path.one, ''), '-'),
             'category', coalesce(nullif(concat_ws(' / ', nullif(path.one, ''), nullif(path.two, '')), ''), '-'),
             'subcategory', coalesce(nullif(concat_ws(' / ', nullif(path.one, ''), nullif(path.two, ''), nullif(path.three, '')), ''), '-'),
             'product', coalesce(kept.id::text, item.id::text, 'n:' || lower(btrim(coalesce(line.name, '')))),
             'customer', coalesce(invoice.customer_id::text, 'n:' || lower(btrim(coalesce(invoice.customer_name, '')))),
             'channel', channel.key) as keys,
           jsonb_build_object(
             'group', case when path.one = 'Componentes' then 'Repuestos' when path.one = 'Servicio' then 'Servicios'
                           when path.one <> '' then path.one else 'Sin categoría' end,
             'category', case when path.two = '' then case when path.one = 'Componentes' then 'Otros repuestos' when path.one = 'Servicio' then 'Otros servicios'
                                                           when path.one <> '' then path.one else 'Sin categoría' end
                              when path.one = 'Componentes' then 'Repuestos de ' || lower(left(path.two, 1)) || substr(path.two, 2)
                              when path.one = 'Servicio' then 'Servicios de ' || lower(left(path.two, 1)) || substr(path.two, 2)
                              else path.two end,
             'subcategory', coalesce(nullif(path.three, ''), nullif(path.two, ''), nullif(path.one, ''), 'Sin categoría'),
             'product', public.assistant_truncate_utf8_internal_v1(btrim(regexp_replace(coalesce(kept.name, item.name, line.name, 'Sin detalle'), '\s+', ' ', 'g')), 90),
             'customer', coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado'),
             'channel', channel.label) as labels
      from public.sales_invoices invoice
      cross join lateral (select case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end as items) written
      cross join lateral (
        select coalesce((one.value->>'line_total')::numeric, (one.value->>'quantity')::numeric * (one.value->>'unit_price')::numeric, 0) as gross,
               coalesce((one.value->>'quantity')::numeric, 1) as units,
               coalesce((one.value->>'cost')::numeric, 0) * coalesce((one.value->>'quantity')::numeric, 1) as cost,
               one.value->>'product_id' as ref, one.value->>'product_name' as name
          from jsonb_array_elements(written.items) one(value)
        union all
        select coalesce(invoice.total, 0) - added.gross, case when added.many = 0 then 1 else 0 end, 0, null, 'Sin detalle'
          from (select coalesce(sum(coalesce((one.value->>'line_total')::numeric, (one.value->>'quantity')::numeric * (one.value->>'unit_price')::numeric, 0)), 0) as gross,
                       count(*) as many
                  from jsonb_array_elements(written.items) one(value)) added
         where added.many = 0 or abs(coalesce(invoice.total, 0) - added.gross) >= 1) line
      cross join lateral (
        select case when invoice.total > 0 then coalesce(invoice.net_amount, invoice.total) / invoice.total else 0 end as net) share
      cross join lateral (
        select case invoice.source when 'mechanic_job' then 'workshop' when 'ecommerce' then 'web' else 'counter' end as key,
               case invoice.source when 'mechanic_job' then 'Taller' when 'ecommerce' then 'Web' else 'Mostrador' end as label) channel
      left join public.products item on item.tenant_id = p_tenant_id
           and item.id = case when line.ref ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then line.ref::uuid end
      left join public.products kept on kept.tenant_id = p_tenant_id and kept.id = item.merged_into_product_id
      left join public.product_categories shelf on shelf.tenant_id = p_tenant_id and shelf.id = coalesce(kept.category_id, item.category_id)
      cross join lateral (
        select split_part(coalesce(shelf.full_path, ''), ' / ', 1) as one, split_part(coalesce(shelf.full_path, ''), ' / ', 2) as two,
               split_part(coalesce(shelf.full_path, ''), ' / ', 3) as three) path
     where p_measure in ('sold', 'net', 'units', 'tickets', 'margin', 'goods')
       and invoice.tenant_id = p_tenant_id and invoice.date >= v_read_from and invoice.date < v_read_to and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)

    union all
    select 'sales_invoice', invoice.id, invoice.invoice_number,
           coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado'),
           payment.date at time zone v_zone, payment.amount,
           jsonb_build_object('method', coalesce(method.id::text, '-'),
             'customer', coalesce(invoice.customer_id::text, 'n:' || lower(btrim(coalesce(invoice.customer_name, '')))),
             'channel', case invoice.source when 'mechanic_job' then 'workshop' when 'ecommerce' then 'web' else 'counter' end),
           jsonb_build_object('method', coalesce(method.name, 'Sin medio de pago'),
             'customer', coalesce(nullif(btrim(invoice.customer_name), ''), 'Sin cliente registrado'),
             'channel', case invoice.source when 'mechanic_job' then 'Taller' when 'ecommerce' then 'Web' else 'Mostrador' end)
      from public.sales_payments payment
      join public.sales_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = p_tenant_id
      left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = p_tenant_id
     where p_measure = 'collected' and payment.tenant_id = p_tenant_id and payment.deleted_at is null and payment.amount > 0
       and payment.date >= v_read_from and payment.date < v_read_to
       and public.sales_invoice_state_internal(invoice.status, invoice.voided_at) <> 'draft'

    union all
    select 'expense', expense.id, coalesce(nullif(btrim(expense.supplier_name), ''), category.name, expense.expense_number),
           public.assistant_truncate_utf8_internal_v1(coalesce(nullif(btrim(expense.notes), ''), category.name), 160),
           expense.issue_date at time zone v_zone, expense.total_amount,
           jsonb_build_object('expense_type', coalesce(category.id::text, '-'),
             'supplier', coalesce(expense.supplier_id::text, 'n:' || lower(btrim(coalesce(expense.supplier_name, ''))))),
           jsonb_build_object('expense_type', coalesce(category.name, 'Sin categoría'),
             'supplier', coalesce(nullif(btrim(expense.supplier_name), ''), 'Sin proveedor'))
      from public.expenses expense
      left join public.expense_categories category on category.id = expense.category_id and category.tenant_id = p_tenant_id
     where p_measure = 'spent' and expense.tenant_id = p_tenant_id and expense.posting_status = 'posted'
       and expense.issue_date >= v_read_from and expense.issue_date < v_read_to

    union all
    select 'purchase_invoice', purchase.id, purchase.invoice_number, coalesce(nullif(btrim(purchase.supplier_name), ''), 'Sin proveedor'),
           purchase.date at time zone v_zone, purchase.total,
           jsonb_build_object('supplier', coalesce(purchase.supplier_id::text, 'n:' || lower(btrim(coalesce(purchase.supplier_name, ''))))),
           jsonb_build_object('supplier', coalesce(nullif(btrim(purchase.supplier_name), ''), 'Sin proveedor'))
      from public.purchase_invoices purchase
     where p_measure = 'bought' and purchase.tenant_id = p_tenant_id
       and public.purchase_invoice_is_posted_internal(purchase.status)
       and purchase.date >= v_read_from and purchase.date < v_read_to

    union all
    -- Los trabajos que entraron, o los que se entregaron.
    select 'workshop_job', job.id, concat_ws(' · ', job.job_number, nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '')),
           concat_ws(' · ', customer.name, status.name),
           moment.at at time zone v_zone, 1,
           jsonb_build_object('brand', coalesce(nullif(lower(btrim(bike.brand)), ''), '-'), 'status', coalesce(status.id::text, '-')),
           jsonb_build_object('brand', coalesce(nullif(btrim(bike.brand), ''), 'Sin marca'), 'status', coalesce(status.name, job.status, 'Sin estado'))
      from public.mechanic_jobs job
      cross join lateral (select case p_measure when 'delivered' then job.delivered_at else job.created_at end as at) moment
      left join public.bikes bike on bike.id = job.bike_id and bike.tenant_id = p_tenant_id
      left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = p_tenant_id
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = p_tenant_id
     where p_measure in ('jobs', 'delivered') and job.tenant_id = p_tenant_id and job.deleted_at is null and job.workflow_kind is distinct from 'sale'
       and moment.at >= v_read_from and moment.at < v_read_to

    union all
    select 'shift', shift.id, person.first_name, replace(round(shift.worked_hours, 1)::text, '.', ',') || ' h', shift.check_in at time zone v_zone,
           case p_measure when 'wages' then shift.worked_hours * coalesce(person.hourly_rate, 0) else shift.worked_hours end,
           jsonb_build_object('person', person.id), jsonb_build_object('person', person.first_name)
      from public.attendances shift
      join public.employees person on person.id = shift.employee_id and person.tenant_id = p_tenant_id
     where p_measure in ('hours', 'wages') and shift.tenant_id = p_tenant_id and shift.worked_hours > 0
       and shift.check_in >= v_read_from and shift.check_in < v_read_to

  ), timed as materialized (
    select raw.kind, raw.id, raw.title, raw.detail, raw.at, raw.amount, raw.labels,
           raw.at::date between v_from and v_to as is_now,
           coalesce(raw.at::date between v_before_from and v_before_to, false) as is_before,
           raw.keys || jsonb_build_object('day', to_char(raw.at, 'YYYY-MM-DD'), 'week', to_char(date_trunc('week', raw.at), 'YYYY-MM-DD'),
             'month', to_char(raw.at, 'YYYY-MM'), 'weekday', to_char(raw.at, 'ID'),
             -- Sin hora anotada, o de cuando la app la guardaba corrida (hasta el 21 de julio de 2026).
             'hour', case when raw.at::time = time '00:00' or raw.at < timestamp '2026-07-22' then '-' else to_char(raw.at, 'HH24') end) as keys
      from raw
  ), wanted as materialized (
    select f.value->>'by' as by, f.value->>'key' as key, f.n
      from jsonb_array_elements(case when jsonb_typeof(p_filters) = 'array' then p_filters else '[]'::jsonb end) with ordinality f(value, n)
  ), seen as materialized (
    select distinct wanted.n, wanted.by, wanted.key as want, timed.keys->>wanted.by as key, timed.labels->>wanted.by as label
      from wanted join timed on timed.keys ? wanted.by
  ), fitted as materialized (
    -- La llave exacta manda; si no está, el nombre; y si no, lo que lo contiene.
    select seen.n, seen.by, seen.key, seen.label,
           case when seen.key = seen.want then 1
                when public.assistant_normalize_query_internal_v1(seen.label) = public.assistant_normalize_query_internal_v1(seen.want) then 2
                when length(public.assistant_normalize_query_internal_v1(seen.want)) >= 3
                 and position(public.assistant_normalize_query_internal_v1(seen.want) in public.assistant_normalize_query_internal_v1(seen.label)) > 0 then 3 end as fit
      from seen
  ), chosen as materialized (
    select fitted.n, fitted.by, fitted.key, fitted.label
      from fitted where fitted.fit = (select min(other.fit) from fitted other where other.n = fitted.n)
  ), fact as materialized (
    select timed.*,
           -- Lo de antes cae en el mismo lugar del período: el día 10 con el 10.
           case when not timed.is_before or timed.is_now then timed.keys->>v_by
                when v_by = 'day' then to_char(v_from + (timed.at::date - v_before_from), 'YYYY-MM-DD')
                when v_by = 'week' then to_char(date_trunc('week', v_from::timestamp)::date
                  + (date_trunc('week', timed.at)::date - date_trunc('week', v_before_from::timestamp)::date), 'YYYY-MM-DD')
                when v_by = 'month' then to_char(date_trunc('month', v_from::timestamp) + make_interval(months =>
                  ((extract(year from timed.at) - extract(year from v_before_from)) * 12 + extract(month from timed.at) - extract(month from v_before_from))::integer), 'YYYY-MM')
                else timed.keys->>v_by end as bucket
      from timed
     where (timed.is_now or timed.is_before)
       and not exists (select 1 from wanted where not exists (
             select 1 from chosen where chosen.n = wanted.n and chosen.key = timed.keys->>wanted.by))
  ), grouped as materialized (
    select coalesce(fact.bucket, '-') as key,
           coalesce(max(fact.labels->>v_by) filter (where fact.is_now), max(fact.labels->>v_by)) as label,
           case when v_counts then count(distinct fact.id) filter (where fact.is_now) else coalesce(sum(fact.amount) filter (where fact.is_now), 0) end as value,
           count(distinct fact.id) filter (where fact.is_now) as many,
           case when v_counts then count(distinct fact.id) filter (where fact.is_before) else coalesce(sum(fact.amount) filter (where fact.is_before), 0) end as before
      from fact where v_by <> 'record' group by 1
  ), cell as materialized (
    -- La segunda división: cuánto de cada fila es de cada serie.
    select coalesce(fact.bucket, '-') as key, coalesce(fact.keys->>v_split, '-') as part, max(fact.labels->>v_split) as label,
           case when v_counts then count(distinct fact.id) else sum(fact.amount) end as value
      from fact where v_split is not null and fact.is_now group by 1, 2
  ), ranked as materialized (
    select cell.part, max(cell.label) as label, sum(cell.value) as value, count(*) over () as many,
           row_number() over (order by case when v_split = 'weekday' then cell.part end, sum(cell.value) desc, max(cell.label)) as n
      from cell group by cell.part
  ), serie as materialized (
    -- Hasta cinco nombres; si hay más, cuatro y el resto junto. Los días de la
    -- semana van todos.
    select ranked.part, case when v_split = 'weekday' or ranked.many <= 5 or ranked.n <= 4 then ranked.n else 5 end as n,
           case when v_split = 'weekday' then public.business_cut_time_label_internal(v_split, ranked.part, false)
                when ranked.many <= 5 or ranked.n <= 4 then ranked.label else 'Otros' end as label,
           case when v_split = 'weekday' or ranked.many <= 5 or ranked.n <= 4 then ranked.part else '~' end as key, ranked.value
      from ranked
  ), open_hours as materialized (
    -- Las horas en que de verdad pasa algo: un pedido de madrugada no estira el
    -- gráfico, se cuenta aparte.
    select percentile_disc(0.02) within group (order by one.hour)::integer as lo, percentile_disc(0.98) within group (order by one.hour)::integer as hi
      from (select distinct fact.id, fact.bucket as hour from fact where v_by = 'hour' and fact.is_now and fact.bucket <> '-') one
  ), slot as materialized (
    select to_char(one, case v_by when 'month' then 'YYYY-MM' else 'YYYY-MM-DD' end) as key,
           one::date < v_from or (one + v_step)::date - 1 > v_to or v_by = 'day' and one::date = v_today as partial
      from generate_series(date_trunc(case when v_by_time then v_by else 'day' end, v_from::timestamp), v_to::timestamp, v_step) one
     where v_by_time
    union all
    select one::text, null from generate_series(1, 7) one
     where v_by = 'weekday' and exists (select 1 from grouped) and (one < 7 or exists (select 1 from grouped where grouped.key = '7' and grouped.many > 0))
    union all
    select lpad(one::text, 2, '0'), null from open_hours cross join lateral generate_series(open_hours.lo, open_hours.hi) one where v_by = 'hour'
  ), listed as materialized (
    -- Por fecha salen todos los días, también los que no tuvieron nada.
    select slot.key, public.business_cut_time_label_internal(v_by, slot.key, v_years) as label, slot.partial,
           coalesce(grouped.value, 0) as value, coalesce(grouped.many, 0) as many, coalesce(grouped.before, 0) as before,
           row_number() over (order by slot.key) as n
      from slot left join grouped on grouped.key = slot.key
    union all
    select grouped.key, grouped.label, null, grouped.value, grouped.many, grouped.before,
           row_number() over (order by grouped.value desc, grouped.label)
      from grouped where not v_ordered and (grouped.value <> 0 or grouped.before <> 0)
  ), document as materialized (
    select fact.kind, fact.id, max(fact.title) as title, max(fact.detail) as detail, max(fact.at) as at,
           case when p_measure not in ('jobs', 'delivered') then sum(fact.amount) end as value,
           row_number() over (order by max(fact.at) desc, max(fact.title) desc) as n
      from fact where v_by = 'record' and fact.is_now group by fact.kind, fact.id having v_counts or sum(fact.amount) <> 0
  ), named as materialized (
    select wanted.n, wanted.by, coalesce(one.key, wanted.key) as key, one.key is not null as found,
           coalesce(case when one.many > 1 then wanted.key end, one.label,
             case when wanted.by = 'hour' and one.key = '-' then 'Sin hora' when one.key is not null then public.business_cut_time_label_internal(wanted.by, one.key, false) end, wanted.key) as label
      from wanted
      left join lateral (select min(chosen.key) as key, min(chosen.label) as label, count(*) as many from chosen where chosen.n = wanted.n) one on true
  )
  select jsonb_build_object(
      'measure', p_measure, 'by', v_by, 'split', v_split, 'start', to_char(v_from, 'YYYY-MM-DD'), 'end', to_char(v_to, 'YYYY-MM-DD'), 'today', to_char(v_today, 'YYYY-MM-DD'),
      'compare', coalesce(p_compare, 'none'),
      'previousStart', to_char(v_before_from, 'YYYY-MM-DD'), 'previousEnd', to_char(v_before_to, 'YYYY-MM-DD'),
      'previousPeriod', case when v_before_from is not null then public.business_cut_period_internal(v_before_from, v_before_to, v_today) end,
      'filters', coalesce((select jsonb_agg(jsonb_build_object('by', named.by, 'key', case when named.label = wanted.key then wanted.key else named.key end, 'label', named.label, 'found', named.found) order by named.n)
                             from named join wanted on wanted.n = named.n), '[]'::jsonb),
      'total', (select case when v_counts then count(distinct fact.id) else round(coalesce(sum(fact.amount), 0), v_digits) end from fact where fact.is_now),
      'previousTotal', case when v_before_from is not null then (
        select case when v_counts then count(distinct fact.id) else round(coalesce(sum(fact.amount), 0), v_digits) end from fact where fact.is_before) end,
      'count', (select count(distinct fact.id) from fact where fact.is_now),
      'series', coalesce((select jsonb_agg(jsonb_build_object('key', one.key, 'label', one.label, 'value', round(one.value, v_digits)) order by one.n)
                            from (select serie.n, min(serie.key) as key, min(serie.label) as label, sum(serie.value) as value from serie group by serie.n) one), '[]'::jsonb),
      'rows', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', listed.key, 'label', listed.label, 'value', round(listed.value, v_digits), 'count', listed.many,
                 'previous', case when v_before_from is not null then round(listed.before, v_digits) end,
                 'partial', nullif(listed.partial, false), 'opens', listed.many > 0,
                 'parts', case when v_split is not null then (
                   select jsonb_agg(round(coalesce(one.value, 0), v_digits) order by one.n)
                     from (select serie.n, sum(cell.value) as value from serie left join cell on cell.part = serie.part and cell.key = listed.key group by serie.n) one) end)) order by listed.n)
          from listed where v_ordered or listed.n <= v_limit), '[]'::jsonb),
      'restGroups', (select count(*) from listed where not v_ordered and listed.n > v_limit) + (select count(*) from document where document.n > v_limit),
      'restValue', round(coalesce((select sum(listed.value) from listed where not v_ordered and listed.n > v_limit), 0)
                    + coalesce((select sum(document.value) from document where document.n > v_limit), 0)
                    + coalesce((select sum(grouped.value) from grouped where v_by = 'hour' and not exists (select 1 from slot where slot.key = grouped.key)), 0), v_digits),
      'records', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', document.kind, 'id', document.id, 'title', document.title, 'detail', nullif(document.detail, ''),
                 'at', to_char(document.at, 'YYYY-MM-DD"T"HH24:MI'), 'value', round(document.value, v_digits))) order by document.n)
          from document where document.n <= v_limit), '[]'::jsonb),
      'next', case when v_by = 'record' then '[]'::jsonb else public.business_cut_choices_internal('next', p_measure, v_by, p_filters, v_to - v_from + 1) end)
    into v_result;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_search_purchase_invoices_v1(p_query text, p_limit integer DEFAULT 10, p_relative_period text DEFAULT 'any'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare v_authority record; v_query text; v_items jsonb; v_total integer;
  v_timezone text; v_today date; v_start date; v_end date;
  v_matched_count integer; v_matched_total numeric; v_matched_balance numeric;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.purchases'
  ) authority;
  -- Un query vacío ya no es un error: significa «lístamelos». Sin esto,
  -- «qué proveedores tengo» era inexpresable y el asistente contestaba que
  -- no tenía herramienta, teniéndola (medido el 2026-08-21).
  if octet_length(coalesce(p_query, '')) > 240 or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  if p_relative_period is null or p_relative_period not in (
    'any', 'today', 'yesterday', 'this_week', 'last_week', 'last_7_days',
    'this_month', 'last_month', 'this_year', 'last_year'
  ) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := public.assistant_normalize_query_internal_v1(p_query);

  -- Compras tenía búsqueda por texto pero ningún análisis por período, así que
  -- «qué le compré a mis proveedores este mes» no era expresable y el
  -- asistente contestaba que no tenía herramienta —y después mostraba facturas
  -- de otros meses—. El período y los totales verificados viven aquí, en la
  -- herramienta que el modelo ya usa para compras.
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
  into strict v_timezone from public.tenants tenant
  where tenant.id = v_authority.tenant_id and tenant.is_active is true;
  v_today := (statement_timestamp() at time zone v_timezone)::date;
  case p_relative_period
    when 'any' then v_start := null; v_end := null;
    when 'today' then v_start := v_today; v_end := v_today;
    when 'yesterday' then v_start := v_today - 1; v_end := v_today - 1;
    when 'this_week' then
      v_start := date_trunc('week', v_today::timestamp)::date; v_end := v_today;
    when 'last_week' then
      v_start := date_trunc('week', v_today::timestamp)::date - 7;
      v_end := date_trunc('week', v_today::timestamp)::date - 1;
    when 'last_7_days' then v_start := v_today - 6; v_end := v_today;
    when 'this_month' then
      v_start := date_trunc('month', v_today::timestamp)::date; v_end := v_today;
    when 'last_month' then
      v_start := (date_trunc('month', v_today::timestamp) - interval '1 month')::date;
      v_end := date_trunc('month', v_today::timestamp)::date - 1;
    when 'this_year' then
      v_start := date_trunc('year', v_today::timestamp)::date; v_end := v_today;
    else
      v_start := (date_trunc('year', v_today::timestamp) - interval '1 year')::date;
      v_end := date_trunc('year', v_today::timestamp)::date - 1;
  end case;

  with matched as materialized (
    select invoice.id entity_id, invoice.invoice_number, invoice.supplier_name, invoice.status,
      invoice.date, invoice.due_date, invoice.total, invoice.balance,
      invoice.receipt_state
    from public.purchase_invoice_list_read_model invoice
    where invoice.tenant_id = v_authority.tenant_id
      and (
        v_start is null
        or (invoice.date at time zone v_timezone)::date between v_start and v_end
      )
      and (v_query = '' or not exists (
      select 1 from regexp_split_to_table(v_query, ' +') token
      where position(token in public.assistant_normalize_query_internal_v1(
        concat_ws(' ', invoice.invoice_number, invoice.supplier_name, invoice.status,
          invoice.receipt_state)
      )) = 0))
    order by invoice.date desc, invoice.invoice_number limit p_limit + 1
  ), scope as materialized (
    -- Los totales se calculan sobre TODO lo que calza, no sobre la página.
    -- Un borrador o una anulada no es una compra ni una deuda: no suma, salvo
    -- que se busque justo ese estado, y nunca cuenta como saldo por pagar.
    select count(*)::integer n, coalesce(sum(invoice.total), 0) total,
      coalesce(sum(invoice.balance) filter (
        where public.purchase_invoice_is_posted_internal(invoice.status)), 0) balance
    from public.purchase_invoice_list_read_model invoice
    where invoice.tenant_id = v_authority.tenant_id
      and (lower(coalesce(invoice.status, '')) not in ('draft','cancelled')
        or lower(invoice.status) = any (regexp_split_to_array(v_query, ' +')))
      and (
        v_start is null
        or (invoice.date at time zone v_timezone)::date between v_start and v_end
      )
      and (v_query = '' or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', invoice.invoice_number, invoice.supplier_name,
            invoice.status, invoice.receipt_state)
        )) = 0))
  ), numbered as (
    select entity_id, invoice_number, supplier_name, status, date, due_date, total, balance,
      row_number() over (order by date desc, invoice_number) ordinal
    from matched
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'entityId', entity_id,
      'invoiceNumber', public.assistant_truncate_utf8_internal_v1(invoice_number, 100),
      'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(supplier_name, ''), 160), ''),
      'status', public.assistant_truncate_utf8_internal_v1(status, 40), 'date', date, 'dueDate', due_date,
      'total', total, 'balance', balance,
      'matchedCount', (select n from scope),
      'matchedTotal', (select total from scope),
      'matchedBalance', (select balance from scope),
      'periodStart', v_start::text,
      'periodEnd', v_end::text
    ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb), count(*)
  into v_items, v_total from numbered;
  return public.assistant_tool_envelope_internal_v1(v_authority.tenant_id, v_items, v_total > p_limit);
end;
$function$;

create or replace view public.supplier_economic_read_model
with (security_invoker = true) as
 SELECT invoice.tenant_id,
    invoice.supplier_id,
    supplier.party_id,
    'purchase_invoice'::text AS event_type,
    invoice.id AS event_id,
    invoice.date AS event_date,
    invoice.invoice_number AS document_number,
    invoice.status AS event_status,
        CASE
            WHEN (invoice.status = 'cancelled'::text) THEN 'void'::text
            WHEN (invoice.status <> ALL (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])) THEN 'not_recognized'::text
            WHEN (settlement.effective_total <= (0)::numeric) THEN 'no_balance'::text
            WHEN ((settlement.balance_amount <= 0.01) AND ((payment.paid_amount > (0)::numeric) OR (credit.credited_amount >= invoice.total))) THEN 'paid'::text
            WHEN (settlement.net_paid_amount > (0)::numeric) THEN 'partial'::text
            ELSE 'pending'::text
        END AS payment_status,
    'CLP'::text AS currency_code,
    settlement.effective_total AS gross_amount,
    settlement.net_paid_amount AS paid_amount,
        CASE
            WHEN (invoice.status = ANY (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])) THEN settlement.balance_amount
            ELSE NULL::numeric
        END AS balance_amount,
    (payment.payment_count + refund.refund_count) AS payment_count,
    (invoice.status = ANY (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])) AS is_recognized,
        CASE
            WHEN (invoice.status <> ALL (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])) THEN 'not_recognized'::text
            WHEN ((payment.paid_amount < (0)::numeric) OR (credit.credited_amount < (0)::numeric) OR (refund.refunded_amount < (0)::numeric) OR (abs((COALESCE(invoice.paid_amount, (0)::numeric) - payment.paid_amount)) > 0.01) OR (abs((COALESCE(invoice.credited_amount, (0)::numeric) - credit.credited_amount)) > 0.01) OR (abs((COALESCE(invoice.supplier_refunded_amount, (0)::numeric) - refund.refunded_amount)) > 0.01) OR (abs((COALESCE(invoice.balance, (0)::numeric) - settlement.balance_amount)) > 0.01) OR (lines.unclassified_line_count > 0)) THEN 'needs_review'::text
            ELSE 'complete'::text
        END AS data_quality_status,
    invoice.id AS source_document_id,
    jsonb_build_object('received_tax_document_id', invoice.received_tax_document_id, 'stored_paid_amount', invoice.paid_amount, 'stored_credited_amount', invoice.credited_amount, 'stored_refunded_amount', invoice.supplier_refunded_amount, 'stored_balance_amount', invoice.balance, 'gross_payment_amount', payment.paid_amount, 'credited_amount', credit.credited_amount, 'refunded_amount', refund.refunded_amount, 'derived_net_paid_amount', settlement.net_paid_amount, 'derived_effective_total', settlement.effective_total, 'derived_balance_amount',
        CASE
            WHEN (invoice.status = ANY (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])) THEN settlement.balance_amount
            ELSE NULL::numeric
        END, 'unclassified_line_count', lines.unclassified_line_count, 'has_journal_provenance', provenance.has_provenance) AS metadata
   FROM (((((((purchase_invoices invoice
     JOIN suppliers supplier ON (((supplier.tenant_id = invoice.tenant_id) AND (supplier.id = invoice.supplier_id))))
     LEFT JOIN LATERAL ( SELECT count(*) AS payment_count,
            (COALESCE(sum(purchase_payment.amount), (0)::numeric))::numeric(14,2) AS paid_amount
           FROM purchase_payments purchase_payment
          WHERE ((purchase_payment.tenant_id = invoice.tenant_id) AND (purchase_payment.invoice_id = invoice.id) AND (purchase_payment.deleted_at IS NULL))) payment ON (true))
     LEFT JOIN LATERAL ( SELECT count(*) AS credit_note_count,
            (COALESCE(sum(note.total_amount), (0)::numeric))::numeric(14,2) AS credited_amount
           FROM purchase_credit_notes note
          WHERE ((note.tenant_id = invoice.tenant_id) AND (note.purchase_invoice_id = invoice.id) AND (note.status = 'posted'::text))) credit ON (true))
     LEFT JOIN LATERAL ( SELECT count(*) AS refund_count,
            (COALESCE(sum(refund_row.amount), (0)::numeric))::numeric(14,2) AS refunded_amount
           FROM purchase_supplier_refunds refund_row
          WHERE ((refund_row.tenant_id = invoice.tenant_id) AND (refund_row.purchase_invoice_id = invoice.id) AND (refund_row.status = 'posted'::text))) refund ON (true))
     LEFT JOIN LATERAL ( SELECT (GREATEST((invoice.total - credit.credited_amount), (0)::numeric))::numeric(14,2) AS effective_total,
            (GREATEST((payment.paid_amount - refund.refunded_amount), (0)::numeric))::numeric(14,2) AS net_paid_amount,
            (GREATEST((GREATEST((invoice.total - credit.credited_amount), (0)::numeric) - GREATEST((payment.paid_amount - refund.refunded_amount), (0)::numeric)), (0)::numeric))::numeric(14,2) AS balance_amount) settlement ON (true))
     LEFT JOIN LATERAL ( SELECT count(*) AS unclassified_line_count
           FROM purchase_invoice_lines line
          WHERE ((line.tenant_id = invoice.tenant_id) AND (line.purchase_invoice_id = invoice.id) AND (line.classification_status = 'needs_review'::text))) lines ON (true))
     LEFT JOIN LATERAL ( SELECT (EXISTS ( SELECT 1
                   FROM journal_entries entry
                  WHERE ((entry.tenant_id = invoice.tenant_id) AND (entry.source_document_type = 'purchase_invoice'::text) AND (entry.source_document_id = invoice.id) AND (entry.status = 'posted'::text)))) AS has_provenance) provenance ON (true))
  WHERE (invoice.supplier_id IS NOT NULL)
UNION ALL
 SELECT expense.tenant_id,
    expense.supplier_id,
    supplier.party_id,
    'expense'::text AS event_type,
    expense.id AS event_id,
    expense.issue_date AS event_date,
    expense.expense_number AS document_number,
    expense.posting_status AS event_status,
        CASE
            WHEN (expense.posting_status = 'void'::text) THEN 'void'::text
            WHEN (expense.posting_status <> 'posted'::text) THEN 'not_recognized'::text
            WHEN (expense.total_amount <= (0)::numeric) THEN 'no_balance'::text
            WHEN ((expense.amount_paid + 0.01) >= expense.total_amount) THEN 'paid'::text
            WHEN (expense.amount_paid > (0)::numeric) THEN 'partial'::text
            ELSE 'pending'::text
        END AS payment_status,
    expense.currency AS currency_code,
    expense.total_amount AS gross_amount,
    expense.amount_paid AS paid_amount,
        CASE
            WHEN (expense.posting_status = 'posted'::text) THEN expense.balance
            ELSE NULL::numeric
        END AS balance_amount,
    payment.payment_count,
    (expense.posting_status = 'posted'::text) AS is_recognized,
        CASE
            WHEN (expense.posting_status <> 'posted'::text) THEN 'not_recognized'::text
            WHEN ((expense.approval_status <> 'approved'::text) OR (expense.amount_paid < (0)::numeric) OR (expense.amount_paid > (expense.total_amount + 0.01)) OR (abs((COALESCE(expense.amount_paid, (0)::numeric) - GREATEST(payment.paid_amount, direct.paid_amount))) > 0.01) OR (abs((COALESCE(expense.balance, (0)::numeric) - GREATEST((expense.total_amount - expense.amount_paid), (0)::numeric))) > 0.01)) THEN 'needs_review'::text
            ELSE 'complete'::text
        END AS data_quality_status,
    expense.id AS source_document_id,
    jsonb_build_object('approval_status', expense.approval_status, 'document_type', expense.document_type, 'stored_payment_status', expense.payment_status, 'stored_paid_amount', expense.amount_paid, 'stored_balance_amount', expense.balance, 'payment_row_amount', payment.paid_amount, 'payment_ledger_coverage',
        CASE
            WHEN (abs((COALESCE(expense.amount_paid, (0)::numeric) - payment.paid_amount)) <= 0.01) THEN 'complete'::text
            WHEN (abs((COALESCE(expense.amount_paid, (0)::numeric) - direct.paid_amount)) <= 0.01) THEN 'complete'::text
            ELSE 'legacy_projection'::text
        END, 'has_journal_provenance', provenance.has_provenance) AS metadata
   FROM ((((expenses expense
     JOIN suppliers supplier ON (((supplier.tenant_id = expense.tenant_id) AND (supplier.id = expense.supplier_id))))
     LEFT JOIN LATERAL ( SELECT count(*) AS payment_count,
            (COALESCE(sum(expense_payment.amount), (0)::numeric))::numeric(14,2) AS paid_amount
           FROM expense_payments expense_payment
          WHERE ((expense_payment.tenant_id = expense.tenant_id) AND (expense_payment.expense_id = expense.id))) payment ON (true))
     LEFT JOIN LATERAL ( SELECT (EXISTS ( SELECT 1
                   FROM journal_entries entry
                  WHERE ((entry.tenant_id = expense.tenant_id) AND (entry.source_document_type = 'expense'::text) AND (entry.source_document_id = expense.id) AND (entry.status = 'posted'::text)))) AS has_provenance) provenance ON (true))
     -- El gasto pagado al registrarlo no escribe `expense_payments`: su propio
     -- asiento acredita la cuenta desde la que salió la plata (20261219030000).
     LEFT JOIN LATERAL ( SELECT (COALESCE(sum((line.credit_amount - line.debit_amount)), (0)::numeric))::numeric(14,2) AS paid_amount
           FROM (journal_entries entry
             JOIN journal_lines line ON ((line.entry_id = entry.id)))
          WHERE ((payment.payment_count = 0) AND (entry.tenant_id = expense.tenant_id) AND (entry.source_document_type = 'expense'::text) AND (entry.source_document_id = expense.id) AND (entry.status = 'posted'::text) AND (line.account_id = expense.payment_account_id))) direct ON (true))
  WHERE (expense.supplier_id IS NOT NULL)
UNION ALL
 SELECT payment.tenant_id,
    invoice.supplier_id,
    supplier.party_id,
    'purchase_payment'::text AS event_type,
    payment.id AS event_id,
    payment.date AS event_date,
    invoice.invoice_number AS document_number,
    'recorded'::text AS event_status,
    'recorded'::text AS payment_status,
    'CLP'::text AS currency_code,
    (payment.amount)::numeric(14,2) AS gross_amount,
    (payment.amount)::numeric(14,2) AS paid_amount,
    NULL::numeric(14,2) AS balance_amount,
    (1)::bigint AS payment_count,
    true AS is_recognized,
        CASE
            WHEN (invoice.status = ANY (ARRAY['confirmed'::text, 'received'::text, 'paid'::text])) THEN 'complete'::text
            ELSE 'needs_review'::text
        END AS data_quality_status,
    invoice.id AS source_document_id,
    jsonb_build_object('payment_id', payment.id, 'parent_status', invoice.status) AS metadata
   FROM ((purchase_payments payment
     JOIN purchase_invoices invoice ON (((invoice.tenant_id = payment.tenant_id) AND (invoice.id = payment.invoice_id))))
     JOIN suppliers supplier ON (((supplier.tenant_id = invoice.tenant_id) AND (supplier.id = invoice.supplier_id))))
  WHERE ((invoice.supplier_id IS NOT NULL) AND (payment.deleted_at IS NULL))
UNION ALL
 SELECT note.tenant_id,
    invoice.supplier_id,
    supplier.party_id,
    'purchase_credit_note'::text AS event_type,
    note.id AS event_id,
    note.issue_date AS event_date,
    note.credit_note_number AS document_number,
    note.status AS event_status,
        CASE
            WHEN (note.status = 'posted'::text) THEN 'credited'::text
            ELSE 'void'::text
        END AS payment_status,
    'CLP'::text AS currency_code,
    ((- note.total_amount))::numeric(14,2) AS gross_amount,
    (0)::numeric(14,2) AS paid_amount,
    NULL::numeric(14,2) AS balance_amount,
    (0)::bigint AS payment_count,
    (note.status = 'posted'::text) AS is_recognized,
        CASE
            WHEN (note.status <> 'posted'::text) THEN 'not_recognized'::text
            WHEN ((entry.id IS NULL) OR (entry.status <> 'posted'::text)) THEN 'needs_review'::text
            ELSE 'complete'::text
        END AS data_quality_status,
    invoice.id AS source_document_id,
    jsonb_build_object('credit_note_id', note.id, 'journal_entry_id', note.journal_entry_id, 'official_dte_status', note.official_dte_status) AS metadata
   FROM (((purchase_credit_notes note
     JOIN purchase_invoices invoice ON (((invoice.tenant_id = note.tenant_id) AND (invoice.id = note.purchase_invoice_id))))
     JOIN suppliers supplier ON (((supplier.tenant_id = invoice.tenant_id) AND (supplier.id = invoice.supplier_id))))
     LEFT JOIN journal_entries entry ON (((entry.tenant_id = note.tenant_id) AND (entry.id = note.journal_entry_id))))
  WHERE (invoice.supplier_id IS NOT NULL)
UNION ALL
 SELECT refund.tenant_id,
    invoice.supplier_id,
    supplier.party_id,
    'purchase_supplier_refund'::text AS event_type,
    refund.id AS event_id,
    refund.refunded_at AS event_date,
    refund.refund_number AS document_number,
    refund.status AS event_status,
        CASE
            WHEN (refund.status = 'posted'::text) THEN 'refunded'::text
            ELSE 'void'::text
        END AS payment_status,
    'CLP'::text AS currency_code,
    (refund.amount)::numeric(14,2) AS gross_amount,
    ((- refund.amount))::numeric(14,2) AS paid_amount,
    NULL::numeric(14,2) AS balance_amount,
    (1)::bigint AS payment_count,
    (refund.status = 'posted'::text) AS is_recognized,
        CASE
            WHEN (refund.status <> 'posted'::text) THEN 'not_recognized'::text
            WHEN ((entry.id IS NULL) OR (entry.status <> 'posted'::text)) THEN 'needs_review'::text
            ELSE 'complete'::text
        END AS data_quality_status,
    invoice.id AS source_document_id,
    jsonb_build_object('supplier_refund_id', refund.id, 'purchase_credit_note_id', refund.purchase_credit_note_id, 'journal_entry_id', refund.journal_entry_id) AS metadata
   FROM (((purchase_supplier_refunds refund
     JOIN purchase_invoices invoice ON (((invoice.tenant_id = refund.tenant_id) AND (invoice.id = refund.purchase_invoice_id))))
     JOIN suppliers supplier ON (((supplier.tenant_id = invoice.tenant_id) AND (supplier.id = invoice.supplier_id))))
     LEFT JOIN journal_entries entry ON (((entry.tenant_id = refund.tenant_id) AND (entry.id = refund.journal_entry_id))))
  WHERE (invoice.supplier_id IS NOT NULL)
UNION ALL
 SELECT payment.tenant_id,
    expense.supplier_id,
    supplier.party_id,
    'expense_payment'::text AS event_type,
    payment.id AS event_id,
    payment.payment_date AS event_date,
    expense.expense_number AS document_number,
        CASE
            WHEN (payment.reversal_of_id IS NULL) THEN 'recorded'::text
            ELSE 'reversal'::text
        END AS event_status,
        CASE
            WHEN (payment.reversal_of_id IS NULL) THEN 'recorded'::text
            ELSE 'compensation'::text
        END AS payment_status,
    expense.currency AS currency_code,
    payment.amount AS gross_amount,
    payment.amount AS paid_amount,
    NULL::numeric(14,2) AS balance_amount,
    (1)::bigint AS payment_count,
    true AS is_recognized,
        CASE
            WHEN (expense.posting_status = 'posted'::text) THEN 'complete'::text
            ELSE 'needs_review'::text
        END AS data_quality_status,
    expense.id AS source_document_id,
    jsonb_build_object('payment_id', payment.id, 'reversal_of_id', payment.reversal_of_id, 'parent_posting_status', expense.posting_status) AS metadata
   FROM ((expense_payments payment
     JOIN expenses expense ON (((expense.tenant_id = payment.tenant_id) AND (expense.id = payment.expense_id))))
     JOIN suppliers supplier ON (((supplier.tenant_id = expense.tenant_id) AND (supplier.id = expense.supplier_id))))
  WHERE (expense.supplier_id IS NOT NULL);

commit;
