-- Una compra cuya mercadería ya entró no vuelve atrás sin sacarla antes.
--
-- «Volver a borrador» borra el asiento de la compra; su recepción se quedaba. El stock decía que había mercadería y
-- la contabilidad ya no tenía de dónde salió, y la compra quedaba abierta para cambiarle las líneas a lo que ya
-- estaba en el estante. La base sólo lo impedía con una pagada.
--
-- 1. LA SALIDA: anular una recepción saca todo lo que entró, aunque una parte ya se haya vendido.
--    Se negaba si en la ficha quedaba menos de lo que entró, y un repuesto se vende el mismo día: a casi ninguna
--    recepción le quedaba cómo anularse. Es la regla del contrato del stock desde 20261218014500, que faltaba en
--    este camino: la resta se hace completa y, si queda bajo cero, se ve. Al recibirla de nuevo vuelve a donde
--    estaba. Sale de donde está hoy (`purchase_receipt_goods_internal`): de la ficha que quedó si se unieron, y de
--    las piezas si se convirtió en juego.
--    Lo apartado para un pedido web o un trabajo sigue protegido, y una diferencia ya resuelta o una devolución al
--    proveedor se anulan antes: ahí la base se niega.
--
-- 2. EL COSTO: una recepción anulada no mueve el costo promedio, ni al entrar ni al salir, y sale a lo que entró. Si la
--    compra era más cara que el resto y ya se había vendido algo, la salida no alcanzaba a pagarse con lo que valía la
--    bodega: se anotaba al promedio, y la bodega quedaba distinta de su cuenta sin que el cierre de la noche lo
--    resolviera. Las tarjetas que ya tienen una se rehacen aquí.
--
-- 3. LA GUARDIA: una compra contabilizada (confirmada, recibida o pagada) no pasa a borrador, enviada ni anulada con
--    una recepción o una nota de crédito vigente: es lo último que se deshace. Lo dice en una línea, con sus números y
--    `hint` `purchase_receipt_still_posted` o `purchase_credit_note_still_posted`. Es el documento confirmado, que se
--    corrige con su reverso: por eso frena. Sólo donde hay cómo anularlas (`enforce`).
--
-- 4. LA APP pregunta qué hay adentro (`purchase_goods_inside_v1`) y lo saca y vuelve atrás en una sola operación
--    (`purchase_step_back_v1`): o sale todo y la compra vuelve, o no se mueve nada. Se anula lo que la persona vio;
--    si entretanto entró otra entrega, lo dice y no toca nada.
--
-- `company_settings.purchase_step_back_guard = off` (o `shadow`) apaga la guardia y la ventana, sin publicar. Así cada
-- paso atrás queda igual en `inventory_accounting_operations`, con su estado de antes y de después: ésa es la sombra,
-- y ya estaba escrita. En los meses que hay anotados ningún paso atrás llevaba mercadería ni una nota de crédito: no
-- frena nada de lo que se hace, y por eso parte prendida.
--
-- Contrato: docs/inventory-accounting/purchase-receiving-credit-notes-standard.md y docs/architecture/stock-count-contract.md.
-- Prueba: supabase/tests/the_goods_go_out_before_the_purchase.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231203000_the_goods_go_out_before_the_purchase.sql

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

-- De dónde sale hoy lo que entró con una recepción.
create function public.purchase_receipt_goods_internal(p_tenant_id uuid, p_receipt_id uuid)
returns table (source_line_index integer, stock_movement_id uuid, product_id uuid, quantity integer)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select line.source_line_index, mapping.stock_movement_id,
         coalesce(piece.component_product_id, holder.id, mapping.product_id),
         mapping.quantity * coalesce(piece.quantity_in_set, 1)
    from public.purchase_receipt_line_movements mapping
    join public.purchase_receipt_lines line
      on line.id = mapping.receipt_line_id and line.tenant_id = mapping.tenant_id
    left join public.products entered
      on entered.id = mapping.product_id and entered.tenant_id = mapping.tenant_id
    left join public.products holder
      on holder.id = coalesce(entered.merged_into_product_id, entered.id) and holder.tenant_id = mapping.tenant_id
    left join public.product_set_components piece
      on holder.is_set and piece.tenant_id = mapping.tenant_id and piece.set_product_id = holder.id
   where mapping.tenant_id = p_tenant_id and mapping.receipt_id = p_receipt_id
