-- Un gasto que pagó un movimiento del banco se corrige como cualquiera, y al eliminarlo su movimiento vuelve como
-- pregunta (R-269).
--
-- La conciliación crea el gasto con su pago aparte, y `save_expense_aggregate` rechazaba todo gasto con pago aparte: se
-- llenaba el formulario y al guardar salía un error en inglés. Medido el 29-12-2026: 85 gastos (74 de un movimiento y 11
-- de uno dividido), 49 sin la ficha de su proveedor y ninguno con factura ni IVA anotado. Otros 15, anotados a mano y
-- calzados después con la cartola, se podían corregir enteros: cambiarles el monto los dejaba distintos del banco sin
-- que nadie lo notara. Y eliminar cualquiera de los 100 dejaba su movimiento calzado con nada.
--
-- 1. Guardar: se corrige qué fue, el proveedor, la categoría y el documento. El monto, el medio y el día son del
--    movimiento: si llegan cambiados se rechazan con esa razón. El asiento del gasto se reemplaza como en todos y el
--    anterior queda archivado; el de su pago no se toca, salvo la contraparte, que sigue al proveedor.
-- 2. Eliminar: `remove_expense_v1`, una sola escritura para cualquier gasto. El que nació del banco queda anulado con sus
--    reversos y su movimiento vuelve como pregunta; el que sólo estaba calzado se elimina y suelta el movimiento.
-- 3. Un movimiento dividido se deshace entero, también desde Conciliación: sus partes suman el movimiento.
-- 4. Un calce no queda apuntando a un pago que se borró, lo borre quien lo borre: «Revertir pago» en una nómina antigua
--    también lo dejaba así. Lo cuida un disparador.
-- 5. Lo que alguien corrige es lo que se propone el mes siguiente: antes enseñaba la cuenta con que nació.
-- 6. Quién y cuándo: el gasto entra a la historia (`change_history_v1`, tipo expense).
--
-- `expense_bank_v1` le dice a la ficha de qué movimiento salió, qué más pagó y qué se puede hacer.
--
-- Interruptor: `company_settings.expense_from_bank_mode` en `off` deja todo como antes. Sin fila, encendido.
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «An expense the bank created is corrected».
-- Prueba: supabase/tests/an_expense_from_the_bank_is_corrected.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231192000_an_expense_from_the_bank_is_corrected.sql

begin;

set local lock_timeout = '3s';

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

-- ───────────── De qué movimiento salió ─────────────

create or replace function public.expense_from_bank_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select not exists (
    select 1 from public.company_settings s
     where s.tenant_id = p_tenant_id and s.key = 'expense_from_bank_mode' and s.value = 'off')
$$;

-- `born`: lo creó la conciliación. `linked`: alguien lo anotó y la cartola lo calzó después.
create or replace function public.expense_bank_row_internal(p_tenant_id uuid, p_expense_id uuid)
returns table (row_id uuid, allocation_id uuid, payment_id uuid, origin text)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select a.row_id, a.id, case when a.target_kind = 'expense_payment' then a.target_id end,
         case when d.action_kind in ('create_expense', 'split') then 'born' else 'linked' end
    from public.bank_reconciliation_allocations a
    join public.bank_reconciliation_row_decisions d on d.tenant_id = a.tenant_id and d.row_id = a.row_id
   where a.tenant_id = p_tenant_id
     and ((a.target_kind = 'expense' and a.target_id = p_expense_id)
       or (a.target_kind = 'expense_payment' and a.target_id in (
             select p.id from public.expense_payments p where p.tenant_id = p_tenant_id and p.expense_id = p_expense_id)))
   order by a.created_at, a.id
$$;

