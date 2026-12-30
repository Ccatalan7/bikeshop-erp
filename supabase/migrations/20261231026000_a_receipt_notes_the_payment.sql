-- El comprobante de una transferencia deja el pago anotado.
--
-- El dueño paga en la app del banco y comparte el comprobante. Hasta hoy eso no anotaba nada: el pago quedaba esperando la cartola, y cuando
-- llegaba, el banco preguntaba qué era.
--
--   · `transfer_receipt_sheet_v1`: qué puede ser ese comprobante. Primero, si ya está anotado: por su número, o por un pago igual que alguien
--     escribió. Después, lo que se debe a personas, a proveedores y en cuentas del mes. El calce lo hace la app, con el criterio de nombres del
--     banco (`BankCounterpartyIdentity`).
--   · `transfer_receipt_note_v1`: lo anota por el comando de siempre, según lo que paga, en una sola transacción. No hay asiento nuevo:
--       sueldo → `wages_paid_v1` · anticipo → `register_employee_advance_v3` · proveedor → `supplier_transfer_note_v1` ·
--       cuenta del mes y otro gasto → el gasto de siempre, pagado por transferencia (`post_paid_expense_internal`).
--   · `transfer_receipt_undo_v1`: el deshacer de ese mismo comando.
--
-- Lo que evita un error de plata:
--   · el número de la transacción es único: el mismo comprobante dos veces, o desde dos aparatos, es un solo pago;
--   · se anota lo que se vio: si la semana, la cuenta o el pedido cambió, no se anota nada;
--   · sólo lo que salió de la cuenta de las transferencias y con fecha de hoy o antes: nunca mueve plata;
--   · lo que la cartola ya mostró no se deshace, y un pago deshecho por otro lado deja libre su comprobante.
--
-- De un comprobante quedan el monto, el día, la hora, a quién y el número de la transacción. El RUT y los números de cuenta están sólo en la
-- imagen, que ve quien la subió y quien lleva la contabilidad.
--
-- La cartola imprime el mismo nombre que el comprobante. Con él, el banco reconoce la operación aunque la ficha diga otro.
--
-- Interruptor: `company_settings.transfer_receipt_mode` = `on`, o el id de una persona para que lo pruebe sólo ella. Sin esa fila, no existe para nadie.
-- Usa `wages_people_internal` y `wages_paid_v1` (20261231126000): ésa se aplica antes.
-- Contrato: docs/architecture/transfer-receipt-contract.md. Prueba: supabase/tests/a_receipt_notes_the_payment.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231026000_a_receipt_notes_the_payment.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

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

-- 1. El interruptor y la cuenta de las transferencias ------------------------------------------------------------------------------------

create function public.transfer_receipt_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(setting.value)) in ('on', auth.uid()::text) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'transfer_receipt_mode'), false)
$$;

create function public.transfer_method_internal(p_tenant_id uuid)
returns public.payment_methods
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select method.* from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'transfer' and method.account_id is not null
   order by method.is_active desc, method.sort_order, method.id limit 1
$$;

-- 2. El gasto de siempre, con el medio con que se pagó --------------------------------------------------------------------------------------

do $$
begin
  if md5((select p.prosrc from pg_proc p where p.oid = 'public.post_cash_expense_internal(uuid, uuid, public.accounts, uuid, uuid, text, text, text, text, text, timestamptz, numeric, numeric, text)'::regprocedure))
     <> 'eff9e9f9a616c2295dc35abceda983f1' then
    raise exception 'post_cash_expense_internal cambió desde que se escribió esta migración: pasa ese cambio a post_paid_expense_internal';
  end if;
end;
$$;

-- El camino del formulario: borrador, línea y contabilizado, con su asiento.
create function public.post_paid_expense_internal(
  p_method public.payment_methods, p_actor uuid, p_account public.accounts, p_category_id uuid, p_supplier_id uuid, p_supplier_name text,
  p_supplier_rut text, p_document_type text, p_document_number text, p_reference text, p_at timestamptz, p_total numeric, p_tax_rate numeric,
  p_note text
)
returns public.expenses
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := (p_method).tenant_id;
  v_expense public.expenses%rowtype;
  v_id uuid := gen_random_uuid();
  v_net numeric := round(p_total / (1 + coalesce(p_tax_rate, 0) / 100));
begin
  if (p_method).id is null or (p_method).account_id is null or (p_account).id is null or (p_account).tenant_id is distinct from v_tenant then
    raise exception using errcode = '23514', message = 'paid_expense_account_missing';
  end if;
  insert into public.expenses (
    id, tenant_id, expense_number, category_id, supplier_id, supplier_name, supplier_rut,
    document_type, document_number, issue_date, currency, exchange_rate, posting_status,
    payment_status, subtotal, tax_amount, total_amount, amount_paid, balance, notes, reference,
    approval_status, approved_by, approved_at, payment_account_id, payment_method_id, created_by
  ) values (
    v_id, v_tenant, '', p_category_id, p_supplier_id, p_supplier_name, p_supplier_rut,
    p_document_type, p_document_number, p_at, 'CLP', 1, 'draft', 'paid', 0, 0, 0, 0, 0, p_note, p_reference,
    'approved', p_actor, now(), (p_method).account_id, (p_method).id, p_actor
  );
  insert into public.expense_lines (
    tenant_id, expense_id, line_index, account_id, account_code, account_name, description,
    quantity, unit_price, subtotal, tax_rate, tax_amount, total
  ) values (
    v_tenant, v_id, 0, (p_account).id, (p_account).code, (p_account).name, p_note,
    1, v_net, v_net, coalesce(p_tax_rate, 0), p_total - v_net, p_total
  );
  update public.expenses expense
     set posting_status = 'posted', posted_at = now(), updated_at = now()
   where expense.id = v_id
  returning * into v_expense;
  return v_expense;
end;
$function$;

create or replace function public.post_cash_expense_internal(
  p_tenant_id uuid, p_actor uuid, p_account public.accounts, p_category_id uuid,
  p_supplier_id uuid, p_supplier_name text, p_supplier_rut text,
  p_document_type text, p_document_number text, p_reference text,
  p_at timestamptz, p_total numeric, p_tax_rate numeric, p_note text
)
returns public.expenses
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_method public.payment_methods%rowtype;
begin
  select method.* into v_method
    from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'cash' and method.account_id is not null
   order by method.is_active desc, method.sort_order limit 1;
  if not found then
    raise exception using errcode = '23514', message = 'cash_account_missing';
  end if;
  if (p_account).id is null or (p_account).tenant_id <> p_tenant_id then
    raise exception using errcode = '23514', message = 'cash_expense_account_missing';
  end if;
  return public.post_paid_expense_internal(v_method, p_actor, p_account, p_category_id, p_supplier_id, p_supplier_name, p_supplier_rut,
    p_document_type, p_document_number, p_reference, p_at, p_total, p_tax_rate, p_note);
