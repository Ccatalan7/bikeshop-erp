-- Una transferencia a un proveedor se anota cuando se hace.
--
-- Casi todos los proveedores se pagan antes de que exista su factura. Hasta hoy «Ya transferí» sólo escondía
-- la fila de «Hoy»: no quedaba el pago, ni de qué cuenta salió, ni su comprobante. La plata aparecía en los
-- libros días después, cuando alguien ingresaba la caja, y mientras tanto «Disponible» contaba con ella.
--
-- Ahora queda como lo que es, un anticipo (como los de un trabajador, `employee_advances`):
--   - `supplier_advances`: a quién, por qué cotización o pedido, cuánto, cuándo, de dónde salió, comprobante;
--   - su asiento: Anticipos a Proveedores contra banco, caja o aporte del dueño. Sale una vez;
--   - la cartola lo reconoce solo: el asiento lleva el nombre y los apodos del proveedor;
--   - cuando se ingresa la compra, el anticipo la paga: Cuentas por Pagar contra Anticipos. El banco no se
--     vuelve a mover.
--
-- Qué compra toma un anticipo sin que nadie lo diga: la de su pedido; o la del mismo proveedor que debe
-- justo eso, si es una sola. Lo demás se propone y lo dice una persona. A la compra de donde alguien lo
-- soltó no vuelve solo.
--
-- Lo que evita contar la plata dos veces:
--   - la caja mira primero lo anotado, y no toma del banco la línea que es de un anticipo;
--   - una cotización o un pedido ya anotado no vuelve a pedir que se transfiera;
--   - quien anota lo que otro ya anotó, por el mismo camino o por otro, recibe el mismo anticipo;
--   - lo que ya está pagado en una compra no se anota: se dice en cuál;
--   - lo que el proveedor debía y se descontó aquí espera a esta compra y no a otra;
--   - los informes en efectivo cuentan la plata el día en que salió, y no otra vez al ingresar la compra.
--
-- Deshacer: el reverso del asiento. No se puede si la cartola ya mostró la transferencia (existió) ni si una
-- compra ya la usó: antes se suelta de la compra.
--
-- Interruptor: `company_settings.supplier_transfers_mode`. Queda en `off`: se enciende con la app que la anota.
-- Contrato: docs/architecture/hoy-cada-fila.md. Prueba: supabase/tests/a_transfer_is_noted_when_it_is_made.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231040000_a_transfer_is_noted_when_it_is_made.sql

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

-- 1. Dónde queda ------------------------------------------------------------------------------------------

create table public.supplier_advances (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  supplier_id uuid not null references public.suppliers(id) on delete restrict,
  -- Por qué se transfirió: lo que cotizó en su chat o un pedido suyo. Ninguno, si fue por otra cosa.
  quote_id uuid,
  order_id uuid,
  reference text check (length(reference) between 1 and 60),
  -- Lo que pidió el proveedor, y lo que se le transfirió.
  asked_amount numeric(12,2) check (asked_amount > 0),
  amount numeric(12,2) not null check (amount between 1 and 99999999 and amount = trunc(amount)),
  -- Lo que debía y se descontó en esta transferencia (supplier_dues).
  dues uuid[] not null default '{}',
  paid_on date not null,
  source text not null check (source in ('bank', 'cash', 'owner')),
  journal_entry_id uuid not null,
  -- El pago de compra con que se usó. Sin llave foránea: si ese pago se borra, o su compra se anula, el
  -- anticipo queda libre otra vez; y una recuperación que vuelve a poner el pago lo encuentra.
  payment_id uuid,
  -- Las compras que la han usado. A la de donde se soltó no vuelve sola: lo dice una persona.
  applied_to uuid[] not null default '{}',
  proof_file_id uuid,
  operation_key text not null check (length(operation_key) between 8 and 160),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  voided_at timestamptz,
  voided_by uuid references auth.users(id) on delete set null,
  void_reason text,
  updated_at timestamptz not null default clock_timestamp(),
  constraint supplier_advances_operation unique (tenant_id, operation_key)
);
alter table public.supplier_advances enable row level security;
revoke all on table public.supplier_advances from public, anon, authenticated;
create index supplier_advances_supplier_idx on public.supplier_advances (tenant_id, supplier_id, paid_on desc) where voided_at is null;
create index supplier_advances_entry_idx on public.supplier_advances (journal_entry_id);
create index supplier_advances_payment_idx on public.supplier_advances (payment_id) where payment_id is not null;
comment on table public.supplier_advances is 'Lo transferido a un proveedor antes de tener su compra. La compra lo toma con un pago «Transferido antes» (supplier_advance).';

create trigger table_changes_broadcast_insert after insert on public.supplier_advances
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();
create trigger table_changes_broadcast_update after update on public.supplier_advances
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes();

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := '''bill_settlements''';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || ', ''supplier_advances''');
end
$policy$;

create function public.supplier_transfers_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce((select lower(btrim(setting.value)) from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'supplier_transfers_mode'), 'on') <> 'off'
$$;

-- El medio con que una compra usa un anticipo. Inactivo: nadie lo elige a mano, y su cuenta no es el banco.
create function public.supplier_advance_method_internal(p_tenant_id uuid)
returns uuid
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_method uuid;
begin
  select method.id into v_method from public.payment_methods method
   where method.tenant_id = p_tenant_id and method.code = 'supplier_advance';
  if v_method is not null then return v_method; end if;
  insert into public.payment_methods (tenant_id, code, name, account_id, requires_reference, sort_order, is_active, usage_scope)
  values (p_tenant_id, 'supplier_advance', 'Transferido antes',
          public.ensure_account(p_tenant_id, '1136', 'Anticipos a Proveedores', 'asset', 'currentAsset',
                                'Transferido a un proveedor antes de tener su compra', null),
          false, 90, false, 'outbound')
  on conflict (tenant_id, code) do update set updated_at = now()
  returning id into v_method;
  return v_method;
end;
$$;

-- 2. Cuál está libre, y cuál es de una compra ---------------------------------------------------------------

-- El pago con que una compra usó este anticipo, mientras ese pago y esa compra existan.
create function public.supplier_advance_payment_internal(p_advance public.supplier_advances)
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select payment.id
    from public.purchase_payments payment
    join public.purchase_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id
   where payment.id = (p_advance).payment_id and payment.tenant_id = (p_advance).tenant_id
     and payment.deleted_at is null and invoice.status <> 'cancelled'
$$;

-- El anticipo que le corresponde a un pedido o a una compra que debe `p_total`. El de su pedido va primero;
-- si no, uno del mismo proveedor por justo eso (o por eso menos lo que debía y se descontó), si es uno solo.
create function public.supplier_advance_pick_internal(
  p_tenant_id uuid, p_supplier_id uuid, p_order_id uuid, p_total numeric, p_day date, p_free boolean default true, p_invoice_id uuid default null)
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with known as (
    select advance.id, advance.paid_on, advance.created_at, advance.order_id,
           p_order_id is not null and advance.order_id is not distinct from p_order_id as own,
           abs(advance.amount - p_total) <= 1
             or abs(advance.amount + coalesce((select sum(due.amount) from public.supplier_dues due
                                                where due.tenant_id = p_tenant_id and due.id = any (advance.dues) and due.kind = 'money'), 0) - p_total) <= 1 as exact
      from public.supplier_advances advance
     where advance.tenant_id = p_tenant_id and advance.supplier_id = p_supplier_id and advance.voided_at is null
       -- Uno ya usado sólo dice que este mismo pedido se pagó: no puede ser uno muy anterior por el mismo monto.
       and advance.paid_on between p_day - case when p_free then 60 else 15 end and p_day + 60
       and (not p_free or public.supplier_advance_payment_internal(advance) is null)
       and (p_invoice_id is null or p_invoice_id <> all (advance.applied_to))
  )
  select coalesce(
    (select known.id from known where known.own order by known.paid_on, known.created_at limit 1),
    (select (array_agg(known.id))[1] from known where known.exact and known.order_id is null having count(*) = 1))