create or replace function public.expense_is_payroll_internal(p_tenant_id uuid, p_expense_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select exists (select 1 from public.payroll_voucher_lines l where l.tenant_id = p_tenant_id and l.expense_id = p_expense_id)
      or exists (select 1 from public.payroll_payment_workspace_legs g
                  where g.tenant_id = p_tenant_id and g.result_expense_id = p_expense_id)
$$;

-- La plata de un gasto está fija si la tiene su pago aparte o si la cartola ya lo calzó.
create or replace function public.expense_money_is_fixed_internal(p_tenant_id uuid, p_expense_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_on boolean := public.expense_from_bank_on_internal(p_tenant_id);
begin
  if exists (select 1 from public.expense_payments p where p.tenant_id = p_tenant_id and p.expense_id = p_expense_id) then
    if not v_on then
      raise exception 'Expenses with explicit payments require the advanced payment workflow' using errcode = 'check_violation';
    end if;
    if public.expense_is_payroll_internal(p_tenant_id, p_expense_id) then
      raise exception 'Un sueldo se corrige en su nómina' using errcode = 'check_violation', hint = 'expense_of_payroll';
    end if;
    return true;
  end if;
  return v_on and exists (select 1 from public.expense_bank_row_internal(p_tenant_id, p_expense_id));
end;
$$;

-- El asiento de un pago lleva la contraparte de su gasto. La pone `derive_journal_line_counterparty` al vaciarla: el
-- proveedor de ahora, o nadie.
create or replace function public.expense_payments_follow_supplier_internal(p_tenant_id uuid, p_expense_id uuid)
returns void
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  update public.journal_lines line
     set counterparty_party_id = null, counterparty_context = null
    from public.journal_entries entry
    join public.expense_payments payment on payment.tenant_id = entry.tenant_id and payment.id = entry.source_document_id
    join public.expenses expense on expense.tenant_id = payment.tenant_id and expense.id = payment.expense_id
    left join public.suppliers supplier on supplier.tenant_id = expense.tenant_id and supplier.id = expense.supplier_id
   where entry.tenant_id = p_tenant_id and entry.source_module = 'expense_payments' and expense.id = p_expense_id
     and line.tenant_id = entry.tenant_id and line.entry_id = entry.id
     and line.counterparty_party_id is distinct from supplier.party_id
$$;

-- ───────────── 1. Guardar ─────────────

select pg_temp.patch_function('public.save_expense_aggregate_internal(text,uuid,timestamptz,jsonb)', jsonb_build_array(
  jsonb_build_array($a$  v_reference text;
  v_result jsonb;
begin$a$, $b$  v_reference text;
  v_result jsonb;
  v_money_is_fixed boolean;
begin$b$),
  jsonb_build_array($a$  select *
  into v_before
  from public.expenses expense
  where expense.id = p_expense_id
    and expense.tenant_id = v_tenant_id
  for update;$a$, $b$  -- La plata de un gasto y su calce con la cartola no cambian a la vez. El candado del banco va antes que el del gasto,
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
  for update;$b$),
  jsonb_build_array($a$  if exists (
    select 1
    from public.expense_payments payment
    where payment.expense_id = v_before.id
      and payment.tenant_id = v_before.tenant_id
  ) then
    raise exception 'Expenses with explicit payments require the advanced payment workflow'
      using errcode = 'check_violation';
  end if;
$a$, $b$  v_money_is_fixed := public.expense_money_is_fixed_internal(v_tenant_id, v_before.id);
$b$),
  jsonb_build_array($a$    v_net := v_total;
    v_tax := 0;
    v_tax_rate := 0;
  end if;
$a$, $b$    v_net := v_total;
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
$b$),
  jsonb_build_array($a$  v_payment_method_id := coalesce(
    nullif(p_payload->>'payment_method_id', '')::uuid,
    v_before.payment_method_id
  );
  select method.account_id$a$, $b$  if v_money_is_fixed then
    -- El de su pago, aunque ya no se ofrezca.
    v_payment_method_id := v_before.payment_method_id;
    v_payment_account_id := v_before.payment_account_id;
  else
  v_payment_method_id := coalesce(
    nullif(p_payload->>'payment_method_id', '')::uuid,
    v_before.payment_method_id
  );
  select method.account_id$b$),
  jsonb_build_array($a$    raise exception 'Payment account does not match the selected payment method'
      using errcode = 'integrity_constraint_violation';
  end if;
$a$, $b$    raise exception 'Payment account does not match the selected payment method'
      using errcode = 'integrity_constraint_violation';
  end if;
  end if;
$b$),
  jsonb_build_array($a$  v_supplier_name := nullif(btrim(p_payload->>'supplier_name'), '');$a$,
  $b$  if v_money_is_fixed then
    v_issue_date := v_before.issue_date;
  end if;
  v_supplier_name := nullif(btrim(p_payload->>'supplier_name'), '');$b$),
  jsonb_build_array($a$  select * into v_saved
  from public.expenses expense
  where expense.id = v_before.id;
$a$, $b$  if v_money_is_fixed and v_supplier_id is distinct from v_before.supplier_id then
    perform public.expense_payments_follow_supplier_internal(v_tenant_id, v_before.id);
  end if;

  select * into v_saved
  from public.expenses expense
  where expense.id = v_before.id;
$b$)));

-- ───────────── 2. Deshacer un movimiento, también el dividido ─────────────

-- Un movimiento dividido anula varios gastos. Y quién lo deshizo se firma como todo.
alter table public.bank_reconciliation_undos
  add column if not exists expense_ids uuid[] not null default '{}',
  add column if not exists change_actor jsonb;
comment on column public.bank_reconciliation_undos.expense_ids is 'Los gastos que este deshacer anuló: uno, o las partes de un movimiento dividido.';
comment on column public.bank_reconciliation_undos.change_actor is
  'Quién hizo este cambio: lo pone la base (sign_change), nadie más. Vacío: es de antes, o no se sabe.';
drop trigger if exists zz_sign_change on public.bank_reconciliation_undos;
create trigger zz_sign_change before insert on public.bank_reconciliation_undos
  for each row execute function public.sign_change();

create or replace function public.bank_reconciliation_can_undo_internal(p_decision public.bank_reconciliation_row_decisions)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce(
    p_decision.disposition = 'reconciled'
    and (p_decision.action_kind in ('associate_existing', 'post_journal', 'create_expense')
      or (p_decision.action_kind = 'split' and public.expense_from_bank_on_internal(p_decision.tenant_id)))
    and not (p_decision.action_snapshot ? 'payroll_payment')
    and (p_decision.action_kind not in ('create_expense', 'split') or not exists (
      select 1
        from public.bank_reconciliation_allocations a
        join public.expense_payments p on p.tenant_id = a.tenant_id and p.id = a.target_id
       where a.tenant_id = p_decision.tenant_id and a.row_id = p_decision.row_id and a.target_kind = 'expense_payment'
         and public.expense_is_payroll_internal(p_decision.tenant_id, p.expense_id))), false)
$$;

-- El reverso del asiento de un gasto que creó la conciliación, y el de su pago.
create or replace function public.bank_reverse_expense_internal(
  p_tenant_id uuid, p_expense_id uuid, p_payment_id uuid, p_amount numeric, p_account_id uuid, p_reason text)
returns jsonb
language plpgsql
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_accrual uuid;
  v_payment uuid;
begin
  -- Sólo lo que la propia conciliación creó. Si otro pago se agregó después, no anularlo de paso.
  perform 1 from public.expenses e
   where e.tenant_id = p_tenant_id and e.id = p_expense_id and e.posting_status = 'posted' for update;
  if not found then
    raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
  end if;
  perform 1 from public.expense_payments p
   where p.tenant_id = p_tenant_id and p.expense_id = p_expense_id order by p.id for update;
  if not exists (
       select 1 from public.expense_payments p
        where p.tenant_id = p_tenant_id and p.expense_id = p_expense_id and p.id = p_payment_id
          and p.amount = p_amount and p.payment_account_id = p_account_id)
     or exists (
       select 1 from public.expense_payments p
        where p.tenant_id = p_tenant_id and p.expense_id = p_expense_id and p.id <> p_payment_id) then
    raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
  end if;
  select j.id into strict v_accrual from public.journal_entries j
   where j.tenant_id = p_tenant_id and j.source_module = 'expenses'
     and j.source_document_id = p_expense_id and j.reversal_of_id is null;
  select j.id into strict v_payment from public.journal_entries j
   where j.tenant_id = p_tenant_id and j.source_module = 'expense_payments'
     and (j.source_document_id = p_payment_id or j.source_reference = p_payment_id::text)
     and j.reversal_of_id is null;
  return jsonb_build_array(
    public.bank_reverse_journal_internal(p_tenant_id, v_payment, 'expense_payments', p_reason),
    public.bank_reverse_journal_internal(p_tenant_id, v_accrual, 'expenses', p_reason));
end;
$$;

-- Lo que hacía `undo_bank_reconciliation_v1`, para quien ya comprobó el permiso. `p_target_leaves`: el pago calzado se
-- está borrando en su propio módulo (Nómina, Gastos), así que un sueldo también suelta su movimiento.
create or replace function public.bank_undo_row_internal(
  p_tenant_id uuid, p_actor uuid, p_row_id uuid, p_reason text, p_operation_key text, p_target_leaves boolean default false)
returns jsonb
language plpgsql
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  previous public.bank_reconciliation_undos%rowtype;
  movement public.bank_statement_rows%rowtype;
  imported public.bank_statement_imports%rowtype;
  decision public.bank_reconciliation_row_decisions%rowtype;
  actor uuid := p_actor;
  part record;
  handled numeric := 0;
  expense_ids uuid[] := '{}';
  one_expense uuid;
  journal_id uuid;
  terminal_entry_id uuid;
  reversals_json jsonb := '[]';
  links jsonb;
  new_status text;
  result jsonb;
  undo_id uuid := gen_random_uuid();
begin
  perform public.bank_lock_internal(p_tenant_id);
  select * into previous from public.bank_reconciliation_undos u
   where u.tenant_id = p_tenant_id and u.operation_key = p_operation_key;
  if found then
    if previous.row_id <> p_row_id or previous.reason <> p_reason or previous.created_by <> actor then
      raise exception using errcode = 'P0001', message = 'bank_reconciliation_idempotency_conflict';
    end if;
    return previous.receipt || '{"replayed":true}'::jsonb;
  end if;

  select * into movement from public.bank_statement_rows r where r.tenant_id = p_tenant_id and r.id = p_row_id;
  if not found then
    raise exception using errcode = '42501', message = 'bank_undo_row_not_accessible';
  end if;
  select * into strict imported from public.bank_statement_imports i
   where i.tenant_id = p_tenant_id and i.id = movement.import_id for update;
  select * into decision from public.bank_reconciliation_row_decisions d
   where d.tenant_id = p_tenant_id and d.import_id = imported.id and d.row_id = movement.id for update;
  if not found or decision.disposition = 'pending' then
    select * into previous from public.bank_reconciliation_undos u
     where u.tenant_id = p_tenant_id and u.row_id = p_row_id order by u.created_at desc limit 1;
    if found then return previous.receipt || '{"replayed":true}'::jsonb; end if;
    raise exception using errcode = '55000', message = 'bank_undo_not_decided';
  end if;
  if not public.bank_reconciliation_can_undo_internal(decision)
     and not (p_target_leaves and decision.action_kind = 'associate_existing' and decision.disposition = 'reconciled') then
    if decision.action_kind = 'split' then
      raise exception using errcode = '55000', message = 'bank_undo_split';
    elsif decision.action_kind = 'dismiss' or decision.disposition = 'ignored' then
      raise exception using errcode = '55000', message = 'bank_undo_dismissed';
    elsif decision.action_snapshot ? 'payroll_payment' or decision.action_kind in ('pay_payroll','create_expense') then
      raise exception using errcode = '55000', message = 'bank_undo_payroll';
    end if;
    raise exception using errcode = '55000', message = 'bank_undo_not_supported';
  end if;
  -- Un arreglo hecho por SQL no trae persona: queda a nombre de quien decidió la fila.
  actor := coalesce(actor, decision.decided_by, imported.created_by);

  select coalesce(jsonb_agg(to_jsonb(a) order by a.id),'[]'::jsonb) into links
    from public.bank_reconciliation_allocations a
   where a.tenant_id = p_tenant_id and a.import_id = imported.id and a.row_id = p_row_id;
  if decision.action_kind in ('create_expense', 'split') then
    for part in
      select p.expense_id, p.id as payment_id, a.bank_amount
        from public.bank_reconciliation_allocations a
        left join public.expense_payments p on p.tenant_id = a.tenant_id and p.id = a.target_id
       where a.tenant_id = p_tenant_id and a.row_id = p_row_id and a.target_kind = 'expense_payment'
       order by a.created_at, a.id
    loop
      reversals_json := reversals_json || public.bank_reverse_expense_internal(
        p_tenant_id, part.expense_id, part.payment_id, part.bank_amount, imported.erp_account_id, p_reason);
      expense_ids := expense_ids || part.expense_id;
      handled := handled + part.bank_amount;
    end loop;
    if decision.action_kind = 'create_expense' then
      if handled <> movement.amount or decision.generated_target_kind is distinct from 'expense'
         or expense_ids is distinct from array[decision.generated_target_id] then
        raise exception using errcode = '55000', message = 'bank_undo_expense_changed';
      end if;
    else
      journal_id := (decision.action_snapshot->>'journal_entry_id')::uuid;
      if journal_id is not null then
        reversals_json := reversals_json || jsonb_build_array(public.bank_reverse_journal_internal(
          p_tenant_id, journal_id, 'bank_reconciliation', p_reason));
        handled := handled + coalesce((
          select a.bank_amount from public.bank_reconciliation_allocations a
           where a.tenant_id = p_tenant_id and a.row_id = p_row_id
             and a.target_kind = 'journal_entry' and a.target_id = journal_id), 0);
      end if;
      -- Las partes suman el movimiento, o alguna ya no es la que se creó.
      if handled <> movement.amount then
        raise exception using errcode = '55000', message = 'bank_undo_split_changed';
      end if;
    end if;
  elsif decision.action_kind = 'post_journal' or decision.generated_target_kind = 'journal_entry' then
    -- Incluye el asiento por el resto de una asociación. Los pagos vinculados se conservan.
    if not exists (select from public.bank_reconciliation_allocations a
                    where a.tenant_id = p_tenant_id and a.row_id = p_row_id
                      and a.target_kind = 'journal_entry' and a.target_id = decision.generated_target_id) then
      raise exception using errcode = '55000', message = 'bank_undo_journal_changed';
    end if;
    reversals_json := jsonb_build_array(public.bank_reverse_journal_internal(
      p_tenant_id,decision.generated_target_id,'bank_reconciliation',p_reason));
  end if;
  if decision.action_snapshot ? 'terminal_settlement_id' then
    update public.payment_terminal_settlements s set reversed_at = clock_timestamp()
     where s.tenant_id = p_tenant_id and s.bank_statement_row_id = movement.id
       and s.id = (decision.action_snapshot->>'terminal_settlement_id')::uuid
       and s.reversed_at is null
     returning s.journal_entry_id into terminal_entry_id;
    if not found then
      raise exception using errcode = '55000', message = 'bank_undo_terminal_changed';
    end if;
    reversals_json := reversals_json || jsonb_build_array(public.bank_reverse_journal_internal(
      p_tenant_id,terminal_entry_id,'payment_terminal_settlements',p_reason));
  end if;

  new_status := case when exists (
    select from public.bank_reconciliation_row_decisions d
     where d.tenant_id = p_tenant_id and d.import_id = imported.id and d.row_id <> p_row_id
       and d.disposition <> 'pending'
  ) then 'partially_reconciled' else 'review' end;
  result := jsonb_build_object('undo_id',undo_id,'row_id',p_row_id,'import_id',imported.id,
    'revision',imported.revision + 1,'status',new_status,'reversals',reversals_json,
    'expense_id',expense_ids[1],'expense_ids',to_jsonb(expense_ids),'replayed',false);
  insert into public.bank_reconciliation_undos (
    id,tenant_id,account_id,import_id,row_id,fingerprint,decision_id,decision,allocations,
    expense_id,expense_ids,reversals,reason,operation_key,receipt,created_by
  ) values (
    undo_id,p_tenant_id,imported.erp_account_id,imported.id,p_row_id,movement.fingerprint,decision.id,
    to_jsonb(decision),links,expense_ids[1],expense_ids,reversals_json,p_reason,p_operation_key,result,actor
  );
  -- De a uno: cada anulación deja su propio rastro contable.
  foreach one_expense in array expense_ids loop
    update public.expenses e set posting_status = 'void', payment_status = 'void'
     where e.tenant_id = p_tenant_id and e.id = one_expense;
  end loop;
  -- Un flete anulado no es de ninguna compra.
  delete from public.expense_links l where l.tenant_id = p_tenant_id and l.expense_id = any (expense_ids);
  delete from public.bank_reconciliation_allocations a
   where a.tenant_id = p_tenant_id and a.import_id = imported.id and a.row_id = p_row_id;
  update public.bank_reconciliation_row_decisions d
     set disposition = 'pending', action_kind = 'pending', action_snapshot = '{}',
         generated_target_kind = null, generated_target_id = null, note = null,
         automatic = false, evidence = null, close_kind = null, rule_id = null, look_id = null,
         decided_by = actor, decided_at = now()
   where d.tenant_id = p_tenant_id and d.id = decision.id;
  update public.bank_statement_imports i
     set revision = imported.revision + 1, status = new_status, updated_at = now()
   where i.tenant_id = p_tenant_id and i.id = imported.id;
  -- Una decisión antigua del borrador no debe volver a marcarse al retomar.
  update public.bank_reconciliation_sessions s
     set draft = s.draft #- array['rows',imported.file_sha256 || ':' || movement.source_row_id],
         revision = s.revision + 1, updated_by = actor, updated_at = now()
   where s.tenant_id = p_tenant_id and s.id = imported.session_id
     and s.draft->'rows' ? (imported.file_sha256 || ':' || movement.source_row_id);
  delete from public.bank_questions q where q.tenant_id = p_tenant_id and q.row_id = p_row_id;
  perform public.bank_request_look_internal(p_tenant_id,imported.erp_account_id,'undo');
  return result;
end;
$$;

create or replace function public.undo_bank_reconciliation_v1(p_row_id uuid, p_reason text, p_operation_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  tenant uuid := public.user_tenant_id();
  key_text text := nullif(btrim(p_operation_key),'');
  why text := nullif(btrim(p_reason),'');
begin
  if auth.uid() is null or tenant is null or not public.can_manage_tenant_accounting(tenant) then
    raise exception using errcode = '42501', message = 'accounting_access_required';
  end if;
  if p_row_id is null or key_text is null or length(key_text) > 180 or why is null or length(why) > 500 then
    raise exception using errcode = '22023', message = 'bank_undo_invalid';
  end if;
  return public.bank_undo_row_internal(tenant, auth.uid(), p_row_id, why, key_text);
end;
$$;

-- Anular no rehace el asiento: ya tiene su reverso.
select pg_temp.patch_function('public.process_expense_change()', jsonb_build_array(
  jsonb_build_array('u.tenant_id = new.tenant_id and u.expense_id = new.id',
                    'u.tenant_id = new.tenant_id and (u.expense_id = new.id or new.id = any (u.expense_ids))')));
select pg_temp.patch_function('public.complete_expense_row_trace()', jsonb_build_array(
  jsonb_build_array('u.tenant_id = NEW.tenant_id and u.expense_id = NEW.id',
                    'u.tenant_id = NEW.tenant_id and (u.expense_id = NEW.id or NEW.id = any (u.expense_ids))')));

-- ───────────── 3. Un calce no sobrevive a lo que calzaba ─────────────

create or replace function public.bank_row_outlives_its_expense()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_row_id uuid;
  v_action text;
begin
  select a.row_id, d.action_kind into v_row_id, v_action
    from public.bank_reconciliation_allocations a
    join public.bank_reconciliation_row_decisions d on d.tenant_id = a.tenant_id and d.row_id = a.row_id
   where a.tenant_id = old.tenant_id and a.target_kind = tg_argv[0] and a.target_id = old.id;
  if not found or not public.expense_from_bank_on_internal(old.tenant_id)
     -- El taller entero se está borrando.
     or not exists (select 1 from public.tenants t where t.id = old.tenant_id) then
    return old;
  end if;
  if v_action in ('create_expense', 'split') then
    raise exception 'Este gasto salió del banco: se elimina desde su ficha y su movimiento vuelve a quedar por aclarar'
      using errcode = '23503', hint = 'expense_from_bank';
  end if;
  perform public.bank_undo_row_internal(old.tenant_id, auth.uid(), v_row_id, 'Se eliminó lo que lo explicaba',
    'gone:' || tg_argv[0] || ':' || old.id::text, true);
  return old;
end;
$$;

drop trigger if exists trg_z_bank_row_outlives_it on public.expenses;
create trigger trg_z_bank_row_outlives_it before delete on public.expenses
  for each row execute function public.bank_row_outlives_its_expense('expense');
drop trigger if exists trg_z_bank_row_outlives_it on public.expense_payments;
create trigger trg_z_bank_row_outlives_it before delete on public.expense_payments
  for each row execute function public.bank_row_outlives_its_expense('expense_payment');

-- ───────────── 4. Eliminar un gasto ─────────────

create or replace function public.remove_expense_v1(p_expense_id uuid, p_operation_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_key text := nullif(btrim(p_operation_key), '');
  v_status text;
  v_row_id uuid;
  v_origin text;
  v_payment uuid;
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if p_expense_id is null or v_key is null or length(v_key) > 160 then
    raise exception 'expense_removal_invalid' using errcode = '22023';
  end if;
  perform public.require_expense_internal(p_expense_id);
  -- El candado del banco va antes que el del gasto, como en toda conciliación.
  if exists (select 1 from public.expense_bank_row_internal(v_tenant, p_expense_id)) then
    perform public.bank_lock_internal(v_tenant);
  end if;

  select e.posting_status into v_status from public.expenses e
   where e.tenant_id = v_tenant and e.id = p_expense_id for update;
  if not found then
    -- Repetido: la primera vez sí llegó.
    if exists (select 1 from public.inventory_accounting_operations o
                where o.tenant_id = v_tenant and o.document_type = 'expense' and o.document_id = p_expense_id
                  and o.action = 'delete') then
      return '{"outcome": "deleted", "replayed": true}'::jsonb;
    end if;
    raise exception 'Este gasto ya no está' using errcode = 'P0002';
  end if;
  if v_status = 'void' then
    return '{"outcome": "void", "replayed": true}'::jsonb;
  end if;
  if public.expense_is_payroll_internal(v_tenant, p_expense_id) then
    raise exception 'Un sueldo se corrige en su nómina' using errcode = 'check_violation', hint = 'expense_of_payroll';
  end if;

  select b.row_id, b.origin into v_row_id, v_origin
    from public.expense_bank_row_internal(v_tenant, p_expense_id) b limit 1;
  if v_origin = 'born' and public.expense_from_bank_on_internal(v_tenant) then
    -- Pide contabilidad, como «Deshacer» en Conciliación.
    perform public.undo_bank_reconciliation_v1(v_row_id, 'Gasto eliminado', 'expense:' || v_key);
    return jsonb_build_object('outcome', 'void', 'row_id', v_row_id, 'replayed', false);
  end if;

  -- El de siempre, en una sola escritura: antes eran tres, y un corte entremedio dejaba el gasto sin su pago. Si la
  -- cartola lo tenía calzado, el disparador suelta el movimiento.
  delete from public.expense_links l where l.tenant_id = v_tenant and l.expense_id = p_expense_id;
  for v_payment in
    select p.id from public.expense_payments p where p.tenant_id = v_tenant and p.expense_id = p_expense_id order by p.id
  loop
    delete from public.expense_payments p where p.tenant_id = v_tenant and p.id = v_payment;
  end loop;
  delete from public.expenses e where e.tenant_id = v_tenant and e.id = p_expense_id;
  return jsonb_strip_nulls(jsonb_build_object('outcome', 'deleted', 'row_id', v_row_id, 'replayed', false));
end;
$$;

-- ───────────── 5. Lo que la ficha necesita saber ─────────────

create or replace function public.expense_bank_v1(p_expense_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_books boolean;
  v_payroll boolean := public.expense_is_payroll_internal(v_tenant, p_expense_id); -- se corrige en su nómina
  v_link record;
  v_row public.bank_statement_rows%rowtype;
  v_decision public.bank_reconciliation_row_decisions%rowtype;
  v_others jsonb;
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  v_books := coalesce(public.can_manage_tenant_accounting(v_tenant), false);
  -- Quien compra sin llevar la contabilidad sólo pregunta por los que anotó.
  if not exists (select 1 from public.expenses e where e.tenant_id = v_tenant and e.id = p_expense_id
                  and (v_books or e.created_by = auth.uid())) then
    return null;
  end if;
  select * into v_link from public.expense_bank_row_internal(v_tenant, p_expense_id) limit 1;
  if not found then
    return null;
  end if;
  if not public.expense_from_bank_on_internal(v_tenant) then
    return case when v_link.payment_id is not null
                then jsonb_build_object('row_id', v_link.row_id, 'can_correct', false, 'can_remove', false) end;
  end if;
  select * into strict v_row from public.bank_statement_rows r where r.tenant_id = v_tenant and r.id = v_link.row_id;
  select * into strict v_decision from public.bank_reconciliation_row_decisions d
   where d.tenant_id = v_tenant and d.row_id = v_link.row_id;

  if v_books then
    -- Qué más pagó ese movimiento. De un asiento con varias cuentas, cada una por su nombre.
    select jsonb_agg(jsonb_build_object('what', x.what, 'amount', x.amount) order by x.amount desc, x.what) into v_others
      from (
        select coalesce(nullif(btrim(expense.notes), ''), nullif(btrim(expense.supplier_name), ''), expense.expense_number) as what,
               a.bank_amount as amount
          from public.bank_reconciliation_allocations a
          join public.expenses expense on expense.tenant_id = a.tenant_id
           and expense.id = coalesce((select p.expense_id from public.expense_payments p
                                       where p.tenant_id = a.tenant_id and p.id = a.target_id), a.target_id)
         where a.tenant_id = v_tenant and a.row_id = v_row.id and a.id <> v_link.allocation_id
           and a.target_kind in ('expense', 'expense_payment')
        union all
        select coalesce(nullif(btrim(line.description), ''), line.account_name), line.debit_amount + line.credit_amount
          from public.bank_reconciliation_allocations a
          join public.journal_lines line on line.tenant_id = a.tenant_id and line.entry_id = a.target_id
          join public.bank_statement_imports i on i.tenant_id = a.tenant_id and i.id = a.import_id
         where a.tenant_id = v_tenant and a.row_id = v_row.id and a.target_kind = 'journal_entry'
           and line.account_id <> i.erp_account_id
        union all
        select public.bank_reconciliation_target_snapshot(v_tenant, i.erp_account_id, a.target_kind, a.target_id)->>'label', a.bank_amount
          from public.bank_reconciliation_allocations a
          join public.bank_statement_imports i on i.tenant_id = a.tenant_id and i.id = a.import_id
         where a.tenant_id = v_tenant and a.row_id = v_row.id and a.target_kind in ('sales_payment', 'purchase_payment')
      ) x
     where x.what is not null;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'row_id', v_row.id, 'origin', v_link.origin, 'booked_on', v_row.booking_date, 'text', v_row.description,
    'amount', v_row.amount, 'others', v_others, 'can_correct', not v_payroll,
    'can_remove', not v_payroll and (v_link.origin = 'linked' or v_books and public.bank_reconciliation_can_undo_internal(v_decision))));
end;
$$;

-- ───────────── 6. Lo que alguien corrigió es lo que se propone después ─────────────

-- Las partes de un movimiento dividido, como están hoy.
create or replace function public.bank_parts_now_internal(p_tenant_id uuid, p_parts jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select coalesce(jsonb_agg(part.value || coalesce((
           select jsonb_build_object('account_id', line.account_id, 'supplier_id', expense.supplier_id, 'supplier_name', expense.supplier_name)
                  || case when nullif(btrim(line.description), '') is null then '{}'::jsonb
                          else jsonb_build_object('description', btrim(line.description)) end
             from public.expense_payments payment
             join public.expenses expense on expense.tenant_id = payment.tenant_id and expense.id = payment.expense_id
             join public.expense_lines line on line.tenant_id = expense.tenant_id and line.expense_id = expense.id
            where payment.tenant_id = p_tenant_id and payment.id = (part.value->>'expense_payment_id')::uuid
            order by line.line_index, line.id limit 1), '{}'::jsonb) order by part.ordinality), p_parts)
    from jsonb_array_elements(p_parts) with ordinality part(value, ordinality)
$$;

select pg_temp.patch_function('public.bank_candidates_internal(uuid,uuid,uuid,date,date)', jsonb_build_array(
  jsonb_build_array($a$        'account_id', coalesce(
          decision.action_snapshot->>'account_id',$a$, $b$        'account_id', coalesce(
          -- La cuenta en que quedó, si alguien corrigió el gasto.
          case when decision.action_kind = 'create_expense' then (
            select line.account_id::text from public.expense_lines line
             where line.tenant_id = v_tenant_id and line.expense_id = expense.id
             order by line.line_index, line.id limit 1) end,
          decision.action_snapshot->>'account_id',$b$),
  jsonb_build_array($a$        'parts', decision.action_snapshot->'parts',$a$,
                    $b$        'parts', public.bank_parts_now_internal(v_tenant_id, decision.action_snapshot->'parts'),$b$)));

-- ───────────── 7. Quién y cuándo ─────────────

alter table public.record_changes drop constraint if exists record_changes_record_kind_check;
alter table public.record_changes add constraint record_changes_record_kind_check
  check (record_kind in ('job', 'line', 'product', 'setting', 'expense'));

select pg_temp.patch_function('public.record_change()', jsonb_build_array(
  jsonb_build_array($a$  v_record text := case when v_kind = 'setting' then v_row->>'key' else v_row->>'id' end;$a$,
                    $b$  -- El tercer argumento: la columna que dice de qué cosa es la fila (la línea de un gasto).
  v_record text := case when v_kind = 'setting' then v_row->>'key' else v_row->>coalesce(tg_argv[2], 'id') end;$b$),
  jsonb_build_array($a$  if v_kind = 'setting' then
    v_before := v_old->>'value';$a$, $b$  -- Un gasto se arma en varias escrituras: lo de su primer minuto es parte de anotarlo. Un sueldo tiene su historia en
  -- la nómina.
  if v_kind = 'expense' and ((v_row->>'created_at')::timestamptz > now() - interval '1 minute'
                             or public.expense_is_payroll_internal(v_tenant, v_record::uuid)) then
    return null;
  end if;

  if v_kind = 'setting' then
    v_before := v_old->>'value';$b$)));

drop trigger if exists zz_record_change on public.expenses;
create trigger zz_record_change after update on public.expenses for each row
  when (old.supplier_id is distinct from new.supplier_id
     or old.supplier_name is distinct from new.supplier_name
     or old.document_type is distinct from new.document_type
     or old.document_number is distinct from new.document_number
     or old.total_amount is distinct from new.total_amount
     or old.issue_date is distinct from new.issue_date
     or old.payment_method_id is distinct from new.payment_method_id
     or old.notes is distinct from new.notes)
  execute function public.record_change('expense',
    'supplier_id,supplier_name,document_type,document_number,total_amount,issue_date,payment_method_id,notes');
drop trigger if exists zz_record_change on public.expense_lines;
create trigger zz_record_change after update on public.expense_lines for each row
  when (old.account_id is distinct from new.account_id or old.description is distinct from new.description)
  execute function public.record_change('expense', 'account_id,description', 'expense_id');

create or replace function public.change_events_expense_internal(p_tenant_id uuid, p_ids uuid[])
returns table (record_id text, event_id text, at timestamptz, aspect text, what text, before text, after text,
               amount numeric, label text, note text, count integer, raw_actor jsonb, user_id uuid, auto boolean, minor boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select e.id::text, 'expense:' || e.id, e.created_at, 'created',
         case when exists (select 1 from public.expense_bank_row_internal(p_tenant_id, e.id) b where b.origin = 'born')
                or exists (select 1 from public.bank_reconciliation_undos u
                            where u.tenant_id = p_tenant_id and e.id = any (u.expense_ids)) then 'bank' end,
         null, null, null::numeric, null, null, null::integer,
         (select o.change_actor from public.inventory_accounting_operations o
           where o.tenant_id = p_tenant_id and o.document_type = 'expense' and o.document_id = e.id and o.action = 'insert'
           order by o.started_at limit 1),
         e.created_by, false, false
    from public.expenses e
   where e.tenant_id = p_tenant_id and e.id = any (p_ids)
  union all
  select c.record_id, 'change:' || c.id, c.at,
         case c.field when 'account_id' then 'category' when 'supplier_id' then 'supplier' when 'supplier_name' then 'supplier'
                      when 'document_type' then 'document' when 'total_amount' then 'total' when 'issue_date' then 'date'
                      when 'payment_method_id' then 'method' else c.field end, null,
         case c.field when 'account_id' then (select x.name from public.accounts x where x.id::text = c.before and x.tenant_id = p_tenant_id)
                      when 'supplier_id' then (select x.name from public.suppliers x where x.id::text = c.before and x.tenant_id = p_tenant_id)
                      when 'payment_method_id' then (select x.name from public.payment_methods x where x.id::text = c.before and x.tenant_id = p_tenant_id)
                      else c.before end,
         case c.field when 'account_id' then (select x.name from public.accounts x where x.id::text = c.after and x.tenant_id = p_tenant_id)
                      when 'supplier_id' then (select x.name from public.suppliers x where x.id::text = c.after and x.tenant_id = p_tenant_id)
                      when 'payment_method_id' then (select x.name from public.payment_methods x where x.id::text = c.after and x.tenant_id = p_tenant_id)
                      else c.after end,
         null, null, null, null, c.change_actor, null, false, false
    from public.record_changes c
   where c.tenant_id = p_tenant_id and c.record_kind = 'expense' and c.record_id = any (p_ids::text[])
     -- El formulario guarda qué fue en la línea y en la nota, y el proveedor con su ficha y su nombre: es un solo cambio.
     and not (c.field in ('notes', 'supplier_id') and exists (
       select 1 from public.record_changes twin
        where twin.tenant_id = p_tenant_id and twin.record_kind = 'expense' and twin.record_id = c.record_id
          and twin.at = c.at
          and (c.field = 'notes' and twin.field = 'description' and twin.after is not distinct from c.after
            or c.field = 'supplier_id' and twin.field = 'supplier_name')))
  union all
  select x.id::text, 'void:' || u.id, u.created_at, 'status', 'void', null, null, null, null, null, null,
         u.change_actor, u.created_by, false, false
    from public.bank_reconciliation_undos u
   cross join unnest(u.expense_ids) x(id)
   where u.tenant_id = p_tenant_id and x.id = any (p_ids)
$$;

select pg_temp.patch_function('public.change_events_internal(uuid,text,text[])', jsonb_build_array(
  jsonb_build_array($a$    return query select * from public.change_events_product_internal(p_tenant_id, v_ids);$a$,
                    $b$    return query select * from public.change_events_product_internal(p_tenant_id, v_ids);
  elsif p_kind = 'expense' then
    -- Los mismos que la persona ve en su lista: todos con contabilidad; sin ella, los suyos y los fletes de compras.
    return query select x.* from public.change_events_expense_internal(p_tenant_id, (
      select array_agg(e.id) from public.expenses e
       where e.tenant_id = p_tenant_id and e.id = any (v_ids)
         and (p_tenant_id = any (public.rls_accounting_tenant_ids())
           or p_tenant_id = any (public.rls_purchase_tenant_ids())
              and (e.created_by = auth.uid() or e.id = any (public.rls_purchase_expense_ids()))))) x;$b$)));

comment on function public.change_history_v1(text, text, timestamptz, integer) is
  'Quién cambió qué y cuándo: la historia de un trabajo (job), factura de venta (invoice), pedido a proveedor (order), tarea (task), '
  'producto (product), gasto (expense) o ajuste (setting; el id es su clave). Cada cambio trae antes, después, hora y autor: person, '
  'claude (la IA), customer (el cliente), supplier o system (se movió solo; cause dice por quién). Con there, la cuenta es de alguien '
  'que no estaba en el taller: no se sabe quién fue y no se acusa a nadie. Sin actor, no quedó anotado. Se anota desde el 29-12-2026.';

-- ───────────── Permisos ─────────────

revoke all on function public.expense_from_bank_on_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.expense_bank_row_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.expense_is_payroll_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.expense_money_is_fixed_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.expense_payments_follow_supplier_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.bank_reverse_expense_internal(uuid, uuid, uuid, numeric, uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.bank_undo_row_internal(uuid, uuid, uuid, text, text, boolean) from public, anon, authenticated, service_role;
revoke all on function public.bank_row_outlives_its_expense() from public, anon, authenticated, service_role;
revoke all on function public.bank_parts_now_internal(uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.change_events_expense_internal(uuid, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.remove_expense_v1(uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.remove_expense_v1(uuid, text) to authenticated;
revoke all on function public.expense_bank_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.expense_bank_v1(uuid) to authenticated;

comment on function public.remove_expense_v1(uuid, text) is
  'Elimina un gasto en una sola escritura. Si nació de un movimiento del banco queda anulado con sus reversos y el movimiento '
  'vuelve como pregunta (outcome = void); si no, se borra con su pago y su asiento (outcome = deleted). Un sueldo se corrige en Nómina.';
comment on function public.expense_bank_v1(uuid) is
  'De qué movimiento del banco salió un gasto: fecha, monto y texto de la cartola, qué más pagó (others), si lo creó la conciliación '
  '(born) o sólo está calzado (linked), y si se puede corregir y eliminar. Null: no tiene movimiento.';

commit;