end;
$function$;

-- 3. El comprobante --------------------------------------------------------------------------------------------------------------------------

create table public.transfer_receipts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  -- El número con que el banco identifica la transacción.
  reference text check (reference ~ '^[A-Za-z0-9][A-Za-z0-9_.:-]{3,79}$'),
  amount numeric(14, 0) not null check (amount between 1 and 99999999),
  paid_on date not null,
  paid_time time,
  -- A quién, como lo escribe el banco.
  payee text not null check (length(payee) between 2 and 120),
  kind text not null check (kind in ('wages', 'advance', 'supplier', 'bill', 'expense', 'linked')),
  detail jsonb not null default '{}' check (jsonb_typeof(detail) = 'object'),
  party_kind text check (party_kind in ('employee', 'supplier', 'payee')),
  party_id uuid,
  party_name text,
  -- La operación como la nombra la cartola, y lo que la deshace.
  target_kind text not null check (target_kind in ('expense_payment', 'expense', 'purchase_payment', 'journal_entry')),
  target_id uuid not null,
  source_id uuid,
  operation_key text not null check (length(operation_key) between 8 and 120),
  file_id uuid references public.app_files (id) on delete set null,
  created_by uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  undone_at timestamptz,
  undone_by uuid
);
create unique index transfer_receipts_operation_key on public.transfer_receipts (tenant_id, operation_key);
create unique index transfer_receipts_one_per_number on public.transfer_receipts (tenant_id, reference) where undone_at is null and reference is not null;
create unique index transfer_receipts_one_per_payment on public.transfer_receipts (tenant_id, target_kind, target_id) where undone_at is null;
create index transfer_receipts_file on public.transfer_receipts (file_id) where file_id is not null;

comment on table public.transfer_receipts is
  'El comprobante de una transferencia y el pago que dejó anotado. Sin RUT ni números de cuenta. Se lee y se escribe sólo por `transfer_receipt_*`.';
-- Trae a quién se le paga un sueldo: nadie la lee directo.
alter table public.transfer_receipts enable row level security;
revoke all on table public.transfer_receipts from public, anon, authenticated;
grant select on table public.transfer_receipts to service_role;
select pg_temp.patch_function('public.workshop_backup_policy_internal()', jsonb_build_array(
  jsonb_build_array($a$'bill_settlements', 'supplier_advances'$a$, $b$'bill_settlements', 'supplier_advances', 'transfer_receipts'$b$)));

-- Uno cuyo pago se borró o se revirtió por otro lado ya no vale.
create function public.transfer_receipt_lives_internal(p_receipt public.transfer_receipts)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select (p_receipt).undone_at is null
         and public.bank_target_live_internal((p_receipt).tenant_id, (p_receipt).target_kind, (p_receipt).target_id)
$$;

create function public.transfer_receipt_json_internal(p_receipt public.transfer_receipts)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_receipt).id, 'amount', (p_receipt).amount::bigint, 'on', (p_receipt).paid_on, 'time', to_char((p_receipt).paid_time, 'HH24:MI'),
    'payee', (p_receipt).payee, 'kind', (p_receipt).kind, 'detail', nullif((p_receipt).detail, '{}'), 'source', (p_receipt).source_id,
    'party', case when (p_receipt).party_kind is not null then jsonb_build_object(
      'kind', (p_receipt).party_kind, 'id', (p_receipt).party_id, 'name', (p_receipt).party_name) end,
    'target', jsonb_build_object('kind', (p_receipt).target_kind, 'id', (p_receipt).target_id),
    'file', (p_receipt).file_id, 'at', (p_receipt).created_at,
    'by', (select nullif(split_part(btrim(coalesce(employee.first_name, '')), ' ', 1), '')
             from public.user_profiles profile join public.employees employee on employee.id = profile.employee_id and employee.tenant_id = profile.tenant_id
            where profile.user_id = (p_receipt).created_by and profile.tenant_id = (p_receipt).tenant_id limit 1),
    'undone', case when not public.transfer_receipt_lives_internal(p_receipt) then true end,
    'bank_on', (select seen.booking_date from public.bank_reconciliation_allocations allocation
                  join public.bank_statement_rows seen on seen.id = allocation.row_id and seen.tenant_id = allocation.tenant_id
                 where allocation.tenant_id = (p_receipt).tenant_id and allocation.target_kind = (p_receipt).target_kind
                   and allocation.target_id = (p_receipt).target_id order by seen.booking_date limit 1),
    -- Por dónde mandárselo: la cuenta de esa persona, o el chat del proveedor.
    'send', case (p_receipt).party_kind
      when 'employee' then (select jsonb_build_object('user', profile.user_id) from public.user_profiles profile
                             where profile.tenant_id = (p_receipt).tenant_id and profile.employee_id = (p_receipt).party_id and profile.is_active limit 1)
      when 'supplier' then (select jsonb_build_object('chat', chat.data->'conversation_id')
                              from (select public.supplier_order_chat_internal((p_receipt).tenant_id, (p_receipt).party_id) as data) chat
                             where chat.data->>'conversation_id' is not null) end))
$function$;

-- 4. Qué puede ser --------------------------------------------------------------------------------------------------------------------------------

-- Para no calcular la cuenta de gasto de todos: sólo de quienes comparten una palabra con lo que dice el comprobante.
create function public.transfer_receipt_same_word_internal(p_payee text, p_names jsonb)
returns boolean
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select exists (
    select 1
      from regexp_split_to_table(public.expense_supplier_name_key_internal(p_payee), '[^a-z0-9]+') said(word)
      join (select regexp_split_to_table(public.expense_supplier_name_key_internal(name.value), '[^a-z0-9]+') as word
              from jsonb_array_elements_text(coalesce(p_names, '[]')) name) known on known.word = said.word
     where length(said.word) >= 4)
$$;

