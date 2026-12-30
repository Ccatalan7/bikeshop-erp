-- Vuelta atrás de 20261231192000_an_expense_from_the_bank_is_corrected.sql.
--
-- Antes de esto, apagar basta casi siempre: `company_settings.expense_from_bank_mode` = off.
--
-- Deja las funciones como estaban y saca lo nuevo. Se quedan, porque son evidencia: `bank_reconciliation_undos.expense_ids`
-- y `.change_actor`, lo anotado en `record_changes` con su clase «expense», y los gastos ya corregidos o anulados.
-- Ojo: con un movimiento dividido ya deshecho no se vuelve atrás; el rastro de sus partes se lee por `expense_ids`.
begin;

set local lock_timeout = '3s';

do $$
begin
  if exists (select 1 from public.bank_reconciliation_undos u where cardinality(u.expense_ids) > 1) then
    raise exception 'Hay un movimiento dividido ya deshecho: se apaga con expense_from_bank_mode, no se vuelve atrás';
  end if;
end
$$;

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

drop trigger if exists trg_z_bank_row_outlives_it on public.expenses;
drop trigger if exists trg_z_bank_row_outlives_it on public.expense_payments;
drop trigger if exists zz_record_change on public.expenses;
drop trigger if exists zz_record_change on public.expense_lines;
drop trigger if exists zz_sign_change on public.bank_reconciliation_undos;

select pg_temp.patch_function('public.save_expense_aggregate_internal(text,uuid,timestamptz,jsonb)', jsonb_build_array(
  jsonb_build_array($b$  if v_money_is_fixed and v_supplier_id is distinct from v_before.supplier_id then
    perform public.expense_payments_follow_supplier_internal(v_tenant_id, v_before.id);
  end if;

  select * into v_saved
  from public.expenses expense
  where expense.id = v_before.id;
$b$,
                    $a$  select * into v_saved
  from public.expenses expense
  where expense.id = v_before.id;
$a$),
  jsonb_build_array($b$  if v_money_is_fixed then
    v_issue_date := v_before.issue_date;
  end if;
  v_supplier_name := nullif(btrim(p_payload->>'supplier_name'), '');$b$,
                    $a$  v_supplier_name := nullif(btrim(p_payload->>'supplier_name'), '');$a$),
  jsonb_build_array($b$    raise exception 'Payment account does not match the selected payment method'
      using errcode = 'integrity_constraint_violation';
  end if;
  end if;
$b$,
                    $a$    raise exception 'Payment account does not match the selected payment method'
      using errcode = 'integrity_constraint_violation';
  end if;
$a$),
  jsonb_build_array($b$  if v_money_is_fixed then
    -- El de su pago, aunque ya no se ofrezca.
    v_payment_method_id := v_before.payment_method_id;
    v_payment_account_id := v_before.payment_account_id;
  else
  v_payment_method_id := coalesce(
    nullif(p_payload->>'payment_method_id', '')::uuid,
    v_before.payment_method_id
  );
  select method.account_id$b$,
                    $a$  v_payment_method_id := coalesce(
    nullif(p_payload->>'payment_method_id', '')::uuid,
    v_before.payment_method_id
  );
  select method.account_id$a$),
  jsonb_build_array($b$    v_net := v_total;
    v_tax := 0;
    v_tax_rate := 0;
  end if;

  if v_money_is_fixed then
    -- El monto, el medio y el día son los del movimiento (R-269). Se compara el día y no la hora.
    if v_total is distinct from round(v_before.total_amount, 0)
       or coalesce(nullif(p_payload->>'payment_method_id', '')::uuid, v_before.payment_method_id)
            is distinct from v_before.payment_method_id
       or public.accounting_day_internal(v_tenant_id,
            coalesce(nullif(p_payload->>'issue_date', '')::timestamptz, v_before.issue_date))
            is distinct from public.accounting_day_internal(v_tenant_id, v_before.issue_date) then
      raise exception 'El monto, el medio y la fecha son del movimiento del banco'
        using errcode = 'check_violation', hint = 'expense_money_from_bank';
    end if;
    v_total := v_before.total_amount;
    if v_document_type is not distinct from lower(v_before.document_type) then
      v_net := v_before.subtotal;
      v_tax := v_before.tax_amount;
      v_tax_rate := coalesce((select line.tax_rate from public.expense_lines line where line.id = v_line_id), v_tax_rate);
    elsif v_document_type = 'invoice' then
      v_tax := v_total - v_net;
    else
      v_net := v_total;
    end if;
  end if;
$b$,
                    $a$    v_net := v_total;
    v_tax := 0;
    v_tax_rate := 0;
  end if;
$a$),
  jsonb_build_array($b$  v_money_is_fixed := public.expense_money_is_fixed_internal(v_tenant_id, v_before.id);
$b$,
                    $a$  if exists (
    select 1
    from public.expense_payments payment
    where payment.expense_id = v_before.id
      and payment.tenant_id = v_before.tenant_id
  ) then
    raise exception 'Expenses with explicit payments require the advanced payment workflow'
      using errcode = 'check_violation';
  end if;
$a$),
  jsonb_build_array($b$  -- La plata de un gasto y su calce con la cartola no cambian a la vez. El candado del banco va antes que el del gasto,
  -- como en toda conciliación.
  if exists (
    select 1 from public.expenses expense
     where expense.id = p_expense_id and expense.tenant_id = v_tenant_id
       and (round(expense.total_amount, 0) is distinct from round(nullif(p_payload->>'total_amount', '')::numeric, 0)
         or expense.payment_method_id is distinct from
              coalesce(nullif(p_payload->>'payment_method_id', '')::uuid, expense.payment_method_id)
         or expense.issue_date is distinct from
              coalesce(nullif(p_payload->>'issue_date', '')::timestamptz, expense.issue_date))
  ) then
    perform public.bank_lock_internal(v_tenant_id);
  end if;

  select *
  into v_before
  from public.expenses expense
  where expense.id = p_expense_id
    and expense.tenant_id = v_tenant_id
  for update;$b$,
                    $a$  select *
  into v_before
  from public.expenses expense
  where expense.id = p_expense_id
    and expense.tenant_id = v_tenant_id
  for update;$a$),
  jsonb_build_array($b$  v_reference text;
  v_result jsonb;
  v_money_is_fixed boolean;
begin$b$,
                    $a$  v_reference text;
  v_result jsonb;
begin$a$)));

