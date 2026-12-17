-- La caja se cuenta al cerrar y lo que falta se explica (2026-12-17).
--
-- El taller lo pidió el 24-08-2026: «¿podría haber algún contador en el
-- programa para hacer conteo de caja? … y que haya opciones para que se
-- condiga con las facturas». El dueño preguntó 32 veces por chat cuánto
-- efectivo había.
--
-- Qué hace:
--   1. `cash_counts` guarda cada conteo: cuánto había, cuánto decía el libro,
--      quién contó y qué se anotó ahí mismo. Lo que falta o sobra va a
--      «Diferencias de Caja», así el libro queda siempre en lo contado. Nada
--      detiene a nadie: un conteo se guarda aunque no calce.
--   2. `cash_count_context_v1` dice cuánto debería haber, qué se anotó desde
--      el último conteo y qué parece faltar: un flete que el taller pagó al
--      recibir (el correo de la empresa trae el monto y su factura dice quién
--      lo paga), una venta «en efectivo» que llegó por transferencia, un
--      trabajo entregado que quedó debiendo.
--   3. `record_cash_count_v1` guarda el conteo con lo que se explicó, de una
--      vez. Si una de esas cosas falla, el conteo se guarda igual y ella queda
--      nombrada.
--   4. `record_freight_expense_v1` anota un flete de un toque, también desde
--      «Hoy», y lo enlaza a su compra, ahora o cuando se registre. De 12
--      fletes pagados entre septiembre y diciembre, 7 no estaban anotados.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- 1. Las cuentas que usa la caja
-- ---------------------------------------------------------------------------

create or replace function public.tenant_cash_account_internal(p_tenant_id uuid)
returns uuid
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  -- La caja es la cuenta del medio de pago «efectivo».
  select method.account_id
    from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'cash'
     and method.account_id is not null
   order by method.is_active desc, method.sort_order
   limit 1
$function$;

create or replace function public.cash_side_account_internal(p_tenant_id uuid, p_role text)
returns public.accounts
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_account public.accounts%rowtype;
  v_code text := case p_role when 'difference' then '6199' when 'handed' then '1102' end;
  v_type text := case p_role when 'difference' then 'expense' else 'asset' end;
begin
  if p_tenant_id is null or v_code is null then
    raise exception using errcode = '22023', message = 'cash_account_role_invalid';
  end if;
  select account.* into v_account
    from public.accounts account
   where account.tenant_id = p_tenant_id and account.type = v_type
     and account.code in (v_code, v_code || '-CAJA')
   order by account.code limit 1;
  if found then return v_account; end if;

  insert into public.accounts (tenant_id, code, name, type, category, description, is_active)
  values (
    p_tenant_id,
    -- Un plan de cuentas propio puede usar el código para otra cosa.
    case when exists (select 1 from public.accounts taken
                       where taken.tenant_id = p_tenant_id and taken.code = v_code)
         then v_code || '-CAJA' else v_code end,
    case p_role when 'difference' then 'Diferencias de Caja'
                else 'Efectivo entregado por depositar' end,
    v_type,
    case p_role when 'difference' then 'operatingExpense' else 'currentAsset' end,
    case p_role
      when 'difference' then 'Lo que falta o sobra entre el efectivo contado y el libro, y no tiene explicación todavía.'
      else 'Plata que salió de la caja para llevarla al banco y que la cartola todavía no muestra.' end,
    true)
  returning * into v_account;
  return v_account;
end;
$function$;

create or replace function public.cash_book_balance_internal(p_tenant_id uuid, p_account_id uuid)
returns numeric
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select coalesce(sum(line.debit_amount - line.credit_amount), 0)
    from public.journal_lines line
    join public.journal_entries entry
      on entry.id = line.entry_id and entry.tenant_id = line.tenant_id
   where line.tenant_id = p_tenant_id and line.account_id = p_account_id
     and entry.status = 'posted'
     and entry.entry_date <= (now() at time zone public.workshop_time_zone_internal(p_tenant_id))::date
$function$;

-- ---------------------------------------------------------------------------
-- 2. Los conteos
-- ---------------------------------------------------------------------------

create table if not exists public.cash_counts (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  cash_account_id uuid not null references public.accounts (id),
  counted_at timestamptz not null default now(),
  counted_by uuid,
  counted numeric(14, 0) not null,
  denominations jsonb,
  -- Lo que debería haber habido, con lo que se anotó al contar.
  expected numeric(14, 0) not null,
  difference numeric(14, 0) generated always as (counted - expected) stored,
  journal_entry_id uuid references public.journal_entries (id) on delete set null,
  -- `chat`: un conteo de antes de que existiera esta pantalla, como lo dijo
  -- el taller por mensaje.
  source text not null default 'count',
  note text,
  -- Lo que se anotó al contar: `{kind, amount, title, ok, …}`.
  items jsonb not null default '[]'::jsonb,
  -- Se equivocó al contar y contó de nuevo: vale el último.
  replaced_by uuid references public.cash_counts (id) on delete set null,
  operation_key text not null,
  created_at timestamptz not null default now(),
  constraint cash_counts_counted check (counted between 0 and 999999999),
  constraint cash_counts_source check (source in ('count', 'chat')),
  constraint cash_counts_note check (note is null or length(note) <= 500),
  constraint cash_counts_items check (jsonb_typeof(items) = 'array'),
  constraint cash_counts_key check (length(operation_key) between 8 and 180),
  constraint cash_counts_operation_unique unique (tenant_id, operation_key)
);

create index if not exists cash_counts_recent_idx
  on public.cash_counts (tenant_id, counted_at desc);

alter table public.cash_counts enable row level security;
drop policy if exists cash_counts_read on public.cash_counts;
create policy cash_counts_read on public.cash_counts
  for select to authenticated
  using (tenant_id = (select public.user_tenant_id())
         and (select public.messaging_is_staff_in_tenant(cash_counts.tenant_id)));
revoke all on public.cash_counts from anon, authenticated;
grant select on public.cash_counts to authenticated;
grant all on public.cash_counts to service_role;

drop trigger if exists table_changes_broadcast_insert on public.cash_counts;
create trigger table_changes_broadcast_insert
  after insert on public.cash_counts
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();
drop trigger if exists table_changes_broadcast_update on public.cash_counts;
create trigger table_changes_broadcast_update
  after update on public.cash_counts
  referencing new table as changed_rows
  for each statement execute function public.broadcast_table_changes();

-- ---------------------------------------------------------------------------
-- 3. Los fletes que el taller pagó al recibir
-- ---------------------------------------------------------------------------

create or replace function public.freight_to_record_internal(p_tenant_id uuid)
returns table (
  freight_order text, folio text, carrier text, sender text, supplier_id uuid, supplier_name text,
  order_id uuid, order_ref text, purchase_invoice_id uuid, purchase_number text,
  amount numeric, delivered_at timestamptz, received_by text
)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with boxes as materialized (
    select event.details->>'freight_order' as freight_order,
           max(event.details->>'carrier') as carrier,
           max(event.details->>'sender') as sender,
           max((event.details->>'due')::numeric) as amount,
           min(event.occurred_at) filter (where event.kind = 'delivered') as delivered_at,
           max(event.details->>'received_by') as received_by,
           (array_agg(event.supplier_id) filter (where event.supplier_id is not null))[1] as supplier_id,
           (array_agg(event.order_id) filter (where event.order_id is not null))[1] as order_id
      from public.supplier_order_events event
     where event.tenant_id = p_tenant_id and event.details ? 'freight_order'
       and event.occurred_at > now() - interval '90 days'
     group by event.details->>'freight_order'
    having min(event.occurred_at) filter (where event.kind = 'delivered') is not null
       and max((event.details->>'due')::numeric) > 0
  )
  select boxes.freight_order, bill.folio, boxes.carrier, boxes.sender, boxes.supplier_id,
         coalesce(supplier.name, initcap(boxes.sender)), boxes.order_id, orders.order_ref,
         purchase.id, purchase.number, boxes.amount, boxes.delivered_at, boxes.received_by
    from boxes
    -- La factura del flete a nombre del taller es la que prueba que lo pagó
    -- el taller: un envío pagado por quien lo mandó no trae una.
    join lateral (
      select mail.facts->>'folio' as folio
        from public.mail_messages mail
       where mail.tenant_id = p_tenant_id and mail.kind = 'freight_invoice'
         and mail.facts->>'freight_order' = boxes.freight_order and mail.facts ? 'folio'
       order by mail.received_at limit 1) bill on true
    left join public.suppliers supplier
      on supplier.id = boxes.supplier_id and supplier.tenant_id = p_tenant_id
    left join public.supplier_orders orders
      on orders.id = boxes.order_id and orders.tenant_id = p_tenant_id
    left join lateral (
      select invoice.id, coalesce(nullif(invoice.supplier_invoice_number, ''), invoice.invoice_number) as number
        from public.purchase_invoices invoice
       where invoice.tenant_id = p_tenant_id
         and (invoice.id = orders.purchase_invoice_id
              or invoice.id::text in (
                   select event.source_id from public.supplier_order_events event
                    where event.tenant_id = p_tenant_id and event.order_id = boxes.order_id
                      and event.source_type = 'purchase_invoice'))
       order by invoice.created_at limit 1) purchase on true
   where not exists (
           select 1 from public.expenses expense
            where expense.tenant_id = p_tenant_id and expense.posting_status <> 'void'
              and (regexp_replace(coalesce(expense.document_number, ''), '\D', '', 'g') in (bill.folio, boxes.freight_order)
                   or regexp_replace(coalesce(expense.reference, ''), '\D', '', 'g') in (bill.folio, boxes.freight_order)))
     -- «No corresponde» en «Hoy» también vale aquí.
     and coalesce((
           select mark.decision from public.agent_today_marks mark
            where mark.tenant_id = p_tenant_id and mark.item_key = 'freight:' || boxes.freight_order
              and mark.decision in ('done', 'dismissed', 'back')
            order by mark.created_at desc limit 1), 'back') = 'back'