create function public.transfer_receipt_sheet_v1(p_amount numeric, p_on date, p_payee text, p_reference text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_payee text := nullif(btrim(p_payee), '');
  v_reference text := nullif(btrim(p_reference), '');
  v_zone text;
  v_today date;
  v_bank uuid;
  v_from timestamptz;
  v_until timestamptz;
  v_noted public.transfer_receipts%rowtype;
  v_registered jsonb;
  v_weeks jsonb;
  v_supplies jsonb;
  v_bills jsonb;
  v_parties jsonb;
  v_accounts jsonb;
  v_known jsonb;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'transfer_receipt_forbidden';
  end if;
  if not public.transfer_receipt_on_internal(v_tenant) then
    raise exception using errcode = '55000', message = 'transfer_receipt_off';
  end if;
  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_today := (now() at time zone v_zone)::date;
  if p_amount is null or p_amount <> trunc(p_amount) or p_amount not between 1 and 99999999 or v_payee is null
     or p_on is null or p_on not between v_today - 200 and v_today then
    raise exception using errcode = '22023', message = 'transfer_receipt_invalid';
  end if;
  v_bank := (public.transfer_method_internal(v_tenant)).account_id;
  v_from := (p_on - 11)::timestamp at time zone v_zone;
  v_until := (p_on + 12)::timestamp at time zone v_zone;

  select receipt.* into v_noted from public.transfer_receipts receipt
   where receipt.tenant_id = v_tenant and receipt.reference = v_reference and public.transfer_receipt_lives_internal(receipt) limit 1;
  if found then
    return jsonb_build_object('today', v_today, 'noted', public.transfer_receipt_json_internal(v_noted));
  end if;

  -- Un pago igual que ya está en el libro: lo escribió alguien, o lo creó el banco al leer la cartola. Va antes que las deudas, porque con dos
  -- semanas iguales y una anotada a mano la única pendiente sería la equivocada.
  with paid as (
    select 'expense_payment' as kind, payment.id, payment.payment_date as at, payment.expense_id, null::uuid as invoice_id, 'expense' as what, null::text as ref
      from public.expense_payments payment
      left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = payment.tenant_id
     where payment.tenant_id = v_tenant and abs(payment.amount - p_amount) <= 1 and coalesce(payment.payment_account_id, method.account_id) = v_bank
       and payment.payment_date between v_from and v_until
    union all
    select 'expense', expense.id, coalesce(expense.paid_at, expense.issue_date), expense.id, null, 'expense', null
      from public.expenses expense
     where expense.tenant_id = v_tenant and expense.posting_status = 'posted' and expense.payment_status = 'paid' and abs(expense.total_amount - p_amount) <= 1
       and expense.payment_account_id = v_bank
       and coalesce(expense.paid_at, expense.issue_date) between v_from and v_until
       and not exists (select 1 from public.expense_payments payment where payment.tenant_id = v_tenant and payment.expense_id = expense.id and payment.amount > 0)
    union all
    select 'purchase_payment', payment.id, payment.date, null, payment.invoice_id, 'purchase', null
      from public.purchase_payments payment
      join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = payment.tenant_id
     where payment.tenant_id = v_tenant and payment.deleted_at is null and method.account_id = v_bank and abs(payment.amount - p_amount) <= 1
       and payment.date between v_from and v_until
    union all
    select 'journal_entry', advance.journal_entry_id, (advance.paid_on::timestamp + interval '12 hours') at time zone v_zone, null, null, 'supplier', advance.reference
      from public.supplier_advances advance
     where advance.tenant_id = v_tenant and advance.voided_at is null and advance.source = 'bank' and abs(advance.amount - p_amount) <= 1
       and advance.paid_on between p_on - 10 and p_on + 10
    union all
    select 'journal_entry', entry.id, advance.paid_at, null, null, 'advance', null
      from public.employee_advances advance
      join public.journal_entries entry on entry.tenant_id = v_tenant and entry.source_module = 'employee_advances' and entry.source_reference = advance.id::text
     where advance.tenant_id = v_tenant and advance.status <> 'voided' and advance.payment_account_id = v_bank and abs(advance.amount - p_amount) <= 1
       and advance.paid_at between v_from and v_until
  ), told as (
    select paid.*, public.accounting_day_internal(v_tenant, paid.at) as day, public.bank_reconciliation_candidate_identity(v_tenant, paid.kind, paid.id) as who,
           (select receipt from public.transfer_receipts receipt
             where receipt.tenant_id = v_tenant and receipt.target_kind = paid.kind and receipt.target_id = paid.id and receipt.undone_at is null limit 1) as receipt
      from paid
     where public.bank_target_live_internal(v_tenant, paid.kind, paid.id)
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'kind', told.kind, 'id', told.id, 'on', told.day,
           'what', case when week.id is not null then 'wages' else told.what end,
           'from', week.period_start, 'to', week.period_end,
           'ref', coalesce(told.ref, nullif(btrim(invoice.supplier_invoice_number), ''), invoice.invoice_number),
           'label', case when week.id is null and expense.id is not null then coalesce(
              (select account.name from public.expense_lines line join public.accounts account on account.id = line.account_id
                where line.expense_id = expense.id and line.tenant_id = v_tenant order by line.total desc limit 1), nullif(btrim(expense.notes), '')) end,
           'party', case when told.who ? 'counterparty_kind' then jsonb_strip_nulls(jsonb_build_object('kind', told.who->'counterparty_kind', 'id', told.who->'counterparty_id')) end,
           'names', coalesce(told.who->'counterparty_names', '[]') || case when (told.receipt).id is not null then to_jsonb((told.receipt).payee) else '[]' end,
           -- Con otro comprobante, es otra transferencia; con uno sin número, puede ser ésta misma.
           'proof', case when (told.receipt).id is null then null when (told.receipt).reference is null or v_reference is null then 'same' else 'other' end,
           -- El día en que la cartola lo mostró: si es otro, es otra transferencia.
           'seen', (select min(seen.booking_date) from public.bank_reconciliation_allocations allocation
                      join public.bank_statement_rows seen on seen.id = allocation.row_id and seen.tenant_id = v_tenant
                     where allocation.tenant_id = v_tenant and allocation.target_kind = told.kind and allocation.target_id = told.id)))
           order by abs(told.day - p_on), told.id), '[]')
    into v_registered
    from told
    left join public.expenses expense on expense.id = told.expense_id and expense.tenant_id = v_tenant
    left join public.purchase_invoices invoice on invoice.id = told.invoice_id and invoice.tenant_id = v_tenant
    left join lateral (select voucher.id, voucher.period_start, voucher.period_end from public.payroll_voucher_lines line
                         join public.payroll_vouchers voucher on voucher.id = line.voucher_id and voucher.tenant_id = v_tenant
                        where line.tenant_id = v_tenant and line.expense_id = told.expense_id limit 1) week on true
   where told.day between p_on - 10 and p_on + 10;

  -- Los sueldos de semanas que ya habían terminado cuando se transfirió. Lo de antes es un anticipo.
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'voucher', voucher.id, 'version', voucher.reconciliation_version, 'from', voucher.period_start, 'to', voucher.period_end, 'closes', closes.day,
           'line', person.line_id, 'employee', person.employee_id, 'name', person.name, 'due', person.due::bigint,
           'advanced', nullif((person.due - person.to_pay)::bigint, 0), 'to_pay', person.to_pay::bigint))
           order by voucher.period_end desc, person.line_id), '[]')
    into v_weeks
    from public.payroll_vouchers voucher
    cross join lateral (select public.payroll_period_operational_close_date(v_tenant, voucher.period_start, voucher.period_end) as day) closes
    cross join lateral public.wages_people_internal(v_tenant, voucher.id) person
   where voucher.tenant_id = v_tenant and voucher.status in ('draft', 'confirmed', 'partial') and voucher.period_end between p_on - 200 and p_on + 7
     and closes.day <= p_on and person.to_pay > 0;

  -- Lo que un proveedor espera: un pedido, lo que cotizó en su chat, o una compra ya ingresada.
  with asked as (
    select 'order:' || placed.id as key, placed.supplier_id, placed.order_ref as ref, placed.total_amount as total, public.accounting_day_internal(v_tenant, placed.ordered_at) as day
      from public.supplier_orders placed
     where placed.tenant_id = v_tenant and placed.closed_at is null and placed.paid_at is null and placed.total_amount > 0
       and placed.ordered_at > (p_on - 60)::timestamp at time zone v_zone and placed.ordered_at < (p_on + 1)::timestamp at time zone v_zone
       and public.supplier_order_purchase_internal(placed) is null
       and public.supplier_advance_pick_internal(v_tenant, placed.supplier_id, placed.id, placed.total_amount, (placed.ordered_at at time zone v_zone)::date, false) is null
    union all
    select 'quote:' || quote.id, quote.supplier_id, quote.quote_ref, quote.total_amount, public.accounting_day_internal(v_tenant, quote.said_at)
      from public.supplier_quotes_live_internal(v_tenant, null) live
      join public.supplier_quotes quote on quote.id = live.quote_id
     where not live.noted and quote.total_amount > 0
       and not exists (select 1 from public.supplier_orders placed
                        where placed.tenant_id = v_tenant and placed.supplier_id = quote.supplier_id and placed.closed_at is null
                          and placed.ordered_at > quote.said_at - interval '30 days' and abs(placed.total_amount - quote.total_amount) <= 5)
    union all
    select 'purchase:' || invoice.id, invoice.supplier_id, coalesce(nullif(btrim(invoice.supplier_invoice_number), ''), invoice.invoice_number), invoice.balance,
           public.accounting_day_internal(v_tenant, invoice.date)
      from public.purchase_invoices invoice
     where invoice.tenant_id = v_tenant and invoice.supplier_id is not null and invoice.balance > 0 and public.purchase_invoice_is_posted_internal(invoice.status)
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', asked.key, 'supplier', asked.supplier_id, 'ref', nullif(btrim(asked.ref), ''),
           'total', round(asked.total)::bigint, 'on', asked.day, 'owes', owed.amount::bigint, 'dues', owed.ids)) order by asked.day desc, asked.key), '[]')
    into v_supplies
    from asked
    left join lateral (select sum(due.amount) as amount, jsonb_agg(due.id order by due.created_at, due.id) as ids from public.supplier_dues due
                        where due.tenant_id = v_tenant and due.supplier_id = asked.supplier_id and due.kind = 'money' and due.state = 'open'
                          and due.discounted_at is null and due.amount is not null having count(*) > 0) owed on true;

  -- Las cuentas del mes. La que alguien contestó «salió del banco» sigue sin su gasto: éste es.
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', bill.bill_key, 'kind', bill.kind, 'label', bill.label, 'month', bill.month,
           'amount', bill.amount::bigint, 'due_on', bill.due_on, 'account', bill.account_id,
           'supplier', last.supplier_id, 'payee', last.supplier_name, 'last_on', last.day, 'last_amount', round(last.total_amount)::bigint))
           order by abs(bill.due_on - p_on), bill.bill_key), '[]')
    into v_bills
    from public.bills_ahead_all_internal(v_tenant, greatest(p_on, v_today) + 40, now()) bill
    left join lateral (select expense.supplier_id, expense.supplier_name, expense.total_amount, public.accounting_day_internal(v_tenant, expense.issue_date) as day
                         from public.expenses expense
                        where bill.kind = 'monthly' and expense.tenant_id = v_tenant and expense.posting_status <> 'void'
                          and md5(lower(btrim(expense.supplier_name))) = split_part(bill.bill_key, ':', 2)
                        order by expense.issue_date desc limit 1) last on true
   where bill.kind in ('monthly', 'planned') and coalesce(bill.settled_from, 'bank') = 'bank' and bill.due_on between p_on - 40 and p_on + 40;

  -- A quién se le ha pagado alguna vez, con todos los nombres con que puede salir en el banco.
  with people as (
    select 'employee' as kind, employee.id, concat_ws(' ', employee.first_name, employee.last_name) as name,
           public.bank_reconciliation_employee_names(v_tenant, employee.id, '{}') as names, null::boolean as sells
      from public.employees employee
     where employee.tenant_id = v_tenant and (employee.status = 'active' or v_weeks @> jsonb_build_array(jsonb_build_object('employee', employee.id)))
    union all
    select 'supplier', supplier.id, supplier.name,
           public.bank_reconciliation_name_list(array[supplier.name, supplier.legal_name, supplier.trade_name, supplier.owner_name] || coalesce(supplier.aliases, '{}')),
           exists (select 1 from public.purchase_invoices invoice where invoice.tenant_id = v_tenant and invoice.supplier_id = supplier.id and invoice.date > now() - interval '540 days')
             or exists (select 1 from public.supplier_orders placed where placed.tenant_id = v_tenant and placed.supplier_id = supplier.id)
             or exists (select 1 from public.supplier_quotes quote where quote.tenant_id = v_tenant and quote.supplier_id = supplier.id)
      from public.suppliers supplier
     where supplier.tenant_id = v_tenant and supplier.is_active
    union all
    select 'payee', null, (array_agg(btrim(expense.supplier_name) order by expense.issue_date desc, expense.id))[1],
           public.bank_reconciliation_name_list(array_agg(distinct expense.supplier_name)), null
      from public.expenses expense
     where expense.tenant_id = v_tenant and expense.posting_status = 'posted' and expense.supplier_id is null and nullif(btrim(expense.supplier_name), '') is not null
       and expense.issue_date > now() - interval '540 days'
       and not exists (select 1 from public.payroll_voucher_lines line where line.tenant_id = v_tenant and line.expense_id = expense.id)
     group by public.expense_supplier_name_key_internal(expense.supplier_name)
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('kind', people.kind, 'id', people.id, 'name', people.name, 'names', people.names,
           'sells', case when people.sells then true end,
           'account', case when usual.id is not null then jsonb_build_object('id', usual.id, 'name', usual.name) end))
           order by people.kind, people.name, people.id), '[]')
    into v_parties
    from people
    left join lateral (
      select account.id, account.name from public.accounts account
       where people.kind <> 'employee' and account.tenant_id = v_tenant and public.transfer_receipt_same_word_internal(v_payee, people.names)
         and account.id = public.expense_supplier_account_internal(v_tenant, people.id, people.name)) usual on true
   where nullif(btrim(people.name), '') is not null;

  -- En qué se va la plata, lo más usado primero. Un sueldo no se anota como gasto.
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', account.id, 'name', btrim(account.name), 'uses', nullif(used.times, 0)))
           order by used.times desc, account.name, account.id), '[]')
    into v_accounts
    from public.accounts account
    cross join lateral (select count(*) as times from public.expense_lines line join public.expenses expense on expense.id = line.expense_id and expense.tenant_id = v_tenant
                         where line.tenant_id = v_tenant and line.account_id = account.id and expense.posting_status = 'posted' and expense.issue_date > now() - interval '540 days') used
   where account.tenant_id = v_tenant and account.type = 'expense' and account.is_active and account.code not like '6101%'
     and not exists (select 1 from public.employees worker where worker.tenant_id = v_tenant and worker.salary_account_id = account.id);

  -- Lo que alguien ya dijo de este mismo nombre, aunque ninguna ficha lo tenga.
  select jsonb_strip_nulls(jsonb_build_object('kind', receipt.party_kind, 'id', receipt.party_id, 'name', receipt.party_name)) into v_known
    from public.transfer_receipts receipt
   where receipt.tenant_id = v_tenant and receipt.party_kind is not null and receipt.undone_at is null
     and public.expense_supplier_name_key_internal(receipt.payee) = public.expense_supplier_name_key_internal(v_payee)
   order by receipt.created_at desc limit 1;

  return jsonb_strip_nulls(jsonb_build_object('today', v_today, 'registered', v_registered, 'weeks', v_weeks, 'supplies', v_supplies, 'bills', v_bills,
    'parties', v_parties, 'accounts', v_accounts, 'known', v_known));
