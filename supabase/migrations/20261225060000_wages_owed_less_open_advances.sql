-- El sueldo por pagar descuenta el anticipo que ya se entregó, y la hora trabajada vale lo que se pagó
-- por ella (inspección de Recursos humanos, 2026-12-25).
--
-- 1. «Disponible», «Hoy» y el asistente contaban la semana completa aunque hubiera un anticipo
--    vigente, y Nóminas la muestra con el anticipo descontado desde el 2026-11-08. Esa plata ya
--    salió de la caja: se contaba dos veces.
-- 2. El costo de las horas usaba el valor de la ficha de hoy también para las semanas ya
--    guardadas con otro valor: noviembre de 2026 salía 8 % bajo lo pagado. Ahora vale la tarifa
--    de la nómina de esa semana y, si no hay, la de la ficha.
--
-- No paga, no cambia una nómina ni escribe una tarifa.
-- Pruebas: supabase/tests/wages_owed_less_open_advances.sql, business_cuts.sql, what_is_left_to_buy.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261225060000_wages_owed_less_open_advances.sql

begin;
set local lock_timeout = '5s';

create or replace function public.worked_hour_rate_internal(p_tenant_id uuid, p_employee_id uuid, p_day date)
returns numeric
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(
    (select line.hourly_rate
       from public.payroll_voucher_lines line
       join public.payroll_vouchers voucher on voucher.id = line.voucher_id and voucher.tenant_id = line.tenant_id
      where line.tenant_id = p_tenant_id and line.employee_id = p_employee_id and line.is_included and line.hourly_rate > 0
        and voucher.status <> 'voided' and p_day between voucher.period_start and voucher.period_end
      order by voucher.created_at desc limit 1),
    (select person.hourly_rate from public.employees person where person.tenant_id = p_tenant_id and person.id = p_employee_id),
    0)
$function$;
comment on function public.worked_hour_rate_internal(uuid, uuid, date) is
  'Cuánto vale la hora de una persona un día: la tarifa de la nómina de esa semana y, si no está guardada, la de su ficha.';
revoke all on function public.worked_hour_rate_internal(uuid, uuid, date) from public, anon, authenticated, service_role;

