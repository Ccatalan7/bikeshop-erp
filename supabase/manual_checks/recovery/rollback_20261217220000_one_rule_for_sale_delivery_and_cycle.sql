-- Devuelve las lecturas a como estaban antes de 20261217220000_one_rule_for_sale_delivery_and_cycle.
begin;
CREATE OR REPLACE FUNCTION public.assistant_analyze_cash_and_receivables_v3(p_horizon text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record; v_timezone text; v_business_date date; v_end_date date;
  v_cash_source_status text; v_book_liquid_funds_balance numeric;
  v_funds_to_receive_balance numeric;
  v_cash_account_count integer; v_receivables_source_status text;
  v_receivables_total numeric; v_overdue_receivables numeric;
  v_due_in_horizon_receivables numeric; v_no_due_date_receivables numeric;
  v_open_invoice_count integer; v_overdue_invoice_count integer;
  v_receivable_items jsonb := '[]'::jsonb; v_items jsonb;
  v_has_more boolean := false;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.accounting') authority;
  if p_horizon not in ('today','next_7_days','next_30_days')
     or p_limit not between 1 and 8 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
  into strict v_timezone from public.tenants tenant
  where tenant.id = v_authority.tenant_id and tenant.is_active is true;
  if not exists (select 1 from pg_timezone_names zone where zone.name = v_timezone) then
    raise exception 'Tenant timezone is invalid' using errcode = '42501';
  end if;
  v_business_date := (statement_timestamp() at time zone v_timezone)::date;
  v_end_date := v_business_date + case p_horizon
    when 'today' then 0 when 'next_7_days' then 7 else 30 end;

  begin
    with liquid_accounts as materialized (
      -- La cuenta puente de la máquina de tarjetas (payment_terminal_profiles)
      -- es plata cobrada que Transbank todavía no deposita: se dice aparte.
      select distinct account.id, exists (
          select 1 from public.payment_terminal_profiles terminal
          where terminal.tenant_id = v_authority.tenant_id
            and terminal.clearing_account_id = account.id
        ) is_clearing
      from public.payment_methods payment_method
      join public.accounts account on account.id = payment_method.account_id
        and account.tenant_id = payment_method.tenant_id
      where payment_method.tenant_id = v_authority.tenant_id
        and payment_method.is_active is true and account.is_active is true
        and account.type = 'asset'
    ), balances as (
      select liquid_account.id, liquid_account.is_clearing,
        coalesce(sum(journal_line.debit_amount - journal_line.credit_amount)
          filter (where journal_entry.id is not null), 0) balance
      from liquid_accounts liquid_account
      left join public.journal_lines journal_line
        on journal_line.tenant_id = v_authority.tenant_id
       and journal_line.account_id = liquid_account.id
      left join public.journal_entries journal_entry
        on journal_entry.id = journal_line.entry_id
       and journal_entry.tenant_id = journal_line.tenant_id
       and lower(journal_entry.status) = 'posted'
       and journal_entry.entry_date <= statement_timestamp()
      group by liquid_account.id, liquid_account.is_clearing
    )
    select count(*)::integer,
      coalesce(sum(balance) filter (where not is_clearing), 0),
      coalesce(sum(balance) filter (where is_clearing), 0)
    into v_cash_account_count, v_book_liquid_funds_balance,
      v_funds_to_receive_balance from balances;
    v_cash_source_status := case when v_cash_account_count = 0
      then 'verifiedEmpty' else 'success' end;
  exception when others then
    v_cash_source_status := 'unavailable'; v_cash_account_count := null;
    v_book_liquid_funds_balance := null;
    v_funds_to_receive_balance := null;
  end;

  begin
    with payment_totals as materialized (
      select payment.invoice_id, public.clp_round(sum(payment.amount)) amount
      from public.sales_payments payment
      where payment.tenant_id = v_authority.tenant_id and payment.deleted_at is null
      group by payment.invoice_id
    ), credit_totals as materialized (
      select credit.sales_invoice_id invoice_id,
        public.clp_round(sum(credit.total_amount)) amount
      from public.sales_credit_notes credit
      where credit.tenant_id = v_authority.tenant_id and credit.status = 'posted'
      group by credit.sales_invoice_id
    ), refund_totals as materialized (
      select refund.sales_invoice_id invoice_id,
        public.clp_round(sum(refund.amount)) amount
      from public.sales_customer_refunds refund
      where refund.tenant_id = v_authority.tenant_id and refund.status = 'posted'
      group by refund.sales_invoice_id
    ), settlement as materialized (
      select invoice.id entity_id, invoice.invoice_number, invoice.due_date,
        case when invoice.due_date is null then null
          else (invoice.due_date at time zone v_timezone)::date end due_business_date,
        greatest(greatest(public.clp_round(invoice.total)
          - coalesce(credit.amount, 0), 0)
          - greatest(coalesce(payment.amount, 0) - coalesce(refund.amount, 0), 0), 0)
          balance
      from public.sales_invoices invoice
      left join payment_totals payment on payment.invoice_id = invoice.id
      left join credit_totals credit on credit.invoice_id = invoice.id
      left join refund_totals refund on refund.invoice_id = invoice.id
      where invoice.tenant_id = v_authority.tenant_id
        and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','cancelado','cancelada','anulado','anulada'
        )
    ), open_receivables as materialized (
      select settlement.entity_id, settlement.invoice_number,
        settlement.due_date, settlement.due_business_date, settlement.balance,
        case when due_business_date is null then 'no_due_date'
          when due_business_date < v_business_date then 'overdue'
          when due_business_date = v_business_date then 'due_today'
          when due_business_date <= v_end_date then 'due_in_horizon'
          else 'later' end timing,
        case when due_business_date < v_business_date
          then v_business_date - due_business_date else null end days_overdue
      from settlement where balance > 0
    ), numbered as materialized (
      select open_receivables.entity_id, open_receivables.invoice_number,
        open_receivables.due_date, open_receivables.due_business_date,
        open_receivables.balance, open_receivables.timing,
        open_receivables.days_overdue,
        row_number() over (order by
        case timing when 'overdue' then 0 when 'due_today' then 1
          when 'due_in_horizon' then 2 when 'later' then 3 else 4 end,
        -- Entre las vencidas, la más grande; la más antigua suele ser la más chica.
        case when timing = 'overdue' then balance end desc nulls last,
        due_date nulls last, invoice_number, entity_id) ordinal
      from open_receivables
    )
    select count(*)::integer, coalesce(sum(balance), 0),
      coalesce(sum(balance) filter (where timing = 'overdue'), 0),
      coalesce(sum(balance) filter (where timing in ('due_today','due_in_horizon')), 0),
      coalesce(sum(balance) filter (where timing = 'no_due_date'), 0),
      count(*) filter (where timing = 'overdue')::integer,
      coalesce(jsonb_agg(jsonb_build_object(
        'kind','receivable','entityId',entity_id,
        'invoiceNumber',public.assistant_truncate_utf8_internal_v1(invoice_number,100),
        'balance',balance,'dueDate',due_business_date,
        'daysOverdue',days_overdue,'timing',timing
      ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb)
    into v_open_invoice_count, v_receivables_total, v_overdue_receivables,
      v_due_in_horizon_receivables, v_no_due_date_receivables,
      v_overdue_invoice_count, v_receivable_items
    from numbered;
    v_receivables_source_status := case when v_open_invoice_count = 0
      then 'verifiedEmpty' else 'success' end;
    v_has_more := v_open_invoice_count > p_limit;
  exception when others then
    v_receivables_source_status := 'unavailable'; v_receivables_total := null;
    v_overdue_receivables := null; v_due_in_horizon_receivables := null;
    v_no_due_date_receivables := null; v_open_invoice_count := null;
    v_overdue_invoice_count := null; v_receivable_items := '[]'::jsonb;
    v_has_more := false;
  end;
  v_items := jsonb_build_array(jsonb_build_object(
    'kind','summary','asOfDate',v_business_date,'horizon',p_horizon,
    'cashSourceStatus',v_cash_source_status,
    'bookLiquidFundsBalance',v_book_liquid_funds_balance,
    'fundsToReceiveBalance',v_funds_to_receive_balance,
    'cashAccountCount',v_cash_account_count,
    'receivablesSourceStatus',v_receivables_source_status,
    'receivablesTotal',v_receivables_total,
    'overdueReceivables',v_overdue_receivables,
    'dueInHorizonReceivables',v_due_in_horizon_receivables,
    'noDueDateReceivables',v_no_due_date_receivables,
    'openInvoiceCount',v_open_invoice_count,
    'overdueInvoiceCount',v_overdue_invoice_count
  )) || v_receivable_items;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_has_more
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_analyze_sales_period_v3(p_basis text, p_range_mode text, p_relative_period text, p_start_date text, p_end_date text, p_invoice_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '6000ms'
AS $function$
declare
  v_tenant uuid;
  v_zone text;
  v_today date;
  v_answer jsonb;
  v_item jsonb;
  v_from date;
  v_to date;
  v_before_from date;
  v_before_to date;
  v_unit text;
  v_series jsonb;
  v_before numeric;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.sales') authority;
  v_answer := public.assistant_analyze_sales_period_v2(p_basis, p_range_mode, p_relative_period, p_start_date, p_end_date, p_invoice_status);
  v_item := v_answer#>'{items,0}';
  v_from := (v_item->>'startDate')::date;
  v_to := (v_item->>'endDate')::date;
  select coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago') into v_zone from public.tenants t where t.id = v_tenant;
  v_today := (statement_timestamp() at time zone v_zone)::date;

  -- El anterior, a la misma altura: noviembre hasta el 16 contra diciembre
  -- hasta el 16. Un mes entero se compara con el mes entero de antes.
  if v_from = date_trunc('month', v_from)::date and (v_to = v_today or v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1)
     and v_to < (date_trunc('month', v_from) + interval '1 month')::date then
    v_before_from := (v_from - interval '1 month')::date;
    v_before_to := case when v_to = (date_trunc('month', v_from) + interval '1 month')::date - 1 then v_from - 1
                        else least((v_to - interval '1 month')::date, v_from - 1) end;
  elsif v_from = date_trunc('year', v_from)::date and v_to - v_from > 31 then
    v_before_from := (v_from - interval '1 year')::date;
    v_before_to := (v_to - interval '1 year')::date;
  else
    v_before_from := v_from - greatest(v_to - v_from + 1, 7);
    v_before_to := v_before_from + (v_to - v_from);
  end if;
  v_unit := case when v_to - v_from <= 31 then 'day' when v_to - v_from <= 120 then 'week' else 'month' end;

  -- Las mismas reglas que la cifra del período (`…_v2`): sin estado, lo
  -- emitido no cuenta las anuladas.
  with invoice as materialized (
    select i.id, i.total, (i.date at time zone v_zone)::date as on_day,
           case when lower(coalesce(i.status, '')) in ('cancelled', 'cancelado', 'cancelada', 'anulado', 'anulada') then 'cancelled'
                when lower(coalesce(i.status, '')) in ('paid', 'pagado', 'pagada') or coalesce(i.balance, 0) <= 0 then 'paid'
                else 'open' end as state
      from public.sales_invoices i
     where i.tenant_id = v_tenant and lower(coalesce(i.status, '')) not in ('draft', 'borrador')
  ), money as materialized (
    select i.on_day, i.total as amount
      from invoice i
     where p_basis = 'issued' and i.on_day between v_before_from and v_to
       and case p_invoice_status when 'any' then i.state <> 'cancelled' else i.state = p_invoice_status end
    union all
    select (p.date at time zone v_zone)::date, p.amount
      from public.sales_payments p
      join invoice i on i.id = p.invoice_id
     where p_basis = 'collected' and p.tenant_id = v_tenant and p.deleted_at is null and p.amount > 0
       and (p.date at time zone v_zone)::date between v_before_from and v_to
       and (p_invoice_status = 'any' or i.state = p_invoice_status)
  ), bucket as (
    select b::date as starts from generate_series(date_trunc(v_unit, v_from::timestamp), v_to::timestamp, ('1 ' || v_unit)::interval) b
  )
  select (select coalesce(sum(m.amount), 0) from money m where m.on_day between v_before_from and v_before_to),
         (select jsonb_agg(to_char(b.starts, 'YYYY-MM-DD') || '|' || round(coalesce((
                    select sum(m.amount) from money m
                     where m.on_day between v_from and v_to and date_trunc(v_unit, m.on_day::timestamp)::date = b.starts), 0))
                  order by b.starts) from bucket b)
    into v_before, v_series;
  -- Sin ventas anotadas desde antes, ese período está a medias y no se compara.
  if not exists (select 1 from public.sales_invoices i where i.tenant_id = v_tenant and (i.date at time zone v_zone)::date < v_before_from) then
    v_before := null;
  end if;

  return jsonb_set(v_answer, '{items,0}', v_item || jsonb_build_object(
    'previousStartDate', v_before_from, 'previousEndDate', v_before_to, 'previousTotalAmount', round(v_before),
    'chart', case p_basis when 'issued' then 'ventas-' else 'cobros-' end || v_from, 'chartUnit', v_unit, 'chartPoints', coalesce(v_series, '[]'::jsonb)));
end;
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
       and invoice.tenant_id = p_tenant_id and invoice.date >= v_read_from and invoice.date < v_read_to and invoice.voided_at is null
       and lower(coalesce(invoice.status, '')) not in ('draft', 'borrador', 'cancelled', 'canceled', 'cancelado', 'cancelada', 'anulado', 'anulada')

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
       and lower(coalesce(invoice.status, '')) not in ('draft', 'borrador')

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
       and lower(coalesce(purchase.status, '')) not in ('draft', 'borrador', 'cancelled', 'canceled', 'cancelado', 'cancelada', 'anulado', 'anulada')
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
$function$;

CREATE OR REPLACE FUNCTION public.catalog_hidden_details_v1(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_rows jsonb;
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);

  with hidden as (
    select p.id,
           lower(btrim(p.sku)) as sku_key,
           p.web_hidden_at,
           p.web_hidden_reason,
           p.updated_at
      from public.products p
     where p.tenant_id = p_tenant_id
       and coalesce(p.product_type, 'product') <> 'service'
       and not (coalesce(p.is_active, true)
                and coalesce(p.is_published, false)
                and coalesce(p.show_on_website, false))
  ), shown as (
    select lower(btrim(private.url_path_segment_decode_v1(
             substring(term.term from '^https://[^/]+/productos/[^/?#]+/([^/?#]+)$')
           ))) as sku_key,
           sum(term.impressions)::integer as impressions,
           sum(term.clicks)::integer as clicks
      from public.web_presence_search_terms term
     where term.tenant_id = p_tenant_id
       and term.kind = 'page'
       and term.day > current_date - 21
       and term.term ~ '^https://[^/]+/productos/[^/?#]+/[^/?#]+$'
       and term.term !~ '^https://[^/]+/productos/categoria/'
     group by 1
  ), lines as (
    select (line ->> 'product_id')::uuid as product_id,
           invoice.created_at
      from public.sales_invoices invoice
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
      ) as line
     where invoice.tenant_id = p_tenant_id
       and coalesce(invoice.status, '') not in ('cancelled', 'void', 'anulada', 'draft')
       and (line ->> 'product_id') ~ '^[0-9a-f-]{36}$'
  ), sold as (
    select lines.product_id, max(lines.created_at) as last_sale_at
      from lines
      join hidden on hidden.id = lines.product_id
     group by lines.product_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', hidden.id,
           'hidden_since', coalesce(hidden.web_hidden_at, hidden.updated_at),
           'hidden_since_exact', hidden.web_hidden_at is not null,
           'reason', hidden.web_hidden_reason,
           'google_impressions_21d', coalesce(shown.impressions, 0),
           'google_clicks_21d', coalesce(shown.clicks, 0),
           'last_sale_at', sold.last_sale_at
         )), '[]'::jsonb)
    into v_rows
    from hidden
    left join shown on shown.sku_key = hidden.sku_key
    left join sold on sold.product_id = hidden.id;

  return v_rows;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_web_items_v1(p_tenant_id uuid)
 RETURNS TABLE(id uuid, name text, website_name text, sku text, gtin text, product_type text, kind text, category_id uuid, category_name text, brand_id uuid, brand text, price numeric, web_price numeric, cost numeric, tax_rate numeric, min_web_price numeric, image_url text, has_description boolean, web_on boolean, is_active boolean, clearance_until date, price_mode text, stock integer, available integer, block text, state text, sold_counter_12m integer, used_jobs_12m integer, sold_total_12m integer, issues text[], suggested_brand_id uuid, suggested_brand text, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
declare
  -- La política se lee una vez y entra como un valor: así la regla del
  -- estado web (catalog_product_web_block_v1) se despliega dentro de la
  -- consulta en vez de llamarse una vez por producto (R-39).
  v_policy jsonb;
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);
  v_policy := public.catalog_web_policy_v1(p_tenant_id);

  return query
  with brand_words as materialized (
    -- Las marcas se normalizan una vez por lista, no una vez por producto
    -- (20261011020000).
    select array_agg(word.id order by word.position) as ids,
           array_agg(word.name_key order by word.position) as keys
      from public.catalog_brand_words_v1(p_tenant_id) with ordinality as word(id, name_key, position)
  ), reserved as (
    select reservation.product_id,
           sum(reservation.quantity)::integer as quantity
      from public.online_order_inventory_reservations reservation
     where reservation.tenant_id = p_tenant_id
       and reservation.state = 'active'
       and reservation.expires_at > clock_timestamp()
     group by reservation.product_id
  ), base as (
    select p.*,
           public.catalog_product_web_block_v1(p, v_policy) as blk,
           linked_brand.name as linked_brand_name
      from public.products p
      left join public.product_brands linked_brand
        on linked_brand.id = p.brand_id
       and linked_brand.is_active
       and (linked_brand.tenant_id is null or linked_brand.tenant_id = p.tenant_id)
     where p.tenant_id = p_tenant_id
  ), set_avail as (
    select b.id,
           min(greatest(floor(
             (coalesce(component.stock_quantity, component.inventory_qty, 0)
               - coalesce(component_reserved.quantity, 0))::numeric
             / nullif(set_component.quantity_in_set, 0)
           ), 0))::integer as available_quantity
      from base b
      join public.product_set_components set_component
        on set_component.tenant_id = b.tenant_id
       and set_component.set_product_id = b.id
      join public.products component
        on component.id = set_component.component_product_id
       and component.tenant_id = set_component.tenant_id
      left join reserved component_reserved
        on component_reserved.product_id = component.id
     where coalesce(b.is_set, false)
     group by b.id
  ), lines as (
    select (line ->> 'product_id')::uuid as product_id,
           coalesce((line ->> 'quantity')::numeric, 0) as quantity,
           (line ? 'job_bike_id' and line ->> 'job_bike_id' is not null) as in_job,
           invoice.created_at > now() - interval '12 months' as recent
      from public.sales_invoices invoice
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
      ) line
     where invoice.tenant_id = p_tenant_id
       and coalesce(invoice.status, '') not in ('cancelled', 'void', 'anulada', 'draft')
       and (line ->> 'product_id') ~ '^[0-9a-f-]{36}$'
  ), sales as (
    select lines.product_id,
           coalesce(sum(lines.quantity) filter (where lines.recent and not lines.in_job), 0)::integer as counter_12m,
           coalesce(sum(lines.quantity) filter (where lines.recent and lines.in_job), 0)::integer as jobs_12m,
           coalesce(sum(lines.quantity) filter (where lines.recent), 0)::integer as total_12m,
           count(*) as ever
      from lines
     group by lines.product_id
  ), bought as (
    select distinct purchase_line.product_id
      from public.purchase_invoice_lines purchase_line
     where purchase_line.tenant_id = p_tenant_id
       and purchase_line.product_id is not null
  ), ordered as (
    select distinct order_item.product_id
      from public.online_order_items order_item
      join public.online_orders online_order
        on online_order.id = order_item.order_id
     where online_order.tenant_id = p_tenant_id
  ), shaped as (
    select b.*,
           case
             when coalesce(b.product_type, 'product') = 'service' then 'service'
             when coalesce(b.purchase_treatment, 'inventory') = 'workshop_consumable' then 'consumable'
             when coalesce(b.is_set, false) then 'kit'
             else 'product'
           end as item_kind,
           greatest(coalesce(b.stock_quantity, 0), coalesce(b.inventory_qty, 0)) as raw_stock,
           case
             when coalesce(b.product_type, 'product') = 'service' then null::integer
             when coalesce(b.purchase_treatment, 'inventory') = 'workshop_consumable' then null::integer
             when not coalesce(b.track_stock, true) then null::integer
             when coalesce(b.is_set, false) then coalesce(sa.available_quantity, 0)
             else greatest(coalesce(b.stock_quantity, b.inventory_qty, 0) - coalesce(r.quantity, 0), 0)
           end as available_quantity,
           coalesce(s.counter_12m, 0) as counter_12m,
           coalesce(s.jobs_12m, 0) as jobs_12m,
           coalesce(s.total_12m, 0) as total_12m,
           (s.product_id is null and bo.product_id is null and o.product_id is null) as never_used,
           coalesce(
             nullif(btrim(b.website_image_url_optimized), ''),
             nullif(btrim(b.website_image_url), ''),
             (b.website_image_urls)[1],
             nullif(btrim(b.image_url_optimized), ''),
             nullif(btrim(b.image_url), ''),
             (b.image_urls)[1]
           ) as thumb
      from base b
      left join set_avail sa on sa.id = b.id
      left join reserved r on r.product_id = b.id
      left join sales s on s.product_id = b.id
      left join bought bo on bo.product_id = b.id
      left join ordered o on o.product_id = b.id
  ), stated as (
    select sh.*,
           case
             when sh.blk = 'workshop_consumable' then 'taller'
             when sh.blk in ('inactive', 'web_off') then 'oculto'
             when sh.blk is not null then 'falta'
             when sh.item_kind = 'service' then 'venta'
             when not coalesce(sh.track_stock, true) then 'venta'
             when coalesce(sh.available_quantity, 0) <= 0 then 'agotado'
             else 'venta'
           end as item_state
      from shaped sh
  ), suggested as materialized (
    -- A la venta sin una marca real enlazada, y el nombre que se ve dice cuál
    -- es (20261011010000, 20261011030000). Materializada, la regla corre una
    -- vez por producto: sin eso, Postgres copiaba la expresión en cada lugar
    -- que lee la sugerencia y la corría hasta cuatro veces (R-39).
    select st.*,
           case
             when st.item_state in ('venta', 'agotado')
                  and st.item_kind in ('product', 'kit')
                  and not public.catalog_is_public_brand_v1(st.linked_brand_name)
               then public.catalog_brand_from_words_v1(
                 coalesce(nullif(btrim(st.website_name), ''), st.name),
                 (select brand_words.ids from brand_words),
                 (select brand_words.keys from brand_words))
           end as named_brand
      from stated st
  ), branded as (
    -- Una marca escrita a mano que dice otra cosa no se pisa.
    select sg.*,
           case
             when sg.named_brand is not null
                  and public.catalog_brand_agrees_v1(sg.brand, sg.named_brand)
                  and public.catalog_brand_agrees_v1(sg.website_merchant_brand, sg.named_brand)
               then sg.named_brand
           end as brand_suggestion
      from suggested sg
  ), flagged as (
    select st.*,
           array_remove(array[
             case when st.item_state = 'falta' then st.blk end,
             case
               when st.item_kind in ('product', 'kit')
                    and nullif(btrim(coalesce(st.gtin, '')), '') is null
                    and nullif(btrim(coalesce(st.barcode, '')), '') is null
                    and public.catalog_gtin_is_valid_v1(btrim(st.sku))
                 then 'gtin_in_sku'
             end,
             case
               when st.item_state in ('venta', 'agotado')
                    and st.item_kind <> 'service'
                    and nullif(btrim(coalesce(st.website_name, '')), '') is null
                 then 'no_web_name'
             end,
             case
               when st.item_state in ('venta', 'agotado')
                    and st.item_kind in ('product', 'kit')
                    and st.brand_id is null
                    and st.brand_suggestion is null
                 then 'no_brand'
             end,
             case
               when st.brand_suggestion is not null
                 then 'brand_in_name'
             end,
             case
               when st.item_kind = 'consumable' and st.counter_12m > 0
                 then 'counter_consumable'
             end,
             case
               when st.item_kind in ('product', 'kit')
                    and st.item_state in ('venta', 'agotado')
                    and coalesce(nullif(btrim(st.website_name), ''), st.name)
                        ~* '(rollo\s+(de\s+)?[0-9]|gruesa|caja de [0-9]|pack de [0-9]|\([0-9]+ ?(un|pcs|unid|u)\.?\))'
                 then 'bulk_pack'
             end,
             case
               when st.item_kind = 'product'
                    and st.is_active
                    and coalesce(st.price, 0) <= 0
                    and coalesce(st.cost, 0) <= 0
                    and st.raw_stock <= 0
                    and st.never_used
                 then 'empty_record'
             end
           ], null) as raw_issues
      from branded st
  )
  select f.id,
         f.name,
         f.website_name,
         f.sku,
         f.gtin,
         f.product_type,
         f.item_kind,
         f.category_id,
         f.category_name,
         f.brand_id,
         f.brand,
         f.price,
         coalesce(f.website_price, f.price),
         f.cost,
         f.tax_rate,
         case
           when f.item_kind in ('product', 'kit') and coalesce(f.cost, 0) > 0
             then ceil(f.cost * public.catalog_tax_factor_v1(f.tax_rate))
         end,
         f.thumb,
         nullif(btrim(coalesce(f.website_description, '')), '') is not null,
         coalesce(f.is_published, false) and coalesce(f.show_on_website, false),
         coalesce(f.is_active, false),
         f.web_clearance_until,
         f.website_price_mode,
         f.raw_stock,
         f.available_quantity,
         f.blk,
         f.item_state,
         f.counter_12m,
         f.jobs_12m,
         f.total_12m,
         array(
           select candidate.issue_code
             from unnest(f.raw_issues) as candidate(issue_code)
            where not exists (
              select 1
                from public.catalog_issue_dismissals dismissal
               where dismissal.tenant_id = p_tenant_id
                 and dismissal.product_id = f.id
                 and dismissal.issue = candidate.issue_code
            )
         ),
         f.brand_suggestion,
         (select suggested.name from public.product_brands suggested where suggested.id = f.brand_suggestion),
         f.updated_at
    from flagged f
   order by coalesce(nullif(btrim(f.website_name), ''), f.name), f.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_bank_reconciliation_candidates_v2(p_erp_account_id uuid, p_from_date date, p_to_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_base jsonb;
  v_candidates jsonb;
  v_payroll_lines jsonb;
  v_open_sales jsonb;
  v_open_purchases jsonb;
  v_parties jsonb;
  v_decisions jsonb;
  v_open_advances jsonb;
  v_reconciled_rows jsonb;
begin
  if auth.uid() is null or v_tenant_id is null
     or not public.can_manage_tenant_accounting(v_tenant_id) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;

  -- v1 validates the range and the bank account and owns eligibility.
  v_base := public.get_bank_reconciliation_candidates_v1(
    p_erp_account_id, p_from_date, p_to_date
  );

  with base as (
    select item.value as candidate
      from jsonb_array_elements(coalesce(v_base->'candidates', '[]'::jsonb)) item
  ), payment_ids as (
    select base.candidate->>'target_id' as target_id
      from base
     where base.candidate->>'target_kind' <> 'journal_entry'
  ), kept as (
    select base.candidate
      from base
      left join public.journal_entries entry
        on base.candidate->>'target_kind' = 'journal_entry'
       and entry.tenant_id = v_tenant_id
       and entry.id = (base.candidate->>'target_id')::uuid
     where (
          entry.id is null
          or not (
            coalesce(entry.source_module, '') in (
              'sales_payments', 'purchase_payments', 'expense_payments',
              'payment_terminal_settlements'
            )
            or coalesce(entry.source_reference, '') in (
              select payment_ids.target_id from payment_ids
            )
          )
        )
       -- An operation a statement row already explains is not offered again.
       and not exists (
         select 1
           from public.bank_reconciliation_allocations allocation
          where allocation.tenant_id = v_tenant_id
            and allocation.target_kind = base.candidate->>'target_kind'
            and allocation.target_id::text = base.candidate->>'target_id'
       )
  )
  select coalesce(jsonb_agg(
    kept.candidate || public.bank_reconciliation_candidate_identity(
      v_tenant_id,
      kept.candidate->>'target_kind',
      (kept.candidate->>'target_id')::uuid
    )
    order by kept.candidate->>'occurred_on', kept.candidate->>'target_id'
  ), '[]'::jsonb)
    into v_candidates
    from kept;

  -- Payroll lines Nómina still owes. Confirming a week books each line's
  -- expense, so "owed" is the balance (total minus payments and applied
  -- advances, as pay_payroll_voucher_v2 computes it), not "a line without
  -- an expense": the first catalog lost every confirmed, unpaid week. Status
  -- and version let the review pay the line through Nómina's own command.
  with owed as (
    select voucher.id as voucher_id,
           voucher.voucher_number,
           voucher.period_label,
           voucher.period_start,
           voucher.period_end,
           voucher.status,
           voucher.reconciliation_version,
           line.id as line_id,
           line.employee_id,
           coalesce(
             nullif(btrim(coalesce(line.employee_name, '')), ''),
             concat_ws(' ', employee.first_name, employee.last_name)
           ) as employee_name,
           line.employee_name as line_employee_name,
           line.total_amount,
           line.payment_method,
           line.payment_method_id,
           line.payment_account_id,
           line.total_amount
             - coalesce((
                 select sum(payment.amount)
                   from public.expense_payments payment
                  where payment.tenant_id = line.tenant_id
                    and line.expense_id is not null
                    and payment.expense_id = line.expense_id
               ), 0)
             - coalesce((
                 select sum(allocation.amount)
                   from public.employee_advance_allocations allocation
                  where allocation.tenant_id = line.tenant_id
                    and allocation.voucher_line_id = line.id
               ), 0) as balance
      from public.payroll_vouchers voucher
      join public.payroll_voucher_lines line
        on line.tenant_id = voucher.tenant_id
       and line.voucher_id = voucher.id
      left join public.employees employee
        on employee.tenant_id = line.tenant_id
       and employee.id = line.employee_id
     where voucher.tenant_id = v_tenant_id
       and voucher.status in ('draft', 'confirmed', 'partial')
       and line.is_included
       and line.total_amount > 0
       and voucher.period_end between p_from_date - 45 and p_to_date
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'voucher_id', owed.voucher_id,
    'voucher_number', owed.voucher_number,
    'period_label', owed.period_label,
    'period_start', owed.period_start,
    'period_end', owed.period_end,
    'status', owed.status,
    'reconciliation_version', owed.reconciliation_version,
    -- The first day Nómina takes the money as this week's salary: its
    -- operational close (Saturday for a Sunday close). Earlier money is an
    -- advance, and pay_payroll_voucher_v2 refuses it as a salary.
    'payable_from', public.payroll_period_operational_close_date(
      v_tenant_id, owed.period_start, owed.period_end
    ),
    'line_id', owed.line_id,
    'employee_id', owed.employee_id,
    'employee_name', owed.employee_name,
    'counterparty_names', public.bank_reconciliation_employee_names(
      v_tenant_id, owed.employee_id, array[owed.line_employee_name]
    ),
    'amount', owed.balance,
    'total', owed.total_amount,
    'payment_method', owed.payment_method,
    'payment_method_id', owed.payment_method_id,
    'payment_account_id', owed.payment_account_id
  ) order by owed.period_end, owed.employee_name), '[]'::jsonb)
    into v_payroll_lines
    from owed
   where owed.balance > 0;

  select coalesce(jsonb_agg(jsonb_build_object(
    'invoice_id', invoice.id,
    'invoice_number', invoice.invoice_number,
    'date', invoice.date::date,
    'status', invoice.status,
    'total', invoice.total,
    'balance', invoice.balance,
    'counterparty_id', invoice.customer_id,
    'counterparty_names', public.bank_reconciliation_name_list(
      array[invoice.customer_name, customer.name]
    )
  ) order by invoice.date, invoice.invoice_number), '[]'::jsonb)
    into v_open_sales
    from public.sales_invoices invoice
    left join public.customers customer
      on customer.tenant_id = invoice.tenant_id
     and customer.id = invoice.customer_id
   where invoice.tenant_id = v_tenant_id
     and coalesce(invoice.balance, 0) > 0
     and invoice.status not in ('draft', 'cancelled', 'cancelado', 'voided', 'void')
     and invoice.date::date between p_from_date - 90 and p_to_date;

  select coalesce(jsonb_agg(jsonb_build_object(
    'invoice_id', invoice.id,
    'invoice_number', invoice.invoice_number,
    'supplier_invoice_number', invoice.supplier_invoice_number,
    'date', invoice.date::date,
    'status', invoice.status,
    'total', invoice.total,
    'balance', invoice.balance,
    'counterparty_id', invoice.supplier_id,
    'counterparty_names', public.bank_reconciliation_name_list(
      array[
        invoice.supplier_name, supplier.name, supplier.legal_name,
        supplier.trade_name, supplier.owner_name
      ] || coalesce(supplier.aliases, array[]::text[])
    )
  ) order by invoice.date, invoice.invoice_number), '[]'::jsonb)
    into v_open_purchases
    from public.purchase_invoices invoice
    left join public.suppliers supplier
      on supplier.tenant_id = invoice.tenant_id
     and supplier.id = invoice.supplier_id
   where invoice.tenant_id = v_tenant_id
     and (
       coalesce(invoice.balance, 0) > 0
       or invoice.status = 'draft'
     )
     and invoice.status not in ('cancelled', 'cancelado', 'voided', 'void')
     and invoice.date::date between p_from_date - 120 and p_to_date;

  -- Who the tenant usually pays, and which expense account each one used.
  with usage as (
    select
      case when expense.supplier_id is not null then 'supplier' else 'payee' end as kind,
      coalesce(expense.supplier_id::text, lower(btrim(expense.supplier_name))) as party_key,
      line.account_id,
      method.code as payment_method_code,
      count(*) as uses,
      max(expense.issue_date) as last_used_at,
      (array_agg(
        coalesce(nullif(btrim(expense.notes), ''), line.description)
        order by expense.issue_date desc
      ))[1] as last_description
      from public.expenses expense
      join public.expense_lines line
        on line.tenant_id = expense.tenant_id
       and line.expense_id = expense.id
      left join public.payment_methods method
        on method.tenant_id = expense.tenant_id
       and method.id = expense.payment_method_id
     where expense.tenant_id = v_tenant_id
       and expense.issue_date >= (p_to_date - 540)
       and (
         expense.supplier_id is not null
         or nullif(btrim(coalesce(expense.supplier_name, '')), '') is not null
       )
       and not exists (
         select 1 from public.payroll_voucher_lines payroll_line
          where payroll_line.tenant_id = expense.tenant_id
            and payroll_line.expense_id = expense.id
       )
     group by 1, 2, 3, 4
  ), usage_by_party as (
    select usage.kind, usage.party_key,
           jsonb_agg(jsonb_build_object(
             'account_id', usage.account_id,
             'payment_method_code', usage.payment_method_code,
             'uses', usage.uses,
             'last_used_at', usage.last_used_at,
             'last_description', usage.last_description
           ) order by usage.uses desc, usage.last_used_at desc) as usual
      from usage
     group by usage.kind, usage.party_key
  ), purchase_counts as (
    select invoice.supplier_id, count(*) as purchases
      from public.purchase_invoices invoice
     where invoice.tenant_id = v_tenant_id
       and invoice.supplier_id is not null
       and invoice.date::date >= (p_to_date - 540)
     group by invoice.supplier_id
  ), parties as (
    select jsonb_build_object(
      'kind', 'supplier',
      'id', supplier.id,
      'display_name', supplier.name,
      'counterparty_rut', nullif(btrim(coalesce(supplier.rut, '')), ''),
      'counterparty_names', public.bank_reconciliation_name_list(
        array[
          supplier.name, supplier.legal_name, supplier.trade_name,
          supplier.owner_name
        ] || coalesce(supplier.aliases, array[]::text[])
      ),
      'purchase_count', coalesce(purchase_counts.purchases, 0),
      'usual', coalesce(usage_by_party.usual, '[]'::jsonb)
    ) as party
      from public.suppliers supplier
      left join purchase_counts
        on purchase_counts.supplier_id = supplier.id
      left join usage_by_party
        on usage_by_party.kind = 'supplier'
       and usage_by_party.party_key = supplier.id::text
     where supplier.tenant_id = v_tenant_id
       and (supplier.is_active or usage_by_party.party_key is not null)
    union all
    select jsonb_build_object(
      'kind', 'payee',
      'id', null,
      'display_name', (
        select expense.supplier_name
          from public.expenses expense
         where expense.tenant_id = v_tenant_id
           and expense.supplier_id is null
           and lower(btrim(expense.supplier_name)) = usage_by_party.party_key
         order by expense.issue_date desc
         limit 1
      ),
      'counterparty_rut', null,
      'counterparty_names', jsonb_build_array(usage_by_party.party_key),
      'purchase_count', 0,
      'usual', usage_by_party.usual
    )
      from usage_by_party
     where usage_by_party.kind = 'payee'
    union all
    select jsonb_build_object(
      'kind', 'employee',
      'id', employee.id,
      'display_name', concat_ws(' ', employee.first_name, employee.last_name),
      'counterparty_rut', nullif(btrim(coalesce(employee.rut, '')), ''),
      'counterparty_names', public.bank_reconciliation_employee_names(
        v_tenant_id, employee.id, array[]::text[]
      ),
      'purchase_count', 0,
      'usual', case when employee.salary_account_id is null then '[]'::jsonb
        else jsonb_build_array(jsonb_build_object(
          'account_id', employee.salary_account_id,
          'payment_method_code', null,
          'uses', 0,
          'last_used_at', null,
          'last_description', null
        )) end
    )
      from public.employees employee
     where employee.tenant_id = v_tenant_id
       and coalesce(employee.status, 'active') <> 'terminated'
  )
  select coalesce(jsonb_agg(parties.party), '[]'::jsonb)
    into v_parties
    from parties;

  -- Earlier decisions on unregistered rows teach the next proposal.
  select coalesce(jsonb_agg(item order by item->>'decided_at' desc), '[]'::jsonb)
    into v_decisions
    from (
      select jsonb_build_object(
        'action', decision.action_kind,
        'decided_at', decision.decided_at,
        'direction', statement_row.direction,
        'amount', statement_row.amount,
        'description', statement_row.description,
        'counterparty', statement_row.counterparty_observed,
        'account_id', coalesce(
          decision.action_snapshot->>'account_id',
          decision.action_snapshot->>'counterpart_account_id'
        ),
        'payment_method_id', decision.action_snapshot->>'payment_method_id',
        'parts', decision.action_snapshot->'parts',
        'supplier_name', expense.supplier_name,
        'text', coalesce(expense.notes, journal.description, decision.note)
      ) as item
        from public.bank_reconciliation_row_decisions decision
        join public.bank_statement_rows statement_row
          on statement_row.tenant_id = decision.tenant_id
         and statement_row.id = decision.row_id
        left join public.expenses expense
          on decision.generated_target_kind = 'expense'
         and expense.tenant_id = decision.tenant_id
         and expense.id = decision.generated_target_id
        left join public.journal_entries journal
          on decision.generated_target_kind = 'journal_entry'
         and journal.tenant_id = decision.tenant_id
         and journal.id = decision.generated_target_id
       where decision.tenant_id = v_tenant_id
         and decision.action_kind in (
           'create_expense', 'post_journal', 'dismiss', 'split'
         )
         and coalesce(decision.action_snapshot->>'settled_elsewhere', 'false') <> 'true'
       order by decision.decided_at desc
       limit 500
    ) recent;

  -- Advances Nómina still has to discount. A salary transfer is the week's
  -- balance minus the advances paid on or before the week's end, which is
  -- how Nómina applies them (pay_payroll_voucher_v2 refuses a later one).
  select coalesce(jsonb_agg(jsonb_build_object(
    'advance_id', advance.id,
    'employee_id', advance.employee_id,
    'available', advance.amount - advance.amount_applied,
    'paid_on', public.tenant_business_date(v_tenant_id, advance.paid_at),
    'payment_method_code', method.code
  ) order by advance.paid_at, advance.id), '[]'::jsonb)
    into v_open_advances
    from public.employee_advances advance
    left join public.payment_methods method
      on method.tenant_id = advance.tenant_id
     and method.id = advance.payment_method_id
   where advance.tenant_id = v_tenant_id
     and advance.status in ('open', 'partially_applied')
     and advance.amount - advance.amount_applied > 0;

  -- Rows a review of this account already settled. A statement reopened to
  -- finish what it left pending, or one that overlaps an applied statement,
  -- shows them as done instead of offering them again.
  select coalesce(jsonb_agg(jsonb_build_object(
    'import_id', imported.id,
    'file_sha256', imported.file_sha256,
    'source_row_id', statement_row.source_row_id,
    'booking_date', statement_row.booking_date,
    'direction', statement_row.direction,
    'amount', statement_row.amount,
    'balance', statement_row.balance,
    'disposition', decision.disposition,
    'action', decision.action_kind,
    'settled_elsewhere',
      coalesce(decision.action_snapshot->>'settled_elsewhere', 'false') = 'true',
    'note', decision.note,
    'decided_at', decision.decided_at,
    'labels', coalesce((
      select jsonb_agg(
        public.bank_reconciliation_target_snapshot(
          v_tenant_id, imported.erp_account_id,
          allocation.target_kind, allocation.target_id
        )->>'label'
        order by allocation.created_at, allocation.id
      )
        from public.bank_reconciliation_allocations allocation
       where allocation.tenant_id = v_tenant_id
         and allocation.row_id = decision.row_id
    ), '[]'::jsonb)
  ) order by statement_row.booking_date, imported.id, statement_row.ordinal),
  '[]'::jsonb)
    into v_reconciled_rows
    from public.bank_reconciliation_row_decisions decision
    join public.bank_statement_rows statement_row
      on statement_row.tenant_id = decision.tenant_id
     and statement_row.id = decision.row_id
    join public.bank_statement_imports imported
      on imported.tenant_id = decision.tenant_id
     and imported.id = decision.import_id
   where decision.tenant_id = v_tenant_id
     and imported.erp_account_id = p_erp_account_id
     and decision.disposition <> 'pending'
     and statement_row.booking_date between p_from_date and p_to_date;

  return jsonb_build_object(
    'candidates', v_candidates,
    'reconciled_rows', v_reconciled_rows,
    'payroll_lines', v_payroll_lines,
    'open_advances', v_open_advances,
    'open_sales', v_open_sales,
    'open_purchases', v_open_purchases,
    'parties', v_parties,
    'decisions', v_decisions
  );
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
    approval_decisions as (
      select
        event.job_id,
        event.to_quotation_status,
        event.occurred_at,
        extract(epoch from (event.occurred_at - job.arrival_date)) / 3600.0 as elapsed_hours
      from public.mechanic_job_mode_events event
      join physical_jobs job on job.id = event.job_id
      where event.tenant_id = v_tenant_id
        and event.event_type = 'quotation_status_changed'
        and event.to_quotation_status in ('approved', 'rejected')
        and event.occurred_at >= v_start
        and event.occurred_at < v_end
        and event.occurred_at >= job.arrival_date
    ),
    started_cycles as (
      select
        job.id,
        extract(epoch from (
          job.started_at - coalesce(job.approved_at, job.arrival_date)
        )) / 3600.0 as elapsed_hours
      from physical_jobs job
      where job.started_at >= v_start
        and job.started_at < v_end
        and job.started_at >= coalesce(job.approved_at, job.arrival_date)
    ),
    execution_cycles as (
      select
        job.id,
        extract(epoch from (job.completed_at - job.started_at)) / 3600.0 as elapsed_hours
      from physical_jobs job
      where job.completed_at >= v_start
        and job.completed_at < v_end
        and job.started_at is not null
        and job.completed_at >= job.started_at
    ),
    first_deliveries as (
      select
        event.job_id,
        min(event.occurred_at) as delivered_at
      from public.mechanic_job_delivery_events event
      where event.tenant_id = v_tenant_id
        and event.event_kind = 'delivered'
      group by event.job_id
    ),
    delivered_cycles as (
      select
        job.id,
        delivery.delivered_at,
        job.deadline,
        extract(epoch from (delivery.delivered_at - job.arrival_date)) / 3600.0 as elapsed_hours
      from physical_jobs job
      join first_deliveries delivery on delivery.job_id = job.id
      where delivery.delivered_at >= v_start
        and delivery.delivered_at < v_end
        and delivery.delivered_at >= job.arrival_date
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
        and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
        and invoice.voided_at is null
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
        and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
        and invoice.voided_at is null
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
        mechanic.hourly_rate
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
          from physical_jobs job
          join first_deliveries delivery on delivery.job_id = job.id
          where delivery.delivered_at >= axis.week_start
            and delivery.delivered_at < axis.week_end
            and delivery.delivered_at >= job.arrival_date
        ) as deliveries,
        (
          select coalesce(sum(coalesce(invoice.net_amount, invoice.subtotal, 0)), 0)::numeric
          from physical_jobs job
          join public.sales_invoices invoice
            on invoice.id = job.invoice_id
           and invoice.tenant_id = v_tenant_id
          where invoice.date >= axis.week_start
            and invoice.date < axis.week_end
            and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
        and invoice.voided_at is null
            and coalesce(job.workflow_kind, 'service') in ('service', 'warranty')
        ) as net_sales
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
        'approvalMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours)
          from approval_decisions where to_quotation_status = 'approved'
        ),
        'approvalSamples', (
          select count(*) from approval_decisions where to_quotation_status = 'approved'
        ),
        'startMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours) from started_cycles
        ),
        'startSamples', (select count(*) from started_cycles),
        'executionMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours) from execution_cycles
        ),
        'executionSamples', (select count(*) from execution_cycles),
        'totalMedianHours', (
          select percentile_cont(0.5) within group (order by elapsed_hours) from delivered_cycles
        ),
        'totalSamples', (select count(*) from delivered_cycles),
        'deliveredCount', (select count(*) from delivered_cycles),
        'onTimeRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where delivered_at <= deadline)::numeric / count(*) end
          from delivered_cycles where deadline is not null
        ),
        'onTimeSamples', (select count(*) from delivered_cycles where deadline is not null),
        'approvalRate', (
          select case when count(*) = 0 then null
            else count(*) filter (where to_quotation_status = 'approved')::numeric / count(*) end
          from approval_decisions
        ),
        'decisionSamples', (select count(*) from approval_decisions)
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
          'deliveries', deliveries,
          'netSales', net_sales
        ) order by week_start)
        from weekly_flow
      ), '[]'::jsonb)
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_sales_invoices_v1(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', mine.id,
        'invoice_number', mine.invoice_number,
        'date', mine.date,
        'status', mine.status,
        'tax_treatment', mine.tax_treatment,
        'subtotal', mine.subtotal,
        'iva_amount', mine.iva_amount,
        'total', mine.total,
        'paid_amount', mine.paid_amount,
        'balance', mine.balance,
        'job_number', mine.job_number,
        'items', coalesce(
          (
            select jsonb_agg(
              jsonb_build_object(
                'name', coalesce(
                  nullif(trim(item ->> 'product_name'), ''),
                  nullif(trim(item ->> 'description'), '')
                ),
                'quantity', item -> 'quantity',
                'unit_price', item -> 'unit_price',
                'discount', item -> 'discount',
                'line_total', item -> 'line_total',
                'is_service', item -> 'is_service',
                'bike_name', item -> 'bike_name'
              )
              order by line.n
            )
              from jsonb_array_elements(
                case when jsonb_typeof(mine.items) = 'array' then mine.items else '[]'::jsonb end
              ) with ordinality as line(item, n)
          ),
          '[]'::jsonb
        )
      )
      order by mine.date desc
    ),
    '[]'::jsonb
  )
    from (
      select invoice.*
        from public.sales_invoices invoice
        join public.customers customer
          on customer.id = invoice.customer_id
         and customer.tenant_id = invoice.tenant_id
       where invoice.tenant_id = p_tenant_id
         and auth.uid() is not null
         and customer.auth_user_id = auth.uid()
         and customer.is_active is true
         and public.is_tenant_active(customer.tenant_id)
         -- Los estados viejos en castellano siguen en la base (24 «cancelado»).
         and coalesce(invoice.status, '') not in ('draft', 'borrador', 'cancelled', 'cancelado')
       order by invoice.date desc
       limit 100
    ) mine;