$function$;

create or replace function public.link_freight_expenses_internal(p_tenant_id uuid, p_order_id uuid, p_purchase_invoice_id uuid)
returns integer
language sql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with bills as (
    select distinct mail.facts->>'folio' as folio
      from public.supplier_order_events event
      join public.mail_messages mail
        on mail.tenant_id = event.tenant_id and mail.kind = 'freight_invoice'
       and mail.facts->>'freight_order' = event.details->>'freight_order' and mail.facts ? 'folio'
     where event.tenant_id = p_tenant_id and event.order_id = p_order_id
       and event.details ? 'freight_order'
  ), linked as (
    insert into public.expense_links (tenant_id, expense_id, purchase_invoice_id, link_kind, allocated_amount, notes)
    select expense.tenant_id, expense.id, invoice.id, 'delivery', expense.total_amount,
           format('Entrega / transporte compra %s · %s',
                  coalesce(nullif(invoice.supplier_invoice_number, ''), invoice.invoice_number), invoice.supplier_name)
      from bills
      join public.expenses expense
        on expense.tenant_id = p_tenant_id and expense.document_number = bills.folio
       and expense.posting_status <> 'void'
      join public.purchase_invoices invoice
        on invoice.id = p_purchase_invoice_id and invoice.tenant_id = p_tenant_id
     where not exists (select 1 from public.expense_links link
                        where link.tenant_id = p_tenant_id and link.expense_id = expense.id)
    returning 1
  )
  select count(*)::integer from linked
$function$;

-- Un gasto que ya se pagó con plata de la caja. Es el mismo camino del
-- formulario: borrador, línea y contabilizado, con su asiento.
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
  v_expense public.expenses%rowtype;
  v_id uuid := gen_random_uuid();
  v_net numeric := round(p_total / (1 + coalesce(p_tax_rate, 0) / 100));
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
  insert into public.expenses (
    id, tenant_id, expense_number, category_id, supplier_id, supplier_name, supplier_rut,
    document_type, document_number, issue_date, currency, exchange_rate, posting_status,
    payment_status, subtotal, tax_amount, total_amount, amount_paid, balance, notes, reference,
    approval_status, approved_by, approved_at, payment_account_id, payment_method_id, created_by
  ) values (
    v_id, p_tenant_id, '', p_category_id, p_supplier_id, p_supplier_name, p_supplier_rut,
    p_document_type, p_document_number, p_at, 'CLP', 1, 'draft', 'paid', 0, 0, 0, 0, 0, p_note, p_reference,
    'approved', p_actor, now(), v_method.account_id, v_method.id, p_actor
  );
  insert into public.expense_lines (
    tenant_id, expense_id, line_index, account_id, account_code, account_name, description,
    quantity, unit_price, subtotal, tax_rate, tax_amount, total
  ) values (
    p_tenant_id, v_id, 0, (p_account).id, (p_account).code, (p_account).name, p_note,
    1, v_net, v_net, coalesce(p_tax_rate, 0), p_total - v_net, p_total
  );
  update public.expenses expense
     set posting_status = 'posted', posted_at = now(), updated_at = now()
   where expense.id = v_id
  returning * into v_expense;
  return v_expense;
end;
$function$;

-- El asiento entre la caja y «Diferencias de Caja». Con monto positivo, la caja
-- sube.
create or replace function public.post_cash_difference_internal(
  p_count public.cash_counts, p_actor uuid, p_amount numeric, p_description text, p_notes text
)
returns uuid
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_account public.accounts%rowtype;
  v_side public.accounts%rowtype;
  v_entry uuid := gen_random_uuid();
begin
  if coalesce(p_amount, 0) = 0 then return null; end if;
  select account.* into v_account
    from public.accounts account
   where account.id = (p_count).cash_account_id and account.tenant_id = (p_count).tenant_id;
  v_side := public.cash_side_account_internal((p_count).tenant_id, 'difference');
  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type, entry_type, notes,
    source_module, source_reference, source_document_type, source_document_id,
    status, total_debit, total_credit, created_by
  ) values (
    v_entry, (p_count).tenant_id, public.get_next_document_number((p_count).tenant_id, 'journal_entry'),
    ((p_count).counted_at at time zone public.workshop_time_zone_internal((p_count).tenant_id))::date,
    p_description, 'adjustment', 'adjustment', p_notes,
    'cash_counts', (p_count).id::text, 'cash_count', (p_count).id,
    'posted', abs(p_amount), abs(p_amount), p_actor);
  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount
  ) values
    ((p_count).tenant_id, v_entry, v_account.id, v_account.code, v_account.name, p_description,
     greatest(p_amount, 0), greatest(-p_amount, 0)),
    ((p_count).tenant_id, v_entry, v_side.id, v_side.code, v_side.name, p_description,
     greatest(-p_amount, 0), greatest(p_amount, 0));
  return v_entry;
end;
$function$;

-- Lo que se anota después y es de antes de un conteo ya estaba fuera de la
-- caja cuando se contó: el faltante de ese conteo baja y el libro sigue en lo
-- contado. Sin esto, el próximo conteo mostraría un sobrante que no existe.
create or replace function public.explain_cash_count_internal(
  p_tenant_id uuid, p_actor uuid, p_at timestamptz, p_item jsonb
)
returns uuid
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_count public.cash_counts%rowtype;
  v_amount numeric := (p_item->>'amount')::numeric;
begin
  select counts.* into v_count
    from public.cash_counts counts
   where counts.tenant_id = p_tenant_id and counts.replaced_by is null and counts.source = 'count'
     and counts.counted_at > p_at
   order by counts.counted_at limit 1 for update;
  if not found or coalesce(v_amount, 0) = 0 then return null; end if;
  perform public.post_cash_difference_internal(
    v_count, p_actor, -v_amount, 'Conteo de caja · explicado después', p_item->>'title');
  update public.cash_counts
     set expected = expected + v_amount, items = items || jsonb_build_array(p_item || jsonb_build_object('late', true))
   where id = v_count.id;
  return v_count.id;
end;
$function$;

-- Y si ese gasto se borra o se anula, el conteo vuelve a como estaba.
create or replace function public.unexplain_cash_count_when_expense_leaves()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_count public.cash_counts%rowtype;
  v_item jsonb;
begin
  if tg_op = 'UPDATE' and not (new.posting_status = 'void' and old.posting_status <> 'void') then return null; end if;
  select counts.* into v_count
    from public.cash_counts counts
   where counts.tenant_id = old.tenant_id
     and counts.items @> jsonb_build_array(jsonb_build_object('expense_id', old.id, 'late', true))
   limit 1 for update;
  if not found then return null; end if;
  select item into v_item from jsonb_array_elements(v_count.items) item
   where item->>'expense_id' = old.id::text and (item->>'late')::boolean limit 1;
  perform public.post_cash_difference_internal(
    v_count, auth.uid(), (v_item->>'amount')::numeric, 'Conteo de caja · el gasto se borró', v_item->>'title');
  update public.cash_counts counts
     set expected = expected - (v_item->>'amount')::numeric,
         items = coalesce((select jsonb_agg(item order by n) from jsonb_array_elements(counts.items) with ordinality x(item, n)
                            where item is distinct from v_item), '[]'::jsonb)
   where counts.id = v_count.id;
  return null;
end;
$function$;

-- El nombre lo deja al final: los de `expenses` corren por orden alfabético y
-- `zzz_expense_trace_complete_expense` cierra antes el rastro del gasto, que si
-- no firmaría este asiento con un gasto que ya no existe.
drop trigger if exists zzzz_unexplain_cash_count on public.expenses;
create trigger zzzz_unexplain_cash_count
  after delete or update of posting_status on public.expenses
  for each row execute function public.unexplain_cash_count_when_expense_leaves();