create or replace function public.wages_owed_internal(p_tenant_id uuid, p_now timestamptz default now())
returns table (week date, due_on date, amount numeric, voucher_id uuid, estimated boolean)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with place as (
    select zones.zone, (p_now at time zone zones.zone)::date as today,
           date_trunc('week', p_now at time zone zones.zone)::date as monday
      from (select public.workshop_time_zone_internal(p_tenant_id) as zone) zones
  ), latest as (
    select distinct on (voucher.period_start) voucher.id, voucher.period_start, voucher.period_end,
           voucher.status, voucher.paid_at, voucher.total_amount
      from public.payroll_vouchers voucher
     where voucher.tenant_id = p_tenant_id and voucher.status <> 'voided' and voucher.total_amount > 0
     order by voucher.period_start, voucher.created_at desc
  ), saved as (
    -- Una pagada vuelve en cero: se sabe que no se debe, y no cae en el promedio.
    select latest.*, latest.status = 'paid' and coalesce((latest.paid_at at time zone place.zone)::date <= place.today, true) as settled
      from place cross join latest
     where latest.period_start >= place.monday - 7 or latest.status <> 'paid'
  ), pending as (
    -- Lo que falta de cada persona se cuenta igual que en Nóminas
    -- (`get_payroll_voucher_line_settlements_internal`), con los pagos hechos hasta ese día.
    select saved.period_start as week, saved.period_end as closes, saved.id as voucher_id, line.employee_id, line.id::text as line_key,
           greatest(line.total_amount
             - coalesce((select sum(payment.amount) from public.expense_payments payment
                          where payment.tenant_id = p_tenant_id and payment.expense_id = line.expense_id
                            and (payment.payment_date at time zone place.zone)::date <= place.today), 0)
             - coalesce((select sum(allocation.amount) from public.employee_advance_allocations allocation
                          where allocation.tenant_id = p_tenant_id and allocation.voucher_line_id = line.id), 0)
             - coalesce((select sum(concept.amount) from public.payroll_payment_workspace_concept_dispositions concept
                          where concept.tenant_id = p_tenant_id and concept.voucher_line_id = line.id
                            and concept.disposition = 'included_in_payroll_total'), 0), 0) as due
      from place cross join saved
      join public.payroll_voucher_lines line on line.tenant_id = p_tenant_id and line.voucher_id = saved.id and line.is_included
     where not saved.settled
    union all
    -- La semana que terminó y nadie guardó: las horas marcadas por el valor de cada persona.
    select place.monday - 7, place.monday - 1, null::uuid, person.id, '', sum(shift.worked_hours * coalesce(person.hourly_rate, 0))
      from place cross join public.attendances shift
      join public.employees person on person.id = shift.employee_id and person.tenant_id = p_tenant_id
     where shift.tenant_id = p_tenant_id and shift.worked_hours > 0
       and shift.check_in >= (place.monday - 7)::timestamp at time zone place.zone
       and shift.check_in < place.monday::timestamp at time zone place.zone
       and not exists (select 1 from latest where latest.period_start = place.monday - 7)
     group by place.monday, person.id
  ), reached as (
    -- El anticipo vigente ya salió de la caja: se descuenta del primer sueldo impago que cierra
    -- ese día o después, y lo que sobra pasa a la semana siguiente. Es el reparto de
    -- `PayrollAdvanceProjection`, que es lo que Nóminas muestra en «A pagar».
    select pending.*,
           sum(pending.due) over (partition by pending.employee_id order by pending.closes, pending.week, pending.line_key) as due_so_far,
           coalesce((select sum(advance.amount - advance.amount_applied) from public.employee_advances advance
                      where advance.tenant_id = p_tenant_id and advance.employee_id = pending.employee_id
                        and advance.status in ('open', 'partially_applied') and advance.amount > advance.amount_applied
                        and (advance.paid_at at time zone place.zone)::date <= least(pending.closes, place.today)), 0) as given
      from place cross join pending
  ), covered as (
    select reached.*, reached.due_so_far + least(0, min(reached.given - reached.due_so_far)
             over (partition by reached.employee_id order by reached.closes, reached.week, reached.line_key)) as advanced_so_far
      from reached
  ), netted as (
    select covered.week, covered.voucher_id,
           covered.due - (covered.advanced_so_far - coalesce(lag(covered.advanced_so_far)
             over (partition by covered.employee_id order by covered.closes, covered.week, covered.line_key), 0)) as left_to_pay,
           covered.due
      from covered
  )
  select saved.period_start, date_trunc('week', saved.period_end::timestamp)::date + 7,
         case when saved.settled then 0
              else coalesce((select sum(netted.left_to_pay) from netted where netted.voucher_id = saved.id), saved.total_amount) end,
         saved.id, false
    from saved
  union all
  select worked.week, worked.week + 7, worked.left_to_pay, null::uuid, true
    from (select netted.week, round(sum(netted.left_to_pay)) as left_to_pay, round(sum(netted.due)) as due
            from netted where netted.voucher_id is null group by netted.week) worked
   where worked.due > 0
