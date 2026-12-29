-- Vuelta atrás de 20261231040000. Sólo si no hay ninguna transferencia anotada: con una, lo correcto es apagar
-- `company_settings.supplier_transfers_mode`, que deja los libros como están.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '60s';

do $$
begin
  if exists (select 1 from public.supplier_advances advance where advance.voided_at is null) then
    raise exception 'Hay transferencias anotadas: se apaga el interruptor, no se vuelve atrás';
  end if;
end;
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

select pg_temp.patch_function('public.purchases_on_order_internal(uuid)', jsonb_build_array(
  jsonb_build_array(
$b$               + coalesce((select sum(asked.total) from asked), 0) + coalesce((select sum(advanced.total) from advanced), 0))$b$,
$a$               + coalesce((select sum(asked.total) from asked), 0))$a$),
  jsonb_build_array(
$b$  ), advanced as (
    select advance.amount as total from public.supplier_advances advance
     where advance.tenant_id = p_tenant_id and advance.voided_at is null and public.supplier_advance_payment_internal(advance) is null
       and not exists (select 1 from orders where orders.supplier_id = advance.supplier_id)
       and not exists (select 1 from quoted where quoted.supplier_id = advance.supplier_id)
  ), asked as ($b$,
$a$  ), asked as ($a$)));
select pg_temp.patch_function('public.get_expense_period_details(timestamptz, timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array(
$b$        on supplier.id = coalesce(invoice.supplier_id, payment.supplier_id)
       and supplier.tenant_id = payment.tenant_id$b$,
$a$        on supplier.id = invoice.supplier_id
       and supplier.tenant_id = payment.tenant_id$a$),
  jsonb_build_array(
$b$      from public.supplier_money_out payment
      left join public.purchase_invoices invoice$b$,
$a$      from public.purchase_payments payment
      left join public.purchase_invoices invoice$a$),
  jsonb_build_array(
$b$        case when payment.supplier_id is null then 'purchase_payment' else 'supplier_advance' end::text as source_type,$b$,
$a$        'purchase_payment'::text as source_type,$a$),
  jsonb_build_array(
$b$        coalesce(invoice.invoice_number, payment.reference) as document_number,
        coalesce(nullif(btrim(supplier.name), ''), 'Proveedor') as description,
        case when payment.supplier_id is null then 'Pago a Proveedor' else 'Transferido antes de la compra' end::text as account_name,$b$,
$a$        invoice.invoice_number as document_number,
        coalesce(nullif(btrim(supplier.name), ''), 'Proveedor') as description,
        'Pago a Proveedor'::text as account_name,$a$)));
select pg_temp.patch_function('public.get_income_expense_timeseries_internal(integer, boolean)', jsonb_build_array(
  jsonb_build_array(
$b$from public.supplier_money_out pp$b$,
$a$from public.purchase_payments pp$a$)));
select pg_temp.patch_function('public.get_income_expense_daily_timeseries_internal(timestamptz, timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array(
$b$from public.supplier_money_out pp$b$,
$a$from public.purchase_payments pp$a$)));
select pg_temp.patch_function('public.get_income_statement_data_internal(timestamptz, timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array(
$b$      from public.supplier_money_out pp$b$,
$a$      from public.purchase_payments pp$a$)));
select pg_temp.patch_function('public.supplier_dues_v1(uuid)', jsonb_build_array(
  jsonb_build_array(
$b$    'money', public.can_manage_tenant_accounting(v_tenant),
    'advances', case when public.can_manage_tenant_accounting(v_tenant) then (select jsonb_agg(public.supplier_advance_json_internal(advance) order by advance.paid_on, advance.created_at) from public.supplier_advances advance
                  where advance.tenant_id = v_tenant and (p_supplier_id is null or advance.supplier_id = p_supplier_id) and advance.voided_at is null
                    and public.supplier_advance_payment_internal(advance) is null) end,$b$,
$a$    'money', public.can_manage_tenant_accounting(v_tenant),$a$)));
select pg_temp.patch_function('public.agent_today_orders_internal(uuid, uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array(
$b$             'id', q.value->>'id', 'supplier', q.value->>'supplier', 'ref', q.value->>'ref', 'state', 'ordered', 'ordered_at', q.value->>'at', 'total', (q.value->>'total')::numeric,
             'supplier_id', q.value->>'supplier_id',
             'asked', (q.value->>'asked')::integer,
             'lacks', nullif(coalesce(jsonb_array_length(q.value->'missing'), 0) + coalesce(jsonb_array_length(q.value->'less'), 0), 0),
             'owes', (select sum(due.amount) from public.supplier_dues due where due.tenant_id = p_tenant_id and due.supplier_id = (q.value->>'supplier_id')::uuid
                                                                             and due.kind = 'money' and due.state = 'open' and due.discounted_at is null))))$b$,