end;
$function$;

comment on function public.transfer_receipt_sheet_v1(numeric, date, text, text) is
  'Qué puede ser el comprobante de una transferencia: si ya está anotado, y lo que se debe a personas, proveedores y cuentas. Sólo quien lleva la contabilidad.';

-- 5. Anotarlo ------------------------------------------------------------------------------------------------------------------------------------

create function public.transfer_receipt_note_v1(p_operation_key text, p_receipt jsonb, p_pays jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := btrim(coalesce(p_operation_key, ''));
  v_kind text := p_pays->>'kind';
  v_zone text;
  v_today date;
  v_method public.payment_methods%rowtype;
  v_amount numeric;
  v_on date;
  v_time time;
  v_at timestamptz;
  v_payee text := left(btrim(regexp_replace(coalesce(p_receipt->>'payee', ''), '\s+', ' ', 'g')), 120);
  v_reference text := nullif(btrim(p_receipt->>'reference'), '');
  v_old public.transfer_receipts%rowtype;
  v_new public.transfer_receipts%rowtype;
  v_detail jsonb := '{}';
  v_party_kind text;
  v_party uuid;
  v_party_name text;
  v_target_kind text;
  v_target uuid;
  v_source uuid;
  v_said jsonb;
  v_bill record;
  v_last record;
  v_account public.accounts%rowtype;
  v_expense public.expenses%rowtype;
  v_title text;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'transfer_receipt_forbidden';
  end if;
  if not public.transfer_receipt_on_internal(v_tenant) then
    raise exception using errcode = '55000', message = 'transfer_receipt_off';
  end if;
  v_zone := public.workshop_time_zone_internal(v_tenant);
  v_today := (now() at time zone v_zone)::date;
  if v_key !~ '^[A-Za-z0-9:_-]{8,120}$' or jsonb_typeof(p_receipt) is distinct from 'object' or jsonb_typeof(p_pays) is distinct from 'object'
     or coalesce(p_receipt->>'amount', '') !~ '^[1-9][0-9]{0,7}$' or coalesce(p_receipt->>'on', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
     or coalesce(p_receipt->>'time', '12:00') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or length(v_payee) < 2
     or v_reference !~ '^[A-Za-z0-9][A-Za-z0-9_.:-]{3,79}$'
     or v_kind is null or v_kind not in ('wages', 'advance', 'supplier', 'bill', 'expense', 'linked') then
    raise exception using errcode = '22023', message = 'transfer_receipt_invalid';
  end if;
  v_amount := (p_receipt->>'amount')::numeric;
  v_on := (p_receipt->>'on')::date;
  v_time := (p_receipt->>'time')::time;
  if v_on not between v_today - 200 and v_today then
    raise exception using errcode = '22023', message = 'transfer_receipt_invalid';
  end if;
  v_method := public.transfer_method_internal(v_tenant);
  if v_method.id is null then
    raise exception using errcode = '23514', message = 'transfer_receipt_account_missing';
  end if;
  -- A mediodía, para que caiga en ese día en cualquier parte.
  v_at := least((v_on::timestamp + interval '12 hours') at time zone v_zone, now());

  -- De a uno en el taller: dos aparatos con la misma imagen no lo anotan dos veces.
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':transfer-receipt', 0));
  select receipt.* into v_old from public.transfer_receipts receipt where receipt.tenant_id = v_tenant and receipt.operation_key = v_key;
  if found then
    if v_old.amount <> v_amount or v_old.paid_on <> v_on or v_old.reference is distinct from v_reference then
      raise exception using errcode = '23505', message = 'transfer_receipt_key_reused';
    end if;
    return public.transfer_receipt_json_internal(v_old) || jsonb_build_object('replayed', true);
  end if;
  -- Su pago se borró o se revirtió en otra pantalla: queda libre.
  update public.transfer_receipts receipt set undone_at = clock_timestamp()
   where receipt.tenant_id = v_tenant and receipt.undone_at is null and not public.transfer_receipt_lives_internal(receipt)
     and (receipt.reference = v_reference or (receipt.target_kind = p_pays->>'target_kind' and receipt.target_id::text = p_pays->>'target_id'));
  if v_reference is not null then
    select receipt.* into v_old from public.transfer_receipts receipt
     where receipt.tenant_id = v_tenant and receipt.reference = v_reference and receipt.undone_at is null;
    if found then return public.transfer_receipt_json_internal(v_old) || jsonb_build_object('already', true); end if;
  end if;

  if v_kind = 'wages' then
    perform public.wages_paid_v1(v_key || ':sueldo', (p_pays->>'voucher')::uuid, (p_pays->>'version')::bigint, jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
      'line', p_pays->>'line', 'amount', v_amount::bigint, 'on', v_on, 'how', 'transfer', 'ref', v_reference))));
    v_target_kind := 'expense_payment';
    select (payment->>'payment_id')::uuid, line.employee_id, line.employee_name, voucher.id,
           jsonb_build_object('from', voucher.period_start, 'to', voucher.period_end)
      into v_target, v_party, v_party_name, v_source, v_detail
      from public.payroll_money_operations operation
      cross join lateral jsonb_array_elements(operation.receipt->'expense_payments') payment
      join public.payroll_voucher_lines line on line.id = (payment->>'voucher_line_id')::uuid and line.tenant_id = v_tenant
      join public.payroll_vouchers voucher on voucher.id = line.voucher_id and voucher.tenant_id = v_tenant
     where operation.tenant_id = v_tenant and operation.operation_key = v_key || ':sueldo' and payment->>'voucher_line_id' = p_pays->>'line'
       -- Una transferencia sale del banco, aunque a esa persona se le pague en efectivo.
       and (payment->>'payment_account_id')::uuid = v_method.account_id and (payment->>'amount')::numeric = v_amount;
    v_party_kind := 'employee';

  elsif v_kind = 'advance' then
    -- El mismo, escrito a mano mientras se miraba.
    if exists (select 1 from public.employee_advances advance
                where advance.tenant_id = v_tenant and advance.employee_id::text = p_pays->>'employee' and advance.status <> 'voided' and advance.amount = v_amount
                  and public.accounting_day_internal(v_tenant, advance.paid_at) = v_on) and coalesce((p_pays->>'again')::boolean, false) is false then
      raise exception using errcode = '55000', message = 'transfer_receipt_changed';
    end if;
    v_said := public.register_employee_advance_v3(v_key || ':anticipo', (p_pays->>'employee')::uuid, v_amount, v_method.id, v_method.account_id, v_at,
      v_reference, 'Anotado con el comprobante de la transferencia', 'requested_advance', 'Transferido antes de pagar la semana', null, null, null);
    v_source := (v_said->>'advance_id')::uuid;
    v_target_kind := 'journal_entry';
    select entry.id, employee.id, concat_ws(' ', employee.first_name, employee.last_name) into v_target, v_party, v_party_name
      from public.employee_advances advance
      join public.employees employee on employee.id = advance.employee_id and employee.tenant_id = v_tenant
      join public.journal_entries entry on entry.tenant_id = v_tenant and entry.source_module = 'employee_advances' and entry.source_reference = advance.id::text
       and entry.status = 'posted'
     where advance.id = v_source and advance.tenant_id = v_tenant;
    v_party_kind := 'employee';

  elsif v_kind = 'supplier' then
    -- `purchase:` es una compra ya ingresada: se anota a su proveedor y se usa en ella.
    if p_pays->>'key' ~ '^purchase:[0-9a-f-]{36}$' then
      select invoice.supplier_id, jsonb_build_object('ref', coalesce(nullif(btrim(invoice.supplier_invoice_number), ''), invoice.invoice_number), 'purchase', invoice.id)
        into v_party, v_detail
        from public.purchase_invoices invoice
       where invoice.tenant_id = v_tenant and invoice.id = split_part(p_pays->>'key', ':', 2)::uuid and invoice.balance > 0
         and public.purchase_invoice_is_posted_internal(invoice.status);
      if v_party is null then raise exception using errcode = '55000', message = 'transfer_receipt_changed'; end if;
    end if;
    v_said := public.supplier_transfer_note_v1(v_key || ':proveedor', case when v_party is not null then 'supplier:' || v_party else p_pays->>'key' end, v_amount, v_on, 'bank',
      array(select dues.id::uuid from jsonb_array_elements_text(coalesce(p_pays->'dues', '[]')) dues(id)), null, coalesce((p_pays->>'again')::boolean, false));
    -- Ya estaba pagada en una compra: se vuelve a mirar, y ahí sale.
    if v_said ? 'paid' then raise exception using errcode = '55000', message = 'transfer_receipt_changed'; end if;
    v_source := (v_said->>'id')::uuid;
    if v_detail ? 'purchase' and v_said#>>'{invoice,id}' is null then
      v_said := public.supplier_transfer_use_v1(v_source, (v_detail->>'purchase')::uuid);
    end if;
    v_target_kind := 'journal_entry';
    select advance.journal_entry_id, supplier.id, supplier.name, v_detail || jsonb_strip_nulls(jsonb_build_object('ref', coalesce(v_detail->>'ref', advance.reference)))
      into v_target, v_party, v_party_name, v_detail
      from public.supplier_advances advance join public.suppliers supplier on supplier.id = advance.supplier_id and supplier.tenant_id = v_tenant
     where advance.id = v_source and advance.tenant_id = v_tenant and advance.source = 'bank';
    v_party_kind := 'supplier';

  elsif v_kind = 'bill' then
    select bill.* into v_bill from public.bills_ahead_all_internal(v_tenant, greatest(v_on, v_today) + 70, now()) bill
     where bill.bill_key = p_pays->>'key' and bill.kind in ('monthly', 'planned') and coalesce(bill.settled_from, 'bank') = 'bank';
    if not found then raise exception using errcode = '55000', message = 'transfer_receipt_changed'; end if;
    -- El del mes pasado dice a quién y en qué categoría va.
    select expense.supplier_id, expense.supplier_name, expense.supplier_rut, expense.category_id, expense.document_type into v_last
      from public.expenses expense
     where v_bill.kind = 'monthly' and expense.tenant_id = v_tenant and expense.posting_status <> 'void'
       and md5(lower(btrim(expense.supplier_name))) = split_part(v_bill.bill_key, ':', 2)
     order by expense.issue_date desc limit 1;
    select account.* into v_account from public.accounts account
     where account.id = v_bill.account_id and account.tenant_id = v_tenant and account.type = 'expense' and account.is_active;
    if not found then raise exception using errcode = '23514', message = 'transfer_receipt_account_missing'; end if;
    v_title := v_bill.label || ' · ' || (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre',
      'noviembre', 'diciembre'])[extract(month from v_bill.month)::integer];
    -- Su factura, si la hay, llega después y se agrega al gasto: el comprobante no es un documento con IVA.
    v_expense := public.post_paid_expense_internal(v_method, v_actor, v_account,
      coalesce(v_last.category_id, (select category.id from public.expense_categories category
        where category.tenant_id = v_tenant and category.default_account_id = v_account.id order by category.name limit 1)),
      v_last.supplier_id, coalesce(v_last.supplier_name, v_payee), v_last.supplier_rut,
      case when v_last.document_type in ('receipt', 'ticket', 'reimbursement') then v_last.document_type else 'other' end, null, v_reference, v_at, v_amount, 0, v_title);
    v_target_kind := 'expense'; v_target := v_expense.id; v_source := v_expense.id;
    v_party_kind := case when v_last.supplier_id is not null then 'supplier' else 'payee' end;
    v_party := v_last.supplier_id; v_party_name := coalesce(v_last.supplier_name, v_payee);
    v_detail := jsonb_build_object('label', v_bill.label, 'month', v_bill.month);

  elsif v_kind = 'expense' then
    v_party := nullif(p_pays->>'supplier', '')::uuid;
    if v_party is not null then
      select supplier.name into v_party_name from public.suppliers supplier where supplier.id = v_party and supplier.tenant_id = v_tenant;
      if not found then raise exception using errcode = '55000', message = 'transfer_receipt_changed'; end if;
    else
      v_party_name := coalesce(nullif(left(btrim(p_pays->>'name'), 120), ''), v_payee);
    end if;
    select account.* into v_account from public.accounts account
     where account.tenant_id = v_tenant and account.type = 'expense' and account.is_active
       and account.id = coalesce(nullif(p_pays->>'account', '')::uuid, public.expense_supplier_account_internal(v_tenant, v_party, v_party_name));
    if not found then raise exception using errcode = '23514', message = 'transfer_receipt_account_missing'; end if;
    if coalesce((p_pays->>'again')::boolean, false) is false
       and public.expense_already_noted_internal(v_tenant, v_party, v_party_name, v_amount, v_on, null, null) is not null then
      raise exception using errcode = '55000', message = 'transfer_receipt_changed';
    end if;
    v_expense := public.post_paid_expense_internal(v_method, v_actor, v_account,
      (select category.id from public.expense_categories category
        where category.tenant_id = v_tenant and category.default_account_id = v_account.id order by category.name limit 1),
      v_party, v_party_name, (select supplier.rut from public.suppliers supplier where supplier.id = v_party and supplier.tenant_id = v_tenant),
      'other', null, v_reference, v_at, v_amount, 0, coalesce(nullif(left(btrim(p_pays->>'note'), 300), ''), v_account.name));
    v_target_kind := 'expense'; v_target := v_expense.id; v_source := v_expense.id;
    v_party_kind := case when v_party is not null then 'supplier' else 'payee' end;
    v_detail := jsonb_build_object('label', v_account.name);

  else
    -- Un pago que ya estaba: se le guarda su comprobante y nada más.
    v_target_kind := p_pays->>'target_kind';
    if v_target_kind is null or v_target_kind not in ('expense_payment', 'expense', 'purchase_payment', 'journal_entry')
       or coalesce(p_pays->>'target_id', '') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception using errcode = '22023', message = 'transfer_receipt_invalid';
    end if;
    v_target := (p_pays->>'target_id')::uuid;
    v_said := public.bank_reconciliation_target_snapshot(v_tenant, v_method.account_id, v_target_kind, v_target);
    if v_said is null or v_said->>'direction' <> 'debit' or abs((v_said->>'amount')::numeric - v_amount) > 1 then
      raise exception using errcode = '55000', message = 'transfer_receipt_changed';
    end if;
    v_said := public.bank_reconciliation_candidate_identity(v_tenant, v_target_kind, v_target);
    v_party_kind := case when v_said->>'counterparty_kind' in ('employee', 'supplier', 'payee') then v_said->>'counterparty_kind' end;
    v_party := nullif(v_said->>'counterparty_id', '')::uuid;
    v_party_name := coalesce(case v_party_kind
      when 'employee' then (select concat_ws(' ', employee.first_name, employee.last_name) from public.employees employee where employee.id = v_party and employee.tenant_id = v_tenant)
      when 'supplier' then (select supplier.name from public.suppliers supplier where supplier.id = v_party and supplier.tenant_id = v_tenant) end,
      v_said#>>'{counterparty_names,0}');
    select jsonb_strip_nulls(jsonb_build_object('from', voucher.period_start, 'to', voucher.period_end)) into v_detail
      from public.expense_payments payment
      join public.payroll_voucher_lines line on line.expense_id = payment.expense_id and line.tenant_id = v_tenant
      join public.payroll_vouchers voucher on voucher.id = line.voucher_id and voucher.tenant_id = v_tenant
     where v_target_kind = 'expense_payment' and payment.id = v_target and payment.tenant_id = v_tenant limit 1;
    v_detail := coalesce(v_detail, jsonb_strip_nulls(jsonb_build_object('ref', v_said->>'document_number')));
  end if;

  if v_target is null then
    raise exception using errcode = '55000', message = 'transfer_receipt_changed';
  end if;
  -- Dos personas con el mismo pago abierto: queda el primero.
  if exists (select 1 from public.transfer_receipts receipt where receipt.tenant_id = v_tenant and receipt.undone_at is null
                and receipt.target_kind = v_target_kind and receipt.target_id = v_target) then
    raise exception using errcode = '55000', message = 'transfer_receipt_changed';
  end if;
  insert into public.transfer_receipts (tenant_id, reference, amount, paid_on, paid_time, payee, kind, detail, party_kind, party_id, party_name,
    target_kind, target_id, source_id, operation_key, created_by)
  values (v_tenant, v_reference, v_amount, v_on, v_time, v_payee, case when v_said->>'already' = 'true' then 'linked' else v_kind end, coalesce(v_detail, '{}'), v_party_kind,
    v_party, v_party_name, v_target_kind, v_target, v_source, v_key, v_actor)
  returning * into v_new;
  -- La cartola puede traerlo ya: que el banco vuelva a mirar.
  perform public.bank_request_look_internal(v_tenant, v_method.account_id, 'operation');
  return public.transfer_receipt_json_internal(v_new);
end;
$function$;

comment on function public.transfer_receipt_note_v1(text, jsonb, jsonb) is
  'Anota lo que pagó una transferencia ya hecha, con su comprobante, por el comando de siempre según lo que paga. No mueve plata.';

-- La imagen sube después: primero queda el pago.
create function public.transfer_receipt_proof_v1(p_receipt_id uuid, p_file_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_receipt public.transfer_receipts%rowtype;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'transfer_receipt_forbidden';
  end if;
  -- Con el contexto que sólo ven quien la subió y quien lleva la contabilidad.
  if not exists (select 1 from public.app_files file where file.id = p_file_id and file.tenant_id = v_tenant and file.deleted_at is null
                    and file.context_type = 'transfer_receipt' and file.context_id = p_receipt_id::text) then
    raise exception using errcode = '22023', message = 'transfer_receipt_proof_missing';
  end if;
  update public.transfer_receipts receipt set file_id = p_file_id
   where receipt.id = p_receipt_id and receipt.tenant_id = v_tenant and receipt.undone_at is null
  returning * into v_receipt;
  if not found then raise exception using errcode = 'P0002', message = 'transfer_receipt_not_found'; end if;
  update public.supplier_advances advance set proof_file_id = p_file_id, updated_at = clock_timestamp()
   where advance.tenant_id = v_tenant and advance.id = v_receipt.source_id and advance.proof_file_id is null and advance.voided_at is null;
  return public.transfer_receipt_json_internal(v_receipt);
end;
$function$;

comment on function public.transfer_receipt_proof_v1(uuid, uuid) is 'Le guarda su imagen a un comprobante ya anotado.';

-- 6. Deshacerlo -------------------------------------------------------------------------------------------------------------------------------------

create function public.transfer_receipt_undo_v1(p_receipt_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_receipt public.transfer_receipts%rowtype;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception using errcode = '42501', message = 'transfer_receipt_forbidden';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':transfer-receipt', 0));
  -- El banco no lo concilia mientras se deshace.
  perform public.bank_lock_internal(v_tenant);
  select receipt.* into v_receipt from public.transfer_receipts receipt where receipt.id = p_receipt_id and receipt.tenant_id = v_tenant for update;
  if not found then raise exception using errcode = 'P0002', message = 'transfer_receipt_not_found'; end if;

  if public.transfer_receipt_lives_internal(v_receipt) and v_receipt.kind <> 'linked' then
    if exists (select 1 from public.bank_reconciliation_allocations seen
                where seen.tenant_id = v_tenant and seen.target_kind = v_receipt.target_kind and seen.target_id = v_receipt.target_id) then
      raise exception using errcode = '55000', message = 'transfer_receipt_in_bank';
    end if;
    case v_receipt.kind
      when 'wages' then perform public.wages_unpaid_v1(v_receipt.operation_key || ':sueldo');
      when 'advance' then
        -- Descontado ya de una semana, se corrige en Nóminas.
        perform 1 from public.employee_advances advance
          where advance.id = v_receipt.source_id and advance.tenant_id = v_tenant and advance.status = 'open' and advance.amount_applied = 0 for update;
        if not found then raise exception using errcode = '55000', message = 'transfer_receipt_used'; end if;
        perform public.bank_reverse_journal_internal(v_tenant, v_receipt.target_id, 'employee_advances', 'El anticipo no se hizo');
        update public.employee_advances advance set status = 'voided', updated_at = now() where advance.id = v_receipt.source_id and advance.tenant_id = v_tenant;
      when 'supplier' then
        -- Una compra que se pagó con ella vuelve a deberse.
        if exists (select 1 from public.supplier_advances advance where advance.id = v_receipt.source_id and public.supplier_advance_payment_internal(advance) is not null) then
          perform public.supplier_transfer_use_v1(v_receipt.source_id, null);
        end if;
        perform public.supplier_transfer_undo_v1(v_receipt.source_id);
      else perform public.remove_expense_v1(v_receipt.source_id, 'receipt:' || v_receipt.id);
    end case;
  end if;
  update public.transfer_receipts receipt set undone_at = clock_timestamp(), undone_by = v_actor
   where receipt.id = v_receipt.id and receipt.undone_at is null;
  select receipt.* into v_receipt from public.transfer_receipts receipt where receipt.id = v_receipt.id;
  return public.transfer_receipt_json_internal(v_receipt);
end;
$function$;

comment on function public.transfer_receipt_undo_v1(uuid) is
  'Deshace el pago que anotó un comprobante, con el deshacer de su propio comando. Lo que la cartola ya mostró no se deshace.';

-- 7. Si está prendido, y cómo terminan las cuentas del taller ------------------------------------------------------------------------------------------

create function public.transfer_receipt_open_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) or not public.transfer_receipt_on_internal(v_tenant) then
    return '{"on": false}'::jsonb;
  end if;
  -- Los cuatro últimos números que la cartola imprime: dicen si la transferencia salió de la cuenta del taller.
  return jsonb_build_object('on', true, 'shop', v_tenant, 'endings', coalesce((
    select jsonb_agg(distinct imported.source_metadata->>'account_ending') from public.bank_statement_imports imported
     where imported.tenant_id = v_tenant and imported.erp_account_id = (public.transfer_method_internal(v_tenant)).account_id
       and imported.source_metadata->>'account_ending' ~ '^[0-9]{4}$'), '[]'::jsonb));