$$;

-- La compra que toma este anticipo sin que nadie lo diga: la de su pedido, o la única que debe justo eso.
create function public.supplier_advance_purchase_internal(p_advance public.supplier_advances)
returns uuid
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select coalesce(
    (select invoice.id
       from public.supplier_orders so
       join public.purchase_invoices invoice on invoice.id = public.supplier_order_purchase_internal(so) and invoice.tenant_id = so.tenant_id
      where so.id = (p_advance).order_id and so.tenant_id = (p_advance).tenant_id and invoice.supplier_id = (p_advance).supplier_id
        and invoice.balance > 0 and public.purchase_invoice_is_posted_internal(invoice.status) and invoice.id <> all ((p_advance).applied_to)),
    (select (array_agg(invoice.id))[1]
       from public.purchase_invoices invoice
      where invoice.tenant_id = (p_advance).tenant_id and invoice.supplier_id = (p_advance).supplier_id
        and invoice.balance > 0 and public.purchase_invoice_is_posted_internal(invoice.status)
        and public.supplier_advance_pick_internal((p_advance).tenant_id, invoice.supplier_id, null, invoice.balance,
                                                  public.accounting_day_internal(invoice.tenant_id, invoice.date), true, invoice.id) = (p_advance).id
     having count(*) = 1))
$$;

-- Lo que un proveedor debía y se descontó en una transferencia que todavía no tiene su compra.
create function public.supplier_due_reserved_internal(p_due_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select exists (select 1 from public.supplier_dues due
                   join public.supplier_advances advance on advance.tenant_id = due.tenant_id and advance.supplier_id = due.supplier_id and due.id = any (advance.dues)
                  where due.id = p_due_id and advance.voided_at is null and public.supplier_advance_payment_internal(advance) is null)
$$;

-- 3. La compra lo usa ----------------------------------------------------------------------------------------

-- Paga la compra con el anticipo entero. Lo que sobre queda a favor de la compra, como cualquier pago de más:
-- si facturan en dos partes, la segunda lo toma de ahí. Sin `p_said` sólo si sigue siendo la suya: entre que
-- se eligió y que se tomó el candado, alguien pudo abonarla.
create function public.supplier_advance_apply_internal(p_advance_id uuid, p_invoice_id uuid, p_author uuid, p_said boolean default false)
returns uuid
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  a public.supplier_advances%rowtype;
  i public.purchase_invoices%rowtype;
  v_payment uuid := gen_random_uuid();
  v_method uuid;
  v_due uuid;
  v_dues numeric;
begin
  select * into a from public.supplier_advances x where x.id = p_advance_id for update;
  if not found or a.voided_at is not null or public.supplier_advance_payment_internal(a) is not null then return null; end if;
  select * into i from public.purchase_invoices x
   where x.id = p_invoice_id and x.tenant_id = a.tenant_id and x.supplier_id = a.supplier_id for update;
  if not found or not public.purchase_invoice_is_posted_internal(i.status) or i.balance <= 0 then return null; end if;
  if not p_said and public.supplier_advance_purchase_internal(a) is distinct from i.id then return null; end if;

  -- El pago que quedó en una compra anulada se saca antes: si no, Anticipos bajaría dos veces por la misma plata.
  delete from public.purchase_payments payment where payment.id = a.payment_id and payment.tenant_id = a.tenant_id and payment.deleted_at is null;

  v_method := public.supplier_advance_method_internal(a.tenant_id);
  perform set_config('app.supplier_overpayment', i.id::text, true);
  perform set_config('app.supplier_advance', a.id::text, true);
  insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, amount, date, reference, idempotency_key)
  values (v_payment, a.tenant_id, i.id, v_method, a.amount,
          -- Una compra no se paga antes de existir: hasta ese día la plata está en Anticipos.
          (greatest(a.paid_on, public.accounting_day_internal(a.tenant_id, i.date)) + time '12:00') at time zone public.workshop_time_zone_internal(a.tenant_id),
          coalesce(a.reference, nullif(btrim(i.supplier_invoice_number), ''), i.invoice_number), 'supplier-advance:' || v_payment);
  perform set_config('app.supplier_overpayment', '', true);
  perform set_config('app.supplier_advance', '', true);
  update public.supplier_advances x set payment_id = v_payment, applied_to = array_append(array_remove(x.applied_to, i.id), i.id), updated_at = clock_timestamp()
   where x.id = a.id;

  -- Lo que debía y se descontó al transferir se descuenta en esta misma compra, y en ninguna otra. Si ya no debe
  -- nada, la factura vino con el descuento hecho. Pero si se transfirió todo lo que pedía, no hubo descuento.
  select coalesce(sum(due.amount), 0) into v_dues from public.supplier_dues due
   where due.tenant_id = a.tenant_id and due.id = any (a.dues) and due.kind = 'money' and due.state = 'open';
  select * into i from public.purchase_invoices x where x.id = i.id;
  if v_dues > 0 and i.balance <= 0 and a.amount > a.asked_amount - v_dues + 1 then
    update public.supplier_dues due set discounted_at = null, closed_by = null, updated_at = clock_timestamp()
     where due.tenant_id = a.tenant_id and due.id = any (a.dues) and due.state = 'open';
    return v_payment;
  end if;
  perform set_config('app.supplier_due_purchase', i.id::text, true);
  for v_due in
    select due.id from public.supplier_dues due
     where due.tenant_id = a.tenant_id and due.id = any (a.dues) and due.kind = 'money' and due.state = 'open' and due.amount is not null
     order by due.created_at, due.id
  loop
    begin
      perform public.supplier_due_close_internal(a.tenant_id, p_author, v_due, 'discounted');
    exception when others then
      raise warning 'supplier_advance_due advance=% due=% error=%', a.id, v_due, sqlerrm;
    end;
  end loop;
  perform set_config('app.supplier_due_purchase', '', true);
  return v_payment;
end;
$$;

-- Lo que ya se transfirió por esta compra la paga. Devuelve el anticipo que es de ella aunque quien ingresa
-- la caja no pueda anotar pagos: así nadie busca ese pago en otra parte, y el pase lo aplica.
create function public.supplier_advance_take_internal(p_tenant_id uuid, p_invoice_id uuid, p_order_id uuid, p_author uuid)
returns uuid
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  i record;
  v_one uuid;
  v_first uuid;
begin
  if not public.supplier_transfers_on_internal(p_tenant_id) then return null; end if;
  for v_turn in 1..5 loop
    select invoice.supplier_id, invoice.balance, public.accounting_day_internal(p_tenant_id, invoice.date) as day into i
      from public.purchase_invoices invoice where invoice.id = p_invoice_id and invoice.tenant_id = p_tenant_id;
    exit when not found or i.supplier_id is null or i.balance <= 0;
    v_one := public.supplier_advance_pick_internal(p_tenant_id, i.supplier_id, p_order_id, i.balance, i.day, true, p_invoice_id);
    exit when v_one is null;
    v_first := coalesce(v_first, v_one);
    begin
      -- El de su pedido es suyo; uno suelto, sólo si ninguna otra compra debe lo mismo.
      exit when public.supplier_advance_apply_internal(v_one, p_invoice_id, p_author, exists (
        select 1 from public.supplier_advances own where own.id = v_one and own.order_id = p_order_id)) is null;
    exception when insufficient_privilege then
      exit;
    end;
  end loop;
  return v_first;
end;
$$;

-- El pase: suelta los de una compra anulada y aplica los que ya tienen la suya.
create function public.supplier_advances_settle_internal(p_tenant_id uuid, p_supplier_id uuid default null)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_one record;
  v_done integer := 0;
