-- Vuelta atrás de 20261216200000: las funciones y disparadores como estaban. La
-- tabla nunca se fue; lo que pasó mientras tanto no se anota solo.
begin;

CREATE OR REPLACE FUNCTION public.purchase_list_on_order_only_internal_v1(p_tenant_id uuid, p_product_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
           select 1
             from public.product_on_order_terms t
            where t.tenant_id = p_tenant_id
              and t.product_id = p_product_id
              and t.is_active
         )
     and not exists (
           select 1
             from public.purchase_invoices pi
            cross join lateral jsonb_array_elements(
              case when jsonb_typeof(pi.items) = 'array' then pi.items else '[]'::jsonb end
            ) item
            where pi.tenant_id = p_tenant_id
              and coalesce(pi.status, '') <> 'cancelled'
              and item->>'product_id' = p_product_id::text
              and not exists (
                select 1
                  from public.customer_quote_purchase_orders po
                 where po.tenant_id = p_tenant_id
                   and po.purchase_invoice_id = pi.id
              )
         );
$function$
;

CREATE OR REPLACE FUNCTION public.refresh_product_set_purchase_list(p_tenant_id uuid, p_set_product_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_set public.products%rowtype;
  v_current_stock integer;
  v_supplier_id uuid;
  v_supplier_name text;
  v_rotation numeric(10,4);
  v_days_since_purchase integer;
  v_suggested integer;
  v_priority numeric(5,2);
begin
  select * into v_set
  from public.products product
  where product.id = p_set_product_id
    and product.tenant_id = p_tenant_id
    and coalesce(product.is_set, false);
  if not found then return; end if;

  v_current_stock := public.get_full_sets_count(v_set.id);

  -- Remove only machine-created legacy component recommendations. Explicitly
  -- ordered/received history and manually curated rows remain untouched.
  delete from public.smart_purchase_list list
  using public.products component
  where component.tenant_id = p_tenant_id
    and component.parent_set_id = v_set.id
    and list.tenant_id = component.tenant_id
    and list.product_id = component.id
    and list.status = 'pending'
    and coalesce(list.notes, '') like 'Auto-added:%';

  if v_current_stock > coalesce(v_set.min_stock_level, 0) then
    delete from public.smart_purchase_list list
    where list.tenant_id = p_tenant_id
      and list.product_id = v_set.id
      and list.status = 'pending'
      and coalesce(list.notes, '') like 'Auto-added:%';
    return;
  end if;

  select supplier.id, supplier.name
  into v_supplier_id, v_supplier_name
  from public.suppliers supplier
  where supplier.tenant_id = p_tenant_id
    and supplier.is_active
  order by (supplier.id = v_set.supplier_id) desc, supplier.created_at
  limit 1;

  select count(*)::numeric / 30.0 into v_rotation
  from public.sales_invoices invoice
  cross join lateral jsonb_array_elements(coalesce(invoice.items, '[]'::jsonb)) item
  where invoice.tenant_id = p_tenant_id
    and invoice.date >= clock_timestamp() - interval '30 days'
    and nullif(item->>'product_id', '')::uuid = v_set.id;
  v_rotation := coalesce(v_rotation, 0);

  select extract(day from clock_timestamp() - max(invoice.date))::integer
  into v_days_since_purchase
  from public.purchase_invoices invoice
  cross join lateral jsonb_array_elements(coalesce(invoice.items, '[]'::jsonb)) item
  where invoice.tenant_id = p_tenant_id
    and nullif(item->>'product_id', '')::uuid = v_set.id;
  v_days_since_purchase := coalesce(v_days_since_purchase, 999);
  v_suggested := greatest(
    coalesce(v_set.max_stock_level, 0) - v_current_stock,
    ceil(greatest(v_rotation, 0.1) * 30)::integer,
    1
  );
  v_priority := least(100, greatest(0,
    (v_rotation * 10 * 0.6)
    + (case
        when v_current_stock = 0 then 100
        when coalesce(v_set.min_stock_level, 0) = 0 then 50
        else (1 - (v_current_stock::numeric / v_set.min_stock_level)) * 100
      end * 0.3)
    + least(v_days_since_purchase, 100) * 0.1
  ));

  update public.smart_purchase_list list
  set product_name = v_set.name,
      product_sku = v_set.sku,
      supplier_id = coalesce(v_set.supplier_id, v_supplier_id),
      supplier_name = coalesce(v_set.supplier_name, v_supplier_name),
      suggested_quantity = v_suggested,
      priority = v_priority,
      rotation_kpi = v_rotation,
      days_since_last_purchase = v_days_since_purchase,
      current_stock = v_current_stock,
      min_stock_level = coalesce(v_set.min_stock_level, 0),
      avg_daily_consumption = greatest(v_rotation, 0.1),
      lead_time_days = greatest(coalesce(v_set.lead_time_days, 0), 7),
      estimated_stockout_date = clock_timestamp()
        + (v_current_stock / greatest(v_rotation, 0.1) || ' days')::interval,
      notes = 'Auto-added: disponibilidad calculada desde componentes del set',
      updated_at = clock_timestamp()
  where list.tenant_id = p_tenant_id
    and list.product_id = v_set.id
    and list.status in ('pending', 'ordered');

  if found then return; end if;

  insert into public.smart_purchase_list (
    tenant_id, product_id, product_name, product_sku, supplier_id,
    supplier_name, suggested_quantity, status, priority, rotation_kpi,
    days_since_last_purchase, current_stock, min_stock_level,
    avg_daily_consumption, lead_time_days, estimated_stockout_date, notes,
    added_date
  ) values (
    p_tenant_id, v_set.id, v_set.name, v_set.sku,
    coalesce(v_set.supplier_id, v_supplier_id),
    coalesce(v_set.supplier_name, v_supplier_name),
    v_suggested, 'pending', v_priority, v_rotation, v_days_since_purchase,
    v_current_stock, coalesce(v_set.min_stock_level, 0),
    greatest(v_rotation, 0.1), greatest(coalesce(v_set.lead_time_days, 0), 7),
    clock_timestamp() + (v_current_stock / greatest(v_rotation, 0.1) || ' days')::interval,
    'Auto-added: disponibilidad calculada desde componentes del set',
    clock_timestamp()
  );
end;
$function$
;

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

  -- Una ficha unida a otra tampoco (20261212000000): sus pendientes salen.
  if NEW.merged_into_product_id is not null then
    delete from smart_purchase_list
    where product_id = NEW.id
    and status = 'pending'
    and tenant_id = NEW.tenant_id;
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
$function$
;

CREATE OR REPLACE FUNCTION public.auto_update_purchase_list_on_invoice_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
declare
  v_item jsonb;
  v_product_id uuid;
begin
  -- When invoice is confirmed or received, mark linked items as ordered
  if NEW.status in ('confirmed', 'received') and OLD.status not in ('confirmed', 'received') then
    -- Loop through items in the JSONB array
    for v_item in select * from jsonb_array_elements(NEW.items)
    loop
      -- FIX: Handle empty string product_id safely before casting to UUID
      begin
        v_product_id := (nullif(v_item->>'product_id', '')::uuid);
      exception when others then
        v_product_id := null;
      end;
      
      if v_product_id is not null then
        update smart_purchase_list spl
        set 
          status = 'ordered',
          linked_purchase_invoice_id = NEW.id,
          ordered_date = coalesce(ordered_date, now()),
          stock_at_order = (select stock_quantity from products where id = v_product_id),
          updated_at = now()
        where spl.product_id = v_product_id
          and spl.tenant_id = NEW.tenant_id
          and spl.status = 'pending'
          and (spl.linked_purchase_invoice_id is null or spl.linked_purchase_invoice_id = NEW.id);
      end if;
    end loop;
  end if;
  
  -- When invoice is received or paid, UPDATE status to 'received' (keep history!)
  if NEW.status in ('received', 'paid') and OLD.status not in ('received', 'paid') then
    -- Loop through items in the JSONB array
    for v_item in select * from jsonb_array_elements(NEW.items)
    loop
      -- FIX: Handle empty string product_id safely before casting to UUID
      begin
        v_product_id := (nullif(v_item->>'product_id', '')::uuid);
      exception when others then
        v_product_id := null;
      end;
      
      if v_product_id is not null then
        -- Update status to 'received' and record the date + final stock
        update smart_purchase_list
        set 
          status = 'received',
          received_date = now(),
          stock_at_receipt = (select stock_quantity from products where id = v_product_id),
          updated_at = now()
        where product_id = v_product_id
          and tenant_id = NEW.tenant_id
          and status in ('pending', 'ordered')
          and (linked_purchase_invoice_id is null or linked_purchase_invoice_id = NEW.id);
        
        raise notice '✅ Marked product % as received in purchase list (invoice % received)', v_product_id, NEW.id;
      end if;
    end loop;
  end if;
  
  return NEW;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.purchase_list_drop_on_order_only_internal_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if NEW.is_active
     and public.purchase_list_on_order_only_internal_v1(NEW.tenant_id, NEW.product_id) then
    delete from public.smart_purchase_list l
     where l.tenant_id = NEW.tenant_id
       and l.product_id = NEW.product_id
       and l.status = 'pending'
       and l.notes like 'Auto-added%'
       and l.added_by is null
       and l.actual_quantity is null
       and l.linked_purchase_invoice_id is null
       and l.linked_expense_id is null
       and l.linked_job_id is null;
  end if;
  return null;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.refresh_parent_set_after_component_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_set_id uuid;
  v_tenant_id uuid;
  v_component_id uuid;
begin
  if tg_op = 'DELETE' then
    v_tenant_id := old.tenant_id;
    v_component_id := old.id;
  else
    v_tenant_id := new.tenant_id;
    v_component_id := new.id;
  end if;
  for v_set_id in
    select component.set_product_id
    from public.product_set_components component
    where component.tenant_id = v_tenant_id
      and component.component_product_id = v_component_id
  loop
    perform public.refresh_product_set_purchase_list(v_tenant_id, v_set_id);
  end loop;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.refresh_purchase_list_after_set_map_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'DELETE' then
    perform public.refresh_product_set_purchase_list(old.tenant_id, old.set_product_id);
    return old;
  end if;
  perform public.refresh_product_set_purchase_list(new.tenant_id, new.set_product_id);
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.backfill_stock_at_receipt_for_received_items()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_item record;
  v_purchased_qty integer;
  v_invoice_item jsonb;
begin
  -- Loop through all received items that don't have stock_at_receipt yet
  for v_item in 
    select 
      spl.id,
      spl.product_id,
      spl.stock_at_order,
      spl.linked_purchase_invoice_id,
      spl.tenant_id
    from smart_purchase_list spl
    where spl.status = 'received'
      and spl.stock_at_receipt is null
      and spl.linked_purchase_invoice_id is not null
      and spl.stock_at_order is not null
  loop
    -- Get the purchased quantity from the invoice
    select 
      sum((item->>'quantity')::integer) into v_purchased_qty
    from purchase_invoices pi,
         jsonb_array_elements(pi.items) as item
    where pi.id = v_item.linked_purchase_invoice_id
      and nullif(item->>'product_id', '')::uuid = v_item.product_id;
    
    if v_purchased_qty is not null then
      -- Calculate stock_at_receipt = stock_at_order + purchased_quantity
      update smart_purchase_list
      set stock_at_receipt = v_item.stock_at_order + v_purchased_qty
      where id = v_item.id;
      
      raise notice '✅ Backfilled stock_at_receipt for product % (was %, purchased %, now %)', 
        v_item.product_id, v_item.stock_at_order, v_purchased_qty, v_item.stock_at_order + v_purchased_qty;
    end if;
  end loop;
end;
$function$
;

do $convert$
declare
  v_function regprocedure := 'private.convert_product_to_set_internal_v1(uuid,uuid,uuid,text,uuid,text,jsonb,timestamp with time zone,text)'::regprocedure;
  v_anchor text := E'    p_tenant_id, array[p_product_id] || v_piece_ids, true\n  );\n';
  v_body text := pg_get_functiondef(v_function);
begin
  if v_body like '%refresh_product_set_purchase_list%' then return; end if;
  if (length(v_body) - length(replace(v_body, v_anchor, ''))) / length(v_anchor) <> 1 then
    raise exception 'convert_product_to_set_internal_v1 no es la que se revisó';
  end if;
  execute replace(v_body, v_anchor, v_anchor || E'  perform public.refresh_product_set_purchase_list(p_tenant_id, v_set_id);\n');
end;
$convert$;

revoke all on function public.auto_add_low_stock_to_purchase_list() from public, anon, authenticated;
revoke all on function public.auto_update_purchase_list_on_invoice_status() from public, anon, authenticated;
revoke all on function public.purchase_list_drop_on_order_only_internal_v1() from public, anon, authenticated, service_role;
revoke all on function public.purchase_list_on_order_only_internal_v1(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.refresh_product_set_purchase_list(uuid, uuid) from public, anon, authenticated;
revoke all on function public.refresh_parent_set_after_component_change() from public, anon, authenticated;
revoke all on function public.refresh_purchase_list_after_set_map_change() from public, anon, authenticated;
revoke all on function public.backfill_stock_at_receipt_for_received_items() from public, anon, authenticated;
grant execute on function public.auto_add_low_stock_to_purchase_list() to service_role;
grant execute on function public.auto_update_purchase_list_on_invoice_status() to service_role;
grant execute on function public.refresh_product_set_purchase_list(uuid, uuid) to service_role;
grant execute on function public.refresh_parent_set_after_component_change() to service_role;
grant execute on function public.refresh_purchase_list_after_set_map_change() to service_role;
grant execute on function public.backfill_stock_at_receipt_for_received_items() to service_role;

drop trigger if exists trg_auto_add_low_stock on public.products;
create trigger trg_auto_add_low_stock after insert or update of stock_quantity, inventory_qty on public.products
  for each row when (not coalesce(new.is_set, false) and new.parent_set_id is null)
  execute function public.auto_add_low_stock_to_purchase_list();
drop trigger if exists trg_refresh_parent_set_purchase_list on public.products;
create trigger trg_refresh_parent_set_purchase_list after update of stock_quantity, inventory_qty on public.products
  for each row execute function public.refresh_parent_set_after_component_change();
drop trigger if exists trg_refresh_purchase_list_after_set_map_change on public.product_set_components;
create trigger trg_refresh_purchase_list_after_set_map_change after insert or delete or update on public.product_set_components
  for each row execute function public.refresh_purchase_list_after_set_map_change();
drop trigger if exists trg_update_purchase_list_on_status_change on public.purchase_invoices;
create trigger trg_update_purchase_list_on_status_change after update of status on public.purchase_invoices
  for each row when (not public.supplier_foundation_invoice_rehydrate_is_active(new.tenant_id))
  execute function public.auto_update_purchase_list_on_invoice_status();
drop trigger if exists trg_product_on_order_terms_purchase_list on public.product_on_order_terms;
create trigger trg_product_on_order_terms_purchase_list after insert or update of is_active on public.product_on_order_terms
  for each row execute function public.purchase_list_drop_on_order_only_internal_v1();

drop trigger if exists table_changes_broadcast_insert on public.smart_purchase_list;
create trigger table_changes_broadcast_insert after insert on public.smart_purchase_list
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes('product_id');
drop trigger if exists table_changes_broadcast_update on public.smart_purchase_list;
create trigger table_changes_broadcast_update after update on public.smart_purchase_list
  referencing new table as changed_rows for each statement execute function public.broadcast_table_changes('product_id');
drop trigger if exists table_changes_broadcast_delete on public.smart_purchase_list;
create trigger table_changes_broadcast_delete after delete on public.smart_purchase_list
  referencing old table as changed_rows for each statement execute function public.broadcast_table_changes('product_id');

commit;