$a$             'id', q.value->>'id', 'supplier', q.value->>'supplier', 'ref', q.value->>'ref', 'state', 'ordered', 'ordered_at', q.value->>'at', 'total', (q.value->>'total')::numeric)))$a$),
  jsonb_build_array(
$b$     and (orders.o->>'ordered_at')::timestamptz > p_now - interval '30 days'
     -- Ya se anotó la transferencia, por este pedido o por lo que cotizó (20261231040000).
     and public.supplier_advance_pick_internal(p_tenant_id, (orders.o->>'supplier_id')::uuid, (orders.o->>'id')::uuid, (orders.o->>'total')::numeric,
                                               ((orders.o->>'ordered_at')::timestamptz)::date, false) is null
     and not exists ($b$,
$a$     and (orders.o->>'ordered_at')::timestamptz > p_now - interval '30 days'
     and not exists ($a$),
  jsonb_build_array(
$b$             'id', orders.o->>'id', 'supplier', orders.o->>'supplier_name', 'ref', orders.o->>'ref', 'state', orders.o->>'state',
             'ordered_at', orders.o->>'ordered_at', 'total', (orders.o->>'total')::numeric, 'supplier_id', orders.o->>'supplier_id',
             'owes', (select sum(due.amount) from public.supplier_dues due where due.tenant_id = p_tenant_id and due.supplier_id = (orders.o->>'supplier_id')::uuid
                                                                             and due.kind = 'money' and due.state = 'open' and due.discounted_at is null))))
    from orders
    join lateral ($b$,
$a$             'id', orders.o->>'id', 'supplier', orders.o->>'supplier_name', 'ref', orders.o->>'ref', 'state', orders.o->>'state',
             'ordered_at', orders.o->>'ordered_at', 'total', (orders.o->>'total')::numeric)))
    from orders
    join lateral ($a$)));
select pg_temp.patch_function('public.supplier_quotes_rows_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array(
$b$                      and proof.type in ('image', 'file') and proof.created_at > q.said_at)
             or exists (select 1 from public.supplier_advances advance
                         where advance.tenant_id = q.tenant_id and advance.quote_id = q.id and advance.voided_at is null) as paid$b$,