begin
  if not public.supplier_transfers_on_internal(p_tenant_id) then return 0; end if;
  for v_one in
    select payment.id from public.supplier_advances advance
      join public.purchase_payments payment on payment.id = advance.payment_id and payment.tenant_id = advance.tenant_id and payment.deleted_at is null
      join public.purchase_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id and invoice.status = 'cancelled'
     where advance.tenant_id = p_tenant_id and (p_supplier_id is null or advance.supplier_id = p_supplier_id)
  loop
    begin
      delete from public.purchase_payments payment where payment.id = v_one.id;
    exception when others then
      raise warning 'supplier_advance_release payment=% error=%', v_one.id, sqlerrm;
    end;
  end loop;

  for v_one in
    select advance.id, public.supplier_advance_purchase_internal(advance) as purchase_id from public.supplier_advances advance
     where advance.tenant_id = p_tenant_id and (p_supplier_id is null or advance.supplier_id = p_supplier_id)
       and advance.voided_at is null and public.supplier_advance_payment_internal(advance) is null
     order by advance.paid_on, advance.created_at
  loop
    begin
      if v_one.purchase_id is not null and public.supplier_advance_apply_internal(v_one.id, v_one.purchase_id, null) is not null then
        v_done := v_done + 1;
      end if;
    exception when others then
      raise warning 'supplier_advance advance=% error=%', v_one.id, sqlerrm;
    end;
  end loop;
  return v_done;
end;
$$;

-- 4. Lo que se lee -------------------------------------------------------------------------------------------

create function public.supplier_advance_json_internal(p_advance public.supplier_advances)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', (p_advance).id, 'supplier_id', (p_advance).supplier_id, 'amount', (p_advance).amount::bigint, 'asked', (p_advance).asked_amount::bigint,
    'on', (p_advance).paid_on, 'source', (p_advance).source, 'ref', (p_advance).reference, 'at', (p_advance).created_at,
    'by', (select nullif(split_part(btrim(coalesce(employee.first_name, '')), ' ', 1), '')
             from public.user_profiles profile join public.employees employee on employee.id = profile.employee_id and employee.tenant_id = profile.tenant_id
            where profile.user_id = (p_advance).created_by and profile.tenant_id = (p_advance).tenant_id limit 1),
    'proof', case when (p_advance).proof_file_id is not null then jsonb_build_object('file_id', (p_advance).proof_file_id) end,
    'voided', case when (p_advance).voided_at is not null then true end,
    -- La cartola ya la mostró: existió, y no se deshace desde aquí.
    'bank_on', (select row_seen.booking_date from public.bank_reconciliation_allocations seen
                  join public.bank_statement_rows row_seen on row_seen.id = seen.row_id and row_seen.tenant_id = seen.tenant_id
                 where seen.tenant_id = (p_advance).tenant_id and seen.target_kind = 'journal_entry' and seen.target_id = (p_advance).journal_entry_id limit 1),
    'invoice', (select jsonb_build_object('id', invoice.id, 'number', coalesce(nullif(btrim(invoice.supplier_invoice_number), ''), invoice.invoice_number),
                                          'total', invoice.total::bigint, 'balance', invoice.balance::bigint)
                  from public.purchase_payments payment join public.purchase_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id
                 where payment.id = public.supplier_advance_payment_internal(p_advance))))
$$;

-- Con qué nombre sale el proveedor en el banco, y el último pago que se le hizo por ahí.
create function public.supplier_bank_name_internal(p_tenant_id uuid, p_supplier_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
  with paid as (
    select statement.counterparty_observed as name, statement.amount, statement.booking_date
      from public.bank_reconciliation_allocations seen
      join public.bank_statement_rows statement on statement.tenant_id = seen.tenant_id and statement.id = seen.row_id and statement.direction = 'debit'
     where seen.tenant_id = p_tenant_id
       and ((seen.target_kind = 'purchase_payment' and exists (
              select 1 from public.purchase_payments payment join public.purchase_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id
               where payment.id = seen.target_id and payment.tenant_id = p_tenant_id and invoice.supplier_id = p_supplier_id))
         or (seen.target_kind = 'journal_entry' and exists (
              select 1 from public.supplier_advances advance
               where advance.journal_entry_id = seen.target_id and advance.tenant_id = p_tenant_id and advance.supplier_id = p_supplier_id)))
     order by statement.booking_date desc limit 1
  )
  -- El banco agrega la palabra «Internet» y corta los nombres largos: se muestra lo que ayuda a encontrarlo.
  select jsonb_strip_nulls(jsonb_build_object('name', nullif(btrim(regexp_replace(paid.name, '\s+internet\s*$', '', 'i')), ''),
                                              'amount', paid.amount::bigint, 'on', paid.booking_date)) from paid
$$;

-- La ficha de una transferencia por hacer: qué se paga, qué no viene, qué debe el proveedor, de dónde puede
-- salir la plata y en qué va. `p_key` es la clave de «Hoy»: `quote:<id>:pay` u `order:<id>:pay`.
create function public.supplier_transfer_sheet_v1(p_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_kind text := split_part(coalesce(p_key, ''), ':', 1);
  v_id uuid;
  v_quote public.supplier_quotes%rowtype;
  v_order public.supplier_orders%rowtype;
  v_supplier public.suppliers%rowtype;
  v_seen jsonb;
  v_asked_at timestamptz;
  v_lines jsonb;
  v_chat uuid;
  v_message public.messages%rowtype;
  v_funds jsonb;
  v_advance public.supplier_advances%rowtype;
  v_account jsonb;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'supplier_transfer_forbidden' using errcode = '42501';
  end if;
  if v_kind not in ('quote', 'order') or split_part(p_key, ':', 2) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'supplier_transfer_invalid' using errcode = '22023';
  end if;
  v_id := split_part(p_key, ':', 2)::uuid;

  if v_kind = 'quote' then
    select * into v_quote from public.supplier_quotes q where q.id = v_id and q.tenant_id = v_tenant;
    if not found then raise exception 'supplier_transfer_not_found' using errcode = 'P0002'; end if;
    select * into v_supplier from public.suppliers s where s.id = v_quote.supplier_id and s.tenant_id = v_tenant;
    v_chat := v_quote.conversation_id;
    -- Lo mismo que muestra el chat: qué falta de lo pedido, qué viene en menor cantidad y qué subió.
    select q.value into v_seen from jsonb_array_elements(public.supplier_quotes_rows_internal(v_tenant, v_quote.supplier_id)) q where q.value->>'id' = v_id::text;
    select min(asked.asked_at) into v_asked_at from public.supplier_asked_internal(v_tenant, v_quote.supplier_id, v_quote.said_at) asked;
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'name', coalesce(nullif(btrim(p.website_name), ''), nullif(btrim(p.name), ''), l->>'description'), 'said', l->>'description',
             'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
             'quantity', (l->>'quantity')::numeric::integer, 'unit', round((l->>'unit')::numeric)::bigint, 'product_id', p.id)) order by ord)
      into v_lines
      from jsonb_array_elements(v_quote.lines) with ordinality e(l, ord)
      left join public.products p on p.id = (l->>'product_id')::uuid and p.tenant_id = v_tenant;
    select m.* into v_message from public.messages m where m.id = v_quote.message_id and m.tenant_id = v_tenant;
  else
    select * into v_order from public.supplier_orders so where so.id = v_id and so.tenant_id = v_tenant;
    if not found then raise exception 'supplier_transfer_not_found' using errcode = 'P0002'; end if;
    select * into v_supplier from public.suppliers s where s.id = v_order.supplier_id and s.tenant_id = v_tenant;
    v_chat := (public.supplier_order_chat_internal(v_tenant, v_order.supplier_id)->>'conversation_id')::uuid;
    v_asked_at := v_order.ordered_at;
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'name', coalesce(nullif(btrim(p.website_name), ''), nullif(btrim(p.name), ''), l.description), 'said', l.description,
             'image', coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')),
             'quantity', l.quantity::integer, 'unit', round(l.unit_net)::bigint, 'product_id', p.id)) order by l.line_no)
      into v_lines
      from public.supplier_order_lines l
      left join public.products p on p.id = l.product_id and p.tenant_id = v_tenant
     where l.order_id = v_order.id and l.tenant_id = v_tenant;
    -- El mensaje en que pidió ese total.
    select m.* into v_message from public.messages m
     where m.tenant_id = v_tenant and m.conversation_id = v_chat and m.message_direction = 'inbound' and m.created_at > v_order.ordered_at
       and regexp_replace(coalesce(m.content, ''), '(?<=\d)\.(?=\d{3})', '', 'g') ~ ('(^|\D)' || v_order.total_amount::bigint || '(\D|$)')
     order by m.message_sequence desc limit 1;
  end if;

  select * into v_advance from public.supplier_advances advance
   where advance.tenant_id = v_tenant and advance.voided_at is null
     and ((v_kind = 'quote' and advance.quote_id = v_id) or (v_kind = 'order' and advance.order_id = v_id))
   order by advance.created_at desc limit 1;

  -- Los datos de su cuenta, si los mandó por el chat: lo último que dijo, con su fecha y si cambió.
  select jsonb_strip_nulls(jsonb_build_object('text', said.content, 'at', said.created_at,
           'changed', case when said.before is not null and said.numbers is distinct from said.before then true end))
    into v_account
    from (select m.content, m.created_at, numbers.found as numbers,
                 lag(numbers.found) over (order by m.message_sequence) as before, row_number() over (order by m.message_sequence desc) as n
            from public.messages m
            cross join lateral (select string_agg(digits.d[1], ' ' order by digits.d[1]) as found
                                  from regexp_matches(regexp_replace(m.content, '(?<=\d)[.\- ](?=\d)', '', 'g'), '\d{7,}', 'g') as digits(d)) numbers
           where m.tenant_id = v_tenant and m.conversation_id = v_chat and m.message_direction = 'inbound' and length(m.content) between 30 and 900
             and m.content ~* '\m(banco|bco)\M' and m.content ~* '(cuenta|cta|vista|corriente)' and numbers.found is not null) said
   where said.n = 1;

  v_funds := public.funds_now_internal(v_tenant, now());
  return jsonb_strip_nulls(jsonb_build_object(
    'key', p_key, 'kind', v_kind, 'on', public.supplier_transfers_on_internal(v_tenant),
    'supplier', jsonb_strip_nulls(jsonb_build_object('id', v_supplier.id, 'name', v_supplier.name, 'image', nullif(btrim(v_supplier.image_url), ''))),
    'ref', case v_kind when 'quote' then v_quote.quote_ref else v_order.order_ref end,
    'at', coalesce(v_quote.said_at, v_message.created_at, v_order.ordered_at),
    'total', round(coalesce(v_quote.total_amount, v_order.total_amount))::bigint,
    'net', round(coalesce(v_quote.net_amount, v_order.net_amount))::bigint,
    'chat', v_chat,
    'message', case when v_message.id is not null then jsonb_strip_nulls(jsonb_build_object(
        'id', v_message.id, 'at', v_message.created_at, 'text', nullif(left(btrim(v_message.content), 400), ''), 'image', case when v_message.type = 'image' then true end)) end,
    'lines', v_lines,
    'asked', v_seen->'asked', 'missing', v_seen->'missing', 'less', v_seen->'less', 'extra', v_seen->'extra', 'raised', v_seen->'raised', 'order_total', v_seen->'order_total',
    'dues', nullif(public.supplier_dues_rows_internal(v_tenant, v_supplier.id), '[]'::jsonb),
    'bank', public.supplier_bank_name_internal(v_tenant, v_supplier.id),
    'account', v_account,
    'funds', jsonb_strip_nulls(jsonb_build_object('bank', v_funds->'bank', 'bank_at', v_funds->'bank_at', 'cash', v_funds->'cash')),
    'asked_at', v_asked_at,
    'advance', case when v_advance.id is not null then public.supplier_advance_json_internal(v_advance) end));
