-- El asiento lleva el día del taller (2026-12-19).
--
-- La base trabaja en UTC. Al poner un instante en `journal_entries.entry_date`
-- (una fecha), tomaba el día de UTC: lo anotado después de las 21:00 de Chile (20:00
-- en invierno) quedaba con fecha de mañana. El saldo de Caja de esa noche no lo veía, y
-- el último día del mes pasaba al mes siguiente.
--
-- Convertir todo a la hora del taller habría sido peor: un día elegido en un formulario
-- se guarda como medianoche UTC (la mitad de los gastos y tres de cada cuatro pagos de
-- compras) y se habría corrido al día anterior. `accounting_day_internal` es el único
-- dueño de la regla: medianoche UTC exacta es un día escrito; lo demás es un instante y
-- su día es el del taller.
--
-- Cada función queda igual salvo la fecha de su asiento. Los asientos que ya existen no
-- se tocan. Guardia: supabase/tests/an_entry_takes_the_shop_day.sql.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '90s';

do $guard$
declare
  item record;
begin
  for item in select * from (values
    ('private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamp with time zone,text)','139febf14002ecfde13e36087e5e32fb','d3baad677e4fe90faed1ddea1c62f7e7'),
    ('private.settle_inventory_cost_v1(uuid)','8afdb3bd4730acbe677c76b49557b8c7','acf689d0a391f097ec60b5f6675d9a48'),
    ('public.apply_payroll_payment_workspace_v2(uuid,text,bigint,jsonb)','c663c13fd5a93f492f693ffecc4d1b72','7f5fc1cbc491e33afe23486ec047f299'),
    ('public.apply_sales_deposits_internal(uuid,uuid)','34e66c60dcb001386b3e2101e3162380','ead7cd27f49e143bf658b6b366b79bf2'),
    ('public.convert_product_inventory_to_non_stock(uuid,text,text,text)','624109e4db17277414f816d20f2de385','43635c64f8b88f664fbe777399d4c726'),
    ('public.create_employee_advance_allocation_journal_entry(uuid)','d2045e5f4c7396ed18684c90182ab51a','a10e41183254315d55a7f97bba88abb2'),
    ('public.create_employee_advance_journal_entry(uuid)','de92013ba1fc4caa62bc045d865e4d4a','c6f602821ae51692010721226c635997'),
    ('public.create_expense_journal_entry_untraced(uuid)','5cf5b8bca3b191596fd1916591d699df','1d73f6bdb302bfc2adb1e3db7cf81375'),
    ('public.create_expense_payment_journal_entry_untraced(uuid)','d1bde9f2c2da0cf3925abd040c69bc4b','78f94785f6d21aa0c2281c3ccab2bc52'),
    ('public.create_payroll_advance_allocation_reversal_journal(uuid)','f37ea25e9aec31e7319ae7c2df481186','ed030a62397d9982700ce82d2b370dda'),
    ('public.create_payroll_expense_payment_reversal_journal(uuid)','02cc77d29cef409f5554422494c114da','3d2d359e59d08e893bddcf396a74d55f'),
    ('public.create_purchase_credit_note(uuid,jsonb,timestamp with time zone,text,text,text,text)','b9b31dd5d3d68ff8d799c5227ce2b871','8086ae988feacc867c52854e724b28f5'),
    ('public.create_purchase_invoice_journal_entry(purchase_invoices)','286a62fbefbe9eada03f293668131e27','de8ebdea8db73e2556cf7b23624156af'),
    ('public.create_purchase_payment_journal_entry(uuid)','d5630ac2a40d5cf6c3021228738a4309','9459a51ae5662d0e67e651815d0f18fd'),
    ('public.create_purchase_supplier_refund(uuid,timestamp with time zone,uuid,numeric,text,text,text)','e46b5b70536e2968dd91d11c71e4aa3e','6eedf717687859ff3272ebcaec59912b'),
    ('public.create_sales_credit_note(uuid,jsonb,timestamp with time zone,text,text,text)','7ad28b299bae85b57b4030293e4f53d2','7f899e225041aa6d3ce7f5749f5253dd'),
    ('public.create_sales_customer_refund(uuid,timestamp with time zone,uuid,numeric,text,text,text)','25eb9b4da991867c17ba9a6e86ce5ffd','ae5bcb42a95f889d8fdb44a2591816df'),
    ('public.create_sales_invoice_journal_entry(sales_invoices)','49be5c1eea24f670e188d5fe49c67e92','55dcf3399d984646f97c36ef78542781'),
    ('public.create_sales_payment_journal_entry(sales_payments)','172281f9c031e4739ea5f84fbd87cd79','8c9ab289277107efc65d8cca94a7c96e'),
    ('public.create_service_warranty_cost_journal(sales_invoices)','6fb1d78b2d879a5d9c624a97725007e9','b6270cb3a7079b67dcb055b9369088f6'),
    ('public.finalize_direct_product_stock_trace()','e8e305b02114b3d40f063034c42df30f','251230c042355f7ad8bc62c108328942'),
    ('public.post_physical_return_inventory_journal(uuid)','20edc2e008820f183e030aef81ac15e9','b993dbfc240c37d298f33336f8208d86'),
    ('public.resolve_purchase_receipt_with_documented_loss(uuid,jsonb,timestamp with time zone,text,text)','69b1824d443c4ca29e14733c98bae9eb','30c983bdf2df23453eb33bfa5128a2a5'),
    ('public.resolve_sales_return_quarantine(uuid,text,timestamp with time zone,text,text,text)','9525689b4c880f26bb523128457dc478','ca6c7fb6db975617468db72bbc676bc5'),
    ('public.restore_product_conversion_state(uuid,text,boolean,text)','b56c5f70109d1c1f22d374250646d26e','72fdbb7912ce8c9109ac3c20f749aad2'),
    ('public.void_purchase_credit_note(uuid,text,text)','7b8be7ba36b22bef10d4f8b5121d472b','5cfec9666759e1be8c226668e3995f13'),
    ('public.void_purchase_receipt_documented_loss(uuid,text,text)','0c5aa8b6579e62f8fd1804dc07b9d22f','eae0c2620fb971dbc86cad91fe67a6fa'),
    ('public.void_purchase_supplier_refund(uuid,text,text)','9d1833c89e53c2cde2fecf59df3f775c','1b43bf6dfa83f82bdbcac84024ec5451'),
    ('public.void_sales_credit_note(uuid,text,text)','093d9dbd5cff953591cdc6db5253019e','fbc15d1dbe2f64322d1d2888e73a75c1'),
    ('public.void_sales_customer_refund(uuid,text,text)','d1ac066b1a1fe0383f3147bf81d5de91','bc48f36a51909faeb6f84bfcfa1c6af5'),
    ('public.void_sales_return_quarantine_resolution(uuid,text,text)','2378cbc58e03c14566d0605ca61cb18d','76213c509b830da0cd0e754715187d5e')
  ) as t(signature, before_md5, after_md5) loop
    if not exists (select from pg_proc p where p.oid = to_regprocedure(item.signature)
                    and md5(p.prosrc) in (item.before_md5, item.after_md5)) then
      raise exception 'Cambió %. Revisar la fecha de su asiento antes de continuar.', item.signature;
    end if;
  end loop;
end
$guard$;

