-- Un gasto sabe de qué proveedor es (2026-12-18, R-122).
--
-- La conciliación de la cartola creaba el gasto con el nombre de la contraparte y sin
-- `supplier_id`, aunque el proveedor existiera: el arriendo de cada mes, la luz, el agua,
-- Google. La ficha del proveedor no los contaba y el buscador tuvo que juntarlos por nombre.
--
-- * Al crear el gasto desde la cartola (un movimiento o una parte de él), se ata al único
--   proveedor del taller cuyo nombre, nombre de fantasía o razón social es ese mismo nombre.
--   La cartola no trae RUT. Un alias no basta: nadie lo confirmó como identidad.
-- * Nunca un trabajador: un sueldo, un bono o un reembolso entra con el nombre de la persona
--   (20260919190000) y algunos trabajadores también tienen ficha de proveedor. Se reconoce
--   por la cuenta de sueldo de un trabajador o por su nombre en la ficha de trabajador.
-- * Atar el proveedor no toca la contabilidad. Antes, cualquier cambio a un gasto
--   contabilizado borraba y rehacía su asiento, con número nuevo. Ahora, si lo único que
--   cambió es el proveedor (de nada a uno), el asiento queda igual y la traza lo acepta;
--   las líneas del asiento del gasto y de sus pagos ganan la contraparte juntas, para que
--   la cuenta por pagar de cada proveedor no quede con una deuda que ya se pagó.
-- * Cada atadura queda anotada con su motivo (`expense_supplier_links`), y la foto de la
--   traza incluye el proveedor de antes y el de después.
-- * Hacia atrás se atan los gastos contabilizados que cumplen lo mismo, uno por sentencia.
--
-- Revisado con GPT antes de construir: el atajo es sólo para el proveedor (las notas y la
-- referencia deciden si un gasto es sueldo), la traza exigía rehacer el asiento, y los
-- trabajadores se excluyen por regla.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218192000_an_expense_knows_its_supplier.sql

begin;

set local lock_timeout = '5s';