end;
$$;

-- 5. Anotarla ------------------------------------------------------------------------------------------------

create function public.supplier_transfer_note_v1(
  p_operation_key text, p_key text, p_amount numeric, p_paid_on date, p_source text,
  p_dues uuid[] default '{}', p_proof_file_id uuid default null, p_again boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_key text := nullif(btrim(p_operation_key), '');
  v_kind text := split_part(coalesce(p_key, ''), ':', 1);
  v_ref uuid;
  v_supplier uuid;
  v_name text;
  v_said text;
  v_asked numeric;
  v_today date;
  v_at timestamptz;
  v_old public.supplier_advances%rowtype;
  v_new public.supplier_advances%rowtype;
  v_id uuid := gen_random_uuid();
  v_entry uuid := gen_random_uuid();
  v_from public.accounts%rowtype;
  v_to public.accounts%rowtype;
  v_method uuid;
  v_title text;
  v_dues uuid[];
  v_purchase uuid;
  v_paid jsonb;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'supplier_transfer_forbidden' using errcode = '42501';
  end if;
  if not public.supplier_transfers_on_internal(v_tenant) then
    raise exception 'supplier_transfer_off' using errcode = '55000';
  end if;
  v_today := (now() at time zone public.workshop_time_zone_internal(v_tenant))::date;
  if v_key is null or length(v_key) not between 8 and 160
     or v_kind not in ('quote', 'order', 'supplier') or split_part(p_key, ':', 2) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or p_amount is null or p_amount <> trunc(p_amount) or p_amount not between 1 and 99999999
     or p_paid_on is null or p_paid_on not between v_today - 120 and v_today
     or p_source is null or p_source not in ('bank', 'cash', 'owner') then
    raise exception 'supplier_transfer_invalid' using errcode = '22023';
  end if;
  v_ref := split_part(p_key, ':', 2)::uuid;

  if v_kind = 'quote' then
    select q.supplier_id, q.quote_ref, q.total_amount into v_supplier, v_said, v_asked from public.supplier_quotes q where q.id = v_ref and q.tenant_id = v_tenant;
  elsif v_kind = 'order' then
    select so.supplier_id, so.order_ref, so.total_amount into v_supplier, v_said, v_asked from public.supplier_orders so where so.id = v_ref and so.tenant_id = v_tenant;
  else
    select s.id into v_supplier from public.suppliers s where s.id = v_ref and s.tenant_id = v_tenant;
  end if;
  select s.name into v_name from public.suppliers s where s.id = v_supplier and s.tenant_id = v_tenant;
  if v_name is null then raise exception 'supplier_transfer_not_found' using errcode = 'P0002'; end if;
  if p_proof_file_id is not null and not exists (
       select 1 from public.app_files file where file.id = p_proof_file_id and file.tenant_id = v_tenant and file.deleted_at is null) then
    raise exception 'supplier_transfer_proof_missing' using errcode = '22023';
  end if;

  -- De a una por proveedor: dos personas, o dos toques, no la anotan dos veces.
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':supplier-transfer:' || v_supplier, 0));
  select * into v_old from public.supplier_advances advance where advance.tenant_id = v_tenant and advance.operation_key = v_key;
  if found then
    if v_old.amount <> p_amount or v_old.source <> p_source or v_old.paid_on <> p_paid_on or v_old.supplier_id <> v_supplier then
      raise exception 'supplier_transfer_key_reused' using errcode = '23505';
    end if;
    return public.supplier_advance_json_internal(v_old) || jsonb_build_object('replayed', true);
  end if;
  if v_kind = 'order' then
    select public.supplier_order_purchase_internal(so) into v_purchase from public.supplier_orders so where so.id = v_ref and so.tenant_id = v_tenant;
  end if;
  -- `p_again`: una persona dice que es otra transferencia, aunque se parezca.
  if not coalesce(p_again, false) then
    -- La misma, anotada por ahí mismo o por otro lado: por su pedido, por lo que cotizó, o suelta.
    select * into v_old from public.supplier_advances advance
     where advance.tenant_id = v_tenant and advance.supplier_id = v_supplier and advance.voided_at is null
       and ((v_kind = 'quote' and advance.quote_id = v_ref) or (v_kind = 'order' and advance.order_id = v_ref)
            or (abs(advance.amount - p_amount) <= 1 and advance.paid_on between p_paid_on - 7 and p_paid_on + 7))
     order by (v_kind = 'quote' and advance.quote_id is not distinct from v_ref) or (v_kind = 'order' and advance.order_id is not distinct from v_ref) desc,
              advance.created_at desc limit 1;
    if found then
      update public.supplier_advances advance
         set quote_id = coalesce(advance.quote_id, case when v_kind = 'quote' then v_ref end),
             order_id = coalesce(advance.order_id, case when v_kind = 'order' then v_ref end), updated_at = clock_timestamp()
       where advance.id = v_old.id returning * into v_old;
      return public.supplier_advance_json_internal(v_old) || jsonb_build_object('already', true);
    end if;
    -- O ya está pagada en una compra: la cartola la vio primero, o alguien anotó el pago ahí.
    select jsonb_build_object('id', invoice.id, 'number', coalesce(nullif(btrim(invoice.supplier_invoice_number), ''), invoice.invoice_number),
                              'on', public.accounting_day_internal(v_tenant, payment.date), 'amount', payment.amount::bigint)
      into v_paid
      from public.purchase_payments payment
      join public.purchase_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id
     where payment.tenant_id = v_tenant and payment.deleted_at is null and invoice.supplier_id = v_supplier and invoice.status <> 'cancelled'
       and not exists (select 1 from public.supplier_advances used where used.payment_id = payment.id)
       and ((abs(payment.amount - p_amount) <= 1 and public.accounting_day_internal(v_tenant, payment.date) between p_paid_on - 10 and p_paid_on + 10)
            or (invoice.id = v_purchase and invoice.balance <= 0))
     order by abs(public.accounting_day_internal(v_tenant, payment.date) - p_paid_on), payment.created_at desc limit 1;
    if v_paid is not null then
      return jsonb_build_object('paid', v_paid);
    end if;
  end if;

  select coalesce(array_agg(due.id order by due.created_at, due.id), '{}') into v_dues
    from public.supplier_dues due
   where due.tenant_id = v_tenant and due.supplier_id = v_supplier and due.id = any (coalesce(p_dues, '{}')) and due.kind = 'money' and due.state = 'open' and due.amount is not null;
  if cardinality(v_dues) <> cardinality(coalesce(p_dues, '{}')) then
    raise exception 'supplier_transfer_due_gone' using errcode = '55000';
  end if;

  if p_source = 'bank' then
    select account.* into v_from from public.payment_methods method join public.accounts account on account.id = method.account_id and account.tenant_id = v_tenant
     where method.tenant_id = v_tenant and method.code = 'transfer' order by method.is_active desc, method.sort_order limit 1;
  elsif p_source = 'cash' then
    select account.* into v_from from public.accounts account where account.id = public.tenant_cash_account_internal(v_tenant) and account.tenant_id = v_tenant;
  else
    v_from := public.contribution_account_internal(v_tenant);
  end if;
  -- En dos pasos: la primera vez crea la cuenta y el medio, y una sola consulta no los vería.
  v_method := public.supplier_advance_method_internal(v_tenant);
  select account.* into v_to from public.payment_methods method join public.accounts account on account.id = method.account_id
   where method.id = v_method;
  if v_from.id is null or v_to.id is null then raise exception 'supplier_transfer_account_missing' using errcode = '23514'; end if;

  v_title := left(case p_source when 'cash' then 'Pago adelantado a ' else 'Transferencia a ' end || v_name || coalesce(' · ' || nullif(btrim(v_said), ''), ''), 300);
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, notes, source_module, source_reference, status, total_debit, total_credit, created_by)
  values (v_entry, v_tenant, public.get_next_document_number(v_tenant, 'journal_entry'), p_paid_on, v_title, 'payment',
          'Anotado antes de tener la compra', 'supplier_advances', v_id::text, 'posted', p_amount, p_amount, v_actor);
  insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount) values
    (v_tenant, v_entry, v_to.id, v_to.code, v_to.name, v_title, p_amount, 0),
    (v_tenant, v_entry, v_from.id, v_from.code, v_from.name, v_title, 0, p_amount);

  insert into public.supplier_advances (id, tenant_id, supplier_id, quote_id, order_id, reference, asked_amount, amount, dues, paid_on, source, journal_entry_id, proof_file_id, operation_key, created_by)
  values (v_id, v_tenant, v_supplier, case when v_kind = 'quote' then v_ref end, case when v_kind = 'order' then v_ref end, left(nullif(btrim(v_said), ''), 60), v_asked,
          p_amount, v_dues, p_paid_on, p_source, v_entry, p_proof_file_id, v_key, v_actor)
  returning * into v_new;

  -- «Descontado · falta ingresar esa compra»: deja de cobrarse, y espera a la compra de esta transferencia.
  update public.supplier_dues due set discounted_at = clock_timestamp(), closed_by = v_actor, updated_at = clock_timestamp() where due.id = any (v_dues);

  -- Salió de la caja antes del último conteo: ese faltante queda explicado.
  if p_source = 'cash' then
    v_at := least((p_paid_on::timestamp + interval '12 hours') at time zone public.workshop_time_zone_internal(v_tenant), now());
    perform public.explain_cash_count_internal(v_tenant, v_actor, v_at,
      jsonb_build_object('kind', 'purchase', 'title', v_title, 'amount', -p_amount::bigint, 'ok', true));
  end if;

  -- Si la compra ya estaba ingresada y es la suya, queda pagada al tiro.
  v_purchase := public.supplier_advance_purchase_internal(v_new);
  if v_purchase is not null then
    perform public.supplier_advance_apply_internal(v_id, v_purchase, v_actor);
  end if;
  -- La cartola puede traerla ya: que el banco vuelva a mirar.
  if p_source = 'bank' then perform public.bank_request_look_internal(v_tenant, v_from.id, 'operation'); end if;

  select * into v_new from public.supplier_advances advance where advance.id = v_id;
  return public.supplier_advance_json_internal(v_new);
