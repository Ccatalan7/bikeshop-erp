-- Deshacer el pago de una venta no deja nada colgando (la vecina de R-298, en ventas).
--
-- 1. DESHACER UN PAGO DEJA TODO EN SU LUGAR, igual que en una compra (20261231204000):
--    * Si se había corregido, su historia (`sales_payment_edit_events`) lo sujetaba y la base respondía un error. Ahora
--      queda anulado, con quién y cuándo. Uno sin correcciones se borra como siempre.
--    * Si estaba calzado con el banco, su movimiento quedaba explicado por algo que ya no existe. Ahora vuelve como
--      pregunta. Un depósito de tarjetas explica varios pagos: vuelve entero, con su comisión reversada.
--    * También cuando un proceso vuelve atrás la venta y se lleva sus pagos (`handle_sales_invoice_change`). A una persona se
--      le seguía negando, con un error en inglés: ahora dice que primero se deshace el pago.
--    Lo cuida la tabla: sirve a las tres pantallas y a las versiones instaladas.
--
-- 2. DOS PAGOS NO SE SUELTAN DESDE LA VENTA, y dicen dónde se corrige. Se apagan con `sales_payment_undo_guard` = off:
--    * El de un pedido web pagado: el pedido seguiría «pagado» y la venta, debiendo. Tiene su propia devolución.
--    * El de una venta a la que ya se le devolvió plata: se habría devuelto algo que nunca entró. Vale igual en una compra
--      con una devolución del proveedor (con el ajuste de ella, `purchase_step_back_guard`).
--    En la historia no hay ninguno: no frenan nada de lo que se hace. Miran con la venta tomada: dos pagos deshechos a la
--    vez no pasan los dos por la misma devolución.
--
-- 3. ELIMINAR UN BORRADOR CON UN PAGO ANULADO ADENTRO lo deja anulado, no lo borra: se llevaría esa historia, y la base
--    respondería un error. La de un trabajo se administra desde el trabajo, como siempre.
--
-- 4. LO QUE DEBE UNA VENTA CON NOTA DE CRÉDITO. El saldo se recalculaba bien y al guardarlo se pisaba con «total menos
--    pagado», y el rastro de cada pago exigía esa misma cuenta: deshacer el pago de una venta con nota de crédito la dejaba
--    debiendo entera. Ahora las dos descuentan la nota y lo devuelto, como en las compras y como lo calcula la app.
--
-- 5. `sales_payment_to_undo_v1(venta)`: el último pago y qué pasa al deshacerlo, para preguntarlo antes. La app leía todos
--    los pagos del taller para encontrar uno.
--
-- Contrato: docs/architecture/bank-reconciliation-contract.md, «A match does not outlive what it matched».
-- Prueba: supabase/tests/a_sales_payment_leaves_nothing_behind.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231205000_a_sales_payment_leaves_nothing_behind.sql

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

-- 1. Un movimiento del banco no sobrevive al pago que lo explicaba, sea de una venta o de una compra.
create function public.bank_release_payment_internal(p_tenant_id uuid, p_kind text, p_payment_id uuid)
returns void
language plpgsql
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_row_id uuid;
begin
  -- Antes de mirar: el piloto del banco podría estar calzándolo en este momento.
  perform public.bank_lock_internal(p_tenant_id);
  for v_row_id in
    select distinct seen.row_id from public.bank_reconciliation_allocations seen
     where seen.tenant_id = p_tenant_id and seen.target_kind = p_kind and seen.target_id = p_payment_id
  loop
    perform public.bank_undo_row_internal(p_tenant_id, auth.uid(), v_row_id, 'Se deshizo el pago que lo explicaba',
      concat_ws(':', 'gone', p_kind, p_payment_id, v_row_id, txid_current()), true);
  end loop;
end;
$$;

comment on function public.bank_release_payment_internal(uuid, text, uuid) is
  'El movimiento del banco que explicaba un pago deshecho vuelve como pregunta, con todo lo que ese movimiento explicaba.';

