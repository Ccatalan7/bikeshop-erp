-- A quien siempre se le anota en la misma cuenta (un transporte, un servicio),
-- también se le propone (2026-12-29): el flete que se escribe a mano partía en
-- «Suministros de Oficina».

begin;

-- La cuenta de los tres últimos gastos de un proveedor, si es la misma en todos
-- y son al menos dos. Un sueldo no es una costumbre de compra.
create or replace function public.expense_supplier_account_internal(
  p_tenant_id uuid, p_supplier_id uuid, p_supplier_name text)
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with last as (
    select (select line.account_id from public.expense_lines line
             where line.expense_id = expense.id and line.tenant_id = p_tenant_id
             order by line.line_index limit 1) as account_id
      from public.expenses expense
     where expense.tenant_id = p_tenant_id and expense.posting_status = 'posted'
       and expense.total_amount > 0
       and expense.issue_date > now() - interval '1 year'
       and ((p_supplier_id is not null and expense.supplier_id = p_supplier_id)
         or public.expense_supplier_name_key_internal(expense.supplier_name)
            = public.expense_supplier_name_key_internal(p_supplier_name))
     order by expense.issue_date desc, expense.created_at desc
     limit 3
  )
  select account.id
    from public.accounts account
   where account.tenant_id = p_tenant_id and account.type = 'expense' and account.is_active
     and account.code not like '6101%'
     and not exists (select 1 from public.employees worker
                      where worker.tenant_id = p_tenant_id and worker.salary_account_id = account.id)
     and account.id = (select case when count(*) > 1 and count(distinct account_id) = 1
                                   then (array_agg(account_id))[1] end from last)
$function$;

revoke all on function public.expense_supplier_account_internal(uuid, uuid, text)
  from public, anon, authenticated;

do $patch$
declare
  v_old text := pg_get_functiondef('public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid)'::regprocedure);
  v_anchor constant text := E'    v_account := public.cash_purchase_account_internal(v_tenant, ''part'');\n  end if;\n';
begin
  if length(v_old) - length(replace(v_old, v_anchor, '')) <> length(v_anchor) then
    raise exception 'Revisar expense_entry_check_v1: el ancla no aparece una vez';
  end if;
  execute replace(v_old, v_anchor,
    E'    v_account := public.cash_purchase_account_internal(v_tenant, ''part'');\n  else\n'
    '    select account.* into v_account from public.accounts account\n'
    '     where account.id = public.expense_supplier_account_internal(v_tenant, p_supplier_id, p_supplier_name);\n'
    '  end if;\n');
end
$patch$;

comment on function public.expense_entry_check_v1(text, uuid, text, numeric, date, text, uuid) is
  'Lo que un gasto en curso dice por sí solo: account_id si nombra un repuesto o se le compró a otro taller (cuenta 5102), o si a ese proveedor siempre se le anota en la misma cuenta; y noted si ese gasto ya está anotado. No guarda nada.';

commit;
