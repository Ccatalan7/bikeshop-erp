-- Hiding a product with stock asks why, and «Stock mal contado» corrects the
-- count instead of hiding it (Catálogo de la tienda, 2026-12-11). The owner
-- approved the canvas «Ocultar de la web sin perder Google» that day: a count
-- in a batch starts at 0, and «Ocultar igual» leaves Google like any hidden
-- product (410).
--
-- Of the 150 products hidden with stock on 2026-12-11, each was turned off on
-- its own, a second or more apart (62 on 21-nov between 11:46 and 15:08, 38 on
-- 5-dic in 20 minutes): the coworkers looked for each one on the shelf and,
-- not finding it, hid it. The count is the fix that keeps the page in Google.

-- 1. The count adjustment knows it came from the catalog. The live
--    definition (same as 20260710160000) with the origin «catalog_web».
CREATE OR REPLACE FUNCTION public.apply_inventory_stock_adjustment(p_product_id uuid, p_quantity integer, p_type text, p_reason_type text, p_note text DEFAULT NULL::text, p_effective_at timestamp with time zone DEFAULT now(), p_adjustment_origin text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_product public.products%rowtype;
  v_delta integer;
  v_stock_before integer;
  v_stock_after integer;
  v_reason_label text;
  v_reason text;
  v_adjustment_type text;
  v_reference text;
  v_adjustment_origin text;
  v_adjustment_origin_label text;
  v_adjustment_date timestamp with time zone := coalesce(p_effective_at, now());
  v_created_at timestamp with time zone := now();
  v_adjustment_id uuid;
  v_operation_id uuid;
  v_operation_key text;
  v_source_channel text;
  v_movement_id uuid;
  v_inventory_account_id uuid;
  v_counterpart_account_id uuid;
  v_counterpart_account_code text;
  v_counterpart_account_name text;
  v_inventory_value numeric(14,2) := 0;
  v_entry_id uuid;
  v_entry_number text;
  v_description text;
begin
  if p_type not in ('IN', 'OUT') then
    raise exception 'Invalid stock adjustment type: %', p_type
      using errcode = 'check_violation';
  end if;

  if p_quantity <= 0 then
    raise exception 'Stock adjustment quantity must be positive: %', p_quantity
      using errcode = 'check_violation';
  end if;

  if p_reason_type not in ('manual', 'count', 'loss', 'damage', 'theft', 'internal_use', 'found') then
    raise exception 'Invalid stock adjustment reason type: %', p_reason_type
      using errcode = 'check_violation';
  end if;

  if p_type = 'IN' and p_reason_type in ('loss', 'damage', 'theft', 'internal_use') then
    raise exception 'Reason % is only valid for stock decreases', p_reason_type
      using errcode = 'check_violation';
  end if;

  if p_type = 'OUT' and p_reason_type = 'found' then
    raise exception 'Reason % is only valid for stock increases', p_reason_type
      using errcode = 'check_violation';
  end if;

  v_adjustment_origin := nullif(trim(coalesce(p_adjustment_origin, '')), '');

  if v_adjustment_origin is not null
     and v_adjustment_origin not in ('product_form', 'mass_edit_panel', 'manual_service', 'catalog_web') then
    raise exception 'Invalid stock adjustment origin: %', v_adjustment_origin
      using errcode = 'check_violation';
  end if;

  select *
    into v_product
    from public.products
   where id = p_product_id
     and tenant_id = public.user_tenant_id()
   for update;

  if not found then
    raise exception 'Product % not found for current tenant', p_product_id
      using errcode = 'foreign_key_violation';
  end if;

  if coalesce(v_product.product_type, 'product') = 'service'
     or coalesce(v_product.track_stock, true) = false then
    raise exception 'Product % does not track stock', coalesce(v_product.name, p_product_id::text)
      using errcode = 'check_violation';
  end if;

  v_delta := case when p_type = 'IN' then p_quantity else -p_quantity end;
  v_stock_before := greatest(coalesce(v_product.inventory_qty, 0), coalesce(v_product.stock_quantity, 0));
  v_stock_after := v_stock_before + v_delta;

  if v_stock_after < 0 then
    raise exception 'Stock cannot go negative for product %', coalesce(v_product.name, p_product_id::text)
      using errcode = 'check_violation';
  end if;

  case p_reason_type
    when 'count' then
      v_adjustment_type := case when p_type = 'IN' then 'count_gain' else 'count_loss' end;
      v_reason_label := 'Regularización por conteo';
    when 'loss' then
      v_adjustment_type := 'loss';
      v_reason_label := 'Merma';
    when 'damage' then
      v_adjustment_type := 'damage';
      v_reason_label := 'Daño';
    when 'theft' then
      v_adjustment_type := 'theft';
      v_reason_label := 'Robo / extravío';
    when 'internal_use' then
      v_adjustment_type := 'internal_use';
      v_reason_label := 'Uso interno / taller';
    when 'found' then
      v_adjustment_type := 'found';
      v_reason_label := 'Hallazgo / recuperación';
    else
      v_adjustment_type := 'manual';
      v_reason_label := 'Ajuste Manual';
  end case;

  v_reason := case
    when nullif(trim(coalesce(p_note, '')), '') is null then v_reason_label
    else format('%s: %s', v_reason_label, trim(p_note))
  end;

  case v_adjustment_origin
    when 'product_form' then v_adjustment_origin_label := 'Formulario producto';
    when 'mass_edit_panel' then v_adjustment_origin_label := 'Edicion masiva';
    when 'manual_service' then v_adjustment_origin_label := 'Ajuste manual';
    when 'catalog_web' then v_adjustment_origin_label := 'Catálogo de la tienda';
    else v_adjustment_origin_label := null;
  end case;

  v_reference := public.get_next_document_number(v_product.tenant_id, 'stock_adjustment');
  v_inventory_value := round(abs(v_delta) * greatest(coalesce(v_product.cost, 0), 0), 2);
  v_description := case
    when v_adjustment_origin_label is null then format('%s %s - %s', v_reason_label, v_reference, v_product.name)
    else format('%s [%s] %s - %s', v_reason_label, v_adjustment_origin_label, v_reference, v_product.name)
  end;

  v_adjustment_id := gen_random_uuid();
  v_source_channel := coalesce(v_adjustment_origin, 'manual_stock_adjustment');
  v_operation_key := format(
    'stock_adjustment:%s:adjust_stock:%s',
    v_adjustment_id,
    coalesce(
      nullif(current_setting('app.inventory_idempotency_key', true), ''),
      gen_random_uuid()::text
    )
  );

  insert into public.inventory_accounting_operations (
    tenant_id,
    operation_key,
    source_channel,
    action,
    document_type,
    document_id,
    actor_id,
    executor,
    before_snapshot,
    after_snapshot,
    context
  ) values (
    v_product.tenant_id,
    v_operation_key,
    v_source_channel,
    'adjust_stock',
    'stock_adjustment',
    v_adjustment_id,
    auth.uid(),
    'database_rpc',
    jsonb_build_object(
      'product_id', v_product.id,
      'stock', v_stock_before,
      'unit_cost', coalesce(v_product.cost, 0)
    ),
    jsonb_build_object(
      'product_id', v_product.id,
      'stock', v_stock_after,
      'unit_cost', coalesce(v_product.cost, 0)
    ),
    jsonb_build_object(
      'adjustment_type', v_adjustment_type,
      'adjustment_origin', v_adjustment_origin,
      'reason', v_reason,
      'effective_at', v_adjustment_date,
      'inventory_value', v_inventory_value,
      'transaction_id', txid_current()::text
    )
  )
  returning id into v_operation_id;

  perform set_config('app.inventory_operation_id', v_operation_id::text, true);
  perform set_config('app.inventory_source_document_type', 'stock_adjustment', true);
  perform set_config('app.inventory_source_document_id', v_adjustment_id::text, true);
  perform set_config('app.inventory_source_channel', v_source_channel, true);

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'accepted',
    'started',
    'stock_adjustment',
    v_adjustment_id,
    jsonb_build_object('action', 'adjust_stock', 'source_channel', v_source_channel)
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'source_snapshotted',
    'completed',
    'stock_adjustment',
    v_adjustment_id,
    jsonb_build_object(
      'product_id', v_product.id,
      'stock_before', v_stock_before,
      'stock_after', v_stock_after,
      'reason', v_reason
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'inventory_planned',
    'completed',
    'product',
    v_product.id,
    jsonb_build_object(
      'signed_delta', v_delta,
      'stock_before', v_stock_before,
      'stock_after', v_stock_after
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'accounting_planned',
    'completed',
    'stock_adjustment',
    v_adjustment_id,
    jsonb_build_object(
      'inventory_value', v_inventory_value,
      'journal_expected', v_inventory_value > 0
    )
  );

  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  update public.products
     set inventory_qty = v_stock_after,
         stock_quantity = v_stock_after,
         updated_at = v_created_at
   where id = v_product.id
     and tenant_id = v_product.tenant_id;

  insert into public.stock_adjustments (
    id,
    tenant_id,
    product_id,
    adjustment_type,
    quantity,
    stock_before,
    stock_after,
    reason,
    reference,
    adjustment_origin,
    adjustment_date,
    created_by,
    created_at
  ) values (
    v_adjustment_id,
    v_product.tenant_id,
    v_product.id,
    v_adjustment_type,
    v_delta,
    v_stock_before,
    v_stock_after,
    v_reason,
    v_reference,
    v_adjustment_origin,
    v_adjustment_date,
    auth.uid(),
    v_created_at
  )
  returning id into v_adjustment_id;

  if v_inventory_value > 0 then
    v_inventory_account_id := public.ensure_account(
      v_product.tenant_id,
      '1105',
      'Inventario de Productos',
      'asset',
      'currentAsset',
      'Valor de productos y repuestos en stock',
      null
    );

    if p_type = 'OUT' then
      case p_reason_type
        when 'internal_use' then
          v_counterpart_account_code := '5101';
          v_counterpart_account_name := 'Consumibles de Taller';
        when 'damage' then
          v_counterpart_account_code := '6196';
          v_counterpart_account_name := 'Pérdidas por Daño de Inventario';
        when 'theft' then
          v_counterpart_account_code := '6197';
          v_counterpart_account_name := 'Pérdidas por Robo de Inventario';
        when 'loss' then
          v_counterpart_account_code := '6195';
          v_counterpart_account_name := 'Mermas de Inventario';
        else
          v_counterpart_account_code := '6198';
          v_counterpart_account_name := 'Diferencias de Inventario';
      end case;

      v_counterpart_account_id := public.ensure_account(
        v_product.tenant_id,
        v_counterpart_account_code,
        v_counterpart_account_name,
        'expense',
        'operatingExpense',
        'Ajustes negativos de inventario registrados manualmente',
        null
      );
    else
      case p_reason_type
        when 'found' then
          v_counterpart_account_code := '4202';
          v_counterpart_account_name := 'Recuperaciones de Inventario';
        else
          v_counterpart_account_code := '4203';
          v_counterpart_account_name := 'Ajustes Positivos de Inventario';
      end case;

      v_counterpart_account_id := public.ensure_account(
        v_product.tenant_id,
        v_counterpart_account_code,
        v_counterpart_account_name,
        'income',
        'nonOperatingIncome',
        'Ingresos no operacionales derivados de ajustes positivos de inventario',
        null
      );
    end if;

    v_entry_id := gen_random_uuid();
    v_entry_number := public.get_next_document_number(v_product.tenant_id, 'journal_entry');

    insert into public.journal_entries (
      id,
      tenant_id,
      entry_number,
      entry_date,
      description,
      type,
      source_module,
      source_reference,
      status,
      total_debit,
      total_credit,
      created_at,
      updated_at
    ) values (
      v_entry_id,
      v_product.tenant_id,
      v_entry_number,
      v_adjustment_date,
      v_description,
      'adjustment',
      'stock_adjustment',
      v_adjustment_id::text,
      'posted',
      v_inventory_value,
      v_inventory_value,
      v_created_at,
      v_created_at
    );

    if p_type = 'OUT' then
      insert into public.journal_lines (
        id,
        entry_id,
        account_id,
        tenant_id,
        account_code,
        account_name,
        description,
        debit_amount,
        credit_amount,
        created_at,
        updated_at
      ) values (
        gen_random_uuid(),
        v_entry_id,
        v_counterpart_account_id,
        v_product.tenant_id,
        v_counterpart_account_code,
        v_counterpart_account_name,
        v_description,
        v_inventory_value,
        0,
        v_created_at,
        v_created_at
      );

      insert into public.journal_lines (
        id,
        entry_id,
        account_id,
        tenant_id,
        account_code,
        account_name,
        description,
        debit_amount,
        credit_amount,
        created_at,
        updated_at
      ) values (
        gen_random_uuid(),
        v_entry_id,
        v_inventory_account_id,
        v_product.tenant_id,
        '1105',
        'Inventario de Productos',
        v_description,
        0,
        v_inventory_value,
        v_created_at,
        v_created_at
      );
    else
      insert into public.journal_lines (
        id,
        entry_id,
        account_id,
        tenant_id,
        account_code,
        account_name,
        description,
        debit_amount,
        credit_amount,
        created_at,
        updated_at
      ) values (
        gen_random_uuid(),
        v_entry_id,
        v_inventory_account_id,
        v_product.tenant_id,
        '1105',
        'Inventario de Productos',
        v_description,
        v_inventory_value,
        0,
        v_created_at,
        v_created_at
      );

      insert into public.journal_lines (
        id,
        entry_id,
        account_id,
        tenant_id,
        account_code,
        account_name,
        description,
        debit_amount,
        credit_amount,
        created_at,
        updated_at
      ) values (
        gen_random_uuid(),
        v_entry_id,
        v_counterpart_account_id,
        v_product.tenant_id,
        v_counterpart_account_code,
        v_counterpart_account_name,
        v_description,
        0,
        v_inventory_value,
        v_created_at,
        v_created_at
      );
    end if;
  end if;

  perform set_config('app.skip_stock_adjustment_trigger', '', true);

  select sm.id
    into v_movement_id
    from public.stock_movements sm
   where sm.tenant_id = v_product.tenant_id
     and sm.product_id = v_product.id
     and sm.created_at = v_created_at
     and sm.movement_type = v_adjustment_type
   order by sm.id desc
   limit 1;

  perform public.complete_inventory_accounting_operation(
    v_operation_id,
    v_product.tenant_id,
    jsonb_build_object(
      'adjustment_id', v_adjustment_id,
      'movement_id', v_movement_id,
      'journal_entry_id', v_entry_id
    )
  );

  perform set_config('app.inventory_operation_id', '', true);
  perform set_config('app.inventory_source_document_type', '', true);
  perform set_config('app.inventory_source_document_id', '', true);
  perform set_config('app.inventory_source_channel', '', true);

  return jsonb_build_object(
    'operation_id', v_operation_id,
    'adjustment_id', v_adjustment_id,
    'movement_id', v_movement_id,
    'reference_number', v_reference,
    'product_id', v_product.id,
    'product_name', v_product.name,
    'product_sku', v_product.sku,
    'type', p_type,
    'adjustment_type', v_adjustment_type,
    'quantity', v_delta,
    'stock_before', v_stock_before,
    'stock_after', v_stock_after,
    'reason', v_reason,
    'adjustment_origin', v_adjustment_origin,
    'adjustment_date', v_adjustment_date,
    'created_at', v_created_at,
    'journal_entry_id', v_entry_id,
    'journal_entry_number', v_entry_number,
    'inventory_value', v_inventory_value
  );
exception
  when others then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    perform set_config('app.inventory_operation_id', '', true);
    perform set_config('app.inventory_source_document_type', '', true);
    perform set_config('app.inventory_source_document_id', '', true);
    perform set_config('app.inventory_source_channel', '', true);
    raise;
end;
$function$;

-- 2. Hiding from the web keeps why. «Vender en la web» off on a product
--    with stock asks: «stock_wrong» (the shelf does not match the system)
--    or «not_for_web» (it is not sold online). The store answers 410 for
--    both; «Ocultos con stock» lists them by reason.
create or replace function public.catalog_set_web_sale_v2(
  p_tenant_id uuid,
  p_product_ids uuid[],
  p_on boolean,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_ids uuid[];
  v_changed integer := 0;
  v_reasoned integer := 0;
  v_consumables integer := 0;
  v_inactive integer := 0;
  v_untaxed integer := 0;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  perform public.catalog_assert_editor_v1(p_tenant_id);
  if p_on is null then
    raise exception 'catalog_web_sale_missing_value' using errcode = '22023';
  end if;
  if v_reason is not null and v_reason not in ('stock_wrong', 'not_for_web') then
    raise exception 'catalog_web_hidden_reason_invalid' using errcode = '22023';
  end if;

  select coalesce(array_agg(distinct requested.id), '{}'::uuid[])
    into v_ids
    from unnest(coalesce(p_product_ids, '{}'::uuid[])) as requested(id)
   where requested.id is not null;

  if p_on then
    select count(*) filter (where coalesce(p.product_type, 'product') <> 'service'
                              and p.purchase_treatment = 'workshop_consumable'),
           count(*) filter (where not coalesce(p.is_active, false)),
           count(*) filter (where coalesce(p.product_type, 'product') <> 'service'
                              and (p.tax_rate is null or p.tax_rate not in (0, 0.19, 19))
                              and coalesce(p.is_active, false)
                              and p.purchase_treatment is distinct from 'workshop_consumable')
      into v_consumables, v_inactive, v_untaxed
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.id = any(v_ids);

    update public.products p
       set is_published = true,
           show_on_website = true,
           updated_at = now()
     where p.tenant_id = p_tenant_id
       and p.id = any(v_ids)
       and coalesce(p.is_active, false)
       and not (coalesce(p.product_type, 'product') <> 'service'
                and p.purchase_treatment = 'workshop_consumable')
       and (coalesce(p.product_type, 'product') = 'service'
            or p.tax_rate in (0, 0.19, 19))
       and not (coalesce(p.is_published, false) and coalesce(p.show_on_website, false));
    get diagnostics v_changed = row_count;
  else
    update public.products p
       set is_published = false,
           show_on_website = false,
           web_hidden_reason = v_reason,
           updated_at = now()
     where p.tenant_id = p_tenant_id
       and p.id = any(v_ids)
       and (coalesce(p.is_published, false) or coalesce(p.show_on_website, false));
    get diagnostics v_changed = row_count;

    -- Already off the web: the reason given now is still worth keeping.
    if v_reason is not null then
      update public.products p
         set web_hidden_reason = v_reason
       where p.tenant_id = p_tenant_id
         and p.id = any(v_ids)
         and not coalesce(p.is_published, false)
         and not coalesce(p.show_on_website, false)
         and p.web_hidden_reason is distinct from v_reason;
      get diagnostics v_reasoned = row_count;
    end if;
  end if;

  return jsonb_build_object(
    'changed', v_changed,
    'reasoned', v_reasoned,
    'skipped_consumables', v_consumables,
    'skipped_inactive', v_inactive,
    'skipped_untaxed', v_untaxed
  );
end;
$$;

comment on function public.catalog_set_web_sale_v2(uuid, uuid[], boolean, text) is
  '«Vender en la web» on or off for a set of products; off keeps why (stock_wrong | not_for_web). One write: the hidden products and their reason (20261211233000).';

-- v1 stays for the app builds already installed: the same write, no reason.
create or replace function public.catalog_set_web_sale_v1(
  p_tenant_id uuid,
  p_product_ids uuid[],
  p_on boolean
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  return public.catalog_set_web_sale_v2(p_tenant_id, p_product_ids, p_on, null)
         - 'reasoned';
end;
$$;

-- 3. «Stock mal contado» corrects the count instead of hiding. Each line
--    carries the stock the person saw: if it moved since (a sale, a receipt,
--    another count), that line is left alone and reported, so a count is
--    never applied over a stock nobody looked at, and sending the same
--    counts twice changes nothing the second time. The adjustment is the
--    canonical one, with its journal entry, from «Catálogo de la tienda».
create or replace function public.catalog_correct_stock_v1(
  p_tenant_id uuid,
  p_counts jsonb,
  p_show boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_line record;
  v_stock integer;
  v_untracked boolean;
  v_delta integer;
  v_adjusted integer := 0;
  v_unchanged integer := 0;
  v_units_out integer := 0;
  v_units_in integer := 0;
  v_counted uuid[] := '{}'::uuid[];
  v_moved uuid[] := '{}'::uuid[];
  v_not_counted uuid[] := '{}'::uuid[];
  v_show jsonb;
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);
  if coalesce(p_show, false) then
    perform public.catalog_assert_editor_v1(p_tenant_id);
  end if;
  if jsonb_typeof(p_counts) is distinct from 'array'
     or jsonb_array_length(p_counts) = 0 then
    raise exception 'catalog_count_missing' using errcode = '22023';
  end if;
  if jsonb_array_length(p_counts) > 500 then
    raise exception 'catalog_count_too_many' using errcode = '22023';
  end if;

  for v_line in
    select (entry ->> 'product_id')::uuid as product_id,
           (entry ->> 'seen')::integer as seen,
           (entry ->> 'count')::integer as counted
      from jsonb_array_elements(p_counts) as entry
     order by 1
  loop
    if v_line.product_id is null or v_line.seen is null
       or v_line.counted is null or v_line.counted < 0 then
      raise exception 'catalog_count_invalid' using errcode = '22023';
    end if;

    select greatest(coalesce(p.inventory_qty, 0), coalesce(p.stock_quantity, 0)),
           coalesce(p.product_type, 'product') = 'service'
             or not coalesce(p.track_stock, true)
             or coalesce(p.purchase_treatment, 'inventory') = 'workshop_consumable'
      into v_stock, v_untracked
      from public.products p
     where p.tenant_id = p_tenant_id
       and p.id = v_line.product_id
       for update;
    if not found then
      raise exception 'catalog_product_not_found' using errcode = 'P0002';
    end if;

    if v_untracked then
      v_not_counted := v_not_counted || v_line.product_id;
      continue;
    end if;
    if v_stock <> v_line.seen then
      v_moved := v_moved || v_line.product_id;
      continue;
    end if;

    v_counted := v_counted || v_line.product_id;
    v_delta := v_line.counted - v_stock;
    if v_delta = 0 then
      v_unchanged := v_unchanged + 1;
      continue;
    end if;

    perform public.apply_inventory_stock_adjustment(
      v_line.product_id,
      abs(v_delta),
      case when v_delta > 0 then 'IN' else 'OUT' end,
      'count',
      null,
      now(),
      'catalog_web'
    );
    v_adjusted := v_adjusted + 1;
    if v_delta > 0 then
      v_units_in := v_units_in + v_delta;
    else
      v_units_out := v_units_out - v_delta;
    end if;
  end loop;

  if coalesce(p_show, false) and cardinality(v_counted) > 0 then
    v_show := public.catalog_set_web_sale_v2(p_tenant_id, v_counted, true, null);
  end if;

  return jsonb_build_object(
    'adjusted', v_adjusted,
    'unchanged', v_unchanged,
    'units_out', v_units_out,
    'units_in', v_units_in,
    'moved', to_jsonb(v_moved),
    'not_counted', to_jsonb(v_not_counted),
    'shown', coalesce((v_show ->> 'changed')::integer, 0),
    'show_skipped_consumables', coalesce((v_show ->> 'skipped_consumables')::integer, 0),
    'show_skipped_inactive', coalesce((v_show ->> 'skipped_inactive')::integer, 0),
    'show_skipped_untaxed', coalesce((v_show ->> 'skipped_untaxed')::integer, 0)
  );
end;
$$;

comment on function public.catalog_correct_stock_v1(uuid, jsonb, boolean) is
  'Counts from «Catálogo de la tienda»: [{product_id, seen, count}]. Applies the count adjustment (apply_inventory_stock_adjustment, reason count, origin catalog_web) only where the stock is still the one seen; p_show turns «Vender en la web» on for the counted ones (20261211233000).';

-- 4. What «Ocultos con stock» shows next to the catalog row: since when it
--    is off the web (the exact moment from 2026-12-11 on, before that its
--    last change), why, how often Google showed its page in 21 days, and
--    its last sale.
create or replace function public.catalog_hidden_details_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_rows jsonb;
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);

  with hidden as (
    select p.id,
           lower(btrim(p.sku)) as sku_key,
           p.web_hidden_at,
           p.web_hidden_reason,
           p.updated_at
      from public.products p
     where p.tenant_id = p_tenant_id
       and coalesce(p.product_type, 'product') <> 'service'
       and not (coalesce(p.is_active, true)
                and coalesce(p.is_published, false)
                and coalesce(p.show_on_website, false))
  ), shown as (
    select lower(btrim(private.url_path_segment_decode_v1(
             substring(term.term from '^https://[^/]+/productos/[^/?#]+/([^/?#]+)$')
           ))) as sku_key,
           sum(term.impressions)::integer as impressions,
           sum(term.clicks)::integer as clicks
      from public.web_presence_search_terms term
     where term.tenant_id = p_tenant_id
       and term.kind = 'page'
       and term.day > current_date - 21
       and term.term ~ '^https://[^/]+/productos/[^/?#]+/[^/?#]+$'
       and term.term !~ '^https://[^/]+/productos/categoria/'
     group by 1
  ), lines as (
    select (line ->> 'product_id')::uuid as product_id,
           invoice.created_at
      from public.sales_invoices invoice
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
      ) as line
     where invoice.tenant_id = p_tenant_id
       and coalesce(invoice.status, '') not in ('cancelled', 'void', 'anulada', 'draft')
       and (line ->> 'product_id') ~ '^[0-9a-f-]{36}$'
  ), sold as (
    select lines.product_id, max(lines.created_at) as last_sale_at
      from lines
      join hidden on hidden.id = lines.product_id
     group by lines.product_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', hidden.id,
           'hidden_since', coalesce(hidden.web_hidden_at, hidden.updated_at),
           'hidden_since_exact', hidden.web_hidden_at is not null,
           'reason', hidden.web_hidden_reason,
           'google_impressions_21d', coalesce(shown.impressions, 0),
           'google_clicks_21d', coalesce(shown.clicks, 0),
           'last_sale_at', sold.last_sale_at
         )), '[]'::jsonb)
    into v_rows
    from hidden
    left join shown on shown.sku_key = hidden.sku_key
    left join sold on sold.product_id = hidden.id;

  return v_rows;
end;
$$;

comment on function public.catalog_hidden_details_v1(uuid) is
  'For each product off the web: hidden_since (web_hidden_at, or its last change before 2026-12-11), reason, Google impressions and clicks of its page in 21 days, last sale (20261211233000).';

revoke all on function public.catalog_set_web_sale_v2(uuid, uuid[], boolean, text) from public, anon;
grant execute on function public.catalog_set_web_sale_v2(uuid, uuid[], boolean, text) to authenticated;
revoke all on function public.catalog_correct_stock_v1(uuid, jsonb, boolean) from public, anon;
grant execute on function public.catalog_correct_stock_v1(uuid, jsonb, boolean) to authenticated;
revoke all on function public.catalog_hidden_details_v1(uuid) from public, anon;
grant execute on function public.catalog_hidden_details_v1(uuid) to authenticated;