create function public.sales_payment_undo_guard_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select not exists (select 1 from public.company_settings setting
                      where setting.tenant_id = p_tenant_id and setting.key = 'sales_payment_undo_guard'
                        and lower(btrim(setting.value)) in ('off', 'shadow'))
$$;

comment on function public.sales_payment_undo_guard_on_internal(uuid) is
  'Si el pago de un pedido web, o de una venta con plata devuelta, no se deshace desde la venta. Se apaga con company_settings.sales_payment_undo_guard = off (o shadow).';

create function public.sales_payment_undone()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_guarded boolean;
  v_order text;
  v_refunded numeric;
  v_corrected boolean;
begin
  if tg_op = 'UPDATE' then
    -- Queda anulado: por aquí mismo, o porque su venta volvió atrás.
    if old.deleted_at is null and new.deleted_at is not null then
      perform public.bank_release_payment_internal(old.tenant_id, 'sales_payment', old.id);
    end if;
    return new;
  end if;

  -- El taller entero se está borrando.
  if not exists (select 1 from public.tenants tenant where tenant.id = old.tenant_id) then
    return old;
  end if;
  -- Con su venta: si ella se va, esa historia lo impide.
  v_corrected := exists (select 1 from public.sales_payment_edit_events event
                          where event.tenant_id = old.tenant_id and event.payment_id = old.id)
             and exists (select 1 from public.sales_invoices invoice where invoice.id = old.invoice_id);
  if old.deleted_at is not null then
    -- Ya estaba anulado: pedirlo dos veces no hace nada.
    return case when v_corrected then null else old end;
  end if;

  -- Antes de mirar: dos pagos que se deshacen a la vez, o una devolución que se anota en este momento, esperan su turno.
  -- El del banco primero, como quien aprueba una transferencia web.
  perform public.bank_lock_internal(old.tenant_id);
  perform 1 from public.sales_invoices invoice where invoice.id = old.invoice_id and invoice.tenant_id = old.tenant_id for update;

  v_guarded := public.sales_payment_undo_guard_on_internal(old.tenant_id);
  select orders.order_number into v_order
    from public.online_orders orders
   where orders.tenant_id = old.tenant_id
     -- El que alguien confirmó lo sujeta el pedido: la base no lo borra ni con el ajuste apagado.
     and (orders.manual_payment_id = old.id
          or (v_guarded and not orders.is_test
              and orders.sales_invoice_id = old.invoice_id
              and lower(orders.payment_method) = 'mercadopago'
              and lower(orders.payment_status) in ('paid', 'refunded')
              and exists (select 1 from public.payment_methods method
                           where method.tenant_id = old.tenant_id and method.id = old.payment_method_id and method.code = 'mercadopago')))
   limit 1;
  if found then
    raise exception 'Este pago es del pedido web %: se corrige en el pedido.', v_order
      using errcode = 'check_violation', hint = 'sales_payment_of_online_order';
  end if;

  if v_guarded then
    select sum(refund.amount) into v_refunded
      from public.sales_customer_refunds refund
     where refund.tenant_id = old.tenant_id and refund.sales_invoice_id = old.invoice_id and refund.status = 'posted';
    if v_refunded > coalesce((select sum(other.amount) from public.sales_payments other
                               where other.tenant_id = old.tenant_id and other.invoice_id = old.invoice_id
                                 and other.deleted_at is null and other.id <> old.id), 0) then
      raise exception 'De esta venta ya se devolvieron %: primero se anula esa devolución.', public.agent_money_internal(v_refunded)
        using errcode = 'check_violation', hint = 'sales_payment_already_refunded';
    end if;
  end if;

  if v_corrected then
    perform set_config('app.sales_payment_undone', old.id::text, true);
    update public.sales_payments payment
       set deleted_at = clock_timestamp(), deleted_by = auth.uid()
     where payment.id = old.id and payment.tenant_id = old.tenant_id;
    perform set_config('app.sales_payment_undone', '', true);
    return null;
  end if;
  perform public.bank_release_payment_internal(old.tenant_id, 'sales_payment', old.id);
  return old;
end;
$$;

