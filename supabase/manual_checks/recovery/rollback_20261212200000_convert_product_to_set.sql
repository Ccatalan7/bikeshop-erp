-- Vuelta atrás de 20261212200000_convert_product_to_set.sql.
--
-- Deja las cuatro funciones que la migración reemplazó como estaban en
-- producción antes de ella (leídas con pg_get_functiondef el 2026-12-12),
-- quita los comandos nuevos y vuelve la restricción de la tarjeta.
--
-- Antes de correrla: una conversión ya hecha deja piezas con stock y su
-- entrada valorizada desde product_set_conversion_lines. Las dos tablas no se
-- borran: se renombran (`_retired_20261212`) para no perder el rastro, y la
-- próxima reconstrucción de la tarjeta de esas piezas valoriza su entrada al
-- promedio o a su costo de partida. Las fichas convertidas siguen siendo
-- juegos: esta vuelta no deshace conversiones.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '120s';

CREATE OR REPLACE FUNCTION private.product_cost_replay_v1(p_tenant_id uuid, p_member_ids uuid[])
 RETURNS TABLE(movement_id uuid, product_id uuid, seq integer, occurred_at timestamp with time zone, movement_type text, direction text, quantity numeric, unit_cost numeric, cost_source text, average_cost_after numeric, stock_after numeric, value_after numeric, document_type text, document_id uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
declare
  v_mov record;
  v_stock numeric;
  v_avg numeric;
  v_seq integer;
  v_qty numeric;
  v_dir text;
  v_cost numeric;
  v_source text;
  v_remaining_value numeric;
  v_out_costs jsonb;
  v_in_costs jsonb;
begin
  if p_tenant_id is null or p_member_ids is null or cardinality(p_member_ids) = 0 then
    return;
  end if;

  v_stock := 0;
  v_avg := null;
  v_seq := 0;
  v_out_costs := '{}'::jsonb;
  v_in_costs := '{}'::jsonb;

  for v_mov in
    with moves as (
      select m.id, m.product_id, m.type, m.movement_type, m.quantity,
             m.date, m.created_at, m.reversal_of_id,
             coalesce(
               m.source_document_id,
               substring(m.reference from '^[a-z_]+:([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})')::uuid
             ) as doc_id,
             coalesce(
               m.source_document_type,
               nullif(substring(m.reference from '^([a-z_]+):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'), '')
             ) as doc_type
        from public.stock_movements m
       where m.tenant_id = p_tenant_id
         and m.product_id = any(p_member_ids)
         and coalesce(m.movement_type, '') <> 'product_merge_transfer'
    )
    select moves.*,
           purchase_cost.unit_cost as purchase_line_cost,
           receipt_cost.unit_cost as receipt_line_cost
      from moves
      left join lateral (
        select sum(l.net_amount) / nullif(sum(l.quantity), 0) as unit_cost
          from public.purchase_invoice_lines l
         where moves.movement_type in (
                 'purchase_invoice', 'purchase_invoice_reversal',
                 'purchase_invoice_set_component_repair'
               )
           and l.tenant_id = p_tenant_id
           and l.purchase_invoice_id = moves.doc_id
           and l.product_id = moves.product_id
           and l.quantity > 0
      ) purchase_cost on true
      left join lateral (
        select coalesce(
                 invoice_line.net_amount / nullif(invoice_line.quantity, 0),
                 receipt_line.unit_cost
               ) as unit_cost
          from public.purchase_receipt_line_movements line_movement
          join public.purchase_receipt_lines receipt_line
            on receipt_line.tenant_id = line_movement.tenant_id
           and receipt_line.id = line_movement.receipt_line_id
          left join public.purchase_invoice_lines invoice_line
            on invoice_line.tenant_id = receipt_line.tenant_id
           and invoice_line.purchase_invoice_id = receipt_line.purchase_invoice_id
           and invoice_line.source_line_index = receipt_line.source_line_index
           and invoice_line.product_id = receipt_line.product_id
           and invoice_line.quantity > 0
         where moves.movement_type = 'purchase_receipt'
           and line_movement.tenant_id = p_tenant_id
           and line_movement.stock_movement_id = moves.id
         limit 1
      ) receipt_cost on true
     order by moves.date, moves.created_at, moves.id
  loop
    v_qty := abs(coalesce(v_mov.quantity, 0));
    continue when v_qty = 0;

    v_dir := case
      when v_mov.type in ('IN', 'TRANSFER_IN') then 'in'
      when v_mov.type in ('OUT', 'TRANSFER_OUT') then 'out'
      when v_mov.quantity > 0 then 'in'
      else 'out'
    end;
    v_cost := null;
    v_source := null;

    if v_dir = 'in' then
      if v_mov.movement_type in ('purchase_invoice', 'purchase_invoice_set_component_repair')
         and v_mov.purchase_line_cost is not null then
        v_cost := v_mov.purchase_line_cost;
        v_source := 'purchase';
      elsif v_mov.movement_type = 'purchase_receipt'
         and v_mov.receipt_line_cost is not null then
        v_cost := v_mov.receipt_line_cost;
        v_source := 'purchase';
      elsif v_mov.movement_type = 'sales_invoice_reversal'
         and v_mov.doc_id is not null
         and v_out_costs ? (v_mov.doc_id::text || ':' || v_mov.product_id::text) then
        v_cost := (v_out_costs ->> (v_mov.doc_id::text || ':' || v_mov.product_id::text))::numeric;
        v_source := 'reversal';
      end if;

      if v_cost is null then
        if v_avg is not null then
          v_cost := v_avg;
          v_source := 'average';
        else
          v_cost := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
          v_source := 'opening';
        end if;
      end if;

      if v_avg is null or v_stock <= 0 then
        v_avg := v_cost;
      else
        v_avg := (v_stock * v_avg + v_qty * v_cost) / (v_stock + v_qty);
      end if;
      v_stock := v_stock + v_qty;
      v_in_costs := v_in_costs || jsonb_build_object(v_mov.id::text, v_cost);
    else
      if v_avg is null then
        v_avg := private.product_cost_opening_v1(p_tenant_id, v_mov.product_id);
        v_cost := v_avg;
        v_source := 'opening';
      else
        if v_mov.movement_type = 'purchase_invoice_reversal'
           and v_mov.purchase_line_cost is not null then
          v_cost := v_mov.purchase_line_cost;
        elsif v_mov.movement_type = 'purchase_receipt_reversal'
           and v_mov.reversal_of_id is not null
           and v_in_costs ? v_mov.reversal_of_id::text then
          v_cost := (v_in_costs ->> v_mov.reversal_of_id::text)::numeric;
        end if;

        if v_cost is not null then
          v_remaining_value := v_stock * v_avg - v_qty * v_cost;
          if v_stock - v_qty > 0 and v_remaining_value >= 0 then
            v_avg := v_remaining_value / (v_stock - v_qty);
            v_source := 'reversal';
          elsif v_stock - v_qty <= 0 then
            v_source := 'reversal';
          else
            v_cost := null;
          end if;
        end if;

        if v_cost is null then
          v_cost := v_avg;
          v_source := 'average';
        end if;
      end if;

      v_stock := v_stock - v_qty;
      if v_mov.movement_type in ('sale', 'sales_invoice', 'sales_invoice_legacy_repair')
         and v_mov.doc_id is not null then
        v_out_costs := v_out_costs || jsonb_build_object(
          v_mov.doc_id::text || ':' || v_mov.product_id::text, v_cost
        );
      end if;
    end if;

    v_seq := v_seq + 1;
    movement_id := v_mov.id;
    product_id := v_mov.product_id;
    seq := v_seq;
    occurred_at := coalesce(v_mov.date, v_mov.created_at);
    movement_type := v_mov.movement_type;
    direction := v_dir;
    quantity := v_qty;
    unit_cost := v_cost;
    cost_source := v_source;
    average_cost_after := v_avg;
    stock_after := v_stock;
    value_after := v_stock * v_avg;
    document_type := v_mov.doc_type;
    document_id := v_mov.doc_id;
    return next;
  end loop;

  return;
end;
$function$;

CREATE OR REPLACE FUNCTION private.product_merge_sweep_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_survivor_id uuid;
  v_stock integer;
  v_operation_id uuid;
  v_moved integer;
begin
  if coalesce(NEW.movement_type, '') = 'product_merge_transfer' then
    return null;
  end if;

  select p.merged_into_product_id, coalesce(p.stock_quantity, p.inventory_qty, 0)
    into v_survivor_id, v_stock
    from public.products p
   where p.id = NEW.product_id
     and p.tenant_id = NEW.tenant_id;
  if v_survivor_id is null or coalesce(v_stock, 0) = 0 then
    return null;
  end if;

  begin
    insert into public.inventory_accounting_operations (
      tenant_id, operation_key, source_channel, action, document_type,
      document_id, actor_id, executor, before_snapshot, context
    ) values (
      NEW.tenant_id, 'product_merge_sweep:' || NEW.id::text, 'database_trigger',
      'product_merge_sweep', 'product', v_survivor_id, auth.uid(),
      'product_merge_sweep_v1',
      jsonb_build_object('product_id', NEW.product_id, 'stock', v_stock),
      jsonb_build_object(
        'trigger_movement_id', NEW.id,
        'accounting_effect', 'none_transfer_at_average_cost'
      )
    ) returning id into v_operation_id;

    perform public.append_inventory_accounting_checkpoint(
      v_operation_id, 'accepted', 'completed', 'product', v_survivor_id,
      jsonb_build_object('from_product_id', NEW.product_id)
    );
    v_moved := private.product_merge_transfer_v1(
      NEW.tenant_id, NEW.product_id, v_survivor_id, v_operation_id,
      'product_merge_sweep:' || NEW.id::text, auth.uid()
    );
    perform public.complete_inventory_accounting_operation(
      v_operation_id, NEW.tenant_id,
      jsonb_build_object('quantity', v_moved, 'survivor_id', v_survivor_id)
    );
  exception when others then
    insert into public.product_merge_sweep_failures (
      tenant_id, product_id, survivor_id, movement_id, error_code, error_message
    ) values (
      NEW.tenant_id, NEW.product_id, v_survivor_id, NEW.id, sqlstate, left(sqlerrm, 500)
    );
  end;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.restore_sales_invoice_inventory(p_invoice sales_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_reference text;
  v_movement record;
  v_has_inventory_qty boolean := false;
  v_has_stock_quantity boolean := false;
  v_has_is_service boolean := false;
  v_has_track_stock boolean := false;
  v_has_updated_at boolean := false;
  v_update_assignments text := '';
  v_update_sql text;
  v_quantity_int integer;
begin
  if p_invoice.id is null then
    return;
  end if;

  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  v_reference := concat('sales_invoice:', p_invoice.id::text);

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'inventory_qty'
         )
    into v_has_inventory_qty;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'stock_quantity'
         )
    into v_has_stock_quantity;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'is_service'
         )
    into v_has_is_service;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'track_stock'
         )
    into v_has_track_stock;

  select exists (
           select 1
             from information_schema.columns
            where table_schema = 'public'
              and table_name = 'products'
              and column_name = 'updated_at'
         )
    into v_has_updated_at;

  if not v_has_inventory_qty and not v_has_stock_quantity then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    return;
  end if;

  if v_has_inventory_qty then
    v_update_assignments := v_update_assignments || 'inventory_qty = coalesce(inventory_qty, 0) + $1';
  end if;

  if v_has_stock_quantity then
    if v_update_assignments <> '' then
      v_update_assignments := v_update_assignments || ', ';
    end if;
    v_update_assignments := v_update_assignments || 'stock_quantity = coalesce(stock_quantity, 0) + $1';
  end if;

  if v_has_updated_at then
    if v_update_assignments <> '' then
      v_update_assignments := v_update_assignments || ', ';
    end if;
    v_update_assignments := v_update_assignments || 'updated_at = now()';
  end if;

  if v_update_assignments = '' then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    return;
  end if;

  v_update_sql := 'update public.products set ' || v_update_assignments || ' where id = $2';

  if v_has_is_service then
    v_update_sql := v_update_sql || ' and coalesce(is_service, false) = false';
  end if;

  if v_has_track_stock then
    v_update_sql := v_update_sql || ' and coalesce(track_stock, true) = true';
  end if;

  for v_movement in
    select product_id, abs(sum(quantity))::integer as quantity
      from public.stock_movements
     where reference = v_reference
     group by product_id
    having sum(quantity) < 0
  loop
    if v_movement.product_id is null or v_movement.quantity = 0 then
      continue;
    end if;

    v_quantity_int := abs(coalesce(v_movement.quantity::int, 0));

    if v_quantity_int = 0 then
      continue;
    end if;

    execute v_update_sql using v_quantity_int, v_movement.product_id;

    insert into public.stock_movements (
      tenant_id,
      id,
      product_id,
      warehouse_id,
      type,
      movement_type,
      quantity,
      reference,
      notes,
      date,
      created_at,
      updated_at
    ) values (
      p_invoice.tenant_id,
      gen_random_uuid(),
      v_movement.product_id,
      null,
      'IN',
      'sales_invoice_reversal',
      v_quantity_int,
      v_reference,
      concat(
        'Reversión de salida por factura ',
        coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text)
      ),
      coalesce(p_invoice.date, now()),
      now(),
      now()
    );
  end loop;

  perform set_config('app.skip_stock_adjustment_trigger', '', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.restore_purchase_invoice_inventory(p_invoice purchase_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_reference text;
  v_item record;
  v_items jsonb;
  v_resolved_product_id uuid;
  v_quantity_numeric numeric;
  v_quantity_int integer;

  -- Set variables
  v_is_set boolean;
  v_child record;
  v_child_qty integer;
begin
  if p_invoice.id is null then
    raise notice 'restore_purchase_invoice_inventory: invoice ID is null, returning';
    return;
  end if;

  -- Purchase restore is an automatic document operation, never a manual stock
  -- adjustment. Without this guard, the products trigger creates phantom
  -- "Ajuste Manual" rows alongside the real purchase reversal.
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  v_reference := format('purchase_invoice:%s', p_invoice.id);

  -- DECREASE inventory (restore = undo IN movement) based on the current net ledger
  for v_item in
    select product_id, sum(quantity)::numeric as quantity
      from public.stock_movements
     where reference = v_reference
     group by product_id
    having sum(quantity) > 0
  loop
    if v_item.product_id is null then
      continue;
    end if;

    v_quantity_numeric := coalesce(v_item.quantity, 0);
    v_quantity_int := abs(v_quantity_numeric::integer);

    if v_quantity_int = 0 then
      continue;
    end if;

    update public.products
    set
      inventory_qty = greatest(inventory_qty - v_quantity_int, 0),
      stock_quantity = greatest(stock_quantity - v_quantity_int, 0)
    where id = v_item.product_id;

    insert into public.stock_movements (
      tenant_id,
      product_id,
      quantity,
      movement_type,
      type,
      reference,
      notes,
      date,
      created_at,
      updated_at
    ) values (
      p_invoice.tenant_id,
      v_item.product_id,
      -v_quantity_int,
      'purchase_invoice_reversal',
      'OUT',
      v_reference,
      concat(
        'Reversión de entrada por factura de compra ',
        coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text)
      ),
      coalesce(p_invoice.date, now()),
      now(),
      now()
    );

  end loop;

  perform set_config('app.skip_stock_adjustment_trigger', '', true);
  raise notice 'restore_purchase_invoice_inventory: completed for invoice %', p_invoice.id;
exception
  when others then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    raise;
end;
$function$;


drop function if exists public.convert_product_to_set_v1(uuid, text, uuid, text, jsonb, timestamptz, text);
drop function if exists public.product_set_conversion_preview_v1(uuid, uuid, jsonb, text);
drop function if exists private.convert_product_to_set_internal_v1(uuid, uuid, uuid, text, uuid, text, jsonb, timestamptz, text);
drop function if exists private.product_set_conversion_preview_internal_v1(uuid, uuid, uuid, jsonb, text);
drop function if exists private.product_set_join_split_v1(uuid, uuid, numeric);
drop function if exists private.product_set_card_v1(uuid, uuid);
drop function if exists private.product_set_join_identity_v1(uuid, uuid, uuid, uuid);
drop function if exists private.product_set_pieces_receive_v1(uuid, uuid, integer, uuid, uuid, text, uuid, text);
drop function if exists private.product_set_source_release_v1(uuid, uuid, integer, integer, uuid, uuid, text, uuid, text, boolean);
drop function if exists private.product_set_conversion_blocker_v1(uuid, uuid, uuid);
drop function if exists private.product_current_average_cost_v1(uuid, uuid);
drop function if exists private.product_set_cost_split_v1(numeric, jsonb);

alter table if exists public.product_set_conversion_lines
  rename to product_set_conversion_lines_retired_20261212;
alter table if exists public.product_set_conversions
  rename to product_set_conversions_retired_20261212;

update public.product_cost_ledger set cost_source = 'average'
 where cost_source = 'conversion';
alter table public.product_cost_ledger
  drop constraint if exists product_cost_ledger_cost_source_check;
alter table public.product_cost_ledger
  add constraint product_cost_ledger_cost_source_check
  check (cost_source in ('purchase', 'reversal', 'average', 'opening'));

commit;