$$;

revoke all on function public.purchase_receipt_goods_internal(uuid, uuid) from public, anon, authenticated;

-- 1. Anular saca todo lo que entró.
select pg_temp.patch_function('public.void_purchase_goods_receipt(uuid,text,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    select line.source_line_index, mapping.product_id,
           mapping.stock_movement_id, mapping.quantity as movement_quantity
    from public.purchase_receipt_lines line
    join public.purchase_receipt_line_movements mapping
      on mapping.receipt_line_id = line.id and mapping.tenant_id = line.tenant_id
    where line.receipt_id = p_receipt_id and line.tenant_id = v_tenant_id
    order by mapping.product_id, mapping.id
$old$,
$new$    select goods.source_line_index, goods.product_id,
           goods.stock_movement_id, goods.quantity as movement_quantity
    from public.purchase_receipt_goods_internal(v_tenant_id, p_receipt_id) goods
    order by goods.product_id, goods.stock_movement_id
$new$),
  jsonb_build_array(
$old$    v_before := coalesce(v_product.inventory_qty, 0);
    if v_before < v_line.movement_quantity then
      raise exception 'Insufficient current stock to void receipt line %', v_line.source_line_index;
    end if;
$old$,
$new$    -- Sale todo lo que entró. Lo ya vendido queda debiendo, a la vista: negarse dejaba la compra trabada.
    v_before := coalesce(v_product.inventory_qty, 0);
$new$),
  jsonb_build_array(
$old$  return jsonb_build_object('receipt_id', p_receipt_id, 'operation_id', v_operation_id, 'replayed', false);
$old$,
$new$  return jsonb_build_object(
    'receipt_id', p_receipt_id, 'operation_id', v_operation_id, 'replayed', false,
    'below_zero', (
      select count(distinct product.id)
        from public.purchase_receipt_goods_internal(v_tenant_id, p_receipt_id) goods
        join public.products product on product.id = goods.product_id and product.tenant_id = v_tenant_id
       where product.inventory_qty < 0));
$new$)));