comment on function public.sales_payment_undone() is
  'Al deshacer el pago de una venta: su movimiento del banco vuelve como pregunta, y si el pago se había corregido queda anulado con su historia en vez de borrarse. El de un pedido web pagado, o de una venta con plata devuelta, no se suelta aquí.';

revoke all on function public.bank_release_payment_internal(uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.sales_payment_undo_guard_on_internal(uuid) from public, anon, authenticated;
revoke all on function public.sales_payment_undone() from public, anon, authenticated;

-- Antes que las del rastro (zy, zz, zza): si queda anulado, el rastro es el del cambio.
create trigger trg_sales_payments_z_undone
  before delete or update of deleted_at on public.sales_payments
  for each row execute function public.sales_payment_undone();

select pg_temp.patch_function('public.guard_sales_payment_correction_command()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  if NEW.id is distinct from OLD.id
$old$,
$new$  -- Una persona vuelve atrás una venta con un pago adentro: ya se negaba, con un error que nadie entendía.
  if OLD.deleted_at is null and NEW.deleted_at is not null and pg_trigger_depth() > 1
     and current_setting('app.sales_payment_undone', true) is distinct from OLD.id::text then
    raise exception 'Esta venta tiene un pago: primero se deshace.'
      using errcode = 'check_violation', hint = 'sales_payment_still_posted';
  end if;

  if NEW.id is distinct from OLD.id
$new$),
  jsonb_build_array(
$old$     or NEW.deleted_at is distinct from OLD.deleted_at
     or NEW.deleted_by is distinct from OLD.deleted_by
$old$,
$new$     -- Uno corregido que se deshace queda anulado (sales_payment_undone).
     or ((NEW.deleted_at is distinct from OLD.deleted_at or NEW.deleted_by is distinct from OLD.deleted_by)
         and current_setting('app.sales_payment_undone', true) is distinct from OLD.id::text)
$new$)));

-- «Pagado a las…» en «Hoy» es la hora de un pago que sigue en pie.
select pg_temp.patch_function('public.agent_today_paid_internal(uuid,jsonb)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$ on payment.invoice_id = job.invoice_id and payment.tenant_id = p_tenant_id
$old$,
$new$ on payment.invoice_id = job.invoice_id and payment.tenant_id = p_tenant_id and payment.deleted_at is null
$new$)));

-- La de una compra, con lo que ahora comparten.
create or replace function public.purchase_payment_undone()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_refunded numeric;
begin
  -- El taller entero se está borrando.
  if not exists (select 1 from public.tenants tenant where tenant.id = old.tenant_id) then
    return old;
  end if;
  if old.deleted_at is not null then
    -- Ya estaba anulado: pedirlo dos veces no hace nada. Se va sólo con su compra.
    return case when exists (select 1 from public.purchase_invoices invoice where invoice.id = old.invoice_id) then null else old end;
  end if;

  -- Antes de mirar, como en una venta.
  perform public.bank_lock_internal(old.tenant_id);
  perform 1 from public.purchase_invoices invoice where invoice.id = old.invoice_id and invoice.tenant_id = old.tenant_id for update;
  if public.purchase_step_back_guard_on_internal(old.tenant_id) then
    select sum(refund.amount) into v_refunded
      from public.purchase_supplier_refunds refund
     where refund.tenant_id = old.tenant_id and refund.purchase_invoice_id = old.invoice_id and refund.status = 'posted';
    if v_refunded > coalesce((select sum(other.amount) from public.purchase_payments other
                               where other.tenant_id = old.tenant_id and other.invoice_id = old.invoice_id
                                 and other.deleted_at is null and other.id <> old.id), 0) then
      raise exception 'De esta compra el proveedor ya devolvió %: primero se anula esa devolución.', public.agent_money_internal(v_refunded)
        using errcode = 'check_violation', hint = 'purchase_payment_already_refunded';
    end if;
  end if;

  perform public.bank_release_payment_internal(old.tenant_id, 'purchase_payment', old.id);
  if exists (select 1 from public.purchase_payment_edit_events event
              where event.tenant_id = old.tenant_id and event.payment_id = old.id)
     and exists (select 1 from public.purchase_invoices invoice where invoice.id = old.invoice_id) then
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