$function$;

CREATE OR REPLACE FUNCTION public.mail_payment_candidates_v1(p_message_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_tenant uuid := public.mail_require_staff_internal();
  m public.mail_messages%rowtype;
  v_amount numeric;
  v_payer text;
  v_result jsonb;
begin
  select msg.* into m from public.mail_messages msg
    join public.mail_mailboxes mb on mb.id = msg.mailbox_id and mb.is_active
   where msg.id = p_message_id and msg.tenant_id = v_tenant;
  if not found then raise exception 'mail_not_found' using errcode = 'P0002'; end if;
  if m.kind <> 'transfer' then return '[]'::jsonb; end if;

  v_amount := case when coalesce(m.facts->>'amount', '') ~ '^[0-9]+(\.[0-9]+)?$'
                   then (m.facts->>'amount')::numeric end;
  v_payer := nullif(btrim(coalesce(m.facts->>'payer', '')), '');
  if v_amount is null or v_amount <= 0 then return '[]'::jsonb; end if;

  with pool as (
    select 'sales_invoice'::text as type, si.id, si.invoice_number as label,
           coalesce(c.name, si.customer_name) as who, si.date as at,
           si.total, si.balance,
           si.balance = v_amount as exact,
           v_payer is not null
             and public.mail_names_match_internal(v_payer, coalesce(c.name, si.customer_name)) as named
      from public.sales_invoices si
      left join public.customers c on c.id = si.customer_id and c.tenant_id = si.tenant_id
     where si.tenant_id = v_tenant
       and coalesce(si.status, '') not in ('draft', 'cancelado', 'cancelled', 'paid')
       and coalesce(si.balance, 0) >= v_amount
       and si.date > m.received_at - interval '180 days'
       and si.date < m.received_at + interval '10 days'
    union all
    select 'online_order'::text, o.id, o.order_number, o.customer_name, o.created_at,
           o.total, o.total, true,
           v_payer is not null and public.mail_names_match_internal(v_payer, o.customer_name)
      from public.online_orders o
     where o.tenant_id = v_tenant and coalesce(o.is_test, false) = false
       and o.paid_at is null
       and coalesce(o.status, '') not in ('cancelled', 'canceled', 'cancelado')
       and o.total = v_amount
       and o.created_at > m.received_at - interval '60 days'
       and o.created_at < m.received_at + interval '10 days'
  ), chosen as (
    -- Con nombre, sólo los de esa persona; sin nombre (o sin ninguno suyo),
    -- sólo los de saldo exacto.
    select * from pool p
     where p.named
        or (p.exact and not exists (select 1 from pool q where q.named))
     order by p.named desc, p.exact desc, abs(extract(epoch from (p.at - m.received_at)))
     limit 6
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'type', c.type, 'id', c.id, 'label', c.label, 'who', c.who, 'at', c.at,
           'total', c.total, 'balance', c.balance, 'exact', c.exact, 'named', c.named)
           order by c.named desc, c.exact desc, abs(extract(epoch from (c.at - m.received_at)))), '[]'::jsonb)
    into v_result
    from chosen c;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.product_units_sold_internal_v1(p_tenant_id uuid, p_days integer)
 RETURNS TABLE(product_id uuid, units numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- La línea de un trabajo terminado es la misma línea de su factura: contar
  -- las dos duplicaba, y contar la del trabajo sola trae lo que nadie aprobó.
  select (item.value ->> 'product_id')::uuid,
    sum(coalesce((item.value ->> 'quantity')::numeric, 0))
  from public.sales_invoices invoice
    cross join lateral jsonb_array_elements(
      case when jsonb_typeof(invoice.items) = 'array'
        then invoice.items else '[]'::jsonb end) item(value)
  where invoice.tenant_id = p_tenant_id
    and invoice.voided_at is null
    and lower(coalesce(invoice.status, '')) not in (
      'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
    and public.tenant_business_date(p_tenant_id, invoice.date)
      >= public.tenant_business_date(p_tenant_id) - p_days
    and (item.value ->> 'product_id') ~ '^[0-9a-f-]{36}$'
  group by 1;
$function$;

CREATE OR REPLACE FUNCTION public.refresh_stock_needs_internal(p_tenant_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_started timestamptz := clock_timestamp();
  v_today date := (v_started at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
begin
  create temporary table stock_need_goods on commit drop as
    select g.product_id, x.need_key, x.label, x.family
      from public.stock_need_facts_internal(p_tenant_id) g
      cross join lateral public.stock_need_internal(g.family, g.name, g.facts) x;

  create temporary table stock_need_lines on commit drop as
    select coalesce(p.merged_into_product_id, p.id) as product_id, p.is_service, p.name, i.date::date as sold_on,
           (item.value->>'quantity')::numeric as quantity
      from public.sales_invoices i
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join public.products p on p.tenant_id = i.tenant_id and p.id::text = item.value->>'product_id'
     where i.tenant_id = p_tenant_id and i.date >= v_today - 365 and i.voided_at is null
       and coalesce(i.status, '') not in ('cancelled', 'draft', 'void', 'voided')
       and coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$';

  create temporary table stock_need_usage on commit drop as
    select g.need_key, l.sold_on, l.quantity from stock_need_lines l join stock_need_goods g using (product_id)
    union all
    select used.need_key, l.sold_on, l.quantity * used.units
      from stock_need_lines l
      cross join lateral (select public.stock_need_fold_internal(l.name) as n) s
      cross join lateral (values
        ('piola:freno', case when s.n ~ 'fundas y piolas' and s.n ~ 'freno' then 1 when s.n ~ 'cambio de piola' then 0.5 end),
        ('piola:cambio', case when s.n ~ 'fundas y piolas' and s.n ~ '(de|y) cambios' then 1 when s.n ~ 'cambio de piola' then 0.5 end),
        ('funda:freno', case when s.n ~ 'fundas y piolas' and s.n ~ 'freno' then 1 end),
        ('funda:cambio', case when s.n ~ 'fundas y piolas' and s.n ~ '(de|y) cambios' then 1 end),
        ('terminal-piola', case when s.n ~ 'fundas y piolas|cambio de piola' then 1 end)) used(need_key, units)
     where l.is_service and used.units is not null;

  insert into public.stock_needs as need (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, last_used_on, rhythm)
  select p_tenant_id, g.need_key, min(g.label), min(g.family), min(g.family) = 'Insumos',
         coalesce(max(u.year), 0), coalesce(max(u.quarter), 0), coalesce(max(u.months), 0), max(u.last_on),
         case when coalesce(max(u.months), 0) >= 6 or coalesce(max(u.year), 0) >= 12 then 'always'
              when coalesce(max(u.months), 0) >= 3 then 'sometimes' else 'order' end
    from stock_need_goods g
    left join (select need_key, sum(quantity) as year, sum(quantity) filter (where sold_on > v_today - 91) as quarter,
                      count(distinct date_trunc('month', sold_on)) as months, max(sold_on) as last_on
                 from stock_need_usage group by need_key) u using (need_key)
   group by g.need_key
  on conflict (tenant_id, need_key) do update
     set label = excluded.label, family = excluded.family, by_eye = excluded.by_eye, used_year = excluded.used_year,
         used_quarter = excluded.used_quarter, used_months = excluded.used_months, last_used_on = excluded.last_used_on,
         rhythm = excluded.rhythm
   where (need.label, need.family, need.by_eye, need.used_year, need.used_quarter, need.used_months, need.last_used_on, need.rhythm)
         is distinct from (excluded.label, excluded.family, excluded.by_eye, excluded.used_year, excluded.used_quarter,
                           excluded.used_months, excluded.last_used_on, excluded.rhythm);

  insert into public.stock_need_products as member (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
  select p_tenant_id, g.product_id, g.need_key, coalesce(sold.units, 0), bought.bought_on, bought.cost, bought.supplier_id
    from stock_need_goods g
    left join (select product_id, sum(quantity) as units from stock_need_lines group by product_id) sold using (product_id)
    left join lateral (
      select invoice.date::date as bought_on, invoice.supplier_id, round(line.net_amount / line.quantity) as cost
        from public.purchase_invoice_lines line
        join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
       where line.tenant_id = p_tenant_id and line.product_id = g.product_id and line.quantity > 0 and line.net_amount > 0
         and invoice.status in ('received', 'paid')
       order by invoice.date desc limit 1) bought on true
  on conflict (tenant_id, product_id) do update
     set need_key = excluded.need_key, sold_year = excluded.sold_year, bought_on = excluded.bought_on,
         bought_cost = excluded.bought_cost, supplier_id = excluded.supplier_id
   where (member.need_key, member.sold_year, member.bought_on, member.bought_cost, member.supplier_id)
         is distinct from (excluded.need_key, excluded.sold_year, excluded.bought_on, excluded.bought_cost, excluded.supplier_id);

  -- Un producto archivado, unido o reclasificado deja de cubrir lo que cubría.
  delete from public.stock_need_products member
   where member.tenant_id = p_tenant_id and not exists (select 1 from stock_need_goods g where g.product_id = member.product_id);
  delete from public.stock_needs need
   where need.tenant_id = p_tenant_id and not exists (select 1 from stock_need_goods g where g.need_key = need.need_key);

  drop table stock_need_goods, stock_need_lines, stock_need_usage;
  insert into public.stock_need_runs as run (tenant_id, computed_at) values (p_tenant_id, v_started)
  on conflict (tenant_id) do update set computed_at = excluded.computed_at;
  return (select count(*) from public.stock_needs need where need.tenant_id = p_tenant_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.service_prices_now_internal(p_tenant_id uuid)
 RETURNS TABLE(product_id uuid, name text, sku text, price numeric, on_web boolean, per_month numeric, charged numeric, times integer, above integer, below integer, market jsonb, market_price numeric, proposal jsonb, gain numeric, changed jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with today as (
    select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as d
  ), services as (
    select p.id, p.name, p.sku, p.price, coalesce(p.show_on_website and p.is_published, false) as on_web
      from public.products p
     where p.tenant_id = p_tenant_id and p.is_service and p.is_active and p.merged_into_product_id is null
  ), lines as (
    select s.id, s.price, (item.value->>'quantity')::numeric as quantity, (item.value->>'unit_price')::numeric as unit_price
      from today
      join public.sales_invoices i on i.tenant_id = p_tenant_id and i.date >= today.d - 183 and i.voided_at is null
       and coalesce(i.status, '') not in ('cancelled', 'draft', 'void', 'voided')
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join services s on s.id::text = item.value->>'product_id'
     where coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$' and coalesce(item.value->>'unit_price', '') ~ '^\d+(\.\d+)?$'
  ), used as (
    select l.id, round(sum(l.quantity) / 6.0, 1) as per_month, round(sum(l.quantity * l.unit_price) / nullif(sum(l.quantity), 0)) as charged,
           count(*)::integer as times, (count(*) filter (where l.unit_price > l.price))::integer as above,
           (count(*) filter (where l.unit_price < l.price))::integer as below
      from lines l where l.quantity > 0 and l.unit_price > 0 group by l.id
  ), others as (
    select m.product_id as id, round(percentile_cont(0.5) within group (order by m.price)::numeric) as middle,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', m.id, 'source', m.source, 'place', m.place, 'price', m.price,
             'url', m.url, 'read_on', m.read_on, 'note', m.note)) order by m.price, m.source) as list
      from public.service_market_prices m where m.tenant_id = p_tenant_id group by m.product_id
  )
  select s.id, s.name, s.sku, s.price, s.on_web, coalesce(u.per_month, 0), u.charged, coalesce(u.times, 0), coalesce(u.above, 0),
         coalesce(u.below, 0), coalesce(o.list, '[]'::jsonb), o.middle,
         case when a.id is not null then jsonb_build_object('id', a.id, 'price', a.price, 'reason', a.reason, 'created_at', a.created_at) end,
         case when a.price > s.price then
                greatest(round((a.price - greatest(u.charged, s.price)) * coalesce(u.per_month, 0), -2), 0)
              when a.price < s.price then round((a.price - s.price) * coalesce(u.per_month, 0), -2) end,
         last.changed
    from services s
    left join used u on u.id = s.id
    left join others o on o.id = s.id
    left join public.service_price_proposals a on a.tenant_id = p_tenant_id and a.product_id = s.id and a.state = 'open'
      and a.price is distinct from s.price
    left join lateral (
      select jsonb_build_object('from', c.old_price, 'at', c.changed_at) as changed
        from public.product_price_changes c
       where c.tenant_id = p_tenant_id and c.product_id = s.id and c.new_price = s.price
       order by c.changed_at desc, c.id desc limit 1
    ) last on true
   where a.id is not null or o.id is not null or u.per_month >= 1
$function$;

drop function public.sales_invoice_is_sale_internal(text, timestamptz);
drop function public.sales_invoice_state_internal(text, timestamptz);
commit;
