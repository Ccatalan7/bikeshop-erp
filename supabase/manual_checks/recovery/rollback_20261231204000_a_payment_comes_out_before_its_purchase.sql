-- Vuelve atrás 20261231204000: un pago corregido no se puede deshacer, deshacer uno calzado deja su movimiento del banco
-- explicado por nada, y una compra pagada en parte puede volver a borrador con su pago adentro. Los pagos que quedaron
-- anulados siguen anulados y las compras que por eso no se borraron siguen anuladas: nadie los cuenta. La app nueva sigue
-- andando: no recibe pagos y pregunta como antes.
-- Para apagar sólo la guardia y su ventana, sin desplegar, basta el ajuste `purchase_step_back_guard` = off.

begin;

set local lock_timeout = '3s';

drop trigger aab_purchase_keeps_its_history on public.purchase_invoices;
drop function public.purchase_keeps_its_history();
drop trigger trg_purchase_payments_z_undone on public.purchase_payments;
drop function public.purchase_payment_undone();
drop function public.purchase_step_back_v1(uuid, text, uuid[], uuid[]);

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

select pg_temp.patch_function('public.guard_purchase_payment_correction_command()'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     -- Uno corregido que se deshace queda anulado (purchase_payment_undone).
     or ((NEW.deleted_at is distinct from OLD.deleted_at or NEW.deleted_by is distinct from OLD.deleted_by)
         and current_setting('app.purchase_payment_undone', true) is distinct from OLD.id::text)
$old$,
$new$     or NEW.deleted_at is distinct from OLD.deleted_at
     or NEW.deleted_by is distinct from OLD.deleted_by
$new$)));

select pg_temp.patch_function('public.delete_purchase_payment_journal_entry(uuid,uuid,uuid,numeric)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$     and v_invoice_number is not null
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);

  if v_id_journal_count > 1$old$,
$new$     and v_invoice_number is not null
     and entry.source_reference = v_invoice_number;

  if v_id_journal_count > 1$new$),
  jsonb_build_array(
$old$  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice_number
     and entry.reversal_of_id is null
     and not exists (select 1 from public.journal_entries undone
                      where undone.tenant_id = p_tenant_id and undone.reversal_of_id = entry.id);
$old$,
$new$  delete from public.journal_entries entry
   where entry.tenant_id = p_tenant_id
     and entry.source_module = 'purchase_payments'
     and entry.source_reference = v_invoice_number;
$new$)));

create or replace function public.purchase_step_back_guard()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_numbers text;
  v_many boolean;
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
  return new;
end;
$$;

comment on function public.purchase_step_back_guard() is
  'Una compra contabilizada no pasa a borrador, enviada ni anulada con una recepción o una nota de crédito vigente: es lo último que se deshace.';
comment on function public.purchase_step_back_guard_on_internal(uuid) is
  'Si una compra vuelve atrás sólo después de su mercadería y sus notas de crédito. Se apaga con company_settings.purchase_step_back_guard = off (o shadow).';

create or replace function public.purchase_goods_inside_v1(p_purchase_invoice_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  perform public.require_purchases_internal();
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
      'first', public.purchase_step_back_guard_on_internal(v_tenant_id)
        and exists (select 1 from public.purchase_receipt_control_settings receiving
                     where receiving.tenant_id = v_tenant_id and receiving.control_mode = 'enforce'),
      'receipts', coalesce((select jsonb_agg(jsonb_build_object(
          'id', inside.id, 'number', inside.receipt_number, 'received_at', inside.received_at, 'units', inside.units)
          order by inside.received_at desc, inside.created_at desc, inside.id desc) from inside), '[]'::jsonb),
      'below_zero', (select count(*) from taken
                       join public.products product on product.id = taken.product_id and product.tenant_id = v_tenant_id
                      where product.inventory_qty < taken.quantity)));
end;
$$;

create function public.purchase_step_back_v1(p_purchase_invoice_id uuid, p_to text, p_receipt_ids uuid[])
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
  v_receipt record;
  v_before jsonb;
begin
  perform public.require_purchases_internal();
  if p_to is null or p_to not in ('draft', 'sent') then
    raise exception 'purchase_step_back_unknown_status' using errcode = '22023';
  end if;

  -- La compra primero, como quien recibe: dos a la vez esperan su turno.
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
     and receipt.status = 'posted';
  -- La respuesta se perdió y se pidió otra vez.
  if v_status = p_to and cardinality(v_inside) = 0 then
    return jsonb_build_object('status', v_status, 'receipts', 0, 'units', 0, 'below_zero', 0, 'replayed', true);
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

  v_before := public.purchase_goods_inside_v1(p_purchase_invoice_id);
  -- Lo último que llegó sale primero: una entrega posterior puede haber cerrado lo que faltó en la anterior.
  for v_receipt in
    select receipt.id from public.purchase_receipts receipt
     where receipt.tenant_id = v_tenant_id and receipt.id = any(v_inside)
     order by receipt.received_at desc, receipt.created_at desc, receipt.id desc
  loop
    perform public.void_purchase_goods_receipt(
      v_receipt.id,
      case p_to when 'sent' then 'La compra vuelve a enviada' else 'La compra vuelve a borrador' end,
      'step-back:' || v_receipt.id::text);
  end loop;

  update public.purchase_invoices invoice
     set status = p_to,
         sent_date = case when p_to = 'sent' then clock_timestamp() else invoice.sent_date end,
         updated_at = clock_timestamp()
   where invoice.id = p_purchase_invoice_id and invoice.tenant_id = v_tenant_id;

  return jsonb_build_object(
    'status', p_to, 'receipts', cardinality(v_inside),
    'units', (select coalesce(sum((item.value->>'units')::numeric), 0) from jsonb_array_elements(v_before->'receipts') item),
    'below_zero', v_before->'below_zero', 'replayed', false);
end;
$$;

comment on function public.purchase_goods_inside_v1(uuid) is
  'Las recepciones vigentes de una compra, lo último primero, cuántos productos quedarían bajo cero al sacarlas, y si salen antes de volver atrás (first).';
comment on function public.purchase_step_back_v1(uuid, text, uuid[]) is
  'Anula las recepciones que la persona vio y devuelve la compra a borrador o a enviada, todo o nada. hint purchase_goods_changed: entretanto entró o salió otra.';

revoke all on function public.purchase_step_back_v1(uuid, text, uuid[]) from public, anon;
grant execute on function public.purchase_step_back_v1(uuid, text, uuid[]) to authenticated;

commit;