create or replace function public.record_freight_expense_internal(p_tenant_id uuid, p_actor uuid, p_freight_order text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_order text := nullif(btrim(p_freight_order), '');
  v_box record;
  v_plan jsonb;
  v_account public.accounts%rowtype;
  v_expense public.expenses%rowtype;
  v_note text;
begin
  if v_order is null or v_order !~ '^[0-9A-Za-z-]{4,40}$' then
    raise exception using errcode = '22023', message = 'freight_order_invalid';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_tenant_id::text || ':freight:' || v_order, 0));

  select * into v_box from public.freight_to_record_internal(p_tenant_id) box
   where box.freight_order = v_order;
  if not found then
    -- Ya estaba: otro lo anotó, o la respuesta de este mismo toque se perdió.
    select expense.* into v_expense
      from public.expenses expense
      join public.mail_messages mail
        on mail.tenant_id = p_tenant_id and mail.kind = 'freight_invoice'
       and mail.facts->>'freight_order' = v_order
       and expense.document_number = mail.facts->>'folio'
     where expense.tenant_id = p_tenant_id and expense.posting_status <> 'void'
     order by expense.created_at desc limit 1;
    if not found then
      raise exception using errcode = 'P0002', message = 'freight_not_found';
    end if;
    return jsonb_build_object('expense_id', v_expense.id, 'expense_number', v_expense.expense_number,
      'amount', v_expense.total_amount::bigint, 'replayed', true);
  end if;

  v_plan := public.online_order_shipment_expense_plan(p_tenant_id, v_box.carrier);
  select account.* into v_account
    from public.accounts account
   where account.id = (v_plan->>'account_id')::uuid and account.tenant_id = p_tenant_id;
  -- Un taller sin cuenta de transporte lo lleva a sus gastos varios.
  if not found then v_account := public.cash_purchase_account_internal(p_tenant_id, 'other'); end if;
  v_note := case when v_box.purchase_number is not null
              then format('Entrega / transporte compra %s · %s', v_box.purchase_number, v_box.supplier_name)
              else concat_ws(' ', 'Entrega / transporte · pedido', v_box.order_ref, 'de', v_box.supplier_name) end;
  v_expense := public.post_cash_expense_internal(
    p_tenant_id, p_actor, v_account, (v_plan->>'category_id')::uuid, (v_plan->>'supplier_id')::uuid,
    v_plan->>'supplier_name', v_plan->>'supplier_rut', 'invoice', v_box.folio, v_box.freight_order,
    v_box.delivered_at, v_box.amount, 19, v_note);
  if v_box.purchase_invoice_id is not null then
    perform public.link_freight_expenses_internal(p_tenant_id, v_box.order_id, v_box.purchase_invoice_id);
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'expense_id', v_expense.id, 'expense_number', v_expense.expense_number,
    'amount', v_expense.total_amount::bigint, 'replayed', false,
    'supplier', v_box.supplier_name, 'carrier', v_box.carrier, 'delivered_at', v_box.delivered_at,
    'title', 'Flete de ' || v_box.supplier_name));
end;
$function$;

-- El mismo flete, anotado solo: desde «Hoy».
create or replace function public.record_freight_expense_v1(p_freight_order text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_result jsonb;
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'freight_forbidden';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':cash-count', 0));
  v_result := public.record_freight_expense_internal(v_tenant, v_actor, p_freight_order);
  if not (v_result->>'replayed')::boolean then
    perform public.explain_cash_count_internal(
      v_tenant, v_actor, (v_result->>'delivered_at')::timestamptz,
      jsonb_build_object('kind', 'freight', 'title', v_result->>'title', 'amount', -(v_result->>'amount')::bigint,
        'expense_id', v_result->>'expense_id', 'number', v_result->>'expense_number', 'ok', true));
  end if;
  return v_result;
end;
$function$;

-- La compra se registra después de la caja: el flete que ya estaba anotado se
-- enlaza solo, y la columna «Transporte» no queda vacía.
create or replace function public.link_freight_when_purchase_registered()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  if new.source_type = 'purchase_invoice' and new.order_id is not null
     and new.source_id ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    perform public.link_freight_expenses_internal(new.tenant_id, new.order_id, new.source_id::uuid);
  end if;
  return null;
exception when others then
  -- Un enlace no puede impedir que la compra se registre.
  raise warning 'freight link: %', sqlstate;
  return null;
end;
$function$;

drop trigger if exists link_freight_when_purchase_registered on public.supplier_order_events;
create trigger link_freight_when_purchase_registered
  after insert on public.supplier_order_events
  for each row when (new.source_type = 'purchase_invoice')
  execute function public.link_freight_when_purchase_registered();

-- ---------------------------------------------------------------------------
-- 4. Qué debería haber, y qué puede faltar por anotar
-- ---------------------------------------------------------------------------

-- Lo que se anotó desde un momento. Vale cuándo se anotó la venta o el gasto:
-- editar uno viejo rehace su asiento con la hora de hoy y no por eso entró plata.
-- `p_since_day`: un conteo dicho por chat se calzó por la fecha de cada cosa, y
-- después de él vale lo de los días siguientes, aunque se anotara más tarde.
create or replace function public.cash_movements_since_internal(
  p_tenant_id uuid, p_account_id uuid, p_since timestamptz, p_since_day date default null
)
returns table (
  entry_id uuid, entry_number text, recorded_at timestamptz, entry_date date, amount numeric,
  kind text, title text, detail text, payment_id uuid, invoice_id uuid, expense_id uuid
)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with moves as materialized (
    select entry.id, entry.entry_number, entry.created_at, entry.entry_date, entry.source_module,
           entry.source_reference, entry.description,
           sum(line.debit_amount - line.credit_amount) as amount
      from public.journal_entries entry
      join public.journal_lines line on line.entry_id = entry.id and line.tenant_id = entry.tenant_id
     where entry.tenant_id = p_tenant_id and entry.status = 'posted' and line.account_id = p_account_id
       and coalesce(entry.source_module, '') <> 'cash_counts'
       and ((p_since_day is null and entry.created_at > p_since) or entry.entry_date > p_since_day)
     group by entry.id
    having sum(line.debit_amount - line.credit_amount) <> 0
  )
  select moves.id, moves.entry_number,
         coalesce(sale.created_at, payment.created_at, spent.created_at, moves.created_at),
         moves.entry_date, moves.amount,
         case when sale.id is not null then 'sale'
              when spent.id is not null then 'expense'
              when moves.source_module = 'employee_advances' then 'wage'
              when moves.source_module = 'cash_handovers' then 'deposit'
              when moves.source_module = 'purchase_payments' then 'purchase'
              else 'other' end,
         coalesce(
           nullif(btrim(customer.name), ''), nullif(btrim(invoice.customer_name), ''),
           case when sale.id is not null then 'Venta de mesón' end,
           nullif(btrim(spent.supplier_name), ''), nullif(btrim(spent.notes), ''),
           moves.description),
         case when sale.id is not null then invoice.invoice_number
              when spent.id is not null then spent.expense_number
              else moves.entry_number end,
         sale.id, invoice.id, spent.id
    from moves
    left join public.sales_payments sale
      on moves.source_module = 'sales_payments' and sale.tenant_id = p_tenant_id
     and sale.id::text = moves.source_reference and sale.deleted_at is null
    left join public.sales_invoices invoice
      on invoice.id = sale.invoice_id and invoice.tenant_id = p_tenant_id
    left join public.customers customer
      on customer.id = invoice.customer_id and customer.tenant_id = p_tenant_id
    left join public.expense_payments payment
      on moves.source_module = 'expense_payments' and payment.tenant_id = p_tenant_id
     and payment.id::text = moves.source_reference
    left join public.expenses spent
      on spent.tenant_id = p_tenant_id
     and ((moves.source_module = 'expenses' and spent.expense_number = moves.source_reference)
          or spent.id = payment.expense_id)
   where p_since_day is not null
      or coalesce(sale.created_at, payment.created_at, spent.created_at, moves.created_at) > p_since
$function$;

-- El cobro que llegó por transferencia según el aviso del banco.
create or replace function public.sale_transfer_notice_internal(
  p_tenant_id uuid, p_amount numeric, p_at timestamptz, p_customer text
)
returns table (payer text, received_at timestamptz)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select mail.facts->>'payer', mail.received_at
    from public.mail_messages mail
   where mail.tenant_id = p_tenant_id and mail.kind = 'transfer' and mail.direction = 'in'
     and (mail.facts->>'amount')::numeric = p_amount
     and mail.received_at between p_at - interval '2 days' and p_at + interval '2 days'
     and public.mail_names_match_internal(mail.facts->>'payer', p_customer)
   order by abs(extract(epoch from (mail.received_at - p_at)))
   limit 1
$function$;