-- 1. Cada atadura, con su motivo.
create table if not exists public.expense_supplier_links (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  expense_id uuid not null references public.expenses(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  reason text not null check (reason in ('statement_name', 'existing_name')),
  matched_name text,
  lines_with_counterparty integer not null default 0,
  created_by uuid,
  created_at timestamptz not null default clock_timestamp()
);

create index if not exists expense_supplier_links_expense
  on public.expense_supplier_links (tenant_id, expense_id);

alter table public.expense_supplier_links enable row level security;
revoke all on table public.expense_supplier_links from public, anon, authenticated;

comment on table public.expense_supplier_links is
  'Gastos atados a su proveedor por el nombre de la contraparte, con su motivo (20261218192000).';

-- 2. Cómo se compara un nombre: sin mayúsculas, tildes ni espacios de más.
create or replace function public.expense_supplier_name_key_internal(p_name text)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $function$
  select nullif(pg_catalog.lower(public.unaccent(pg_catalog.regexp_replace(pg_catalog.btrim(coalesce(p_name, '')), '\s+', ' ', 'g'))), '')
$function$;

revoke all on function public.expense_supplier_name_key_internal(text) from public, anon, authenticated, service_role;

-- 3. El proveedor de un nombre: uno solo, y nunca un trabajador.
create or replace function public.expense_supplier_match_internal(p_tenant_id uuid, p_name text, p_account_id uuid default null)
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with wanted as (select public.expense_supplier_name_key_internal(p_name) as name_key)
  select case
    when wanted.name_key is null then null
    -- Un sueldo va a la cuenta de sueldo de un trabajador.
    when p_account_id is not null and exists (
      select 1 from public.employees worker
       where worker.tenant_id = p_tenant_id and worker.salary_account_id = p_account_id) then null
    -- Un trabajador con ficha de proveedor sigue siendo un trabajador.
    when exists (
      select 1 from public.employees worker
       where worker.tenant_id = p_tenant_id
         and wanted.name_key in (
           public.expense_supplier_name_key_internal(
             pg_catalog.split_part(pg_catalog.btrim(worker.first_name), ' ', 1) || ' '
             || pg_catalog.split_part(pg_catalog.btrim(worker.last_name), ' ', 1)),
           public.expense_supplier_name_key_internal(worker.first_name || ' ' || worker.last_name))) then null
    else (
      select case when count(distinct supplier.id) = 1 then (array_agg(distinct supplier.id))[1] end
        from public.suppliers supplier
       where supplier.tenant_id = p_tenant_id
         and wanted.name_key in (
           public.expense_supplier_name_key_internal(supplier.name),
           public.expense_supplier_name_key_internal(supplier.trade_name),
           public.expense_supplier_name_key_internal(supplier.legal_name)))
  end
  from wanted
$function$;

revoke all on function public.expense_supplier_match_internal(uuid, text, uuid) from public, anon, authenticated, service_role;

-- 4. Lo único que cambió es que el gasto contabilizado ganó su proveedor.
create or replace function public.expense_only_supplier_attached_internal(p_old public.expenses, p_new public.expenses)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  select p_old.supplier_id is null and p_new.supplier_id is not null
     and pg_catalog.lower(coalesce(p_old.posting_status, 'draft')) = 'posted'
     and pg_catalog.lower(coalesce(p_new.posting_status, 'draft')) = 'posted'
     and (to_jsonb(p_old) - 'supplier_id' - 'updated_at') = (to_jsonb(p_new) - 'supplier_id' - 'updated_at')
$function$;

revoke all on function public.expense_only_supplier_attached_internal(public.expenses, public.expenses) from public, anon, authenticated, service_role;

-- 5. Atarlo no rehace el asiento...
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
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'process_expense_change no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$change$;

-- ... y la traza no exige uno nuevo.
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
    return;
  end if;
  if position(v_was in v_def) = 0 then
    raise exception 'complete_expense_row_trace no es la que se revisó';
  end if;
  execute replace(v_def, v_was, v_now);
end;
$trace$;

-- 6. La foto de la traza dice el proveedor de antes y el de después.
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
    'supplier_id', p_row->'supplier_id',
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

-- 7. Atar un gasto contabilizado: el gasto, y la contraparte del asiento del gasto y de sus
--    pagos, en una sola operación.
create or replace function public.link_expense_supplier_internal(
  p_tenant_id uuid, p_expense_id uuid, p_supplier_id uuid, p_reason text, p_actor uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_expense public.expenses%rowtype;
  v_party_id uuid;
  v_lines integer := 0;
begin
  select * into v_expense from public.expenses expense
   where expense.id = p_expense_id and expense.tenant_id = p_tenant_id
   for update;
  if not found then
    return jsonb_build_object('linked', false, 'reason', 'not_found');
  end if;
  if v_expense.supplier_id is not null then
    return jsonb_build_object('linked', false, 'reason', 'already_linked');
  end if;
  if pg_catalog.lower(coalesce(v_expense.posting_status, 'draft')) <> 'posted' then
    return jsonb_build_object('linked', false, 'reason', 'not_posted');
  end if;
  select supplier.party_id into v_party_id from public.suppliers supplier
   where supplier.id = p_supplier_id and supplier.tenant_id = p_tenant_id;
  if not found or v_party_id is null then
    return jsonb_build_object('linked', false, 'reason', 'supplier_not_found');
  end if;

  update public.expenses expense set supplier_id = p_supplier_id
   where expense.id = p_expense_id and expense.tenant_id = p_tenant_id;

  -- Las líneas del asiento del gasto y de los de sus pagos ganan la misma contraparte.
  update public.journal_lines line
     set counterparty_party_id = v_party_id, counterparty_context = 'supplier'
   where line.tenant_id = p_tenant_id
     and line.counterparty_party_id is null
     and line.entry_id in (
       select entry.id from public.journal_entries entry
        where entry.tenant_id = p_tenant_id
          and ((entry.source_module = 'expenses'
                and (entry.source_document_id = p_expense_id or entry.source_reference = v_expense.expense_number))
            or (entry.source_module = 'expense_payments'
                and (entry.source_document_id in (select payment.id from public.expense_payments payment
                                                    where payment.tenant_id = p_tenant_id and payment.expense_id = p_expense_id)
                     or entry.source_reference in (select payment.id::text from public.expense_payments payment
                                                     where payment.tenant_id = p_tenant_id and payment.expense_id = p_expense_id)))));
  get diagnostics v_lines = row_count;

  insert into public.expense_supplier_links (tenant_id, expense_id, supplier_id, reason, matched_name, lines_with_counterparty, created_by)
  values (p_tenant_id, p_expense_id, p_supplier_id, p_reason, v_expense.supplier_name, v_lines, p_actor);

  return jsonb_build_object('linked', true, 'lines', v_lines);
end;
$function$;

revoke all on function public.link_expense_supplier_internal(uuid, uuid, uuid, text, uuid) from public, anon, authenticated, service_role;

-- 8. La cartola ata desde ahora, al crear el gasto de un movimiento o de una parte, y anota
--    por qué. Una parte con proveedor elegido a mano queda como estaba.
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
  if position(v_now_one in v_def) > 0 and position(v_now_split in v_def) > 0 then
    return;
  end if;
  if position(v_was_one in v_def) = 0 or position(v_was_one_end in v_def) = 0
     or position(v_was_split in v_def) = 0 or position(v_was_split_end in v_def) = 0 then
    raise exception 'apply_bank_reconciliation_actions_without_terminal_settlements no es la que se revisó';
  end if;
  execute replace(replace(replace(replace(v_def,
    v_was_one, v_now_one), v_was_one_end, v_now_one_end), v_was_split, v_now_split), v_was_split_end, v_now_split_end);
end;
$statement$;

-- 9. Hacia atrás: los gastos contabilizados que cumplen lo mismo, uno por sentencia.
create or replace function public.link_existing_expense_suppliers_internal(p_tenant_id uuid default null)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_row record;
  v_linked integer := 0;
begin
  for v_row in
    select expense.tenant_id, expense.id,
           public.expense_supplier_match_internal(
             expense.tenant_id, expense.supplier_name,
             (select line.account_id from public.expense_lines line
               where line.expense_id = expense.id order by line.line_index limit 1)) as supplier_id
      from public.expenses expense
     where (p_tenant_id is null or expense.tenant_id = p_tenant_id)
       and expense.supplier_id is null
       and nullif(btrim(expense.supplier_name), '') is not null
       and pg_catalog.lower(coalesce(expense.posting_status, 'draft')) = 'posted'
       -- Lo que salió de una liquidación de sueldos es de un trabajador.
       and not exists (select 1 from public.payroll_voucher_lines payroll where payroll.expense_id = expense.id)
       and not exists (select 1 from public.expense_lines line
                        join public.employees worker on worker.tenant_id = expense.tenant_id
                                                    and worker.salary_account_id = line.account_id
                        where line.expense_id = expense.id)
     order by expense.tenant_id, expense.issue_date, expense.id
  loop
    if v_row.supplier_id is not null
       and (public.link_expense_supplier_internal(v_row.tenant_id, v_row.id, v_row.supplier_id, 'existing_name', null)->>'linked')::boolean then
      v_linked := v_linked + 1;
    end if;
  end loop;
  return v_linked;
end;
$function$;

revoke all on function public.link_existing_expense_suppliers_internal(uuid) from public, anon, authenticated, service_role;

select public.link_existing_expense_suppliers_internal();

notify pgrst, 'reload schema';

commit;