-- 2. Una recepción anulada no mueve el costo promedio.
select pg_temp.patch_function('private.product_cost_replay_v1(uuid,uuid[])'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_stock numeric;
$old$,
$new$  v_stock numeric;
  -- Lo que hay en la bodega de recepciones que después se anularon, y lo demás.
  v_annulled numeric := 0;
  v_own numeric;
$new$),
  jsonb_build_array(
$old$    select moves.*,
           private.purchase_movement_unit_cost_v1(
             p_tenant_id, moves.id, moves.movement_type, moves.product_id, moves.doc_id
           ) as purchase_cost,
$old$,
$new$    select moves.*,
           moves.id in (
             select undone.reversal_of_id from moves undone
              where undone.movement_type = 'purchase_receipt_reversal' and undone.reversal_of_id is not null
           ) or coalesce(
             moves.movement_type = 'purchase_receipt_reversal'
             and moves.reversal_of_id in (select entered.id from moves entered), false
           ) as annulled,
           -- Lo que sale al anular una recepción sale a lo que entró, esté o no en esta tarjeta su entrada.
           private.purchase_movement_unit_cost_v1(
             p_tenant_id,
             case when moves.movement_type = 'purchase_receipt_reversal' then coalesce(moves.reversal_of_id, moves.id) else moves.id end,
             case when moves.movement_type = 'purchase_receipt_reversal' then 'purchase_receipt' else moves.movement_type end,
             moves.product_id, moves.doc_id
           ) as purchase_cost,
$new$),
  jsonb_build_array(
$old$      if v_avg is null or v_stock <= 0 then
        v_avg := v_cost;
      else
        v_avg := (v_stock * v_avg + v_qty * v_cost) / (v_stock + v_qty);
      end if;
$old$,
$new$      -- Lo de una recepción anulada pasa por la bodega como si no hubiera entrado: el promedio es el de lo demás.
      v_own := v_stock - v_annulled;
      if v_mov.annulled then
        v_avg := coalesce(v_avg, v_cost);
        v_annulled := v_annulled + v_qty;
      elsif v_avg is null or v_own <= 0 then
        v_avg := v_cost;
      else
        v_avg := (v_own * v_avg + v_qty * v_cost) / (v_own + v_qty);
      end if;
$new$),
  jsonb_build_array(
$old$    else
      if v_avg is null then
        v_avg := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
$old$,
$new$    else
      if v_mov.annulled then
        v_annulled := v_annulled - v_qty;
        v_avg := coalesce(v_avg, v_mov.purchase_cost);
      end if;
      if v_avg is null then
        v_avg := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
$new$),
  jsonb_build_array(
$old$          v_cost := (v_in_costs ->> v_mov.reversal_of_id::text)::numeric;
        end if;

        if v_cost is not null then
          v_remaining_value := v_stock * v_avg - v_qty * v_cost;
          if v_stock - v_qty > 0 and v_remaining_value >= 0 then
            v_avg := v_remaining_value / (v_stock - v_qty);
            v_source := 'reversal';
          elsif v_stock - v_qty <= 0 then
$old$,
$new$          v_cost := (v_in_costs ->> v_mov.reversal_of_id::text)::numeric;
        elsif v_mov.movement_type = 'purchase_receipt_reversal' then
          v_cost := v_mov.purchase_cost;
        end if;

        if v_cost is not null and v_mov.annulled then
          v_source := 'reversal';
        elsif v_cost is not null then
          v_own := v_stock - v_annulled;
          v_remaining_value := v_own * v_avg - v_qty * v_cost;
          if v_own - v_qty > 0 and v_remaining_value >= 0 then
            v_avg := v_remaining_value / (v_own - v_qty);
            v_source := 'reversal';
          elsif v_own - v_qty <= 0 then
$new$)));

-- Las tarjetas que tienen una, al día.
select private.product_cost_ledger_rebuild_v1(annulled.tenant_id, annulled.product_ids, true)
  from (select movement.tenant_id, array_agg(distinct movement.product_id) as product_ids
          from public.stock_movements movement
         where movement.movement_type = 'purchase_receipt_reversal' and movement.tenant_id is not null
         group by movement.tenant_id) annulled;

-- 3. La guardia.
create function public.purchase_step_back_guard_on_internal(p_tenant_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select not exists (select 1 from public.company_settings setting
                      where setting.tenant_id = p_tenant_id and setting.key = 'purchase_step_back_guard'
                        and lower(btrim(setting.value)) in ('off', 'shadow'))
$$;

comment on function public.purchase_step_back_guard_on_internal(uuid) is
  'Si una compra vuelve atrás sólo después de su mercadería y sus notas de crédito. Se apaga con company_settings.purchase_step_back_guard = off (o shadow).';

create function public.purchase_step_back_guard()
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

revoke all on function public.purchase_step_back_guard_on_internal(uuid) from public, anon, authenticated;
revoke all on function public.purchase_step_back_guard() from public, anon, authenticated;

create trigger trg_purchase_step_back_guard
  before update of status on public.purchase_invoices
  for each row
  when (old.status in ('confirmed', 'received', 'paid')
        and new.status in ('draft', 'sent', 'cancelled')
        and not public.supplier_foundation_invoice_rehydrate_is_active(new.tenant_id))
  execute function public.purchase_step_back_guard();

-- 4. Qué hay adentro, y sacarlo.
create function public.purchase_goods_inside_v1(p_purchase_invoice_id uuid)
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

revoke all on function public.purchase_goods_inside_v1(uuid) from public, anon;
revoke all on function public.purchase_step_back_v1(uuid, text, uuid[]) from public, anon;
grant execute on function public.purchase_goods_inside_v1(uuid) to authenticated;
grant execute on function public.purchase_step_back_v1(uuid, text, uuid[]) to authenticated;

commit;