$a$                      and proof.type in ('image', 'file') and proof.created_at > q.said_at) as paid$a$)));
select pg_temp.patch_function('public.supplier_orders_settle_all_v1()', jsonb_build_array(
  jsonb_build_array(
$b$    perform public.supplier_orders_settle_internal(v_tenant);
    begin
      perform public.supplier_advances_settle_internal(v_tenant);
    exception when others then
      raise warning 'supplier_advances tenant=% error=%', v_tenant, sqlerrm;
    end;
$b$,
$a$    perform public.supplier_orders_settle_internal(v_tenant);
$a$)));
select pg_temp.patch_function('public.supplier_due_close_internal(uuid, uuid, uuid, text)', jsonb_build_array(
  jsonb_build_array(
$b$         and (pi.id = v_only or (v_only is null and pi.date > v_purchase.date)) and pi.status in ('confirmed', 'received', 'paid') order by pi.date desc limit 1;$b$,
$a$         and pi.date > v_purchase.date and pi.status in ('confirmed', 'received', 'paid') order by pi.date desc limit 1;$a$),
  jsonb_build_array(
$b$       and pi.status in ('confirmed', 'received', 'paid') and pi.balance > 0 and (v_only is null or pi.id = v_only)
     order by abs(pi.balance - coalesce(d.amount, 0)), pi.date limit 1$b$,
$a$       and pi.status in ('confirmed', 'received', 'paid') and pi.balance > 0
     order by abs(pi.balance - coalesce(d.amount, 0)), pi.date limit 1$a$),
  jsonb_build_array(
$b$  v_where uuid;
  v_only uuid := nullif(current_setting('app.supplier_due_purchase', true), '')::uuid;
begin$b$,
$a$  v_where uuid;
begin$a$)));
select pg_temp.patch_function('public.supplier_credit_settle_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array(
$b$           -- Lo que se descontó en una transferencia anotada es de su compra (20261231040000).
           and not public.supplier_due_reserved_internal(d.id)
           -- Lo que una persona soltó no se vuelve a juntar.$b$,
$a$           -- Lo que una persona soltó no se vuelve a juntar.$a$)));
select pg_temp.patch_function('public.supplier_dues_settle_internal(uuid, uuid)', jsonb_build_array(
  jsonb_build_array(
$b$       and d.kind = 'money' and d.state = 'open' and d.discounted_at is not null
       and not public.supplier_due_reserved_internal(d.id)
$b$,
$a$       and d.kind = 'money' and d.state = 'open' and d.discounted_at is not null
$a$),
  jsonb_build_array(
$b$     and due.kind = 'money' and due.state = 'open' and due.purchase_invoice_id is null and due.amount is not null and found.many = 1 and d.id = due.id
     and not public.supplier_due_reserved_internal(due.id);$b$,
$a$     and due.kind = 'money' and due.state = 'open' and due.purchase_invoice_id is null and due.amount is not null and found.many = 1 and d.id = due.id;$a$)));
select pg_temp.patch_function('public.cash_movements_since_internal(uuid, uuid, timestamptz, date)', jsonb_build_array(
  jsonb_build_array(
$b$              when moves.source_module in ('purchase_payments', 'supplier_advances') then 'purchase'$b$,
$a$              when moves.source_module = 'purchase_payments' then 'purchase'$a$)));
select pg_temp.patch_function('public.bank_reconciliation_candidate_identity(uuid, text, uuid)', jsonb_build_array(
  jsonb_build_array(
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
    if v_source_module = 'employee_advances'$b$,
$a$    if v_source_module = 'employee_advances'$a$)));
select pg_temp.patch_function('public.supplier_order_box_v1(uuid)', jsonb_build_array(
  jsonb_build_array(
$b$  -- Lo que se transfirió por él, anotado antes de que llegara (20261231040000).
  select jsonb_build_object('on', advance.paid_on, 'amount', advance.amount) into v_paid
    from public.supplier_advances advance
   where v_order.closed_at is null and public.supplier_transfers_on_internal(v_tenant) and advance.id = public.supplier_advance_pick_internal(
           v_tenant, v_order.supplier_id, v_order.id, v_order.total_amount, public.tenant_business_date(v_tenant, v_order.ordered_at));
  if v_paid is null then
    select jsonb_build_object('on', paid.booked_on, 'amount', paid.amount) into v_paid
      from public.supplier_order_payment_internal(v_order, null) paid;
  end if;$b$,
$a$  select jsonb_build_object('on', paid.booked_on, 'amount', paid.amount) into v_paid
    from public.supplier_order_payment_internal(v_order, null) paid;$a$)));
