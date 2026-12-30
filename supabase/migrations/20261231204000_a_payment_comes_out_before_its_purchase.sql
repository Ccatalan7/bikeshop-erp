-- El pago de una compra sale antes que ella (R-299), y uno que se corrigió también se puede deshacer (R-298).
--
-- 1. DESHACER UN PAGO DEJA TODO EN SU LUGAR. «Deshacer pago» borra la fila, y le faltaban tres cosas:
--    * Si el pago se había corregido, su historia (`purchase_payment_edit_events`) lo sujeta y la base respondía un error.
--      Ahora queda anulado, con quién y cuándo, y su historia intacta. La base y las apps ya saltaban los anulados
--      (`deleted_at`): lo que faltaba era un camino para llegar ahí. Uno sin correcciones se borra como siempre.
--    * Si estaba calzado con el banco, su movimiento quedaba explicado por algo que ya no existe. Ahora vuelve como
--      pregunta, igual que el de un gasto (20261231192000).
--    * Si era un pago antiguo anotado dos veces, con el doble ya reversado, la base contaba los tres asientos y se negaba.
--      Ahora cuenta el vigente.
--    Lo cuida la tabla y no el comando: sirve a las tres pantallas, a las versiones instaladas y a lo que lo suelta solo.
--
-- 2. LA COMPRA VUELVE ATRÁS SIN PAGOS ADENTRO. A la guardia de 20261231203000 se le suma la plata: una compra pagada en
--    parte volvía a borrador, se borraba su asiento y el del pago seguía descontando una deuda que ya no estaba. Lo dice en
--    una línea, con `hint` `purchase_payment_still_posted`. Se apaga con el mismo ajuste.
--
-- 3. LA SALIDA. `purchase_goods_inside_v1` trae también los pagos, y `purchase_step_back_v1` deshace los que la persona vio,
--    con la mercadería y en la misma operación: todo o nada. Lo transferido antes vuelve a quedar a favor y se descuenta
--    solo al confirmarla de nuevo.
--    Sin `p_payment_ids`, que es como la llama una app anterior, se niega y lo dice.
--
-- 4. ELIMINAR UN BORRADOR QUE TUVO UN PAGO ANULADO lo deja anulado, no lo borra: se llevaría esa historia, y hoy la base
--    responde un error. Los demás se borran como siempre.
--
-- En la historia no hay ninguna compra pagada en parte ni ningún paso atrás con un pago adentro: la guardia no frena nada
-- de lo que se hace, y parte prendida como la otra.
--
-- Contrato: docs/inventory-accounting/purchase-receiving-credit-notes-standard.md y docs/architecture/bank-reconciliation-contract.md.
-- Prueba: supabase/tests/a_payment_comes_out_before_its_purchase.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231204000_a_payment_comes_out_before_its_purchase.sql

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

-- 1. Un pago deshecho.
create function public.purchase_payment_undone()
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

comment on function public.purchase_payment_undone() is
  'Al deshacer el pago de una compra: su movimiento del banco vuelve como pregunta, y si el pago se había corregido queda anulado con su historia en vez de borrarse.';

revoke all on function public.purchase_payment_undone() from public, anon, authenticated;

-- Antes que las del rastro (zy, zz, zza): si queda anulado, el rastro es el del cambio.
create trigger trg_purchase_payments_z_undone
  before delete on public.purchase_payments
  for each row execute function public.purchase_payment_undone();

select pg_temp.patch_function('public.guard_purchase_payment_correction_command()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     or NEW.deleted_at is distinct from OLD.deleted_at
     or NEW.deleted_by is distinct from OLD.deleted_by
$old$,
$new$     -- Uno corregido que se deshace queda anulado (purchase_payment_undone).
     or ((NEW.deleted_at is distinct from OLD.deleted_at or NEW.deleted_by is distinct from OLD.deleted_by)
         and current_setting('app.purchase_payment_undone', true) is distinct from OLD.id::text)
$new$)));

-- Los pagos antiguos tienen su asiento con el número de la compra. Uno anotado dos veces, con el doble ya reversado, sumaba
-- tres asientos y no se podía deshacer: se cuenta y se borra el que está vigente.
select pg_temp.patch_function('public.delete_purchase_payment_journal_entry(uuid,uuid,uuid,numeric)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     and v_invoice_number is not null
     and entry.source_reference = v_invoice_number;

  if v_id_journal_count > 1$old$,
$new$     and v_invoice_number is not null
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);

  if v_id_journal_count > 1$new$),
  jsonb_build_array(
$old$  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice_number;
$old$,
$new$  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);
$new$)));