create or replace function public.accounting_day_internal(p_tenant_id uuid, p_at timestamptz)
returns date
language sql
stable security definer
set search_path = pg_catalog, public
as $$
  select case
    when (p_at at time zone 'UTC')::time = time '00:00' then (p_at at time zone 'UTC')::date
    else (p_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date
  end
$$;
revoke all on function public.accounting_day_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
comment on function public.accounting_day_internal(uuid, timestamptz) is
  'Qué día contable es ese momento en ese taller. Medianoche UTC exacta es un día elegido en un formulario; lo demás, un instante.';

CREATE OR REPLACE FUNCTION private.apply_inventory_stock_adjustment_v1(p_tenant_id uuid, p_product_id uuid, p_quantity integer, p_type text, p_reason_type text, p_note text, p_effective_at timestamp with time zone, p_adjustment_origin text)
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
     and tenant_id = p_tenant_id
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
      public.accounting_day_internal(v_product.tenant_id, v_adjustment_date),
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

CREATE OR REPLACE FUNCTION private.settle_inventory_cost_v1(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_inventory public.accounts%rowtype;
  v_cost_of_sales public.accounts%rowtype;
  v_amount numeric;
  v_documents integer;
  v_detail text;
  v_settlement_id uuid := gen_random_uuid();
  v_operation_id uuid;
  v_entry_id uuid;
  v_entry_number text;
  v_description text;
  v_remainder numeric;
  v_now timestamptz := clock_timestamp();
begin
  perform pg_advisory_xact_lock(
    hashtextextended('inventory_cost_settlement:' || p_tenant_id::text, 0)
  );

  select * into v_inventory from public.accounts
   where tenant_id = p_tenant_id and code = '1105';
  select * into v_cost_of_sales from public.accounts
   where tenant_id = p_tenant_id and code = '5100';
  if v_inventory.id is null or v_cost_of_sales.id is null then
    return jsonb_build_object('skipped', 'missing_accounts');
  end if;
  -- Con una tarjeta atrasada la comparación no vale.
  if exists (
    select 1 from public.product_cost_ledger_failures failure
     where failure.tenant_id = p_tenant_id
       and failure.created_at > v_now - interval '1 day'
  ) then
    return jsonb_build_object('skipped', 'card_failures');
  end if;

  select round(coalesce(sum(gaps.gap), 0), 2),
         count(*) filter (where abs(gaps.gap) >= 1),
         string_agg(
           coalesce(sale.invoice_number, purchase.invoice_number, product.sku,
                    gaps.document_type)
             || ' ' || replace(to_char(gaps.gap, 'FMSG999,999,990'), ',', '.'),
           ' · ' order by abs(gaps.gap) desc
         ) filter (where abs(gaps.gap) >= 1)
    into v_amount, v_documents, v_detail
    from private.inventory_account_gaps_v1(p_tenant_id) gaps
    left join public.sales_invoices sale
      on gaps.document_type = 'sales_invoice'
     and sale.tenant_id = p_tenant_id and sale.id = gaps.document_id
    left join public.purchase_invoices purchase
      on gaps.document_type = 'purchase_invoice'
     and purchase.tenant_id = p_tenant_id and purchase.id = gaps.document_id
    left join public.product_cost_ledger ledger
      on gaps.document_type = 'cost_change'
     and ledger.movement_id = gaps.document_id
    left join public.products product
      on product.id = ledger.root_product_id
     and product.tenant_id = p_tenant_id
   where gaps.settles_alone
     and gaps.gap <> 0;

  if abs(v_amount) >= 1 then
    insert into public.inventory_accounting_operations (
      tenant_id, operation_key, source_channel, action, document_type,
      document_id, actor_id, executor, context
    ) values (
      p_tenant_id,
      'inventory_cost_settlement:' || v_settlement_id::text,
      'accounting', 'settle_inventory_cost', 'inventory_cost_settlement',
      v_settlement_id, null, 'database_command',
      jsonb_build_object('amount', v_amount, 'documents', v_documents)
    )
    returning id into v_operation_id;

    v_entry_id := gen_random_uuid();
    v_entry_number := public.get_next_document_number(p_tenant_id, 'journal_entry');
    v_description := 'Costo de ventas según la tarjeta de costo promedio';
    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type, entry_type,
      source_module, source_reference, source_document_type, source_document_id,
      status, total_debit, total_credit, operation_id, notes, created_at, updated_at
    ) values (
      v_entry_id, p_tenant_id, v_entry_number,
      public.accounting_day_internal(p_tenant_id, v_now), v_description,
      'adjustment', 'adjustment', 'inventory_cost_settlement',
      v_settlement_id::text, 'inventory_cost_settlement', v_settlement_id,
      'posted', abs(v_amount), abs(v_amount), v_operation_id,
      left(coalesce(v_detail, ''), 2000), v_now, v_now
    );
    insert into public.journal_lines (
      id, entry_id, account_id, tenant_id, account_code, account_name,
      description, debit_amount, credit_amount, created_at, updated_at
    ) values
      (gen_random_uuid(), v_entry_id, v_inventory.id, p_tenant_id,
       v_inventory.code, v_inventory.name, v_description,
       greatest(v_amount, 0), greatest(-v_amount, 0), v_now, v_now),
      (gen_random_uuid(), v_entry_id, v_cost_of_sales.id, p_tenant_id,
       v_cost_of_sales.code, v_cost_of_sales.name, v_description,
       greatest(-v_amount, 0), greatest(v_amount, 0), v_now, v_now);

    insert into public.inventory_cost_settlements (
      tenant_id, document_type, document_id, settled_value, journal_entry_id, settled_at
    )
    select p_tenant_id, gaps.document_type, gaps.document_id,
           gaps.card_value - gaps.book_value, v_entry_id, v_now
      from private.inventory_account_gaps_v1(p_tenant_id) gaps
     where gaps.settles_alone
       and gaps.gap <> 0
    on conflict (tenant_id, document_type, document_id) do update
      set settled_value = excluded.settled_value,
          journal_entry_id = excluded.journal_entry_id,
          settled_at = excluded.settled_at;

    perform public.complete_inventory_accounting_operation(
      v_operation_id, p_tenant_id,
      jsonb_build_object('entry_id', v_entry_id, 'entry_number', v_entry_number)
    );
  end if;

  select round(coalesce(sum(gaps.gap), 0), 2) into v_remainder
    from private.inventory_account_gaps_v1(p_tenant_id) gaps
   where not gaps.settles_alone;

  -- Documentos que se compensan entre sí (una ficha que pasó a insumo o a
  -- juego): la cuenta y la bodega calzan, y ésa es la nueva línea de partida.
  if abs(v_remainder) < 1 then
    insert into public.inventory_cost_settlements (
      tenant_id, document_type, document_id, settled_value, settled_at
    )
    select p_tenant_id, gaps.document_type, gaps.document_id,
           gaps.card_value - gaps.book_value, v_now
      from private.inventory_account_gaps_v1(p_tenant_id) gaps
     where not gaps.settles_alone
       and gaps.gap <> 0
    on conflict (tenant_id, document_type, document_id) do update
      set settled_value = excluded.settled_value,
          settled_at = excluded.settled_at;
  end if;

  return jsonb_build_object(
    'amount', case when abs(v_amount) >= 1 then v_amount else 0 end,
    'entry_number', v_entry_number,
    'documents', v_documents,
    'remainder', v_remainder
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_payroll_payment_workspace_v2(p_workspace_id uuid, p_operation_key text, p_expected_workspace_version bigint, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  tenant_id_value uuid := public.erp_member_tenant_id();
  actor_id_value uuid := auth.uid();
  operation_key_value text := trim(coalesce(p_operation_key, ''));
  payload_value jsonb := coalesce(p_payload, '{}'::jsonb);
  concepts_value jsonb := coalesce(
    p_payload->'additional_concepts',
    '[]'::jsonb
  );
  salary_targets_value jsonb := coalesce(
    p_payload->'salary_targets',
    '[]'::jsonb
  );
  payload_hash_value text;
  existing_operation public.payroll_payment_workspace_v2_operations%rowtype;
  concept_element record;
  target_element record;
  concept_value jsonb;
  target_value jsonb;
  concept_id_value uuid;
  target_id_value uuid;
  disposition_value text;
  beneficiary_employee_id_value uuid;
  voucher_id_value uuid;
  voucher_line_id_value uuid;
  expected_version_value bigint;
  amount_value numeric(14,2);
  legacy_concepts_value jsonb := '[]'::jsonb;
  legacy_targets_value jsonb := '[]'::jsonb;
  legacy_payload_value jsonb;
  legacy_receipt_value jsonb;
  result_expense_id_value uuid;
  effective_at_value timestamp with time zone;
  reclassification_id_value uuid;
  journal_entry_id_value uuid;
  salary_account_row public.accounts%rowtype;
  salary_liability_account_id_value uuid;
  salary_liability_account_row public.accounts%rowtype;
  receipt_value jsonb;
begin
  if tenant_id_value is null
     or actor_id_value is null
     or not public.can_manage_tenant_payroll(tenant_id_value) then
    raise exception 'Payroll workspace access denied'
      using errcode = '42501';
  end if;

  if p_workspace_id is null
     or operation_key_value !~ '^[A-Za-z0-9:_-]{8,200}$'
     or p_expected_workspace_version is null
     or p_expected_workspace_version < 0
     or jsonb_typeof(payload_value) <> 'object'
     or jsonb_typeof(concepts_value) <> 'array'
     or jsonb_typeof(salary_targets_value) <> 'array'
     or jsonb_array_length(salary_targets_value) > 200
     or jsonb_array_length(concepts_value) > 500
     or jsonb_array_length(salary_targets_value)
          + jsonb_array_length(concepts_value) > 500
     or pg_column_size(payload_value) > 1048576 then
    raise exception 'payroll_workspace_v2_invalid_payload'
      using errcode = '22023';
  end if;

  payload_hash_value := encode(
    extensions.digest(
      convert_to(jsonb_build_object(
        'workspace_id', p_workspace_id,
        'expected_workspace_version', p_expected_workspace_version,
        'payload', payload_value
      )::text, 'UTF8'),
      'sha256'
    ),
    'hex'
  );

  perform pg_advisory_xact_lock(hashtextextended(
    tenant_id_value::text || ':payroll-payment-workspace:'
      || p_workspace_id::text,
    0
  ));

  perform pg_advisory_xact_lock(hashtextextended(
    tenant_id_value::text || ':payroll-settlement',
    0
  ));

  select operation.*
  into existing_operation
  from public.payroll_payment_workspace_v2_operations operation
  where operation.tenant_id = tenant_id_value
    and operation.operation_key = operation_key_value
  for update;

  if found then
    if existing_operation.workspace_id = p_workspace_id
       and existing_operation.payload_hash = payload_hash_value then
      return jsonb_set(
        existing_operation.receipt,
        '{replayed}',
        'true'::jsonb,
        true
      );
    end if;
    raise exception 'payroll_workspace_v2_idempotency_conflict'
      using errcode = 'P0001';
  end if;

  create temporary table if not exists pg_temp.payroll_workspace_v2_targets (
    target_ordinal integer primary key,
    target_id uuid not null unique,
    voucher_id uuid not null,
    expected_reconciliation_version bigint not null,
    has_legs boolean not null,
    legacy_target jsonb not null
  ) on commit drop;
  truncate table pg_temp.payroll_workspace_v2_targets;

  -- V1 requires at least one leg per salary target. V2 also accepts an empty
  -- target when an included concept for that exact worker target will settle
  -- the line. Empty targets are removed before delegating to V1 and restored
  -- verbatim (same UUIDv5 target identity) in the final V2 receipt.
  for target_element in
    select item.value, item.ordinality::integer
    from jsonb_array_elements(salary_targets_value)
      with ordinality item(value, ordinality)
    order by item.ordinality
  loop
    target_value := target_element.value;
    if jsonb_typeof(target_value) <> 'object'
       or exists (
         select 1
         from jsonb_object_keys(target_value) target_key
         where target_key not in (
           'target_id', 'voucher_id', 'expected_reconciliation_version',
           'legs'
         )
       )
       or jsonb_typeof(target_value->'legs') <> 'array'
       or jsonb_array_length(target_value->'legs') > 100
       or coalesce(target_value->>'target_id', '') !~* (
         '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
         || '[0-9a-f]{4}-[0-9a-f]{12}$'
       )
       or coalesce(target_value->>'voucher_id', '') !~* (
         '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
         || '[0-9a-f]{4}-[0-9a-f]{12}$'
       )
       or jsonb_typeof(
         target_value->'expected_reconciliation_version'
       ) <> 'number'
       or (target_value->>'expected_reconciliation_version')
            !~ '^[0-9]{1,18}$' then
      raise exception 'payroll_workspace_v2_invalid_salary_target'
        using errcode = '22023';
    end if;

    insert into pg_temp.payroll_workspace_v2_targets (
      target_ordinal, target_id, voucher_id,
      expected_reconciliation_version, has_legs, legacy_target
    ) values (
      target_element.ordinality,
      (target_value->>'target_id')::uuid,
      (target_value->>'voucher_id')::uuid,
      (target_value->>'expected_reconciliation_version')::bigint,
      jsonb_array_length(target_value->'legs') > 0,
      target_value
    );
  end loop;

  create temporary table if not exists pg_temp.payroll_workspace_v2_concepts (
    concept_ordinal integer primary key,
    concept_id uuid not null unique,
    target_id uuid,
    disposition text not null,
    beneficiary_employee_id uuid,
    voucher_id uuid,
    voucher_line_id uuid,
    expected_reconciliation_version bigint,
    amount numeric(14,2) not null,
    legacy_concept jsonb not null,
    result_expense_id uuid,
    effective_at timestamp with time zone,
    disposition_id uuid,
    reclassification_journal_entry_id uuid
  ) on commit drop;
  truncate table pg_temp.payroll_workspace_v2_concepts;

  for concept_element in
    select item.value, item.ordinality::integer
    from jsonb_array_elements(concepts_value)
      with ordinality item(value, ordinality)
    order by item.ordinality
  loop
    concept_value := concept_element.value;
    if jsonb_typeof(concept_value) <> 'object'
       or not (concept_value ? 'disposition')
       or exists (
         select 1
         from jsonb_object_keys(concept_value) concept_key
         where concept_key not in (
           'concept_id', 'beneficiary_employee_id', 'expense_account_id',
           'amount', 'description', 'notes', 'payment_legs', 'disposition',
           'target_id', 'voucher_id', 'voucher_line_id',
           'expected_reconciliation_version'
         )
       ) then
      raise exception 'payroll_workspace_v2_invalid_concept'
        using errcode = '22023';
    end if;

    disposition_value := lower(trim(concept_value->>'disposition'));
    if disposition_value not in ('additional', 'included_in_payroll_total')
       or coalesce(concept_value->>'concept_id', '') !~* (
         '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
         || '[0-9a-f]{4}-[0-9a-f]{12}$'
       )
       or jsonb_typeof(concept_value->'amount') <> 'number'
       or (concept_value->>'amount') !~ '^[0-9]+([.][0-9]{1,2})?$' then
      raise exception 'payroll_workspace_v2_invalid_concept'
        using errcode = '22023';
    end if;

    concept_id_value := (concept_value->>'concept_id')::uuid;
    beneficiary_employee_id_value :=
      nullif(concept_value->>'beneficiary_employee_id', '')::uuid;
    amount_value := (concept_value->>'amount')::numeric;

    if amount_value <= 0
       or amount_value > 999999999999.99
       or round(amount_value, 2) <> amount_value then
      raise exception 'payroll_workspace_v2_invalid_concept'
        using errcode = '22023';
    end if;

    if disposition_value = 'included_in_payroll_total' then
      if beneficiary_employee_id_value is null
         or coalesce(concept_value->>'target_id', '') !~* (
           '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
           || '[0-9a-f]{4}-[0-9a-f]{12}$'
         )
         or coalesce(concept_value->>'voucher_id', '') !~* (
           '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
           || '[0-9a-f]{4}-[0-9a-f]{12}$'
         )
         or coalesce(concept_value->>'voucher_line_id', '') !~* (
           '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
           || '[0-9a-f]{4}-[0-9a-f]{12}$'
         )
         or jsonb_typeof(
           concept_value->'expected_reconciliation_version'
         ) <> 'number'
         or (concept_value->>'expected_reconciliation_version')
              !~ '^[0-9]{1,19}$' then
        raise exception 'payroll_workspace_v2_invalid_included_link'
          using errcode = '22023';
      end if;

      target_id_value := (concept_value->>'target_id')::uuid;
      voucher_id_value := (concept_value->>'voucher_id')::uuid;
      voucher_line_id_value := (concept_value->>'voucher_line_id')::uuid;
      expected_version_value :=
        (concept_value->>'expected_reconciliation_version')::bigint;
    else
      if concept_value ? 'target_id'
         or concept_value ? 'voucher_id'
         or concept_value ? 'voucher_line_id'
         or concept_value ? 'expected_reconciliation_version' then
        raise exception 'payroll_workspace_v2_additional_cannot_link_payroll'
          using errcode = '22023';
      end if;
      target_id_value := null;
      voucher_id_value := null;
      voucher_line_id_value := null;
      expected_version_value := null;
    end if;

    insert into pg_temp.payroll_workspace_v2_concepts (
      concept_ordinal, concept_id, target_id, disposition,
      beneficiary_employee_id,
      voucher_id, voucher_line_id, expected_reconciliation_version, amount,
      legacy_concept
    ) values (
      concept_element.ordinality, concept_id_value, target_id_value,
      disposition_value,
      beneficiary_employee_id_value, voucher_id_value, voucher_line_id_value,
      expected_version_value, amount_value,
      concept_value - array[
        'disposition', 'target_id', 'voucher_id', 'voucher_line_id',
        'expected_reconciliation_version'
      ]::text[]
    );
  end loop;

  if exists (
    select 1
    from pg_temp.payroll_workspace_v2_concepts concept
    left join pg_temp.payroll_workspace_v2_targets target
      on target.target_id = concept.target_id
     and target.voucher_id = concept.voucher_id
     and target.expected_reconciliation_version =
       concept.expected_reconciliation_version
    where concept.disposition = 'included_in_payroll_total'
      and (
        target.target_id is null
        or (
          target.has_legs
          and not exists (
            select 1
            from jsonb_array_elements(target.legacy_target->'legs') leg(value)
            where leg.value->>'voucher_line_id' =
              concept.voucher_line_id::text
          )
        )
      )
  ) or exists (
    select 1
    from pg_temp.payroll_workspace_v2_targets target
    where target.has_legs is false
      and not exists (
        select 1
        from pg_temp.payroll_workspace_v2_concepts concept
        where concept.disposition = 'included_in_payroll_total'
          and concept.target_id = target.target_id
          and concept.voucher_id = target.voucher_id
          and concept.expected_reconciliation_version =
            target.expected_reconciliation_version
      )
  ) then
    raise exception 'payroll_workspace_v2_included_target_conflict'
      using errcode = '22023';
  end if;

  perform voucher.id
  from public.payroll_vouchers voucher
  join pg_temp.payroll_workspace_v2_concepts concept
    on concept.voucher_id = voucher.id
  where concept.disposition = 'included_in_payroll_total'
    and voucher.tenant_id = tenant_id_value
  order by voucher.id
  for update of voucher;

  perform voucher_line.id
  from public.payroll_voucher_lines voucher_line
  join pg_temp.payroll_workspace_v2_concepts concept
    on concept.voucher_line_id = voucher_line.id
   and concept.voucher_id = voucher_line.voucher_id
  where concept.disposition = 'included_in_payroll_total'
    and voucher_line.tenant_id = tenant_id_value
  order by voucher_line.voucher_id, voucher_line.id
  for update of voucher_line;

  if exists (
    select 1
    from pg_temp.payroll_workspace_v2_concepts concept
    left join public.payroll_vouchers voucher
      on voucher.id = concept.voucher_id
     and voucher.tenant_id = tenant_id_value
    left join public.payroll_voucher_lines voucher_line
      on voucher_line.id = concept.voucher_line_id
     and voucher_line.voucher_id = concept.voucher_id
     and voucher_line.tenant_id = tenant_id_value
    where concept.disposition = 'included_in_payroll_total'
      and (
        voucher.id is null
        or voucher.status not in ('confirmed', 'partial')
        or voucher.reconciliation_version
             <> concept.expected_reconciliation_version
        or voucher_line.id is null
        or voucher_line.employee_id <> concept.beneficiary_employee_id
        or voucher_line.is_included is distinct from true
        or voucher_line.total_amount <= 0
        or voucher_line.expense_id is null
        or voucher_line.salary_account_id is null
      )
  ) then
    raise exception 'payroll_workspace_v2_included_link_conflict'
      using errcode = '40001',
        detail = 'reload the complete payroll voucher before applying';
  end if;

  select coalesce(
    jsonb_agg(concept.legacy_concept order by concept.concept_ordinal),
    '[]'::jsonb
  )
  into legacy_concepts_value
  from pg_temp.payroll_workspace_v2_concepts concept;

  select coalesce(
    jsonb_agg(target.legacy_target order by target.target_ordinal),
    '[]'::jsonb
  )
  into legacy_targets_value
  from pg_temp.payroll_workspace_v2_targets target
  where target.has_legs;

  legacy_payload_value := jsonb_set(
    jsonb_set(
      payload_value,
      '{salary_targets}',
      legacy_targets_value,
      true
    ),
    '{additional_concepts}', legacy_concepts_value, true
  );

  legacy_receipt_value := public.apply_payroll_payment_workspace_v1(
    p_workspace_id,
    operation_key_value,
    p_expected_workspace_version,
    legacy_payload_value
  );

  if exists (
    select 1
    from pg_temp.payroll_workspace_v2_targets target
    where target.has_legs
      and not exists (
        select 1
        from jsonb_array_elements(legacy_receipt_value->'targets')
          receipt_target(value)
        where receipt_target.value->>'target_id' = target.target_id::text
          and receipt_target.value->>'voucher_id' = target.voucher_id::text
      )
  ) then
    raise exception 'payroll_workspace_v2_missing_v1_target_receipt'
      using errcode = '55000';
  end if;

  -- V1 has now persisted every actual cash movement.  Validate the included
  -- allocation against the post-payment remainder; any failure rolls the whole
  -- outer transaction, including those V1 movements, back.
  if exists (
    select 1
    from public.payroll_voucher_lines voucher_line
    join (
      select concept.voucher_line_id, sum(concept.amount) as requested_amount
      from pg_temp.payroll_workspace_v2_concepts concept
      where concept.disposition = 'included_in_payroll_total'
      group by concept.voucher_line_id
    ) requested on requested.voucher_line_id = voucher_line.id
    where coalesce((
      select sum(payment.amount)
      from public.expense_payments payment
      where payment.expense_id = voucher_line.expense_id
    ), 0)
    + coalesce((
      select sum(allocation.amount)
      from public.employee_advance_allocations allocation
      where allocation.voucher_line_id = voucher_line.id
    ), 0)
    + coalesce((
      select sum(disposition.amount)
      from public.payroll_payment_workspace_concept_dispositions disposition
      where disposition.voucher_line_id = voucher_line.id
        and disposition.disposition = 'included_in_payroll_total'
    ), 0)
    + requested.requested_amount > voucher_line.total_amount + 0.01
  ) then
    raise exception 'payroll_workspace_v2_salary_and_included_exceed_balance'
      using errcode = '23514';
  end if;

  update pg_temp.payroll_workspace_v2_concepts concept
  set result_expense_id = result.result_expense_id,
      effective_at = result.effective_at
  from (
    select leg.concept_id,
      min(leg.result_expense_id::text)::uuid as result_expense_id,
      max(leg.payment_date) as effective_at
    from public.payroll_payment_workspace_legs leg
    where leg.workspace_id = p_workspace_id
      and leg.tenant_id = tenant_id_value
      and leg.concept_id is not null
    group by leg.concept_id
  ) result
  where result.concept_id = concept.concept_id;

  if exists (
    select 1
    from pg_temp.payroll_workspace_v2_concepts concept
    where concept.result_expense_id is null
      or concept.effective_at is null
  ) then
    raise exception 'payroll_workspace_v2_missing_concept_result'
      using errcode = '55000';
  end if;

  for concept_element in
    select concept.*
    from pg_temp.payroll_workspace_v2_concepts concept
    order by concept.concept_ordinal
  loop
    reclassification_id_value := gen_random_uuid();
    journal_entry_id_value := null;

    if concept_element.disposition = 'included_in_payroll_total' then
      select account.*
      into salary_account_row
      from public.payroll_voucher_lines voucher_line
      join public.accounts account
        on account.id = voucher_line.salary_account_id
       and account.tenant_id = voucher_line.tenant_id
      where voucher_line.id = concept_element.voucher_line_id
        and voucher_line.voucher_id = concept_element.voucher_id
        and voucher_line.tenant_id = tenant_id_value;

      salary_liability_account_id_value := public.ensure_account(
        tenant_id_value,
        '2106',
        'Sueldos por Pagar',
        'liability',
        'currentLiability',
        'Obligaciones pendientes de pago por remuneraciones al personal',
        null
      );

      select account.*
      into salary_liability_account_row
      from public.accounts account
      where account.id = salary_liability_account_id_value
        and account.tenant_id = tenant_id_value;

      journal_entry_id_value := gen_random_uuid();
      insert into public.journal_entries (
        id, tenant_id, entry_number, entry_date, description, type,
        source_module, source_reference, status, total_debit, total_credit,
        source_document_type, source_document_id, created_by
      ) values (
        journal_entry_id_value,
        tenant_id_value,
        public.get_next_document_number(tenant_id_value, 'journal_entry'),
        public.accounting_day_internal(tenant_id_value, concept_element.effective_at),
        'Reclasificación de nómina a gasto separado',
        'payroll_reclassification',
        'payroll_payment_workspaces',
        reclassification_id_value::text,
        'posted',
        concept_element.amount,
        concept_element.amount,
        'payroll_concept_reclassification',
        reclassification_id_value,
        actor_id_value
      );

      insert into public.journal_lines (
        tenant_id, entry_id, account_id, account_code, account_name,
        description, debit_amount, credit_amount
      ) values
      (
        tenant_id_value,
        journal_entry_id_value,
        salary_liability_account_row.id,
        salary_liability_account_row.code,
        salary_liability_account_row.name,
        'Reduce obligación salarial por concepto reclasificado',
        concept_element.amount,
        0
      ),
      (
        tenant_id_value,
        journal_entry_id_value,
        salary_account_row.id,
        salary_account_row.code,
        salary_account_row.name,
        'Reduce gasto salarial por concepto reclasificado',
        0,
        concept_element.amount
      );
    end if;

    insert into public.payroll_payment_workspace_concept_dispositions (
      id, tenant_id, workspace_id, concept_id, target_id, disposition,
      voucher_id, voucher_line_id, expected_reconciliation_version, amount,
      result_expense_id, reclassification_journal_entry_id, effective_at,
      result_receipt, applied_by
    ) values (
      reclassification_id_value,
      tenant_id_value,
      p_workspace_id,
      concept_element.concept_id,
      concept_element.target_id,
      concept_element.disposition,
      concept_element.voucher_id,
      concept_element.voucher_line_id,
      concept_element.expected_reconciliation_version,
      concept_element.amount,
      concept_element.result_expense_id,
      journal_entry_id_value,
      concept_element.effective_at,
      jsonb_strip_nulls(jsonb_build_object(
        'concept_id', concept_element.concept_id,
        'target_id', concept_element.target_id,
        'disposition', concept_element.disposition,
        'voucher_id', concept_element.voucher_id,
        'voucher_line_id', concept_element.voucher_line_id,
        'amount', concept_element.amount,
        'result_expense_id', concept_element.result_expense_id,
        'reclassification_id', reclassification_id_value,
        'reclassification_journal_entry_id', journal_entry_id_value
      )),
      actor_id_value
    );

    update pg_temp.payroll_workspace_v2_concepts concept
    set disposition_id = reclassification_id_value,
        reclassification_journal_entry_id = journal_entry_id_value
    where concept.concept_id = concept_element.concept_id;
  end loop;

  for voucher_line_id_value in
    select distinct concept.voucher_line_id
    from pg_temp.payroll_workspace_v2_concepts concept
    where concept.disposition = 'included_in_payroll_total'
    order by concept.voucher_line_id
  loop
    select voucher_line.expense_id
    into result_expense_id_value
    from public.payroll_voucher_lines voucher_line
    where voucher_line.id = voucher_line_id_value
      and voucher_line.tenant_id = tenant_id_value;

    perform public.recalculate_expense_totals_owner_only(
      result_expense_id_value
    );
  end loop;

  for voucher_id_value in
    select distinct concept.voucher_id
    from pg_temp.payroll_workspace_v2_concepts concept
    where concept.disposition = 'included_in_payroll_total'
    order by concept.voucher_id
  loop
    perform public.refresh_payroll_voucher_status(voucher_id_value);
  end loop;

  receipt_value := legacy_receipt_value || jsonb_build_object(
    'api_version', 2,
    'replayed', false,
    'targets', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'target_id', input_target.target_id,
          'voucher_id', input_target.voucher_id,
          'status', voucher.status,
          'reconciliation_version', voucher.reconciliation_version,
          'legs', coalesce(legacy_target.value->'legs', '[]'::jsonb)
        )
        order by input_target.target_ordinal
      )
      from pg_temp.payroll_workspace_v2_targets input_target
      join public.payroll_vouchers voucher
        on voucher.id = input_target.voucher_id
       and voucher.tenant_id = tenant_id_value
      left join lateral (
        select receipt_target.value
        from jsonb_array_elements(legacy_receipt_value->'targets')
          receipt_target(value)
        where receipt_target.value->>'target_id' =
          input_target.target_id::text
        limit 1
      ) legacy_target on true
    ), '[]'::jsonb),
    'additional_concepts', coalesce((
      select jsonb_agg(
        concept_receipt.value || case disposition.disposition
          when 'included_in_payroll_total' then
            jsonb_strip_nulls(jsonb_build_object(
              'disposition', disposition.disposition,
              'target_id', disposition.target_id,
              'voucher_id', disposition.voucher_id,
              'voucher_line_id', disposition.voucher_line_id,
              'reclassification_id', disposition.id,
              'reclassification_journal_entry_id',
                disposition.reclassification_journal_entry_id
            ))
          else jsonb_build_object(
            'disposition', disposition.disposition
          )
        end
        order by concept_receipt.ordinality
      )
      from jsonb_array_elements(
        legacy_receipt_value->'additional_concepts'
      ) with ordinality concept_receipt(value, ordinality)
      join public.payroll_payment_workspace_concept_dispositions disposition
        on disposition.workspace_id = p_workspace_id
       and disposition.tenant_id = tenant_id_value
       and disposition.concept_id =
          (concept_receipt.value->>'concept_id')::uuid
    ), '[]'::jsonb)
  );

  insert into public.payroll_payment_workspace_v2_operations (
    tenant_id, workspace_id, operation_key, payload_hash, receipt, created_by
  ) values (
    tenant_id_value, p_workspace_id, operation_key_value,
    payload_hash_value, receipt_value, actor_id_value
  );

  return receipt_value;
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_sales_deposits_internal(p_tenant_id uuid, p_invoice_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_invoice record;
  v_payment record;
  v_entry_id uuid;
  v_deposit_account uuid;
  v_receivable_account uuid;
  v_text text;
begin
  select invoice.invoice_number, invoice.customer_name, invoice.date
    into v_invoice
    from public.sales_invoices invoice
   where invoice.id = p_invoice_id
     and invoice.tenant_id = p_tenant_id;
  if not found then
    return;
  end if;

  for v_payment in
    select payment.id, payment.amount, payment.date
      from public.sales_payments payment
     where payment.tenant_id = p_tenant_id
       and payment.invoice_id = p_invoice_id
       and payment.deleted_at is null
       and exists (
         select 1
           from public.journal_entries entry
           join public.journal_lines line
             on line.entry_id = entry.id
            and line.tenant_id = entry.tenant_id
          where entry.tenant_id = payment.tenant_id
            and entry.source_module = 'sales_payments'
            and entry.source_reference = payment.id::text
            and line.account_code = '2140'
            and line.credit_amount > 0)
       and not exists (
         select 1
           from public.journal_entries entry
          where entry.tenant_id = payment.tenant_id
            and entry.source_module = 'sales_payment_applications'
            and entry.source_reference = payment.id::text)
     order by payment.date, payment.id
  loop
    v_deposit_account := coalesce(v_deposit_account, public.ensure_account(
      p_tenant_id, '2140', 'Anticipos de Clientes', 'liability', 'currentLiability',
      'Abonos recibidos antes de terminar el trabajo', null));
    v_receivable_account := coalesce(v_receivable_account, public.ensure_account(
      p_tenant_id, '1130', 'Cuentas por Cobrar Comerciales', 'asset', 'currentAsset',
      'Cuentas por cobrar a clientes', null));
    v_entry_id := gen_random_uuid();
    v_text := format('Abono aplicado a la factura %s - %s',
      v_invoice.invoice_number, coalesce(nullif(v_invoice.customer_name, ''), 'Cliente'));

    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type,
      source_module, source_reference, source_document_type, source_document_id,
      status, total_debit, total_credit, created_at, updated_at
    ) values (
      v_entry_id, p_tenant_id,
      public.get_next_document_number(p_tenant_id, 'journal_entry'),
      public.accounting_day_internal(p_tenant_id, greatest(coalesce(v_invoice.date, now()), v_payment.date)), v_text, 'payment',
      'sales_payment_applications', v_payment.id::text,
      'sales_payment_application', v_payment.id,
      'posted', v_payment.amount, v_payment.amount, now(), now());
    insert into public.journal_lines (
      id, tenant_id, entry_id, account_id, account_code, account_name,
      description, debit_amount, credit_amount, created_at, updated_at
    ) values
      (gen_random_uuid(), p_tenant_id, v_entry_id, v_deposit_account, '2140',
       'Anticipos de Clientes', v_text, v_payment.amount, 0, now(), now()),
      (gen_random_uuid(), p_tenant_id, v_entry_id, v_receivable_account, '1130',
       'Cuentas por Cobrar Comerciales', v_text, 0, v_payment.amount, now(), now());
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.convert_product_inventory_to_non_stock(p_product_id uuid, p_target_purchase_treatment text DEFAULT 'workshop_consumable'::text, p_target_product_type text DEFAULT 'product'::text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_product public.products;
  v_target_purchase_treatment text := coalesce(nullif(p_target_purchase_treatment, ''), 'inventory');
  v_target_product_type text := coalesce(nullif(p_target_product_type, ''), 'product');
  v_existing_stock integer := 0;
  v_inventory_value numeric(14,2) := 0;
  v_effective_reason text;
  v_description text;
  v_reference text;
  v_inventory_account_id uuid;
  v_workshop_consumables_account_id uuid;
  v_entry_id uuid;
  v_original_state jsonb;
  v_original_product_snapshot jsonb;
begin
  if p_product_id is null then
    raise exception 'Product ID is required';
  end if;

  if v_target_purchase_treatment not in ('inventory', 'workshop_consumable') then
    raise exception 'Invalid target purchase_treatment: %', v_target_purchase_treatment;
  end if;

  if v_target_product_type not in ('product', 'service') then
    raise exception 'Invalid target product_type: %', v_target_product_type;
  end if;

  select *
    into v_product
    from public.products
   where id = p_product_id
     and tenant_id = public.user_tenant_id()
   for update;

  if not found then
    raise exception 'Product not found or not accessible';
  end if;

  if coalesce(v_product.product_type, 'product') = 'service'
     or coalesce(v_product.purchase_treatment, 'inventory') <> 'inventory'
     or coalesce(v_product.track_stock, true) = false then
    raise exception 'Product % is not currently a stock-tracked inventory item', v_product.name;
  end if;

  if v_target_product_type = 'product'
     and v_target_purchase_treatment = 'inventory' then
    raise exception 'Target state still tracks inventory; conversion is not required';
  end if;

  v_existing_stock := greatest(
    coalesce(v_product.inventory_qty, 0),
    coalesce(v_product.stock_quantity, 0)
  );

  if v_existing_stock <= 0 then
    raise exception 'Product % has no stock to convert', v_product.name;
  end if;

  v_inventory_value := round(v_existing_stock * greatest(coalesce(v_product.cost, 0), 0), 2);
  v_effective_reason := coalesce(
    nullif(trim(p_reason), ''),
    case
      when v_target_product_type = 'service' then 'Conversión de inventario a servicio'
      else 'Conversión de inventario a consumible de taller'
    end
  );
  v_description := format('%s - %s', v_effective_reason, v_product.name);
  v_reference := format('product_conversion:%s:%s', v_product.id, extract(epoch from clock_timestamp())::bigint);
  v_original_state := jsonb_build_object(
    'purchase_treatment', coalesce(v_product.purchase_treatment, 'inventory'),
    'product_type', coalesce(v_product.product_type, 'product'),
    'track_stock', coalesce(v_product.track_stock, true),
    'inventory_qty', coalesce(v_product.inventory_qty, 0),
    'stock_quantity', coalesce(v_product.stock_quantity, 0),
    'min_stock_level', coalesce(v_product.min_stock_level, 0),
    'max_stock_level', coalesce(v_product.max_stock_level, 0)
  );
  v_original_product_snapshot := to_jsonb(v_product);

  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  update public.products
     set inventory_qty = 0,
         stock_quantity = 0,
         updated_at = now()
   where id = v_product.id;

  insert into public.stock_adjustments (
    tenant_id,
    product_id,
    adjustment_type,
    quantity,
    stock_before,
    stock_after,
    reason,
    reference,
    created_by,
    created_at
  ) values (
    v_product.tenant_id,
    v_product.id,
    'correction',
    -v_existing_stock,
    v_existing_stock,
    0,
    v_effective_reason,
    v_reference,
    auth.uid(),
    now()
  );

  if v_inventory_value > 0 then
    v_inventory_account_id := public.ensure_account(
      v_product.tenant_id,
      '1105',
      'Inventarios',
      'asset',
      'currentAsset',
      'Valor del inventario de productos',
      null
    );

    v_workshop_consumables_account_id := public.ensure_account(
      v_product.tenant_id,
      '5101',
      'Consumibles de Taller',
      'expense',
      'costOfGoodsSold',
      'Materiales y consumibles de uso rápido aplicados directamente en el taller',
      null
    );

    v_entry_id := gen_random_uuid();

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
      public.get_next_document_number(v_product.tenant_id, 'journal_entry'),
      public.accounting_day_internal(v_product.tenant_id, now()),
      v_description,
      'adjustment',
      'product_conversion',
      v_product.id::text,
      'posted',
      v_inventory_value,
      v_inventory_value,
      now(),
      now()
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
      v_workshop_consumables_account_id,
      v_product.tenant_id,
      '5101',
      'Consumibles de Taller',
      v_description,
      v_inventory_value,
      0,
      now(),
      now()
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
      'Inventarios',
      v_description,
      0,
      v_inventory_value,
      now(),
      now()
    );
  end if;

  update public.products
     set purchase_treatment = v_target_purchase_treatment,
         product_type = v_target_product_type,
         updated_at = now()
   where id = v_product.id
   returning * into v_product;

  insert into public.user_activity_log (
    tenant_id,
    user_id,
    action,
    details,
    performed_by,
    created_at
  ) values (
    v_product.tenant_id,
    auth.uid(),
    'product_conversion',
    jsonb_build_object(
      'product_id', v_product.id,
      'product_name', v_product.name,
      'conversion_reference', v_reference,
      'conversion_reason', v_effective_reason,
      'target_purchase_treatment', v_target_purchase_treatment,
      'target_product_type', v_target_product_type,
      'converted_quantity', v_existing_stock,
      'inventory_value', v_inventory_value,
      'journal_entry_id', v_entry_id,
      'original_state', v_original_state,
      'original_product_snapshot', v_original_product_snapshot,
      'converted_state', jsonb_build_object(
        'purchase_treatment', coalesce(v_product.purchase_treatment, 'inventory'),
        'product_type', coalesce(v_product.product_type, 'product'),
        'track_stock', coalesce(v_product.track_stock, true),
        'inventory_qty', coalesce(v_product.inventory_qty, 0),
        'stock_quantity', coalesce(v_product.stock_quantity, 0),
        'min_stock_level', coalesce(v_product.min_stock_level, 0),
        'max_stock_level', coalesce(v_product.max_stock_level, 0)
      ),
      'restored', false
    ),
    auth.uid(),
    now()
  );

  perform set_config('app.skip_stock_adjustment_trigger', '', true);

  return jsonb_build_object(
    'product', to_jsonb(v_product),
    'converted_quantity', v_existing_stock,
    'inventory_value', v_inventory_value,
    'reference', v_reference,
    'journal_entry_id', v_entry_id
  );
