-- Cada compra reconoce su asiento, y cada pago el suyo (R-115).
--
-- El asiento de una compra se buscaba por el número de la factura dentro del taller. Dos proveedores pueden traer el mismo
-- folio, y la app lo acepta: la segunda compra quedaba sin asiento (al buscar encontraba el de la otra), y volver una a
-- borrador se llevaba el asiento de las dos y los de sus pagos. No alcanzó a pasar: al 2026-12-30 hay 97 compras confirmadas,
-- 97 asientos y ningún número repetido.
--
-- El asiento ya guarda de qué documento es (`source_document_type`, `source_document_id`). Desde aquí:
--   * la compra lo escribe al crearlo, sin adivinarlo por el número;
--   * crear, deshacer y mover de fecha lo buscan por la compra. El número sólo vale para un asiento antiguo sin documento;
--   * si se corrige el número de una compra confirmada, su asiento lo sigue. Antes quedaba con el anterior, y el cambio que
--     viniera después lo dejaba dos veces;
--   * los 73 asientos de pagos que sólo decían el número de la factura quedan con su pago. Cada uno calza con una sola
--     compra, un solo pago y el mismo monto; el que no calce así se queda como está.
--
-- Ningún asiento cambia de monto, de cuenta ni de fecha.
--
-- Se van seis funciones de 2025 que nadie llama: escribían en columnas que ya no existen o no distinguían el taller.
--
-- Prueba: supabase/tests/a_purchase_knows_its_entry.sql y purchase_journal_helpers_tenant_scope.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231410000_a_purchase_knows_its_entry.sql

begin;

set local lock_timeout = '3s';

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
    -- Aplicada dos veces, la segunda no cambia nada.
    continue when position(v_edit->>1 in v_source) > 0;
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- ───────────── Crear ─────────────

select pg_temp.patch_function('public.create_purchase_invoice_journal_entry(public.purchase_invoices)', jsonb_build_array(
  jsonb_build_array($a$
    where source_module = 'purchase_invoices'
      and source_reference = p_invoice.invoice_number
      and tenant_id = p_invoice.tenant_id
  ) into v_exists;$a$, $b$
    where source_module = 'purchase_invoices'
      and tenant_id = p_invoice.tenant_id
      and (source_document_id = p_invoice.id
           or (source_document_id is null and source_reference = p_invoice.invoice_number))
  ) into v_exists;$b$),
  jsonb_build_array($a$
    source_module,
    source_reference,
    status,
    total_debit,$a$, $b$
    source_module,
    source_reference,
    source_document_type,
    source_document_id,
    status,
    total_debit,$b$),
  jsonb_build_array($a$
    'purchase_invoices',
    p_invoice.invoice_number,
    'posted',$a$, $b$
    'purchase_invoices',
    p_invoice.invoice_number,
    'purchase_invoice',
    p_invoice.id,
    'posted',$b$)
));

-- ───────────── Deshacer ─────────────

-- El de la compra y los de sus pagos. Con documento, sólo los suyos.
create or replace function public.delete_purchase_invoice_journal_entry(p_tenant_id uuid, p_invoice_id uuid, p_invoice_number text)
returns void
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  if p_tenant_id is null or p_invoice_id is null then
    return;
  end if;

  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_invoices'
     and (entry.source_document_id = p_invoice_id
          or (entry.source_document_id is null and entry.source_reference = p_invoice_number));

  -- Un pago antiguo anotó su asiento con el número de la factura. El que lo anotó con el suyo se deshace con el pago.
  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and ((entry.source_document_id is null and entry.source_reference = p_invoice_number)
          or (entry.source_document_type = 'purchase_payment'
              and entry.source_reference is distinct from entry.source_document_id::text
              and exists (select 1 from public.purchase_payments payment
                           where payment.tenant_id = p_tenant_id and payment.id = entry.source_document_id
                             and payment.invoice_id = p_invoice_id)));
end;
$$;

comment on function public.delete_purchase_invoice_journal_entry(uuid, uuid, text) is
  'Deshace el asiento de una compra y los de sus pagos antiguos, por documento (20261231410000). El número sólo encuentra asientos sin documento.';