create or replace function public.cash_count_context_v1()
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_account uuid;
  v_last public.cash_counts%rowtype;
  v_base public.cash_counts%rowtype;
  v_since timestamptz;
  v_day date;
  v_expected numeric;
  v_moved numeric;
  v_moves jsonb;
  v_hints jsonb;
  v_cards jsonb;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_count_forbidden';
  end if;
  v_account := public.tenant_cash_account_internal(v_tenant);
  if v_account is null then
    raise exception using errcode = '23514', message = 'cash_account_missing';
  end if;
  v_expected := public.cash_book_balance_internal(v_tenant, v_account);

  select counts.* into v_last
    from public.cash_counts counts
   where counts.tenant_id = v_tenant and counts.cash_account_id = v_account and counts.replaced_by is null
   order by counts.counted_at desc limit 1;
  v_base := v_last;
  -- Contar de nuevo en menos de dos horas es corregir: vale el último, y se
  -- compara con el conteo anterior a ése.
  if v_last.source = 'count' and v_last.counted_at > now() - interval '2 hours' then
    v_expected := v_expected - v_last.difference;
    v_base := null;
    select counts.* into v_base
      from public.cash_counts counts
     where counts.tenant_id = v_tenant and counts.cash_account_id = v_account and counts.replaced_by is null
       and counts.counted_at < v_last.counted_at
     order by counts.counted_at desc limit 1;
  end if;
  v_since := greatest(coalesce(v_base.counted_at, now() - interval '2 days'), now() - interval '30 days');
  if v_base.source = 'chat' then
    v_day := (v_base.counted_at at time zone public.workshop_time_zone_internal(v_tenant))::date;
  end if;

  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'entry_id', move.entry_id, 'number', move.entry_number, 'at', move.recorded_at, 'date', move.entry_date,
           'amount', move.amount::bigint, 'kind', move.kind, 'title', move.title, 'detail', move.detail,
           'payment_id', move.payment_id, 'invoice_id', move.invoice_id, 'expense_id', move.expense_id))
           order by move.entry_date desc, move.recorded_at desc) filter (where move.n <= 80), '[]'::jsonb),
         sum(move.amount)
    into v_moves, v_moved
    from (select m.*, row_number() over (order by m.entry_date desc, m.recorded_at desc) as n
            from public.cash_movements_since_internal(v_tenant, v_account, v_since, v_day) m) move;

  select coalesce(jsonb_agg(hint.item order by hint.at desc nulls last), '[]'::jsonb) into v_hints
    from (
      -- Salió de la caja y no está anotado.
      select jsonb_strip_nulls(jsonb_build_object(
               'kind', 'freight', 'key', 'freight:' || box.freight_order, 'amount', -box.amount::bigint,
               'freight_order', box.freight_order, 'carrier', box.carrier, 'supplier', box.supplier_name,
               'received_by', box.received_by, 'at', box.delivered_at)) as item, box.delivered_at as at
        from public.freight_to_record_internal(v_tenant) box
      union all
      -- Quedó en efectivo y ese mismo monto llegó por transferencia.
      select jsonb_strip_nulls(jsonb_build_object(
               'kind', 'sale_transferred', 'key', 'payment:' || move.payment_id, 'amount', -move.amount::bigint,
               'payment_id', move.payment_id, 'invoice_id', move.invoice_id, 'number', move.detail,
               'customer', move.title, 'payer', notice.payer, 'at', notice.received_at)), notice.received_at
        from public.cash_movements_since_internal(v_tenant, v_account, v_since, v_day) move
        join lateral public.sale_transfer_notice_internal(v_tenant, move.amount, move.recorded_at, move.title) notice on true
       where move.payment_id is not null and move.amount > 0
      union all
      -- Se entregó y quedó debiendo: puede haber pagado en efectivo.
      select jsonb_strip_nulls(jsonb_build_object(
               'kind', 'owes', 'key', 'invoice:' || invoice.id, 'amount', invoice.balance::bigint,
               'invoice_id', invoice.id, 'number', invoice.invoice_number,
               'customer', coalesce(nullif(btrim(customer.name), ''), invoice.customer_name),
               'job_id', job.id, 'job_number', job.job_number, 'at', job.delivered_at)), job.delivered_at
        from public.mechanic_jobs job
        join public.sales_invoices invoice on invoice.id = job.invoice_id and invoice.tenant_id = v_tenant
        left join public.customers customer on customer.id = invoice.customer_id and customer.tenant_id = v_tenant
       where job.tenant_id = v_tenant and job.delivered_at > v_since and invoice.balance > 0
         and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)
    ) hint;

  -- Cobros que no quedaron en efectivo y que el banco no ha mostrado: uno de
  -- ellos puede ser lo que sobra.
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'payment_id', paid.id, 'invoice_id', paid.invoice_id, 'amount', paid.amount::bigint, 'at', paid.created_at,
           'title', paid.customer, 'detail', paid.invoice_number, 'method', paid.method)) order by paid.created_at desc), '[]'::jsonb)
    into v_cards
    from (select payment.id, payment.invoice_id, payment.amount, payment.created_at, method.name as method, invoice.invoice_number,
                 coalesce(nullif(btrim(customer.name), ''), nullif(btrim(invoice.customer_name), ''), 'Venta de mesón') as customer
            from public.sales_payments payment
            join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = v_tenant
            join public.sales_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = v_tenant
            left join public.customers customer on customer.id = invoice.customer_id and customer.tenant_id = v_tenant
           where payment.tenant_id = v_tenant and payment.deleted_at is null and payment.amount > 0
             and payment.created_at > v_since and method.account_id is distinct from v_account
             and coalesce(payment.idempotency_key, '') !~ '^(mercadopago|online_order|provider)[_:]'
           order by payment.created_at desc limit 40) paid
   where not exists (select 1 from public.sale_transfer_notice_internal(v_tenant, paid.amount, paid.created_at, paid.customer));

  return jsonb_strip_nulls(jsonb_build_object(
    'account_id', v_account,
    'expected', v_expected::bigint,
    'now', now(),
    'since', case when v_base.id is not null then v_base.counted_at end,
    -- Lo que cambió de antes del último conteo: un cobro corregido, un gasto borrado.
    'earlier', case when v_base.id is not null and v_since = v_base.counted_at
                    then nullif((v_expected - v_base.counted - coalesce(v_moved, 0))::bigint, 0) end,
    'replaces', case when v_last.id is distinct from v_base.id then v_last.id end,
    'last', case when v_last.id is not null then public.cash_count_json_internal(v_last) end,
    'can_wage', public.can_manage_tenant_payroll(v_tenant)))
    || jsonb_build_object(
      'movements', v_moves, 'hints', v_hints, 'other_payments', v_cards,
      'methods', coalesce((
        select jsonb_agg(jsonb_build_object('id', method.id, 'code', method.code, 'name', method.name) order by method.sort_order, method.name)
          from public.payment_methods method
         where method.tenant_id = v_tenant and method.is_active and method.account_id is not null
           and method.account_id <> v_account and method.code <> 'check'
           -- «Tarjeta» a secas es la de antes de separar débito y crédito.
           and (method.code <> 'card' or not exists (
                  select 1 from public.payment_methods split
                   where split.tenant_id = v_tenant and split.is_active and split.code in ('card_debit', 'card_credit')))), '[]'::jsonb),
      'workers', coalesce((
        select jsonb_agg(jsonb_build_object('id', worker.id, 'name', worker.name) order by worker.name)
          from (select employee.id, btrim(concat_ws(' ', split_part(btrim(employee.first_name), ' ', 1), employee.last_name)) as name
                  from public.employees employee
                 where employee.tenant_id = v_tenant and employee.status = 'active'
                   -- Quien ha venido este último tiempo.
                   and exists (select 1 from public.attendances attendance
                                where attendance.tenant_id = v_tenant and attendance.employee_id = employee.id
                                  and attendance.created_at > now() - interval '45 days')) worker), '[]'::jsonb));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Guardar lo contado, con lo que se explicó
-- ---------------------------------------------------------------------------

create or replace function public.cash_count_json_internal(p_count public.cash_counts)
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_count).id, 'at', (p_count).counted_at, 'counted', (p_count).counted::bigint,
    'expected', (p_count).expected::bigint, 'difference', (p_count).difference::bigint,
    'by', public.erp_actor_display_name((p_count).counted_by, (p_count).tenant_id),
    'denominations', (p_count).denominations, 'note', (p_count).note, 'source', (p_count).source,
    'items', nullif((p_count).items, '[]'::jsonb),
    -- Con ella el equipo que lo mandó sabe que llegó, aunque la respuesta no.
    'key', case when (p_count).source = 'count' then (p_count).operation_key end))
$function$;

-- El aviso ya escrito suena en el teléfono de su destinatario. Que no salga no
-- puede deshacer lo que lo causó.
create or replace function public.ring_erp_notice_internal(p_tenant_id uuid, p_notice_id uuid)
returns void
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'vault', 'net'
as $function$
declare
  v_secret text;