exception
  when others then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_employee_advance_allocation_journal_entry(p_allocation_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  allocation_row record;
  advance_account_id uuid;
  salary_payable_account_id uuid;
  journal_id_value uuid := gen_random_uuid();
  description_value text;
begin
  select allocation.*, advance.employee_id, voucher_line.employee_name
  into allocation_row
  from public.employee_advance_allocations allocation
  join public.employee_advances advance
    on advance.id = allocation.advance_id
  join public.payroll_voucher_lines voucher_line
    on voucher_line.id = allocation.voucher_line_id
  where allocation.id = p_allocation_id;

  if not found then
    return;
  end if;

  if allocation_row.reversal_of_id is not null then
    perform public.create_payroll_advance_allocation_reversal_journal(
      p_allocation_id
    );
    return;
  end if;

  delete from public.journal_entries journal_entry
  where journal_entry.source_module = 'employee_advance_allocations'
    and journal_entry.source_reference = p_allocation_id::text;

  advance_account_id := public.ensure_account(
    allocation_row.tenant_id,
    '1135',
    'Anticipos al Personal',
    'asset',
    'currentAsset',
    'Anticipos de remuneraciones pendientes de imputar',
    null
  );
  salary_payable_account_id := public.ensure_account(
    allocation_row.tenant_id,
    '2106',
    'Sueldos por Pagar',
    'liability',
    'currentLiability',
    'Obligaciones pendientes de pago por remuneraciones',
    null
  );
  description_value := format(
    'Aplicación de anticipo - %s',
    allocation_row.employee_name
  );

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
    total_credit
  ) values (
    journal_id_value,
    allocation_row.tenant_id,
    public.get_next_document_number(
      allocation_row.tenant_id,
      'journal_entry'
    ),
    public.accounting_day_internal(allocation_row.tenant_id, allocation_row.applied_at),
    description_value,
    'payroll',
    'employee_advance_allocations',
    allocation_row.id::text,
    'posted',
    allocation_row.amount,
    allocation_row.amount
  );

  insert into public.journal_lines (
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount
  )
  select
    allocation_row.tenant_id,
    journal_id_value,
    account.id,
    account.code,
    account.name,
    description_value,
    allocation_row.amount,
    0
  from public.accounts account
  where account.id = salary_payable_account_id;

  insert into public.journal_lines (
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount
  )
  select
    allocation_row.tenant_id,
    journal_id_value,
    account.id,
    account.code,
    account.name,
    description_value,
    0,
    allocation_row.amount
  from public.accounts account
  where account.id = advance_account_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_employee_advance_journal_entry(p_advance_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_advance record;
  v_advance_account_id uuid;
  v_cash_account record;
  v_entry_id uuid := gen_random_uuid();
  v_description text;
begin
  select ea.*, concat_ws(' ', e.first_name, e.last_name) as employee_name
    into v_advance
    from public.employee_advances ea
    join public.employees e on e.id = ea.employee_id
   where ea.id = p_advance_id;

  if not found or v_advance.status = 'voided' then
    return;
  end if;

  delete from public.journal_entries
   where source_module = 'employee_advances'
     and source_reference = p_advance_id::text;

  v_advance_account_id := public.ensure_account(
    v_advance.tenant_id,
    '1135',
    'Anticipos al Personal',
    'asset',
    'currentAsset',
    'Anticipos de remuneraciones pendientes de imputar',
    null
  );

  if v_advance.payment_account_id is not null then
    select id, code, name into v_cash_account
      from public.accounts
     where id = v_advance.payment_account_id
       and tenant_id = v_advance.tenant_id;
  elsif v_advance.payment_method_id is not null then
    select a.id, a.code, a.name into v_cash_account
      from public.payment_methods pm
      join public.accounts a on a.id = pm.account_id
     where pm.id = v_advance.payment_method_id
       and pm.tenant_id = v_advance.tenant_id;
  end if;

  if v_cash_account.id is null then
    raise exception 'El anticipo requiere una cuenta de pago válida';
  end if;

  v_description := format('Anticipo de sueldo - %s', v_advance.employee_name);

  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type,
    source_module, source_reference, status, total_debit, total_credit
  ) values (
    v_entry_id, v_advance.tenant_id,
    public.get_next_document_number(v_advance.tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_advance.tenant_id, v_advance.paid_at), v_description, 'payment',
    'employee_advances', v_advance.id::text, 'posted',
    v_advance.amount, v_advance.amount
  );

  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount
  )
  select v_advance.tenant_id, v_entry_id, a.id, a.code, a.name,
         v_description, v_advance.amount, 0
    from public.accounts a
   where a.id = v_advance_account_id;

  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount
  ) values (
    v_advance.tenant_id, v_entry_id, v_cash_account.id, v_cash_account.code,
    v_cash_account.name, v_description, 0, v_advance.amount
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_expense_journal_entry_untraced(p_expense_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_expense record;
  v_entry_id uuid := gen_random_uuid();
  v_exists boolean;
  v_liability_account_id uuid;
  v_liability_account_code text;
  v_liability_account_name text;
  v_tax_account_id uuid;
  v_tax_account_code text := '2120';
  v_tax_account_name text := 'IVA Crédito Fiscal';
  v_cash_account record;
  v_total numeric(14,2);
  v_tax_total numeric(14,2);
  v_credit_account_id uuid;
  v_credit_account_code text;
  v_credit_account_name text;
  v_description text;
  v_supplier text;
  v_document text;
  v_line record;
  v_line_count integer := 0;
  v_default_account record;
  v_is_payroll boolean := false;
begin
  select e.*
    into v_expense
    from public.expenses e
   where e.id = p_expense_id;

  if not found then
    return;
  end if;

  if lower(coalesce(v_expense.posting_status, 'draft')) <> 'posted' then
    return;
  end if;

  v_total := coalesce(v_expense.total_amount, 0);

  if v_total = 0 then
    return;
  end if;

  v_is_payroll := (
    v_expense.notes like 'Pago de salario%'
    or v_expense.notes like 'Salario:%'
    or v_expense.reference like 'Semana %'
  );

  select exists (
           select 1
             from public.journal_entries
            where source_module = 'expenses'
              and source_reference = v_expense.expense_number
         )
    into v_exists;

  if v_exists then
    perform public.delete_expense_journal_entry(p_expense_id);
  end if;

  if v_is_payroll then
    v_liability_account_code := '2106';
    v_liability_account_name := 'Sueldos por Pagar';
    v_liability_account_id := public.ensure_account(
      v_expense.tenant_id,
      v_liability_account_code,
      v_liability_account_name,
      'liability',
      'currentLiability',
      'Obligaciones pendientes de pago por remuneraciones al personal',
      null
    );
  else
    v_liability_account_code := '2105';
    v_liability_account_name := 'Cuentas por Pagar - Gastos';
    v_liability_account_id := coalesce(
      v_expense.liability_account_id,
      public.ensure_account(
        v_expense.tenant_id,
        v_liability_account_code,
        v_liability_account_name,
        'liability',
        'currentLiability',
        'Obligaciones por gastos pendientes de pago',
        null
      )
    );
  end if;

  select null::uuid as id, null::text as code, null::text as name
    into v_cash_account;

  if v_expense.payment_account_id is not null then
    select a.id, a.code, a.name
      into v_cash_account
      from public.accounts a
     where a.id = v_expense.payment_account_id;
  elsif v_expense.payment_method_id is not null then
    select a.id, a.code, a.name
      into v_cash_account
      from public.payment_methods pm
      join public.accounts a on a.id = pm.account_id
     where pm.id = v_expense.payment_method_id;
  end if;

  v_tax_account_id := public.ensure_account(
    v_expense.tenant_id,
    v_tax_account_code,
    v_tax_account_name,
    'asset',
    'currentAsset',
    'Crédito fiscal IVA soportado en compras',
    null
  );

  v_supplier := coalesce(nullif(v_expense.supplier_name, ''), 'Proveedor');
  v_document := coalesce(nullif(v_expense.document_number, ''), v_expense.expense_number);
  v_description := format('Gasto %s - %s', v_document, v_supplier);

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
    v_expense.tenant_id,
    public.get_next_document_number(v_expense.tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_expense.tenant_id, coalesce(v_expense.issue_date, now())),
    v_description,
    case when v_is_payroll then 'payroll' else 'purchase' end,
    'expenses',
    v_expense.expense_number,
    'posted',
    v_total,
    v_total,
    now(),
    now()
  );

  for v_line in
    select el.*
      from public.expense_lines el
     where el.expense_id = v_expense.id
     order by el.line_index, el.created_at
  loop
    v_line_count := v_line_count + 1;
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_expense.tenant_id,
      v_entry_id,
      v_line.account_id,
      v_line.account_code,
      v_line.account_name,
      coalesce(nullif(v_line.description, ''), v_description),
      coalesce(v_line.subtotal, 0),
      0,
      now(),
      now()
    );
  end loop;

  if v_line_count = 0 then
    if v_expense.category_id is not null then
      select a.id, a.code, a.name
        into v_default_account
        from public.expense_categories ec
        join public.accounts a on a.id = ec.default_account_id
       where ec.id = v_expense.category_id;
    end if;

    if not found or v_default_account.id is null then
      select public.ensure_account(
               v_expense.tenant_id,
               '5200',
               'Gastos Generales',
               'expense',
               'operatingExpense',
               'Gastos generales y administrativos',
               null
             ) as id,
             '5200' as code,
             'Gastos Generales' as name
        into v_default_account;
    end if;

    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_expense.tenant_id,
      v_entry_id,
      v_default_account.id,
      v_default_account.code,
      v_default_account.name,
      v_description,
      coalesce(v_expense.subtotal, v_total - coalesce(v_expense.tax_amount, 0)),
      0,
      now(),
      now()
    );
  end if;

  v_tax_total := coalesce(v_expense.tax_amount, 0);
  if v_tax_total <> 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_expense.tenant_id,
      v_entry_id,
      v_tax_account_id,
      v_tax_account_code,
      v_tax_account_name,
      format('IVA crédito gasto %s', v_document),
      v_tax_total,
      0,
      now(),
      now()
    );
  end if;

  if v_is_payroll then
    v_credit_account_id := v_liability_account_id;
    v_credit_account_code := v_liability_account_code;
    v_credit_account_name := v_liability_account_name;
  elsif lower(coalesce(v_expense.payment_status, 'pending')) = 'paid'
     and coalesce(v_expense.balance, 0) <= 0.01
     and v_cash_account.id is not null
     -- A payment kept on its own row has its own entry against the liability:
     -- it already took the money out of the account.
     and not exists (
       select 1 from public.expense_payments payment
        where payment.tenant_id = v_expense.tenant_id
          and payment.expense_id = v_expense.id
     ) then
    v_credit_account_id := v_cash_account.id;
    v_credit_account_code := v_cash_account.code;
    v_credit_account_name := v_cash_account.name;
  else
    v_credit_account_id := v_liability_account_id;
    select code, name
      into v_credit_account_code, v_credit_account_name
      from public.accounts
     where id = v_credit_account_id;
  end if;

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_expense.tenant_id,
    v_entry_id,
    v_credit_account_id,
    v_credit_account_code,
    v_credit_account_name,
    v_description,
    0,
    v_total,
    now(),
    now()
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_expense_payment_journal_entry_untraced(p_payment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_payment public.expense_payments%rowtype;
  v_expense public.expenses%rowtype;
  v_entry_id uuid := gen_random_uuid();
  v_exists boolean;
  v_liability_account_id uuid;
  v_liability_code text;
  v_liability_name text;
  v_cash_account record;
  v_description text;
  v_is_payroll boolean := false;
begin
  select payment.*
    into v_payment
    from public.expense_payments payment
   where payment.id = p_payment_id;

  if not found then
    return;
  end if;

  select expense.*
    into v_expense
    from public.expenses expense
   where expense.id = v_payment.expense_id
     and expense.tenant_id = v_payment.tenant_id;

  if not found then
    raise exception 'Expense payment parent is missing'
      using errcode = '23503';
  end if;

  if lower(coalesce(v_expense.posting_status, 'draft')) <> 'posted'
     or coalesce(v_payment.amount, 0) = 0 then
    return;
  end if;

  v_is_payroll := (
    v_expense.notes like 'Pago de salario%'
    or v_expense.notes like 'Salario:%'
    or v_expense.reference like 'Semana %'
  );

  select exists (
    select 1
    from public.journal_entries entry
    where entry.tenant_id = v_payment.tenant_id
      and entry.source_module = 'expense_payments'
      and (
        entry.source_reference = v_payment.id::text
        or entry.source_document_id = v_payment.id
      )
  ) into v_exists;

  if v_exists then
    perform public.delete_expense_payment_journal_entry_untraced(v_payment.id);
  end if;

  if v_is_payroll then
    v_liability_code := '2106';
    v_liability_name := 'Sueldos por Pagar';
  else
    v_liability_code := '2105';
    v_liability_name := 'Cuentas por Pagar - Gastos';
  end if;

  if v_expense.liability_account_id is not null then
    select account.id, account.code, account.name
      into v_liability_account_id, v_liability_code, v_liability_name
      from public.accounts account
     where account.id = v_expense.liability_account_id
       and account.tenant_id = v_expense.tenant_id;
  end if;

  if v_liability_account_id is null then
    v_liability_account_id := public.ensure_account(
      v_expense.tenant_id,
      v_liability_code,
      v_liability_name,
      'liability',
      'currentLiability',
      'Obligaciones por gastos pendientes de pago',
      null
    );
  end if;

  select null::uuid as id, null::text as code, null::text as name
    into v_cash_account;

  if v_payment.payment_account_id is not null then
    select account.id, account.code, account.name
      into v_cash_account
      from public.accounts account
     where account.id = v_payment.payment_account_id
       and account.tenant_id = v_payment.tenant_id;
  elsif v_payment.payment_method_id is not null then
    select account.id, account.code, account.name
      into v_cash_account
      from public.payment_methods method
      join public.accounts account
        on account.id = method.account_id
       and account.tenant_id = method.tenant_id
     where method.id = v_payment.payment_method_id
       and method.tenant_id = v_payment.tenant_id;
  end if;

  if v_cash_account.id is null then
    select account.id, account.code, account.name
      into v_cash_account
      from public.accounts account
     where account.tenant_id = v_payment.tenant_id
       and account.code = '1101'
     order by account.created_at, account.id
     limit 1;
  end if;

  if v_cash_account.id is null then
    raise exception 'Expense payment account is missing for tenant'
      using errcode = '23503';
  end if;

  v_description := format(
    'Pago gasto %s',
    coalesce(v_expense.expense_number, v_expense.id::text)
  );

  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type,
    source_module, source_reference, status, total_debit, total_credit,
    created_at, updated_at
  ) values (
    v_entry_id,
    v_expense.tenant_id,
    public.get_next_document_number(v_expense.tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_expense.tenant_id, coalesce(v_payment.payment_date, now())),
    v_description,
    'payment',
    'expense_payments',
    v_payment.id::text,
    'posted',
    v_payment.amount,
    v_payment.amount,
    now(),
    now()
  );

  insert into public.journal_lines (
    id, tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount, created_at, updated_at
  ) values (
    gen_random_uuid(),
    v_expense.tenant_id,
    v_entry_id,
    v_liability_account_id,
    v_liability_code,
    v_liability_name,
    v_description,
    v_payment.amount,
    0,
    now(),
    now()
  );

  insert into public.journal_lines (
    id, tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount, created_at, updated_at
  ) values (
    gen_random_uuid(),
    v_expense.tenant_id,
    v_entry_id,
    v_cash_account.id,
    v_cash_account.code,
    v_cash_account.name,
    v_description,
    0,
    v_payment.amount,
    now(),
    now()
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_payroll_advance_allocation_reversal_journal(p_reversal_allocation_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  reversal_allocation public.employee_advance_allocations%rowtype;
  original_allocation public.employee_advance_allocations%rowtype;
  original_journal public.journal_entries%rowtype;
  original_journal_count integer;
  journal_id_value uuid := gen_random_uuid();
  amount_value numeric(14,2);
  debit_value numeric(14,2);
  credit_value numeric(14,2);
  description_value text;
begin
  select allocation.*
  into reversal_allocation
  from public.employee_advance_allocations allocation
  where allocation.id = p_reversal_allocation_id;

  if not found or reversal_allocation.reversal_of_id is null then
    raise exception 'payroll_advance_reversal_not_found'
      using errcode = 'P0002';
  end if;

  select allocation.*
  into original_allocation
  from public.employee_advance_allocations allocation
  where allocation.id = reversal_allocation.reversal_of_id
    and allocation.tenant_id = reversal_allocation.tenant_id;

  if not found
     or original_allocation.advance_id <> reversal_allocation.advance_id
     or original_allocation.voucher_line_id <>
        reversal_allocation.voucher_line_id
     or reversal_allocation.amount <> -original_allocation.amount then
    raise exception 'payroll_advance_reversal_invalid_original'
      using errcode = '23514';
  end if;

  select count(*)::integer
  into original_journal_count
  from public.journal_entries journal_entry
  where journal_entry.tenant_id = reversal_allocation.tenant_id
    and journal_entry.source_module = 'employee_advance_allocations'
    and (
      journal_entry.source_reference = original_allocation.id::text
      or journal_entry.source_document_id = original_allocation.id
    );

  if original_journal_count <> 1 then
    raise exception 'payroll_advance_original_journal_is_ambiguous'
      using errcode = '55000';
  end if;

  select journal_entry.*
  into original_journal
  from public.journal_entries journal_entry
  where journal_entry.tenant_id = reversal_allocation.tenant_id
    and journal_entry.source_module = 'employee_advance_allocations'
    and (
      journal_entry.source_reference = original_allocation.id::text
      or journal_entry.source_document_id = original_allocation.id
    )
  for update;

  select
    round(coalesce(sum(line.debit_amount), 0), 2),
    round(coalesce(sum(line.credit_amount), 0), 2)
  into debit_value, credit_value
  from public.journal_lines line
  where line.tenant_id = reversal_allocation.tenant_id
    and line.entry_id = original_journal.id;

  amount_value := round(abs(reversal_allocation.amount), 2);
  if original_journal.status <> 'posted'
     or debit_value <> credit_value
     or debit_value <> amount_value
     or round(original_journal.total_debit, 2) <> amount_value
     or round(original_journal.total_credit, 2) <> amount_value then
    raise exception 'payroll_advance_original_journal_is_invalid'
      using errcode = '23514';
  end if;

  if exists (
    select 1
    from public.journal_entries journal_entry
    where journal_entry.tenant_id = reversal_allocation.tenant_id
      and journal_entry.source_module = 'employee_advance_allocations'
      and (
        journal_entry.source_reference = reversal_allocation.id::text
        or journal_entry.source_document_id = reversal_allocation.id
      )
  ) then
    raise exception 'payroll_advance_reversal_journal_already_exists'
      using errcode = '23505';
  end if;

  description_value := format(
    'Reversa de aplicación de anticipo · %s · %s',
    original_journal.entry_number,
    reversal_allocation.reversal_reason
  );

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
    operation_id,
    source_document_type,
    source_document_id,
    created_by,
    reversal_of_id,
    created_at,
    updated_at
  ) values (
    journal_id_value,
    reversal_allocation.tenant_id,
    public.get_next_document_number(
      reversal_allocation.tenant_id,
      'journal_entry'
    ),
    public.accounting_day_internal(reversal_allocation.tenant_id, reversal_allocation.applied_at),
    description_value,
    'payroll_reversal',
    'employee_advance_allocations',
    reversal_allocation.id::text,
    'posted',
    amount_value,
    amount_value,
    nullif(current_setting('app.inventory_operation_id', true), '')::uuid,
    'payroll_advance_allocation',
    reversal_allocation.id,
    auth.uid(),
    original_journal.id,
    statement_timestamp(),
    statement_timestamp()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  )
  select
    gen_random_uuid(),
    line.tenant_id,
    journal_id_value,
    line.account_id,
    line.account_code,
    line.account_name,
    description_value,
    line.credit_amount,
    line.debit_amount,
    statement_timestamp(),
    statement_timestamp()
  from public.journal_lines line
  where line.tenant_id = reversal_allocation.tenant_id
    and line.entry_id = original_journal.id
  order by line.id;

  return journal_id_value;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_payroll_expense_payment_reversal_journal(p_reversal_payment_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  reversal_payment public.expense_payments%rowtype;
  original_payment public.expense_payments%rowtype;
  original_journal public.journal_entries%rowtype;
  original_journal_count integer;
  journal_id_value uuid := gen_random_uuid();
  amount_value numeric(14,2);
  debit_value numeric(14,2);
  credit_value numeric(14,2);
  description_value text;
begin
  select payment.*
  into reversal_payment
  from public.expense_payments payment
  where payment.id = p_reversal_payment_id;

  if not found or reversal_payment.reversal_of_id is null then
    raise exception 'payroll_payment_reversal_not_found'
      using errcode = 'P0002';
  end if;

  select payment.*
  into original_payment
  from public.expense_payments payment
  where payment.id = reversal_payment.reversal_of_id
    and payment.tenant_id = reversal_payment.tenant_id;

  if not found
     or original_payment.expense_id <> reversal_payment.expense_id
     or reversal_payment.amount <> -original_payment.amount then
    raise exception 'payroll_payment_reversal_invalid_original'
      using errcode = '23514';
  end if;

  select count(*)::integer
  into original_journal_count
  from public.journal_entries journal_entry
  where journal_entry.tenant_id = reversal_payment.tenant_id
    and journal_entry.source_module = 'expense_payments'
    and (
      journal_entry.source_reference = original_payment.id::text
      or journal_entry.source_document_id = original_payment.id
    );

  if original_journal_count <> 1 then
    raise exception 'payroll_payment_original_journal_is_ambiguous'
      using errcode = '55000';
  end if;

  select journal_entry.*
  into original_journal
  from public.journal_entries journal_entry
  where journal_entry.tenant_id = reversal_payment.tenant_id
    and journal_entry.source_module = 'expense_payments'
    and (
      journal_entry.source_reference = original_payment.id::text
      or journal_entry.source_document_id = original_payment.id
    )
  for update;

  select
    round(coalesce(sum(line.debit_amount), 0), 2),
    round(coalesce(sum(line.credit_amount), 0), 2)
  into debit_value, credit_value
  from public.journal_lines line
  where line.tenant_id = reversal_payment.tenant_id
    and line.entry_id = original_journal.id;

  amount_value := round(abs(reversal_payment.amount), 2);
  if original_journal.status <> 'posted'
     or debit_value <> credit_value
     or debit_value <> amount_value
     or round(original_journal.total_debit, 2) <> amount_value
     or round(original_journal.total_credit, 2) <> amount_value then
    raise exception 'payroll_payment_original_journal_is_invalid'
      using errcode = '23514';
  end if;

  if exists (
    select 1
    from public.journal_entries journal_entry
    where journal_entry.tenant_id = reversal_payment.tenant_id
      and journal_entry.source_module = 'expense_payments'
      and (
        journal_entry.source_reference = reversal_payment.id::text
        or journal_entry.source_document_id = reversal_payment.id
      )
  ) then
    raise exception 'payroll_payment_reversal_journal_already_exists'
      using errcode = '23505';
  end if;

  description_value := format(
    'Reversa de pago de nómina · %s · %s',
    original_journal.entry_number,
    reversal_payment.reversal_reason
  );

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
    operation_id,
    source_document_type,
    source_document_id,
    created_by,
    reversal_of_id,
    created_at,
    updated_at
  ) values (
    journal_id_value,
    reversal_payment.tenant_id,
    public.get_next_document_number(
      reversal_payment.tenant_id,
      'journal_entry'
    ),
    public.accounting_day_internal(reversal_payment.tenant_id, reversal_payment.payment_date),
    description_value,
    'payment_reversal',
    'expense_payments',
    reversal_payment.id::text,
    'posted',
    amount_value,
    amount_value,
    nullif(current_setting('app.inventory_operation_id', true), '')::uuid,
    'expense_payment',
    reversal_payment.id,
    auth.uid(),
    original_journal.id,
    statement_timestamp(),
    statement_timestamp()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  )
  select
    gen_random_uuid(),
    line.tenant_id,
    journal_id_value,
    line.account_id,
    line.account_code,
    line.account_name,
    description_value,
    line.credit_amount,
    line.debit_amount,
    statement_timestamp(),
    statement_timestamp()
  from public.journal_lines line
  where line.tenant_id = reversal_payment.tenant_id
    and line.entry_id = original_journal.id
  order by line.id;

  return journal_id_value;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_credit_note(p_purchase_invoice_id uuid, p_lines jsonb, p_issue_date timestamp with time zone, p_reason_code text, p_reason text, p_supplier_credit_note_number text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_actor_id uuid := auth.uid();
  v_mode text := 'disabled';
  v_invoice public.purchase_invoices%rowtype;
  v_existing public.purchase_credit_notes%rowtype;
  v_note_id uuid := gen_random_uuid();
  v_operation_id uuid := gen_random_uuid();
  v_journal_id uuid := gen_random_uuid();
  v_note_number text;
  v_request jsonb;
  v_index integer;
  v_item jsonb;
  v_source_key text;
  v_product_id uuid;
  v_treatment text;
  v_disposition text;
  v_return_line_id uuid;
  v_return_line record;
  v_original_qty integer;
  v_credit_qty integer;
  v_allocated_net numeric(12,2);
  v_allocated_tax numeric(12,2);
  v_previous_qty integer;
  v_previous_net numeric(12,2);
  v_previous_tax numeric(12,2);
  v_credit_net numeric(12,2);
  v_credit_tax numeric(12,2);
  v_total_net numeric(12,2) := 0;
  v_total_tax numeric(12,2) := 0;
  v_inventory_net numeric(12,2) := 0;
  v_supplier_claim_net numeric(12,2) := 0;
  v_consumable_net numeric(12,2) := 0;
  v_return_previously_credited integer;
  v_inventory_account uuid;
  v_consumable_account uuid;
  v_tax_account uuid;
  v_payable_account uuid;
  v_supplier_claim_account uuid;
  v_description text;
begin
  if v_actor_id is null or v_tenant_id is null then raise exception 'Authenticated employee tenant is required'; end if;
  if p_issue_date is null then raise exception 'Purchase credit note issue date is required'; end if;
  if nullif(btrim(p_reason_code), '') is null or nullif(btrim(p_reason), '') is null then
    raise exception 'Purchase credit note reason code and explanation are required';
  end if;
  if nullif(btrim(p_idempotency_key), '') is null then raise exception 'Purchase credit note idempotency key is required'; end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then raise exception 'Purchase credit note requires at least one line'; end if;

  select * into v_existing from public.purchase_credit_notes
  where tenant_id = v_tenant_id and idempotency_key = btrim(p_idempotency_key);
  if found then
    if v_existing.purchase_invoice_id <> p_purchase_invoice_id then raise exception 'Idempotency key belongs to a different purchase invoice'; end if;
    return jsonb_build_object('purchase_credit_note_id', v_existing.id, 'operation_id', v_existing.operation_id, 'credit_note_number', v_existing.credit_note_number, 'replayed', true);
  end if;
  select coalesce(setting.control_mode, 'disabled') into v_mode
  from (select 1) seed left join public.purchase_credit_note_control_settings setting on setting.tenant_id = v_tenant_id;
  if v_mode <> 'enforce' then raise exception 'Purchase credit note workflow is not active for this tenant'; end if;

  select * into v_invoice from public.purchase_invoices
  where id = p_purchase_invoice_id and tenant_id = v_tenant_id for update;
  if not found then raise exception 'Purchase invoice not found for current tenant'; end if;
  if v_invoice.status not in ('confirmed', 'received', 'paid') then raise exception 'Purchase invoice must be posted before crediting'; end if;

  insert into public.inventory_accounting_operations (
    id, tenant_id, operation_key, source_channel, action, document_type,
    document_id, actor_id, executor, old_status, new_status, context
  ) values (
    v_operation_id, v_tenant_id,
    format('purchase_credit_note:%s:%s', p_purchase_invoice_id, btrim(p_idempotency_key)),
    'purchase_credit_note', 'create', 'purchase_credit_note', v_note_id,
    v_actor_id, 'database_command', v_invoice.status, v_invoice.status,
    jsonb_build_object('purchase_invoice_id', v_invoice.id, 'stock_effect', 'none', 'official_dte_status', 'internal')
  );
  perform public.append_inventory_accounting_checkpoint(v_operation_id, 'accepted', 'started', 'purchase_invoice', v_invoice.id, jsonb_build_object('line_count', jsonb_array_length(p_lines)));
  v_note_number := public.get_next_document_number(v_tenant_id, 'purchase_credit_note', 'NCC');

  create temporary table if not exists pg_temp.purchase_credit_note_work (
    source_line_key text, source_line_index integer, product_id uuid,
    product_name text, product_sku text, purchase_treatment text,
    disposition text, supplier_return_line_id uuid, credited_quantity integer,
    original_quantity integer, original_allocated_net numeric(12,2),
    original_allocated_tax numeric(12,2), net_amount numeric(12,2),
    tax_amount numeric(12,2), line_snapshot jsonb
  ) on commit drop;
  truncate pg_temp.purchase_credit_note_work;

  for v_request in select value from jsonb_array_elements(p_lines) loop
    v_index := nullif(v_request->>'line_index', '')::integer;
    if v_index is null or v_index < 0 or v_index >= jsonb_array_length(v_invoice.items) then raise exception 'Invalid purchase invoice line index %', v_index; end if;
    v_item := v_invoice.items->v_index;
    v_source_key := coalesce(nullif(v_item->>'line_id',''), nullif(v_item->>'id',''), md5(v_invoice.id::text || ':' || v_index::text || ':' || coalesce(v_item->>'product_id','')));
    if exists(select 1 from pg_temp.purchase_credit_note_work where source_line_key = v_source_key) then raise exception 'Duplicate purchase credit note line'; end if;
    v_product_id := nullif(v_item->>'product_id','')::uuid;
    v_treatment := coalesce(nullif(v_item->>'purchase_treatment',''), 'inventory');
    if v_treatment not in ('inventory','workshop_consumable') then raise exception 'Unsupported purchase treatment for credit note'; end if;
    select original_quantity,original_allocated_net,original_allocated_tax
    into v_original_qty,v_allocated_net,v_allocated_tax
    from public.purchase_credit_note_line_balance_view
    where tenant_id=v_tenant_id and purchase_invoice_id=v_invoice.id and source_line_index=v_index;
    if not found then raise exception 'Purchase credit source line allocation not found'; end if;

    select coalesce(sum(line.credited_quantity),0), coalesce(sum(line.net_amount),0), coalesce(sum(line.tax_amount),0)
    into v_previous_qty, v_previous_net, v_previous_tax
    from public.purchase_credit_note_lines line join public.purchase_credit_notes note on note.id = line.purchase_credit_note_id
    where line.tenant_id = v_tenant_id and line.purchase_invoice_id = v_invoice.id
      and line.source_line_key = v_source_key and note.status = 'posted';
    v_credit_qty := coalesce(nullif(v_request->>'credited_quantity','')::integer,0);
    if v_credit_qty < 0 or v_credit_qty + v_previous_qty > v_original_qty then raise exception 'Purchase credit quantity exceeds original line balance'; end if;
    v_credit_net := coalesce(nullif(v_request->>'net_amount','')::numeric,
      case when v_original_qty > 0 then public.clp_round(v_allocated_net * v_credit_qty / v_original_qty) else 0 end);
    v_credit_tax := coalesce(nullif(v_request->>'tax_amount','')::numeric,
      case when v_allocated_net > 0 then public.clp_round(v_allocated_tax * v_credit_net / v_allocated_net) else 0 end);
    if v_credit_net <> public.clp_round(v_credit_net) or v_credit_tax <> public.clp_round(v_credit_tax) or v_credit_net < 0 or v_credit_tax < 0 or v_credit_net + v_credit_tax <= 0 then raise exception 'Purchase credit note amounts must be positive whole CLP'; end if;
    if v_previous_net + v_credit_net > v_allocated_net or v_previous_tax + v_credit_tax > v_allocated_tax then raise exception 'Purchase credit amount exceeds original line balance'; end if;

    v_disposition := coalesce(nullif(v_request->>'disposition',''), 'financial_only');
    v_return_line_id := nullif(v_request->>'supplier_return_line_id','')::uuid;
    if v_disposition = 'supplier_return' then
      if v_return_line_id is null or v_credit_qty <= 0 then raise exception 'Supplier-return credit requires a returned receipt line and quantity'; end if;
      select return_line.*, supplier_return.status return_status into v_return_line
      from public.purchase_supplier_return_lines return_line
      join public.purchase_supplier_returns supplier_return on supplier_return.id = return_line.supplier_return_id
      where return_line.id = v_return_line_id and return_line.tenant_id = v_tenant_id
        and supplier_return.purchase_invoice_id = v_invoice.id and return_line.source_line_key = v_source_key;
      if not found or v_return_line.return_status <> 'posted' then raise exception 'Posted supplier return line not found for credited invoice line'; end if;
      select coalesce(sum(line.credited_quantity),0) into v_return_previously_credited
      from public.purchase_credit_note_lines line join public.purchase_credit_notes note on note.id = line.purchase_credit_note_id
      where line.supplier_return_line_id = v_return_line_id and note.status = 'posted';
      if v_return_previously_credited + v_credit_qty > v_return_line.returned_quantity then raise exception 'Credit quantity exceeds linked supplier return quantity'; end if;
    elsif v_disposition <> 'financial_only' or v_return_line_id is not null then
      raise exception 'Invalid purchase credit note disposition';
    end if;

    insert into pg_temp.purchase_credit_note_work values (
      v_source_key, v_index, v_product_id, coalesce(v_item->>'product_name','Producto'), v_item->>'product_sku', v_treatment,
      v_disposition, v_return_line_id, v_credit_qty, v_original_qty, v_allocated_net, v_allocated_tax,
      v_credit_net, v_credit_tax, v_item
    );
    v_total_net := v_total_net + v_credit_net; v_total_tax := v_total_tax + v_credit_tax;
    if v_treatment = 'workshop_consumable' then
      v_consumable_net := v_consumable_net + v_credit_net;
    elsif v_disposition = 'supplier_return' then
      v_supplier_claim_net := v_supplier_claim_net + v_credit_net;
    else
      v_inventory_net := v_inventory_net + v_credit_net;
    end if;
  end loop;

  if v_total_net + v_total_tax > public.clp_round(v_invoice.total - coalesce(v_invoice.credited_amount,0)) then raise exception 'Purchase credit note exceeds remaining invoice amount'; end if;
  v_description := format('Nota de crédito compra %s - factura %s', v_note_number, v_invoice.invoice_number);
  v_inventory_account := public.ensure_account(v_tenant_id,'1105','Inventarios','asset','currentAsset','Valor del inventario de productos',null);
  v_consumable_account := public.ensure_account(v_tenant_id,'5101','Consumibles de Taller','expense','costOfGoodsSold','Materiales y consumibles de taller',null);
  v_tax_account := public.ensure_account(v_tenant_id,'2120','IVA Crédito Fiscal','asset','currentAsset','IVA pagado en compras, recuperable',null);
  v_payable_account := public.ensure_account(v_tenant_id,'2101','Cuentas por Pagar Proveedores','liability','currentLiability','Obligaciones con proveedores',null);
  v_supplier_claim_account := public.ensure_account(v_tenant_id,'1145','Reclamos a Proveedores','asset','currentAsset','Mercadería devuelta pendiente de nota de crédito o reembolso',null);

  insert into public.journal_entries (
    id, tenant_id, entry_number, entry_date, description, type, source_module,
    source_reference, status, total_debit, total_credit, operation_id,
    source_document_type, source_document_id, created_by, created_at, updated_at
  ) values (
    v_journal_id, v_tenant_id, public.get_next_document_number(v_tenant_id,'journal_entry'), public.accounting_day_internal(v_tenant_id, p_issue_date),
    v_description, 'credit_note', 'purchase_credit_notes', v_note_id::text, 'posted',
    v_total_net + v_total_tax, v_total_net + v_total_tax, v_operation_id,
    'purchase_credit_note', v_note_id, v_actor_id, clock_timestamp(), clock_timestamp()
  );
  insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)
  values (gen_random_uuid(),v_tenant_id,v_journal_id,v_payable_account,'2101','Cuentas por Pagar Proveedores',v_description,v_total_net+v_total_tax,0,now(),now());
  if v_inventory_net > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,v_inventory_account,'1105','Inventarios',v_description,0,v_inventory_net,now(),now()); end if;
  if v_consumable_net > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,v_consumable_account,'5101','Consumibles de Taller',v_description,0,v_consumable_net,now(),now()); end if;
  if v_supplier_claim_net > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,v_supplier_claim_account,'1145','Reclamos a Proveedores',v_description,0,v_supplier_claim_net,now(),now()); end if;
  if v_total_tax > 0 then insert into public.journal_lines (id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at) values (gen_random_uuid(),v_tenant_id,v_journal_id,v_tax_account,'2120','IVA Crédito Fiscal',v_description,0,v_total_tax,now(),now()); end if;

  insert into public.purchase_credit_notes (
    id,tenant_id,purchase_invoice_id,credit_note_number,supplier_credit_note_number,issue_date,
    reason_code,reason,net_amount,tax_amount,total_amount,idempotency_key,operation_id,journal_entry_id,created_by
  ) values (
    v_note_id,v_tenant_id,v_invoice.id,v_note_number,nullif(btrim(p_supplier_credit_note_number),''),p_issue_date,
    btrim(p_reason_code),btrim(p_reason),v_total_net,v_total_tax,v_total_net+v_total_tax,btrim(p_idempotency_key),v_operation_id,v_journal_id,v_actor_id
  );
  insert into public.purchase_credit_note_lines (
    tenant_id,purchase_credit_note_id,purchase_invoice_id,source_line_key,source_line_index,product_id,product_name,product_sku,
    purchase_treatment,disposition,supplier_return_line_id,credited_quantity,original_quantity,original_allocated_net,
    original_allocated_tax,net_amount,tax_amount,total_amount,line_snapshot
  ) select v_tenant_id,v_note_id,v_invoice.id,source_line_key,source_line_index,product_id,product_name,product_sku,
    purchase_treatment,disposition,supplier_return_line_id,credited_quantity,original_quantity,original_allocated_net,
    original_allocated_tax,net_amount,tax_amount,net_amount+tax_amount,line_snapshot from pg_temp.purchase_credit_note_work;

  perform public.recalculate_purchase_invoice_settlement(v_invoice.id);
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'inventory_applied','completed','purchase_credit_note',v_note_id,jsonb_build_object('movement_count',0,'stock_effect','none'));
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'journal_posted','completed','journal_entry',v_journal_id,jsonb_build_object('debit',v_total_net+v_total_tax,'credit',v_total_net+v_total_tax));
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'invariants_verified','completed','purchase_credit_note',v_note_id,jsonb_build_object('balanced_journal',true,'official_dte_status','internal'));
  update public.inventory_accounting_operations set outcome='completed',completed_at=clock_timestamp(),after_snapshot=jsonb_build_object('purchase_credit_note_id',v_note_id,'total',v_total_net+v_total_tax) where id=v_operation_id;
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'completed','completed','purchase_credit_note',v_note_id,jsonb_build_object('credit_note_number',v_note_number));
  return jsonb_build_object('purchase_credit_note_id',v_note_id,'operation_id',v_operation_id,'credit_note_number',v_note_number,'replayed',false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_invoice_journal_entry(p_invoice purchase_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_exists boolean;
  v_entry_id uuid := gen_random_uuid();
  v_inventory_account_id uuid;
  v_workshop_consumables_account_id uuid;
  v_iva_account_id uuid;
  v_payable_account_id uuid;
  v_description text;
  v_items jsonb := '[]'::jsonb;
  v_item record;
  v_inventory_subtotal numeric(12,2) := 0;
  v_workshop_subtotal numeric(12,2) := 0;
  v_total_item_subtotal numeric(12,2) := 0;
  v_scaled_subtotal numeric(12,2) := 0;
  v_subtotal_delta numeric(12,2) := 0;
begin
  raise notice '🔵 START create_purchase_invoice_journal_entry for invoice %', p_invoice.id;

  if p_invoice.id is null then
    raise notice '❌ Invoice ID is null, returning';
    return;
  end if;

  raise notice '✅ Invoice ID: %, tenant_id: %', p_invoice.id, p_invoice.tenant_id;

  select exists (
    select 1
    from public.journal_entries
    where source_module = 'purchase_invoices'
      and source_reference = p_invoice.invoice_number
      and tenant_id = p_invoice.tenant_id
  ) into v_exists;

  if v_exists then
    raise notice '⚠️ Entry already exists for invoice %, skipping', p_invoice.id;
    return;
  end if;

  raise notice '✅ No existing entry found, proceeding...';

  v_inventory_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '1105',
    'Inventarios',
    'asset',
    'currentAsset',
    'Valor del inventario de productos',
    null
  );

  v_workshop_consumables_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '5101',
    'Consumibles de Taller',
    'expense',
    'costOfGoodsSold',
    'Materiales y consumibles de uso rápido aplicados directamente en el taller',
    null
  );

  v_iva_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '2120',
    'IVA Crédito Fiscal',
    'asset',
    'currentAsset',
    'IVA pagado en compras, recuperable',
    null
  );

  v_payable_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '2101',
    'Cuentas por Pagar Proveedores',
    'liability',
    'currentLiability',
    'Obligaciones con proveedores',
    null
  );

  v_description := format('Factura compra %s - %s',
    p_invoice.invoice_number,
    coalesce(p_invoice.supplier_name, 'Proveedor')
  );

  v_items := coalesce(p_invoice.items, '[]'::jsonb);

  for v_item in
    select
      coalesce(nullif(item->>'purchase_treatment', ''), 'inventory')::text as purchase_treatment,
      greatest(
        (coalesce((item->>'quantity')::numeric, 0) *
         coalesce((item->>'unit_cost')::numeric, 0)) -
        coalesce((item->>'discount')::numeric, 0),
        0
      )::numeric(12,2) as line_subtotal
    from jsonb_array_elements(v_items) as item
  loop
    if coalesce(v_item.line_subtotal, 0) <= 0 then
      continue;
    end if;

    v_total_item_subtotal := v_total_item_subtotal + v_item.line_subtotal;

    if v_item.purchase_treatment = 'workshop_consumable' then
      v_workshop_subtotal := v_workshop_subtotal + v_item.line_subtotal;
    else
      v_inventory_subtotal := v_inventory_subtotal + v_item.line_subtotal;
    end if;
  end loop;

  v_scaled_subtotal := coalesce(p_invoice.subtotal, 0);

  if v_total_item_subtotal <= 0 then
    v_inventory_subtotal := v_scaled_subtotal;
    v_workshop_subtotal := 0;
  elsif abs(v_total_item_subtotal - v_scaled_subtotal) > 0.01 then
    v_inventory_subtotal := round(
      (v_inventory_subtotal / v_total_item_subtotal) * v_scaled_subtotal,
      2
    );
    v_workshop_subtotal := round(
      (v_workshop_subtotal / v_total_item_subtotal) * v_scaled_subtotal,
      2
    );

    v_subtotal_delta := round(
      v_scaled_subtotal - v_inventory_subtotal - v_workshop_subtotal,
      2
    );

    if v_subtotal_delta <> 0 then
      if v_inventory_subtotal >= v_workshop_subtotal then
        v_inventory_subtotal := v_inventory_subtotal + v_subtotal_delta;
      else
        v_workshop_subtotal := v_workshop_subtotal + v_subtotal_delta;
      end if;
    end if;
  end if;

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
    p_invoice.tenant_id,
    public.get_next_document_number(p_invoice.tenant_id, 'journal_entry'),
    public.accounting_day_internal(p_invoice.tenant_id, coalesce(p_invoice.date, now())),
    v_description,
    'purchase',
    'purchase_invoices',
    p_invoice.invoice_number,
    'posted',
    p_invoice.total,
    p_invoice.total,
    now(),
    now()
  );

  if v_inventory_subtotal > 0 then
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
      p_invoice.tenant_id,
      '1105',
      'Inventarios',
      v_description,
      v_inventory_subtotal,
      0,
      now(),
      now()
    );
  end if;

  if v_workshop_subtotal > 0 then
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
      v_workshop_consumables_account_id,
      p_invoice.tenant_id,
      '5101',
      'Consumibles de Taller',
      v_description,
      v_workshop_subtotal,
      0,
      now(),
      now()
    );
  end if;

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
    v_iva_account_id,
    p_invoice.tenant_id,
    '2120',
    'IVA Crédito Fiscal',
    v_description,
    p_invoice.tax,
    0,
    now(),
    now()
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
    v_payable_account_id,
    p_invoice.tenant_id,
    '2101',
    'Cuentas por Pagar Proveedores',
    v_description,
    0,
    p_invoice.total,
    now(),
    now()
  );

  raise notice '✅ Journal entry created successfully for invoice %', p_invoice.id;
  raise notice '🎉 DONE - Entry ID: %, Total: %', v_entry_id, p_invoice.total;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_payment_journal_entry(p_payment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_payment record;
  v_invoice record;
  v_entry_id uuid := gen_random_uuid();
  v_exists boolean;
  v_payment_method record;
  v_cash_account_id uuid;
  v_cash_account_code text;
  v_cash_account_name text;
  v_payable_account_id uuid;
  v_payable_account_code text := '2101';
  v_payable_account_name text := 'Cuentas por Pagar Proveedores';
  v_description text;
  v_tenant_id uuid;
begin
  select id, invoice_id, amount, date, payment_method_id, tenant_id, deleted_at
    into v_payment
    from public.purchase_payments
   where id = p_payment_id;

  if not found or v_payment.invoice_id is null or v_payment.deleted_at is not null then
    return;
  end if;

  v_tenant_id := v_payment.tenant_id;

  if v_tenant_id is null then
    raise warning 'create_purchase_payment_journal_entry: No tenant_id on payment %, skipping', v_payment.id;
    return;
  end if;

  select exists (
           select 1
             from public.journal_entries
            where tenant_id = v_tenant_id
              and source_module = 'purchase_payments'
              and source_reference = v_payment.id::text
        )
    into v_exists;

  if v_exists then
    return;
  end if;

  select id,
         invoice_number,
         supplier_name,
         total
    into v_invoice
    from public.purchase_invoices
   where id = v_payment.invoice_id;

  if not found then
    return;
  end if;

  select pm.id, pm.code, pm.name, a.id as account_id, a.code as account_code, a.name as account_name
    into v_payment_method
    from public.payment_methods pm
    join public.accounts a on a.id = pm.account_id
   where pm.id = v_payment.payment_method_id;

  if not found then
    raise exception 'Payment method not found for payment %', v_payment.id;
  end if;

  v_cash_account_id := v_payment_method.account_id;
  v_cash_account_code := v_payment_method.account_code;
  v_cash_account_name := v_payment_method.account_name;

  v_payable_account_id := public.ensure_account(
    v_tenant_id,
    v_payable_account_code,
    v_payable_account_name,
    'liability',
    'currentLiability',
    'Cuentas por pagar a proveedores',
    null
  );

  v_description := format('Pago factura compra %s - %s',
    coalesce(v_invoice.invoice_number, v_invoice.id::text),
    v_payment_method.name
  );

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
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_tenant_id, coalesce(v_payment.date, now())),
    v_description,
    'payment',
    'purchase_payments',
    v_payment.id::text,
    'posted',
    v_payment.amount,
    v_payment.amount,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_payable_account_id,
    v_payable_account_code,
    v_payable_account_name,
    v_description,
    v_payment.amount,
    0,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_cash_account_id,
    v_cash_account_code,
    v_cash_account_name,
    v_description,
    0,
    v_payment.amount,
    now(),
    now()
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_supplier_refund(p_purchase_credit_note_id uuid, p_refunded_at timestamp with time zone, p_payment_method_id uuid, p_amount numeric, p_reference text, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_mode text:='disabled';v_note public.purchase_credit_notes%rowtype;v_invoice public.purchase_invoices%rowtype;v_existing public.purchase_supplier_refunds%rowtype;v_method record;v_used numeric;v_available numeric;v_refund uuid:=gen_random_uuid();v_op uuid:=gen_random_uuid();v_journal uuid:=gen_random_uuid();v_number text;v_desc text;v_ap uuid;
begin
 if v_actor is null or v_tenant is null then raise exception'Authenticated employee tenant is required';end if;
 if p_refunded_at is null or p_refunded_at>clock_timestamp()+interval'5 minutes'then raise exception'Valid refund date is required and cannot be in the future';end if;
 if p_amount is null or p_amount<=0 or p_amount<>trunc(p_amount)then raise exception'Refund amount must be positive whole CLP';end if;
 if nullif(btrim(p_reference),'')is null or nullif(btrim(p_reason),'')is null or nullif(btrim(p_idempotency_key),'')is null then raise exception'Refund reference, reason, and idempotency key are required';end if;
 select * into v_existing from public.purchase_supplier_refunds where tenant_id=v_tenant and idempotency_key=btrim(p_idempotency_key);if found then if v_existing.purchase_credit_note_id<>p_purchase_credit_note_id then raise exception'Idempotency key belongs to another purchase credit note';end if;return jsonb_build_object('refund_id',v_existing.id,'operation_id',v_existing.operation_id,'refund_number',v_existing.refund_number,'replayed',true);end if;
 select coalesce(control_mode,'disabled')into v_mode from public.purchase_supplier_refund_control_settings where tenant_id=v_tenant;if not found then v_mode:='disabled';end if;if v_mode<>'enforce'then raise exception'Purchase credit settlement is not active for this tenant';end if;
 select * into v_note from public.purchase_credit_notes where id=p_purchase_credit_note_id and tenant_id=v_tenant for update;if not found or v_note.status<>'posted'then raise exception'Posted purchase credit note not found';end if;
 select * into v_invoice from public.purchase_invoices where id=v_note.purchase_invoice_id and tenant_id=v_tenant for update;if not found then raise exception'Purchase invoice not found';end if;
 select method.*,account.code account_code,account.name account_name into v_method from public.payment_methods method join public.accounts account on account.id=method.account_id and account.tenant_id=method.tenant_id where method.id=p_payment_method_id and method.tenant_id=v_tenant and method.is_active;if not found then raise exception'Active refund payment method not found';end if;
 select public.clp_round(coalesce(sum(amount),0))into v_used from public.purchase_supplier_refunds where purchase_credit_note_id=v_note.id and status='posted';v_available:=least(v_note.total_amount-v_used,v_invoice.supplier_credit_balance);if p_amount>v_available then raise exception'Refund exceeds available supplier credit balance: %',v_available;end if;
 v_number:=public.get_next_document_number(v_tenant,'purchase_supplier_refund','RP');v_desc:=format('Reembolso proveedor %s - %s',v_number,v_note.credit_note_number);v_ap:=public.ensure_account(v_tenant,'2101','Cuentas por Pagar Proveedores','liability','currentLiability','Cuentas por pagar a proveedores',null);
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,context)values(v_op,v_tenant,format('purchase_supplier_refund:%s:%s',v_note.id,btrim(p_idempotency_key)),'purchase_supplier_refund','create','purchase_supplier_refund',v_refund,v_actor,'database_command',jsonb_build_object('purchase_invoice_id',v_invoice.id,'purchase_credit_note_id',v_note.id,'amount',p_amount,'external_transfer_executed_by_erp',false));
 perform public.append_inventory_accounting_checkpoint(v_op,'accepted','started','purchase_credit_note',v_note.id,jsonb_build_object('amount',p_amount,'reference',btrim(p_reference)));
 insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by)values(v_journal,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, p_refunded_at),v_desc,'refund','purchase_supplier_refunds',v_refund::text,'posted',p_amount,p_amount,v_op,'purchase_supplier_refund',v_refund,v_actor);
 insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount)values(gen_random_uuid(),v_tenant,v_journal,v_method.account_id,v_method.account_code,v_method.account_name,v_desc,p_amount,0),(gen_random_uuid(),v_tenant,v_journal,v_ap,'2101','Cuentas por Pagar Proveedores',v_desc,0,p_amount);
 insert into public.purchase_supplier_refunds(id,tenant_id,purchase_invoice_id,purchase_credit_note_id,refund_number,refunded_at,payment_method_id,amount,reference,reason,idempotency_key,operation_id,journal_entry_id,created_by)values(v_refund,v_tenant,v_invoice.id,v_note.id,v_number,p_refunded_at,p_payment_method_id,p_amount,btrim(p_reference),btrim(p_reason),btrim(p_idempotency_key),v_op,v_journal,v_actor);
 perform public.recalculate_purchase_invoice_settlement(v_invoice.id);perform public.append_inventory_accounting_checkpoint(v_op,'inventory_applied','completed','purchase_supplier_refund',v_refund,jsonb_build_object('movement_count',0));perform public.append_inventory_accounting_checkpoint(v_op,'journal_posted','completed','journal_entry',v_journal,jsonb_build_object('amount',p_amount,'balanced',true));
 update public.inventory_accounting_operations set after_snapshot=jsonb_build_object('refund_id',v_refund,'invoice_credit_balance',(select supplier_credit_balance from public.purchase_invoices where id=v_invoice.id))where id=v_op;
 perform public.complete_inventory_accounting_operation(v_op,v_tenant,jsonb_build_object('refund_id',v_refund,'refund_number',v_number));
 return jsonb_build_object('refund_id',v_refund,'operation_id',v_op,'refund_number',v_number,'replayed',false);
