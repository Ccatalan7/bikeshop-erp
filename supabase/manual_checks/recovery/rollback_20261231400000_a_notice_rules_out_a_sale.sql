-- Vuelta atrás de 20261231400000_a_notice_rules_out_a_sale.sql (R-349).
--
-- Deja las dos funciones como estaban el 30-12-2026. El motor nuevo sin estos hechos decide como el anterior: no hace falta volver a
-- desplegar bank-autopilot antes.
begin;
set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.bank_facts_internal(t uuid, a uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  today date := public.tenant_business_date(t,now());
  v_start date := today-119;
  facts jsonb;
begin
  with opened as (
    select r.id,r.booking_date,r.ordinal,
      (to_jsonb(r)-'tenant_id'-'created_at') || jsonb_build_object('file_sha256',i.file_sha256,
        'revision',i.revision,'mailed',i.source_metadata->>'mail_message_id' is not null,
        'held_by_person',r.booking_date<v_start or public.bank_held_internal(t,a,r),
        'undone',r.booking_date>=v_start and public.bank_undone_internal(t,a,r)
          and not public.bank_drafted_internal(t,r)) as item
    from public.bank_statement_imports i join public.bank_statement_rows r on r.import_id=i.id
    left join public.bank_reconciliation_row_decisions d on d.row_id=r.id
    where i.tenant_id=t and i.erp_account_id=a and r.tenant_id=t and r.booking_date between v_start-45-12 and today
      and coalesce(d.disposition,'pending')='pending'
      and not (select x.is_settled from public.bank_statement_row_repeat_internal(t,r.id) x)
  ), clearing as materialized (select * from public.bank_clearing_internal(t,a)),
  periods as materialized (select * from public.bank_periods_internal(t,a)),
  gaps as (
    select prev.last_day as after,cur.first_day as before,prev.closing,cur.opening
    from periods cur cross join lateral (
      select p.last_day,p.closing from periods p
        where p.first_day<cur.first_day order by p.last_day desc,p.id limit 1) prev
    where cur.last_day>=v_start and prev.last_day<cur.first_day and prev.closing<>cur.opening
  )
  select jsonb_build_object(
    'erp_account_id',a,'as_of',today,'from_date',v_start,
    'held',coalesce((select jsonb_agg(distinct i.file_sha256||':'||r.source_row_id order by i.file_sha256||':'||r.source_row_id)
      from public.bank_reconciliation_undos u join public.bank_statement_rows r on r.id=u.row_id
      join public.bank_statement_imports i on i.id=r.import_id where u.tenant_id=t and u.account_id=a),'[]'),
    'catalog',public.bank_candidates_internal(t,null,a,v_start-45,today+10),
    'rows',coalesce((select jsonb_agg(item order by booking_date,ordinal,id) from opened),'[]'),
    'gaps',coalesce((select jsonb_agg(to_jsonb(g) order by g.after,g.before,g.opening) from gaps g),'[]'),
    'clearing',coalesce((select jsonb_agg(jsonb_build_object('account_id',account_id,'on',day,
      'debit',debit,'credit',credit) order by account_id,day) from clearing),'[]'),
    'terminals',coalesce((select jsonb_agg(jsonb_build_object('profile_id',p.id,'provider_code',p.provider_code,
        'provider_name',p.provider_name,'terminal_name',p.terminal_name,'descriptor_patterns',p.descriptor_patterns,
        'clearing_account_id',p.clearing_account_id,'payment_method_code',m.code,
        'clearing_since',(select min(day) from clearing c where c.account_id=p.clearing_account_id and debit>0))
          || (to_jsonb(term)-'source_url'-'source_note'-'created_by'-'tenant_id') order by p.id,term.id)
      from public.payment_terminal_profiles p join public.payment_terminal_terms term
        on term.tenant_id=t and term.terminal_profile_id=p.id
      join public.payment_methods m on m.id=term.payment_method_id and m.tenant_id=t
      where p.tenant_id=t and p.is_active and p.settlement_account_id=a and m.is_active
        and term.effective_from<=today+10 and coalesce(term.effective_to,'infinity')>=v_start-45),'[]'),
    'accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'code',code,'name',name,'type',type,
      'category',category) order by code,id) from public.accounts where tenant_id=t and is_active),'[]'),
    'suppliers',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name) order by name,id)
      from public.suppliers where tenant_id=t and is_active),'[]'),
    'payment_methods',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'code',code,
      'account_id',account_id) order by name,id) from public.payment_methods where tenant_id=t and is_active
        and account_id=a and usage_scope in ('outbound','both')),'[]'),
    'rules',coalesce((select jsonb_agg((to_jsonb(rule)-'created_by'-'updated_by'-'tenant_id') order by rule.id)
      from public.bank_reconciliation_rules rule where rule.tenant_id=t),'[]')
  ) into facts;
  return facts;