select pg_temp.patch_function('public.process_expense_change()', jsonb_build_array(
  jsonb_build_array('u.tenant_id = new.tenant_id and (u.expense_id = new.id or new.id = any (u.expense_ids))',
                    'u.tenant_id = new.tenant_id and u.expense_id = new.id')));

select pg_temp.patch_function('public.complete_expense_row_trace()', jsonb_build_array(
  jsonb_build_array('u.tenant_id = NEW.tenant_id and (u.expense_id = NEW.id or NEW.id = any (u.expense_ids))',
                    'u.tenant_id = NEW.tenant_id and u.expense_id = NEW.id')));

select pg_temp.patch_function('public.bank_candidates_internal(uuid,uuid,uuid,date,date)', jsonb_build_array(
  jsonb_build_array($b$        'parts', public.bank_parts_now_internal(v_tenant_id, decision.action_snapshot->'parts'),$b$,
                    $a$        'parts', decision.action_snapshot->'parts',$a$),
  jsonb_build_array($b$        'account_id', coalesce(
          -- La cuenta en que quedó, si alguien corrigió el gasto.
          case when decision.action_kind = 'create_expense' then (
            select line.account_id::text from public.expense_lines line
             where line.tenant_id = v_tenant_id and line.expense_id = expense.id
             order by line.line_index, line.id limit 1) end,
          decision.action_snapshot->>'account_id',$b$,
                    $a$        'account_id', coalesce(
          decision.action_snapshot->>'account_id',$a$)));

select pg_temp.patch_function('public.record_change()', jsonb_build_array(
  jsonb_build_array($b$  -- Un gasto se arma en varias escrituras: lo de su primer minuto es parte de anotarlo. Un sueldo tiene su historia en
  -- la nómina.
  if v_kind = 'expense' and ((v_row->>'created_at')::timestamptz > now() - interval '1 minute'
                             or public.expense_is_payroll_internal(v_tenant, v_record::uuid)) then
    return null;
  end if;

  if v_kind = 'setting' then
    v_before := v_old->>'value';$b$,
                    $a$  if v_kind = 'setting' then
    v_before := v_old->>'value';$a$),
  jsonb_build_array($b$  -- El tercer argumento: la columna que dice de qué cosa es la fila (la línea de un gasto).
  v_record text := case when v_kind = 'setting' then v_row->>'key' else v_row->>coalesce(tg_argv[2], 'id') end;$b$,
                    $a$  v_record text := case when v_kind = 'setting' then v_row->>'key' else v_row->>'id' end;$a$)));

select pg_temp.patch_function('public.change_events_internal(uuid,text,text[])', jsonb_build_array(
  jsonb_build_array($b$    return query select * from public.change_events_product_internal(p_tenant_id, v_ids);
  elsif p_kind = 'expense' then
    -- Los mismos que la persona ve en su lista: todos con contabilidad; sin ella, los suyos y los fletes de compras.
    return query select x.* from public.change_events_expense_internal(p_tenant_id, (
      select array_agg(e.id) from public.expenses e
       where e.tenant_id = p_tenant_id and e.id = any (v_ids)
         and (p_tenant_id = any (public.rls_accounting_tenant_ids())
           or p_tenant_id = any (public.rls_purchase_tenant_ids())
              and (e.created_by = auth.uid() or e.id = any (public.rls_purchase_expense_ids()))))) x;$b$,
                    $a$    return query select * from public.change_events_product_internal(p_tenant_id, v_ids);$a$)));

CREATE OR REPLACE FUNCTION public.bank_reconciliation_can_undo_internal(p_decision bank_reconciliation_row_decisions)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select coalesce(
    p_decision.disposition = 'reconciled'
    and p_decision.action_kind in ('associate_existing','post_journal','create_expense')
    and not (p_decision.action_snapshot ? 'payroll_payment')
    and (p_decision.action_kind <> 'create_expense' or (
      not exists (select from public.payroll_voucher_lines l
                   where l.tenant_id = p_decision.tenant_id and l.expense_id = p_decision.generated_target_id)
      and not exists (select from public.payroll_payment_workspace_legs l
                   where l.tenant_id = p_decision.tenant_id and l.result_expense_id = p_decision.generated_target_id)
    )), false)
$function$;

CREATE OR REPLACE FUNCTION public.undo_bank_reconciliation_v1(p_row_id uuid, p_reason text, p_operation_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  tenant uuid := public.user_tenant_id();
  actor uuid := auth.uid();
  key_text text := nullif(btrim(p_operation_key),'');
  why text := nullif(btrim(p_reason),'');
  previous public.bank_reconciliation_undos%rowtype;
  movement public.bank_statement_rows%rowtype;
  imported public.bank_statement_imports%rowtype;
  decision public.bank_reconciliation_row_decisions%rowtype;
  expense public.expenses%rowtype;
  payment_id uuid;
  accrual_id uuid;
  payment_entry_id uuid;
  terminal_entry_id uuid;
  reversals_json jsonb := '[]';
  links jsonb;
  new_status text;
  result jsonb;
  undo_id uuid := gen_random_uuid();
begin
  if actor is null or tenant is null or not public.can_manage_tenant_accounting(tenant) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if p_row_id is null or key_text is null or length(key_text) > 180 or why is null or length(why) > 500 then
    raise exception using errcode = '22023', message = 'bank_undo_invalid';
  end if;
  perform public.bank_lock_internal(tenant);
  select * into previous from public.bank_reconciliation_undos u
   where u.tenant_id = tenant and u.operation_key = key_text;
  if found then
    if previous.row_id <> p_row_id or previous.reason <> why or previous.created_by <> actor then
      raise exception using errcode = 'P0001', message = 'bank_reconciliation_idempotency_conflict';
    end if;
    return previous.receipt || '{"replayed":true}'::jsonb;
  end if;

  select * into movement from public.bank_statement_rows r where r.tenant_id = tenant and r.id = p_row_id;
  if not found then
    raise exception using errcode = '42501', message = 'bank_undo_row_not_accessible';
  end if;
  select * into strict imported from public.bank_statement_imports i
   where i.tenant_id = tenant and i.id = movement.import_id for update;
  select * into decision from public.bank_reconciliation_row_decisions d
   where d.tenant_id = tenant and d.import_id = imported.id and d.row_id = movement.id for update;
  if not found or decision.disposition = 'pending' then
    select * into previous from public.bank_reconciliation_undos u
     where u.tenant_id = tenant and u.row_id = p_row_id order by u.created_at desc limit 1;
    if found then return previous.receipt || '{"replayed":true}'::jsonb; end if;
    raise exception using errcode = '55000', message = 'bank_undo_not_decided';
  end if;
  if not public.bank_reconciliation_can_undo_internal(decision) then
    if decision.action_kind = 'split' then
      raise exception using errcode = '55000', message = 'bank_undo_split';
    elsif decision.action_kind = 'dismiss' or decision.disposition = 'ignored' then
      raise exception using errcode = '55000', message = 'bank_undo_dismissed';
    elsif decision.action_snapshot ? 'payroll_payment' or decision.action_kind in ('pay_payroll','create_expense') then
      raise exception using errcode = '55000', message = 'bank_undo_payroll';
    end if;
    raise exception using errcode = '55000', message = 'bank_undo_not_supported';
  end if;

  select coalesce(jsonb_agg(to_jsonb(a) order by a.id),'[]'::jsonb) into links
    from public.bank_reconciliation_allocations a
   where a.tenant_id = tenant and a.import_id = imported.id and a.row_id = p_row_id;
  if decision.action_kind = 'create_expense' then
    -- Sólo lo que la propia conciliación creó. Si otro pago se agregó
    -- después, no anularlo de paso.
    select * into expense from public.expenses e
     where e.tenant_id = tenant and e.id = decision.generated_target_id
       and decision.generated_target_kind = 'expense' and e.posting_status = 'posted' for update;
    if not found then
      raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
    end if;
    payment_id := (decision.action_snapshot->>'expense_payment_id')::uuid;
    perform 1 from public.expense_payments p
     where p.tenant_id = tenant and p.expense_id = expense.id order by p.id for update;
    if payment_id is null or not exists (
        select from public.expense_payments p
         where p.tenant_id = tenant and p.expense_id = expense.id and p.id = payment_id
           and p.amount = movement.amount and p.payment_account_id = imported.erp_account_id
      ) or exists (select from public.expense_payments p
                    where p.tenant_id = tenant and p.expense_id = expense.id and p.id <> payment_id)
      or not exists (select from public.bank_reconciliation_allocations a
                      where a.tenant_id = tenant and a.row_id = p_row_id
                        and a.target_kind = 'expense_payment' and a.target_id = payment_id) then
      raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
    end if;
    select j.id into strict accrual_id from public.journal_entries j
     where j.tenant_id = tenant and j.source_module = 'expenses'
       and j.source_document_id = expense.id and j.reversal_of_id is null;
    select j.id into strict payment_entry_id from public.journal_entries j
     where j.tenant_id = tenant and j.source_module = 'expense_payments'
       and (j.source_document_id = payment_id or j.source_reference = payment_id::text)
       and j.reversal_of_id is null;
    reversals_json := jsonb_build_array(
      public.bank_reverse_journal_internal(tenant,payment_entry_id,'expense_payments',why),
      public.bank_reverse_journal_internal(tenant,accrual_id,'expenses',why));
  elsif decision.action_kind = 'post_journal' or decision.generated_target_kind = 'journal_entry' then
    -- Incluye el asiento por el resto de una asociación. Los pagos vinculados se conservan.
    if not exists (select from public.bank_reconciliation_allocations a
                    where a.tenant_id = tenant and a.row_id = p_row_id
                      and a.target_kind = 'journal_entry' and a.target_id = decision.generated_target_id) then
      raise exception using errcode = '55000', message = 'bank_undo_journal_changed';
    end if;
    reversals_json := jsonb_build_array(public.bank_reverse_journal_internal(
      tenant,decision.generated_target_id,'bank_reconciliation',why));
  end if;
  if decision.action_snapshot ? 'terminal_settlement_id' then
    update public.payment_terminal_settlements s set reversed_at = clock_timestamp()
     where s.tenant_id = tenant and s.bank_statement_row_id = movement.id
       and s.id = (decision.action_snapshot->>'terminal_settlement_id')::uuid
       and s.reversed_at is null
     returning s.journal_entry_id into terminal_entry_id;
    if not found then
      raise exception using errcode = '55000', message = 'bank_undo_terminal_changed';
    end if;
    reversals_json := reversals_json || jsonb_build_array(public.bank_reverse_journal_internal(
      tenant,terminal_entry_id,'payment_terminal_settlements',why));
  end if;

  new_status := case when exists (
    select from public.bank_reconciliation_row_decisions d
     where d.tenant_id = tenant and d.import_id = imported.id and d.row_id <> p_row_id
       and d.disposition <> 'pending'
  ) then 'partially_reconciled' else 'review' end;
  result := jsonb_build_object('undo_id',undo_id,'row_id',p_row_id,'import_id',imported.id,
    'revision',imported.revision + 1,'status',new_status,'reversals',reversals_json,
    'expense_id',expense.id,'replayed',false);
  insert into public.bank_reconciliation_undos (
    id,tenant_id,account_id,import_id,row_id,fingerprint,decision_id,decision,allocations,
    expense_id,reversals,reason,operation_key,receipt,created_by
  ) values (
    undo_id,tenant,imported.erp_account_id,imported.id,p_row_id,movement.fingerprint,decision.id,
    to_jsonb(decision),links,expense.id,reversals_json,why,key_text,result,actor
  );
  if expense.id is not null then
    update public.expenses e set posting_status = 'void', payment_status = 'void'
     where e.tenant_id = tenant and e.id = expense.id;
  end if;
  delete from public.bank_reconciliation_allocations a
   where a.tenant_id = tenant and a.import_id = imported.id and a.row_id = p_row_id;
  update public.bank_reconciliation_row_decisions d
     set disposition = 'pending', action_kind = 'pending', action_snapshot = '{}',
         generated_target_kind = null, generated_target_id = null, note = null,
         automatic = false, evidence = null, close_kind = null, rule_id = null, look_id = null,
         decided_by = actor, decided_at = now()
   where d.tenant_id = tenant and d.id = decision.id;
  update public.bank_statement_imports i
     set revision = imported.revision + 1, status = new_status, updated_at = now()
   where i.tenant_id = tenant and i.id = imported.id;
  -- Una decisión antigua del borrador no debe volver a marcarse al retomar.
  update public.bank_reconciliation_sessions s
     set draft = s.draft #- array['rows',imported.file_sha256 || ':' || movement.source_row_id],
         revision = s.revision + 1, updated_by = actor, updated_at = now()
   where s.tenant_id = tenant and s.id = imported.session_id
     and s.draft->'rows' ? (imported.file_sha256 || ':' || movement.source_row_id);
  delete from public.bank_questions q where q.tenant_id = tenant and q.row_id = p_row_id;
  perform public.bank_request_look_internal(tenant,imported.erp_account_id,'undo');
  return result;
end;
$function$;

drop function if exists public.remove_expense_v1(uuid, text);
drop function if exists public.expense_bank_v1(uuid);
drop function if exists public.change_events_expense_internal(uuid, uuid[]);
drop function if exists public.bank_parts_now_internal(uuid, jsonb);
drop function if exists public.bank_row_outlives_its_expense();
drop function if exists public.bank_undo_row_internal(uuid, uuid, uuid, text, text, boolean);
drop function if exists public.bank_reverse_expense_internal(uuid, uuid, uuid, numeric, uuid, text);
drop function if exists public.expense_payments_follow_supplier_internal(uuid, uuid);
drop function if exists public.expense_money_is_fixed_internal(uuid, uuid);
drop function if exists public.expense_is_payroll_internal(uuid, uuid);
drop function if exists public.expense_bank_row_internal(uuid, uuid);
drop function if exists public.expense_from_bank_on_internal(uuid);

comment on function public.change_history_v1(text, text, timestamptz, integer) is
  'Quién cambió qué y cuándo: la historia de un trabajo (job), factura de venta (invoice), pedido a proveedor (order), tarea (task), '
  'producto (product) o ajuste (setting; el id es su clave). Cada cambio trae antes, después, hora y autor: person, claude (la IA), '
  'customer (el cliente), supplier o system (se movió solo; cause dice por quién). Con there, la cuenta es de alguien que no estaba en el '
  'taller: no se sabe quién fue y no se acusa a nadie. Sin actor, no quedó anotado. Se anota desde el 29-12-2026.';

commit;