end;$function$;

CREATE OR REPLACE FUNCTION public.create_sales_credit_note(p_sales_invoice_id uuid, p_lines jsonb, p_issue_date timestamp with time zone, p_reason_code text, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_mode text:='disabled';v_invoice public.sales_invoices%rowtype;v_existing public.sales_credit_notes%rowtype;
 v_note uuid:=gen_random_uuid();v_operation uuid:=gen_random_uuid();v_journal uuid:=gen_random_uuid();v_number text;v_req jsonb;v_idx integer;v_bal record;v_qty integer;v_net numeric;v_tax numeric;v_cost numeric;v_prevq integer;v_prevnet numeric;v_prevtax numeric;v_disposition text;v_return_line uuid;v_return record;v_used integer;
 v_totalnet numeric:=0;v_totaltax numeric:=0;v_totalcost numeric:=0;v_ar uuid;v_revenue uuid;v_taxacct uuid;v_inventory uuid;v_cogs uuid;v_description text;
begin
 if v_actor is null or v_tenant is null then raise exception'Authenticated employee tenant is required';end if;if p_issue_date is null or nullif(btrim(p_reason_code),'')is null or nullif(btrim(p_reason),'')is null or nullif(btrim(p_idempotency_key),'')is null then raise exception'Sales credit note date, reason, and idempotency key are required';end if;
 if jsonb_typeof(p_lines)<>'array'or jsonb_array_length(p_lines)=0 then raise exception'Sales credit note requires at least one line';end if;
 select * into v_existing from public.sales_credit_notes where tenant_id=v_tenant and idempotency_key=btrim(p_idempotency_key);if found then if v_existing.sales_invoice_id<>p_sales_invoice_id then raise exception'Idempotency key belongs to another sales invoice';end if;return jsonb_build_object('sales_credit_note_id',v_existing.id,'operation_id',v_existing.operation_id,'credit_note_number',v_existing.credit_note_number,'replayed',true);end if;
 select coalesce(control_mode,'disabled')into v_mode from public.sales_credit_note_control_settings where tenant_id=v_tenant;if not found then v_mode:='disabled';end if;if v_mode<>'enforce'then raise exception'Sales credit note workflow is not active for this tenant';end if;
 select * into v_invoice from public.sales_invoices where id=p_sales_invoice_id and tenant_id=v_tenant for update;if not found then raise exception'Sales invoice not found';end if;if lower(v_invoice.status)in('draft','borrador','cancelled','cancelado','cancelada','anulado','anulada')then raise exception'Sales invoice must be posted before crediting';end if;
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,old_status,new_status,context)values(v_operation,v_tenant,format('sales_credit_note:%s:%s',p_sales_invoice_id,btrim(p_idempotency_key)),'sales_credit_note','create','sales_credit_note',v_note,v_actor,'database_command',v_invoice.status,v_invoice.status,jsonb_build_object('stock_effect','none','official_dte_status','internal'));
 v_number:=public.get_next_document_number(v_tenant,'sales_credit_note','NCV');
 create temporary table if not exists pg_temp.sales_credit_work(source_line_key text,source_line_index integer,product_id uuid,product_name text,product_sku text,disposition text,sales_return_line_id uuid,credited_quantity integer,original_quantity integer,original_allocated_net numeric,original_allocated_tax numeric,net_amount numeric,tax_amount numeric,cost_amount numeric,line_snapshot jsonb)on commit drop;truncate pg_temp.sales_credit_work;
 for v_req in select value from jsonb_array_elements(p_lines)loop
  v_idx:=nullif(v_req->>'line_index','')::integer;select * into v_bal from public.sales_credit_note_line_balance_view where tenant_id=v_tenant and sales_invoice_id=v_invoice.id and source_line_index=v_idx;if not found then raise exception'Invalid sales credit line';end if;
  if exists(select 1 from pg_temp.sales_credit_work where source_line_key=v_bal.source_line_key)then raise exception'Duplicate sales credit line';end if;
  v_qty:=coalesce(nullif(v_req->>'credited_quantity','')::integer,0);if v_qty<0 or v_qty>v_bal.remaining_quantity then raise exception'Sales credit quantity exceeds original line balance';end if;
  v_net:=coalesce(nullif(v_req->>'net_amount','')::numeric,case when v_bal.original_quantity>0 then public.clp_round(v_bal.original_allocated_net*v_qty/v_bal.original_quantity)else 0 end);
  v_tax:=coalesce(nullif(v_req->>'tax_amount','')::numeric,case when v_bal.original_allocated_net>0 then public.clp_round(v_bal.original_allocated_tax*v_net/v_bal.original_allocated_net)else 0 end);
  if v_net<>public.clp_round(v_net)or v_tax<>public.clp_round(v_tax)or v_net<0 or v_tax<0 or v_net+v_tax<=0 or v_net>v_bal.remaining_net or v_tax>v_bal.remaining_tax then raise exception'Sales credit amount exceeds original line balance or is not whole CLP';end if;
  v_disposition:=coalesce(nullif(v_req->>'disposition',''),'financial_only');v_return_line:=nullif(v_req->>'sales_return_line_id','')::uuid;v_cost:=0;
  if v_disposition='sales_return'then
   select line.*,header.status return_status into v_return from public.sales_return_lines line join public.sales_returns header on header.id=line.sales_return_id where line.id=v_return_line and line.tenant_id=v_tenant and header.sales_invoice_id=v_invoice.id and line.source_line_key=v_bal.source_line_key;
   if not found or v_return.return_status<>'posted'then raise exception'Posted sales return line not found for credited invoice line';end if;
   select coalesce(sum(line.credited_quantity),0)into v_used from public.sales_credit_note_lines line join public.sales_credit_notes note on note.id=line.sales_credit_note_id where line.sales_return_line_id=v_return_line and note.status='posted';if v_used+v_qty>v_return.returned_quantity then raise exception'Credit quantity exceeds linked sales return';end if;
   -- Physical restock owns the Inventory/COGS reversal. The financial credit
   -- must not post that value a second time.
   v_cost:=0;
  elsif v_disposition<>'financial_only'or v_return_line is not null then raise exception'Invalid sales credit disposition';end if;
  insert into pg_temp.sales_credit_work values(v_bal.source_line_key,v_idx,v_bal.product_id,v_bal.product_name,v_bal.product_sku,v_disposition,v_return_line,v_qty,v_bal.original_quantity,v_bal.original_allocated_net,v_bal.original_allocated_tax,v_net,v_tax,v_cost,v_bal.line_snapshot);
  v_totalnet:=v_totalnet+v_net;v_totaltax:=v_totaltax+v_tax;v_totalcost:=v_totalcost+v_cost;
 end loop;
 if v_totalnet+v_totaltax>public.clp_round(v_invoice.total-coalesce(v_invoice.credited_amount,0))then raise exception'Sales credit exceeds remaining invoice amount';end if;
 v_ar:=public.ensure_account(v_tenant,'1130','Cuentas por Cobrar Comerciales','asset','currentAsset','Cuentas por cobrar a clientes',null);v_revenue:=public.ensure_account(v_tenant,'4100','Ingresos Operacionales','income','operatingIncome','Ingresos operacionales',null);v_taxacct:=public.ensure_account(v_tenant,'2150','IVA Débito Fiscal','liability','currentLiability','IVA generado en ventas',null);v_inventory:=public.ensure_account(v_tenant,'1105','Inventarios','asset','currentAsset','Inventario disponible',null);v_cogs:=public.ensure_account(v_tenant,'5100','Costo de Ventas','expense','costOfGoodsSold','Costo de ventas',null);v_description:=format('Nota crédito venta %s - factura %s',v_number,v_invoice.invoice_number);
 insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,created_at,updated_at)values(v_journal,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, p_issue_date),v_description,'credit_note','sales_credit_notes',v_note::text,'posted',v_totalnet+v_totaltax+v_totalcost,v_totalnet+v_totaltax+v_totalcost,v_operation,'sales_credit_note',v_note,v_actor,now(),now());
 if v_totalnet>0 then insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)values(gen_random_uuid(),v_tenant,v_journal,v_revenue,'4100','Ingresos Operacionales',v_description,v_totalnet,0,now(),now());end if;
 if v_totaltax>0 then insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)values(gen_random_uuid(),v_tenant,v_journal,v_taxacct,'2150','IVA Débito Fiscal',v_description,v_totaltax,0,now(),now());end if;
 insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)values(gen_random_uuid(),v_tenant,v_journal,v_ar,'1130','Cuentas por Cobrar Comerciales',v_description,0,v_totalnet+v_totaltax,now(),now());
 if v_totalcost>0 then insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)values(gen_random_uuid(),v_tenant,v_journal,v_inventory,'1105','Inventarios',v_description,v_totalcost,0,now(),now()),(gen_random_uuid(),v_tenant,v_journal,v_cogs,'5100','Costo de Ventas',v_description,0,v_totalcost,now(),now());end if;
 insert into public.sales_credit_notes(id,tenant_id,sales_invoice_id,credit_note_number,issue_date,reason_code,reason,net_amount,tax_amount,cost_amount,total_amount,idempotency_key,operation_id,journal_entry_id,created_by)values(v_note,v_tenant,v_invoice.id,v_number,p_issue_date,btrim(p_reason_code),btrim(p_reason),v_totalnet,v_totaltax,v_totalcost,v_totalnet+v_totaltax,btrim(p_idempotency_key),v_operation,v_journal,v_actor);
 insert into public.sales_credit_note_lines(tenant_id,sales_credit_note_id,sales_invoice_id,source_line_key,source_line_index,product_id,product_name,product_sku,disposition,sales_return_line_id,credited_quantity,original_quantity,original_allocated_net,original_allocated_tax,net_amount,tax_amount,cost_amount,total_amount,line_snapshot)
 -- A financial credit has no physical effect: a line whose product was later
 -- deleted from the catalogue keeps its name, SKU and snapshot and is credited
 -- without the catalogue link (2026-10-13, INV-25-00001/00002).
 select v_tenant,v_note,v_invoice.id,work.source_line_key,work.source_line_index,(select product.id from public.products product where product.id=work.product_id and product.tenant_id=v_tenant),work.product_name,work.product_sku,work.disposition,work.sales_return_line_id,work.credited_quantity,work.original_quantity,work.original_allocated_net,work.original_allocated_tax,work.net_amount,work.tax_amount,work.cost_amount,work.net_amount+work.tax_amount,work.line_snapshot from pg_temp.sales_credit_work work;
 perform public.recalculate_sales_invoice_settlement(v_invoice.id);perform public.append_inventory_accounting_checkpoint(v_operation,'inventory_applied','completed','sales_credit_note',v_note,jsonb_build_object('movement_count',0));perform public.append_inventory_accounting_checkpoint(v_operation,'journal_posted','completed','journal_entry',v_journal,jsonb_build_object('balanced',true));perform public.append_inventory_accounting_checkpoint(v_operation,'invariants_verified','completed','sales_credit_note',v_note,jsonb_build_object('official_dte_status','internal'));
 update public.inventory_accounting_operations set outcome='completed',completed_at=clock_timestamp(),after_snapshot=jsonb_build_object('sales_credit_note_id',v_note,'total',v_totalnet+v_totaltax)where id=v_operation;perform public.append_inventory_accounting_checkpoint(v_operation,'completed','completed','sales_credit_note',v_note,jsonb_build_object('credit_note_number',v_number));
 return jsonb_build_object('sales_credit_note_id',v_note,'operation_id',v_operation,'credit_note_number',v_number,'replayed',false);
