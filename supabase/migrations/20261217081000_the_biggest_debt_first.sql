-- De lo vencido, primero la deuda más grande (2026-12-16).
--
-- El asistente trae las primeras y la app muestra tres con su enlace. Iban por
-- fecha, y las más antiguas suelen ser las más chicas: la que importaba no salía.
-- Lo que vence hoy o después sigue por fecha.
--
-- Vuelta atrás: la función de 20261215080000_assistant_figures_match_the_screens.sql.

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

revoke all on function public.assistant_analyze_cash_and_receivables_v3(text, integer) from public, anon, service_role;
grant execute on function public.assistant_analyze_cash_and_receivables_v3(text, integer) to authenticated;

commit;