begin
  select secret.decrypted_secret into v_secret
    from vault.decrypted_secrets secret
   where secret.name = 'push_notification_webhook_secret'
     and nullif(secret.decrypted_secret, '') is not null
   order by secret.created_at desc limit 1;
  if nullif(v_secret, '') is null then return; end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
    body := jsonb_build_object('type', 'ERP_NOTICE', 'table', 'erp_notifications', 'schema', 'public',
                               'record', jsonb_build_object('id', p_notice_id, 'tenant_id', p_tenant_id)),
    timeout_milliseconds := 5000);
exception when others then
  raise warning 'erp notice ring: %', sqlstate;
end;
$function$;

-- En qué cuenta va una compra chica.
create or replace function public.cash_purchase_account_internal(p_tenant_id uuid, p_category text)
returns public.accounts
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  select account.*
    from public.accounts account
    join unnest(case p_category
                  when 'supplies' then array['7001', '5101', '6801']
                  when 'part' then array['5102', '5101', '6801']
                  when 'cleaning' then array['6205', '6801']
                  else array['6801'] end) with ordinality wanted(code, n) on wanted.code = account.code
   where account.tenant_id = p_tenant_id and account.type = 'expense' and account.is_active
   order by wanted.n
   limit 1
$function$;

-- Una cosa que explica la diferencia. Devuelve cuánto mueve la caja.
create or replace function public.record_cash_item_internal(
  p_tenant_id uuid, p_actor uuid, p_account_id uuid, p_key text, p_item jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_kind text := p_item->>'kind';
  v_amount numeric := (p_item->>'amount')::numeric;
  v_what text := nullif(btrim(p_item->>'what'), '');
  v_side public.accounts%rowtype;
  v_expense public.expenses%rowtype;
  v_payment public.sales_payments%rowtype;
  v_method public.payment_methods%rowtype;
  v_result jsonb;
  v_name text;
  v_was_cash boolean;
  v_id uuid := gen_random_uuid();
  v_number text;
begin
  if v_kind in ('purchase', 'wage', 'deposit')
     and (v_amount is null or v_amount <> trunc(v_amount) or v_amount not between 1 and 99999999) then
    raise exception using errcode = '22023', message = 'cash_item_amount_invalid';
  end if;

  case v_kind
  when 'freight' then
    v_result := public.record_freight_expense_internal(p_tenant_id, p_actor, p_item->>'freight_order');
    return jsonb_strip_nulls(jsonb_build_object('kind', v_kind, 'ok', true,
      'amount', -(v_result->>'amount')::bigint, 'title', coalesce(v_result->>'title', 'Flete'),
      'expense_id', v_result->>'expense_id', 'number', v_result->>'expense_number'));

  when 'sale_method' then
    select payment.* into v_payment
      from public.sales_payments payment
     where payment.id = (p_item->>'payment_id')::uuid and payment.tenant_id = p_tenant_id and payment.deleted_at is null;
    if not found then raise exception using errcode = 'P0002', message = 'cash_item_payment_missing'; end if;
    select method.* into v_method
      from public.payment_methods method
     where method.tenant_id = p_tenant_id and method.is_active
       and case when nullif(p_item->>'method_id', '') is null then method.code = 'cash'
                else method.id = (p_item->>'method_id')::uuid end
     order by method.sort_order limit 1;
    if not found then raise exception using errcode = '22023', message = 'cash_item_method_invalid'; end if;
    v_was_cash := exists (select 1 from public.payment_methods method
                           where method.id = v_payment.payment_method_id and method.account_id = p_account_id);
    if v_was_cash = (v_method.account_id = p_account_id) then
      raise exception using errcode = '22023', message = 'cash_item_method_invalid';
    end if;
    perform public.correct_sales_payment(
      v_payment.id, v_payment.updated_at, p_key, v_method.id, v_payment.amount, v_payment.date,
      v_payment.reference, v_payment.notes, 'Al contar la caja');
    select coalesce(nullif(btrim(customer.name), ''), nullif(btrim(invoice.customer_name), ''), 'Venta de mesón'), invoice.invoice_number
      into v_name, v_number
      from public.sales_invoices invoice
      left join public.customers customer on customer.id = invoice.customer_id and customer.tenant_id = p_tenant_id
     where invoice.id = v_payment.invoice_id and invoice.tenant_id = p_tenant_id;
    return jsonb_strip_nulls(jsonb_build_object('kind', v_kind, 'ok', true,
      'amount', (case when v_was_cash then -v_payment.amount else v_payment.amount end)::bigint,
      'title', v_name, 'detail', v_method.name, 'number', v_number,
      'payment_id', v_payment.id, 'invoice_id', v_payment.invoice_id));

  when 'purchase' then
    if v_what is null or length(v_what) > 160 then
      raise exception using errcode = '22023', message = 'cash_item_name_invalid';
    end if;
    v_side := public.cash_purchase_account_internal(p_tenant_id, p_item->>'category');
    v_expense := public.post_cash_expense_internal(
      p_tenant_id, p_actor, v_side,
      (select category.id from public.expense_categories category
        where category.tenant_id = p_tenant_id and category.default_account_id = v_side.id
        order by category.name limit 1),
      null, null, null, 'other', null, null, now(), v_amount, 0, v_what);
    return jsonb_build_object('kind', v_kind, 'ok', true, 'amount', -v_amount::bigint, 'title', v_what,
      'expense_id', v_expense.id, 'number', v_expense.expense_number);

  when 'wage' then
    select btrim(concat_ws(' ', split_part(btrim(employee.first_name), ' ', 1), employee.last_name)) into v_name
      from public.employees employee
     where employee.id = (p_item->>'employee_id')::uuid and employee.tenant_id = p_tenant_id;
    if v_name is null then raise exception using errcode = 'P0002', message = 'cash_item_worker_missing'; end if;
    select method.* into v_method
      from public.payment_methods method
     where method.tenant_id = p_tenant_id and method.code = 'cash' and method.account_id = p_account_id
     order by method.is_active desc, method.sort_order limit 1;
    v_result := public.register_employee_advance_v3(
      p_key, (p_item->>'employee_id')::uuid, v_amount, v_method.id, p_account_id, now(),
      null, 'Anotado al contar la caja', 'requested_advance', 'Anotado al contar la caja', null, null, null);
    return jsonb_strip_nulls(jsonb_build_object('kind', v_kind, 'ok', true, 'amount', -v_amount::bigint, 'title', v_name,
      'advance_id', v_result->>'advance_id', 'employee_id', p_item->>'employee_id'));

  when 'deposit' then
    if length(coalesce(v_what, '')) > 120 then
      raise exception using errcode = '22023', message = 'cash_item_name_invalid';
    end if;
    v_side := public.cash_side_account_internal(p_tenant_id, 'handed');
    v_number := public.get_next_document_number(p_tenant_id, 'journal_entry');
    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type, entry_type, notes,
      source_module, source_reference, status, total_debit, total_credit, created_by
    ) values (
      v_id, p_tenant_id, v_number, (now() at time zone public.workshop_time_zone_internal(p_tenant_id))::date,
      'Efectivo entregado para depositar', 'adjustment', 'adjustment',
      case when v_what is not null then 'Se lo llevó ' || v_what || '.' end,
      'cash_handovers', p_key, 'posted', v_amount, v_amount, p_actor);
    insert into public.journal_lines (
      tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount
    )
    select p_tenant_id, v_id, account.id, account.code, account.name, 'Efectivo entregado para depositar',
           case when account.id = v_side.id then v_amount else 0 end,
           case when account.id = v_side.id then 0 else v_amount end
      from public.accounts account where account.id in (v_side.id, p_account_id);
    return jsonb_strip_nulls(jsonb_build_object('kind', v_kind, 'ok', true, 'amount', -v_amount::bigint,
      'title', 'Para depositar', 'detail', v_what, 'entry_id', v_id, 'number', v_number));
  else
    raise exception using errcode = '22023', message = 'cash_item_kind_invalid';
  end case;
end;
$function$;

