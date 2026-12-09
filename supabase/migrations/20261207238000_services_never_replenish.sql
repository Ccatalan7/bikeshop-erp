-- R-36 · Un servicio entra solo a la lista de compras (2026-12-07).
--
-- 20260425093000 dejaba fuera de la reposición automática los servicios y lo
-- que no lleva stock, pero nunca se desplegó: producción no tiene su sello ni
-- su cuerpo. 20261120140000 (lo que se vende a pedido) reescribió
-- `auto_add_low_stock_to_purchase_list()` desde el cuerpo vivo, sin esa
-- exclusión. Cambiar el stock de un servicio o de un producto sin stock lo
-- agrega a la lista con el primer proveedor del taller. Medido: 73 servicios
-- y 170 productos sin stock entraron así desde 2025-11, 3 y 1 desde el
-- 2026-11-20; la suite `smart_purchase_list_excludes_services` estaba roja.
--
-- Arreglo: el mismo cuerpo vivo, con la exclusión al principio. No borra
-- nada: las filas que ya están en la lista quedan como están (R-36 dice
-- cuáles y cuántas).

set lock_timeout = '5s';
set statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.auto_add_low_stock_to_purchase_list()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_supplier_id uuid;
  v_supplier_name text;
  v_rotation_kpi numeric(5,2);
  v_avg_daily_consumption numeric(10,2);
  v_days_since_last_purchase integer;
  v_suggested_qty integer;
  v_priority numeric(5,2);
  v_lead_time_days integer;
  v_estimated_stockout_date timestamp with time zone;
  v_current_stock integer;
begin
  -- Sync inventory_qty to match stock_quantity (stock_quantity is source of truth)
  if NEW.stock_quantity != NEW.inventory_qty then
    NEW.inventory_qty := NEW.stock_quantity;
  end if;
  
  v_current_stock := coalesce(NEW.stock_quantity, NEW.inventory_qty, 0);

  -- Un servicio, o algo que no lleva stock, nunca se repone. Lo decía
  -- 20260425093000, que nunca se desplegó (R-36, 2026-12-07).
  if coalesce(NEW.is_service, false)
     or coalesce(NEW.product_type, 'product') = 'service'
     or coalesce(NEW.track_stock, true) = false then
    return NEW;
  end if;
  
  -- AUTO-REMOVAL: If stock is now ABOVE minimum level, remove from pending list
  if v_current_stock > NEW.min_stock_level then
    delete from smart_purchase_list
    where product_id = NEW.id
    and status = 'pending'
    and tenant_id = NEW.tenant_id;
    
    if found then
      raise notice '🗑️ Auto-removed product % (%) from purchase list - stock restored to %', NEW.name, NEW.sku, v_current_stock;
    end if;
    
    return NEW;
  end if;
  
  -- AUTO-ADD: Trigger when stock is at or below minimum level
  if v_current_stock <= NEW.min_stock_level then
    
    -- Check if product is already in the purchase list with pending/ordered status
    if exists (
      select 1 from smart_purchase_list
      where product_id = NEW.id
      and status in ('pending', 'ordered')
      and tenant_id = NEW.tenant_id
    ) then
      -- Already in list, just update the current stock
      update smart_purchase_list
      set current_stock = v_current_stock,
          updated_at = now()
      where product_id = NEW.id
      and status in ('pending', 'ordered')
      and tenant_id = NEW.tenant_id;
      
      return NEW;
    end if;
    
    -- Lo que se vende a pedido y nunca se compró para tener no es reposición:
    -- se le pide al proveedor cuando un cliente lo paga (20261120140000).
    if public.purchase_list_on_order_only_internal_v1(NEW.tenant_id, NEW.id) then
      return NEW;
    end if;

    -- Get supplier info
    select s.id, s.name into v_supplier_id, v_supplier_name
    from suppliers s
    where s.tenant_id = NEW.tenant_id
    and s.is_active = true
    order by s.created_at asc
    limit 1;
    
    -- Calculate rotation KPI (sales per day over last 30 days)
    -- NOTE: sales_invoices stores items in JSONB 'items' column, not a separate table
    -- Use text comparison to avoid UUID casting errors with null/empty product_ids
    select 
      coalesce(sum((item->>'quantity')::numeric), 0)::numeric / 30.0
    into v_avg_daily_consumption
    from sales_invoices si,
         jsonb_array_elements(si.items) as item
    where item->>'product_id' = NEW.id::text
    and si.tenant_id = NEW.tenant_id
    and si.date >= now() - interval '30 days'
    and si.status in ('confirmed', 'paid');
    
    v_rotation_kpi := coalesce(v_avg_daily_consumption * 100, 0);
    
    -- Days since last purchase
    -- NOTE: purchase_invoices stores items in JSONB 'items' column
    -- Use text comparison to avoid UUID casting errors with null/empty product_ids
    select extract(day from now() - max(pi.date))::integer
    into v_days_since_last_purchase
    from purchase_invoices pi,
         jsonb_array_elements(pi.items) as item
    where item->>'product_id' = NEW.id::text
    and pi.tenant_id = NEW.tenant_id;
    
    v_days_since_last_purchase := coalesce(v_days_since_last_purchase, 999);
    
    -- Lead time (use 7 days default)
    v_lead_time_days := 7;
    
    -- Calculate suggested quantity
    v_suggested_qty := greatest(
      NEW.max_stock_level - v_current_stock,
      ceil(coalesce(v_avg_daily_consumption, 0.1) * v_lead_time_days * 1.5)::integer,
      1
    );
    
    -- Calculate priority (0-100 scale)
    v_priority := least(100, greatest(0,
      (case when v_current_stock = 0 then 50 else 0 end) +
      (case when v_current_stock <= NEW.min_stock_level * 0.5 then 25 else 0 end) +
      least(v_rotation_kpi, 25)
    ));
    
    -- Estimate stockout date
    if v_avg_daily_consumption > 0 then
      v_estimated_stockout_date := now() + (v_current_stock / v_avg_daily_consumption) * interval '1 day';
    end if;
    
    -- Insert into purchase list with CORRECT column name: suggested_quantity
    insert into smart_purchase_list (
      tenant_id,
      product_id,
      product_name,
      product_sku,
      supplier_id,
      supplier_name,
      suggested_quantity,  -- FIXED: was suggested_qty
      status,
      priority,
      rotation_kpi,
      days_since_last_purchase,
      current_stock,
      min_stock_level,
      avg_daily_consumption,
      lead_time_days,
      estimated_stockout_date,
      notes,
      added_date
    ) values (
      NEW.tenant_id,
      NEW.id,
      NEW.name,
      NEW.sku,
      v_supplier_id,
      v_supplier_name,
      v_suggested_qty,
      'pending',
      v_priority,
      v_rotation_kpi,
      v_days_since_last_purchase,
      v_current_stock,
      NEW.min_stock_level,
      v_avg_daily_consumption,
      v_lead_time_days,
      v_estimated_stockout_date,
      'Auto-added: stock at or below minimum level',
      now()
    );
    
    raise notice '✅ Auto-added product % (%) to purchase list with priority %', NEW.name, NEW.sku, v_priority;
  end if;
  
  return NEW;
end;
$function$;