end;$function$;

CREATE OR REPLACE FUNCTION public.create_sales_customer_refund(p_sales_credit_note_id uuid, p_refunded_at timestamp with time zone, p_payment_method_id uuid, p_amount numeric, p_reference text, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_mode text:='disabled';v_note public.sales_credit_notes%rowtype;v_invoice public.sales_invoices%rowtype;v_existing public.sales_customer_refunds%rowtype;v_method record;v_used numeric;v_available numeric;v_refund uuid:=gen_random_uuid();v_op uuid:=gen_random_uuid();v_journal uuid:=gen_random_uuid();v_number text;v_desc text;v_ar uuid;
begin
 if v_actor is null or v_tenant is null then raise exception'Authenticated employee tenant is required';end if;
 if p_refunded_at is null or p_refunded_at>clock_timestamp()+interval'5 minutes'then raise exception'Valid refund date is required and cannot be in the future';end if;
 if p_amount is null or p_amount<=0 or p_amount<>trunc(p_amount)then raise exception'Refund amount must be positive whole CLP';end if;
 if nullif(btrim(p_reference),'')is null or nullif(btrim(p_reason),'')is null or nullif(btrim(p_idempotency_key),'')is null then raise exception'Refund reference, reason, and idempotency key are required';end if;
 select * into v_existing from public.sales_customer_refunds where tenant_id=v_tenant and idempotency_key=btrim(p_idempotency_key);if found then if v_existing.sales_credit_note_id<>p_sales_credit_note_id then raise exception'Idempotency key belongs to another sales credit note';end if;return jsonb_build_object('refund_id',v_existing.id,'operation_id',v_existing.operation_id,'refund_number',v_existing.refund_number,'replayed',true);end if;
 select coalesce(control_mode,'disabled')into v_mode from public.sales_customer_refund_control_settings where tenant_id=v_tenant;if not found then v_mode:='disabled';end if;if v_mode<>'enforce'then raise exception'Sales credit settlement is not active for this tenant';end if;
 select * into v_note from public.sales_credit_notes where id=p_sales_credit_note_id and tenant_id=v_tenant for update;if not found or v_note.status<>'posted'then raise exception'Posted sales credit note not found';end if;
 select * into v_invoice from public.sales_invoices where id=v_note.sales_invoice_id and tenant_id=v_tenant for update;if not found then raise exception'Sales invoice not found';end if;
 select method.*,account.code account_code,account.name account_name into v_method from public.payment_methods method join public.accounts account on account.id=method.account_id and account.tenant_id=method.tenant_id where method.id=p_payment_method_id and method.tenant_id=v_tenant and method.is_active;if not found then raise exception'Active refund payment method not found';end if;
 select public.clp_round(coalesce(sum(amount),0))into v_used from public.sales_customer_refunds where sales_credit_note_id=v_note.id and status='posted';v_available:=least(v_note.total_amount-v_used,v_invoice.customer_credit_balance);if p_amount>v_available then raise exception'Refund exceeds available customer credit balance: %',v_available;end if;
 v_number:=public.get_next_document_number(v_tenant,'sales_customer_refund','RC');v_desc:=format('Reembolso cliente %s - %s',v_number,v_note.credit_note_number);v_ar:=public.ensure_account(v_tenant,'1130','Cuentas por Cobrar Comerciales','asset','currentAsset','Cuentas por cobrar a clientes',null);
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,context)values(v_op,v_tenant,format('sales_customer_refund:%s:%s',v_note.id,btrim(p_idempotency_key)),'sales_customer_refund','create','sales_customer_refund',v_refund,v_actor,'database_command',jsonb_build_object('sales_invoice_id',v_invoice.id,'sales_credit_note_id',v_note.id,'amount',p_amount,'external_transfer_executed_by_erp',false));
 perform public.append_inventory_accounting_checkpoint(v_op,'accepted','started','sales_credit_note',v_note.id,jsonb_build_object('amount',p_amount,'reference',btrim(p_reference)));
 insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by)values(v_journal,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, p_refunded_at),v_desc,'refund','sales_customer_refunds',v_refund::text,'posted',p_amount,p_amount,v_op,'sales_customer_refund',v_refund,v_actor);
 insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount)values(gen_random_uuid(),v_tenant,v_journal,v_ar,'1130','Cuentas por Cobrar Comerciales',v_desc,p_amount,0),(gen_random_uuid(),v_tenant,v_journal,v_method.account_id,v_method.account_code,v_method.account_name,v_desc,0,p_amount);
 insert into public.sales_customer_refunds(id,tenant_id,sales_invoice_id,sales_credit_note_id,refund_number,refunded_at,payment_method_id,amount,reference,reason,idempotency_key,operation_id,journal_entry_id,created_by)values(v_refund,v_tenant,v_invoice.id,v_note.id,v_number,p_refunded_at,p_payment_method_id,p_amount,btrim(p_reference),btrim(p_reason),btrim(p_idempotency_key),v_op,v_journal,v_actor);
 perform public.recalculate_sales_invoice_settlement(v_invoice.id);perform public.append_inventory_accounting_checkpoint(v_op,'inventory_applied','completed','sales_customer_refund',v_refund,jsonb_build_object('movement_count',0));perform public.append_inventory_accounting_checkpoint(v_op,'journal_posted','completed','journal_entry',v_journal,jsonb_build_object('amount',p_amount,'balanced',true));
 update public.inventory_accounting_operations set after_snapshot=jsonb_build_object('refund_id',v_refund,'invoice_credit_balance',(select customer_credit_balance from public.sales_invoices where id=v_invoice.id))where id=v_op;
 perform public.complete_inventory_accounting_operation(v_op,v_tenant,jsonb_build_object('refund_id',v_refund,'refund_number',v_number));
 return jsonb_build_object('refund_id',v_refund,'operation_id',v_op,'refund_number',v_number,'replayed',false);
end;$function$;

CREATE OR REPLACE FUNCTION public.create_sales_invoice_journal_entry(p_invoice sales_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_exists boolean;
  v_entry_id uuid := gen_random_uuid();
  v_receivable_account_code text := '1130';
  v_receivable_account_name text := 'Cuentas por Cobrar Comerciales';
  v_receivable_account_id uuid;
  v_revenue_account_code text := '4100';
  v_revenue_account_name text := 'Ingresos Operacionales';
  v_revenue_account_id uuid;
  v_iva_account_code text := '2150';
  v_iva_account_name text := 'IVA Débito Fiscal';
  v_iva_account_id uuid;
  v_inventory_account_code text := '1105';
  v_inventory_account_name text := 'Inventarios';
  v_inventory_account_id uuid;
  v_cogs_account_code text := '5100';
  v_cogs_account_name text := 'Costo de Ventas';
  v_cogs_account_id uuid;
  v_invoice_number text;
  v_customer_name text;
  v_description text;
  v_subtotal numeric(12,2);
  v_iva numeric(12,2);
  v_total numeric(12,2);
  v_total_cost numeric(12,2);
  v_tenant_id uuid;
begin
  if p_invoice.id is null then
    return;
  end if;

  if coalesce(p_invoice.status, 'draft') in ('draft', 'cancelled') then
    return;
  end if;

  v_tenant_id := p_invoice.tenant_id;

  if v_tenant_id is null then
    raise warning 'create_sales_invoice_journal_entry: No tenant_id on invoice %, skipping', p_invoice.id;
    return;
  end if;

  select exists (
           select 1
             from public.journal_entries
            where source_module = 'sales_invoices'
              and source_reference = p_invoice.invoice_number
              and tenant_id = v_tenant_id
       )
    into v_exists;

  if v_exists then
    raise notice 'create_sales_invoice_journal_entry: Entry already exists for invoice %, skipping', p_invoice.invoice_number;
    return;
  end if;

  raise notice 'create_sales_invoice_journal_entry: Creating entry for invoice % (status: %)', p_invoice.invoice_number, p_invoice.status;

  v_subtotal := coalesce(nullif(p_invoice.net_amount, 0), p_invoice.subtotal, 0);
  v_iva := coalesce(nullif(p_invoice.iva_amount, 0), 0);

  if p_invoice.tax_treatment = 'tax_included' and (v_iva = 0 or v_subtotal = p_invoice.total) then
    v_subtotal := round(p_invoice.total / 1.19, 2);
    v_iva := p_invoice.total - v_subtotal;
  end if;

  v_total := coalesce(p_invoice.total, v_subtotal + v_iva);

  if v_total = 0 then
    return;
  end if;

  v_receivable_account_id := public.ensure_account(
    v_tenant_id,
    v_receivable_account_code,
    v_receivable_account_name,
    'asset',
    'currentAsset',
    'Cuentas por cobrar a clientes',
    null
  );

  v_revenue_account_id := public.ensure_account(
    v_tenant_id,
    v_revenue_account_code,
    v_revenue_account_name,
    'income',
    'operatingIncome',
    'Ingresos operacionales por ventas',
    null
  );

  v_iva_account_id := public.ensure_account(
    v_tenant_id,
    v_iva_account_code,
    v_iva_account_name,
    'liability',
    'currentLiability',
    'IVA generado en ventas',
    null
  );

  -- El costo de la venta es lo que salió de la bodega según la tarjeta de
  -- costo: ni el costo que la línea guardó al agregarse al trabajo, ni el de
  -- un insumo del taller que nunca estuvo en la bodega.
  v_total_cost := private.sales_invoice_stock_cost_v1(v_tenant_id, p_invoice.id);

  if v_total_cost > 0 then
    v_inventory_account_id := public.ensure_account(
      v_tenant_id,
      v_inventory_account_code,
      v_inventory_account_name,
      'asset',
      'currentAsset',
      'Inventario disponible para la venta',
      null
    );

    v_cogs_account_id := public.ensure_account(
      v_tenant_id,
      v_cogs_account_code,
      v_cogs_account_name,
      'expense',
      'costOfGoodsSold',
      'Costo de ventas',
      null
    );
  end if;

  v_invoice_number := coalesce(nullif(p_invoice.invoice_number, ''), p_invoice.id::text);
  v_customer_name := coalesce(nullif(p_invoice.customer_name, ''), 'Cliente');
  v_description := format('Factura %s - %s', v_invoice_number, v_customer_name);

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
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_tenant_id, coalesce(p_invoice.date, now())),
    v_description,
    'sales',
    'sales_invoices',
    p_invoice.invoice_number,
    'posted',
    v_total,
    v_total,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_receivable_account_id,
    v_receivable_account_code,
    v_receivable_account_name,
    v_description,
    v_total,
    0,
    now(),
    now()
  );

  if v_total - v_iva <> 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_revenue_account_id,
      v_revenue_account_code,
      v_revenue_account_name,
      format('Ingreso por venta %s', v_invoice_number),
      0,
      v_total - v_iva,
      now(),
      now()
    );
  end if;

  if v_iva <> 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_iva_account_id,
      v_iva_account_code,
      v_iva_account_name,
      format('IVA débito factura %s', v_invoice_number),
      0,
      v_iva,
      now(),
      now()
    );
  end if;

  if v_total_cost > 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_cogs_account_id,
      v_cogs_account_code,
      v_cogs_account_name,
      format('Costo de ventas %s', v_invoice_number),
      v_total_cost,
      0,
      now(),
      now()
    ), (
      gen_random_uuid(),
      v_tenant_id,
      v_entry_id,
      v_inventory_account_id,
      v_inventory_account_code,
      v_inventory_account_name,
      format('Salida inventario factura %s', v_invoice_number),
      0,
      v_total_cost,
      now(),
      now()
    );
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_sales_payment_journal_entry(p_payment sales_payments)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_invoice record;
  v_entry_id uuid := gen_random_uuid();
  v_exists boolean;
  v_payment_method record;
  v_cash_account_id uuid;
  v_cash_account_code text;
  v_cash_account_name text;
  v_receivable_account_id uuid;
  v_receivable_account_code text := '1130';
  v_receivable_account_name text := 'Cuentas por Cobrar Comerciales';
  v_description text;
  v_tenant_id uuid;
  v_is_deposit boolean;
