-- Rollback of 20261207235000_tenant_seed_restores_the_caller.sql (R-30).
-- Puts back the seed exactly as production had it on 2026-12-07: it sets the
-- shop as the actor and leaves it for the rest of the transaction.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.seed_payment_methods_for_tenant(p_tenant_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  v_cash_account_id uuid;
  v_bank_account_id uuid;
  v_count int;
begin
  perform set_config('request.jwt.claim.sub', p_tenant_id::text, true);
  
  select id into v_cash_account_id
  from accounts where tenant_id = p_tenant_id and code = '1101' limit 1;

  if v_cash_account_id is null then
    insert into accounts (tenant_id, code, name, type, category, is_active)
    values (p_tenant_id, '1101', 'Caja', 'asset', 'currentAsset', true)
    returning id into v_cash_account_id;
  end if;

  select id into v_bank_account_id
  from accounts where tenant_id = p_tenant_id and code = '1110' limit 1;

  if v_bank_account_id is null then
    insert into accounts (tenant_id, code, name, type, category, is_active)
    values (p_tenant_id, '1110', 'Banco', 'asset', 'currentAsset', true)
    returning id into v_bank_account_id;
  end if;

  v_count := 0;
  
  if not exists (select 1 from payment_methods where tenant_id = p_tenant_id and code = 'cash') then
    insert into payment_methods (tenant_id, code, name, account_id, requires_reference, default_tax_treatment, icon, sort_order, is_active)
    values (p_tenant_id, 'cash', 'Efectivo', v_cash_account_id, false, 'no_tax', 'cash', 1, true);
    v_count := v_count + 1;
  end if;

  if not exists (select 1 from payment_methods where tenant_id = p_tenant_id and code = 'transfer') then
    insert into payment_methods (tenant_id, code, name, account_id, requires_reference, default_tax_treatment, icon, sort_order, is_active)
    values (p_tenant_id, 'transfer', 'Transferencia', v_bank_account_id, true, 'no_tax', 'bank', 2, true);
    v_count := v_count + 1;
  end if;

  if not exists (select 1 from payment_methods where tenant_id = p_tenant_id and code = 'check') then
    insert into payment_methods (tenant_id, code, name, account_id, requires_reference, default_tax_treatment, icon, sort_order, is_active)
    values (p_tenant_id, 'check', 'Cheque', v_bank_account_id, true, 'no_tax', 'receipt', 3, true);
    v_count := v_count + 1;
  end if;

  if not exists (select 1 from payment_methods where tenant_id = p_tenant_id and code = 'card') then
    insert into payment_methods (tenant_id, code, name, account_id, requires_reference, default_tax_treatment, icon, sort_order, is_active)
    values (p_tenant_id, 'card', 'Tarjeta de Crédito/Débito', v_bank_account_id, false, 'tax_included', 'credit_card', 4, true);
    v_count := v_count + 1;
  end if;

  -- NEW: MercadoPago with IVA
  if not exists (select 1 from payment_methods where tenant_id = p_tenant_id and code = 'mercadopago') then
    insert into payment_methods (tenant_id, code, name, account_id, requires_reference, default_tax_treatment, icon, sort_order, is_active)
    values (p_tenant_id, 'mercadopago', 'MercadoPago', v_bank_account_id, true, 'tax_included', 'payment', 5, true);
    v_count := v_count + 1;
  end if;

  return format('✓ Created %s payment methods for tenant %s', v_count, p_tenant_id);
end;
$function$;

commit;
