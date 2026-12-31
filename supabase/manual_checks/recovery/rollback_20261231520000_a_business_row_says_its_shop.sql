-- Vuelta atrás de 20261231520000_a_business_row_says_its_shop.sql: las tablas aceptan otra vez
-- una fila sin taller. No borra ni cambia ninguna fila. La sombra no vuelve sola: si hace
-- falta, se corren de nuevo 20261218224000 y el disparador de 20261218225000.
begin;
set local lock_timeout = '3s';
do $do$
declare
  v_table text;
begin
  foreach v_table in array array[
    'accounts', 'attendances', 'bikes', 'customer_addresses', 'customers',
    'expense_attachments', 'expense_lines', 'expense_payments', 'expenses',
    'journal_entries', 'journal_lines', 'mechanic_job_items', 'mechanic_job_timeline',
    'mechanic_jobs', 'online_orders', 'payment_integrity_backfill_audit', 'payment_methods',
    'product_catalog_sync_events', 'product_categories', 'products', 'purchase_invoices',
    'purchase_payments', 'sales_payments', 'suppliers', 'web_presence_runs', 'website_blocks',
    'website_settings',
    'categories', 'contracts', 'departments', 'order_items', 'orders', 'payments',
    'product_images', 'warehouses', 'work_orders'
  ] loop
    execute format('alter table public.%I alter column tenant_id drop not null', v_table);
  end loop;
end;
$do$;