-- 3. Eliminar un borrador con un pago anulado adentro.
create function public.sale_keeps_its_history()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if public.sales_invoice_state_internal(old.status, old.voided_at) = 'draft'
     -- Los que le quedan a un borrador están anulados (aaa_guard_posted_sales_invoice_delete).
     and exists (select 1 from public.sales_payments payment
                  where payment.tenant_id = old.tenant_id and payment.invoice_id = old.id)
     -- La de un trabajo no se elimina aparte.
     and not exists (select 1 from public.mechanic_jobs job where job.tenant_id = old.tenant_id and job.invoice_id = old.id)
     and exists (select 1 from public.tenants tenant where tenant.id = old.tenant_id) then
    update public.sales_invoices invoice
       set status = 'cancelled', voided_at = clock_timestamp(), voided_by = auth.uid(),
           void_reason = 'Borrador eliminado: tuvo un pago que se deshizo', updated_at = clock_timestamp()
     where invoice.id = old.id and invoice.tenant_id = old.tenant_id;
    return null;
  end if;
  return old;
end;
$$;

comment on function public.sale_keeps_its_history() is
  'Un borrador de venta con un pago anulado adentro no se borra: queda anulado, con esa historia.';

revoke all on function public.sale_keeps_its_history() from public, anon, authenticated;

-- Después de aaa_guard_posted_sales_invoice_delete, que exige un borrador sin pagos vigentes.
create trigger aab_sale_keeps_its_history
  before delete on public.sales_invoices
  for each row execute function public.sale_keeps_its_history();

-- 4. Lo que debe una venta: su total sin lo acreditado, menos lo pagado que no se devolvió.
select pg_temp.patch_function('public.normalize_sales_invoice_clp_amounts()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  NEW.balance := greatest(v_total - v_paid, 0);
$old$,
$new$  NEW.balance := greatest(greatest(v_total - public.clp_round(NEW.credited_amount), 0)
    - greatest(v_paid - public.clp_round(NEW.refunded_amount), 0), 0);
$new$)));
select pg_temp.patch_function('public.complete_invoice_payment_trace()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    v_expected_balance := greatest(v_invoice_total - v_ledger_paid, 0);
  else
$old$,
$new$    select public.clp_round(coalesce(sum(note.total_amount), 0))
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
$new$)));

-- 5. Qué se va a deshacer.
create function public.sales_payment_to_undo_v1(p_invoice_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  perform public.assert_sales_payment_access(v_tenant_id);
  return (
    select jsonb_build_object(
      'id', payment.id, 'amount', payment.amount, 'date', payment.date, 'method', method.name,
      -- Está calzado con un movimiento del banco: al deshacerlo, ese movimiento vuelve como pregunta…
      'bank', exists (select 1 from public.bank_reconciliation_allocations seen
                       where seen.tenant_id = v_tenant_id and seen.target_kind = 'sales_payment' and seen.target_id = payment.id),
      -- …y con él quedan sin calzar los otros pagos del mismo depósito.
      'together', (select count(distinct other.target_id) from public.bank_reconciliation_allocations seen
                     join public.bank_reconciliation_allocations other on other.tenant_id = seen.tenant_id and other.row_id = seen.row_id
                    where seen.tenant_id = v_tenant_id and seen.target_kind = 'sales_payment' and seen.target_id = payment.id
                      and other.target_kind = 'sales_payment' and other.target_id <> payment.id))
      from public.sales_payments payment
      left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = v_tenant_id
     where payment.tenant_id = v_tenant_id and payment.invoice_id = p_invoice_id and payment.deleted_at is null
     order by payment.date desc, payment.created_at desc, payment.id desc
     limit 1);
end;
$$;

comment on function public.sales_payment_to_undo_v1(uuid) is
  'El último pago vigente de una venta y qué pasa al deshacerlo: si el banco lo explica (bank) y cuántos pagos más quedan sin calzar con él (together). Nulo si no hay ninguno.';

revoke all on function public.sales_payment_to_undo_v1(uuid) from public, anon;
grant execute on function public.sales_payment_to_undo_v1(uuid) to authenticated;

commit;
