-- Un gasto cuyo pago se anotó aparte descuenta la cuenta una sola vez (2026-12-18).
--
-- El asiento del gasto sale directo de la cuenta de pago cuando el gasto nace
-- pagado. Cuando el pago tiene su propia fila —el que crea Conciliación, el
-- de una cuenta que estaba pendiente—, esa fila hace su propio asiento
-- contra «Cuentas por Pagar - Gastos». Al editar el gasto su asiento se
-- rehace, y se rehacía contra la cuenta de pago: el mismo dinero salía dos
-- veces del banco y la cuenta por pagar quedaba al revés.

CREATE OR REPLACE FUNCTION public.create_expense_journal_entry_untraced(p_expense_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_expense record;
  v_entry_id uuid := gen_random_uuid();
  v_exists boolean;
  v_liability_account_id uuid;
  v_liability_account_code text;
  v_liability_account_name text;
  v_tax_account_id uuid;
  v_tax_account_code text := '2120';
  v_tax_account_name text := 'IVA Crédito Fiscal';
  v_cash_account record;
  v_total numeric(14,2);
  v_tax_total numeric(14,2);
  v_credit_account_id uuid;
  v_credit_account_code text;
  v_credit_account_name text;
  v_description text;
  v_supplier text;
  v_document text;
  v_line record;
  v_line_count integer := 0;
  v_default_account record;
  v_is_payroll boolean := false;
begin
  select e.*
    into v_expense
    from public.expenses e
   where e.id = p_expense_id;

  if not found then
    return;
  end if;

  if lower(coalesce(v_expense.posting_status, 'draft')) <> 'posted' then
    return;
  end if;

  v_total := coalesce(v_expense.total_amount, 0);

  if v_total = 0 then
    return;
  end if;

  v_is_payroll := (
    v_expense.notes like 'Pago de salario%'
    or v_expense.notes like 'Salario:%'
    or v_expense.reference like 'Semana %'
  );

  select exists (
           select 1
             from public.journal_entries
            where source_module = 'expenses'
              and source_reference = v_expense.expense_number
         )
    into v_exists;

  if v_exists then
    perform public.delete_expense_journal_entry(p_expense_id);
  end if;

  if v_is_payroll then
    v_liability_account_code := '2106';
    v_liability_account_name := 'Sueldos por Pagar';
    v_liability_account_id := public.ensure_account(
      v_expense.tenant_id,
      v_liability_account_code,
      v_liability_account_name,
      'liability',
      'currentLiability',
      'Obligaciones pendientes de pago por remuneraciones al personal',
      null
    );
  else
    v_liability_account_code := '2105';
    v_liability_account_name := 'Cuentas por Pagar - Gastos';
    v_liability_account_id := coalesce(
      v_expense.liability_account_id,
      public.ensure_account(
        v_expense.tenant_id,
        v_liability_account_code,
        v_liability_account_name,
        'liability',
        'currentLiability',
        'Obligaciones por gastos pendientes de pago',
        null
      )
    );
  end if;

  select null::uuid as id, null::text as code, null::text as name
    into v_cash_account;

  if v_expense.payment_account_id is not null then
    select a.id, a.code, a.name
      into v_cash_account
      from public.accounts a
     where a.id = v_expense.payment_account_id;
  elsif v_expense.payment_method_id is not null then
    select a.id, a.code, a.name
      into v_cash_account
      from public.payment_methods pm
      join public.accounts a on a.id = pm.account_id
     where pm.id = v_expense.payment_method_id;
  end if;

  v_tax_account_id := public.ensure_account(
    v_expense.tenant_id,
    v_tax_account_code,
    v_tax_account_name,
    'asset',
    'currentAsset',
    'Crédito fiscal IVA soportado en compras',
    null
  );

  v_supplier := coalesce(nullif(v_expense.supplier_name, ''), 'Proveedor');
  v_document := coalesce(nullif(v_expense.document_number, ''), v_expense.expense_number);
  v_description := format('Gasto %s - %s', v_document, v_supplier);

  insert into public.journal_entries (
    id,
    tenant_id,
    entry_number,
    entry_date,
    description,
    type,
    source_module,
    source_reference,
    status,
    total_debit,
    total_credit,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    v_expense.tenant_id,
    public.get_next_document_number(v_expense.tenant_id, 'journal_entry'),
    coalesce(v_expense.issue_date, now()),
    v_description,
    case when v_is_payroll then 'payroll' else 'purchase' end,
    'expenses',
    v_expense.expense_number,
    'posted',
    v_total,
    v_total,
    now(),
    now()
  );

  for v_line in
    select el.*
      from public.expense_lines el
     where el.expense_id = v_expense.id
     order by el.line_index, el.created_at
  loop
    v_line_count := v_line_count + 1;
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_expense.tenant_id,
      v_entry_id,
      v_line.account_id,
      v_line.account_code,
      v_line.account_name,
      coalesce(nullif(v_line.description, ''), v_description),
      coalesce(v_line.subtotal, 0),
      0,
      now(),
      now()
    );
  end loop;

  if v_line_count = 0 then
    if v_expense.category_id is not null then
      select a.id, a.code, a.name
        into v_default_account
        from public.expense_categories ec
        join public.accounts a on a.id = ec.default_account_id
       where ec.id = v_expense.category_id;
    end if;

    if not found or v_default_account.id is null then
      select public.ensure_account(
               v_expense.tenant_id,
               '5200',
               'Gastos Generales',
               'expense',
               'operatingExpense',
               'Gastos generales y administrativos',
               null
             ) as id,
             '5200' as code,
             'Gastos Generales' as name
        into v_default_account;
    end if;

    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_expense.tenant_id,
      v_entry_id,
      v_default_account.id,
      v_default_account.code,
      v_default_account.name,
      v_description,
      coalesce(v_expense.subtotal, v_total - coalesce(v_expense.tax_amount, 0)),
      0,
      now(),
      now()
    );
  end if;

  v_tax_total := coalesce(v_expense.tax_amount, 0);
  if v_tax_total <> 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_expense.tenant_id,
      v_entry_id,
      v_tax_account_id,
      v_tax_account_code,
      v_tax_account_name,
      format('IVA crédito gasto %s', v_document),
      v_tax_total,
      0,
      now(),
      now()
    );
  end if;

  if v_is_payroll then
    v_credit_account_id := v_liability_account_id;
    v_credit_account_code := v_liability_account_code;
    v_credit_account_name := v_liability_account_name;
  elsif lower(coalesce(v_expense.payment_status, 'pending')) = 'paid'
     and coalesce(v_expense.balance, 0) <= 0.01
     and v_cash_account.id is not null
     -- A payment kept on its own row has its own entry against the liability:
     -- it already took the money out of the account.
     and not exists (
       select 1 from public.expense_payments payment
        where payment.tenant_id = v_expense.tenant_id
          and payment.expense_id = v_expense.id
     ) then
    v_credit_account_id := v_cash_account.id;
    v_credit_account_code := v_cash_account.code;
    v_credit_account_name := v_cash_account.name;
  else
    v_credit_account_id := v_liability_account_id;
    select code, name
      into v_credit_account_code, v_credit_account_name
      from public.accounts
     where id = v_credit_account_id;
  end if;

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_expense.tenant_id,
    v_entry_id,
    v_credit_account_id,
    v_credit_account_code,
    v_credit_account_name,
    v_description,
    0,
    v_total,
    now(),
    now()
  );
end;
$function$;

-- Los que ya estaban así: se rehace sólo el asiento del gasto.
do $$
declare
  v_expense_id uuid;
begin
  for v_expense_id in
    select distinct expense.id
      from public.expenses expense
      join public.journal_entries entry
        on entry.tenant_id = expense.tenant_id
       and entry.source_module = 'expenses'
       and entry.source_reference = expense.expense_number
       and entry.status = 'posted'
      join public.journal_lines line
        on line.tenant_id = entry.tenant_id
       and line.entry_id = entry.id
       and line.credit_amount > 0
      join public.accounts account
        on account.tenant_id = line.tenant_id
       and account.id = line.account_id
       and account.type = 'asset'
     where exists (
       select 1 from public.expense_payments payment
        where payment.tenant_id = expense.tenant_id
          and payment.expense_id = expense.id
     )
  loop
    perform public.create_expense_journal_entry_owner_only(v_expense_id);
  end loop;
end
$$;