$function$;
comment on function public.wages_owed_internal(uuid, timestamptz) is
  'Los sueldos que se deben, por semana: lo que falta pagar de la nómina guardada (cero si ya se pagó) o, en la semana que terminó sin guardarse, las horas marcadas por su valor. Descuenta los anticipos vigentes, como «A pagar» en Nóminas.';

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
           case p_measure when 'wages' then shift.worked_hours * public.worked_hour_rate_internal(p_tenant_id, person.id, (shift.check_in at time zone v_zone)::date) else shift.worked_hours end,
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
           sum(shift.worked_hours * public.worked_hour_rate_internal(p_tenant_id, person.id, (shift.check_in at time zone v_zone)::date)) as pay
      from public.attendances shift
      join public.employees person on person.id = shift.employee_id and person.tenant_id = shift.tenant_id
     where shift.tenant_id = p_tenant_id and shift.worked_hours > 0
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
    select jsonb_build_object('idleStockProducts', count(*), 'idleStockCost', round(coalesce(sum(idle.cost_value), 0)))
      from public.idle_stock_internal(p_tenant_id, p_now) idle);

  -- El IVA de las tarjetas va aparte: las filas del mes las lee también el
  -- asistente, que espera las claves de siempre.
  return jsonb_build_object('months', coalesce(v_rows, '[]'::jsonb), 'books', v_books, 'cardVat', v_taxes);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_strategic_dashboard_metrics(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_start timestamp with time zone := least(p_start_date, p_end_date);
  v_end timestamp with time zone := greatest(p_start_date, p_end_date);
  v_zone text;
  v_week date;
  -- El ciclo del trabajo es el de «Métricas»: la misma función, no otra cuenta.
  v_cycle jsonb;
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required'
      using errcode = '42501';
  end if;

  if v_end = v_start then
    v_end := v_start + interval '1 day';
  end if;

  -- La última semana del gráfico: la del último momento del período, en la
  -- zona del taller.
  v_zone := public.workshop_time_zone_internal(v_tenant_id);
  v_week := date_trunc('week', (v_end - interval '1 microsecond') at time zone v_zone)::date;
  v_cycle := public.workshop_operation_metrics_internal_v1(
    v_tenant_id,
    (v_start at time zone v_zone)::date,
    ((v_end - interval '1 microsecond') at time zone v_zone)::date
  );

  return (
    with
    physical_jobs as (
      select job.*
      from public.mechanic_jobs job
      left join public.customers customer
        on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
      left join public.bikes bike
        on bike.id = job.bike_id and bike.tenant_id = job.tenant_id
      where job.tenant_id = v_tenant_id
        and job.deleted_at is null
        -- Los trabajos de prueba no son del taller (R-47).
        and not public.mechanic_job_is_test_fixture_internal(job.job_number,
          job.client_request, job.diagnosis, job.work_performed, job.notes,
          customer.name, bike.brand, bike.model, bike.year, bike.serial_number)
        and coalesce(job.workflow_kind, 'service') in ('service', 'warranty', 'quotation')
        and coalesce(job.intake_kind, case when job.bike_id is null then 'unspecified' else 'bike' end)
          not in ('none')
    ),
    milestones as materialized (
      -- Cuándo se entregó cada trabajo lo dicen los hitos, y nadie más.
      select milestone.job_id, milestone.delivered_at, job.deadline
        from public.mechanic_job_milestones_internal_v1(v_tenant_id) milestone
        join public.mechanic_jobs job
          on job.id = milestone.job_id and job.tenant_id = v_tenant_id
       where not milestone.is_test_fixture
         and milestone.delivered_at is not null
    ),
    delivered_cycles as (
      select milestone.delivered_at, milestone.deadline
        from milestones milestone
       where milestone.delivered_at >= v_start
         and milestone.delivered_at < v_end
    ),
    active_jobs as (
      select
        active.job_id,
        active.deadline,
        greatest(extract(epoch from (now() - job.arrival_date)) / 86400.0, 0) as age_days
      -- «Carga actual» es la tabla «Trabajos activos»: la misma regla y a esta
      -- hora, sin importar el período elegido (R-24).
      from public.workshop_active_jobs_internal_v1(v_tenant_id) active
      join public.mechanic_jobs job
        on job.id = active.job_id and job.tenant_id = v_tenant_id
    ),
    workshop_invoices as (
      select
        job.id as job_id,
        job.actual_labor_hours,
        job.estimated_duration_hours,
        job.labor_cost,
        invoice.id as invoice_id,
        invoice.date,
        coalesce(invoice.net_amount, invoice.subtotal, 0)::numeric as net_amount
      from physical_jobs job
      join public.sales_invoices invoice
        on invoice.id = job.invoice_id
       and invoice.tenant_id = v_tenant_id
      where invoice.date >= v_start
        and invoice.date < v_end
        and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
        and coalesce(job.workflow_kind, 'service') in ('service', 'warranty')
    ),
    sales_invoice_scope as (
      select
        invoice.id,
        invoice.date,
        coalesce(invoice.net_amount, invoice.subtotal, 0)::numeric as net_amount,
        invoice.items
      from public.sales_invoices invoice
      where invoice.tenant_id = v_tenant_id
        and invoice.date >= v_start
        and invoice.date < v_end
        and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
    ),
    invoice_items as (
      select
        invoice.id as invoice_id,
        invoice.date,
        item.value as item,
        case when line_totals.line_total > 0
          then invoice.net_amount / line_totals.line_total
          else 1 end as net_factor
      from sales_invoice_scope invoice
      cross join lateral (
        select coalesce(sum(
          case when coalesce(raw.value ->> 'line_total', '') ~ '^-?[0-9]+([.][0-9]+)?$'
            then (raw.value ->> 'line_total')::numeric else 0 end
        ), 0) as line_total
        from jsonb_array_elements(
          case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
        ) raw(value)
      ) line_totals
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
      ) item(value)
    ),
    classified_sales as (
      select
        invoice_id,
        date,
        nullif(item ->> 'product_id', '') as product_id,
        coalesce(nullif(item ->> 'product_name', ''), 'Producto') as product_name,
        case
          when (
            item ? 'is_service'
            and lower(coalesce(item ->> 'is_service', '')) in ('true', 't', '1')
          ) or lower(coalesce(item ->> 'item_type', '')) = 'service'
            then 'service'
          when (
            item ? 'is_service'
            and lower(coalesce(item ->> 'is_service', '')) in ('false', 'f', '0')
          ) or lower(coalesce(item ->> 'item_type', '')) in (
            'product', 'part', 'accessory'
          )
            then 'product'
          else 'unknown'
        end as sale_kind,
        case when coalesce(item ->> 'quantity', '') ~ '^-?[0-9]+([.][0-9]+)?$'
          then (item ->> 'quantity')::numeric else 0 end as quantity,
        (
          case when coalesce(item ->> 'line_total', '') ~ '^-?[0-9]+([.][0-9]+)?$'
            then (item ->> 'line_total')::numeric else 0 end
        ) * net_factor as net_sales,
        case when item ? 'cost'
          and coalesce(item ->> 'cost', '') ~ '^-?[0-9]+([.][0-9]+)?$'
          then (item ->> 'cost')::numeric
          else null end as unit_cost
      from invoice_items
    ),
    sales_mix as (
      select
        coalesce(sum(net_sales) filter (where sale_kind = 'product'), 0) as product_sales,
        coalesce(sum(net_sales) filter (where sale_kind = 'service'), 0) as service_sales,
        coalesce(sum(net_sales) filter (where sale_kind = 'unknown'), 0) as unknown_sales,
        coalesce(sum(net_sales) filter (where sale_kind = 'product' and unit_cost is not null), 0) as product_sales_with_cost,
        coalesce(sum(unit_cost * quantity) filter (where sale_kind = 'product' and unit_cost is not null), 0) as product_cogs
      from classified_sales
    ),
    workshop_sales_mix as (
      select
        coalesce(sum(line.net_sales) filter (where line.sale_kind = 'product'), 0) as product_sales,
        coalesce(sum(line.net_sales) filter (where line.sale_kind = 'service'), 0) as service_sales,
        coalesce(sum(line.net_sales) filter (where line.sale_kind = 'unknown'), 0) as unknown_sales
      from classified_sales line
      join workshop_invoices invoice on invoice.invoice_id = line.invoice_id
    ),
    product_sales as (
      select
        product_id,
        max(product_name) as product_name,
        sum(quantity) as units,
        sum(net_sales) as sales
      from classified_sales
      where product_id is not null and sale_kind = 'product'
      group by product_id
    ),
    business_capacity as (
      -- Las horas de verdad abiertas: turnos, feriados y días cerrados (R-48).
      select public.workshop_open_hours_internal(v_tenant_id, v_start, v_end) as open_hours
    ),
    mechanics as (
      select employee.id, coalesce(employee.hourly_rate, 0)::numeric as hourly_rate
      from public.employees employee
      where employee.tenant_id = v_tenant_id
        and lower(coalesce(employee.status, 'active')) = 'active'
        and lower(coalesce(employee.job_title, '')) ~ '^mec[aá]nico'
    ),
    mechanic_attendance as (
      select
        attendance.employee_id,
        greatest(
          extract(epoch from (
            least(coalesce(attendance.check_out, v_end), v_end)
              - greatest(attendance.check_in, v_start)
          )) / 3600.0 - coalesce(attendance.break_minutes, 0)::numeric / 60.0,
          0
        ) as attended_hours,
        public.worked_hour_rate_internal(v_tenant_id, attendance.employee_id,
          (attendance.check_in at time zone public.workshop_time_zone_internal(v_tenant_id))::date) as hourly_rate
      from public.attendances attendance
      join mechanics mechanic on mechanic.id = attendance.employee_id
      where attendance.tenant_id = v_tenant_id
        and attendance.check_in < v_end
        and coalesce(attendance.check_out, v_end) > v_start
        and lower(coalesce(attendance.status, '')) not in ('rejected', 'cancelled', 'canceled')
    ),
    payroll_cost as (
      select
        coalesce(sum(
          case when lower(coalesce(voucher.status, '')) = 'paid'
            then line.total_amount * greatest(
              0,
              least(voucher.period_end, (v_end at time zone 'America/Santiago')::date - 1)
                - greatest(voucher.period_start, (v_start at time zone 'America/Santiago')::date)
                + 1
            )::numeric / greatest(1, voucher.period_end - voucher.period_start + 1)
            else 0 end
        ), 0) as paid_cost,
        coalesce(sum(
          case when lower(coalesce(voucher.status, '')) <> 'paid'
            then line.total_amount * greatest(
              0,
              least(voucher.period_end, (v_end at time zone 'America/Santiago')::date - 1)
                - greatest(voucher.period_start, (v_start at time zone 'America/Santiago')::date)
                + 1
            )::numeric / greatest(1, voucher.period_end - voucher.period_start + 1)
            else 0 end
        ), 0) as pending_cost,
        count(*) as line_count
      from public.payroll_voucher_lines line
      join public.payroll_vouchers voucher
        on voucher.id = line.voucher_id
       and voucher.tenant_id = v_tenant_id
      join mechanics mechanic on mechanic.id = line.employee_id
      where line.tenant_id = v_tenant_id
        and line.is_included = true
        and voucher.period_start < (v_end at time zone 'America/Santiago')::date
        and voucher.period_end >= (v_start at time zone 'America/Santiago')::date
    ),
    weekly_axis as (
      select (v_week - 7 * back)::timestamp at time zone v_zone as week_start,
             least((v_week - 7 * back + 7)::timestamp at time zone v_zone, v_end) as week_end
      from generate_series(0, 7) as back
    ),
    weekly_flow as (
      -- Ocho semanas enteras hasta el fin del período. Recortarlas al período
      -- mostraba en cero las semanas de antes de un mes.
      select
        axis.week_start,
        (
          select count(*)::integer
          from milestones milestone
          where milestone.delivered_at >= axis.week_start
            and milestone.delivered_at < axis.week_end
        ) as deliveries
      from weekly_axis axis
      order by axis.week_start
    )
    select jsonb_build_object(
      'period', jsonb_build_object(
        'start', v_start,
        'end', v_end,
        'days', greatest(1, ceil(extract(epoch from (v_end - v_start)) / 86400.0)::integer)
      ),
      'flow', jsonb_build_object(
        -- Del presupuesto enviado al sí del cliente, del sí al primer «En
        -- curso» y de ahí a «lista»: horas con el taller abierto.
        'approvalMedianHours', (v_cycle #>> '{path,decision,median}')::numeric,
        'approvalSamples', coalesce((v_cycle #>> '{path,decision,n}')::integer, 0),
        'startMedianHours', (v_cycle #>> '{path,cola,median}')::numeric,
        'startSamples', coalesce((v_cycle #>> '{path,cola,n}')::integer, 0),
        'executionMedianHours', (v_cycle #>> '{path,paso,median}')::numeric,
        'executionSamples', coalesce((v_cycle #>> '{path,paso,n}')::integer, 0),
        -- De la llegada a la entrega, en días corridos: lo que vive el cliente.
        'totalMedianHours', (v_cycle #>> '{stay,median_days}')::numeric * 24,
        'totalSamples', coalesce((v_cycle #>> '{stay,n}')::integer, 0),
        'deliveredCount', (v_cycle #>> '{coverage,ready,delivered}')::integer,
        'onTimeRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where delivered_at <= deadline)::numeric / count(*) end
          from delivered_cycles where deadline is not null
        ),
        'onTimeSamples', (select count(*) from delivered_cycles where deadline is not null),
        -- Aprobados de los presupuestos enviados que ya tienen respuesta.
        'approvalRate', (v_cycle #>> '{quotes,approved}')::numeric / nullif(
          (v_cycle #>> '{quotes,approved}')::numeric + (v_cycle #>> '{quotes,rejected}')::numeric, 0),
        'decisionSamples', (v_cycle #>> '{quotes,approved}')::integer + (v_cycle #>> '{quotes,rejected}')::integer
      ),
      'load', jsonb_build_object(
        'activeCount', (select count(*) from active_jobs),
        'overdueCount', (
          select count(*) from active_jobs
          where (deadline at time zone v_zone)::date < (now() at time zone v_zone)::date
        ),
        'ageBuckets', jsonb_build_array(
          jsonb_build_object('label', '0–2 días', 'count', (select count(*) from active_jobs where age_days < 3)),
          jsonb_build_object('label', '3–5 días', 'count', (select count(*) from active_jobs where age_days >= 3 and age_days < 6)),
          jsonb_build_object('label', '6–10 días', 'count', (select count(*) from active_jobs where age_days >= 6 and age_days < 11)),
          jsonb_build_object('label', '11+ días', 'count', (select count(*) from active_jobs where age_days >= 11))
        )
      ),
      'value', jsonb_build_object(
        'netSales', coalesce((select sum(net_amount) from workshop_invoices), 0),
        'averageTicket', coalesce((select avg(net_amount) from workshop_invoices), 0),
        'invoiceCount', (select count(*) from workshop_invoices),
        'serviceSales', (select service_sales from sales_mix),
        'productSales', (select product_sales from sales_mix),
        'unclassifiedSales', (select unknown_sales from sales_mix),
        'serviceSalesShare', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else service_sales / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'productSalesShare', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else product_sales / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'unclassifiedSalesShare', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else unknown_sales / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'classificationCoverageRate', (
          select case when service_sales + product_sales + unknown_sales <= 0 then null
            else (service_sales + product_sales)
              / (service_sales + product_sales + unknown_sales) end
          from sales_mix
        ),
        'workshopServiceSales', (select service_sales from workshop_sales_mix),
        'workshopProductSales', (select product_sales from workshop_sales_mix),
        'workshopUnclassifiedSales', (select unknown_sales from workshop_sales_mix),
        'productCostCoverageRate', (
          select case when product_sales <= 0 then null
            else product_sales_with_cost / product_sales end from sales_mix
        ),
        'productCogs', (select product_cogs from sales_mix),
        'productGrossContribution', (
          select product_sales_with_cost - product_cogs from sales_mix
        ),
        'productGrossMarginRate', (
          select case when product_sales_with_cost <= 0 then null
            else (product_sales_with_cost - product_cogs) / product_sales_with_cost end
          from sales_mix
        ),
        'actualHours', coalesce((select sum(actual_labor_hours) from workshop_invoices where actual_labor_hours > 0), 0),
        'actualHoursJobs', (select count(*) from workshop_invoices where actual_labor_hours > 0),
        'laborHourCoverageRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where actual_labor_hours > 0)::numeric / count(*) end
          from workshop_invoices
        ),
        'netSalesPerLaborHour', (
          select case when coalesce(sum(actual_labor_hours) filter (where actual_labor_hours > 0), 0) = 0 then null
            else sum(net_amount) filter (where actual_labor_hours > 0)
              / sum(actual_labor_hours) filter (where actual_labor_hours > 0) end
          from workshop_invoices
        ),
        'estimateAccuracyRate', (
          select case when count(*) = 0 then null
            else count(*) filter (
              where abs(actual_labor_hours - estimated_duration_hours)
                <= estimated_duration_hours * 0.20
            )::numeric / count(*) end
          from workshop_invoices
          where actual_labor_hours > 0 and estimated_duration_hours > 0
        ),
        'estimateSamples', (
          select count(*) from workshop_invoices
          where actual_labor_hours > 0 and estimated_duration_hours > 0
        ),
        'businessOpenHours', (select open_hours from business_capacity),
        'mechanicAttendanceHours', coalesce((select sum(attended_hours) from mechanic_attendance), 0),
        'mechanicCount', (select count(*) from mechanics),
        'mechanicEquivalentCoverage', (
          select case when capacity.open_hours <= 0 then null
            else coalesce(sum(attendance.attended_hours), 0) / capacity.open_hours end
          from business_capacity capacity
          left join mechanic_attendance attendance on true
          group by capacity.open_hours
        ),
        'productiveUtilizationRate', (
          select case when coalesce(sum(attendance.attended_hours), 0) <= 0 then null
            else coalesce((
              select sum(actual_labor_hours)
              from workshop_invoices where actual_labor_hours > 0
            ), 0) / sum(attendance.attended_hours) end
          from mechanic_attendance attendance
        ),
        'netSalesPerAttendanceHour', (
          select case when coalesce(sum(attendance.attended_hours), 0) <= 0 then null
            else coalesce((select sum(net_amount) from workshop_invoices), 0)
              / sum(attendance.attended_hours) end
          from mechanic_attendance attendance
        ),
        'serviceSalesPerAttendanceHour', (
          select case when coalesce(sum(attendance.attended_hours), 0) <= 0 then null
            else coalesce((select service_sales from workshop_sales_mix), 0)
              / sum(attendance.attended_hours) end
          from mechanic_attendance attendance
        ),
        'paidMechanicCost', (select paid_cost from payroll_cost),
        'pendingMechanicCost', (select pending_cost from payroll_cost),
        'attendanceEstimatedMechanicCost', (
          select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance
        ),
        'mechanicCostSource', (
          select case
            when line_count > 0 and pending_cost > 0 and paid_cost > 0 then 'paid_and_pending_payroll'
            when line_count > 0 and pending_cost > 0 then 'pending_payroll'
            when line_count > 0 then 'paid_payroll'
            else 'attendance_estimate'
          end from payroll_cost
        ),
        'mechanicCostUsed', (
          select case when line_count > 0 then paid_cost + pending_cost
            else (select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance)
          end from payroll_cost
        ),
        'laborContribution', (
          select coalesce((select service_sales from workshop_sales_mix), 0)
            - case when line_count > 0 then paid_cost + pending_cost
              else (select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance) end
          from payroll_cost
        ),
        'laborContributionRate', (
          select case when coalesce((select service_sales from workshop_sales_mix), 0) <= 0 then null
            else (
              coalesce((select service_sales from workshop_sales_mix), 0)
                - case when line_count > 0 then paid_cost + pending_cost
                  else (select coalesce(sum(attended_hours * hourly_rate), 0) from mechanic_attendance) end
            ) / (select service_sales from workshop_sales_mix) end
          from payroll_cost
        ),
        'jobAssignmentCoverageRate', (
          select case when count(*) = 0 then null
            else count(*) filter (
              where job.assigned_to is not null
                and exists (select 1 from mechanics mechanic where mechanic.id = job.assigned_to)
            )::numeric / count(*) end
          from physical_jobs job
          where job.arrival_date >= v_start and job.arrival_date < v_end
        )
      ),
      'inventory', jsonb_build_object(
        'soldProducts', (select count(*) from product_sales where units > 0),
        'unitsSold', coalesce((select sum(units) from product_sales where units > 0), 0),
        'stockCoverDays', (
          select case when coalesce(sum(sales.units), 0) <= 0 then null
            else sum(greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0))::numeric
              / (sum(sales.units) / greatest(1, ceil(extract(epoch from (v_end - v_start)) / 86400.0))) end
          from product_sales sales
          join public.products product
            on product.id::text = sales.product_id
           and product.tenant_id = v_tenant_id
          where sales.units > 0
        ),
        'stagnantProductCount', (
          select count(*)
          from public.products product
          left join product_sales sales on sales.product_id = product.id::text and sales.units > 0
          where product.tenant_id = v_tenant_id
            and product.is_active = true
            and coalesce(product.is_service, false) = false
            and greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0) > 0
            and sales.product_id is null
        ),
        'stagnantStockValue', (
          select coalesce(sum(
            greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0)
              * coalesce(product.cost, 0)
          ), 0)
          from public.products product
          left join product_sales sales on sales.product_id = product.id::text and sales.units > 0
          where product.tenant_id = v_tenant_id
            and product.is_active = true
            and coalesce(product.is_service, false) = false
            and greatest(coalesce(product.stock_quantity, product.inventory_qty, 0), 0) > 0
            and sales.product_id is null
        ),
        'topProducts', coalesce((
          select jsonb_agg(jsonb_build_object(
            'productId', ranked.product_id,
            'name', ranked.product_name,
            'units', ranked.units,
            'sales', ranked.sales
          ) order by ranked.units desc, ranked.sales desc)
          from (
            select * from product_sales where units > 0 order by units desc, sales desc limit 5
          ) ranked
        ), '[]'::jsonb)
      ),
      'weekly', coalesce((
        select jsonb_agg(jsonb_build_object(
          'start', week_start,
          'deliveries', deliveries
        ) order by week_start)
        from weekly_flow
      ), '[]'::jsonb)
    )
  );
end;
$function$;

commit;
