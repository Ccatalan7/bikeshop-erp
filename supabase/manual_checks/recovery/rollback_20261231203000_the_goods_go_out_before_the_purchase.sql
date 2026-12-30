-- Vuelve atrás 20261231203000: una compra con su mercadería o una nota de crédito vigente puede volver a borrador, una
-- recepción de la que ya se vendió algo no se puede anular, y una anulada vuelve a mover el costo promedio. Las que se
-- anularon mientras tanto quedan anuladas. La app nueva sigue andando: sin estas funciones pregunta como antes.
-- Para apagar sólo la guardia y su ventana, sin desplegar, basta el ajuste `purchase_step_back_guard` = off.

begin;

set local lock_timeout = '3s';

drop trigger trg_purchase_step_back_guard on public.purchase_invoices;
drop function public.purchase_step_back_guard();
drop function public.purchase_step_back_v1(uuid, text, uuid[]);
drop function public.purchase_goods_inside_v1(uuid);
drop function public.purchase_step_back_guard_on_internal(uuid);
delete from public.company_settings where key = 'purchase_step_back_guard';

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

select pg_temp.patch_function('public.void_purchase_goods_receipt(uuid,text,text)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$    select goods.source_line_index, goods.product_id,
           goods.stock_movement_id, goods.quantity as movement_quantity
    from public.purchase_receipt_goods_internal(v_tenant_id, p_receipt_id) goods
    order by goods.product_id, goods.stock_movement_id
$old$,
$new$    select line.source_line_index, mapping.product_id,
           mapping.stock_movement_id, mapping.quantity as movement_quantity
    from public.purchase_receipt_lines line
    join public.purchase_receipt_line_movements mapping
      on mapping.receipt_line_id = line.id and mapping.tenant_id = line.tenant_id
    where line.receipt_id = p_receipt_id and line.tenant_id = v_tenant_id
    order by mapping.product_id, mapping.id
$new$),
  jsonb_build_array(
$old$    -- Sale todo lo que entró. Lo ya vendido queda debiendo, a la vista: negarse dejaba la compra trabada.
    v_before := coalesce(v_product.inventory_qty, 0);
$old$,
$new$    v_before := coalesce(v_product.inventory_qty, 0);
    if v_before < v_line.movement_quantity then
      raise exception 'Insufficient current stock to void receipt line %', v_line.source_line_index;
    end if;
$new$),
  jsonb_build_array(
$old$  return jsonb_build_object(
    'receipt_id', p_receipt_id, 'operation_id', v_operation_id, 'replayed', false,
    'below_zero', (
      select count(distinct product.id)
        from public.purchase_receipt_goods_internal(v_tenant_id, p_receipt_id) goods
        join public.products product on product.id = goods.product_id and product.tenant_id = v_tenant_id
       where product.inventory_qty < 0));
$old$,
$new$  return jsonb_build_object('receipt_id', p_receipt_id, 'operation_id', v_operation_id, 'replayed', false);
$new$)));

drop function public.purchase_receipt_goods_internal(uuid, uuid);

select pg_temp.patch_function('private.product_cost_replay_v1(uuid,uuid[])'::regprocedure, jsonb_build_array(
  jsonb_build_array(
$old$  v_stock numeric;
  -- Lo que hay en la bodega de recepciones que después se anularon, y lo demás.
  v_annulled numeric := 0;
  v_own numeric;
$old$,
$new$  v_stock numeric;
$new$),
  jsonb_build_array(
$old$    select moves.*,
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
$old$,
$new$    select moves.*,
           private.purchase_movement_unit_cost_v1(
             p_tenant_id, moves.id, moves.movement_type, moves.product_id, moves.doc_id
           ) as purchase_cost,
$new$),
  jsonb_build_array(
$old$      -- Lo de una recepción anulada pasa por la bodega como si no hubiera entrado: el promedio es el de lo demás.
      v_own := v_stock - v_annulled;
      if v_mov.annulled then
        v_avg := coalesce(v_avg, v_cost);
        v_annulled := v_annulled + v_qty;
      elsif v_avg is null or v_own <= 0 then
        v_avg := v_cost;
      else
        v_avg := (v_own * v_avg + v_qty * v_cost) / (v_own + v_qty);
      end if;
$old$,
$new$      if v_avg is null or v_stock <= 0 then
        v_avg := v_cost;
      else
        v_avg := (v_stock * v_avg + v_qty * v_cost) / (v_stock + v_qty);
      end if;
$new$),
  jsonb_build_array(
$old$    else
      if v_mov.annulled then
        v_annulled := v_annulled - v_qty;
        v_avg := coalesce(v_avg, v_mov.purchase_cost);
      end if;
      if v_avg is null then
        v_avg := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
$old$,
$new$    else
      if v_avg is null then
        v_avg := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
$new$),
  jsonb_build_array(
$old$          v_cost := (v_in_costs ->> v_mov.reversal_of_id::text)::numeric;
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
$old$,
$new$          v_cost := (v_in_costs ->> v_mov.reversal_of_id::text)::numeric;
        end if;

        if v_cost is not null then
          v_remaining_value := v_stock * v_avg - v_qty * v_cost;
          if v_stock - v_qty > 0 and v_remaining_value >= 0 then
            v_avg := v_remaining_value / (v_stock - v_qty);
            v_source := 'reversal';
          elsif v_stock - v_qty <= 0 then
$new$)));

select private.product_cost_ledger_rebuild_v1(annulled.tenant_id, annulled.product_ids, true)
  from (select movement.tenant_id, array_agg(distinct movement.product_id) as product_ids
          from public.stock_movements movement
         where movement.movement_type = 'purchase_receipt_reversal' and movement.tenant_id is not null
         group by movement.tenant_id) annulled;

commit;