begin
  if p_payment.invoice_id is null then
    return;
  end if;

  if p_payment.deleted_at is not null then
    return;
  end if;

  v_tenant_id := p_payment.tenant_id;

  if v_tenant_id is null then
    return;
  end if;

  select exists (
    select 1
    from public.journal_entries
    where source_module = 'sales_payments'
      and source_reference = p_payment.id::text
      and tenant_id = v_tenant_id
  ) into v_exists;

  if v_exists then
    return;
  end if;

  select id, invoice_number, customer_name, total, status
    into v_invoice
    from public.sales_invoices
   where id = p_payment.invoice_id;

  if not found then
    return;
  end if;

  select pm.id, pm.code, pm.name, a.id as account_id, a.code as account_code, a.name as account_name
    into v_payment_method
    from public.payment_methods pm
    join public.accounts a on a.id = pm.account_id
   where pm.id = p_payment.payment_method_id;

  if not found then
    raise exception 'Payment method not found for payment %', p_payment.id;
  end if;

  v_cash_account_id := v_payment_method.account_id;
  v_cash_account_code := v_payment_method.account_code;
  v_cash_account_name := v_payment_method.account_name;

  -- Con la factura de un trabajo todavía sin confirmar no hay una venta que
  -- cobrar: es un abono, y se le debe al cliente hasta terminar (bloque 4 del
  -- flujo, tramo 4). Al confirmarla pasa a la cuenta por cobrar
  -- (`apply_sales_deposits_internal`).
  v_is_deposit := public.sales_invoice_is_unposted(v_invoice.status)
    and exists (
      select 1
        from public.mechanic_jobs job
       where job.tenant_id = v_tenant_id
         and job.invoice_id = p_payment.invoice_id);
  if v_is_deposit then
    v_receivable_account_code := '2140';
    v_receivable_account_name := 'Anticipos de Clientes';
    v_receivable_account_id := public.ensure_account(
      v_tenant_id,
      '2140',
      'Anticipos de Clientes',
      'liability',
      'currentLiability',
      'Abonos recibidos antes de terminar el trabajo',
      null
    );
  else
    v_receivable_account_id := public.ensure_account(
      v_tenant_id,
      '1130',
      'Cuentas por Cobrar Comerciales',
      'asset',
      'currentAsset',
      'Cuentas por cobrar a clientes',
      null
    );
  end if;

  v_description := format(
    case when v_is_deposit then 'Abono factura %s - %s' else 'Pago factura %s - %s' end,
    coalesce(v_invoice.invoice_number, v_invoice.id::text),
    v_payment_method.name
  );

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
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_tenant_id, coalesce(p_payment.date, now())),
    v_description,
    'payment',
    'sales_payments',
    p_payment.id::text,
    'posted',
    p_payment.amount,
    p_payment.amount,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_cash_account_id,
    v_cash_account_code,
    v_cash_account_name,
    format('Cobro a %s', coalesce(v_invoice.customer_name, 'Cliente')),
    p_payment.amount,
    0,
    now(),
    now()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_entry_id,
    v_receivable_account_id,
    v_receivable_account_code,
    v_receivable_account_name,
    format(case when v_is_deposit then 'Anticipo del cliente, factura %s'
                else 'Cancelación factura %s' end,
           coalesce(v_invoice.invoice_number, v_invoice.id::text)),
    0,
    p_payment.amount,
    now(),
    now()
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_service_warranty_cost_journal(p_invoice sales_invoices)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_total_cost numeric(14,2);
  v_entry_id uuid := gen_random_uuid();
  v_expense_account_id uuid;
  v_inventory_account_id uuid;
  v_operation_id uuid;
  v_operation_text text;
  v_description text;
begin
  if p_invoice.id is null
     or lower(coalesce(p_invoice.status, 'draft')) in (
       'draft','borrador','sent','enviado','enviada','issued','emitido','emitida',
       'cancelled','cancelado','cancelada','anulado','anulada'
     ) then
    return;
  end if;

  select * into v_job
  from public.mechanic_jobs
  where tenant_id = p_invoice.tenant_id
    and invoice_id = p_invoice.id
    and job_type = 'warranty'
    and warranty_outcome = 'covered';
  if not found then return; end if;

  if exists (
    select 1 from public.journal_entries entry
    where entry.tenant_id = p_invoice.tenant_id
      and entry.source_module = 'sales_invoices'
      and entry.source_reference = p_invoice.invoice_number
  ) then
    return;
  end if;

  -- Lo que salió de la bodega según la tarjeta de costo, como en la venta.
  v_total_cost := private.sales_invoice_stock_cost_v1(p_invoice.tenant_id, p_invoice.id);
  if v_total_cost <= 0 then return; end if;

  v_expense_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '5115',
    'Garantías de Servicio Técnico',
    'expense',
    'operatingExpense',
    'Costo de repuestos asumido por garantías de servicio técnico',
    null
  );
  v_inventory_account_id := public.ensure_account(
    p_invoice.tenant_id,
    '1105',
    'Inventarios',
    'asset',
    'currentAsset',
    'Inventario disponible para la venta',
    null
  );

  v_operation_text := nullif(
    current_setting('app.inventory_operation_id', true),
    ''
  );
  if v_operation_text ~* '^[0-9a-f-]{36}$' then
    v_operation_id := v_operation_text::uuid;
  end if;

  v_description := format(
    'Garantía cubierta %s - trabajo %s',
    p_invoice.invoice_number,
    v_job.job_number
  );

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
    operation_id,
    created_at,
    updated_at
  ) values (
    v_entry_id,
    p_invoice.tenant_id,
    public.get_next_document_number(p_invoice.tenant_id, 'journal_entry'),
    public.accounting_day_internal(p_invoice.tenant_id, coalesce(p_invoice.date, clock_timestamp())),
    v_description,
    'warranty',
    'sales_invoices',
    p_invoice.invoice_number,
    'posted',
    v_total_cost,
    v_total_cost,
    v_operation_id,
    clock_timestamp(),
    clock_timestamp()
  );

  insert into public.journal_lines (
    tenant_id, entry_id, account_id, account_code, account_name,
    description, debit_amount, credit_amount, created_at, updated_at
  ) values (
    p_invoice.tenant_id, v_entry_id, v_expense_account_id, '5115',
    'Garantías de Servicio Técnico', v_description, v_total_cost, 0,
    clock_timestamp(), clock_timestamp()
  ), (
    p_invoice.tenant_id, v_entry_id, v_inventory_account_id, '1105',
    'Inventarios', v_description, 0, v_total_cost,
    clock_timestamp(), clock_timestamp()
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_direct_product_stock_trace()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_operation_id uuid;
  v_operation public.inventory_accounting_operations%rowtype;
  v_delta integer;
  v_inventory_value numeric(14,2);
  v_inventory_account_id uuid;
  v_counterpart_account_id uuid;
  v_counterpart_code text;
  v_counterpart_name text;
  v_counterpart_type text;
  v_counterpart_subtype text;
  v_entry_id uuid;
  v_entry_number text;
  v_description text;
begin
  v_operation_id := nullif(current_setting('app.inventory_operation_id', true), '')::uuid;
  if v_operation_id is null then
    return NEW;
  end if;

  select * into v_operation
    from public.inventory_accounting_operations operation
   where operation.id = v_operation_id
     and operation.document_type = 'product'
     and operation.document_id = NEW.id
     and operation.executor = 'database_compatibility_trigger'
   for update;

  if not found or v_operation.outcome = 'completed' then
    return NEW;
  end if;

  v_delta := (v_operation.after_snapshot->>'stock')::integer
             - (v_operation.before_snapshot->>'stock')::integer;
  v_inventory_value := round(abs(v_delta) * greatest(coalesce(NEW.cost, 0), 0), 2);

  if v_inventory_value > 0 then
    v_inventory_account_id := public.ensure_account(
      NEW.tenant_id, '1105', 'Inventario de Productos', 'asset', 'currentAsset',
      'Valor de productos y repuestos en stock', null
    );

    if v_operation.action = 'record_initial_stock' then
      v_counterpart_code := '3101';
      v_counterpart_name := 'Capital - Inventario Inicial';
      v_counterpart_type := 'equity';
      v_counterpart_subtype := 'capital';
    elsif v_delta > 0 then
      v_counterpart_code := '4203';
      v_counterpart_name := 'Ajustes Positivos de Inventario';
      v_counterpart_type := 'income';
      v_counterpart_subtype := 'nonOperatingIncome';
    else
      v_counterpart_code := '6198';
      v_counterpart_name := 'Diferencias de Inventario';
      v_counterpart_type := 'expense';
      v_counterpart_subtype := 'operatingExpense';
    end if;

    v_counterpart_account_id := public.ensure_account(
      NEW.tenant_id,
      v_counterpart_code,
      v_counterpart_name,
      v_counterpart_type,
      v_counterpart_subtype,
      'Contrapartida de cambios de stock recibidos por el límite de compatibilidad',
      null
    );

    v_entry_id := gen_random_uuid();
    v_entry_number := public.get_next_document_number(NEW.tenant_id, 'journal_entry');
    v_description := format(
      '%s - %s (%s)',
      case when v_operation.action = 'record_initial_stock'
        then 'Inventario inicial trazado'
        else 'Cambio directo de inventario trazado'
      end,
      NEW.name,
      coalesce(NEW.sku, NEW.id::text)
    );

    insert into public.journal_entries (
      id, tenant_id, entry_number, entry_date, description, type,
      source_module, source_reference, status, total_debit, total_credit,
      created_at, updated_at
    ) values (
      v_entry_id, NEW.tenant_id, v_entry_number, public.accounting_day_internal(NEW.tenant_id, now()), v_description,
      'adjustment', 'product_stock_compatibility', NEW.id::text, 'posted',
      v_inventory_value, v_inventory_value, clock_timestamp(), clock_timestamp()
    );

    if v_delta > 0 then
      insert into public.journal_lines (
        id, entry_id, account_id, tenant_id, account_code, account_name,
        description, debit_amount, credit_amount, created_at, updated_at
      ) values
      (gen_random_uuid(), v_entry_id, v_inventory_account_id, NEW.tenant_id,
       '1105', 'Inventario de Productos', v_description,
       v_inventory_value, 0, clock_timestamp(), clock_timestamp()),
      (gen_random_uuid(), v_entry_id, v_counterpart_account_id, NEW.tenant_id,
       v_counterpart_code, v_counterpart_name, v_description,
       0, v_inventory_value, clock_timestamp(), clock_timestamp());
    else
      insert into public.journal_lines (
        id, entry_id, account_id, tenant_id, account_code, account_name,
        description, debit_amount, credit_amount, created_at, updated_at
      ) values
      (gen_random_uuid(), v_entry_id, v_counterpart_account_id, NEW.tenant_id,
       v_counterpart_code, v_counterpart_name, v_description,
       v_inventory_value, 0, clock_timestamp(), clock_timestamp()),
      (gen_random_uuid(), v_entry_id, v_inventory_account_id, NEW.tenant_id,
       '1105', 'Inventario de Productos', v_description,
       0, v_inventory_value, clock_timestamp(), clock_timestamp());
    end if;
  end if;

  perform public.complete_inventory_accounting_operation(
    v_operation_id,
    NEW.tenant_id,
    jsonb_build_object(
      'product_id', NEW.id,
      'signed_delta', v_delta,
      'journal_entry_id', v_entry_id,
      'compatibility_boundary', true
    )
  );

  delete from public.direct_product_stock_trace_pending
   where operation_id = v_operation_id;

  perform set_config('app.inventory_operation_id', '', true);
  perform set_config('app.inventory_source_document_type', '', true);
  perform set_config('app.inventory_source_document_id', '', true);
  perform set_config('app.inventory_source_channel', '', true);
  return NEW;
exception when others then
  perform set_config('app.inventory_operation_id', '', true);
  perform set_config('app.inventory_source_document_type', '', true);
  perform set_config('app.inventory_source_document_id', '', true);
  perform set_config('app.inventory_source_channel', '', true);
  raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.post_physical_return_inventory_journal(p_operation_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_op public.inventory_accounting_operations%rowtype;
  v_amount numeric := 0;
  v_restock_amount numeric := 0;
  v_quarantine_amount numeric := 0;
  v_scrap_amount numeric := 0;
  v_entry uuid := gen_random_uuid();
  v_source_entry uuid;
  v_existing_void_entry uuid;
  v_account_a uuid;
  v_account_b uuid;
  v_quarantine_account uuid;
  v_loss_account uuid;
  v_desc text;
  v_line record;
begin
  select * into v_op
  from public.inventory_accounting_operations
  where id = p_operation_id;

  if not found
     or v_op.document_type not in ('purchase_supplier_return', 'sales_return')
     or v_op.outcome not in ('started', 'completed') then
    return;
  end if;

  if v_op.document_type = 'purchase_supplier_return' then
    if v_op.action = 'create' then
      if exists (
        select 1 from public.purchase_supplier_returns
        where id = v_op.document_id and inventory_journal_entry_id is not null
      ) then
        return;
      end if;
      select public.clp_round(coalesce(sum(line.returned_quantity * receipt_line.unit_cost), 0))
      into v_amount
      from public.purchase_supplier_return_lines line
      join public.purchase_receipt_lines receipt_line
        on receipt_line.id = line.purchase_receipt_line_id
      where line.supplier_return_id = v_op.document_id;
      if v_amount <= 0 then return; end if;
      v_account_a := public.ensure_account(v_op.tenant_id, '1145', 'Reclamos a Proveedores', 'asset', 'currentAsset', 'Mercadería devuelta pendiente de crédito', null);
      v_account_b := public.ensure_account(v_op.tenant_id, '1105', 'Inventarios', 'asset', 'currentAsset', 'Valor del inventario', null);
      v_desc := 'Devolución física a proveedor';
      insert into public.journal_entries(
        id,tenant_id,entry_number,entry_date,description,type,source_module,
        source_reference,status,total_debit,total_credit,operation_id,
        source_document_type,source_document_id,created_by,created_at,updated_at
      ) values (
        v_entry,v_op.tenant_id,public.get_next_document_number(v_op.tenant_id,'journal_entry'),
        public.accounting_day_internal(v_op.tenant_id, now()),v_desc,'inventory_return','purchase_supplier_returns',v_op.document_id::text,
        'posted',v_amount,v_amount,v_op.id,'purchase_supplier_return',v_op.document_id,
        v_op.actor_id,now(),now()
      );
      insert into public.journal_lines(
        id,tenant_id,entry_id,account_id,account_code,account_name,description,
        debit_amount,credit_amount,created_at,updated_at
      ) values
        (gen_random_uuid(),v_op.tenant_id,v_entry,v_account_a,'1145','Reclamos a Proveedores',v_desc,v_amount,0,now(),now()),
        (gen_random_uuid(),v_op.tenant_id,v_entry,v_account_b,'1105','Inventarios',v_desc,0,v_amount,now(),now());
      update public.purchase_supplier_returns
      set inventory_journal_entry_id = v_entry
      where id = v_op.document_id;
    else
      select inventory_journal_entry_id, void_inventory_journal_entry_id
      into v_source_entry, v_existing_void_entry
      from public.purchase_supplier_returns
      where id = v_op.document_id;
      if v_source_entry is null or v_existing_void_entry is not null then return; end if;
    end if;
  else
    if v_op.action = 'create' then
      if exists (
        select 1 from public.sales_returns
        where id = v_op.document_id and inventory_journal_entry_id is not null
      ) then
        return;
      end if;
      select
        public.clp_round(coalesce(sum(line.returned_quantity * coalesce(nullif(line.line_snapshot->>'cost','')::numeric,0)) filter (where line.disposition='restock'),0)),
        public.clp_round(coalesce(sum(line.returned_quantity * coalesce(nullif(line.line_snapshot->>'cost','')::numeric,0)) filter (where line.disposition='quarantine'),0)),
        public.clp_round(coalesce(sum(line.returned_quantity * coalesce(nullif(line.line_snapshot->>'cost','')::numeric,0)) filter (where line.disposition='scrap'),0))
      into v_restock_amount, v_quarantine_amount, v_scrap_amount
      from public.sales_return_lines line
      where line.sales_return_id = v_op.document_id;
      v_amount := v_restock_amount + v_quarantine_amount + v_scrap_amount;
      if v_amount <= 0 then return; end if;
      v_account_a := public.ensure_account(v_op.tenant_id,'1105','Inventarios','asset','currentAsset','Valor del inventario',null);
      v_quarantine_account := public.ensure_account(v_op.tenant_id,'1106','Inventario en Cuarentena','asset','currentAsset','Devoluciones recibidas pendientes de inspección',null);
      v_loss_account := public.ensure_account(v_op.tenant_id,'5205','Pérdidas de Inventario','expense','operatingExpense','Mercadería dañada o no recuperable',null);
      v_account_b := public.ensure_account(v_op.tenant_id,'5100','Costo de Ventas','expense','costOfGoodsSold','Costo de ventas',null);
      v_desc := 'Custodia física por devolución de cliente';
      insert into public.journal_entries(
        id,tenant_id,entry_number,entry_date,description,type,source_module,
        source_reference,status,total_debit,total_credit,operation_id,
        source_document_type,source_document_id,created_by,created_at,updated_at
      ) values (
        v_entry,v_op.tenant_id,public.get_next_document_number(v_op.tenant_id,'journal_entry'),
        public.accounting_day_internal(v_op.tenant_id, now()),v_desc,'inventory_return','sales_returns',v_op.document_id::text,
        'posted',v_amount,v_amount,v_op.id,'sales_return',v_op.document_id,
        v_op.actor_id,now(),now()
      );
      insert into public.journal_lines(
        id,tenant_id,entry_id,account_id,account_code,account_name,description,
        debit_amount,credit_amount,created_at,updated_at
      )
      select gen_random_uuid(),v_op.tenant_id,v_entry,v_account_a,'1105','Inventarios',v_desc,v_restock_amount,0,now(),now() where v_restock_amount>0
      union all select gen_random_uuid(),v_op.tenant_id,v_entry,v_quarantine_account,'1106','Inventario en Cuarentena',v_desc,v_quarantine_amount,0,now(),now() where v_quarantine_amount>0
      union all select gen_random_uuid(),v_op.tenant_id,v_entry,v_loss_account,'5205','Pérdidas de Inventario',v_desc,v_scrap_amount,0,now(),now() where v_scrap_amount>0
      union all select gen_random_uuid(),v_op.tenant_id,v_entry,v_account_b,'5100','Costo de Ventas',v_desc,0,v_amount,now(),now();
      update public.sales_returns
      set inventory_journal_entry_id = v_entry
      where id = v_op.document_id;
    else
      select inventory_journal_entry_id, void_inventory_journal_entry_id
      into v_source_entry, v_existing_void_entry
      from public.sales_returns
      where id = v_op.document_id;
      if v_source_entry is null or v_existing_void_entry is not null then return; end if;
    end if;
  end if;

  if v_op.action = 'void' then
    select total_debit into v_amount
    from public.journal_entries
    where id = v_source_entry;
    v_desc := 'Anulación de valor por devolución física';
    insert into public.journal_entries(
      id,tenant_id,entry_number,entry_date,description,type,source_module,
      source_reference,status,total_debit,total_credit,operation_id,
      source_document_type,source_document_id,created_by,reversal_of_id,
      created_at,updated_at
    ) values (
      v_entry,v_op.tenant_id,public.get_next_document_number(v_op.tenant_id,'journal_entry'),
      public.accounting_day_internal(v_op.tenant_id, now()),v_desc,'inventory_return_void',v_op.document_type||'s',v_op.document_id::text,
      'posted',v_amount,v_amount,v_op.id,v_op.document_type,v_op.document_id,
      v_op.actor_id,v_source_entry,now(),now()
    );
    for v_line in select * from public.journal_lines where entry_id = v_source_entry loop
      insert into public.journal_lines(
        id,tenant_id,entry_id,account_id,account_code,account_name,description,
        debit_amount,credit_amount,created_at,updated_at
      ) values (
        gen_random_uuid(),v_op.tenant_id,v_entry,v_line.account_id,v_line.account_code,
        v_line.account_name,v_desc,v_line.credit_amount,v_line.debit_amount,now(),now()
      );
    end loop;
    if v_op.document_type = 'purchase_supplier_return' then
      update public.purchase_supplier_returns set void_inventory_journal_entry_id=v_entry where id=v_op.document_id;
    else
      update public.sales_returns set void_inventory_journal_entry_id=v_entry where id=v_op.document_id;
    end if;
  end if;

  perform public.append_inventory_accounting_checkpoint(
    v_op.id,
    case when v_op.action='void' then 'journal_reversed' else 'journal_posted' end,
    'completed','journal_entry',v_entry,jsonb_build_object('inventory_value',v_amount)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_purchase_receipt_with_documented_loss(p_purchase_invoice_id uuid, p_cases jsonb, p_effective_at timestamp with time zone, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_actor_id uuid := auth.uid();
  v_operation_key text;
  v_request_hash text;
  v_existing_operation public.inventory_accounting_operations%rowtype;
  v_request jsonb;
  v_case_id uuid;
  v_quantity_numeric numeric;
  v_quantity integer;
  v_case record;
  v_group_id uuid := gen_random_uuid();
  v_operation_id uuid := gen_random_uuid();
  v_journal_id uuid := gen_random_uuid();
  v_loss_account_id uuid;
  v_inventory_account_id uuid;
  v_consumable_account_id uuid;
  v_total numeric(12,2);
  v_inventory_total numeric(12,2) := 0;
  v_consumable_total numeric(12,2) := 0;
  v_description text;
  v_open_quantity integer;
begin
  if v_actor_id is null or v_tenant_id is null then
    raise exception 'Authenticated employee tenant is required';
  end if;
  if p_effective_at is null
     or p_effective_at > clock_timestamp() + interval '5 minutes' then
    raise exception 'Valid documented loss date is required and cannot be in the future';
  end if;
  if nullif(btrim(p_reason), '') is null
     or nullif(btrim(p_idempotency_key), '') is null then
    raise exception 'Documented loss reason and idempotency key are required';
  end if;
  if jsonb_typeof(p_cases) <> 'array'
     or jsonb_array_length(p_cases) = 0 then
    raise exception 'Documented loss resolution requires cases';
  end if;

  perform 1
  from public.purchase_invoices invoice
  where invoice.id = p_purchase_invoice_id
    and invoice.tenant_id = v_tenant_id
  for update;
  if not found then
    raise exception 'Purchase invoice not found for current tenant';
  end if;

  v_operation_key := format(
    'purchase_receipt_resolution_loss:%s:%s',
    p_purchase_invoice_id,
    btrim(p_idempotency_key)
  );
  v_request_hash := md5(
    jsonb_build_object(
      'purchase_invoice_id', p_purchase_invoice_id,
      'cases', p_cases,
      'effective_at', p_effective_at,
      'reason', btrim(p_reason)
    )::text
  );

  select *
    into v_existing_operation
  from public.inventory_accounting_operations operation
  where operation.tenant_id = v_tenant_id
    and operation.operation_key = v_operation_key;

  if found then
    if v_existing_operation.document_type
         <> 'purchase_receipt_resolution_loss'
       or v_existing_operation.context->>'request_hash'
         is distinct from v_request_hash then
      raise exception 'Documented loss idempotency key belongs to another request';
    end if;
    return jsonb_build_object(
      'resolution_group_id', v_existing_operation.document_id,
      'operation_id', v_existing_operation.id,
      'journal_entry_id',
        (
          select allocation.journal_entry_id
          from public.purchase_receipt_resolution_allocations allocation
          where allocation.tenant_id = v_tenant_id
            and allocation.resolution_group_id
              = v_existing_operation.document_id
            and allocation.outcome = 'documented_loss'
          order by allocation.id
          limit 1
        ),
      'replayed', true
    );
  end if;

  create temporary table if not exists
    pg_temp.purchase_receipt_loss_resolution_work (
      case_id uuid primary key,
      requested_quantity integer not null,
      purchase_treatment text not null
        check (purchase_treatment in ('inventory', 'workshop_consumable')),
      net_amount numeric(12,2) not null
    ) on commit drop;
  truncate pg_temp.purchase_receipt_loss_resolution_work;

  for v_request in
    select value from jsonb_array_elements(p_cases)
  loop
    v_case_id := nullif(v_request->>'case_id', '')::uuid;
    v_quantity_numeric := nullif(v_request->>'quantity', '')::numeric;
    if v_case_id is null
       or v_quantity_numeric is null
       or v_quantity_numeric <= 0
       or v_quantity_numeric <> trunc(v_quantity_numeric) then
      raise exception 'Each loss resolution case requires a positive whole quantity';
    end if;
    v_quantity := v_quantity_numeric::integer;

    select
      resolution_case.*,
      receipt.status as source_receipt_status,
      receipt_line.purchase_treatment,
      receipt_line.unit_cost
    into v_case
    from public.purchase_receipt_resolution_cases resolution_case
    join public.purchase_receipts receipt
      on receipt.id = resolution_case.purchase_receipt_id
     and receipt.tenant_id = resolution_case.tenant_id
    join public.purchase_receipt_lines receipt_line
      on receipt_line.id = resolution_case.purchase_receipt_line_id
     and receipt_line.tenant_id = resolution_case.tenant_id
    where resolution_case.id = v_case_id
      and resolution_case.tenant_id = v_tenant_id
    for update of resolution_case;

    if not found
       or v_case.purchase_invoice_id <> p_purchase_invoice_id then
      raise exception 'Purchase receipt resolution case not found for invoice';
    end if;
    if v_case.source_receipt_status <> 'posted' then
      raise exception 'Voided purchase receipt discrepancies cannot be resolved';
    end if;
    if v_case.purchase_treatment
         not in ('inventory', 'workshop_consumable') then
      raise exception 'Unsupported purchase treatment for documented loss';
    end if;

    select case_view.open_quantity
      into v_open_quantity
    from public.purchase_receipt_resolution_case_view case_view
    where case_view.id = v_case_id
      and case_view.tenant_id = v_tenant_id;

    if v_quantity > v_open_quantity then
      raise exception 'Documented loss quantity exceeds open case quantity';
    end if;
    if public.clp_round(v_case.unit_cost * v_quantity) <= 0 then
      raise exception 'Documented loss requires a positive inventory value';
    end if;

    insert into pg_temp.purchase_receipt_loss_resolution_work (
      case_id,
      requested_quantity,
      purchase_treatment,
      net_amount
    ) values (
      v_case_id,
      v_quantity,
      v_case.purchase_treatment,
      public.clp_round(v_case.unit_cost * v_quantity)
    );
  end loop;

  select
    public.clp_round(sum(work.net_amount)),
    public.clp_round(
      coalesce(
        sum(work.net_amount)
          filter (where work.purchase_treatment = 'inventory'),
        0
      )
    ),
    public.clp_round(
      coalesce(
        sum(work.net_amount)
          filter (where work.purchase_treatment = 'workshop_consumable'),
        0
      )
    )
    into v_total, v_inventory_total, v_consumable_total
  from pg_temp.purchase_receipt_loss_resolution_work work;

  if coalesce(v_total, 0) <= 0 then
    raise exception 'Documented loss requires a positive inventory value';
  end if;

  v_description := format(
    'Pérdida documentada de recepción de compra: %s',
    btrim(p_reason)
  );
  v_loss_account_id := public.ensure_account(
    v_tenant_id,
    '5208',
    'Pérdidas por Mercadería No Recibida',
    'expense',
    'operatingExpense',
    'Mercadería facturada que no fue recibida ni recuperada del proveedor',
    null
  );
  if v_inventory_total > 0 then
    v_inventory_account_id := public.ensure_account(
      v_tenant_id,
      '1105',
      'Inventarios',
      'asset',
      'currentAsset',
      'Valor del inventario de productos',
      null
    );
  end if;
  if v_consumable_total > 0 then
    v_consumable_account_id := public.ensure_account(
      v_tenant_id,
      '5101',
      'Consumibles de Taller',
      'expense',
      'costOfGoodsSold',
      'Materiales y consumibles de taller',
      null
    );
  end if;

  insert into public.inventory_accounting_operations (
    id,
    tenant_id,
    operation_key,
    source_channel,
    action,
    document_type,
    document_id,
    actor_id,
    executor,
    context
  ) values (
    v_operation_id,
    v_tenant_id,
    v_operation_key,
    'purchase_receipt_resolution',
    'document_loss',
    'purchase_receipt_resolution_loss',
    v_group_id,
    v_actor_id,
    'database_command',
    jsonb_build_object(
      'purchase_invoice_id', p_purchase_invoice_id,
      'request_hash', v_request_hash,
      'reason', btrim(p_reason),
      'stock_effect', 'none',
      'total', v_total,
      'inventory_total', v_inventory_total,
      'workshop_consumable_total', v_consumable_total
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'accepted',
    'started',
    'purchase_invoice',
    p_purchase_invoice_id,
    jsonb_build_object(
      'case_count',
      (select count(*) from pg_temp.purchase_receipt_loss_resolution_work)
    )
  );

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
    operation_id,
    source_document_type,
    source_document_id,
    created_by,
    created_at,
    updated_at
  ) values (
    v_journal_id,
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_tenant_id, p_effective_at),
    v_description,
    'purchase_receipt_loss',
    'purchase_receipt_resolutions',
    v_group_id::text,
    'posted',
    v_total,
    v_total,
    v_operation_id,
    'purchase_receipt_resolution_loss',
    v_group_id,
    v_actor_id,
    clock_timestamp(),
    clock_timestamp()
  );

  insert into public.journal_lines (
    id,
    tenant_id,
    entry_id,
    account_id,
    account_code,
    account_name,
    description,
    debit_amount,
    credit_amount,
    created_at,
    updated_at
  ) values (
    gen_random_uuid(),
    v_tenant_id,
    v_journal_id,
    v_loss_account_id,
    '5208',
    'Pérdidas por Mercadería No Recibida',
    v_description,
    v_total,
    0,
    clock_timestamp(),
    clock_timestamp()
  );

  if v_inventory_total > 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_journal_id,
      v_inventory_account_id,
      '1105',
      'Inventarios',
      v_description,
      0,
      v_inventory_total,
      clock_timestamp(),
      clock_timestamp()
    );
  end if;

  if v_consumable_total > 0 then
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_journal_id,
      v_consumable_account_id,
      '5101',
      'Consumibles de Taller',
      v_description,
      0,
      v_consumable_total,
      clock_timestamp(),
      clock_timestamp()
    );
  end if;

  insert into public.purchase_receipt_resolution_allocations (
    tenant_id,
    case_id,
    resolution_group_id,
    outcome,
    resolved_quantity,
    net_amount,
    operation_id,
    journal_entry_id,
    reason,
    resolved_at,
    created_by
  )
  select
    v_tenant_id,
    work.case_id,
    v_group_id,
    'documented_loss',
    work.requested_quantity,
    work.net_amount,
    v_operation_id,
    v_journal_id,
    btrim(p_reason),
    p_effective_at,
    v_actor_id
  from pg_temp.purchase_receipt_loss_resolution_work work;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'inventory_applied',
    'completed',
    'purchase_receipt_resolution_loss',
    v_group_id,
    jsonb_build_object('movement_count', 0, 'stock_effect', 'none')
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'journal_posted',
    'completed',
    'journal_entry',
    v_journal_id,
    jsonb_build_object('debit', v_total, 'credit', v_total)
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'invariants_verified',
    'completed',
    'purchase_receipt_resolution_loss',
    v_group_id,
    jsonb_build_object('balanced_journal', true, 'stock_effect', 'none')
  );
  update public.inventory_accounting_operations
  set
    outcome = 'completed',
    completed_at = clock_timestamp(),
    after_snapshot = jsonb_build_object(
      'resolution_group_id', v_group_id,
      'journal_entry_id', v_journal_id,
      'total', v_total
    )
  where id = v_operation_id
    and tenant_id = v_tenant_id;
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'completed',
    'completed',
    'purchase_receipt_resolution_loss',
    v_group_id,
    jsonb_build_object('journal_entry_id', v_journal_id)
  );

  return jsonb_build_object(
    'resolution_group_id', v_group_id,
    'operation_id', v_operation_id,
    'journal_entry_id', v_journal_id,
    'total', v_total,
    'replayed', false
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_sales_return_quarantine(p_quarantine_id uuid, p_disposition text, p_resolved_at timestamp with time zone, p_reason text, p_notes text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
 v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_mode text:='disabled';
 v_quarantine public.sales_return_quarantine%rowtype;v_line public.sales_return_lines%rowtype;v_return public.sales_returns%rowtype;
 v_existing public.sales_return_quarantine_resolutions%rowtype;v_resolution uuid:=gen_random_uuid();v_operation uuid:=gen_random_uuid();
 v_disposition text;v_mapping record;v_product public.products%rowtype;v_before integer;v_after integer;v_stock_movement uuid;
 v_cost numeric;v_entry uuid;v_debit_account uuid;v_quarantine_account uuid;v_description text;
begin
 if v_actor is null or v_tenant is null then raise exception 'Authenticated employee tenant is required';end if;
 if p_resolved_at is null or nullif(btrim(p_reason),'') is null or nullif(btrim(p_idempotency_key),'') is null then raise exception 'Quarantine resolution date, reason, and idempotency key are required';end if;
 v_disposition:=case lower(coalesce(p_disposition,'')) when 'release' then 'released' when 'released' then 'released' when 'scrap' then 'scrapped' when 'scrapped' then 'scrapped' else null end;
 if v_disposition is null then raise exception 'Quarantine resolution must be release or scrap';end if;
 select * into v_existing from public.sales_return_quarantine_resolutions where tenant_id=v_tenant and idempotency_key=btrim(p_idempotency_key);
 if found then
  if v_existing.quarantine_id<>p_quarantine_id then raise exception 'Idempotency key belongs to a different quarantine record';end if;
  return jsonb_build_object('resolution_id',v_existing.id,'operation_id',v_existing.operation_id,'disposition',v_existing.disposition,'replayed',true);
 end if;
 select coalesce(setting.control_mode,'disabled') into v_mode from(select 1)seed left join public.sales_return_control_settings setting on setting.tenant_id=v_tenant;
 if v_mode<>'enforce' then raise exception 'Sales return workflow is not active for this tenant';end if;
 select * into v_quarantine from public.sales_return_quarantine where id=p_quarantine_id and tenant_id=v_tenant for update;
 if not found then raise exception 'Sales return quarantine record not found for current tenant';end if;
 if v_quarantine.status<>'held' then raise exception 'Sales return quarantine record is not awaiting resolution';end if;
 select * into v_line from public.sales_return_lines where id=v_quarantine.sales_return_line_id and tenant_id=v_tenant;
 select * into v_return from public.sales_returns where id=v_line.sales_return_id and tenant_id=v_tenant for update;
 if v_return.status<>'posted' then raise exception 'Sales return must remain posted while quarantine is resolved';end if;

 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,old_status,new_status,context)
 values(v_operation,v_tenant,format('sales_return_quarantine:%s:%s',p_quarantine_id,btrim(p_idempotency_key)),'sales_return','resolve','sales_return_quarantine_resolution',v_resolution,v_actor,'database_command','held',v_disposition,jsonb_build_object('quarantine_id',p_quarantine_id,'sales_return_id',v_return.id));
 perform public.append_inventory_accounting_checkpoint(v_operation,'accepted','started','sales_return_quarantine',p_quarantine_id,jsonb_build_object('disposition',v_disposition));
 insert into public.sales_return_quarantine_resolutions(id,tenant_id,quarantine_id,sales_return_id,disposition,resolved_at,reason,notes,idempotency_key,operation_id,created_by)
 values(v_resolution,v_tenant,p_quarantine_id,v_return.id,v_disposition,p_resolved_at,btrim(p_reason),nullif(btrim(p_notes),''),btrim(p_idempotency_key),v_operation,v_actor);

 perform set_config('app.skip_stock_adjustment_trigger','true',true);
 if v_disposition='released' then
  for v_mapping in
   select mapping.* from public.sales_return_line_movements mapping
   where mapping.sales_return_line_id=v_line.id and mapping.tenant_id=v_tenant order by mapping.product_id,mapping.id
  loop
   select * into v_product from public.products where id=v_mapping.product_id and tenant_id=v_tenant for update;
   if coalesce(v_product.inventory_qty,0)<>coalesce(v_product.stock_quantity,0) then raise exception 'Product stock columns disagree; quarantine release blocked';end if;
   v_before:=coalesce(v_product.inventory_qty,0);v_after:=v_before+v_mapping.quantity;
   update public.products set inventory_qty=v_after,stock_quantity=v_after where id=v_product.id;
   v_stock_movement:=gen_random_uuid();
   insert into public.stock_movements(id,tenant_id,product_id,type,movement_type,quantity,reference,notes,date,created_at,updated_at,operation_id,source_document_type,source_document_id,created_by,stock_before,stock_after,reversal_of_id)
   values(v_stock_movement,v_tenant,v_product.id,'IN','sales_return_quarantine_release',v_mapping.quantity,'sales_return_quarantine_resolution:'||v_resolution,format('Liberación de cuarentena devolución %s',v_return.return_number),p_resolved_at,now(),now(),v_operation,'sales_return_quarantine_resolution',v_resolution,v_actor,v_before,v_after,v_mapping.original_sale_movement_id);
   insert into public.sales_return_quarantine_resolution_movements(tenant_id,resolution_id,sales_return_line_movement_id,product_id,stock_movement_id,quantity)
   values(v_tenant,v_resolution,v_mapping.id,v_product.id,v_stock_movement,v_mapping.quantity);
  end loop;
 end if;
 perform set_config('app.skip_stock_adjustment_trigger','',true);

 v_cost:=public.clp_round(v_line.returned_quantity*coalesce(nullif(v_line.line_snapshot->>'cost','')::numeric,0));
 if v_cost>0 then
  v_entry:=gen_random_uuid();
  v_quarantine_account:=public.ensure_account(v_tenant,'1106','Inventario en Cuarentena','asset','currentAsset','Devoluciones recibidas pendientes de inspección',null);
  if v_disposition='released' then
   v_debit_account:=public.ensure_account(v_tenant,'1105','Inventarios','asset','currentAsset','Valor del inventario',null);v_description:='Liberación de inventario en cuarentena';
  else
   v_debit_account:=public.ensure_account(v_tenant,'5205','Pérdidas de Inventario','expense','operatingExpense','Mercadería dañada o no recuperable',null);v_description:='Baja de inventario en cuarentena';
  end if;
  insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,created_at,updated_at)
  values(v_entry,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, p_resolved_at),v_description,'quarantine_resolution','sales_return_quarantine',v_resolution::text,'posted',v_cost,v_cost,v_operation,'sales_return_quarantine_resolution',v_resolution,v_actor,now(),now());
  insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)
  values
   (gen_random_uuid(),v_tenant,v_entry,v_debit_account,case when v_disposition='released'then'1105'else'5205'end,case when v_disposition='released'then'Inventarios'else'Pérdidas de Inventario'end,v_description,v_cost,0,now(),now()),
   (gen_random_uuid(),v_tenant,v_entry,v_quarantine_account,'1106','Inventario en Cuarentena',v_description,0,v_cost,now(),now());
  update public.sales_return_quarantine_resolutions set journal_entry_id=v_entry where id=v_resolution;
 end if;
 update public.sales_return_quarantine set status=v_disposition,resolution_id=v_resolution where id=p_quarantine_id;
 perform public.append_inventory_accounting_checkpoint(v_operation,'inventory_applied','completed','sales_return_quarantine_resolution',v_resolution,jsonb_build_object('stock_movement_count',(select count(*) from public.sales_return_quarantine_resolution_movements where resolution_id=v_resolution),'disposition',v_disposition));
 perform public.append_inventory_accounting_checkpoint(v_operation,'journal_posted','completed','journal_entry',v_entry,jsonb_build_object('inventory_value',v_cost,'from_account','1106'));
 perform public.append_inventory_accounting_checkpoint(v_operation,'invariants_verified','completed','sales_return_quarantine_resolution',v_resolution,jsonb_build_object('quarantine_status',v_disposition));
 update public.inventory_accounting_operations set outcome='completed',completed_at=clock_timestamp(),after_snapshot=jsonb_build_object('resolution_id',v_resolution,'status',v_disposition) where id=v_operation;
 perform public.append_inventory_accounting_checkpoint(v_operation,'completed','completed','sales_return_quarantine_resolution',v_resolution,jsonb_build_object('status',v_disposition));
 return jsonb_build_object('resolution_id',v_resolution,'operation_id',v_operation,'disposition',v_disposition,'replayed',false);