select pg_temp.patch_function('public.supplier_order_receive_v1(uuid, jsonb, jsonb)', jsonb_build_array(
  jsonb_build_array(
$b$      'paid_on', case when v_advance is not null then (
          select advance.paid_on from public.supplier_advances advance where advance.id = v_advance and public.supplier_advance_payment_internal(advance) is not null)
        when v_payment is not null then$b$,
$a$      'paid_on', case when v_payment is not null then$a$),
  jsonb_build_array(
$b$  if v_paid.row_id is null and v_advance is null and v_order.paid_at is not null then$b$,
$a$  if v_paid.row_id is null and v_order.paid_at is not null then$a$),
  jsonb_build_array(
$b$  -- Lo que ya se transfirió por ella la paga, y no se busca otro pago (20261231040000).
  v_advance := public.supplier_advance_take_internal(v_tenant, v_invoice.id, v_order.id, auth.uid());
  select * into v_paid from public.supplier_order_payment_internal(v_order, v_total) where v_advance is null;$b$,
$a$  select * into v_paid from public.supplier_order_payment_internal(v_order, v_total);$a$),
  jsonb_build_array(
$b$  v_no_tax boolean;
  v_advance uuid;
begin$b$,
$a$  v_no_tax boolean;
begin$a$)));
select pg_temp.patch_function('public.supplier_order_payment_internal(public.supplier_orders, numeric)', jsonb_build_array(
  jsonb_build_array(
$b$       -- La de una transferencia ya anotada es de ella.
       and not exists (
         select 1 from public.supplier_advances advance
          where advance.tenant_id = r.tenant_id and advance.supplier_id = (p_order).supplier_id and advance.voided_at is null and advance.source = 'bank'
            and advance.amount = r.amount and r.booking_date between advance.paid_on - 3 and advance.paid_on + 6
            and not exists (select 1 from public.bank_reconciliation_allocations seen
                             where seen.tenant_id = advance.tenant_id and seen.target_kind = 'journal_entry' and seen.target_id = advance.journal_entry_id))
       -- El que paga justo otro pedido abierto del mismo proveedor es de ese otro.$b$,
$a$       -- El que paga justo otro pedido abierto del mismo proveedor es de ese otro.$a$),
  jsonb_build_array(
$b$       and public.bank_counterparty_internal(r.counterparty_observed) is not null
    union
    -- También con el nombre con que salió una transferencia anotada (20261231040000).
    select public.bank_counterparty_internal(r.counterparty_observed)
      from public.supplier_advances advance
      join public.bank_reconciliation_allocations a on a.tenant_id = advance.tenant_id and a.target_kind = 'journal_entry' and a.target_id = advance.journal_entry_id
      join public.bank_statement_rows r on r.tenant_id = a.tenant_id and r.id = a.row_id
     where advance.tenant_id = (p_order).tenant_id and advance.supplier_id = (p_order).supplier_id
       and public.bank_counterparty_internal(r.counterparty_observed) is not null
  ), open_rows as ($b$,
$a$       and public.bank_counterparty_internal(r.counterparty_observed) is not null
  ), open_rows as ($a$)));
select pg_temp.patch_function('public.validate_purchase_payment_integrity()', jsonb_build_array(
  jsonb_build_array(
$b$  if NEW.invoice_id is null then
    raise exception 'El pago debe pertenecer a una factura de compra.';
  end if;
  if TG_OP = 'UPDATE' and (NEW.amount is distinct from public.clp_round(OLD.amount) or NEW.payment_method_id is distinct from OLD.payment_method_id
                           or NEW.invoice_id is distinct from OLD.invoice_id)
     and exists (select 1 from public.supplier_advances advance where advance.payment_id = OLD.id and advance.voided_at is null) then
    raise exception 'Este pago es de una transferencia ya anotada. Elimínalo para soltarla.' using errcode = 'check_violation';
  end if;$b$,
$a$  if NEW.invoice_id is null then
    raise exception 'El pago debe pertenecer a una factura de compra.';
  end if;$a$),
  jsonb_build_array(
$b$       method.is_active is true
       -- Lo que ya se transfirió (20261231040000): no es un medio que alguien elija.
       or (method.code = 'supplier_advance' and coalesce(current_setting('app.supplier_advance', true), '') <> '')
       or ($b$,
$a$       method.is_active is true
       or ($a$)));

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  added text := ', ''supplier_advances''';
begin
  if cardinality(string_to_array(source, added)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, added, '');
end
$policy$;

drop view public.supplier_money_out;
drop function public.supplier_transfer_sheet_v1(text), public.supplier_transfer_note_v1(text, text, numeric, date, text, uuid[], uuid, boolean),
  public.supplier_transfer_proof_v1(uuid, uuid), public.supplier_transfer_undo_v1(uuid), public.supplier_transfer_use_v1(uuid, uuid),
  public.supplier_advances_settle_internal(uuid, uuid), public.supplier_advance_take_internal(uuid, uuid, uuid, uuid),
  public.supplier_advance_apply_internal(uuid, uuid, uuid, boolean), public.supplier_due_reserved_internal(uuid),
  public.supplier_advance_purchase_internal(public.supplier_advances), public.supplier_advance_pick_internal(uuid, uuid, uuid, numeric, date, boolean, uuid),
  public.supplier_advance_json_internal(public.supplier_advances), public.supplier_advance_payment_internal(public.supplier_advances),
  public.supplier_bank_name_internal(uuid, uuid), public.supplier_advance_method_internal(uuid), public.supplier_transfers_on_internal(uuid);
drop table public.supplier_advances;
delete from public.company_settings where key = 'supplier_transfers_mode';
-- El medio «Transferido antes» y la cuenta 1136 se quedan si se alcanzaron a crear: pueden tener asientos deshechos.
commit;
