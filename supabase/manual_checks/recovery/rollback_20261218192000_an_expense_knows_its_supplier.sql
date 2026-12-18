-- Deshace 20261218192000_an_expense_knows_its_supplier.sql: la cartola vuelve a crear el
-- gasto sólo con el nombre, y un cambio de proveedor vuelve a rehacer el asiento.
--
-- Los gastos que ya quedaron atados siguen atados, con la contraparte en sus asientos:
-- desatar uno es una corrección contable aparte (su asiento y el de su pago juntos).
--
-- Correr con:
--   VINABIKE_DB_WRITE_CONFIRM=production bash scripts/db/query.sh production --write \
--     --file supabase/manual_checks/recovery/rollback_20261218192000_an_expense_knows_its_supplier.sql

begin;

set local lock_timeout = '5s';

do $change$
declare
  v_def text := pg_get_functiondef('public.process_expense_change()'::regprocedure);
  v_was constant text := $a$  elsif TG_OP = 'UPDATE' then
    perform public.recalculate_expense_totals(NEW.id);
$a$;
  v_now constant text := $b$  elsif TG_OP = 'UPDATE' then
    -- Atar el proveedor no toca la contabilidad: el asiento queda como está (R-122).
    if public.expense_only_supplier_attached_internal(OLD, NEW) then
      return NEW;
    end if;
    perform public.recalculate_expense_totals(NEW.id);
$b$;
begin
  if position(v_now in v_def) > 0 then
    execute replace(v_def, v_now, v_was);
  end if;
end;
$change$;

do $trace$
declare
  v_def text := pg_get_functiondef('public.complete_expense_row_trace()'::regprocedure);
  v_was constant text := $a$       and coalesce(
         (v_operation_context->>'trigger_depth')::integer,
         pg_trigger_depth()
       ) <= 1 then
      -- process_expense_change rebuilds$a$;
  v_now constant text := $b$       and coalesce(
         (v_operation_context->>'trigger_depth')::integer,
         pg_trigger_depth()
       ) <= 1
       -- Atar el proveedor deja el asiento como estaba (20261218192000).
       and not public.expense_only_supplier_attached_internal(OLD, NEW) then
      -- process_expense_change rebuilds$b$;
begin
  if position(v_now in v_def) > 0 then
    execute replace(v_def, v_now, v_was);
  end if;
end;
$trace$;

do $statement$
declare
  v_def text := pg_get_functiondef(
    'public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)'::regprocedure);
  v_was_one constant text := $a$      insert into public.expenses (
        id, tenant_id, expense_number, supplier_name, document_type,
        document_number, issue_date, due_date, currency, posting_status,
        payment_status, subtotal, tax_amount, total_amount, amount_paid,
        balance, notes, reference, approval_status, approved_by, approved_at,
        payment_account_id, payment_method_id, created_by
      ) values (
        v_expense_id, v_tenant_id, '',
        nullif(trim(coalesce(v_action->'expense'->>'supplier_name', '')), ''),
$a$;
  v_now_one constant text := $b$      insert into public.expenses (
        id, tenant_id, expense_number, supplier_id, supplier_name, document_type,
        document_number, issue_date, due_date, currency, posting_status,
        payment_status, subtotal, tax_amount, total_amount, amount_paid,
        balance, notes, reference, approval_status, approved_by, approved_at,
        payment_account_id, payment_method_id, created_by
      ) values (
        v_expense_id, v_tenant_id, '',
        -- El proveedor de ese nombre, si es uno solo y no es un trabajador (20261218192000).
        public.expense_supplier_match_internal(v_tenant_id, v_action->'expense'->>'supplier_name', v_account.id),
        nullif(trim(coalesce(v_action->'expense'->>'supplier_name', '')), ''),
$b$;
  v_was_one_end constant text := $a$        v_import.erp_account_id, v_method.id, v_user_id
      );
      insert into public.expense_lines (
$a$;
  v_now_one_end constant text := $b$        v_import.erp_account_id, v_method.id, v_user_id
      );
      insert into public.expense_supplier_links (tenant_id, expense_id, supplier_id, reason, matched_name, created_by)
      select expense.tenant_id, expense.id, expense.supplier_id, 'statement_name', expense.supplier_name, v_user_id
        from public.expenses expense
       where expense.id = v_expense_id and expense.supplier_id is not null;
      insert into public.expense_lines (
$b$;
  v_was_split constant text := $a$          v_expense_id, v_tenant_id, '', v_supplier_id, v_supplier_name,
$a$;
  v_now_split constant text := $b$          v_expense_id, v_tenant_id, '',
          coalesce(v_supplier_id, public.expense_supplier_match_internal(v_tenant_id, v_supplier_name, v_account.id)),
          v_supplier_name,
$b$;
  v_was_split_end constant text := $a$          v_import.erp_account_id, v_split_method_id, v_user_id
        );
        insert into public.expense_lines (
$a$;
  v_now_split_end constant text := $b$          v_import.erp_account_id, v_split_method_id, v_user_id
        );
        if v_supplier_id is null then
          insert into public.expense_supplier_links (tenant_id, expense_id, supplier_id, reason, matched_name, created_by)
          select expense.tenant_id, expense.id, expense.supplier_id, 'statement_name', expense.supplier_name, v_user_id
            from public.expenses expense
           where expense.id = v_expense_id and expense.supplier_id is not null;
        end if;
        insert into public.expense_lines (
$b$;
begin
  execute replace(replace(replace(replace(v_def,
    v_now_one, v_was_one), v_now_one_end, v_was_one_end), v_now_split, v_was_split), v_now_split_end, v_was_split_end);
end;
$statement$;

create or replace function public.expense_accounting_trace_snapshot(p_row jsonb)
returns jsonb
language sql
immutable
set search_path to 'public'
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_row->'id',
    'expense_number', p_row->'expense_number',
    'posting_status', p_row->'posting_status',
    'payment_status', p_row->'payment_status',
    'issue_date', p_row->'issue_date',
    'currency', p_row->'currency',
    'subtotal', p_row->'subtotal',
    'tax_amount', p_row->'tax_amount',
    'total_amount', p_row->'total_amount',
    'amount_paid', p_row->'amount_paid',
    'balance', p_row->'balance',
    'payment_method_id', p_row->'payment_method_id',
    'payment_account_id', p_row->'payment_account_id',
    'posted_at', p_row->'posted_at',
    'paid_at', p_row->'paid_at',
    'created_at', p_row->'created_at',
    'updated_at', p_row->'updated_at'
  ));
$function$;

drop function if exists public.link_existing_expense_suppliers_internal(uuid);
drop function if exists public.link_expense_supplier_internal(uuid, uuid, uuid, text, uuid);
drop function if exists public.expense_only_supplier_attached_internal(public.expenses, public.expenses);
drop function if exists public.expense_supplier_match_internal(uuid, text, uuid);
drop function if exists public.expense_supplier_name_key_internal(text);

notify pgrst, 'reload schema';

commit;