end;
$$;

-- El comprobante que llega después de anotarla.
create function public.supplier_transfer_proof_v1(p_advance_id uuid, p_proof_file_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  a public.supplier_advances%rowtype;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'supplier_transfer_forbidden' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_files file where file.id = p_proof_file_id and file.tenant_id = v_tenant and file.deleted_at is null) then
    raise exception 'supplier_transfer_proof_missing' using errcode = '22023';
  end if;
  update public.supplier_advances advance set proof_file_id = p_proof_file_id, updated_at = clock_timestamp()
   where advance.id = p_advance_id and advance.tenant_id = v_tenant and advance.voided_at is null
  returning * into a;
  if not found then raise exception 'supplier_transfer_not_found' using errcode = 'P0002'; end if;
  return public.supplier_advance_json_internal(a);
end;
$$;

-- No se hizo, o se anotó mal: su asiento se revierte con la misma fecha.
create function public.supplier_transfer_undo_v1(p_advance_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  a public.supplier_advances%rowtype;
begin
  if v_tenant is null or v_actor is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'supplier_transfer_forbidden' using errcode = '42501';
  end if;
  select * into a from public.supplier_advances advance where advance.id = p_advance_id and advance.tenant_id = v_tenant;
  if not found then raise exception 'supplier_transfer_not_found' using errcode = 'P0002'; end if;
  -- El banco no la concilia mientras se deshace.
  perform public.bank_lock_internal(v_tenant);
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':supplier-transfer:' || a.supplier_id, 0));
  select * into a from public.supplier_advances advance where advance.id = p_advance_id for update;
  if a.voided_at is not null then return public.supplier_advance_json_internal(a); end if;
  if exists (select 1 from public.bank_reconciliation_allocations seen
              where seen.tenant_id = v_tenant and seen.target_kind = 'journal_entry' and seen.target_id = a.journal_entry_id) then
    raise exception 'supplier_transfer_in_bank' using errcode = '55000';
  end if;
  if public.supplier_advance_payment_internal(a) is not null then
    raise exception 'supplier_transfer_used' using errcode = '55000';
  end if;
  perform public.bank_reverse_journal_internal(v_tenant, a.journal_entry_id, 'supplier_advances', 'La transferencia no se hizo');
  if a.source = 'cash' then
    perform public.explain_cash_count_internal(v_tenant, v_actor,
      least((a.paid_on::timestamp + interval '12 hours') at time zone public.workshop_time_zone_internal(v_tenant), a.created_at),
      jsonb_build_object('kind', 'purchase', 'title', 'Pago adelantado · deshecho', 'amount', a.amount::bigint, 'ok', true));
  end if;
  update public.supplier_dues due set discounted_at = null, closed_by = null, updated_at = clock_timestamp()
   where due.tenant_id = v_tenant and due.id = any (a.dues) and due.state = 'open' and due.discounted_at is not null;
  update public.supplier_advances advance set voided_at = clock_timestamp(), voided_by = v_actor, void_reason = 'No se hizo', updated_at = clock_timestamp()
   where advance.id = a.id returning * into a;
  return public.supplier_advance_json_internal(a);