end $function$;

CREATE OR REPLACE FUNCTION public.bank_reconciliation_candidate_identity(p_tenant_id uuid, p_target_kind text, p_target_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_result jsonb;
  v_expense_id uuid;
  v_payment_id uuid;
  v_employee_id uuid;
  v_employee_name text;
  v_evidence jsonb := '[]'::jsonb;
  v_source_module text;
  v_source_reference text;
begin
  if p_target_kind = 'sales_payment' then
    select jsonb_build_object(
      'occurred_at', payment.date,
      'counterparty_kind', 'customer',
      'counterparty_id', invoice.customer_id,
      'counterparty_rut', nullif(btrim(coalesce(customer.rut, invoice.customer_rut, '')), ''),
      'counterparty_names', public.bank_reconciliation_name_list(
        array[invoice.customer_name, customer.name]
      ),
      'document_number', invoice.invoice_number
    ) into v_result
      from public.sales_payments payment
      join public.sales_invoices invoice
        on invoice.tenant_id = payment.tenant_id
       and invoice.id = payment.invoice_id
      left join public.customers customer
        on customer.tenant_id = invoice.tenant_id
       and customer.id = invoice.customer_id
     where payment.tenant_id = p_tenant_id
       and payment.id = p_target_id;
    return coalesce(v_result, '{}'::jsonb);
  end if;

  if p_target_kind = 'purchase_payment' then
    select jsonb_build_object(
      'occurred_at', payment.date,
      'counterparty_kind', 'supplier',
      'counterparty_id', invoice.supplier_id,
      'counterparty_rut', nullif(btrim(coalesce(supplier.rut, invoice.supplier_rut, '')), ''),
      'counterparty_names', public.bank_reconciliation_name_list(
        array[
          invoice.supplier_name, supplier.name, supplier.legal_name,
          supplier.trade_name, supplier.owner_name
        ] || coalesce(supplier.aliases, array[]::text[])
      ),
      'document_number', coalesce(
        nullif(btrim(coalesce(invoice.supplier_invoice_number, '')), ''),
        invoice.invoice_number
      )
    ) into v_result
      from public.purchase_payments payment
      join public.purchase_invoices invoice
        on invoice.tenant_id = payment.tenant_id
       and invoice.id = payment.invoice_id
      left join public.suppliers supplier
        on supplier.tenant_id = invoice.tenant_id
       and supplier.id = invoice.supplier_id
     where payment.tenant_id = p_tenant_id
       and payment.id = p_target_id;
    return coalesce(v_result, '{}'::jsonb);
  end if;

  if p_target_kind in ('expense_payment', 'expense') then
    if p_target_kind = 'expense_payment' then
      select payment.expense_id, payment.id
        into v_expense_id, v_payment_id
        from public.expense_payments payment
       where payment.tenant_id = p_tenant_id
         and payment.id = p_target_id;
    else
      v_expense_id := p_target_id;
    end if;
    if v_expense_id is null then
      return '{}'::jsonb;
    end if;

    -- A salary is paid through a payroll line or a payment-workspace leg;
    -- the expense itself carries no supplier, only the voucher reference.
    select line.employee_id, line.employee_name
      into v_employee_id, v_employee_name
      from public.payroll_voucher_lines line
     where line.tenant_id = p_tenant_id
       and line.expense_id = v_expense_id
     limit 1;
    if v_employee_id is null then
      select leg.beneficiary_employee_id
        into v_employee_id
        from public.payroll_payment_workspace_legs leg
       where leg.tenant_id = p_tenant_id
         and leg.result_expense_id = v_expense_id
         and leg.beneficiary_employee_id is not null
       limit 1;
    end if;

    if v_payment_id is not null then
      select coalesce(jsonb_agg(distinct jsonb_build_object(
               'date', evidence.transaction_date,
               'amount', evidence.amount,
               'beneficiary', evidence.beneficiary_observed
             )), '[]'::jsonb)
        into v_evidence
        from (
          select statement_row.transaction_date, statement_row.amount,
                 statement_row.beneficiary_observed
            from public.payroll_payment_statement_allocations allocation
            join public.payroll_statement_rows statement_row
              on statement_row.tenant_id = allocation.tenant_id
             and statement_row.id = allocation.statement_row_id
           where allocation.tenant_id = p_tenant_id
             and allocation.result_expense_payment_id = v_payment_id
          union all
          select statement_row.transaction_date, statement_row.amount,
                 statement_row.beneficiary_observed
            from public.payroll_statement_allocations allocation
            join public.payroll_statement_rows statement_row
              on statement_row.tenant_id = allocation.tenant_id
             and statement_row.id = allocation.row_id
           where allocation.tenant_id = p_tenant_id
             and allocation.expense_payment_id = v_payment_id
        ) evidence;
    end if;

    select jsonb_build_object(
      'occurred_at', coalesce(payment.payment_date, expense.paid_at, expense.issue_date),
      'counterparty_kind', case
        when v_employee_id is not null then 'employee'
        when expense.supplier_id is not null then 'supplier'
        when nullif(btrim(coalesce(expense.supplier_name, '')), '') is not null then 'payee'
        else 'unknown'
      end,
      'counterparty_id', coalesce(v_employee_id, expense.supplier_id),
      'counterparty_rut', nullif(btrim(coalesce(supplier.rut, expense.supplier_rut, '')), ''),
      'counterparty_names', case
        when v_employee_id is not null then public.bank_reconciliation_employee_names(
          p_tenant_id, v_employee_id, array[v_employee_name]
        )
        else public.bank_reconciliation_name_list(
          array[
            expense.supplier_name, supplier.name, supplier.legal_name,
            supplier.trade_name, supplier.owner_name
          ] || coalesce(supplier.aliases, array[]::text[])
        )
      end,
      'document_number', coalesce(
        nullif(btrim(coalesce(expense.document_number, '')), ''),
        expense.expense_number
      ),
      'bank_evidence', v_evidence
    ) into v_result
      from public.expenses expense
      left join public.expense_payments payment
        on payment.tenant_id = expense.tenant_id
       and payment.id = v_payment_id
      left join public.suppliers supplier
        on supplier.tenant_id = expense.tenant_id
       and supplier.id = expense.supplier_id
     where expense.tenant_id = p_tenant_id
       and expense.id = v_expense_id;
    return coalesce(v_result, '{}'::jsonb);
  end if;

  if p_target_kind = 'journal_entry' then
    select entry.source_module, entry.source_reference
      into v_source_module, v_source_reference
      from public.journal_entries entry
     where entry.tenant_id = p_tenant_id
       and entry.id = p_target_id;
    -- Lo transferido a un proveedor antes de tener su compra (20261231040000).
    if v_source_module = 'supplier_advances' then
      select jsonb_build_object(
        'counterparty_kind', 'supplier',
        'counterparty_id', supplier.id,
        'counterparty_rut', nullif(btrim(coalesce(supplier.rut, '')), ''),
        'counterparty_names', public.bank_reconciliation_name_list(
          array[supplier.name, supplier.legal_name, supplier.trade_name, supplier.owner_name]
            || coalesce(supplier.aliases, array[]::text[])
        ),
        'document_number', advance.reference
      ) into v_result
        from public.supplier_advances advance
        join public.suppliers supplier
          on supplier.tenant_id = advance.tenant_id
         and supplier.id = advance.supplier_id
       where advance.tenant_id = p_tenant_id
         and advance.journal_entry_id = p_target_id;
      return coalesce(v_result, '{}'::jsonb);
    end if;
    if v_source_module = 'employee_advances'
       and v_source_reference ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      select advance.employee_id into v_employee_id
        from public.employee_advances advance
       where advance.tenant_id = p_tenant_id
         and advance.id = v_source_reference::uuid;
      if v_employee_id is not null then
        return jsonb_build_object(
          'counterparty_kind', 'employee',
          'counterparty_id', v_employee_id,
          'counterparty_names', public.bank_reconciliation_employee_names(
            p_tenant_id, v_employee_id, array[]::text[]
          )
        );
      end if;
    end if;
    return '{}'::jsonb;
  end if;

  return '{}'::jsonb;
end;
$function$;

commit;
