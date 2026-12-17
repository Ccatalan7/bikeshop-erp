-- Las lecturas contables piden la autoridad contable (inspección del 2026-12-17).
--
-- El panorama de Inicio y los reportes ya la exigen en la pantalla, y las
-- lecturas de ingresos, en la base. El detalle de gastos (con los anticipos y
-- el nombre de cada trabajador), el balance, el balance de comprobación y otras
-- tres no: cualquier cuenta del taller podía pedirlas. Responden 42501, que la
-- app ya traduce a «Lo ve quien administra la contabilidad del taller».
-- Las tres versiones viejas sin `p_is_cash_flow`, que nadie llama, se cierran.
--
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261217211000_accounting_reads_ask_for_authority.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.calculate_net_income(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_total_income numeric(14,2) := 0;
  v_total_expense numeric(14,2) := 0;
  v_net_income numeric(14,2) := 0;
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  -- Calculate total income (credit balance for income accounts)
  select coalesce(sum(
    case
      when a.type = 'income' then
        coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0)
      else 0
    end
  ), 0)
  into v_total_income
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and a.type = 'income'
    and jl.tenant_id = user_tenant_id()
    and je.tenant_id = user_tenant_id()
    and a.tenant_id = user_tenant_id();
  
  -- Calculate total expenses (debit balance for expense accounts)
  select coalesce(sum(
    case
      when a.type = 'expense' then
        coalesce(jl.debit_amount, 0) - coalesce(jl.credit_amount, 0)
      else 0
    end
  ), 0)
  into v_total_expense
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and a.type = 'expense'
    and jl.tenant_id = user_tenant_id()
    and je.tenant_id = user_tenant_id()
    and a.tenant_id = user_tenant_id();
  
  -- Net Income = Income - Expenses
  v_net_income := v_total_income - v_total_expense;
  
  return v_net_income;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_balance_sheet_data(p_as_of_date timestamp with time zone)
 RETURNS TABLE(account_type text, type_label text, category text, category_label text, account_code text, account_name text, amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  return query
  select
    a.type as account_type,
    case a.type
      when 'asset' then 'ACTIVOS'
      when 'liability' then 'PASIVOS'
      when 'equity' then 'PATRIMONIO'
      else a.type
    end as type_label,
    a.category,
    case a.category
      when 'currentAsset' then 'Activos Circulantes'
      when 'fixedAsset' then 'Activos Fijos'
      when 'otherAsset' then 'Otros Activos'
      when 'currentLiability' then 'Pasivos Circulantes'
      when 'longTermLiability' then 'Pasivos Largo Plazo'
      when 'capital' then 'Capital'
      when 'retainedEarnings' then 'Utilidades Retenidas'
      else a.category
    end as category_label,
    a.code as account_code,
    a.name as account_name,
    case
      when a.type = 'asset' then
        coalesce(b.total_debit, 0) - coalesce(b.total_credit, 0)
      when a.type in ('liability', 'equity') then
        coalesce(b.total_credit, 0) - coalesce(b.total_debit, 0)
      else 0
    end::numeric(14,2) as amount
  from accounts a
  left join (
    select
      jl.tenant_id,
      jl.account_id,
      coalesce(sum(jl.debit_amount), 0) as total_debit,
      coalesce(sum(jl.credit_amount), 0) as total_credit
    from journal_lines jl
    join journal_entries je
      on je.id = jl.entry_id
     and je.tenant_id = jl.tenant_id
   where jl.tenant_id = user_tenant_id()
     and je.tenant_id = user_tenant_id()
     and je.status = 'posted'
     and je.entry_date <= p_as_of_date
   group by jl.tenant_id, jl.account_id
  ) b on b.account_id = a.id and b.tenant_id = a.tenant_id
  where a.type in ('asset', 'liability', 'equity')
    and a.is_active = true
    and a.tenant_id = user_tenant_id()
  group by a.id, a.code, a.name, a.type, a.category, b.total_debit, b.total_credit
  having (coalesce(b.total_debit, 0) <> 0 
       or coalesce(b.total_credit, 0) <> 0)
  order by 
    case a.type 
      when 'asset' then 1 
      when 'liability' then 2 
      when 'equity' then 3 
      else 4 
    end,
    a.category,
    a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_expense_breakdown(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_limit integer DEFAULT 6)
 RETURNS TABLE(account_id uuid, account_code text, account_name text, amount numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  return query
  select
    a.id,
    a.code,
    a.name,
    coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0)
      as amount
  from accounts a
  join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = user_tenant_id()
  join journal_entries je on je.id = jl.entry_id AND je.tenant_id = user_tenant_id()
  where a.type = 'expense'
    and a.is_active = true
    and a.tenant_id = user_tenant_id()
    and je.status = 'posted'
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
  group by a.id, a.code, a.name
  having coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0) <> 0
  order by amount desc
  limit greatest(p_limit, 1);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_expense_period_details(p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_is_cash_flow boolean)
 RETURNS TABLE(id uuid, document_number text, description text, account_name text, amount numeric, transaction_date date, source_type text, account_id uuid, account_code text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  if p_is_cash_flow then
    return query
    select
      movement.id,
      movement.document_number,
      movement.description,
      movement.account_name,
      movement.amount,
      movement.transaction_date,
      movement.source_type,
      movement.account_id,
      movement.account_code
    from (
      -- Supplier payments already own their real cash date.
      select
        payment.id,
        invoice.invoice_number as document_number,
        coalesce(nullif(btrim(supplier.name), ''), 'Proveedor') as description,
        'Pago a Proveedor'::text as account_name,
        payment.amount::numeric(14,2) as amount,
        public.tenant_business_date(
          payment.tenant_id,
          payment.date
        ) as transaction_date,
        'purchase_payment'::text as source_type,
        null::uuid as account_id,
        null::text as account_code
      from public.purchase_payments payment
      left join public.purchase_invoices invoice
        on invoice.id = payment.invoice_id
       and invoice.tenant_id = payment.tenant_id
      left join public.suppliers supplier
        on supplier.id = invoice.supplier_id
       and supplier.tenant_id = payment.tenant_id
      where payment.date >= p_start_date
        and payment.date < p_end_date
        and payment.tenant_id = public.user_tenant_id()

      union all

      -- One row per actual operating-expense payment. A split payment remains
      -- two dated movements instead of being collapsed into expenses.paid_at.
      select
        payment.id,
        expense.expense_number,
        coalesce(
          nullif(btrim(expense.supplier_name), ''),
          'Gasto'
        ) as description,
        case
          when line_summary.line_count = 1 then line_summary.account_name
          else 'Varias cuentas'
        end as account_name,
        payment.amount::numeric(14,2) as amount,
        public.tenant_business_date(
          payment.tenant_id,
          payment.payment_date
        ) as transaction_date,
        'expense'::text as source_type,
        case
          when line_summary.line_count = 1 then line_summary.account_id
          else null::uuid
        end as account_id,
        case
          when line_summary.line_count = 1 then line_summary.account_code
          else null::text
        end as account_code
      from public.expense_payments payment
      join public.expenses expense
        on expense.id = payment.expense_id
       and expense.tenant_id = payment.tenant_id
      left join lateral (
        select
          count(*)::integer as line_count,
          (array_agg(account.id order by line.line_index, line.id))[1]
            as account_id,
          (array_agg(account.code order by line.line_index, line.id))[1]
            as account_code,
          (array_agg(account.name order by line.line_index, line.id))[1]
            as account_name
        from public.expense_lines line
        join public.accounts account
          on account.id = line.account_id
         and account.tenant_id = line.tenant_id
         and account.type = 'expense'
        where line.expense_id = expense.id
          and line.tenant_id = expense.tenant_id
      ) line_summary on true
      where payment.payment_date >= p_start_date
        and payment.payment_date < p_end_date
        and payment.tenant_id = public.user_tenant_id()
        and expense.posting_status <> 'void'

      union all

      -- An employee advance is cash when it is paid, not when a later payroll
      -- allocation consumes it.
      select
        advance.id,
        coalesce(nullif(btrim(advance.reference), ''), 'Anticipo')
          as document_number,
        concat_ws(
          ' ',
          'Anticipo a',
          nullif(btrim(employee.first_name), ''),
          nullif(btrim(employee.last_name), '')
        ) as description,
        coalesce(advance_account.name, 'Anticipos al Personal')
          as account_name,
        advance.amount::numeric(14,2) as amount,
        public.tenant_business_date(
          advance.tenant_id,
          advance.paid_at
        ) as transaction_date,
        'employee_advance'::text as source_type,
        advance_account.id as account_id,
        coalesce(advance_account.code, '1135') as account_code
      from public.employee_advances advance
      join public.employees employee
        on employee.id = advance.employee_id
       and employee.tenant_id = advance.tenant_id
      left join lateral (
        select account.id, account.code, account.name
        from public.accounts account
        where account.tenant_id = advance.tenant_id
          and account.code = '1135'
        order by account.id
        limit 1
      ) advance_account on true
      where advance.paid_at >= p_start_date
        and advance.paid_at < p_end_date
        and advance.tenant_id = public.user_tenant_id()
        and advance.status <> 'voided'

      union all

      -- Preserve genuinely legacy paid expenses that predate both transaction
      -- ledgers. They remain a fallback only and cannot duplicate a payment or
      -- an employee advance allocation.
      select
        expense.id,
        expense.expense_number,
        coalesce(
          nullif(btrim(expense.supplier_name), ''),
          'Gasto'
        ) as description,
        case
          when line_summary.line_count = 1 then line_summary.account_name
          else 'Varias cuentas'
        end as account_name,
        expense.total_amount::numeric(14,2) as amount,
        public.tenant_business_date(
          expense.tenant_id,
          expense.paid_at
        ) as transaction_date,
        'expense'::text as source_type,
        case
          when line_summary.line_count = 1 then line_summary.account_id
          else null::uuid
        end as account_id,
        case
          when line_summary.line_count = 1 then line_summary.account_code
          else null::text
        end as account_code
      from public.expenses expense
      left join lateral (
        select
          count(*)::integer as line_count,
          (array_agg(account.id order by line.line_index, line.id))[1]
            as account_id,
          (array_agg(account.code order by line.line_index, line.id))[1]
            as account_code,
          (array_agg(account.name order by line.line_index, line.id))[1]
            as account_name
        from public.expense_lines line
        join public.accounts account
          on account.id = line.account_id
         and account.tenant_id = line.tenant_id
         and account.type = 'expense'
        where line.expense_id = expense.id
          and line.tenant_id = expense.tenant_id
      ) line_summary on true
      where expense.payment_status = 'paid'
        and expense.paid_at >= p_start_date
        and expense.paid_at < p_end_date
        and expense.tenant_id = public.user_tenant_id()
        and expense.posting_status <> 'void'
        and not exists (
          select 1
          from public.expense_payments payment
          where payment.expense_id = expense.id
            and payment.tenant_id = expense.tenant_id
        )
        and not exists (
          select 1
          from public.employee_advance_allocations allocation
          join public.payroll_voucher_lines voucher_line
            on voucher_line.id = allocation.voucher_line_id
           and voucher_line.tenant_id = allocation.tenant_id
          where voucher_line.expense_id = expense.id
            and allocation.tenant_id = expense.tenant_id
        )
    ) movement
    order by
      movement.transaction_date desc,
      movement.amount desc,
      movement.id;
  else
    return query
    select
      entry.id,
      coalesce(entry.source_reference, ''),
      entry.description,
      account.name,
      (
        coalesce(sum(line.debit_amount), 0)
        - coalesce(sum(line.credit_amount), 0)
      )::numeric(14,2),
      entry.entry_date::date,
      'journal_entry'::text,
      account.id,
      account.code
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id
    join public.accounts account on account.id = line.account_id
    where entry.status = 'posted'
      and account.type = 'expense'
      and entry.entry_date >= p_start_date
      and entry.entry_date < p_end_date
      and entry.tenant_id = public.user_tenant_id()
      and line.tenant_id = public.user_tenant_id()
      and account.tenant_id = public.user_tenant_id()
    group by
      entry.id,
      entry.source_reference,
      entry.description,
      account.name,
      entry.entry_date,
      account.id,
      account.code
    having (
      coalesce(sum(line.debit_amount), 0)
      - coalesce(sum(line.credit_amount), 0)
    ) <> 0
    order by entry.entry_date desc, amount desc;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_trial_balance(p_start_date timestamp with time zone, p_end_date timestamp with time zone)
 RETURNS TABLE(account_code text, account_name text, account_type text, account_category text, debit_total numeric, credit_total numeric, balance numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  return query
  select
    a.code as account_code,
    a.name as account_name,
    a.type as account_type,
    a.category as account_category,
    coalesce(sum(jl.debit_amount), 0)::numeric(14,2) as debit_total,
    coalesce(sum(jl.credit_amount), 0)::numeric(14,2) as credit_total,
    case
      when a.type in ('asset', 'expense') then
        coalesce(sum(jl.debit_amount), 0) - coalesce(sum(jl.credit_amount), 0)
      else
        coalesce(sum(jl.credit_amount), 0) - coalesce(sum(jl.debit_amount), 0)
    end::numeric(14,2) as balance
  from accounts a
  left join journal_lines jl on jl.account_id = a.id AND jl.tenant_id = user_tenant_id()
  left join journal_entries je on je.id = jl.entry_id
    and je.entry_date >= p_start_date
    and je.entry_date <= p_end_date
    and je.status = 'posted'
    and je.tenant_id = user_tenant_id()
  where a.is_active = true
    and a.tenant_id = user_tenant_id()
  group by a.id, a.code, a.name, a.type, a.category
  having coalesce(sum(jl.debit_amount), 0) <> 0 
      or coalesce(sum(jl.credit_amount), 0) <> 0
  order by a.code;
end;
$function$;

CREATE OR REPLACE FUNCTION public.verify_accounting_equation(p_as_of_date timestamp with time zone)
 RETURNS TABLE(is_balanced boolean, total_assets numeric, total_liabilities numeric, total_equity numeric, difference numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_assets numeric(14,2) := 0;
  v_liabilities numeric(14,2) := 0;
  v_equity numeric(14,2) := 0;
  v_diff numeric(14,2) := 0;
  v_is_balanced boolean := false;
begin
  if not public.can_manage_tenant_payroll(public.erp_member_tenant_id()) then
    raise exception 'Accounting access denied'
      using errcode = '42501';
  end if;

  -- Calculate total assets
  select coalesce(sum(
    coalesce(jl.debit_amount, 0) - coalesce(jl.credit_amount, 0)
  ), 0)
  into v_assets
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and a.type = 'asset'
    and jl.tenant_id = user_tenant_id()
    and je.tenant_id = user_tenant_id()
    and a.tenant_id = user_tenant_id();
  
  -- Calculate total liabilities
  select coalesce(sum(
    coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0)
  ), 0)
  into v_liabilities
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and a.type = 'liability'
    and jl.tenant_id = user_tenant_id()
    and je.tenant_id = user_tenant_id()
    and a.tenant_id = user_tenant_id();
  
  -- Calculate total equity
  select coalesce(sum(
    coalesce(jl.credit_amount, 0) - coalesce(jl.debit_amount, 0)
  ), 0)
  into v_equity
  from journal_lines jl
  inner join journal_entries je on je.id = jl.entry_id
  inner join accounts a on a.id = jl.account_id
  where je.entry_date <= p_as_of_date
    and je.status = 'posted'
    and a.type = 'equity'
    and jl.tenant_id = user_tenant_id()
    and je.tenant_id = user_tenant_id()
    and a.tenant_id = user_tenant_id();
  
  -- Calculate difference (should be near zero)
  v_diff := v_assets - (v_liabilities + v_equity);
  
  -- Consider balanced if difference is less than 1 peso (rounding tolerance)
  v_is_balanced := abs(v_diff) < 1.00;
  
  return query
  select v_is_balanced, v_assets, v_liabilities, v_equity, v_diff;
end;
$function$;

revoke all on function public.get_income_expense_timeseries(integer)
  from public, anon, authenticated;
revoke all on function public.get_income_expense_daily_timeseries(timestamp with time zone, timestamp with time zone)
  from public, anon, authenticated;
revoke all on function public.get_income_statement_data(timestamp with time zone, timestamp with time zone)
  from public, anon, authenticated;

commit;