exception when others then perform set_config('app.skip_stock_adjustment_trigger','',true);raise;
end;$function$;

CREATE OR REPLACE FUNCTION public.restore_product_conversion_state(p_product_id uuid, p_reason text DEFAULT NULL::text, p_restore_inventory boolean DEFAULT false, p_conversion_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_product public.products;
  v_log public.user_activity_log;
  v_original_state jsonb;
  v_restore_reason text;
  v_restore_reference text;
  v_original_purchase_treatment text;
  v_original_product_type text;
  v_original_track_stock boolean;
  v_original_inventory_qty integer := 0;
  v_original_stock_qty integer := 0;
  v_original_min_stock integer := 0;
  v_original_max_stock integer := 0;
  v_inventory_value numeric(14,2) := 0;
  v_blocking_activity_count integer := 0;
  v_inventory_account_id uuid;
  v_workshop_consumables_account_id uuid;
  v_entry_id uuid;
  v_restored_inventory_qty integer := 0;
  v_restored_stock_qty integer := 0;
begin
  if p_product_id is null then
    raise exception 'Product ID is required';
  end if;

  select *
    into v_product
    from public.products
   where id = p_product_id
     and tenant_id = public.user_tenant_id()
   for update;

  if not found then
    raise exception 'Product not found or not accessible';
  end if;

  select *
    into v_log
    from public.user_activity_log
   where tenant_id = v_product.tenant_id
     and action = 'product_conversion'
     and details->>'product_id' = v_product.id::text
     and coalesce((details->>'restored')::boolean, false) = false
     and (
       p_conversion_reference is null
       or details->>'conversion_reference' = p_conversion_reference
     )
   order by created_at desc
   limit 1
   for update;

  if not found then
    raise exception 'No unreversed product conversion snapshot found for product %', v_product.name;
  end if;

  v_original_state := v_log.details->'original_state';

  if v_original_state is null then
    raise exception 'The selected conversion does not contain a reversible snapshot';
  end if;

  v_original_purchase_treatment := coalesce(v_original_state->>'purchase_treatment', 'inventory');
  v_original_product_type := coalesce(v_original_state->>'product_type', 'product');
  v_original_track_stock := coalesce((v_original_state->>'track_stock')::boolean, true);
  v_original_inventory_qty := coalesce((v_original_state->>'inventory_qty')::integer, 0);
  v_original_stock_qty := coalesce((v_original_state->>'stock_quantity')::integer, 0);
  v_original_min_stock := coalesce((v_original_state->>'min_stock_level')::integer, 0);
  v_original_max_stock := coalesce((v_original_state->>'max_stock_level')::integer, 0);
  v_inventory_value := coalesce((v_log.details->>'inventory_value')::numeric, 0);
  v_restore_reason := coalesce(
    nullif(trim(p_reason), ''),
    'Restauración de estado original del producto'
  );
  v_restore_reference := format(
    'product_restore:%s:%s',
    v_product.id,
    extract(epoch from clock_timestamp())::bigint
  );

  if p_restore_inventory then
    select case
             when exists (
               select 1
                 from public.stock_adjustments sa
                where sa.tenant_id = v_product.tenant_id
                  and sa.product_id = v_product.id
                  and sa.created_at > v_log.created_at
                  and coalesce(sa.reference, '') <> coalesce(v_log.details->>'conversion_reference', '')
             ) then 1
             when exists (
               select 1
                 from public.stock_movements sm
                where sm.tenant_id = v_product.tenant_id
                  and sm.product_id = v_product.id
                  and sm.created_at > v_log.created_at
             ) then 1
             when exists (
               select 1
                 from public.sales_invoices si
                 cross join lateral jsonb_array_elements(coalesce(si.items, '[]'::jsonb)) item
                where si.tenant_id = v_product.tenant_id
                  and si.created_at > v_log.created_at
                  and lower(coalesce(si.status, 'draft')) not in (
                    'draft','borrador',
                    'sent','enviado','enviada','issued','emitido','emitida',
                    'cancelled','cancelado','cancelada','anulado','anulada'
                  )
                  and nullif(item->>'product_id', '')::uuid = v_product.id
             ) then 1
             when exists (
               select 1
                 from public.purchase_invoices pi
                 cross join lateral jsonb_array_elements(coalesce(pi.items, '[]'::jsonb)) item
                where pi.tenant_id = v_product.tenant_id
                  and pi.created_at > v_log.created_at
                  and pi.status not in ('draft', 'cancelled')
                  and nullif(item->>'product_id', '')::uuid = v_product.id
             ) then 1
             else 0
           end
      into v_blocking_activity_count;

    if v_blocking_activity_count > 0 then
      raise exception
        'No es seguro restaurar stock/valor para el producto % porque hubo actividad después de la conversión.',
        v_product.name
        using errcode = 'check_violation',
              hint = 'Restaura solo la configuración con p_restore_inventory = false, o revisa manualmente compras/ventas posteriores.';
    end if;
  end if;

  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  v_restored_inventory_qty := case when p_restore_inventory then v_original_inventory_qty else 0 end;
  v_restored_stock_qty := case when p_restore_inventory then v_original_stock_qty else 0 end;

  update public.products
     set purchase_treatment = v_original_purchase_treatment,
         product_type = v_original_product_type,
         track_stock = v_original_track_stock,
         inventory_qty = v_restored_inventory_qty,
         stock_quantity = v_restored_stock_qty,
         min_stock_level = v_original_min_stock,
         max_stock_level = v_original_max_stock,
         updated_at = now()
   where id = v_product.id
   returning * into v_product;

  if p_restore_inventory and v_original_inventory_qty > 0 then
    insert into public.stock_adjustments (
      tenant_id,
      product_id,
      adjustment_type,
      quantity,
      stock_before,
      stock_after,
      reason,
      reference,
      created_by,
      created_at
    ) values (
      v_product.tenant_id,
      v_product.id,
      'correction',
      v_original_inventory_qty,
      0,
      v_original_inventory_qty,
      v_restore_reason,
      v_restore_reference,
      auth.uid(),
      now()
    );

    if v_inventory_value > 0 then
      v_inventory_account_id := public.ensure_account(
        v_product.tenant_id,
        '1105',
        'Inventarios',
        'asset',
        'currentAsset',
        'Valor del inventario de productos',
        null
      );

      v_workshop_consumables_account_id := public.ensure_account(
        v_product.tenant_id,
        '5101',
        'Consumibles de Taller',
        'expense',
        'costOfGoodsSold',
        'Materiales y consumibles de uso rápido aplicados directamente en el taller',
        null
      );

      v_entry_id := gen_random_uuid();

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
        public.get_next_document_number(v_product.tenant_id, 'journal_entry'),
        public.accounting_day_internal(v_product.tenant_id, now()),
        format('%s - %s', v_restore_reason, v_product.name),
        'adjustment',
        'product_restore',
        v_product.id::text,
        'posted',
        v_inventory_value,
        v_inventory_value,
        now(),
        now()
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
        'Inventarios',
        format('%s - %s', v_restore_reason, v_product.name),
        v_inventory_value,
        0,
        now(),
        now()
      ), (
        gen_random_uuid(),
        v_entry_id,
        v_workshop_consumables_account_id,
        v_product.tenant_id,
        '5101',
        'Consumibles de Taller',
        format('%s - %s', v_restore_reason, v_product.name),
        0,
        v_inventory_value,
        now(),
        now()
      );
    end if;
  end if;

  update public.user_activity_log
     set details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
       'restored', true,
       'restored_at', now(),
       'restored_by', auth.uid(),
       'restore_reference', v_restore_reference,
       'restored_inventory', p_restore_inventory,
       'restore_journal_entry_id', v_entry_id,
       'restore_reason', v_restore_reason
     )
   where id = v_log.id;

  insert into public.user_activity_log (
    tenant_id,
    user_id,
    action,
    details,
    performed_by,
    created_at
  ) values (
    v_product.tenant_id,
    auth.uid(),
    'product_conversion_restore',
    jsonb_build_object(
      'product_id', v_product.id,
      'product_name', v_product.name,
      'source_conversion_reference', v_log.details->>'conversion_reference',
      'restore_reference', v_restore_reference,
      'restore_reason', v_restore_reason,
      'restored_inventory', p_restore_inventory,
      'restored_inventory_qty', v_restored_inventory_qty,
      'restored_stock_qty', v_restored_stock_qty,
      'journal_entry_id', v_entry_id,
      'product_state_after_restore', jsonb_build_object(
        'purchase_treatment', coalesce(v_product.purchase_treatment, 'inventory'),
        'product_type', coalesce(v_product.product_type, 'product'),
        'track_stock', coalesce(v_product.track_stock, true),
        'inventory_qty', coalesce(v_product.inventory_qty, 0),
        'stock_quantity', coalesce(v_product.stock_quantity, 0),
        'min_stock_level', coalesce(v_product.min_stock_level, 0),
        'max_stock_level', coalesce(v_product.max_stock_level, 0)
      )
    ),
    auth.uid(),
    now()
  );

  perform set_config('app.skip_stock_adjustment_trigger', '', true);

  return jsonb_build_object(
    'product', to_jsonb(v_product),
    'source_conversion_reference', v_log.details->>'conversion_reference',
    'restore_reference', v_restore_reference,
    'restored_inventory', p_restore_inventory,
    'blocking_activity_count', v_blocking_activity_count,
    'journal_entry_id', v_entry_id
  );
exception
  when others then
    perform set_config('app.skip_stock_adjustment_trigger', '', true);
    raise;
end;
$function$;