end;
$function$;

comment on function public.transfer_receipt_open_v1() is
  'Si quien pregunta puede anotar un pago con su comprobante. Los finales de cuenta los usa sólo `transfer-receipt-read`, que no los devuelve.';

-- 8. El banco conoce ese nombre ---------------------------------------------------------------------------------------------------------------------------

create function public.transfer_receipt_names_internal(p_tenant_id uuid, p_kind text, p_id uuid, p_identity jsonb)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((
    select p_identity || jsonb_build_object('counterparty_names', public.bank_reconciliation_name_list(
             array(select name.value from jsonb_array_elements_text(coalesce(p_identity->'counterparty_names', '[]')) name) || receipt.payee))
      from public.transfer_receipts receipt
     where receipt.tenant_id = p_tenant_id and receipt.target_kind = p_kind and receipt.target_id = p_id and receipt.undone_at is null
     limit 1), p_identity)
$$;

select pg_temp.patch_function('public.bank_candidates_internal(uuid, uuid, uuid, date, date)', jsonb_build_array(
  jsonb_build_array($a$    kept.candidate || public.bank_reconciliation_candidate_identity(
      v_tenant_id,
      kept.candidate->>'target_kind',
      (kept.candidate->>'target_id')::uuid
    )$a$, $b$    -- Con su comprobante, también el nombre que imprime el banco (20261231026000).
    kept.candidate || public.transfer_receipt_names_internal(v_tenant_id, kept.candidate->>'target_kind', (kept.candidate->>'target_id')::uuid,
      public.bank_reconciliation_candidate_identity(
        v_tenant_id,
        kept.candidate->>'target_kind',
        (kept.candidate->>'target_id')::uuid
      )
    )$b$)));