end;
$$;

-- Usarla en la compra que dice una persona, o soltarla de la que la usó.
create function public.supplier_transfer_use_v1(p_advance_id uuid, p_invoice_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  a public.supplier_advances%rowtype;
  v_payment uuid;
begin
  if v_tenant is null or auth.uid() is null or not public.can_manage_tenant_accounting(v_tenant) then
    raise exception 'supplier_transfer_forbidden' using errcode = '42501';
  end if;
  select * into a from public.supplier_advances advance where advance.id = p_advance_id and advance.tenant_id = v_tenant and advance.voided_at is null;
  if not found then raise exception 'supplier_transfer_not_found' using errcode = 'P0002'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':supplier-transfer:' || a.supplier_id, 0));
  v_payment := public.supplier_advance_payment_internal(a);
  if p_invoice_id is null then
    if v_payment is not null then
      delete from public.purchase_payments payment where payment.id = v_payment and payment.tenant_id = v_tenant;
    end if;
  elsif v_payment is null then
    if public.supplier_advance_apply_internal(a.id, p_invoice_id, auth.uid(), true) is null then
      raise exception 'supplier_transfer_not_for_it' using errcode = '55000';
    end if;
  elsif not exists (select 1 from public.purchase_payments payment where payment.id = v_payment and payment.invoice_id = p_invoice_id) then
    raise exception 'supplier_transfer_used' using errcode = '55000';
  end if;
  select * into a from public.supplier_advances advance where advance.id = p_advance_id;
  return public.supplier_advance_json_internal(a);
end;
$$;

-- 6. Una sola vez en todas partes ------------------------------------------------------------------------------

-- El medio inactivo sólo lo usa el comando de arriba. Y ese pago no cambia de monto ni de medio, porque su
-- plata ya salió con la transferencia: se elimina, y la transferencia queda libre.
select pg_temp.patch_function('public.validate_purchase_payment_integrity()', jsonb_build_array(
  jsonb_build_array(
$a$       method.is_active is true
       or ($a$,
$b$       method.is_active is true
       -- Lo que ya se transfirió (20261231040000): no es un medio que alguien elija.
       or (method.code = 'supplier_advance' and coalesce(current_setting('app.supplier_advance', true), '') <> '')
       or ($b$),
  jsonb_build_array(
$a$  if NEW.invoice_id is null then
    raise exception 'El pago debe pertenecer a una factura de compra.';
  end if;$a$,
$b$  if NEW.invoice_id is null then
    raise exception 'El pago debe pertenecer a una factura de compra.';
  end if;
  if TG_OP = 'UPDATE' and (NEW.amount is distinct from public.clp_round(OLD.amount) or NEW.payment_method_id is distinct from OLD.payment_method_id
                           or NEW.invoice_id is distinct from OLD.invoice_id)
     and exists (select 1 from public.supplier_advances advance where advance.payment_id = OLD.id and advance.voided_at is null) then
    raise exception 'Este pago es de una transferencia ya anotada. Elimínalo para soltarla.' using errcode = 'check_violation';
  end if;$b$)));

-- La línea del banco que es de una transferencia anotada no paga otra cosa.
select pg_temp.patch_function('public.supplier_order_payment_internal(public.supplier_orders, numeric)', jsonb_build_array(
  jsonb_build_array(
$a$       and public.bank_counterparty_internal(r.counterparty_observed) is not null
  ), open_rows as ($a$,
$b$       and public.bank_counterparty_internal(r.counterparty_observed) is not null
    union
    -- También con el nombre con que salió una transferencia anotada (20261231040000).
    select public.bank_counterparty_internal(r.counterparty_observed)
      from public.supplier_advances advance
      join public.bank_reconciliation_allocations a on a.tenant_id = advance.tenant_id and a.target_kind = 'journal_entry' and a.target_id = advance.journal_entry_id
      join public.bank_statement_rows r on r.tenant_id = a.tenant_id and r.id = a.row_id
     where advance.tenant_id = (p_order).tenant_id and advance.supplier_id = (p_order).supplier_id
       and public.bank_counterparty_internal(r.counterparty_observed) is not null
  ), open_rows as ($b$),
  jsonb_build_array(
$a$       -- El que paga justo otro pedido abierto del mismo proveedor es de ese otro.$a$,
$b$       -- La de una transferencia ya anotada es de ella.
       and not exists (
         select 1 from public.supplier_advances advance
          where advance.tenant_id = r.tenant_id and advance.supplier_id = (p_order).supplier_id and advance.voided_at is null and advance.source = 'bank'
            and advance.amount = r.amount and r.booking_date between advance.paid_on - 3 and advance.paid_on + 6
            and not exists (select 1 from public.bank_reconciliation_allocations seen
                             where seen.tenant_id = advance.tenant_id and seen.target_kind = 'journal_entry' and seen.target_id = advance.journal_entry_id))
       -- El que paga justo otro pedido abierto del mismo proveedor es de ese otro.$b$)));

-- La caja que llega: primero lo que ya se transfirió por ella.
select pg_temp.patch_function('public.supplier_order_receive_v1(uuid, jsonb, jsonb)', jsonb_build_array(
  jsonb_build_array(
$a$  v_no_tax boolean;
begin$a$,
$b$  v_no_tax boolean;
  v_advance uuid;
begin$b$),
  jsonb_build_array(
$a$  select * into v_paid from public.supplier_order_payment_internal(v_order, v_total);$a$,
$b$  -- Lo que ya se transfirió por ella la paga, y no se busca otro pago (20261231040000).
  v_advance := public.supplier_advance_take_internal(v_tenant, v_invoice.id, v_order.id, auth.uid());
  select * into v_paid from public.supplier_order_payment_internal(v_order, v_total) where v_advance is null;$b$),
  jsonb_build_array(
$a$  if v_paid.row_id is null and v_order.paid_at is not null then$a$,
$b$  if v_paid.row_id is null and v_advance is null and v_order.paid_at is not null then$b$),
  jsonb_build_array(
$a$      'paid_on', case when v_payment is not null then$a$,
$b$      'paid_on', case when v_advance is not null then (
          select advance.paid_on from public.supplier_advances advance where advance.id = v_advance and public.supplier_advance_payment_internal(advance) is not null)
        when v_payment is not null then$b$)));

select pg_temp.patch_function('public.supplier_order_box_v1(uuid)', jsonb_build_array(jsonb_build_array(
$a$  select jsonb_build_object('on', paid.booked_on, 'amount', paid.amount) into v_paid
    from public.supplier_order_payment_internal(v_order, null) paid;$a$,
$b$  -- Lo que se transfirió por él, anotado antes de que llegara (20261231040000).
  select jsonb_build_object('on', advance.paid_on, 'amount', advance.amount) into v_paid
    from public.supplier_advances advance
   where v_order.closed_at is null and public.supplier_transfers_on_internal(v_tenant) and advance.id = public.supplier_advance_pick_internal(
           v_tenant, v_order.supplier_id, v_order.id, v_order.total_amount, public.tenant_business_date(v_tenant, v_order.ordered_at));
  if v_paid is null then
    select jsonb_build_object('on', paid.booked_on, 'amount', paid.amount) into v_paid
      from public.supplier_order_payment_internal(v_order, null) paid;
  end if;$b$)));

-- El banco reconoce la transferencia por el nombre del proveedor, igual que un pago de compra.
select pg_temp.patch_function('public.bank_reconciliation_candidate_identity(uuid, text, uuid)', jsonb_build_array(jsonb_build_array(
$a$    if v_source_module = 'employee_advances'$a$,
$b$    -- Lo transferido a un proveedor antes de tener su compra (20261231040000).
    if v_source_module = 'supplier_advances' then
      select jsonb_build_object(
        'counterparty_kind', 'supplier',
        'counterparty_id', supplier.id,
        'counterparty_rut', nullif(btrim(coalesce(supplier.rut, '')), ''),
        'counterparty_names', public.bank_reconciliation_name_list(
          array[supplier.name, supplier.legal_name, supplier.trade_name, supplier.owner_name]
            || coalesce(supplier.aliases, array[]::text[])
        ),
        'document_number', advance.reference
      ) into v_result
        from public.supplier_advances advance
        join public.suppliers supplier
          on supplier.tenant_id = advance.tenant_id
         and supplier.id = advance.supplier_id
       where advance.tenant_id = p_tenant_id
         and advance.journal_entry_id = p_target_id;
      return coalesce(v_result, '{}'::jsonb);
    end if;
    if v_source_module = 'employee_advances'$b$)));

-- En la caja, lo que se pagó adelantado en efectivo es una compra.
select pg_temp.patch_function('public.cash_movements_since_internal(uuid, uuid, timestamptz, date)', jsonb_build_array(jsonb_build_array(
$a$              when moves.source_module = 'purchase_payments' then 'purchase'$a$,
$b$              when moves.source_module in ('purchase_payments', 'supplier_advances') then 'purchase'$b$)));

-- La deuda que se descontó en una transferencia espera a la compra de esa transferencia: ninguna otra la toma.
select pg_temp.patch_function('public.supplier_dues_settle_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array(
$a$     and due.kind = 'money' and due.state = 'open' and due.purchase_invoice_id is null and due.amount is not null and found.many = 1 and d.id = due.id;$a$,
$b$     and due.kind = 'money' and due.state = 'open' and due.purchase_invoice_id is null and due.amount is not null and found.many = 1 and d.id = due.id
     and not public.supplier_due_reserved_internal(due.id);$b$),
  jsonb_build_array(
$a$       and d.kind = 'money' and d.state = 'open' and d.discounted_at is not null
$a$,
$b$       and d.kind = 'money' and d.state = 'open' and d.discounted_at is not null
       and not public.supplier_due_reserved_internal(d.id)
$b$)));
select pg_temp.patch_function('public.supplier_credit_settle_internal(uuid, uuid)', jsonb_build_array(jsonb_build_array(
$a$           -- Lo que una persona soltó no se vuelve a juntar.$a$,
$b$           -- Lo que se descontó en una transferencia anotada es de su compra (20261231040000).
           and not public.supplier_due_reserved_internal(d.id)
           -- Lo que una persona soltó no se vuelve a juntar.$b$)));