revoke all on function public.delete_purchase_invoice_journal_entry(uuid, uuid, text) from public, anon, authenticated;

-- ───────────── Lo que cambia en la compra ─────────────

select pg_temp.patch_function('public.handle_purchase_invoice_change()', jsonb_build_array(
  jsonb_build_array($a$deleting journal entry';
      perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.invoice_number);

    elsif v_old_status = v_new_status$a$, $b$deleting journal entry';
      perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.id, OLD.invoice_number);

    elsif v_old_status = v_new_status$b$),
  jsonb_build_array($a$recreating journal entry';
        perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.invoice_number);$a$, $b$recreating journal entry';
        perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.id, OLD.invoice_number);$b$),
  jsonb_build_array($a$deleting journal entry';
      perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.invoice_number);
    end if;

    return OLD;$a$, $b$deleting journal entry';
      perform public.delete_purchase_invoice_journal_entry(OLD.tenant_id, OLD.id, OLD.invoice_number);
    end if;

    return OLD;$b$),
  jsonb_build_array($a$
    -- Only recalculate if this is NOT a payment-only update (prevents infinite recursion)$a$, $b$
    -- El asiento sigue al número corregido de su compra. Si recién se rehízo, ya lo trae.
    if NEW.invoice_number is distinct from OLD.invoice_number then
      with moved as (
        update public.journal_entries entry
           set source_reference = NEW.invoice_number,
               description = format('Factura compra %s - %s', NEW.invoice_number, coalesce(NEW.supplier_name, 'Proveedor'))
         where entry.tenant_id = NEW.tenant_id
           and entry.source_module = 'purchase_invoices'
           and entry.source_document_id = NEW.id
           and entry.source_reference = OLD.invoice_number
        returning entry.id, entry.description
      )
      update public.journal_lines line
         set description = moved.description
        from moved
       where line.tenant_id = NEW.tenant_id and line.entry_id = moved.id;
    end if;

    -- Only recalculate if this is NOT a payment-only update (prevents infinite recursion)$b$)
));

drop function if exists public.delete_purchase_invoice_journal_entry(uuid, text);

-- ───────────── Los pagos que sólo decían el número ─────────────

-- Uno a uno: una sola compra con ese número, un solo pago por ese monto.
with loose as (
  select entry.id, entry.tenant_id, entry.source_reference, public.clp_round(entry.total_debit) as amount
    from public.journal_entries entry
   where entry.source_module = 'purchase_payments' and entry.source_document_id is null
), matched as (
  select loose.id, min(payment.id::text)::uuid as payment_id
    from loose
    join public.purchase_payments payment on payment.tenant_id = loose.tenant_id
     and public.clp_round(payment.amount) = loose.amount
    join public.purchase_invoices invoice on invoice.tenant_id = loose.tenant_id and invoice.id = payment.invoice_id
   where loose.source_reference in (invoice.invoice_number, payment.id::text)
   group by loose.id
  having count(*) = 1
)
update public.journal_entries entry
   set source_document_type = 'purchase_payment', source_document_id = matched.payment_id
  from matched
 where entry.id = matched.id;

-- El asiento vivo de un pago que lo anotó con el número de la factura: el suyo, sin los que ya se deshicieron.
create or replace function public.purchase_payment_old_entry_internal(p_tenant uuid, p_payment uuid, p_invoice_number text)
returns table (entry_id uuid, is_linked boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select entry.id, entry.source_document_id is not null
    from public.journal_entries entry
   where entry.tenant_id = p_tenant
     and entry.source_module = 'purchase_payments'
     -- El que se anotó con el pago dice su id: ése no es de los antiguos.
     and entry.source_reference is distinct from p_payment::text
     and ((entry.source_document_type = 'purchase_payment' and entry.source_document_id = p_payment)
          or (entry.source_document_id is null and entry.source_reference = p_invoice_number))
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant and undone.reversal_of_id = entry.id)
$$;

comment on function public.purchase_payment_old_entry_internal(uuid, uuid, text) is
  'El asiento vivo de un pago a proveedor que lo anotó con el número de la factura (20261231410000). is_linked: ya dice de qué pago es.';