-- 2. La guardia, con la plata.
create or replace function public.purchase_step_back_guard()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_numbers text;
  v_many boolean;
  v_count integer;
  v_paid numeric;
begin
  if not public.purchase_step_back_guard_on_internal(new.tenant_id) then
    return new;
  end if;

  select string_agg(receipt.receipt_number, ', ' order by receipt.received_at, receipt.receipt_number), count(*) > 1
    into v_numbers, v_many
    from public.purchase_receipts receipt
   where receipt.tenant_id = new.tenant_id
     and receipt.purchase_invoice_id = new.id
     and receipt.status = 'posted'
     and exists (select 1 from public.purchase_receipt_control_settings receiving
                  where receiving.tenant_id = new.tenant_id and receiving.control_mode = 'enforce');
  if v_numbers is not null then
    raise exception 'La mercadería de esta compra ya entró: primero se % (%).',
      case when v_many then 'anulan sus recepciones' else 'anula su recepción' end, v_numbers
      using errcode = 'check_violation', hint = 'purchase_receipt_still_posted';
  end if;

  select string_agg(note.credit_note_number, ', ' order by note.created_at, note.credit_note_number), count(*) > 1
    into v_numbers, v_many
    from public.purchase_credit_notes note
   where note.tenant_id = new.tenant_id
     and note.purchase_invoice_id = new.id
     and note.status = 'posted'
     and exists (select 1 from public.purchase_credit_note_control_settings crediting
                  where crediting.tenant_id = new.tenant_id and crediting.control_mode = 'enforce');
  if v_numbers is not null then
    raise exception 'Esta compra tiene % (%): primero se %.',
      case when v_many then 'notas de crédito vigentes' else 'una nota de crédito vigente' end, v_numbers,
      case when v_many then 'anulan' else 'anula' end
      using errcode = 'check_violation', hint = 'purchase_credit_note_still_posted';
  end if;

  select count(*), sum(payment.amount) into v_count, v_paid
    from public.purchase_payments payment
   where payment.tenant_id = new.tenant_id
     and payment.invoice_id = new.id
     and payment.deleted_at is null;
  if v_count > 0 then
    raise exception 'Esta compra tiene % por %: primero se %.',
      case when v_count > 1 then v_count || ' pagos' else 'un pago' end, public.agent_money_internal(v_paid),
      case when v_count > 1 then 'deshacen' else 'deshace' end
      using errcode = 'check_violation', hint = 'purchase_payment_still_posted';
  end if;
  return new;
end;
$$;

comment on function public.purchase_step_back_guard() is
  'Una compra contabilizada no pasa a borrador, enviada ni anulada con una recepción, una nota de crédito o un pago vigente: es lo último que se deshace.';

comment on function public.purchase_step_back_guard_on_internal(uuid) is
  'Si una compra vuelve atrás sólo después de su mercadería, sus notas de crédito y sus pagos. Se apaga con company_settings.purchase_step_back_guard = off (o shadow).';

