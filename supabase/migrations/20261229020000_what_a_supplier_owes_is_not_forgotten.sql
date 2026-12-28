-- Lo que un proveedor queda debiendo no se olvida (dueño, 2026-12-28).
--
-- Cuando algo no quedaba, faltó o se pagó de más, el proveedor lo dice por el chat
-- («tienes $6.750 a favor») y ahí se quedaba: la nota de crédito se hacía a mano y en la
-- compra siguiente nadie la descontaba. Aquí vive lo que debe cada uno, en plata o en
-- piezas, con la frase que lo sostiene.
--
-- La plata tiene su nota de crédito, que ahora se hace sola, y se descuenta sola cuando
-- la compra siguiente se paga por menos justo en eso. Pagar más que la factura deja el
-- saldo a favor sin que nadie lo anote. El IVA baja sólo con un documento, la factura
-- electrónica que ya decía menos o la nota electrónica del proveedor: hasta que llegue
-- espera en su propia cuenta (2125).

set lock_timeout = '5s';

-- 1. Lo que debe -------------------------------------------------------------------

create table if not exists public.supplier_dues (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  kind text not null check (kind in ('money', 'goods')),
  -- `claimed`: se le reclamó y todavía no dice que sí. `open`: lo debe.
  state text not null default 'open' check (state in ('claimed', 'open', 'settled', 'dropped')),
  reason text not null default 'other' check (reason in ('missing', 'damaged', 'swapped', 'price', 'overpaid', 'freight', 'other')),
  amount numeric(12,2) check (amount > 0),
  item text check (length(item) between 1 and 160),
  quantity integer check (quantity between 1 and 9999),
  product_id uuid references public.products(id) on delete set null,
  purchase_invoice_id uuid references public.purchase_invoices(id) on delete cascade,
  credit_note_id uuid references public.purchase_credit_notes(id) on delete set null,
  -- Lo que faltó al ingresar la caja (`purchase_receipt_resolution_cases`).
  case_id uuid references public.purchase_receipt_resolution_cases(id) on delete set null,
  conversation_id uuid references public.conversations(id) on delete set null,
  message_id uuid,
  quote text check (length(quote) <= 400),
  said_at timestamptz,
  source text not null check (source in ('chat', 'books', 'person')),
  settled_how text check (settled_how in ('payment', 'invoice', 'arrived', 'refund', 'person', 'nothing')),
  settled_invoice_id uuid references public.purchase_invoices(id) on delete set null,
  settled_at timestamptz,
  closed_by uuid references auth.users(id) on delete set null,
  -- Ya lo descontaron, en una compra que todavía no se ingresa.
  discounted_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint supplier_dues_what check (case kind when 'goods' then item is not null else amount is not null or state <> 'open' end),
  constraint supplier_dues_closed check ((state in ('settled', 'dropped')) = (settled_at is not null))
);
alter table public.supplier_dues enable row level security;
revoke all on table public.supplier_dues from public, anon, authenticated;
create index if not exists supplier_dues_open_idx on public.supplier_dues (tenant_id, supplier_id) where state in ('claimed', 'open');
create index if not exists supplier_dues_purchase_idx on public.supplier_dues (purchase_invoice_id) where purchase_invoice_id is not null;
create unique index if not exists supplier_dues_books_key on public.supplier_dues (purchase_invoice_id) where kind = 'money' and source = 'books' and state = 'open';
create unique index if not exists supplier_dues_case_key on public.supplier_dues (case_id) where case_id is not null;
comment on table public.supplier_dues is 'Lo que un proveedor le debe al taller: plata (con su nota de crédito) o piezas. Se lee con supplier_dues_v1.';

-- 2. El saldo de una compra paga otra ------------------------------------------------

-- Las dos están en Cuentas por Pagar del mismo proveedor: una con saldo a favor y la otra
-- debiendo. Juntarlas no mueve plata ni necesita asiento.
create table if not exists public.supplier_credit_applications (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  from_invoice_id uuid not null references public.purchase_invoices(id) on delete cascade,
  to_invoice_id uuid not null references public.purchase_invoices(id) on delete cascade,
  due_id uuid not null references public.supplier_dues(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0 and amount = trunc(amount)),
  created_at timestamptz not null default clock_timestamp(),
  created_by uuid references auth.users(id) on delete set null,
  voided_at timestamptz,
  -- Lo soltó una persona: la pasada no lo vuelve a juntar.
  voided_by uuid references auth.users(id) on delete set null,
  constraint supplier_credit_applications_two check (from_invoice_id <> to_invoice_id)
);
alter table public.supplier_credit_applications enable row level security;
revoke all on table public.supplier_credit_applications from public, anon, authenticated;
create unique index if not exists supplier_credit_applications_due on public.supplier_credit_applications (due_id) where voided_at is null;
create index if not exists supplier_credit_applications_from on public.supplier_credit_applications (from_invoice_id) where voided_at is null;
create index if not exists supplier_credit_applications_to on public.supplier_credit_applications (to_invoice_id) where voided_at is null;
comment on table public.supplier_credit_applications is 'Cuánto del saldo a favor de una compra se descontó de otra del mismo proveedor.';

alter table public.purchase_invoices
  add column if not exists supplier_credit_received numeric(12,2) not null default 0,
  add column if not exists supplier_credit_used numeric(12,2) not null default 0;
comment on column public.purchase_invoices.supplier_credit_received is 'Lo que se descontó de esta compra con el saldo a favor de otra (supplier_credit_applications).';
comment on column public.purchase_invoices.supplier_credit_used is 'Lo que ya se descontó en otras compras del saldo a favor que dejó ésta.';

alter table public.supplier_orders add column if not exists ordered_total numeric(12,2);
comment on column public.supplier_orders.ordered_total is 'El total que tenía el pedido antes de su factura: es lo que se pagó si se pagó antes de que facturaran.';

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''supplier_orders''';
begin
  if source like '%supplier_dues%' then return; end if;
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''supplier_dues'', ''supplier_credit_applications''');
end
$policy$;

create or replace function public.normalize_purchase_invoice_clp_amounts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total numeric;
  v_net numeric;
  v_net_paid numeric;
  v_effective_total numeric;
begin
  v_total := public.clp_round(NEW.total);
  NEW.total := v_total;
  NEW.paid_amount := public.clp_round(NEW.paid_amount);
  NEW.credited_amount := public.clp_round(coalesce(NEW.credited_amount, 0));
  NEW.supplier_refunded_amount := public.clp_round(coalesce(NEW.supplier_refunded_amount, 0));
  NEW.supplier_credit_received := public.clp_round(coalesce(NEW.supplier_credit_received, 0));
  NEW.supplier_credit_used := public.clp_round(coalesce(NEW.supplier_credit_used, 0));
  v_net_paid := greatest(NEW.paid_amount - NEW.supplier_refunded_amount, 0);
  v_effective_total := greatest(v_total - NEW.credited_amount, 0);
  NEW.supplier_credit_balance := greatest(v_net_paid - v_effective_total - NEW.supplier_credit_used, 0);
  NEW.discount_amount := public.clp_round(NEW.discount_amount);

  if NEW.tax_treatment = 'tax_included' and v_total <> 0 then
    v_net := public.clp_round(v_total / 1.19);
    NEW.net_amount := v_net;
    NEW.subtotal := v_net;
    NEW.tax := v_total - v_net;
    NEW.iva_amount := NEW.tax;
  else
    NEW.net_amount := v_total;
    NEW.subtotal := v_total;
    NEW.tax := 0;
    NEW.iva_amount := 0;
  end if;

  NEW.balance := greatest(v_effective_total - v_net_paid - NEW.supplier_credit_received, 0);
  return NEW;
end;
$$;