revoke all on function public.purchase_payment_old_entry_internal(uuid, uuid, text) from public, anon, authenticated;

select pg_temp.patch_function('public.delete_purchase_payment_journal_entry(uuid,uuid,uuid,numeric)', jsonb_build_array(
  jsonb_build_array($a$
     and v_invoice_number is not null
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);$a$, $b$
     and entry.id in (select mine.entry_id from public.purchase_payment_old_entry_internal(p_tenant_id, p_payment_id, v_invoice_number) mine);$b$),
  jsonb_build_array($a$
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);$a$, $b$
     and entry.source_module = 'purchase_payments'
     and entry.id = (select mine.entry_id from public.purchase_payment_old_entry_internal(p_tenant_id, p_payment_id, v_invoice_number) mine);$b$)
));

select pg_temp.patch_function('public.handle_purchase_payment_change()', jsonb_build_array(
  jsonb_build_array($a$
         and v_invoice_number is not null
         and entry.source_reference = v_invoice_number;$a$, $b$
         and entry.id in (select mine.entry_id from public.purchase_payment_old_entry_internal(OLD.tenant_id, OLD.id, v_invoice_number) mine);$b$)
));

-- Corregir un pago antiguo: el que ya dice de qué pago es no es ambiguo aunque el folio o el monto se repitan.
select pg_temp.patch_function((select p.oid::regprocedure from pg_proc p
                                where p.pronamespace = 'public'::regnamespace and p.proname = 'correct_purchase_payment'), jsonb_build_array(
  jsonb_build_array($a$
    into v_legacy_journal_count, v_matching_legacy_count
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice.invoice_number;$a$, $b$
    into v_legacy_journal_count, v_matching_legacy_count
    from public.journal_entries entry
   where entry.tenant_id = v_tenant
     and entry.source_module = 'purchase_payments'
     and entry.id in (select mine.entry_id from public.purchase_payment_old_entry_internal(v_tenant, v_before.id, v_invoice.invoice_number) mine);$b$),
  jsonb_build_array($a$
       or v_matching_legacy_count <> 1
       or v_invoice_number_count <> 1
       or v_same_amount_payment_count <> 1 then$a$, $b$
       or v_matching_legacy_count <> 1
       or ((v_invoice_number_count <> 1 or v_same_amount_payment_count <> 1)
           and not exists (select 1 from public.purchase_payment_old_entry_internal(v_tenant, v_before.id, v_invoice.invoice_number) mine
                            where mine.is_linked)) then$b$),
  jsonb_build_array($a$
       and entry.source_module = 'purchase_payments'
       and entry.source_reference = v_invoice.invoice_number
     for update;$a$, $b$
       and entry.source_module = 'purchase_payments'
       and entry.id = (select mine.entry_id from public.purchase_payment_old_entry_internal(v_tenant, v_before.id, v_invoice.invoice_number) mine)
     for update;$b$),
  jsonb_build_array($a$
           when v_prior_is_legacy then v_invoice.invoice_number$a$, $b$
           when v_prior_is_legacy then v_prior_journal.source_reference$b$),
  jsonb_build_array($a$
       and entry.source_module = 'purchase_payments'
       and entry.source_reference = v_invoice.invoice_number
  ) then$a$, $b$
       and entry.source_module = 'purchase_payments'
       and entry.id in (select mine.entry_id from public.purchase_payment_old_entry_internal(v_tenant, v_saved.id, v_invoice.invoice_number) mine)
  ) then$b$)
));

-- ───────────── Lo que nadie llama ─────────────

drop function if exists public.create_purchase_invoice_journal_entry(uuid);
drop function if exists public.delete_purchase_invoice_journal_entry(uuid);
drop function if exists public.delete_purchase_invoice_journal_entry(text);
drop function if exists public.reverse_purchase_invoice_journal_entry(uuid);
drop function if exists public.settle_prepaid_inventory_on_order(uuid);
drop function if exists public.create_prepaid_purchase_confirmation_entry(uuid);

commit;