-- Con `app.supplier_due_purchase`, el descuento va en esa compra y no en la que más se parezca.
select pg_temp.patch_function('public.supplier_due_close_internal(uuid, uuid, uuid, text)', jsonb_build_array(
  jsonb_build_array(
$a$  v_where uuid;
begin$a$,
$b$  v_where uuid;
  v_only uuid := nullif(current_setting('app.supplier_due_purchase', true), '')::uuid;
begin$b$),
  jsonb_build_array(
$a$       and pi.status in ('confirmed', 'received', 'paid') and pi.balance > 0
     order by abs(pi.balance - coalesce(d.amount, 0)), pi.date limit 1$a$,
$b$       and pi.status in ('confirmed', 'received', 'paid') and pi.balance > 0 and (v_only is null or pi.id = v_only)
     order by abs(pi.balance - coalesce(d.amount, 0)), pi.date limit 1$b$),
  jsonb_build_array(
$a$         and pi.date > v_purchase.date and pi.status in ('confirmed', 'received', 'paid') order by pi.date desc limit 1;$a$,
$b$         and (pi.id = v_only or (v_only is null and pi.date > v_purchase.date)) and pi.status in ('confirmed', 'received', 'paid') order by pi.date desc limit 1;$b$)));

-- El pase de cada pocos minutos: primero la transferencia, después lo que se debía.
select pg_temp.patch_function('public.supplier_orders_settle_all_v1()', jsonb_build_array(jsonb_build_array(
$a$    perform public.supplier_orders_settle_internal(v_tenant);
$a$,
$b$    perform public.supplier_orders_settle_internal(v_tenant);
    begin
      perform public.supplier_advances_settle_internal(v_tenant);
    exception when others then
      raise warning 'supplier_advances tenant=% error=%', v_tenant, sqlerrm;
    end;
$b$)));

-- Una cotización ya anotada está pagada, con o sin una foto en el chat.
select pg_temp.patch_function('public.supplier_quotes_rows_internal(uuid, uuid)', jsonb_build_array(jsonb_build_array(
$a$                      and proof.type in ('image', 'file') and proof.created_at > q.said_at) as paid$a$,
$b$                      and proof.type in ('image', 'file') and proof.created_at > q.said_at)
             or exists (select 1 from public.supplier_advances advance
                         where advance.tenant_id = q.tenant_id and advance.quote_id = q.id and advance.voided_at is null) as paid$b$)));