-- Las dos funciones que se fueron, tal como estaban. Ninguna tenía quien la llamara, y a la app
-- nunca le estuvieron abiertas.
CREATE OR REPLACE FUNCTION public.create_mechanic_job_journal_entry(p_job_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_job record;
  v_entry_id uuid;
  v_revenue_account_id uuid;
  v_cogs_account_id uuid;
  v_inventory_account_id uuid;
  v_tax_payable_account_id uuid;
  v_ar_account_id uuid;
begin
  if p_job_id is null then
    return;
  end if;

  -- Get job details
  select * into v_job
  from mechanic_jobs
  where id = p_job_id;

  if not found then
    raise notice 'Job % not found', p_job_id;
    return;
  end if;

  -- Don't create journal entry if already invoiced (invoice will handle it)
  if v_job.is_invoiced then
    raise notice 'Job % already invoiced, skipping journal entry', v_job.job_number;
    return;
  end if;

  -- Check if journal entry already exists
  if exists (
    select 1 from journal_entries
    where source_module = 'mechanic_jobs'
      and source_reference = p_job_id::text
  ) then
    raise notice 'Journal entry already exists for job %', v_job.job_number;
    return;
  end if;

  -- Get or create necessary accounts
  v_revenue_account_id := public.ensure_account('4100', 'Ingresos Operacionales', 'income', 'operatingIncome');
  v_cogs_account_id := public.ensure_account('5100', 'Costo de Ventas', 'expense', 'costOfGoodsSold');
  v_inventory_account_id := public.ensure_account('1105', 'Inventarios', 'asset', 'currentAsset');
  v_tax_payable_account_id := public.ensure_account('210200', 'IVA por Pagar', 'liability', 'currentLiability');
  v_ar_account_id := public.ensure_account('1130', 'Cuentas por Cobrar Comerciales', 'asset', 'currentAsset');

  -- Create journal entry
  insert into journal_entries (
    entry_number,
    entry_date,
    description,
    source_module,
    source_reference,
    status,
    created_at,
    updated_at
  ) values (
    public.get_next_document_number(v_job.tenant_id, 'journal_entry'),
    coalesce(v_job.completed_at, now()),
    'Mechanic Job ' || v_job.job_number || ' - ' || coalesce(v_job.diagnosis, 'Service completed'),
    'mechanic_jobs',
    v_job.job_number,
    'posted',
    now(),
    now()
  ) returning id into v_entry_id;

  -- Debit: Accounts Receivable (total including tax)
  insert into journal_lines (
    entry_id,
    account_id,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    v_ar_account_id,
    'Service Revenue - Job ' || v_job.job_number,
    v_job.total_cost,
    0,
    now(),
    now()
  );

  -- Credit: Service Revenue (subtotal minus discount)
  insert into journal_lines (
    entry_id,
    account_id,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    v_revenue_account_id,
    'Service Revenue - Job ' || v_job.job_number,
    0,
    v_job.final_cost - v_job.discount_amount,
    now(),
    now()
  );

  -- Credit: Tax Payable (IVA)
  if v_job.tax_amount > 0 then
    insert into journal_lines (
      entry_id,
      account_id,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      v_entry_id,
      v_tax_payable_account_id,
      'IVA - Job ' || v_job.job_number,
      0,
      v_job.tax_amount,
      now(),
      now()
    );
  end if;

  -- Debit: Cost of Services (parts cost)
  -- Credit: Inventory (parts cost)
  if v_job.parts_cost > 0 then
    insert into journal_lines (
      entry_id,
      account_id,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      v_entry_id,
      v_cogs_account_id,
      'COGS - Parts - Job ' || v_job.job_number,
      v_job.parts_cost,
      0,
      now(),
      now()
    );

    insert into journal_lines (
      entry_id,
      account_id,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      v_entry_id,
      v_inventory_account_id,
      'Inventory Reduction - Job ' || v_job.job_number,
      0,
      v_job.parts_cost,
      now(),
      now()
    );
  end if;

  raise notice 'Created journal entry for job %', v_job.job_number;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_sales_invoice_journal_entry(p_invoice jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
  v_entry_id uuid;
  v_tenant_id uuid;
  v_invoice_id uuid;
  v_invoice_number text;
  v_customer_name text;
  v_total numeric;
  v_subtotal numeric;
  v_tax_amount numeric;
  v_receivable_account_id uuid;
  v_revenue_account_id uuid;
  v_iva_account_id uuid;
  v_inventory_account_id uuid;
  v_cogs_account_id uuid;
  v_total_cost numeric;
  v_iva_account_code text := '2150';
  v_iva_account_name text := 'IVA Débito Fiscal';
BEGIN
  -- Extract invoice data
  v_tenant_id := (p_invoice->>'tenant_id')::uuid;
  v_invoice_id := (p_invoice->>'id')::uuid;
  v_invoice_number := p_invoice->>'invoice_number';
  v_customer_name := p_invoice->>'customer_name';
  v_total := COALESCE((p_invoice->>'total')::numeric, 0);
  v_subtotal := COALESCE((p_invoice->>'subtotal')::numeric, 0);
  v_tax_amount := COALESCE((p_invoice->>'tax_amount')::numeric, 0);

  IF v_tenant_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id is required for journal entry';
  END IF;

  -- Ensure accounts exist (using LIABILITY for IVA, not tax!)
  v_receivable_account_id := public.ensure_account(
    v_tenant_id,
    '1130',
    'Cuentas por Cobrar',
    'asset',
    'currentAsset',
    'Cuentas por cobrar comerciales',
    null
  );

  v_revenue_account_id := public.ensure_account(
    v_tenant_id,
    '4100',
    'Ingresos por Ventas',
    'income',
    'operatingIncome',
    'Ingresos operacionales por ventas',
    null
  );

  v_iva_account_id := public.ensure_account(
    v_tenant_id,
    v_iva_account_code,
    v_iva_account_name,
    'liability',  -- FIXED: was 'tax'
    'currentLiability',  -- FIXED: was 'taxPayable'
    'IVA generado en ventas',
    null
  );

  -- Calculate total cost from items
  SELECT COALESCE(SUM((item->>'cost')::numeric * (item->>'quantity')::numeric), 0)
  INTO v_total_cost
  FROM jsonb_array_elements(COALESCE(p_invoice->'items', '[]'::jsonb)) item
  WHERE (item->>'cost') IS NOT NULL;

  -- Create journal entry
  INSERT INTO journal_entries (
    tenant_id,
    entry_date,
    description,
    reference_type,
    reference_id,
    status,
    created_at
  ) VALUES (
    v_tenant_id,
    COALESCE((p_invoice->>'date')::date, CURRENT_DATE),
    'Factura de venta ' || v_invoice_number || ' - ' || COALESCE(v_customer_name, 'Cliente'),
    'sales_invoice',
    v_invoice_id,
    'posted',
    NOW()
  )
  RETURNING id INTO v_entry_id;

  -- Debit: Cuentas por Cobrar (total amount)
  INSERT INTO journal_lines (entry_id, account_id, debit_amount, credit_amount, description)
  VALUES (v_entry_id, v_receivable_account_id, v_total, 0, 'Cuenta por cobrar - ' || v_invoice_number);

  -- Credit: Ingresos por Ventas (net amount)
  INSERT INTO journal_lines (entry_id, account_id, debit_amount, credit_amount, description)
  VALUES (v_entry_id, v_revenue_account_id, 0, v_subtotal, 'Ingreso por venta - ' || v_invoice_number);

  -- Credit: IVA Débito Fiscal (tax amount) if any
  IF v_tax_amount > 0 THEN
    INSERT INTO journal_lines (entry_id, account_id, debit_amount, credit_amount, description)
    VALUES (v_entry_id, v_iva_account_id, 0, v_tax_amount, 'IVA débito - ' || v_invoice_number);
  END IF;

  -- COGS entries if there's cost
  IF v_total_cost > 0 THEN
    v_inventory_account_id := public.ensure_account(
      v_tenant_id,
      '1105',
      'Inventarios',
      'asset',
      'currentAsset',
      'Inventario de mercaderías',
      null
    );

    v_cogs_account_id := public.ensure_account(
      v_tenant_id,
      '5100',
      'Costo de Ventas',
      'expense',
      'costOfGoodsSold',
      'Costo de mercaderías vendidas',
      null
    );

    -- Debit: Cost of Goods Sold
    INSERT INTO journal_lines (entry_id, account_id, debit_amount, credit_amount, description)
    VALUES (v_entry_id, v_cogs_account_id, v_total_cost, 0, 'Costo de venta - ' || v_invoice_number);

    -- Credit: Inventory
    INSERT INTO journal_lines (entry_id, account_id, debit_amount, credit_amount, description)
    VALUES (v_entry_id, v_inventory_account_id, 0, v_total_cost, 'Salida de inventario - ' || v_invoice_number);
  END IF;

  RETURN v_entry_id;
END;
$function$;

revoke all on function public.create_mechanic_job_journal_entry(uuid) from public, anon, authenticated;
revoke all on function public.create_sales_invoice_journal_entry(jsonb) from public, anon, authenticated;
grant execute on function public.create_sales_invoice_journal_entry(jsonb) to service_role;
commit;