-- Lo que esta compra ya descontó en otras, y lo que otras descontaron en ésta. Es de
-- quien la mira: el saldo lo recalcula también quien no puede leer la tabla.
create or replace function public.supplier_credit_sums_internal(p_invoice_id uuid, out used numeric, out received numeric)
language sql
stable security definer
set search_path = pg_catalog, public
as $$
  select public.clp_round(coalesce(sum(a.amount) filter (where a.from_invoice_id = p_invoice_id), 0)),
         public.clp_round(coalesce(sum(a.amount) filter (where a.to_invoice_id = p_invoice_id), 0))
    from public.supplier_credit_applications a
   where a.voided_at is null and p_invoice_id in (a.from_invoice_id, a.to_invoice_id)
     and (auth.uid() is null or a.tenant_id = public.user_tenant_id())
$$;

create or replace function public.recalculate_purchase_invoice_settlement(p_invoice_id uuid)
returns void
language plpgsql
set search_path = public
as $$
declare
  v_invoice public.purchase_invoices%rowtype;
  v_paid numeric;
  v_credit numeric;
  v_refunded numeric;
  v_received numeric;
  v_used numeric;
  v_net_paid numeric;
  v_effective numeric;
  v_balance numeric;
  v_supplier_credit numeric;
  v_status text;
begin
  select * into v_invoice from public.purchase_invoices where id = p_invoice_id for update;
  if not found then return; end if;
  select public.clp_round(coalesce(sum(amount), 0)) into v_paid from public.purchase_payments where invoice_id = p_invoice_id and deleted_at is null;
  select public.clp_round(coalesce(sum(total_amount), 0)) into v_credit from public.purchase_credit_notes where purchase_invoice_id = p_invoice_id and status = 'posted';
  select public.clp_round(coalesce(sum(amount), 0)) into v_refunded from public.purchase_supplier_refunds where purchase_invoice_id = p_invoice_id and status = 'posted';
  v_net_paid := greatest(v_paid - v_refunded, 0);
  v_effective := greatest(public.clp_round(v_invoice.total) - v_credit, 0);
  select sums.used, sums.received into v_used, v_received from public.supplier_credit_sums_internal(p_invoice_id) sums;
  v_balance := greatest(v_effective - v_net_paid - v_received, 0);
  v_supplier_credit := greatest(v_net_paid - v_effective - v_used, 0);
  if v_invoice.status = 'cancelled' then
    v_status := 'cancelled';
  elsif v_invoice.status = 'received' or v_invoice.received_date is not null then
    v_status := 'received';
  elsif v_invoice.status in ('draft', 'sent') then
    v_status := v_invoice.status;
  elsif v_balance = 0 and (v_paid > 0 or v_received > 0 or v_credit >= public.clp_round(v_invoice.total)) then
    v_status := 'paid';
  elsif (v_net_paid > 0 or v_received > 0) and v_balance > 0 then
    v_status := 'confirmed';
  else
    v_status := case when v_invoice.status = 'paid' then 'confirmed' else v_invoice.status end;
  end if;
  update public.purchase_invoices
     set paid_amount = v_paid, supplier_refunded_amount = v_refunded, credited_amount = v_credit, balance = v_balance,
         supplier_credit_balance = v_supplier_credit, supplier_credit_received = v_received, supplier_credit_used = v_used,
         status = v_status, updated_at = now()
   where id = p_invoice_id;
end;
$$;

-- Las dos comprobaciones de un pago calculan el saldo por su cuenta.
do $checks$
declare
  source text := pg_get_functiondef('public.complete_invoice_payment_trace()'::regprocedure);
  was text := '    v_expected_balance := greatest(v_effective_total - v_net_paid, 0);
    v_expected_credit_balance := greatest(
      v_net_paid - v_effective_total,
      0
    );';
  now_is text := '    -- Lo descontado con el saldo a favor de otra compra (20261229020000).
    v_expected_balance := greatest(v_effective_total - v_net_paid
      - (select sums.received from public.supplier_credit_sums_internal(v_invoice_id) sums), 0);
    v_expected_credit_balance := greatest(v_net_paid - v_effective_total
      - (select sums.used from public.supplier_credit_sums_internal(v_invoice_id) sums), 0);';