create or replace function public.record_cash_count_v1(
  p_operation_key text,
  p_counted numeric,
  p_denominations jsonb default null,
  p_items jsonb default null,
  p_note text default null,
  p_replaces uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := nullif(btrim(p_operation_key), '');
  v_items jsonb := coalesce(p_items, '[]'::jsonb);
  v_item jsonb;
  v_n integer;
  v_recorded jsonb := '[]'::jsonb;
  v_account uuid;
  v_count public.cash_counts%rowtype;
  v_old public.cash_counts%rowtype;
  v_book numeric;
  v_owner uuid;
  v_words text;
  v_done integer;
  v_notice uuid;
begin
  if v_tenant is null or v_actor is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_count_forbidden';
  end if;
  if v_key is null or v_key !~ '^[A-Za-z0-9:_-]{8,120}$'
     or p_counted is null or p_counted <> trunc(p_counted) or p_counted not between 0 and 999999999
     or length(coalesce(p_note, '')) > 500
     or jsonb_typeof(v_items) <> 'array' or jsonb_array_length(v_items) > 20 then
    raise exception using errcode = '22023', message = 'cash_count_invalid';
  end if;
  if p_denominations is not null then
    if jsonb_typeof(p_denominations) <> 'object'
       or exists (select 1 from jsonb_each_text(p_denominations) piece
                   where piece.key not in ('20000', '10000', '5000', '2000', '1000', '500', '100', '50', '10')
                      or piece.value !~ '^\d{1,5}$')
       or (select coalesce(sum(piece.key::numeric * piece.value::numeric), 0)
             from jsonb_each_text(p_denominations) piece) <> p_counted then
      raise exception using errcode = '22023', message = 'cash_count_denominations_mismatch';
    end if;
  end if;
  v_account := public.tenant_cash_account_internal(v_tenant);
  if v_account is null then
    raise exception using errcode = '23514', message = 'cash_account_missing';
  end if;
  -- Dos personas contando a la vez: la segunda parte de lo que dejó la primera.
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':cash-count', 0));

  select counts.* into v_count from public.cash_counts counts
   where counts.tenant_id = v_tenant and counts.operation_key = v_key;
  if found then
    if v_count.counted <> p_counted then
      raise exception using errcode = '23505', message = 'cash_count_key_reused';
    end if;
    return public.cash_count_json_internal(v_count) || jsonb_build_object('replayed', true);
  end if;

  if p_replaces is not null then
    select counts.* into v_old from public.cash_counts counts
     where counts.id = p_replaces and counts.tenant_id = v_tenant and counts.replaced_by is null
       and counts.source = 'count'
       and not exists (select 1 from public.cash_counts later
                        where later.tenant_id = v_tenant and later.counted_at > counts.counted_at)
     for update;
    -- Ya no es el último: éste es otro conteo, no una corrección.
  end if;

  -- Lo que se explicó. Una cosa que falla no bota el conteo: queda nombrada.
  for v_item, v_n in select x.item, x.n from jsonb_array_elements(v_items) with ordinality x(item, n) order by x.n loop
    begin
      v_recorded := v_recorded
        || jsonb_build_array(public.record_cash_item_internal(v_tenant, v_actor, v_account, v_key || ':' || v_n, v_item));
    exception when others then
      raise warning 'cash count item % failed: % %', v_item->>'kind', sqlstate, sqlerrm;
      v_recorded := v_recorded || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'kind', v_item->>'kind', 'ok', false, 'title', left(v_item->>'title', 160), 'error', sqlstate)));
    end;
  end loop;

  v_book := public.cash_book_balance_internal(v_tenant, v_account);
  insert into public.cash_counts (
    tenant_id, cash_account_id, counted_by, counted, denominations, expected, note, items, operation_key
  ) values (
    v_tenant, v_account, v_actor, p_counted, p_denominations,
    -- La diferencia del conteo corregido se junta con la de éste: queda una.
    v_book - coalesce(v_old.difference, 0), nullif(btrim(p_note), ''), v_recorded, v_key
  ) returning * into v_count;

  -- El libro queda en lo contado.
  if p_counted <> v_book then
    update public.cash_counts
       set journal_entry_id = public.post_cash_difference_internal(
             v_count, v_actor, p_counted - v_book,
             case when p_counted < v_book then 'Conteo de caja · falta' else 'Conteo de caja · sobra' end,
             format('Contado %s. El libro decía %s.', public.agent_money_internal(p_counted), public.agent_money_internal(v_book)))
     where id = v_count.id
    returning * into v_count;
  end if;
  if v_old.id is not null then
    update public.cash_counts set replaced_by = v_count.id where id = v_old.id;
  end if;

  -- A quien manda, si no es quien contó.
  v_owner := public.agent_today_owner_internal(v_tenant);
  if v_owner is not null and v_owner <> v_actor then
    select count(*) into v_done from jsonb_array_elements(v_recorded) done where (done->>'ok')::boolean;
    v_words := concat_ws(' · ',
      case when abs(v_count.difference) < 100 then 'Cuadra'
           when v_count.difference < 0 then 'Faltan ' || public.agent_money_internal(-v_count.difference)
           else 'Sobran ' || public.agent_money_internal(v_count.difference) end,
      case v_done when 0 then null when 1 then '1 cosa anotada' else v_done || ' cosas anotadas' end,
      public.erp_actor_display_name(v_actor, v_tenant));
    -- Un conteo corregido es el mismo aviso con la cifra nueva.
    if v_old.id is not null then
      update public.erp_notifications notice
         set entity_id = v_count.id, title = 'Caja contada · ' || public.agent_money_internal(p_counted), body = v_words,
             severity = case when abs(v_count.difference) < 100 then 'success' else 'warning' end,
             data = jsonb_build_object('counted', p_counted::bigint, 'difference', v_count.difference::bigint),
             occurred_at = v_count.counted_at, read_at = null
       where notice.tenant_id = v_tenant and notice.type = 'cash_counted' and notice.entity_type = 'cash_count'
         and notice.entity_id = v_old.id
      returning notice.id into v_notice;
    end if;
    if v_notice is null then
      insert into public.erp_notifications (
        tenant_id, type, title, body, route, entity_type, entity_id, severity, data, recipient_user_id, occurred_at
      ) values (
        v_tenant, 'cash_counted', 'Caja contada · ' || public.agent_money_internal(p_counted), v_words,
        '/accounting/cash', 'cash_count', v_count.id,
        case when abs(v_count.difference) < 100 then 'success' else 'warning' end,
        jsonb_build_object('counted', p_counted::bigint, 'difference', v_count.difference::bigint),
        v_owner, v_count.counted_at)
      on conflict (tenant_id, type, entity_type, entity_id) do nothing
      returning id into v_notice;
    end if;
    if v_notice is not null then
      perform public.ring_erp_notice_internal(v_tenant, v_notice);
    end if;
  end if;

  return public.cash_count_json_internal(v_count) || jsonb_build_object('replayed', false);
end;
$function$;

create or replace function public.list_cash_counts_v1(p_limit integer default 60)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_account uuid;
begin
  if v_tenant is null or auth.uid() is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception using errcode = '42501', message = 'cash_count_forbidden';
  end if;
  v_account := public.tenant_cash_account_internal(v_tenant);
  return jsonb_build_object(
    'expected', public.cash_book_balance_internal(v_tenant, v_account)::bigint,
    'handed', coalesce((
      select public.cash_book_balance_internal(v_tenant, account.id)::bigint
        from public.accounts account
       where account.tenant_id = v_tenant and account.type = 'asset' and account.code in ('1102', '1102-CAJA')
       order by account.code limit 1), 0),
    'total', (select count(*) from public.cash_counts counts
               where counts.tenant_id = v_tenant and counts.replaced_by is null),
    'counts', coalesce((
      select jsonb_agg(public.cash_count_json_internal(recent) order by recent.counted_at desc)
        from (select counts.* from public.cash_counts counts
               where counts.tenant_id = v_tenant and counts.replaced_by is null
               order by counts.counted_at desc
               limit least(greatest(coalesce(p_limit, 60), 1), 400)) recent), '[]'::jsonb));
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. En «Hoy»: contar al cerrar, y los fletes sin anotar
-- ---------------------------------------------------------------------------

