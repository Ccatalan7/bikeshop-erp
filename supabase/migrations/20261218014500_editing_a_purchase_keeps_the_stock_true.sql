-- Editar una factura de compra ya recibida deshace su entrada y la vuelve a
-- hacer. Al deshacerla el stock se topaba en cero, y al rehacerla se sumaba
-- completa: si de 10 unidades ya se habían vendido 8, quedaban 10 en vez de 2.
-- Cada edición revivía lo vendido y lo que un conteo había sacado. La ficha
-- decía que había, el comprador no lo pedía, y el 2026-12-12 la regularización
-- de existencias (20261212100000) lo tomó por bueno.
--
-- El tope no protegía nada: una venta ya puede dejar la ficha bajo cero, y bajo
-- cero es la verdad cuando se vendió más de lo que entró.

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
  v_set_name text;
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

  -- DECREASE inventory (restore = undo IN movement) based on the current net ledger.
  -- Nunca se topa en cero: lo que ya se vendió quedaría debiendo, y al volver a
  -- entrar la factura esas unidades reaparecerían sin existir (20261218014500).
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

    select coalesce(product.is_set, false), product.name
      into v_is_set, v_set_name
      from public.products product
     where product.id = v_item.product_id
       and product.tenant_id = p_invoice.tenant_id;

    if coalesce(v_is_set, false) then
      for v_child in
        select component.component_product_id, component.quantity_in_set
          from public.product_set_components component
         where component.tenant_id = p_invoice.tenant_id
           and component.set_product_id = v_item.product_id
         order by component.component_position
      loop
        v_child_qty := v_quantity_int * v_child.quantity_in_set;

        update public.products
        set
          inventory_qty = inventory_qty - v_child_qty,
          stock_quantity = stock_quantity - v_child_qty
        where id = v_child.component_product_id
          and tenant_id = p_invoice.tenant_id;

        insert into public.stock_movements (
          tenant_id, product_id, quantity, movement_type, type, reference,
          notes, date, created_at, updated_at
        ) values (
          p_invoice.tenant_id, v_child.component_product_id, -v_child_qty,
          'purchase_invoice_reversal', 'OUT', v_reference,
          concat(
            'Reversión de entrada por factura de compra ',
            coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text),
            ': sale de las piezas del juego "', v_set_name, '"'
          ),
          coalesce(p_invoice.date, now()), now(), now()
        );
      end loop;
      continue;
    end if;

    update public.products
    set
      inventory_qty = inventory_qty - v_quantity_int,
      stock_quantity = stock_quantity - v_quantity_int
    where id = v_item.product_id
      and tenant_id = p_invoice.tenant_id;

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

CREATE OR REPLACE FUNCTION public.handle_purchase_invoice_deletion()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
declare
  v_item jsonb;
  v_product_id uuid;
  v_details jsonb;
  v_quantity numeric;
  v_current_stock numeric;
  v_new_stock numeric;
begin
  -- Only reverse stock if the invoice was actually received (stock was added)
  if OLD.status in ('received', 'paid') then
    
    -- 1. Disable the generic product tracking trigger to avoid "Manual Adjustment" noise
    --    We will insert our own specific adjustment record instead.
    perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

    -- 2. Loop through all items in the invoice
    for v_item in select * from jsonb_array_elements(OLD.items)
    loop
      begin
        v_product_id := (nullif(v_item->>'product_id', '')::uuid);
        v_quantity := (v_item->>'quantity')::numeric;
      exception when others then
        v_product_id := null;
      end;

      if v_product_id is not null and v_quantity > 0 then
        -- 3. Revert the stock (Subtract the quantity that was added)
        update products 
        set stock_quantity = stock_quantity - v_quantity, -- Sin tope: bajo cero dice que se vendió sin compra
            inventory_qty = inventory_qty - v_quantity,
            updated_at = now()
        where id = v_product_id
        returning stock_quantity into v_new_stock;

        -- Calculate what it was before this subtraction
        v_current_stock := v_new_stock + v_quantity;

        -- 4. Log the Reversal in Stock Adjustments
        --    Migration 2 will pick this up and sync it to stock_movements view
        insert into stock_adjustments (
          tenant_id,
          product_id,
          adjustment_type, -- New type for clarity
          quantity,        -- Negative value implies OUT
          stock_before,
          stock_after,
          reason,
          reference,
          created_by
        ) values (
          OLD.tenant_id,
          v_product_id,
          'correction',     -- Label it as a correction
          -v_quantity,      -- Negative because we are removing stock
          v_current_stock,
          v_new_stock,
          'Reversal: Purchase Invoice Deleted #' || OLD.invoice_number,
          OLD.id::text,     -- Save the ID of the deleted invoice as ref
          auth.uid()
        );
      end if;
    end loop;
  end if;

  return OLD;
end;
$function$;