-- 9. Quién puede llamarlas ----------------------------------------------------------------------------------------------------------------------------------

revoke all on function public.transfer_receipt_sheet_v1(numeric, date, text, text) from public, anon;
revoke all on function public.transfer_receipt_note_v1(text, jsonb, jsonb) from public, anon;
revoke all on function public.transfer_receipt_proof_v1(uuid, uuid) from public, anon;
revoke all on function public.transfer_receipt_undo_v1(uuid) from public, anon;
revoke all on function public.transfer_receipt_open_v1() from public, anon;
grant execute on function public.transfer_receipt_sheet_v1(numeric, date, text, text) to authenticated, service_role;
grant execute on function public.transfer_receipt_note_v1(text, jsonb, jsonb) to authenticated, service_role;
grant execute on function public.transfer_receipt_proof_v1(uuid, uuid) to authenticated, service_role;
grant execute on function public.transfer_receipt_undo_v1(uuid) to authenticated, service_role;
grant execute on function public.transfer_receipt_open_v1() to authenticated, service_role;
revoke all on function public.transfer_receipt_on_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.transfer_method_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.transfer_receipt_lives_internal(public.transfer_receipts) from public, anon, authenticated, service_role;
revoke all on function public.transfer_receipt_json_internal(public.transfer_receipts) from public, anon, authenticated, service_role;
revoke all on function public.transfer_receipt_same_word_internal(text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.transfer_receipt_names_internal(uuid, text, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.post_paid_expense_internal(public.payment_methods, uuid, public.accounts, uuid, uuid, text, text, text, text, text, timestamptz, numeric, numeric, text)
  from public, anon, authenticated, service_role;

commit;