-- Y no vuelve a pedir que se transfiera. De paso la fila dice de quién es, qué debe y cuánto no viene.
select pg_temp.patch_function('public.agent_today_orders_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array(
$a$             'id', orders.o->>'id', 'supplier', orders.o->>'supplier_name', 'ref', orders.o->>'ref', 'state', orders.o->>'state',
             'ordered_at', orders.o->>'ordered_at', 'total', (orders.o->>'total')::numeric)))
    from orders
    join lateral ($a$,
$b$             'id', orders.o->>'id', 'supplier', orders.o->>'supplier_name', 'ref', orders.o->>'ref', 'state', orders.o->>'state',
             'ordered_at', orders.o->>'ordered_at', 'total', (orders.o->>'total')::numeric, 'supplier_id', orders.o->>'supplier_id',
             'owes', (select sum(due.amount) from public.supplier_dues due where due.tenant_id = p_tenant_id and due.supplier_id = (orders.o->>'supplier_id')::uuid
                                                                             and due.kind = 'money' and due.state = 'open' and due.discounted_at is null))))
    from orders
    join lateral ($b$),
  jsonb_build_array(
$a$     and (orders.o->>'ordered_at')::timestamptz > p_now - interval '30 days'
     and not exists ($a$,
$b$     and (orders.o->>'ordered_at')::timestamptz > p_now - interval '30 days'
     -- Ya se anotó la transferencia, por este pedido o por lo que cotizó (20261231040000).
     and public.supplier_advance_pick_internal(p_tenant_id, (orders.o->>'supplier_id')::uuid, (orders.o->>'id')::uuid, (orders.o->>'total')::numeric,
                                               ((orders.o->>'ordered_at')::timestamptz)::date, false) is null
     and not exists ($b$),
  jsonb_build_array(
$a$             'id', q.value->>'id', 'supplier', q.value->>'supplier', 'ref', q.value->>'ref', 'state', 'ordered', 'ordered_at', q.value->>'at', 'total', (q.value->>'total')::numeric)))$a$,
$b$             'id', q.value->>'id', 'supplier', q.value->>'supplier', 'ref', q.value->>'ref', 'state', 'ordered', 'ordered_at', q.value->>'at', 'total', (q.value->>'total')::numeric,
             'supplier_id', q.value->>'supplier_id',
             'asked', (q.value->>'asked')::integer,
             'lacks', nullif(coalesce(jsonb_array_length(q.value->'missing'), 0) + coalesce(jsonb_array_length(q.value->'less'), 0), 0),
             'owes', (select sum(due.amount) from public.supplier_dues due where due.tenant_id = p_tenant_id and due.supplier_id = (q.value->>'supplier_id')::uuid
                                                                             and due.kind = 'money' and due.state = 'open' and due.discounted_at is null))))$b$)));

-- El chat del proveedor, su caja y el pago de una compra ven lo que se transfirió y no tiene compra.
select pg_temp.patch_function('public.supplier_dues_v1(uuid)', jsonb_build_array(jsonb_build_array(
$a$    'money', public.can_manage_tenant_accounting(v_tenant),$a$,
$b$    'money', public.can_manage_tenant_accounting(v_tenant),
    'advances', case when public.can_manage_tenant_accounting(v_tenant) then (select jsonb_agg(public.supplier_advance_json_internal(advance) order by advance.paid_on, advance.created_at) from public.supplier_advances advance
                  where advance.tenant_id = v_tenant and (p_supplier_id is null or advance.supplier_id = p_supplier_id) and advance.voided_at is null
                    and public.supplier_advance_payment_internal(advance) is null) end,$b$)));

-- Lo que un proveedor recibió, el día en que salió la plata: los pagos de compra y lo transferido antes de
-- tenerla. El pago con que la compra usa una transferencia no es otra salida.
create view public.supplier_money_out with (security_invoker = true) as
  select payment.id, payment.tenant_id, payment.amount, payment.date, payment.deleted_at, payment.invoice_id, null::uuid as supplier_id, null::text as reference
    from public.purchase_payments payment
   where not exists (select 1 from public.supplier_advances advance where advance.payment_id = payment.id)
  union all
  select advance.id, advance.tenant_id, advance.amount, (advance.paid_on + time '12:00') at time zone public.workshop_time_zone_internal(advance.tenant_id),
         advance.voided_at, null::uuid, advance.supplier_id, advance.reference
    from public.supplier_advances advance;
revoke all on table public.supplier_money_out from public, anon, authenticated, service_role;
comment on view public.supplier_money_out is 'La plata que salió hacia proveedores, por el día en que salió. La leen los informes en efectivo.';

select pg_temp.patch_function('public.get_income_statement_data_internal(timestamptz, timestamptz, boolean)', jsonb_build_array(jsonb_build_array(
$a$      from public.purchase_payments pp$a$, $b$      from public.supplier_money_out pp$b$)));
select pg_temp.patch_function('public.get_income_expense_daily_timeseries_internal(timestamptz, timestamptz, boolean)', jsonb_build_array(jsonb_build_array(
$a$from public.purchase_payments pp$a$, $b$from public.supplier_money_out pp$b$)));
select pg_temp.patch_function('public.get_income_expense_timeseries_internal(integer, boolean)', jsonb_build_array(jsonb_build_array(
$a$from public.purchase_payments pp$a$, $b$from public.supplier_money_out pp$b$)));
select pg_temp.patch_function('public.get_expense_period_details(timestamptz, timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array(
$a$        invoice.invoice_number as document_number,
        coalesce(nullif(btrim(supplier.name), ''), 'Proveedor') as description,
        'Pago a Proveedor'::text as account_name,$a$,
$b$        coalesce(invoice.invoice_number, payment.reference) as document_number,
        coalesce(nullif(btrim(supplier.name), ''), 'Proveedor') as description,
        case when payment.supplier_id is null then 'Pago a Proveedor' else 'Transferido antes de la compra' end::text as account_name,$b$),
  jsonb_build_array(
$a$        'purchase_payment'::text as source_type,$a$,
$b$        case when payment.supplier_id is null then 'purchase_payment' else 'supplier_advance' end::text as source_type,$b$),
  jsonb_build_array(
$a$      from public.purchase_payments payment
      left join public.purchase_invoices invoice$a$,
$b$      from public.supplier_money_out payment
      left join public.purchase_invoices invoice$b$),
  jsonb_build_array(
$a$        on supplier.id = invoice.supplier_id
       and supplier.tenant_id = payment.tenant_id$a$,
$b$        on supplier.id = coalesce(invoice.supplier_id, payment.supplier_id)
       and supplier.tenant_id = payment.tenant_id$b$)));

-- En el presupuesto de compra del mes, lo transferido sin compra ya se gastó. Si es de un pedido o de una
-- cotización que esta cuenta ya mira, no se suma otra vez.
select pg_temp.patch_function('public.purchases_on_order_internal(uuid)', jsonb_build_array(
  jsonb_build_array(
$a$  ), asked as ($a$,
$b$  ), advanced as (
    select advance.amount as total from public.supplier_advances advance
     where advance.tenant_id = p_tenant_id and advance.voided_at is null and public.supplier_advance_payment_internal(advance) is null
       and not exists (select 1 from orders where orders.supplier_id = advance.supplier_id)
       and not exists (select 1 from quoted where quoted.supplier_id = advance.supplier_id)
  ), asked as ($b$),
  jsonb_build_array(
$a$               + coalesce((select sum(asked.total) from asked), 0))$a$,
$b$               + coalesce((select sum(asked.total) from asked), 0) + coalesce((select sum(advanced.total) from advanced), 0))$b$)));

-- 7. Quién puede ------------------------------------------------------------------------------------------------

revoke all on function public.supplier_transfers_on_internal(uuid), public.supplier_advance_method_internal(uuid),
  public.supplier_advance_payment_internal(public.supplier_advances), public.supplier_advance_pick_internal(uuid, uuid, uuid, numeric, date, boolean, uuid),
  public.supplier_advance_purchase_internal(public.supplier_advances), public.supplier_due_reserved_internal(uuid),
  public.supplier_advance_apply_internal(uuid, uuid, uuid, boolean), public.supplier_advance_take_internal(uuid, uuid, uuid, uuid),
  public.supplier_advances_settle_internal(uuid, uuid), public.supplier_advance_json_internal(public.supplier_advances),
  public.supplier_bank_name_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.supplier_transfer_sheet_v1(text), public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean),
  public.supplier_transfer_proof_v1(uuid, uuid), public.supplier_transfer_undo_v1(uuid), public.supplier_transfer_use_v1(uuid, uuid) from public, anon;
grant execute on function public.supplier_transfer_sheet_v1(text), public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean),
  public.supplier_transfer_proof_v1(uuid, uuid), public.supplier_transfer_undo_v1(uuid), public.supplier_transfer_use_v1(uuid, uuid) to authenticated;

-- Parte apagado en los talleres que ya existen.
insert into public.company_settings (tenant_id, key, value)
select tenant.id, 'supplier_transfers_mode', 'off' from public.tenants tenant
on conflict (tenant_id, key) do nothing;

commit;