create or replace function public.agent_today_cash_internal(p_tenant_id uuid, p_actor uuid, p_now timestamptz)
returns table (item_key text, kind text, grp text, audience text, rank numeric, sort_at timestamptz, fresh_at timestamptz, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with place as (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day
  ), shift as (
    select max(period.closes_at) as closes_at
      from place, public.workshop_open_periods_internal(p_tenant_id, place.day, place.day) period
  ), last as (
    select counts.counted, counts.difference, counts.counted_at
      from public.cash_counts counts
     where counts.tenant_id = p_tenant_id and counts.replaced_by is null
     order by counts.counted_at desc limit 1
  ), before as (
    -- Cuándo cerró la última vez que el taller abrió.
    select max(period.closes_at) as closed_at
      from place, public.workshop_open_periods_internal(p_tenant_id, place.day - 10, place.day) period
     where period.closes_at < p_now
  ), moment as (
    select place.day, shift.closes_at, last.*,
           -- Desde 45 minutos antes de cerrar, y hasta que termine el día.
           p_now >= shift.closes_at - interval '45 minutes'
             and (last.counted_at is null or last.counted_at < shift.closes_at - interval '90 minutes') as closing,
           -- El último cierre quedó sin contar. A quien nunca ha contado se le
           -- ofrece sólo al cerrar.
           last.counted_at < before.closed_at - interval '90 minutes' as missed
      from place cross join shift cross join before left join last on true
  )
  -- Una sola por día: al acercarse el cierre sube, y un «Después» de la mañana
  -- ya no vale.
  select 'cash:' || moment.day, 'cash_count',
         case when moment.closing then 'first' else 'calm' end, 'shop',
         case when moment.closing then 90 else 2 end::numeric, null::timestamptz,
         case when moment.closing then moment.closes_at - interval '45 minutes' end,
         jsonb_strip_nulls(jsonb_build_object('cash', jsonb_build_object(
           'last_at', moment.counted_at, 'last', moment.counted::bigint, 'last_difference', moment.difference::bigint)))
    from moment
   where public.tenant_cash_account_internal(p_tenant_id) is not null
     and (moment.closing or moment.missed)

  union all
  select 'freight:' || box.freight_order, 'freight_pay',
         case when box.delivered_at > p_now - interval '2 days' then 'first' else 'calm' end, 'shop', 36::numeric,
         box.delivered_at, null::timestamptz,
         jsonb_strip_nulls(jsonb_build_object('freight', jsonb_build_object(
           'order', box.freight_order, 'carrier', box.carrier, 'supplier', box.supplier_name,
           'amount', box.amount::bigint, 'received_by', box.received_by, 'at', box.delivered_at)))
    from public.freight_to_record_internal(p_tenant_id) box
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_list_internal(p_tenant_id uuid, p_actor uuid, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_source text;
  v_rows jsonb;
  v_all jsonb := '[]'::jsonb;
begin
  foreach v_source in array array['work', 'orders', 'tasks', 'stock', 'prices', 'week', 'apps', 'cash'] loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I($1, $2, $3) r',
        'agent_today_' || v_source || '_internal')
        into v_rows using p_tenant_id, p_actor, p_now;
    exception when others then
      raise warning 'agent_today: % %', v_source, sqlstate;
      v_rows := jsonb_build_array(jsonb_build_object('item_key', 'down:' || v_source, 'kind', 'source_down',
        'grp', 'calm', 'audience', 'shop', 'rank', 99, 'data', jsonb_build_object('source', v_source)));
    end;
    v_all := v_all || v_rows;
  end loop;

  with rows as (
    select r.item, r.n, r.item#>>'{data,job,id}' as job_id, (r.item->>'rank')::numeric as rank,
           (r.item->>'sort_at')::timestamptz as sort_at,
           array_position(array['first', 'pickup', 'workshop', 'calm', 'coming'], r.item->>'grp') as part
      from jsonb_array_elements(v_all) with ordinality r(item, n)
  ), active as (
    -- La fila de un trabajo activo es la única que trae en qué etapa va.
    select distinct on (rows.job_id) rows.*
      from rows where rows.job_id is not null and rows.item#>'{data,job}' ? 'stage' order by rows.job_id, rows.n
  ), jobs as (
    -- En su grupo, el trabajo va a la altura de lo que más apura de él.
    select active.n, active.item, active.job_id, active.part,
           coalesce(first.rank, active.rank) as rank, case when first.rank is null then active.sort_at else first.sort_at end as sort_at,
           first.rank is not null as raised
      from active
      left join lateral (
        select task.rank, task.sort_at
          from rows task
         where task.job_id = active.job_id and task.item->>'kind' = 'task' and task.part = active.part and task.rank < active.rank
         order by task.rank, task.sort_at
         limit 1
      ) first on true
  ), steps as (
    select task.n, jobs.n as job_n, task.item,
           jsonb_build_object('grp', jobs.item->'grp', 'rank', case when jobs.sort_at is null then jobs.rank - 0.001 else jobs.rank end,
             'sort_at', jobs.sort_at - interval '1 millisecond') as place
      from rows task
      join jobs on jobs.job_id = task.job_id
     where task.item->>'kind' = 'task' and (jobs.part, jobs.rank) <= (task.part, task.rank)
  ), asks as (
    select ask.n, jobs.n as job_n, ask.item
      from rows ask
      join jobs on jobs.job_id = ask.job_id and jobs.n <> ask.n
     where ask.item->>'kind' = 'ask' and jobs.part <= ask.part
  )
  select coalesce(jsonb_agg(
           rows.item || coalesce(steps.place, '{}'::jsonb)
           || case when up.raised then jsonb_build_object('rank', up.rank, 'sort_at', up.sort_at) else '{}'::jsonb end
           || case when mine.tasks is null and more.asks is null then '{}'::jsonb
                   else jsonb_build_object('data', rows.item->'data'
                     || jsonb_strip_nulls(jsonb_build_object('tasks', mine.tasks, 'asks', more.asks))) end
           order by rows.n), '[]'::jsonb)
    into v_all
    from rows
    left join steps on steps.n = rows.n
    left join jobs up on up.n = rows.n
    left join lateral (
      select jsonb_agg(s.item#>'{data,task}' || jsonb_build_object('key', s.item->'item_key') order by s.n) as tasks
        from steps s where s.job_n = rows.n) mine on true
    left join lateral (
      select jsonb_agg(jsonb_build_object('key', a.item->'item_key', 'title', a.item#>'{data,ask,title}') order by a.n) as asks
        from asks a where a.job_n = rows.n) more on true;
  return v_all;
end;
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_title_internal(p_kind text, p_data jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  select left(coalesce(
    p_data#>>'{ask,title}', p_data#>>'{task,title}',
    nullif(concat_ws(' · ', split_part(p_data#>>'{customer,name}', ' ', 1), p_data#>>'{job,bike}'), ''),
    p_data#>>'{order,supplier}',
    'Flete de ' || (p_data#>>'{freight,supplier}'), p_data#>>'{web,number}', p_data#>>'{job,number}',
    case p_kind
      when 'questions' then 'Preguntas del manual'
      when 'tasks_old' then 'Tareas antiguas'
      when 'stock_check' then 'Insumos del estante'
      when 'stock_short' then 'Lo que se acababa'
      when 'stock_buy' then 'Lo que faltaba pedir'
      when 'price_review' then 'Precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'app_behind' then 'Programa atrasado'
      when 'cash_count' then 'Contar la caja'
      when 'freight_pay' then 'Flete por anotar'
      when 'visit' then 'Visita de un cliente'
      when 'chat_reply' then 'Respuesta a un cliente'
      when 'job_reply' then 'Respuesta a un cliente'
      else 'Pendiente' end), 160)
$function$;

CREATE OR REPLACE FUNCTION public.agent_today_line_internal(p_kind text, p_data jsonb, p_now timestamp with time zone, p_zone text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with f as (
    select nullif(split_part(btrim(coalesce(p_data#>>'{customer,name}', '')), ' ', 1), '') as who,
           p_data#>>'{job,bike}' as bike, p_data#>>'{job,number}' as number,
           nullif((p_data#>>'{job,total}')::numeric, 0) as total, nullif((p_data#>>'{job,balance}')::numeric, 0) as owes,
           public.agent_today_ago_internal((p_data#>>'{job,since}')::timestamptz, p_now, p_zone) as since,
           public.agent_today_ago_internal((p_data#>>'{chat,at}')::timestamptz, p_now, p_zone) as wrote,
           p_data#>>'{order,supplier}' as supplier, (p_data#>>'{order,total}')::numeric as order_total,
           p_data#>>'{ask,title}' as ask, (p_data->>'count')::integer as many
  )
  select public.assistant_truncate_utf8_internal_v1(concat_ws(' · ', case
      -- El chat va más adelante que la tabla (20261217040000).
      when p_kind = 'job_reply' and p_data#>>'{said,step}' = 'adjust_quote' then 'Ajustar el presupuesto de ' || coalesce(who, number)
      when p_data#>>'{said,step}' in ('finish', 'decline', 'deliver', 'approve') then case p_data#>>'{said,step}'
        when 'finish' then 'Marcar terminada la de ' || coalesce(who, number)
        when 'decline' then 'Marcar que ' || coalesce(who, number) || ' no aceptó'
        when 'deliver' then 'Marcar entregada la de ' || coalesce(who, number)
        else 'Registrar que ' || coalesce(who, number) || ' aprobó' end
      else case p_kind
      when 'order_pay' then 'Transferir a ' || supplier
      when 'stock_buy' then 'Pedir ' || many || ' cosas a los proveedores'
      when 'job_lines' then coalesce(ask, 'Agregar lo que aceptó ' || who)
      when 'job_reply' then coalesce(ask, 'Responderle a ' || who)
      when 'chat_reply' then coalesce(ask, 'Responderle a ' || coalesce(who, 'un cliente'))
      when 'job_quote' then case when p_data#>>'{missing,sent}' is not null then 'Completar el presupuesto de '
                                 when p_data#>>'{job,step}' in ('send_quote', 'resend_quote')
                                 then 'Enviar el presupuesto a ' else 'Armar el presupuesto de ' end || coalesce(who, number)
      when 'job_pickup' then coalesce(who, number) || ' retira su bicicleta'
      when 'visit' then case when p_data#>>'{visit,purpose}' = 'dropoff' then coalesce(who, 'Un cliente') || ' trae su bicicleta'
                             else 'Viene ' || coalesce(who, 'un cliente') end
      when 'job_workshop' then case when p_data#>>'{job,step}' = 'start' then 'Empezar la de ' else 'Terminar la de ' end || coalesce(who, number)
      when 'job_diagnose' then case when p_data#>>'{job,step}' = 'prepare_quote' then 'Falta el presupuesto de ' else 'Diagnosticar la de ' end || coalesce(who, number)
      when 'job_paused' then 'En pausa la de ' || coalesce(who, number)
      when 'job_unclaimed' then coalesce(who, number) || ' no ha retirado su bicicleta'
      when 'job_no_answer' then coalesce(who, number) || ' no contesta el presupuesto'
      when 'job_open_quote' then 'Cotización sin cerrar de ' || coalesce(who, number)
      when 'order_enter' then 'Ingresar la caja de ' || supplier
      when 'order_coming' then 'Viene en camino lo de ' || supplier
      when 'web_prepare' then 'Preparar el pedido web de ' || coalesce(who, 'un cliente')
      when 'web_pickup' then coalesce(who, 'Un cliente') || ' retira su pedido web'
      when 'web_quote' then 'Confirmarle el precio a ' || coalesce(who, 'un cliente')
      when 'task' then 'Tarea: ' || (p_data#>>'{task,title}') || coalesce(' (parece hecha: ' || (p_data#>>'{task,seen,proof}') || ')', '')
      when 'tasks_old' then many || ' tareas antiguas por revisar'
      when 'questions' then many || ' preguntas del manual por contestar'
      when 'stock_check' then 'Mirar ' || many || ' insumos en el estante'
      when 'stock_short' then 'Se acaban ' || many || ' cosas'
      when 'price_review' then 'Aprobar ' || many || ' precios de servicios'
      when 'week_review' then 'La semana pasada'
      when 'cash_count' then 'Contar la caja'
      when 'freight_pay' then 'Anotar el flete de ' || (p_data#>>'{freight,supplier}')
      when 'app_behind' then 'El programa de ' || (p_data#>>'{app,person}') || ' sigue en la versión ' || (p_data#>>'{app,version}')
      else coalesce(ask, 'Pendiente') end end,
    bike, number,
    case when p_data ? 'said' and p_kind not in ('job_lines', 'job_reply', 'job_quote')
      then 'según el chat de ' || public.agent_today_ago_internal((p_data#>>'{said,at}')::timestamptz, p_now, p_zone) end,
    case when p_kind in ('job_reply', 'chat_reply') then 'escribió ' || wrote end,
    case when p_kind in ('job_pickup', 'visit') then coalesce(public.agent_today_visit_internal(p_data->'visit', p_now, p_zone), 'lista ' || since)
         when p_kind in ('job_workshop', 'job_diagnose', 'job_paused', 'job_unclaimed', 'job_no_answer', 'job_open_quote') then since end,
    case when p_kind in ('job_pickup', 'job_unclaimed') then 'debe ' || public.agent_money_internal(owes)
         when p_kind = 'job_lines' then (select 'suma ' || public.agent_money_internal(sum((l->>'precio')::numeric * coalesce((l->>'cantidad')::numeric, 1)))
                                           from jsonb_array_elements(case when jsonb_typeof(p_data#>'{ask,lines}') = 'array' then p_data#>'{ask,lines}' else '[]'::jsonb end) l)
         when p_kind like 'job_%' then public.agent_money_internal(total)
           || coalesce(', quedaría en ' || public.agent_money_internal(case when p_data#>>'{said,step}' = 'adjust_quote' then (p_data#>>'{ask,total_after}')::numeric end)
                       || ' sin ' || (select string_agg(lower(gone->>'name'), ', ') from jsonb_array_elements(p_data#>'{ask,leaves}') gone), '') end,
    case when p_kind = 'stock_buy' then public.agent_money_internal((p_data->>'net')::numeric) || ' neto'
         when p_kind = 'price_review' then '+' || public.agent_money_internal(nullif((p_data->>'gain')::numeric, 0)) || ' al mes'
         when p_kind like 'order_%' then public.agent_money_internal(order_total) end,
    -- Lo que le falta a la bici: se le cuenta al entregar. No es deuda, así que el monto va
    -- al final y dice de qué es (20261217130000).
    case when p_kind in ('job_pickup', 'job_unclaimed') then public.agent_today_undone_text_internal(p_data->'pending') end,
    -- Lo que marcó el diagnóstico y nadie puso en el presupuesto (20261217160000).
    'el diagnóstico pide y no está: ' || public.agent_today_asks_text_internal(p_data#>'{missing,asks}'),
    case when p_kind = 'app_behind' then 'atrasado ' || public.agent_today_ago_internal((p_data#>>'{app,since}')::timestamptz, p_now, p_zone) end,
    case when p_kind = 'cash_count' then 'la última ' || public.agent_today_ago_internal((p_data#>>'{cash,last_at}')::timestamptz, p_now, p_zone)
           || ', ' || public.agent_money_internal((p_data#>>'{cash,last}')::numeric) end,
    case when p_kind = 'freight_pay' then public.agent_money_internal((p_data#>>'{freight,amount}')::numeric)
           || ' en efectivo a ' || (p_data#>>'{freight,carrier}') end,
    case when p_kind = 'app_behind' then 'ya está la ' || (p_data#>>'{app,latest}') end,
    case when p_kind = 'order_coming' then 'flete por pagar ' || public.agent_money_internal(nullif((p_data#>>'{order,due}')::numeric, 0)) end,
    case when p_kind in ('stock_buy', 'stock_short') then
      (select string_agg(n->>'label', ', ') from (select n from jsonb_array_elements(p_data->'needs') n where n->>'state' = 'none' limit 4) t) end,
    case when p_kind = 'week_review' then (
      select string_agg((l->>'now') || ' ' || (l->>'label') || coalesce(' (normal ' || (l->>'usual') || ')', ''), ' · ' order by l.n)
        from (select case when x.value->>'key' = 'collected' then x.value || jsonb_build_object('now', public.agent_money_internal((x.value->>'now')::numeric),
                            'usual', public.agent_money_internal((x.value->>'usual')::numeric)) else x.value end
                       || jsonb_build_object('label', case x.value->>'key' when 'collected' then 'cobrado' when 'arrived' then 'trabajos entraron'
                            when 'delivered' then 'se entregaron' when 'web_visits' then 'visitas a la web' when 'web_contacts' then 'escribieron desde la web'
                            when 'instagram_published' then 'publicado en Instagram' else 'seguidores' end) as l, x.n
                from jsonb_array_elements(p_data#>'{week,lines}') with ordinality x(value, n)) l) end), 480)
    from f
$function$;

-- ---------------------------------------------------------------------------
-- 7. Permisos
-- ---------------------------------------------------------------------------

revoke all on function public.tenant_cash_account_internal(uuid) from public, anon, authenticated;
revoke all on function public.cash_side_account_internal(uuid, text) from public, anon, authenticated;
revoke all on function public.cash_book_balance_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.freight_to_record_internal(uuid) from public, anon, authenticated;
revoke all on function public.link_freight_expenses_internal(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function public.link_freight_when_purchase_registered() from public, anon, authenticated;
revoke all on function public.post_cash_expense_internal(uuid, uuid, public.accounts, uuid, uuid, text, text, text, text, text, timestamptz, numeric, numeric, text) from public, anon, authenticated;
revoke all on function public.post_cash_difference_internal(public.cash_counts, uuid, numeric, text, text) from public, anon, authenticated;
revoke all on function public.explain_cash_count_internal(uuid, uuid, timestamptz, jsonb) from public, anon, authenticated;
revoke all on function public.unexplain_cash_count_when_expense_leaves() from public, anon, authenticated;
revoke all on function public.record_freight_expense_internal(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.cash_movements_since_internal(uuid, uuid, timestamptz, date) from public, anon, authenticated;
revoke all on function public.sale_transfer_notice_internal(uuid, numeric, timestamptz, text) from public, anon, authenticated;
revoke all on function public.cash_count_json_internal(public.cash_counts) from public, anon, authenticated;
revoke all on function public.ring_erp_notice_internal(uuid, uuid) from public, anon, authenticated;
revoke all on function public.cash_purchase_account_internal(uuid, text) from public, anon, authenticated;
revoke all on function public.record_cash_item_internal(uuid, uuid, uuid, text, jsonb) from public, anon, authenticated;
revoke all on function public.agent_today_cash_internal(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.record_freight_expense_v1(text) from public, anon;
revoke all on function public.cash_count_context_v1() from public, anon;
revoke all on function public.record_cash_count_v1(text, numeric, jsonb, jsonb, text, uuid) from public, anon;
revoke all on function public.list_cash_counts_v1(integer) from public, anon;
grant execute on function public.record_freight_expense_v1(text) to authenticated, service_role;
grant execute on function public.cash_count_context_v1() to authenticated, service_role;
grant execute on function public.record_cash_count_v1(text, numeric, jsonb, jsonb, text, uuid) to authenticated, service_role;
grant execute on function public.list_cash_counts_v1(integer) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
