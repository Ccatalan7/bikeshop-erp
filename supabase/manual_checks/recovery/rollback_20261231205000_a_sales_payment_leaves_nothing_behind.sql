-- Vuelve atrás 20261231205000: el pago corregido de una venta no se puede deshacer (la base responde un error), deshacer uno
-- calzado con el banco deja su movimiento explicado por algo que ya no existe, y una venta con nota de crédito vuelve a
-- deber entera si se deshace su pago. Volver atrás una venta con un pago se niega con un error en inglés. En las compras
-- queda lo de 20261231204000, sin la guardia de la devolución del proveedor.
-- Los pagos anulados y los borradores que por eso no se borraron siguen anulados: nadie los cuenta.
-- `sales_payment_to_undo_v1` se queda: sólo lee, y sin ella la app nueva no podría deshacer ningún pago.
-- Para soltar sólo los dos pagos que no se deshacen desde la venta, sin desplegar, basta `sales_payment_undo_guard` = off.

begin;

set local lock_timeout = '3s';

drop trigger aab_sale_keeps_its_history on public.sales_invoices;
drop function public.sale_keeps_its_history();
drop trigger trg_sales_payments_z_undone on public.sales_payments;
drop function public.sales_payment_undone();
drop function public.sales_payment_undo_guard_on_internal(uuid);

create or replace function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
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

select pg_temp.patch_function('public.guard_sales_payment_correction_command()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  -- Una persona vuelve atrás una venta con un pago adentro: ya se negaba, con un error que nadie entendía.
  if OLD.deleted_at is null and NEW.deleted_at is not null and pg_trigger_depth() > 1
     and current_setting('app.sales_payment_undone', true) is distinct from OLD.id::text then
    raise exception 'Esta venta tiene un pago: primero se deshace.'
      using errcode = 'check_violation', hint = 'sales_payment_still_posted';
  end if;

  if NEW.id is distinct from OLD.id
$old$,
$new$  if NEW.id is distinct from OLD.id
$new$),
  jsonb_build_array(
$old$     -- Uno corregido que se deshace queda anulado (sales_payment_undone).
     or ((NEW.deleted_at is distinct from OLD.deleted_at or NEW.deleted_by is distinct from OLD.deleted_by)
         and current_setting('app.sales_payment_undone', true) is distinct from OLD.id::text)
$old$,
$new$     or NEW.deleted_at is distinct from OLD.deleted_at
     or NEW.deleted_by is distinct from OLD.deleted_by
$new$)));
select pg_temp.patch_function('public.agent_today_paid_internal(uuid,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$ on payment.invoice_id = job.invoice_id and payment.tenant_id = p_tenant_id and payment.deleted_at is null
$old$,
$new$ on payment.invoice_id = job.invoice_id and payment.tenant_id = p_tenant_id
$new$)));
select pg_temp.patch_function('public.normalize_sales_invoice_clp_amounts()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  NEW.balance := greatest(greatest(v_total - public.clp_round(NEW.credited_amount), 0)
    - greatest(v_paid - public.clp_round(NEW.refunded_amount), 0), 0);
$old$,
$new$  NEW.balance := greatest(v_total - v_paid, 0);
$new$)));
select pg_temp.patch_function('public.complete_invoice_payment_trace()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    select public.clp_round(coalesce(sum(note.total_amount), 0))
      into v_ledger_credited
      from public.sales_credit_notes note
     where note.sales_invoice_id = v_invoice_id
       and note.tenant_id = v_tenant_id
       and note.status = 'posted';
    select public.clp_round(coalesce(sum(refund.amount), 0))
      into v_ledger_refunded
      from public.sales_customer_refunds refund
     where refund.sales_invoice_id = v_invoice_id
       and refund.tenant_id = v_tenant_id
       and refund.status = 'posted';
    v_expected_balance := greatest(greatest(v_invoice_total - v_ledger_credited, 0)
      - greatest(v_ledger_paid - v_ledger_refunded, 0), 0);
  else
$old$,
$new$    v_expected_balance := greatest(v_invoice_total - v_ledger_paid, 0);
  else
$new$)));

create or replace function public.purchase_payment_undone()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_row_id uuid;
begin
  -- El taller entero se está borrando.
  if not exists (select 1 from public.tenants tenant where tenant.id = old.tenant_id) then
    return old;
  end if;
  if old.deleted_at is not null then
    -- Ya estaba anulado: pedirlo dos veces no hace nada. Se va sólo con su compra.
    return case when exists (select 1 from public.purchase_invoices invoice where invoice.id = old.invoice_id) then null else old end;
  end if;

  -- Antes de mirar: el piloto del banco podría estar calzándolo en este momento.
  perform public.bank_lock_internal(old.tenant_id);
  for v_row_id in
    select distinct seen.row_id from public.bank_reconciliation_allocations seen
     where seen.tenant_id = old.tenant_id and seen.target_kind = 'purchase_payment' and seen.target_id = old.id
  loop
    perform public.bank_undo_row_internal(old.tenant_id, auth.uid(), v_row_id, 'Se deshizo el pago que lo explicaba',
      'gone:purchase_payment:' || old.id || ':' || v_row_id, true);
  end loop;

  if exists (select 1 from public.purchase_payment_edit_events event
              where event.tenant_id = old.tenant_id and event.payment_id = old.id) then
    perform set_config('app.purchase_payment_undone', old.id::text, true);
    update public.purchase_payments payment
       set deleted_at = clock_timestamp(), deleted_by = auth.uid()
     where payment.id = old.id and payment.tenant_id = old.tenant_id;
    perform set_config('app.purchase_payment_undone', '', true);
    return null;
  end if;
  return old;
end;
$$;

drop function public.bank_release_payment_internal(uuid, text, uuid);

commit;