-- 3. Qué hay adentro, y sacarlo.
create or replace function public.purchase_goods_inside_v1(p_purchase_invoice_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_on boolean;
begin
  perform public.require_purchases_internal();
  v_on := public.purchase_step_back_guard_on_internal(v_tenant_id);
  return (
    with inside as materialized (
      select receipt.id, receipt.receipt_number, receipt.received_at, receipt.created_at,
             (select coalesce(sum(line.accepted_quantity), 0) from public.purchase_receipt_lines line
               where line.tenant_id = v_tenant_id and line.receipt_id = receipt.id) as units
        from public.purchase_receipts receipt
       where receipt.tenant_id = v_tenant_id
         and receipt.purchase_invoice_id = p_purchase_invoice_id
         and receipt.status = 'posted'
    ), taken as (
      select goods.product_id, sum(goods.quantity) as quantity
        from inside
       cross join lateral public.purchase_receipt_goods_internal(v_tenant_id, inside.id) goods
       group by goods.product_id
    )
    select jsonb_build_object(
      'first', v_on
        and exists (select 1 from public.purchase_receipt_control_settings receiving
                     where receiving.tenant_id = v_tenant_id and receiving.control_mode = 'enforce'),
      'receipts', coalesce((select jsonb_agg(jsonb_build_object(
          'id', inside.id, 'number', inside.receipt_number, 'received_at', inside.received_at, 'units', inside.units)
          order by inside.received_at desc, inside.created_at desc, inside.id desc) from inside), '[]'::jsonb),
      'below_zero', (select count(*) from taken
                       join public.products product on product.id = taken.product_id and product.tenant_id = v_tenant_id
                      where product.inventory_qty < taken.quantity),
      'payments', coalesce((select jsonb_agg(jsonb_build_object(
          'id', payment.id, 'amount', payment.amount, 'date', payment.date, 'method', method.name,
          -- Está calzado con un movimiento del banco: al deshacerlo, ese movimiento vuelve como pregunta.
          'bank', exists (select 1 from public.bank_reconciliation_allocations seen
                           where seen.tenant_id = v_tenant_id and seen.target_kind = 'purchase_payment' and seen.target_id = payment.id),
          -- Es plata transferida antes de tener la compra: al deshacerlo queda a favor.
          'advance', exists (select 1 from public.supplier_advances advance
                              where advance.tenant_id = v_tenant_id and advance.payment_id = payment.id and advance.voided_at is null))
          order by payment.date desc, payment.created_at desc, payment.id desc)
          from public.purchase_payments payment
          left join public.payment_methods method on method.id = payment.payment_method_id and method.tenant_id = v_tenant_id
         where v_on and payment.tenant_id = v_tenant_id
           and payment.invoice_id = p_purchase_invoice_id and payment.deleted_at is null), '[]'::jsonb)));
end;
$$;

drop function public.purchase_step_back_v1(uuid, text, uuid[]);

create function public.purchase_step_back_v1(
  p_purchase_invoice_id uuid, p_to text, p_receipt_ids uuid[], p_payment_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_status text;
  v_seen uuid[];
  v_inside uuid[];
  v_paid uuid[];
  v_amount numeric;
  v_one record;
  v_before jsonb;
begin
  perform public.require_purchases_internal();
  if p_to is null or p_to not in ('draft', 'sent') then
    raise exception 'purchase_step_back_unknown_status' using errcode = '22023';
  end if;

  -- La compra primero, como quien recibe o paga: dos a la vez esperan su turno.
  select invoice.status into v_status
    from public.purchase_invoices invoice
   where invoice.id = p_purchase_invoice_id and invoice.tenant_id = v_tenant_id
     for update;
  if not found then
    raise exception 'Esta compra ya no está.' using errcode = 'P0002';
  end if;
  select coalesce(array_agg(receipt.id order by receipt.id), '{}') into v_inside
    from public.purchase_receipts receipt
   where receipt.tenant_id = v_tenant_id
     and receipt.purchase_invoice_id = p_purchase_invoice_id
     and receipt.status = 'posted'
     -- Donde no hay cómo anularlas, la guardia tampoco las mira.
     and exists (select 1 from public.purchase_receipt_control_settings receiving
                  where receiving.tenant_id = v_tenant_id and receiving.control_mode = 'enforce');
  select coalesce(array_agg(payment.id order by payment.id), '{}'), coalesce(sum(payment.amount), 0) into v_paid, v_amount
    from public.purchase_payments payment
   where payment.tenant_id = v_tenant_id
     and payment.invoice_id = p_purchase_invoice_id
     and payment.deleted_at is null;
  -- La respuesta se perdió y se pidió otra vez.
  if v_status = p_to and cardinality(v_inside) = 0 and (p_payment_ids is null or cardinality(v_paid) = 0) then
    return jsonb_build_object('status', v_status, 'receipts', 0, 'units', 0, 'below_zero', 0, 'payments', 0, 'amount', 0, 'replayed', true);
  end if;
  if v_status <> 'confirmed' then
    raise exception '%', case v_status
        when 'paid' then 'Esta compra está pagada: primero se deshace su pago.'
        else 'Esta compra cambió de estado: ábrela de nuevo para ver lo último.' end
      using errcode = 'check_violation', hint = 'purchase_step_back_status';
  end if;
  select coalesce(array_agg(distinct seen.id order by seen.id), '{}') into v_seen
    from unnest(coalesce(p_receipt_ids, '{}')) seen(id);
  if v_seen <> v_inside then
    raise exception 'Cambió lo que entró de esta compra.'
      using errcode = 'P0001', hint = 'purchase_goods_changed';
  end if;
  if p_payment_ids is not null then
    select coalesce(array_agg(distinct seen.id order by seen.id), '{}') into v_seen from unnest(p_payment_ids) seen(id);
    if v_seen <> v_paid then
      raise exception 'Cambió lo que se ha pagado de esta compra.'
        using errcode = 'P0001', hint = 'purchase_goods_changed';
    end if;
  end if;

  v_before := public.purchase_goods_inside_v1(p_purchase_invoice_id);
  -- Lo último que llegó sale primero: una entrega posterior puede haber cerrado lo que faltó en la anterior.
  for v_one in
    select receipt.id from public.purchase_receipts receipt
     where receipt.tenant_id = v_tenant_id and receipt.id = any(v_inside)
     order by receipt.received_at desc, receipt.created_at desc, receipt.id desc
  loop
    perform public.void_purchase_goods_receipt(
      v_one.id,
      case p_to when 'sent' then 'La compra vuelve a enviada' else 'La compra vuelve a borrador' end,
      'step-back:' || v_one.id::text);
  end loop;

  if p_payment_ids is not null then
    for v_one in
      select payment.id from public.purchase_payments payment
       where payment.tenant_id = v_tenant_id and payment.id = any(v_paid)
       order by payment.date desc, payment.created_at desc, payment.id desc
    loop
      -- Lo transferido antes vuelve a quedar a favor, y al confirmarla de nuevo se descuenta solo: nadie dijo que no era de ella.
      update public.supplier_advances advance
         set applied_to = array_remove(advance.applied_to, p_purchase_invoice_id), updated_at = clock_timestamp()
       where advance.tenant_id = v_tenant_id and advance.payment_id = v_one.id and advance.voided_at is null;
      delete from public.purchase_payments payment where payment.id = v_one.id and payment.tenant_id = v_tenant_id;
    end loop;
  end if;

  -- Si quedó algo adentro, la guardia lo dice aquí y no se movió nada.
  update public.purchase_invoices invoice
     set status = p_to,
         sent_date = case when p_to = 'sent' then clock_timestamp() else invoice.sent_date end,
         updated_at = clock_timestamp()
   where invoice.id = p_purchase_invoice_id and invoice.tenant_id = v_tenant_id;

  return jsonb_build_object(
    'status', p_to, 'receipts', cardinality(v_inside),
    'units', (select coalesce(sum((item.value->>'units')::numeric), 0) from jsonb_array_elements(v_before->'receipts') item),
    'below_zero', v_before->'below_zero',
    'payments', case when p_payment_ids is null then 0 else cardinality(v_paid) end,
    'amount', case when p_payment_ids is null then 0 else v_amount end,
    'replayed', false);
end;
$$;

comment on function public.purchase_goods_inside_v1(uuid) is
  'Lo que hay que sacar de una compra antes de volverla atrás: sus recepciones vigentes, lo último primero, cuántos productos quedarían bajo cero al sacarlas, si salen antes (first), y sus pagos.';
comment on function public.purchase_step_back_v1(uuid, text, uuid[], uuid[]) is
  'Anula las recepciones y deshace los pagos que la persona vio, y devuelve la compra a borrador o a enviada, todo o nada. hint purchase_goods_changed: entretanto entró o salió algo.';

revoke all on function public.purchase_step_back_v1(uuid, text, uuid[], uuid[]) from public, anon;
grant execute on function public.purchase_step_back_v1(uuid, text, uuid[], uuid[]) to authenticated;

-- 4. Eliminar un borrador que tuvo un pago anulado.
create function public.purchase_keeps_its_history()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  if old.status = 'draft'
     and exists (select 1 from public.purchase_payments payment
                  where payment.tenant_id = old.tenant_id and payment.invoice_id = old.id and payment.deleted_at is not null)
     and exists (select 1 from public.tenants tenant where tenant.id = old.tenant_id) then
    update public.purchase_invoices invoice set status = 'cancelled', updated_at = clock_timestamp()
     where invoice.id = old.id and invoice.tenant_id = old.tenant_id;
    return null;
  end if;
  return old;
end;
$$;

comment on function public.purchase_keeps_its_history() is
  'Un borrador de compra que tuvo un pago anulado no se borra: queda anulado, con esa historia.';

revoke all on function public.purchase_keeps_its_history() from public, anon, authenticated;

-- Después de aaa_guard_posted_purchase_invoice_delete, que exige un borrador sin pagos vigentes.
create trigger aab_purchase_keeps_its_history
  before delete on public.purchase_invoices
  for each row execute function public.purchase_keeps_its_history();

commit;