begin
  if source not like '%supplier_credit_sums_internal%' then
    if cardinality(string_to_array(source, was)) <> 2 then raise exception 'Revisar la comprobación del pago'; end if;
    execute replace(source, was, now_is);
  end if;

  source := pg_get_functiondef('public.correct_purchase_payment(uuid,timestamp with time zone,text,uuid,numeric,timestamp with time zone,text,text,text)'::regprocedure);
  was := '  v_expected_balance := greatest(v_effective_total - v_net_paid, 0);
  v_expected_supplier_credit := greatest(
    v_net_paid - v_effective_total,
    0
  );';
  now_is := '  v_expected_balance := greatest(v_effective_total - v_net_paid
    - (select sums.received from public.supplier_credit_sums_internal(v_saved.invoice_id) sums), 0);
  v_expected_supplier_credit := greatest(v_net_paid - v_effective_total
    - (select sums.used from public.supplier_credit_sums_internal(v_saved.invoice_id) sums), 0);';
  if source not like '%supplier_credit_sums_internal%' then
    if cardinality(string_to_array(source, was)) <> 2 then raise exception 'Revisar la corrección de un pago'; end if;
    execute replace(source, was, now_is);
  end if;

  -- Un pago no pasa de lo que falta, salvo el que ya salió del banco: ése es el que es, y
  -- lo de más queda a favor.
  source := pg_get_functiondef('public.validate_purchase_payment_integrity()'::regprocedure);
  was := 'greatest(coalesce(v_invoice.total, 0) - v_existing_paid, 0)';
  if source not like '%app.supplier_overpayment%' then
    if cardinality(string_to_array(source, was)) <> 2 or cardinality(string_to_array(source, '  if v_amount > v_remaining then')) <> 2 then
      raise exception 'Revisar la regla de un pago a proveedor';
    end if;
    source := replace(source, was, 'greatest(coalesce(v_invoice.total, 0) - v_existing_paid - coalesce(v_invoice.supplier_credit_received, 0), 0)');
    source := replace(source, '  if v_amount > v_remaining then',
      '  if v_amount > v_remaining and coalesce(current_setting(''app.supplier_overpayment'', true), '''') <> NEW.invoice_id::text then');
    execute source;
  end if;
end
$checks$;

-- Lo descontado recalcula las dos compras.
create or replace function public.supplier_credit_applied_internal()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid;
begin
  for v_id in
    select distinct x from unnest(case when tg_op = 'DELETE' then array[old.from_invoice_id, old.to_invoice_id]
                                       else array[new.from_invoice_id, new.to_invoice_id] end) x order by 1
  loop
    perform public.recalculate_purchase_invoice_settlement(v_id);
  end loop;
  return null;
end
$$;
drop trigger if exists supplier_credit_applied on public.supplier_credit_applications;
create trigger supplier_credit_applied after insert or update or delete on public.supplier_credit_applications
  for each row execute function public.supplier_credit_applied_internal();

-- 3. La nota de crédito, también sin una persona --------------------------------------

-- Hacerla y anularla son las de siempre, con el taller y el autor dichos por quien las
-- llama: el sistema no tiene sesión. Las de la app preguntan lo suyo y llaman a éstas.
do $kernel$
declare
  source text := pg_get_functiondef('public.create_purchase_credit_note(uuid,jsonb,timestamp with time zone,text,text,text,text)'::regprocedure);
  pair text[];
begin
  if source not like '%purchase_credit_note_post_internal%' then
    foreach pair slice 1 in array array[
      ['FUNCTION public.create_purchase_credit_note(p_purchase_invoice_id uuid', 'FUNCTION public.purchase_credit_note_post_internal(p_tenant_id uuid, p_author uuid, p_purchase_invoice_id uuid'],
      -- Cuánto de su IVA tiene documento; nulo, todo.
      ['p_idempotency_key text DEFAULT NULL::text)', 'p_idempotency_key text DEFAULT NULL::text, p_documented_tax numeric DEFAULT NULL::numeric)'],
      ['  v_description text;
begin', '  v_description text;
  v_waiting_tax numeric(12,2) := 0;
begin'],
      ['  if v_total_tax > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,v_tax_account,''2120'',''IVA Crédito Fiscal'',v_description,0,v_total_tax,now(),now()); end if;',
       '  v_waiting_tax := greatest(v_total_tax - coalesce(p_documented_tax, v_total_tax), 0);
  if v_total_tax - v_waiting_tax > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,v_tax_account,''2120'',''IVA Crédito Fiscal'',v_description,0,v_total_tax - v_waiting_tax,now(),now()); end if;
  if v_waiting_tax > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,
    public.ensure_account(v_tenant_id,''2125'',''IVA de notas por recibir'',''liability'',''currentLiability'',''IVA de lo que un proveedor dejó a favor y todavía no documenta con su nota de crédito electrónica'',null),''2125'',''IVA de notas por recibir'',v_description,0,v_waiting_tax,now(),now()); end if;'],
      ['v_tenant_id uuid := public.user_tenant_id();', 'v_tenant_id uuid := p_tenant_id;'],
      ['v_actor_id uuid := auth.uid();', 'v_actor_id uuid := p_author;'],
      ['if v_actor_id is null or v_tenant_id is null then raise exception ''Authenticated employee tenant is required''; end if;',
       'if v_tenant_id is null then raise exception ''Authenticated employee tenant is required''; end if;']]
    loop
      if cardinality(string_to_array(source, pair[1])) <> 2 then raise exception 'Revisar la nota de crédito de compra: %', left(pair[1], 60); end if;
      source := replace(source, pair[1], pair[2]);
    end loop;
    execute source;
  end if;

  source := pg_get_functiondef('public.void_purchase_credit_note(uuid,text,text)'::regprocedure);
  if source not like '%purchase_credit_note_void_internal%' then
    foreach pair slice 1 in array array[
      ['FUNCTION public.void_purchase_credit_note(p_credit_note_id uuid', 'FUNCTION public.purchase_credit_note_void_internal(p_tenant_id uuid, p_author uuid, p_credit_note_id uuid'],
      ['v_tenant_id uuid:=public.user_tenant_id(); v_actor_id uuid:=auth.uid();', 'v_tenant_id uuid:=p_tenant_id; v_actor_id uuid:=p_author;'],
      ['  perform public.require_accounting_internal();', ''],
      ['if v_actor_id is null or v_tenant_id is null then raise exception ''Authenticated employee tenant is required''; end if;',
       'if v_tenant_id is null then raise exception ''Authenticated employee tenant is required''; end if;']]
    loop
      if cardinality(string_to_array(source, pair[1])) <> 2 then raise exception 'Revisar la anulación de una nota de compra: %', left(pair[1], 60); end if;
      source := replace(source, pair[1], pair[2]);
    end loop;
    execute source;
  end if;
end
$kernel$;

create or replace function public.create_purchase_credit_note(
  p_purchase_invoice_id uuid, p_lines jsonb, p_issue_date timestamptz, p_reason_code text, p_reason text,
  p_supplier_credit_note_number text default null, p_idempotency_key text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant is null then raise exception 'Authenticated employee tenant is required'; end if;
  return public.purchase_credit_note_post_internal(v_tenant, auth.uid(), p_purchase_invoice_id, p_lines, p_issue_date,
                                                   p_reason_code, p_reason, p_supplier_credit_note_number, p_idempotency_key);
end
$$;

create or replace function public.void_purchase_credit_note(p_credit_note_id uuid, p_reason text, p_idempotency_key text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  perform public.require_accounting_internal();
  if auth.uid() is null or v_tenant is null then raise exception 'Authenticated employee tenant is required'; end if;
  return public.purchase_credit_note_void_internal(v_tenant, auth.uid(), p_credit_note_id, p_reason, p_idempotency_key);
end
$$;

-- El motivo, como lo lee una persona: quién lo dijo y con qué palabras.
create or replace function public.supplier_due_reason_internal(d public.supplier_dues)
returns text
language sql
stable security definer
set search_path = pg_catalog, public
as $$
  select case when nullif(btrim(d.quote), '') is not null
              then format('%s, %s: «%s»', s.name, to_char(d.said_at at time zone public.workshop_time_zone_internal(d.tenant_id), 'DD-MM-YYYY'), left(btrim(d.quote), 200))
              else 'Saldo a favor con ' || s.name end
    from public.suppliers s where s.id = d.supplier_id
$$;

-- En qué líneas de la compra va: la del producto, la que nadie reconoció, la que tenga
-- espacio. Nulo si no cabe.
create or replace function public.supplier_credit_lines_internal(p_purchase_id uuid, p_net numeric, p_tax numeric, p_product_id uuid default null, p_quantity integer default null)
returns jsonb
language plpgsql
stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_line record;
  v_net numeric := p_net;
  v_tax numeric := p_tax;
  v_take numeric;
  v_take_tax numeric;
  v_lines jsonb := '[]'::jsonb;
begin
  for v_line in
    select b.source_line_index as line_index, b.product_id, b.remaining_quantity, b.remaining_net, b.remaining_tax
      from public.purchase_credit_note_line_balance_view b
     where b.purchase_invoice_id = p_purchase_id and b.remaining_net + b.remaining_tax > 0
     order by (p_product_id is not null and b.product_id = p_product_id) desc nulls last, (b.product_id is null) desc,
              (b.remaining_net >= p_net and b.remaining_tax >= p_tax) desc, b.remaining_net desc, b.source_line_index
  loop
    exit when v_net <= 0 and v_tax <= 0;
    v_take := least(v_net, v_line.remaining_net);
    v_take_tax := least(case when v_take = v_net then v_tax else public.clp_round(v_tax * v_take / greatest(v_net, 1)) end, v_line.remaining_tax);
    continue when v_take + v_take_tax <= 0;
    v_lines := v_lines || jsonb_build_object(
      'line_index', v_line.line_index, 'net_amount', v_take, 'tax_amount', v_take_tax, 'disposition', 'financial_only',
      'credited_quantity', case when p_quantity is not null and v_line.product_id = p_product_id then least(p_quantity, v_line.remaining_quantity) else 0 end);
    v_net := v_net - v_take;
    v_tax := v_tax - v_take_tax;
  end loop;
  return case when v_net <= 0 and v_tax <= 0 then v_lines end;
end
$$;

-- La nota de lo que el proveedor dijo que deja a favor. Lo que ya está en los libros por
-- esa compra no se anota otra vez. Tiene documento sólo la parte que la compra tenía de
-- más contra su factura electrónica; el IVA del resto espera a que él mande su nota.
create or replace function public.supplier_due_note_internal(p_due_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  d public.supplier_dues%rowtype;
  v_purchase public.purchase_invoices%rowtype;
  v_billed numeric;
  v_above numeric := 0;
  v_need numeric;
  v_tax numeric := 0;
  v_documented numeric := 0;
  v_lines jsonb;
  v_covered numeric;
  v_last uuid;
  v_note uuid;
begin
  select * into d from public.supplier_dues where id = p_due_id for update;
  if not found or d.kind <> 'money' or d.state <> 'open' or d.source = 'books' or d.purchase_invoice_id is null then return null; end if;
  select * into v_purchase from public.purchase_invoices where id = d.purchase_invoice_id and tenant_id = d.tenant_id for update;
  if not found or v_purchase.status not in ('confirmed', 'received', 'paid') then return null; end if;

  -- Las notas de esta compra que no son de otra deuda son de ésta.
  select coalesce(sum(n.total_amount), 0), (array_agg(n.id order by n.created_at desc))[1] into v_covered, v_last
    from public.purchase_credit_notes n
   where n.purchase_invoice_id = v_purchase.id and n.status = 'posted'
     and not exists (select 1 from public.supplier_dues other where other.id <> d.id and other.credit_note_id = n.id);
  v_need := least(d.amount - v_covered, v_purchase.total - v_purchase.credited_amount);
  select doc.total_amount into v_billed
    from public.received_tax_documents doc
   where doc.tenant_id = d.tenant_id and doc.supplier_id = d.supplier_id and doc.document_type_code in ('33', '34')
     and doc.normalized_folio = regexp_replace(coalesce(nullif(btrim(v_purchase.supplier_invoice_number), ''), v_purchase.invoice_number, ''), '[^0-9]', '', 'g')
   order by doc.received_at desc limit 1;
  if v_billed is not null then
    v_above := public.clp_round(greatest(v_purchase.total - v_purchase.credited_amount - v_billed, 0));
    if abs(v_above - v_need) <= 2 then v_need := v_above; end if;
  end if;
  -- Lo que se pagó de más ya está a favor: sólo falta lo que la compra tenga sobre su factura.
  if d.reason = 'overpaid' then v_need := least(v_need, v_above); end if;

  if v_need > 1 then
    v_need := public.clp_round(v_need);
    v_above := least(v_need, v_above);
    if v_purchase.tax_treatment <> 'no_tax' then
      v_tax := v_need - public.clp_round(v_need / 1.19);
      v_documented := v_above - public.clp_round(v_above / 1.19);
    end if;
    v_lines := public.supplier_credit_lines_internal(v_purchase.id, v_need - v_tax, v_tax, d.product_id, d.quantity);
    if v_lines is null then return null; end if;
    v_note := (public.purchase_credit_note_post_internal(d.tenant_id, null, v_purchase.id, v_lines, now(),
      case when d.reason in ('missing', 'damaged') then 'goods_return' when d.reason in ('overpaid', 'swapped') then 'invoice_correction' when d.reason in ('price', 'freight') then 'price_adjustment' else 'other' end,
      public.supplier_due_reason_internal(d), null,
      'supplier-due:' || d.id || ':' || (select count(*) from public.purchase_credit_notes n where n.tenant_id = d.tenant_id and n.idempotency_key like 'supplier-due:' || d.id || ':%'),
      v_documented) ->> 'purchase_credit_note_id')::uuid;
  end if;
  update public.supplier_dues x set credit_note_id = coalesce(v_note, v_last, x.credit_note_id), updated_at = clock_timestamp()
   where x.id = d.id and x.credit_note_id is distinct from coalesce(v_note, v_last, x.credit_note_id);
  return v_note;
end
$$;

-- La nota electrónica del proveedor llegó por correo: es la que vale. Reemplaza a la que
-- hizo el sistema, le pone su número a la que hizo una persona, o entra por primera vez.
create or replace function public.supplier_credit_document_internal(p_document_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  doc public.received_tax_documents%rowtype;
  v_purchase uuid;
  v_was record;
  v_lines jsonb;
  v_note uuid;
begin
  select * into doc from public.received_tax_documents where id = p_document_id for update;
  if not found or doc.document_type_code <> '61' or doc.status <> 'captured' or doc.supplier_id is null or doc.total_amount <= 0 then return null; end if;
  select pi.id into v_purchase
    from public.purchase_invoices pi
   where pi.tenant_id = doc.tenant_id and pi.supplier_id = doc.supplier_id and pi.status in ('confirmed', 'received', 'paid')
     and exists (
       select 1 from jsonb_array_elements(case when jsonb_typeof(doc.metadata->'references') = 'array' then doc.metadata->'references' else '[]'::jsonb end) ref
        where ref->>'type' in ('33', '34')
          and regexp_replace(ref->>'folio', '[^0-9]', '', 'g') = regexp_replace(coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number, ''), '[^0-9]', '', 'g'))
   order by pi.date desc limit 1
   for update;
  if v_purchase is null then return null; end if;

  select n.id into v_note from public.purchase_credit_notes n
   where n.purchase_invoice_id = v_purchase and n.status = 'posted'
     and regexp_replace(coalesce(n.supplier_credit_note_number, ''), '[^0-9]', '', 'g') = doc.normalized_folio limit 1;
  if v_note is null then
    -- La que ya estaba por lo mismo; si el sistema hizo una sola, es ésa aunque cambie el monto.
    select n.id, n.created_by, n.supplier_credit_note_number into v_was
      from public.purchase_credit_notes n
     where n.purchase_invoice_id = v_purchase and n.status = 'posted' and n.supplier_credit_note_number is null
       and (abs(n.total_amount - doc.total_amount) <= 1
            or (n.created_by is null and 1 = (select count(*) from public.purchase_credit_notes other
                 where other.purchase_invoice_id = v_purchase and other.status = 'posted' and other.supplier_credit_note_number is null and other.created_by is null)))
     order by abs(n.total_amount - doc.total_amount), n.created_at limit 1;
    if v_was.id is not null and v_was.created_by is not null then
      update public.purchase_credit_notes n set supplier_credit_note_number = doc.display_folio where n.id = v_was.id;
      v_note := v_was.id;
    else
      if v_was.id is not null then
        perform public.purchase_credit_note_void_internal(doc.tenant_id, null, v_was.id, 'Llegó la nota de crédito electrónica ' || doc.display_folio, 'supplier-credit-document:' || doc.id);
      end if;
      v_lines := public.supplier_credit_lines_internal(v_purchase, doc.total_amount - doc.tax_amount, doc.tax_amount);
      if v_lines is null then raise exception 'La nota % no cabe en su compra', doc.display_folio; end if;
      v_note := (public.purchase_credit_note_post_internal(doc.tenant_id, null, v_purchase, v_lines, now(), 'goods_return',
        'Nota de crédito electrónica ' || doc.display_folio, doc.display_folio, 'supplier-credit-document:' || doc.id) ->> 'purchase_credit_note_id')::uuid;
      update public.supplier_dues d set credit_note_id = v_note, amount = doc.total_amount, updated_at = clock_timestamp()
       where d.credit_note_id = v_was.id;
    end if;
  end if;
  update public.received_tax_documents r set status = 'validated', metadata = r.metadata || jsonb_build_object('credit_note', v_note) where r.id = doc.id;
  return v_note;
end
$$;

-- 4. Descontarlo y cerrarlo -----------------------------------------------------------

-- Lo que debe por una compra se descuenta de otra, y la deuda queda cerrada.
create or replace function public.supplier_credit_apply_internal(p_due_id uuid, p_to_invoice_id uuid, p_author uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  insert into public.supplier_credit_applications (tenant_id, supplier_id, from_invoice_id, to_invoice_id, due_id, amount, created_by)
  select d.tenant_id, d.supplier_id, d.purchase_invoice_id, pi.id, d.id, least(public.clp_round(d.amount), c.supplier_credit_balance, pi.balance), p_author
    from public.supplier_dues d
    join public.purchase_invoices c on c.id = d.purchase_invoice_id and c.tenant_id = d.tenant_id
    join public.purchase_invoices pi on pi.id = p_to_invoice_id and pi.tenant_id = d.tenant_id
   where d.id = p_due_id;
  update public.supplier_dues d
     set state = 'settled', settled_how = 'payment', settled_invoice_id = p_to_invoice_id, settled_at = clock_timestamp(), closed_by = p_author, updated_at = clock_timestamp()
   where d.id = p_due_id;
end
$$;

-- Una compra que quedó debiendo justo lo que el proveedor debe: se paga con eso. Con una
-- sola deuda o con todas juntas; si no calza al peso, no se toca.
create or replace function public.supplier_credit_settle_internal(p_tenant_id uuid, p_supplier_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_debt record;
  v_credit record;
  v_left numeric;
  v_done integer := 0;
begin
  -- La compra que se anuló, o que ya no tiene ese saldo, suelta lo descontado, y vuelve a
  -- deberse.
  update public.supplier_credit_applications a set voided_at = clock_timestamp()
   where a.tenant_id = p_tenant_id and a.voided_at is null and (p_supplier_id is null or a.supplier_id = p_supplier_id)
     and exists (
       select 1 from public.purchase_invoices pi
        where (pi.id in (a.from_invoice_id, a.to_invoice_id) and pi.status not in ('confirmed', 'received', 'paid'))
           or (pi.id = a.from_invoice_id and pi.supplier_credit_used > greatest(greatest(pi.paid_amount - pi.supplier_refunded_amount, 0) - greatest(pi.total - pi.credited_amount, 0), 0))
           or (pi.id = a.to_invoice_id and pi.supplier_credit_received > greatest(greatest(pi.total - pi.credited_amount, 0) - greatest(pi.paid_amount - pi.supplier_refunded_amount, 0), 0)));
  update public.supplier_dues d
     set state = 'open', settled_at = null, settled_how = null, settled_invoice_id = null, closed_by = null, updated_at = clock_timestamp()
   where d.tenant_id = p_tenant_id and (p_supplier_id is null or d.supplier_id = p_supplier_id) and d.state = 'settled' and d.settled_how = 'payment'
     and not exists (select 1 from public.supplier_credit_applications a where a.due_id = d.id and a.voided_at is null);

  for v_debt in
    select pi.id, pi.supplier_id, pi.balance, pi.date
      from public.purchase_invoices pi
     where pi.tenant_id = p_tenant_id and (p_supplier_id is null or pi.supplier_id = p_supplier_id)
       and pi.status in ('confirmed', 'received', 'paid') and pi.balance > 0
       and exists (select 1 from public.supplier_dues d
                    where d.tenant_id = pi.tenant_id and d.supplier_id = pi.supplier_id and d.kind = 'money' and d.state = 'open' and d.purchase_invoice_id <> pi.id)
     order by pi.date, pi.id
     for update of pi
  loop
    v_left := v_debt.balance;
    for v_credit in
      with owed as (
        select d.id, d.purchase_invoice_id as from_id, d.amount, c.date, sum(d.amount) over () as all_of_them
          from public.supplier_dues d
          join public.purchase_invoices c on c.id = d.purchase_invoice_id and c.tenant_id = d.tenant_id
         where d.tenant_id = p_tenant_id and d.supplier_id = v_debt.supplier_id and d.kind = 'money' and d.state = 'open' and c.id <> v_debt.id
           and c.status in ('confirmed', 'received', 'paid') and c.supplier_credit_balance > 0 and c.supplier_credit_balance >= d.amount - 1 and c.date <= v_debt.date + interval '1 day'
           -- Lo que una persona soltó no se vuelve a juntar.
           and not exists (select 1 from public.supplier_credit_applications a where a.due_id = d.id and a.to_invoice_id = v_debt.id and a.voided_by is not null)
      ), one as (
        select o.id from owed o where abs(o.amount - v_debt.balance) <= 1 order by o.date, o.id limit 1
      )
      select o.* from owed o
       where o.id = (select one.id from one) or (not exists (select 1 from one) and abs(o.all_of_them - v_debt.balance) <= 1)
       order by o.date, o.id
    loop
      exit when v_left <= 0;
      perform public.supplier_credit_apply_internal(v_credit.id, v_debt.id, null);
      select pi.balance into v_left from public.purchase_invoices pi where pi.id = v_debt.id;
      v_done := v_done + 1;
    end loop;
  end loop;
  return v_done;
end
$$;

-- La pasada: anota lo que se pagó de más y lo que faltó en una caja, hace la nota de lo que
-- el proveedor confirmó, descuenta lo que calza y cierra lo que quedó saldado.
create or replace function public.supplier_dues_settle_internal(p_tenant_id uuid, p_supplier_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_one record;
  v_done integer := 0;
begin
  for v_one in
    select doc.id from public.received_tax_documents doc
     where doc.tenant_id = p_tenant_id and (p_supplier_id is null or doc.supplier_id = p_supplier_id)
       and doc.document_type_code = '61' and doc.status = 'captured' and doc.supplier_id is not null
     order by doc.received_at, doc.id
  loop
    begin
      if public.supplier_credit_document_internal(v_one.id) is not null then v_done := v_done + 1; end if;
    exception when others then
      raise warning 'supplier_credit_document document=% error=%', v_one.id, sqlerrm;
    end;
  end loop;

  -- El descuento que se dio en una compra que quedó debiendo justo eso.
  update public.supplier_dues d set purchase_invoice_id = found.id, updated_at = clock_timestamp()
    from public.supplier_dues due
    cross join lateral (
      select (array_agg(pi.id))[1] as id, count(*) as many from public.purchase_invoices pi
       where pi.tenant_id = due.tenant_id and pi.supplier_id = due.supplier_id and pi.status in ('confirmed', 'received', 'paid')
         and pi.paid_amount > 0 and abs(pi.balance - due.amount) <= 1 and pi.date >= coalesce(due.said_at, due.created_at) - interval '1 day') found
   where due.tenant_id = p_tenant_id and (p_supplier_id is null or due.supplier_id = p_supplier_id)
     and due.kind = 'money' and due.state = 'open' and due.purchase_invoice_id is null and due.amount is not null and found.many = 1 and d.id = due.id;

  for v_one in
    select d.id from public.supplier_dues d
     where d.tenant_id = p_tenant_id and (p_supplier_id is null or d.supplier_id = p_supplier_id)
       and d.kind = 'money' and d.state = 'open' and d.source <> 'books' and d.purchase_invoice_id is not null
     order by d.created_at, d.id
  loop
    begin
      if public.supplier_due_note_internal(v_one.id) is not null then v_done := v_done + 1; end if;
    exception when others then
      raise warning 'supplier_due_note due=% error=%', v_one.id, sqlerrm;
    end;
  end loop;

  -- Lo que está a favor en los libros y no explica ninguna de las otras. Hasta un peso es
  -- redondeo.
  for v_one in
    select pi.id, pi.supplier_id, pi.supplier_credit_balance - coalesce(told.amount, 0) as rest, books.id as due_id, books.amount as was,
           (select n.id from public.purchase_credit_notes n where n.purchase_invoice_id = pi.id and n.status = 'posted'
               and not exists (select 1 from public.supplier_dues other where other.credit_note_id = n.id and other.source <> 'books') order by n.created_at desc limit 1) as note_id
      from public.purchase_invoices pi
      left join lateral (select sum(d.amount) as amount from public.supplier_dues d where d.purchase_invoice_id = pi.id and d.kind = 'money' and d.state = 'open' and d.source <> 'books') told on true
      left join public.supplier_dues books on books.purchase_invoice_id = pi.id and books.kind = 'money' and books.source = 'books' and books.state = 'open'
     where pi.tenant_id = p_tenant_id and (p_supplier_id is null or pi.supplier_id = p_supplier_id) and pi.supplier_id is not null and pi.status in ('confirmed', 'received', 'paid')
       and (pi.supplier_credit_balance > 1 or books.id is not null)
       and (books.id is not null or not exists (
         select 1 from public.supplier_dues d where d.purchase_invoice_id = pi.id and d.kind = 'money' and (d.state in ('claimed', 'dropped') or (d.state = 'settled' and d.settled_how in ('person', 'nothing')))))
  loop
    if v_one.due_id is null and v_one.rest > 1 then
      insert into public.supplier_dues (tenant_id, supplier_id, kind, reason, amount, purchase_invoice_id, credit_note_id, source)
      values (p_tenant_id, v_one.supplier_id, 'money', case when v_one.note_id is null then 'overpaid' else 'other' end, v_one.rest, v_one.id, v_one.note_id, 'books')
      on conflict do nothing;
    elsif v_one.due_id is not null and v_one.rest > 1 and v_one.rest <> v_one.was then
      update public.supplier_dues d set amount = v_one.rest, updated_at = clock_timestamp() where d.id = v_one.due_id;
    end if;
  end loop;

  -- Lo que faltó en una caja: si una nota ya cubrió esa línea, el faltante quedó resuelto.
  insert into public.purchase_receipt_resolution_allocations (tenant_id, case_id, resolution_group_id, outcome, resolved_quantity, operation_id, purchase_credit_note_line_id, reason, resolved_at)
  select distinct on (c.id) c.tenant_id, c.id, note.id, 'credit_note', least(c.open_quantity, line.credited_quantity), note.operation_id, line.id, note.reason, note.issue_date
    from public.purchase_receipt_resolution_case_view c
    join public.purchase_invoices pi on pi.id = c.purchase_invoice_id and pi.tenant_id = c.tenant_id
    join public.purchase_credit_note_lines line on line.purchase_invoice_id = c.purchase_invoice_id and line.source_line_key = c.source_line_key and line.credited_quantity > 0
    join public.purchase_credit_notes note on note.id = line.purchase_credit_note_id and note.status = 'posted'
   where c.tenant_id = p_tenant_id and (p_supplier_id is null or pi.supplier_id = p_supplier_id)
     and c.receipt_status = 'posted' and c.effective_status in ('open', 'partially_resolved') and c.open_quantity > 0
     and not exists (select 1 from public.purchase_receipt_resolution_allocations used where used.purchase_credit_note_line_id = line.id)
   order by c.id, note.created_at
  on conflict do nothing;
  insert into public.supplier_dues (tenant_id, supplier_id, kind, reason, item, quantity, product_id, purchase_invoice_id, case_id, source)
  select c.tenant_id, pi.supplier_id, 'goods', case c.discrepancy_kind when 'damaged' then 'damaged' when 'rejected' then 'swapped' else 'missing' end,
         left(coalesce(nullif(btrim(p.website_name), ''), nullif(btrim(p.name), ''), nullif(btrim(c.product_name), ''), 'Línea ' || (c.source_line_index + 1)), 160),
         c.open_quantity, c.product_id, pi.id, c.id, 'books'
    from public.purchase_receipt_resolution_case_view c
    join public.purchase_invoices pi on pi.id = c.purchase_invoice_id and pi.tenant_id = c.tenant_id
    left join public.products p on p.id = c.product_id and p.tenant_id = c.tenant_id
   where c.tenant_id = p_tenant_id and (p_supplier_id is null or pi.supplier_id = p_supplier_id) and pi.supplier_id is not null
     and pi.status in ('confirmed', 'received', 'paid') and c.receipt_status = 'posted' and c.effective_status in ('open', 'partially_resolved')
     and c.open_quantity between 1 and 9999 and c.received_at > now() - interval '180 days'
     and not exists (
       select 1 from public.supplier_dues d
        where d.case_id = c.id or (d.purchase_invoice_id = pi.id and d.source <> 'books' and d.reason in ('missing', 'damaged', 'swapped')))
  on conflict do nothing;
  update public.supplier_dues d
     set state = 'settled', settled_at = clock_timestamp(), updated_at = clock_timestamp(),
         settled_how = case when c.effective_status = 'voided' then 'nothing'
                            when c.resolution_history @> '[{"outcome": "later_delivery", "is_effective": true}]' then 'arrived'
                            when c.resolution_history @> '[{"outcome": "credit_note", "is_effective": true}]' then 'invoice' else 'nothing' end
    from public.purchase_receipt_resolution_case_view c
   where d.tenant_id = p_tenant_id and (p_supplier_id is null or d.supplier_id = p_supplier_id)
     and d.kind = 'goods' and d.state in ('claimed', 'open') and c.id = d.case_id and c.tenant_id = p_tenant_id and c.effective_status in ('resolved', 'voided');

  v_done := v_done + public.supplier_credit_settle_internal(p_tenant_id, p_supplier_id);

  -- Lo que se dijo descontado y su compra se ingresó después.
  for v_one in
    select d.id, d.closed_by from public.supplier_dues d
     where d.tenant_id = p_tenant_id and (p_supplier_id is null or d.supplier_id = p_supplier_id)
       and d.kind = 'money' and d.state = 'open' and d.discounted_at is not null
       and exists (select 1 from public.purchase_invoices pi
                    where pi.tenant_id = d.tenant_id and pi.supplier_id = d.supplier_id and pi.id is distinct from d.purchase_invoice_id
                      and pi.created_at > d.discounted_at and pi.paid_amount > 0 and pi.status in ('confirmed', 'received', 'paid'))
  loop
    begin
      perform public.supplier_due_close_internal(p_tenant_id, v_one.closed_by, v_one.id, 'discounted');
    exception when others then
      raise warning 'supplier_due_discounted due=% error=%', v_one.id, sqlerrm;
    end;
  end loop;

  -- Ya no hay nada a favor por esa compra: devolvieron la plata, o la compra no estaba
  -- pagada entera y la nota le bajó lo que se debía.
  update public.supplier_dues d
     set state = 'settled', settled_at = clock_timestamp(), updated_at = clock_timestamp(),
         settled_how = case when pi.supplier_refunded_amount > 0 then 'refund' when pi.credited_amount > 0 then 'invoice' else 'nothing' end,
         settled_invoice_id = case when pi.supplier_refunded_amount = 0 and pi.credited_amount > 0 then pi.id end
    from public.purchase_invoices pi
   where d.tenant_id = p_tenant_id and (p_supplier_id is null or d.supplier_id = p_supplier_id)
     and d.kind = 'money' and d.state = 'open' and pi.id = d.purchase_invoice_id and pi.supplier_credit_balance <= 1
     and (d.source = 'books' or d.credit_note_id is not null or pi.supplier_refunded_amount > 0);
  return v_done;
end
$$;

-- 5. Lo que ve y decide una persona ----------------------------------------------------

create or replace function public.supplier_dues_rows_internal(p_tenant_id uuid, p_supplier_id uuid)
returns jsonb
language sql
stable security definer
set search_path = pg_catalog, public
as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'id', d.id, 'supplier_id', d.supplier_id, 'supplier', s.name, 'kind', d.kind, 'state', d.state, 'reason', d.reason,
           'amount', d.amount, 'item', d.item, 'quantity', d.quantity,
           'invoice', case when pi.id is not null then jsonb_build_object('id', pi.id, 'number', coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number),
                                                                          'on', public.tenant_business_date(pi.tenant_id, pi.date)) end,
           'note', note.credit_note_number, 'official', note.supplier_credit_note_number, 'quote', d.quote, 'said_at', d.said_at,
           'chat', d.conversation_id, 'message', d.message_id, 'since', coalesce(d.said_at, d.created_at), 'discounted', case when d.discounted_at is not null then true end))
         order by s.name, d.kind desc, coalesce(d.said_at, d.created_at), d.id), '[]'::jsonb)
    from public.supplier_dues d
    join public.suppliers s on s.id = d.supplier_id and s.tenant_id = d.tenant_id
    left join public.purchase_invoices pi on pi.id = d.purchase_invoice_id and pi.tenant_id = d.tenant_id
    left join public.purchase_credit_notes note on note.id = d.credit_note_id and note.status = 'posted'
   where d.tenant_id = p_tenant_id and d.state in ('claimed', 'open') and (p_supplier_id is null or d.supplier_id = p_supplier_id)
$$;

-- Lo que se debe hoy. De un solo proveedor, también en qué quedó lo de los últimos 60 días.
create or replace function public.supplier_dues_v1(p_supplier_id uuid default null)
returns jsonb
language plpgsql
stable security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_dues_forbidden' using errcode = '42501';
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'dues', public.supplier_dues_rows_internal(v_tenant, p_supplier_id),
    'money', public.can_manage_tenant_accounting(v_tenant),
    'closed', case when p_supplier_id is not null then (
      select jsonb_agg(row_data order by settled_at desc) from (
        select d.settled_at, jsonb_strip_nulls(jsonb_build_object(
                 'id', d.id, 'kind', d.kind, 'state', d.state, 'how', d.settled_how, 'amount', d.amount, 'item', d.item, 'quantity', d.quantity, 'at', d.settled_at,
                 'invoice', (select coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number) from public.purchase_invoices pi where pi.id = d.purchase_invoice_id),
                 'settled_in', (select coalesce(nullif(btrim(pi.supplier_invoice_number), ''), pi.invoice_number) from public.purchase_invoices pi where pi.id = d.settled_invoice_id))) as row_data
          from public.supplier_dues d
         where d.tenant_id = v_tenant and d.supplier_id = p_supplier_id and d.state in ('settled', 'dropped') and d.settled_at > now() - interval '60 days'
         order by d.settled_at desc limit 10) recent) end));
end
$$;

-- `arrived`: llegó la pieza, y si faltaba en una caja entra al stock. `discounted`: ya lo
-- descontaron. `dropped`: no corresponde. `open`: se deshace lo anterior. La llama una
-- persona, o el sistema cuando el proveedor lo dice por el chat (sin autor).
create or replace function public.supplier_due_close_internal(p_tenant_id uuid, p_author uuid, p_due_id uuid, p_how text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  d public.supplier_dues%rowtype;
  v_purchase public.purchase_invoices%rowtype;
  v_debt public.purchase_invoices%rowtype;
  v_note uuid;
  v_case record;
  v_how text := 'person';
  v_where uuid;
begin
  select * into d from public.supplier_dues x where x.id = p_due_id and x.tenant_id = p_tenant_id for update;
  if not found then raise exception 'supplier_due_not_found' using errcode = 'P0002'; end if;
  if p_how is null or p_how not in ('dropped', 'open', case d.kind when 'goods' then 'arrived' else 'discounted' end) then
    raise exception 'supplier_due_invalid' using errcode = '22023';
  end if;
  if d.purchase_invoice_id is not null then
    select * into v_purchase from public.purchase_invoices pi where pi.id = d.purchase_invoice_id and pi.tenant_id = p_tenant_id for update;
  end if;
  -- La nota que hizo el sistema por esta deuda, mientras no se haya descontado.
  select n.id into v_note from public.purchase_credit_notes n
   where n.id = d.credit_note_id and n.status = 'posted' and n.created_by is null and n.supplier_credit_note_number is null
     and not exists (select 1 from public.supplier_credit_applications a where a.due_id = d.id and a.voided_at is null);

  if p_how = 'open' then
    -- Lo que entró al stock se deshace anulando esa recepción, en la compra.
    if d.settled_how = 'arrived' and d.case_id is not null then return; end if;
    if d.settled_how = 'payment' then
      update public.supplier_credit_applications a set voided_at = clock_timestamp(), voided_by = p_author
       where a.due_id = d.id and a.voided_at is null;
    end if;
    update public.supplier_dues x
       set state = 'open', settled_at = null, settled_how = null, settled_invoice_id = null, discounted_at = null, closed_by = null, updated_at = clock_timestamp()
     where x.id = d.id and (x.state in ('settled', 'dropped') or x.discounted_at is not null) and (x.kind = 'goods' or x.amount is not null);
    return;
  end if;
  if d.state not in ('claimed', 'open') then return; end if;

  if p_how = 'arrived' then
    v_how := 'arrived';
    if d.case_id is not null then
      select c.source_line_index, c.open_quantity into v_case from public.purchase_receipt_resolution_case_view c
       where c.id = d.case_id and c.tenant_id = p_tenant_id and c.receipt_status = 'posted' and c.open_quantity > 0;
      if found then
        -- Lo que entra al stock lo cuenta una persona.
        if p_author is null then return; end if;
        perform public.create_purchase_goods_receipt(d.purchase_invoice_id, jsonb_build_array(jsonb_build_object('line_index', v_case.source_line_index, 'accepted_quantity', v_case.open_quantity)),
                                                     now(), null, null, null, 'supplier-due:' || d.id);
      end if;
    end if;
  elsif p_how = 'dropped' then
    if v_note is not null then
      perform public.purchase_credit_note_void_internal(p_tenant_id, p_author, v_note, 'No correspondía', 'supplier-due-drop:' || d.id || ':' || v_note);
    end if;
  else
    -- La compra que quedó debiendo: ahí fue el descuento.
    select * into v_debt from public.purchase_invoices pi
     where pi.tenant_id = p_tenant_id and pi.supplier_id = d.supplier_id and pi.id is distinct from d.purchase_invoice_id
       and pi.date >= coalesce(v_purchase.date, d.said_at, d.created_at) - interval '1 day'
       and pi.status in ('confirmed', 'received', 'paid') and pi.balance > 0
     order by abs(pi.balance - coalesce(d.amount, 0)), pi.date limit 1
     for update;
    if v_debt.id is not null and v_purchase.supplier_credit_balance > 0 and d.amount is not null then
      perform public.supplier_credit_apply_internal(d.id, v_debt.id, p_author);
      return;
    elsif v_debt.id is not null and d.purchase_invoice_id is null and d.amount is not null then
      -- No se sabía de qué compra era: la nota va en la que trae el descuento.
      update public.supplier_dues x set state = 'open', purchase_invoice_id = v_debt.id, amount = least(x.amount, v_debt.balance) where x.id = d.id;
      if public.supplier_due_note_internal(d.id) is not null then
        v_how := 'invoice';
        v_where := v_debt.id;
      end if;
    elsif d.discounted_at is null and d.amount is not null and exists (
        select 1 from public.supplier_orders so
         where so.tenant_id = p_tenant_id and so.supplier_id = d.supplier_id and so.closed_at is null
           and so.ordered_at > coalesce(d.said_at, v_purchase.date, d.created_at) - interval '1 day'
           and public.supplier_order_purchase_internal(so) is null) then
      -- Hay un pedido en camino: se sabrá al ingresarlo.
      update public.supplier_dues x set state = 'open', discounted_at = clock_timestamp(), closed_by = p_author, updated_at = clock_timestamp() where x.id = d.id;
      return;
    elsif v_note is not null then
      -- Se lo descontaron dentro de la factura siguiente: la nota ya no va.
      perform public.purchase_credit_note_void_internal(p_tenant_id, p_author, v_note, 'Descontada en la factura siguiente', 'supplier-due-close:' || d.id || ':' || v_note);
      v_how := 'invoice';
      select pi.id into v_where from public.purchase_invoices pi
       where pi.tenant_id = p_tenant_id and pi.supplier_id = d.supplier_id and pi.id is distinct from d.purchase_invoice_id
         and pi.date > v_purchase.date and pi.status in ('confirmed', 'received', 'paid') order by pi.date desc limit 1;
    end if;
  end if;
  update public.supplier_dues x
     set state = case p_how when 'dropped' then 'dropped' else 'settled' end, settled_how = v_how, settled_invoice_id = v_where,
         settled_at = clock_timestamp(), closed_by = p_author, updated_at = clock_timestamp()
   where x.id = d.id;
end
$$;

create or replace function public.supplier_due_close_v1(p_due_id uuid, p_how text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_kind text;
  v_supplier uuid;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_dues_forbidden' using errcode = '42501';
  end if;
  select d.kind, d.supplier_id into v_kind, v_supplier from public.supplier_dues d where d.id = p_due_id and d.tenant_id = v_tenant;
  if not found then raise exception 'supplier_due_not_found' using errcode = 'P0002'; end if;
  -- La plata mueve notas de crédito: es de quien lleva la contabilidad.
  if v_kind = 'money' and not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'supplier_dues_forbidden' using errcode = '42501';
  end if;
  perform public.supplier_due_close_internal(v_tenant, auth.uid(), p_due_id, p_how);
  return jsonb_build_object('dues', public.supplier_dues_rows_internal(v_tenant, v_supplier));
end
$$;

-- 6. Al ingresar la caja ---------------------------------------------------------------

do $box$
declare
  source text;
  pair text[];
begin
  -- Lo que se pagó antes de que facturaran es el total del pedido, no el de la factura.
  source := pg_get_functiondef('public.supplier_order_bill_internal(uuid)'::regprocedure);
  if source not like '%ordered_total%' then
    if cardinality(string_to_array(source, 'total_amount = d.total_amount, unbilled = v_unbilled')) <> 2 then raise exception 'Revisar la factura del pedido'; end if;
    execute replace(source, 'total_amount = d.total_amount, unbilled = v_unbilled',
                    'total_amount = d.total_amount, unbilled = v_unbilled, ordered_total = coalesce(so.ordered_total, so.total_amount)');
  end if;

  source := pg_get_functiondef('public.supplier_order_payment_internal(public.supplier_orders,numeric)'::regprocedure);
  if source not like '%ordered_total%' then
    foreach pair slice 1 in array array[
      ['           abs(r.amount - (p_order).total_amount) <= 1 as as_ordered,',
       '           abs(r.amount - coalesce((p_order).ordered_total, (p_order).total_amount)) <= 1 as as_ordered,
           -- Se pagó con lo que el proveedor debía ya descontado.
           coalesce((select sum(due.supplier_credit_balance) from public.purchase_invoices due
                      where due.tenant_id = (p_order).tenant_id and due.supplier_id = (p_order).supplier_id and due.supplier_credit_balance > 0
                     having abs(coalesce(p_total, (p_order).total_amount) - sum(due.supplier_credit_balance) - r.amount) <= 1), 0) > 0 as credited,'],
      ['            and abs((p_order).total_amount - r.amount) > 1', '            and abs((p_order).total_amount - r.amount) > 1 and abs(coalesce((p_order).ordered_total, 0) - r.amount) > 1'],
      ['(o.exact or o.as_ordered or o.amount between (p_order).total_amount * 0.5 and (p_order).total_amount * 1.1))',
       '(o.exact or o.as_ordered or o.credited or o.amount between (p_order).total_amount * 0.5 and greatest((p_order).total_amount, coalesce((p_order).ordered_total, 0)) * 1.1))'],
      ['   order by o.exact desc, o.as_ordered desc, o.booking_date', '   order by o.exact desc, o.credited desc, o.as_ordered desc, o.booking_date']]
    loop
      if cardinality(string_to_array(source, pair[1])) <> 2 then raise exception 'Revisar el pago del pedido: %', left(pair[1], 70); end if;
      source := replace(source, pair[1], pair[2]);
    end loop;
    execute source;
  end if;

  -- El pago es el que salió del banco. Lo de más queda a favor, y lo de menos se descuenta
  -- de lo que el proveedor debía, si calza.
  source := pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure);
  if source not like '%app.supplier_overpayment%' then
    foreach pair slice 1 in array array[
      ['      begin
        insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
        values (v_tenant, v_invoice.id, v_method, least(v_paid.amount, v_total), (v_paid.booked_on',
       '      begin
        perform set_config(''app.supplier_overpayment'', v_invoice.id::text, true);
        insert into public.purchase_payments (tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
        values (v_tenant, v_invoice.id, v_method, v_paid.amount, (v_paid.booked_on'],
      ['      if v_payment is not null and abs(v_paid.amount - v_total) <= 1 then', '      perform set_config(''app.supplier_overpayment'', '''', true);
      if v_payment is not null then'],
      ['  update public.supplier_orders so set updated_at = clock_timestamp() where so.id = v_order.id;

  return (', '  update public.supplier_orders so set updated_at = clock_timestamp() where so.id = v_order.id;

  -- Una deuda del proveedor nunca detiene su caja.
  begin
    perform public.supplier_dues_settle_internal(v_tenant, v_order.supplier_id);
  exception when others then
    raise warning ''supplier_dues order=% error=%'', v_order.id, sqlerrm;
  end;

  return (']]
    loop
      if cardinality(string_to_array(source, pair[1])) <> 2 then raise exception 'Revisar el ingreso de la caja: %', left(pair[1], 90); end if;
      source := replace(source, pair[1], pair[2]);
    end loop;
    execute source;
  end if;

  source := pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure);
  if source not like '%supplier_dues_rows_internal%' then
    if cardinality(string_to_array(source, '    ''paid'', v_paid, ''document'', coalesce(v_bill, v_mail),')) <> 2 then raise exception 'Revisar la caja del proveedor'; end if;
    execute replace(source, '    ''paid'', v_paid, ''document'', coalesce(v_bill, v_mail),',
      '    ''paid'', v_paid, ''document'', coalesce(v_bill, v_mail),
    -- Lo que debía de antes: una pieza que puede venir en esta caja, o plata ya descontada.
    ''dues'', nullif(public.supplier_dues_rows_internal(v_tenant, v_order.supplier_id), ''[]''::jsonb),');
  end if;

  source := pg_get_functiondef('public.supplier_orders_settle_all_v1()'::regprocedure);
  if source not like '%supplier_dues_settle_internal%' then
    if cardinality(string_to_array(source, '    perform public.supplier_orders_settle_internal(v_tenant);')) <> 2 then raise exception 'Revisar la pasada de los pedidos'; end if;
    execute replace(source, '    perform public.supplier_orders_settle_internal(v_tenant);', '    perform public.supplier_orders_settle_internal(v_tenant);
    begin
      perform public.supplier_dues_settle_internal(v_tenant);
    exception when others then
      raise warning ''supplier_dues tenant=% error=%'', v_tenant, sqlerrm;
    end;');
  end if;
end
$box$;

revoke all on function
  public.supplier_credit_sums_internal(uuid), public.supplier_credit_applied_internal(), public.supplier_due_reason_internal(public.supplier_dues),
  public.purchase_credit_note_post_internal(uuid, uuid, uuid, jsonb, timestamptz, text, text, text, text, numeric),
  public.purchase_credit_note_void_internal(uuid, uuid, uuid, text, text), public.supplier_credit_lines_internal(uuid, numeric, numeric, uuid, integer),
  public.supplier_due_note_internal(uuid), public.supplier_credit_document_internal(uuid), public.supplier_credit_apply_internal(uuid, uuid, uuid),
  public.supplier_credit_settle_internal(uuid, uuid),
  public.supplier_dues_settle_internal(uuid, uuid), public.supplier_dues_rows_internal(uuid, uuid), public.supplier_due_close_internal(uuid, uuid, uuid, text)
  from public, anon, authenticated, service_role;
-- El saldo de una compra se recalcula con los permisos de quien la guarda.
grant execute on function public.supplier_credit_sums_internal(uuid) to authenticated, service_role;
revoke all on function public.supplier_dues_v1(uuid), public.supplier_due_close_v1(uuid, text),
  public.create_purchase_credit_note(uuid, jsonb, timestamptz, text, text, text, text), public.void_purchase_credit_note(uuid, text, text) from public, anon, authenticated;
grant execute on function public.supplier_dues_v1(uuid), public.supplier_due_close_v1(uuid, text),
  public.create_purchase_credit_note(uuid, jsonb, timestamptz, text, text, text, text), public.void_purchase_credit_note(uuid, text, text) to authenticated, service_role;

comment on function public.supplier_dues_v1(uuid) is 'Lo que deben los proveedores, o uno: plata a favor y piezas por mandar, con quién lo dijo y de qué compra es.';
comment on function public.supplier_due_close_v1(uuid, text) is 'Una persona dice en qué quedó: arrived (llegó), discounted (lo descontaron), dropped (no corresponde), open (deshacer).';
comment on function public.supplier_dues_settle_internal(uuid, uuid) is 'La pasada de lo que deben los proveedores: nota de crédito, descuento y cierre. Corre con supplier_orders_settle_all_v1 y al ingresar una caja.';