CREATE OR REPLACE FUNCTION public.void_purchase_credit_note(p_credit_note_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid:=public.user_tenant_id(); v_actor_id uuid:=auth.uid();
  v_note public.purchase_credit_notes%rowtype; v_operation_id uuid:=gen_random_uuid(); v_journal_id uuid:=gen_random_uuid();
  v_line record;
begin
  if v_actor_id is null or v_tenant_id is null then raise exception 'Authenticated employee tenant is required'; end if;
  if nullif(btrim(p_reason),'') is null or nullif(btrim(p_idempotency_key),'') is null then raise exception 'Credit note void reason and idempotency key are required'; end if;
  select * into v_note from public.purchase_credit_notes where id=p_credit_note_id and tenant_id=v_tenant_id for update;
  if not found then raise exception 'Purchase credit note not found for current tenant'; end if;
  if v_note.status='voided' then
    if v_note.void_idempotency_key=btrim(p_idempotency_key) then return jsonb_build_object('purchase_credit_note_id',v_note.id,'operation_id',v_note.void_operation_id,'replayed',true); end if;
    raise exception 'Purchase credit note is already voided';
  end if;
  if v_note.official_dte_status='issued' then raise exception 'Issued tax credit notes require an official reversal document'; end if;
  insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,old_status,new_status,context)
  values(v_operation_id,v_tenant_id,format('purchase_credit_note_void:%s:%s',p_credit_note_id,btrim(p_idempotency_key)),'purchase_credit_note','void','purchase_credit_note',p_credit_note_id,v_actor_id,'database_command','posted','voided',jsonb_build_object('reason',btrim(p_reason)));
  insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,reversal_of_id,created_at,updated_at)
  values(v_journal_id,v_tenant_id,public.get_next_document_number(v_tenant_id,'journal_entry'),public.accounting_day_internal(v_tenant_id, clock_timestamp()),format('Anulación %s: %s',v_note.credit_note_number,btrim(p_reason)),'credit_note_void','purchase_credit_notes',p_credit_note_id::text,'posted',v_note.total_amount,v_note.total_amount,v_operation_id,'purchase_credit_note',p_credit_note_id,v_actor_id,v_note.journal_entry_id,now(),now());
  for v_line in select * from public.journal_lines where entry_id=v_note.journal_entry_id loop
    insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)
    values(gen_random_uuid(),v_tenant_id,v_journal_id,v_line.account_id,v_line.account_code,v_line.account_name,format('Anulación %s',v_note.credit_note_number),v_line.credit_amount,v_line.debit_amount,now(),now());
  end loop;
  update public.purchase_credit_notes set status='voided',void_operation_id=v_operation_id,void_journal_entry_id=v_journal_id,void_idempotency_key=btrim(p_idempotency_key),voided_at=clock_timestamp(),voided_by=v_actor_id,void_reason=btrim(p_reason) where id=p_credit_note_id;
  perform public.recalculate_purchase_invoice_settlement(v_note.purchase_invoice_id);
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'inventory_applied','completed','purchase_credit_note',p_credit_note_id,jsonb_build_object('movement_count',0));
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'journal_reversed','completed','journal_entry',v_journal_id,jsonb_build_object('reversal_of_id',v_note.journal_entry_id));
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'invariants_verified','completed','purchase_credit_note',p_credit_note_id,jsonb_build_object('balanced_journal',true));
  update public.inventory_accounting_operations set outcome='completed',completed_at=clock_timestamp(),after_snapshot=jsonb_build_object('status','voided') where id=v_operation_id;
  perform public.append_inventory_accounting_checkpoint(v_operation_id,'completed','completed','purchase_credit_note',p_credit_note_id,jsonb_build_object('status','voided'));
  return jsonb_build_object('purchase_credit_note_id',p_credit_note_id,'operation_id',v_operation_id,'replayed',false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.void_purchase_receipt_documented_loss(p_resolution_group_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_actor_id uuid := auth.uid();
  v_operation_key text;
  v_existing_operation public.inventory_accounting_operations%rowtype;
  v_original_operation_id uuid;
  v_original_journal_id uuid;
  v_original_journal public.journal_entries%rowtype;
  v_void_group_id uuid := gen_random_uuid();
  v_operation_id uuid := gen_random_uuid();
  v_journal_id uuid := gen_random_uuid();
  v_count integer;
  v_line record;
begin
  if v_actor_id is null or v_tenant_id is null then
    raise exception 'Authenticated employee tenant is required';
  end if;
  if nullif(btrim(p_reason), '') is null
     or nullif(btrim(p_idempotency_key), '') is null then
    raise exception 'Documented loss void reason and idempotency key are required';
  end if;

  v_operation_key := format(
    'purchase_receipt_resolution_loss_void:%s:%s',
    p_resolution_group_id,
    btrim(p_idempotency_key)
  );
  select *
    into v_existing_operation
  from public.inventory_accounting_operations operation
  where operation.tenant_id = v_tenant_id
    and operation.operation_key = v_operation_key;
  if found then
    return jsonb_build_object(
      'resolution_group_id', p_resolution_group_id,
      'void_resolution_group_id', v_existing_operation.document_id,
      'operation_id', v_existing_operation.id,
      'journal_entry_id',
        (
          select allocation.journal_entry_id
          from public.purchase_receipt_resolution_allocations allocation
          where allocation.tenant_id = v_tenant_id
            and allocation.resolution_group_id
              = v_existing_operation.document_id
            and allocation.outcome = 'documented_loss_reversal'
          order by allocation.id
          limit 1
        ),
      'replayed', true
    );
  end if;

  perform 1
  from public.purchase_receipt_resolution_allocations allocation
  where allocation.tenant_id = v_tenant_id
    and allocation.resolution_group_id = p_resolution_group_id
    and allocation.outcome = 'documented_loss'
  order by allocation.id
  for update;

  select count(*)::integer
  into v_count
  from public.purchase_receipt_resolution_allocations allocation
  where allocation.tenant_id = v_tenant_id
    and allocation.resolution_group_id = p_resolution_group_id
    and allocation.outcome = 'documented_loss';

  if v_count = 0 then
    raise exception 'Documented loss resolution group not found';
  end if;

  select
    allocation.operation_id,
    allocation.journal_entry_id
  into
    v_original_operation_id,
    v_original_journal_id
  from public.purchase_receipt_resolution_allocations allocation
  where allocation.tenant_id = v_tenant_id
    and allocation.resolution_group_id = p_resolution_group_id
    and allocation.outcome = 'documented_loss'
  order by allocation.id
  limit 1;
  if exists (
    select 1
    from public.purchase_receipt_resolution_allocations reversal
    join public.purchase_receipt_resolution_allocations original
      on original.id = reversal.reversal_of_allocation_id
     and original.tenant_id = reversal.tenant_id
    where original.tenant_id = v_tenant_id
      and original.resolution_group_id = p_resolution_group_id
      and reversal.outcome = 'documented_loss_reversal'
  ) then
    raise exception 'Documented loss resolution is already voided';
  end if;
  if exists (
    select 1
    from public.purchase_receipt_resolution_allocations allocation
    where allocation.tenant_id = v_tenant_id
      and allocation.resolution_group_id = p_resolution_group_id
      and (
        allocation.operation_id <> v_original_operation_id
        or allocation.journal_entry_id <> v_original_journal_id
      )
  ) then
    raise exception 'Documented loss resolution group has inconsistent evidence';
  end if;

  select *
    into v_original_journal
  from public.journal_entries journal
  where journal.id = v_original_journal_id
    and journal.tenant_id = v_tenant_id;
  if not found or v_original_journal.status <> 'posted' then
    raise exception 'Original documented loss journal is not posted';
  end if;

  insert into public.inventory_accounting_operations (
    id,
    tenant_id,
    operation_key,
    source_channel,
    action,
    document_type,
    document_id,
    actor_id,
    executor,
    context
  ) values (
    v_operation_id,
    v_tenant_id,
    v_operation_key,
    'purchase_receipt_resolution',
    'void',
    'purchase_receipt_resolution_loss',
    v_void_group_id,
    v_actor_id,
    'database_command',
    jsonb_build_object(
      'original_resolution_group_id', p_resolution_group_id,
      'original_operation_id', v_original_operation_id,
      'reason', btrim(p_reason),
      'stock_effect', 'none'
    )
  );

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'accepted',
    'started',
    'purchase_receipt_resolution_loss',
    p_resolution_group_id,
    jsonb_build_object('reason', btrim(p_reason))
  );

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
    operation_id,
    source_document_type,
    source_document_id,
    created_by,
    reversal_of_id,
    created_at,
    updated_at
  ) values (
    v_journal_id,
    v_tenant_id,
    public.get_next_document_number(v_tenant_id, 'journal_entry'),
    public.accounting_day_internal(v_tenant_id, clock_timestamp()),
    format(
      'Anulación de pérdida documentada: %s',
      btrim(p_reason)
    ),
    'purchase_receipt_loss_void',
    'purchase_receipt_resolutions',
    v_void_group_id::text,
    'posted',
    v_original_journal.total_credit,
    v_original_journal.total_debit,
    v_operation_id,
    'purchase_receipt_resolution_loss',
    v_void_group_id,
    v_actor_id,
    v_original_journal.id,
    clock_timestamp(),
    clock_timestamp()
  );

  for v_line in
    select *
    from public.journal_lines journal_line
    where journal_line.entry_id = v_original_journal.id
    order by journal_line.id
  loop
    insert into public.journal_lines (
      id,
      tenant_id,
      entry_id,
      account_id,
      account_code,
      account_name,
      description,
      debit_amount,
      credit_amount,
      created_at,
      updated_at
    ) values (
      gen_random_uuid(),
      v_tenant_id,
      v_journal_id,
      v_line.account_id,
      v_line.account_code,
      v_line.account_name,
      format('Anulación: %s', v_line.description),
      v_line.credit_amount,
      v_line.debit_amount,
      clock_timestamp(),
      clock_timestamp()
    );
  end loop;

  insert into public.purchase_receipt_resolution_allocations (
    tenant_id,
    case_id,
    resolution_group_id,
    outcome,
    resolved_quantity,
    net_amount,
    operation_id,
    journal_entry_id,
    reversal_of_allocation_id,
    reason,
    resolved_at,
    created_by
  )
  select
    original.tenant_id,
    original.case_id,
    v_void_group_id,
    'documented_loss_reversal',
    original.resolved_quantity,
    original.net_amount,
    v_operation_id,
    v_journal_id,
    original.id,
    btrim(p_reason),
    clock_timestamp(),
    v_actor_id
  from public.purchase_receipt_resolution_allocations original
  where original.tenant_id = v_tenant_id
    and original.resolution_group_id = p_resolution_group_id
    and original.outcome = 'documented_loss'
  order by original.id;

  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'inventory_applied',
    'completed',
    'purchase_receipt_resolution_loss',
    p_resolution_group_id,
    jsonb_build_object('movement_count', 0, 'stock_effect', 'none')
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'journal_reversed',
    'completed',
    'journal_entry',
    v_journal_id,
    jsonb_build_object('reversal_of_id', v_original_journal.id)
  );
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'invariants_verified',
    'completed',
    'purchase_receipt_resolution_loss',
    p_resolution_group_id,
    jsonb_build_object('balanced_journal', true, 'stock_effect', 'none')
  );
  update public.inventory_accounting_operations
  set
    outcome = 'completed',
    completed_at = clock_timestamp(),
    after_snapshot = jsonb_build_object(
      'original_resolution_group_id', p_resolution_group_id,
      'void_resolution_group_id', v_void_group_id,
      'journal_entry_id', v_journal_id
    )
  where id = v_operation_id
    and tenant_id = v_tenant_id;
  perform public.append_inventory_accounting_checkpoint(
    v_operation_id,
    'completed',
    'completed',
    'purchase_receipt_resolution_loss',
    p_resolution_group_id,
    jsonb_build_object('void_resolution_group_id', v_void_group_id)
  );

  return jsonb_build_object(
    'resolution_group_id', p_resolution_group_id,
    'void_resolution_group_id', v_void_group_id,
    'operation_id', v_operation_id,
    'journal_entry_id', v_journal_id,
    'replayed', false
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.void_purchase_supplier_refund(p_refund_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_refund public.purchase_supplier_refunds%rowtype;v_op uuid:=gen_random_uuid();v_journal uuid:=gen_random_uuid();v_original public.journal_entries%rowtype;
begin if v_actor is null or v_tenant is null or nullif(btrim(p_reason),'')is null or nullif(btrim(p_idempotency_key),'')is null then raise exception'Authenticated tenant, void reason, and idempotency key are required';end if;
 select * into v_refund from public.purchase_supplier_refunds where id=p_refund_id and tenant_id=v_tenant for update;if not found then raise exception'Supplier refund not found';end if;if v_refund.status='voided'then if v_refund.void_idempotency_key=btrim(p_idempotency_key)then return jsonb_build_object('refund_id',v_refund.id,'operation_id',v_refund.void_operation_id,'replayed',true);end if;raise exception'Supplier refund already voided';end if;
 select * into v_original from public.journal_entries where id=v_refund.journal_entry_id;
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,context)values(v_op,v_tenant,format('purchase_supplier_refund_void:%s:%s',v_refund.id,btrim(p_idempotency_key)),'purchase_supplier_refund','void','purchase_supplier_refund',v_refund.id,v_actor,'database_command',jsonb_build_object('reversal_of_operation_id',v_refund.operation_id));
 insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,reversal_of_id)values(v_journal,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, now()),'Anulación '||v_original.description,'refund_void','purchase_supplier_refunds',v_refund.id::text||':void','posted',v_refund.amount,v_refund.amount,v_op,'purchase_supplier_refund',v_refund.id,v_actor,v_original.id);
 insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount)select gen_random_uuid(),tenant_id,v_journal,account_id,account_code,account_name,'Anulación '||description,credit_amount,debit_amount from public.journal_lines where entry_id=v_original.id;
 update public.purchase_supplier_refunds set status='voided',void_operation_id=v_op,void_journal_entry_id=v_journal,void_idempotency_key=btrim(p_idempotency_key),voided_at=now(),voided_by=v_actor,void_reason=btrim(p_reason)where id=v_refund.id;perform public.recalculate_purchase_invoice_settlement(v_refund.purchase_invoice_id);perform public.append_inventory_accounting_checkpoint(v_op,'inventory_applied','completed','purchase_supplier_refund',v_refund.id,jsonb_build_object('movement_count',0));perform public.append_inventory_accounting_checkpoint(v_op,'journal_reversed','completed','journal_entry',v_journal,jsonb_build_object('reversal_of_id',v_original.id));perform public.complete_inventory_accounting_operation(v_op,v_tenant,jsonb_build_object('refund_id',v_refund.id,'voided',true));return jsonb_build_object('refund_id',v_refund.id,'operation_id',v_op,'replayed',false);end;$function$;

CREATE OR REPLACE FUNCTION public.void_sales_credit_note(p_credit_note_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_note public.sales_credit_notes%rowtype;v_operation uuid:=gen_random_uuid();v_journal uuid:=gen_random_uuid();v_line record;
begin
 if v_actor is null or v_tenant is null then raise exception'Authenticated employee tenant is required';end if;if nullif(btrim(p_reason),'')is null or nullif(btrim(p_idempotency_key),'')is null then raise exception'Sales credit void reason and idempotency key are required';end if;
 select * into v_note from public.sales_credit_notes where id=p_credit_note_id and tenant_id=v_tenant for update;if not found then raise exception'Sales credit note not found';end if;
 if v_note.status='voided'then if v_note.void_idempotency_key=btrim(p_idempotency_key)then return jsonb_build_object('sales_credit_note_id',v_note.id,'operation_id',v_note.void_operation_id,'replayed',true);end if;raise exception'Sales credit note already voided';end if;
 if v_note.official_dte_status='issued'then raise exception'Issued tax credit notes require an official reversal document';end if;
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,old_status,new_status,context)values(v_operation,v_tenant,format('sales_credit_void:%s:%s',p_credit_note_id,btrim(p_idempotency_key)),'sales_credit_note','void','sales_credit_note',p_credit_note_id,v_actor,'database_command','posted','voided',jsonb_build_object('reason',btrim(p_reason)));
 insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,reversal_of_id,created_at,updated_at)
 values(v_journal,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, now()),format('Anulación %s: %s',v_note.credit_note_number,btrim(p_reason)),'credit_note_void','sales_credit_notes',p_credit_note_id::text,'posted',v_note.total_amount+v_note.cost_amount,v_note.total_amount+v_note.cost_amount,v_operation,'sales_credit_note',p_credit_note_id,v_actor,v_note.journal_entry_id,now(),now());
 for v_line in select * from public.journal_lines where entry_id=v_note.journal_entry_id loop insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)values(gen_random_uuid(),v_tenant,v_journal,v_line.account_id,v_line.account_code,v_line.account_name,'Anulación '||v_note.credit_note_number,v_line.credit_amount,v_line.debit_amount,now(),now());end loop;
 update public.sales_credit_notes set status='voided',void_operation_id=v_operation,void_journal_entry_id=v_journal,void_idempotency_key=btrim(p_idempotency_key),voided_at=now(),voided_by=v_actor,void_reason=btrim(p_reason)where id=p_credit_note_id;
 perform public.recalculate_sales_invoice_settlement(v_note.sales_invoice_id);perform public.append_inventory_accounting_checkpoint(v_operation,'inventory_applied','completed','sales_credit_note',p_credit_note_id,jsonb_build_object('movement_count',0));perform public.append_inventory_accounting_checkpoint(v_operation,'journal_reversed','completed','journal_entry',v_journal,jsonb_build_object('reversal_of_id',v_note.journal_entry_id));perform public.append_inventory_accounting_checkpoint(v_operation,'invariants_verified','completed','sales_credit_note',p_credit_note_id,jsonb_build_object('balanced',true));update public.inventory_accounting_operations set outcome='completed',completed_at=now(),after_snapshot=jsonb_build_object('status','voided')where id=v_operation;perform public.append_inventory_accounting_checkpoint(v_operation,'completed','completed','sales_credit_note',p_credit_note_id,jsonb_build_object('status','voided'));
 return jsonb_build_object('sales_credit_note_id',p_credit_note_id,'operation_id',v_operation,'replayed',false);
end;$function$;

CREATE OR REPLACE FUNCTION public.void_sales_customer_refund(p_refund_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_refund public.sales_customer_refunds%rowtype;v_op uuid:=gen_random_uuid();v_journal uuid:=gen_random_uuid();v_original public.journal_entries%rowtype;
begin if v_actor is null or v_tenant is null or nullif(btrim(p_reason),'')is null or nullif(btrim(p_idempotency_key),'')is null then raise exception'Authenticated tenant, void reason, and idempotency key are required';end if;
 select * into v_refund from public.sales_customer_refunds where id=p_refund_id and tenant_id=v_tenant for update;if not found then raise exception'Customer refund not found';end if;if v_refund.status='voided'then if v_refund.void_idempotency_key=btrim(p_idempotency_key)then return jsonb_build_object('refund_id',v_refund.id,'operation_id',v_refund.void_operation_id,'replayed',true);end if;raise exception'Customer refund already voided';end if;
 select * into v_original from public.journal_entries where id=v_refund.journal_entry_id;
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,context)values(v_op,v_tenant,format('sales_customer_refund_void:%s:%s',v_refund.id,btrim(p_idempotency_key)),'sales_customer_refund','void','sales_customer_refund',v_refund.id,v_actor,'database_command',jsonb_build_object('reversal_of_operation_id',v_refund.operation_id));
 insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,reversal_of_id)values(v_journal,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, now()),'Anulación '||v_original.description,'refund_void','sales_customer_refunds',v_refund.id::text||':void','posted',v_refund.amount,v_refund.amount,v_op,'sales_customer_refund',v_refund.id,v_actor,v_original.id);
 insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount)select gen_random_uuid(),tenant_id,v_journal,account_id,account_code,account_name,'Anulación '||description,credit_amount,debit_amount from public.journal_lines where entry_id=v_original.id;
 update public.sales_customer_refunds set status='voided',void_operation_id=v_op,void_journal_entry_id=v_journal,void_idempotency_key=btrim(p_idempotency_key),voided_at=now(),voided_by=v_actor,void_reason=btrim(p_reason)where id=v_refund.id;perform public.recalculate_sales_invoice_settlement(v_refund.sales_invoice_id);perform public.append_inventory_accounting_checkpoint(v_op,'inventory_applied','completed','sales_customer_refund',v_refund.id,jsonb_build_object('movement_count',0));perform public.append_inventory_accounting_checkpoint(v_op,'journal_reversed','completed','journal_entry',v_journal,jsonb_build_object('reversal_of_id',v_original.id));perform public.complete_inventory_accounting_operation(v_op,v_tenant,jsonb_build_object('refund_id',v_refund.id,'voided',true));return jsonb_build_object('refund_id',v_refund.id,'operation_id',v_op,'replayed',false);end;$function$;

CREATE OR REPLACE FUNCTION public.void_sales_return_quarantine_resolution(p_resolution_id uuid, p_reason text, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
 v_tenant uuid:=public.user_tenant_id();v_actor uuid:=auth.uid();v_resolution public.sales_return_quarantine_resolutions%rowtype;v_quarantine public.sales_return_quarantine%rowtype;
 v_operation uuid:=gen_random_uuid();v_mapping record;v_product public.products%rowtype;v_before integer;v_after integer;v_reversal uuid;
 v_entry uuid;v_line record;v_amount numeric:=0;v_description text:='Anulación de resolución de cuarentena';
begin
 if v_actor is null or v_tenant is null then raise exception 'Authenticated employee tenant is required';end if;
 if nullif(btrim(p_reason),'') is null or nullif(btrim(p_idempotency_key),'') is null then raise exception 'Quarantine resolution void reason and idempotency key are required';end if;
 select * into v_resolution from public.sales_return_quarantine_resolutions where id=p_resolution_id and tenant_id=v_tenant for update;
 if not found then raise exception 'Quarantine resolution not found for current tenant';end if;
 if v_resolution.status='voided' then
  if v_resolution.void_idempotency_key=btrim(p_idempotency_key) then return jsonb_build_object('resolution_id',v_resolution.id,'operation_id',v_resolution.void_operation_id,'replayed',true);end if;
  raise exception 'Quarantine resolution is already voided';
 end if;
 select * into v_quarantine from public.sales_return_quarantine where id=v_resolution.quarantine_id and tenant_id=v_tenant for update;
 insert into public.inventory_accounting_operations(id,tenant_id,operation_key,source_channel,action,document_type,document_id,actor_id,executor,old_status,new_status,context)
 values(v_operation,v_tenant,format('sales_return_quarantine_void:%s:%s',p_resolution_id,btrim(p_idempotency_key)),'sales_return','void','sales_return_quarantine_resolution',p_resolution_id,v_actor,'database_command',v_resolution.disposition,'held',jsonb_build_object('reason',btrim(p_reason)));
 perform public.append_inventory_accounting_checkpoint(v_operation,'accepted','started','sales_return_quarantine_resolution',p_resolution_id,jsonb_build_object('reason',btrim(p_reason)));
 perform set_config('app.skip_stock_adjustment_trigger','true',true);
 if v_resolution.disposition='released' then
  for v_mapping in select * from public.sales_return_quarantine_resolution_movements where resolution_id=p_resolution_id and tenant_id=v_tenant order by product_id,id loop
   select * into v_product from public.products where id=v_mapping.product_id and tenant_id=v_tenant for update;
   if coalesce(v_product.inventory_qty,0)<>coalesce(v_product.stock_quantity,0) then raise exception 'Product stock columns disagree; quarantine resolution void blocked';end if;
   v_before:=coalesce(v_product.inventory_qty,0);if v_before<v_mapping.quantity then raise exception 'Insufficient stock to void quarantine release';end if;v_after:=v_before-v_mapping.quantity;
   update public.products set inventory_qty=v_after,stock_quantity=v_after where id=v_product.id;
   v_reversal:=gen_random_uuid();
   insert into public.stock_movements(id,tenant_id,product_id,type,movement_type,quantity,reference,notes,date,created_at,updated_at,operation_id,source_document_type,source_document_id,created_by,stock_before,stock_after,reversal_of_id)
   values(v_reversal,v_tenant,v_product.id,'OUT','sales_return_quarantine_release_reversal',-v_mapping.quantity,'sales_return_quarantine_resolution:'||p_resolution_id||':void',v_description,now(),now(),now(),v_operation,'sales_return_quarantine_resolution',p_resolution_id,v_actor,v_before,v_after,v_mapping.stock_movement_id);
  end loop;
 end if;
 perform set_config('app.skip_stock_adjustment_trigger','',true);
 if v_resolution.journal_entry_id is not null then
  select total_debit into v_amount from public.journal_entries where id=v_resolution.journal_entry_id;
  v_entry:=gen_random_uuid();
  insert into public.journal_entries(id,tenant_id,entry_number,entry_date,description,type,source_module,source_reference,status,total_debit,total_credit,operation_id,source_document_type,source_document_id,created_by,reversal_of_id,created_at,updated_at)
  values(v_entry,v_tenant,public.get_next_document_number(v_tenant,'journal_entry'),public.accounting_day_internal(v_tenant, now()),v_description,'quarantine_resolution_void','sales_return_quarantine',p_resolution_id::text,'posted',v_amount,v_amount,v_operation,'sales_return_quarantine_resolution',p_resolution_id,v_actor,v_resolution.journal_entry_id,now(),now());
  for v_line in select * from public.journal_lines where entry_id=v_resolution.journal_entry_id loop
   insert into public.journal_lines(id,tenant_id,entry_id,account_id,account_code,account_name,description,debit_amount,credit_amount,created_at,updated_at)
   values(gen_random_uuid(),v_tenant,v_entry,v_line.account_id,v_line.account_code,v_line.account_name,v_description,v_line.credit_amount,v_line.debit_amount,now(),now());
  end loop;
 end if;
 update public.sales_return_quarantine_resolutions set status='voided',void_operation_id=v_operation,void_journal_entry_id=v_entry,void_idempotency_key=btrim(p_idempotency_key),voided_at=clock_timestamp(),voided_by=v_actor,void_reason=btrim(p_reason) where id=p_resolution_id;
 update public.sales_return_quarantine set status='held',resolution_id=null where id=v_resolution.quarantine_id;
 perform public.append_inventory_accounting_checkpoint(v_operation,'inventory_applied','completed','sales_return_quarantine_resolution',p_resolution_id,jsonb_build_object('reversal_count',(select count(*) from public.stock_movements where operation_id=v_operation)));
 perform public.append_inventory_accounting_checkpoint(v_operation,'journal_reversed','completed','journal_entry',v_entry,jsonb_build_object('reversal_of',v_resolution.journal_entry_id));
 perform public.append_inventory_accounting_checkpoint(v_operation,'invariants_verified','completed','sales_return_quarantine_resolution',p_resolution_id,jsonb_build_object('quarantine_status','held'));
 update public.inventory_accounting_operations set outcome='completed',completed_at=clock_timestamp(),after_snapshot=jsonb_build_object('resolution_id',p_resolution_id,'status','voided') where id=v_operation;
 perform public.append_inventory_accounting_checkpoint(v_operation,'completed','completed','sales_return_quarantine_resolution',p_resolution_id,jsonb_build_object('status','voided'));
 return jsonb_build_object('resolution_id',p_resolution_id,'operation_id',v_operation,'replayed',false);
exception when others then perform set_config('app.skip_stock_adjustment_trigger','',true);raise;
end;$function$;

commit;
