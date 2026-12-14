-- El detalle de un movimiento de la bodega, en una lectura (2026-12-14).
--
-- El dueño, sobre la tarjeta de existencias de un producto: «haz que esos
-- movimientos sean cliqueables… la factura de compra o la venta misma… como
-- floating block, sin navegar afuera». Cada fila de «Costo» y «Movimientos»
-- abre un bloque con su documento. La app pide una sola cosa: el movimiento.
--
-- `stock_movement_detail_v1` devuelve el movimiento, lo que la tarjeta de costo
-- dice de él (costo, promedio y stock antes y después) y su documento: la
-- compra o la venta con sus líneas, fotos, totales y pagos, el conteo, la
-- regularización o el juego. Sólo lectura, del taller de quien pregunta; son
-- los mismos documentos que ya puede abrir.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.stock_movement_detail_v1(p_movement_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_movement public.stock_movements%rowtype;
  v_product public.products%rowtype;
  v_card public.product_cost_ledger%rowtype;
  v_average_before numeric;
  v_stock_before numeric;
  v_type text;
  v_reference_id uuid;
  v_sale public.sales_invoices%rowtype;
  v_purchase public.purchase_invoices%rowtype;
  v_receipt public.purchase_receipts%rowtype;
  v_adjustment public.stock_adjustments%rowtype;
  v_lines jsonb := '[]'::jsonb;
  v_payments jsonb := '[]'::jsonb;
  v_job jsonb;
  v_gross numeric;
  v_charged numeric;
  v_document jsonb;
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;

  select * into v_movement
    from public.stock_movements movement
   where movement.id = p_movement_id
     and movement.tenant_id = v_tenant_id;
  if not found then
    raise exception 'Stock movement not found or not accessible' using errcode = 'P0002';
  end if;

  select * into v_product
    from public.products product
   where product.id = v_movement.product_id
     and product.tenant_id = v_tenant_id;

  select * into v_card
    from public.product_cost_ledger ledger
   where ledger.movement_id = v_movement.id
     and ledger.tenant_id = v_tenant_id;
  if v_card.movement_id is not null then
    select ledger.average_cost_after, ledger.stock_after
      into v_average_before, v_stock_before
      from public.product_cost_ledger ledger
     where ledger.tenant_id = v_tenant_id
       and ledger.root_product_id = v_card.root_product_id
       and ledger.seq < v_card.seq
     order by ledger.seq desc
     limit 1;
  end if;

  v_type := coalesce(v_movement.movement_type, '');
  v_reference_id := coalesce(
    v_movement.source_document_id,
    substring(v_movement.reference from '^[a-z_]+:([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})')::uuid
  );

  if v_type in (
    'sale', 'sales_invoice', 'sales_invoice_component',
    'sales_invoice_legacy_repair', 'sales_invoice_reversal'
  ) then
    select * into v_sale
      from public.sales_invoices invoice
     where invoice.tenant_id = v_tenant_id
       and invoice.id = v_reference_id;
    if found then
      with raw_lines as (
        select entry.item, entry.position::integer as position,
               case when entry.item->>'product_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                    then (entry.item->>'product_id')::uuid end as product_id,
               coalesce(nullif(entry.item->>'quantity', '')::numeric, 0) as quantity,
               coalesce(
                 nullif(entry.item->>'line_total', '')::numeric,
                 coalesce(nullif(entry.item->>'quantity', '')::numeric, 0)
                   * coalesce(nullif(entry.item->>'unit_price', '')::numeric, 0)
               ) as amount
          from jsonb_array_elements(
            case when jsonb_typeof(v_sale.items) = 'array' then v_sale.items else '[]'::jsonb end
          ) with ordinality as entry(item, position)
      )
      select coalesce(jsonb_agg(jsonb_build_object(
               'product_id', raw_lines.product_id,
               'name', coalesce(nullif(btrim(raw_lines.item->>'product_name'), ''),
                                nullif(btrim(raw_lines.item->>'description'), ''), product.name),
               'sku', coalesce(nullif(raw_lines.item->>'product_sku', ''), product.sku),
               'quantity', raw_lines.quantity,
               'unit_price', case when raw_lines.quantity <> 0
                                  then raw_lines.amount / raw_lines.quantity end,
               'amount', raw_lines.amount,
               'is_service', coalesce((nullif(raw_lines.item->>'is_service', ''))::boolean,
                                      product.is_service, false),
               'image_url', coalesce(product.image_url_optimized, product.image_url),
               'is_current', coalesce(
                 raw_lines.product_id = v_movement.product_id
                 or product.merged_into_product_id = v_movement.product_id
                 or exists (
                   select 1 from public.product_set_components component
                    where component.tenant_id = v_tenant_id
                      and component.set_product_id = coalesce(product.merged_into_product_id, product.id)
                      and component.component_product_id = v_movement.product_id
                 ), false)
             ) order by raw_lines.position), '[]'::jsonb),
             coalesce(sum(raw_lines.amount), 0)
        into v_lines, v_gross
        from raw_lines
        left join public.products product
          on product.id = raw_lines.product_id
         and product.tenant_id = v_tenant_id;

      select coalesce(jsonb_agg(jsonb_build_object(
               'id', payment.id, 'date', payment.date, 'amount', payment.amount,
               'method', method.name, 'reference', payment.reference
             ) order by payment.date, payment.created_at), '[]'::jsonb)
        into v_payments
        from public.sales_payments payment
        left join public.payment_methods method
          on method.id = payment.payment_method_id
         and method.tenant_id = v_tenant_id
       where payment.tenant_id = v_tenant_id
         and payment.invoice_id = v_sale.id
         and payment.deleted_at is null;

      select jsonb_build_object(
               'id', job.id, 'number', job.job_number,
               'subject', nullif(btrim(coalesce(
                 (select string_agg(distinct nullif(btrim(item->>'bike_name'), ''), ' · ')
                    from jsonb_array_elements(
                      case when jsonb_typeof(v_sale.items) = 'array' then v_sale.items else '[]'::jsonb end
                    ) item),
                 concat_ws(' ', bike.brand, bike.model)
               )), '')
             )
        into v_job
        from public.mechanic_jobs job
        left join public.bikes bike
          on bike.id = job.bike_id
         and bike.tenant_id = v_tenant_id
       where job.tenant_id = v_tenant_id
         and job.invoice_id = v_sale.id
         and job.deleted_at is null
       order by job.created_at
       limit 1;

      -- Lo que el cliente pagó por el documento, sin IVA: la parte de cada
      -- línea lleva así el descuento global y el impuesto de una vez.
      v_charged := coalesce(v_sale.total, 0);
      v_document := jsonb_build_object(
        'kind', 'sale', 'id', v_sale.id, 'number', v_sale.invoice_number,
        'date', v_sale.date, 'status', v_sale.status, 'source', v_sale.source,
        'counterparty', v_sale.customer_name,
        'net', v_charged - coalesce(v_sale.iva_amount, 0),
        'discount', coalesce(v_sale.discount_amount, 0),
        'tax', coalesce(v_sale.iva_amount, 0), 'total', v_charged,
        'paid', coalesce(v_sale.paid_amount, 0), 'balance', coalesce(v_sale.balance, 0),
        'lines', v_lines, 'payments', v_payments, 'job', v_job,
        'charged_ratio', case when v_gross > 0 then v_charged / v_gross end,
        'net_ratio', case when v_gross > 0
                          then (v_charged - coalesce(v_sale.iva_amount, 0)) / v_gross end
      );
    end if;

  elsif v_type like 'purchase_invoice%' or v_type like 'purchase_receipt%' then
    if v_type like 'purchase_receipt%' then
      select * into v_receipt
        from public.purchase_receipts receipt
       where receipt.tenant_id = v_tenant_id
         and receipt.id = v_reference_id;
    end if;
    select * into v_purchase
      from public.purchase_invoices invoice
     where invoice.tenant_id = v_tenant_id
       and invoice.id = coalesce(v_receipt.purchase_invoice_id, v_reference_id);
    if found then
      select coalesce(jsonb_agg(jsonb_build_object(
               'product_id', line.product_id,
               'name', coalesce(nullif(btrim(line.product_name_snapshot), ''),
                                nullif(btrim(line.description), ''), product.name),
               'sku', coalesce(nullif(line.product_sku_snapshot, ''), product.sku),
               'quantity', line.quantity,
               'unit_price', case when line.quantity <> 0
                                  then line.net_amount / line.quantity end,
               'amount', line.net_amount,
               'is_service', coalesce(product.is_service, false),
               'image_url', coalesce(product.image_url_optimized, product.image_url),
               'is_current', coalesce(
                 line.product_id = v_movement.product_id
                 or product.merged_into_product_id = v_movement.product_id
                 or exists (
                   select 1 from public.product_set_components component
                    where component.tenant_id = v_tenant_id
                      and component.set_product_id = coalesce(product.merged_into_product_id, product.id)
                      and component.component_product_id = v_movement.product_id
                 ), false)
             ) order by line.line_number), '[]'::jsonb),
             coalesce(sum(line.net_amount), 0)
        into v_lines, v_gross
        from public.purchase_invoice_lines line
        left join public.products product
          on product.id = line.product_id
         and product.tenant_id = v_tenant_id
       where line.tenant_id = v_tenant_id
         and line.purchase_invoice_id = v_purchase.id
         and line.line_kind = 'item';

      select coalesce(jsonb_agg(jsonb_build_object(
               'id', payment.id, 'date', payment.date, 'amount', payment.amount,
               'method', method.name, 'reference', payment.reference
             ) order by payment.date, payment.created_at), '[]'::jsonb)
        into v_payments
        from public.purchase_payments payment
        left join public.payment_methods method
          on method.id = payment.payment_method_id
         and method.tenant_id = v_tenant_id
       where payment.tenant_id = v_tenant_id
         and payment.invoice_id = v_purchase.id
         and payment.deleted_at is null;

      v_document := jsonb_build_object(
        'kind', 'purchase', 'id', v_purchase.id,
        'number', v_purchase.invoice_number,
        'supplier_number', nullif(btrim(coalesce(v_purchase.supplier_invoice_number, '')), ''),
        'date', v_purchase.date, 'status', v_purchase.status,
        'counterparty', v_purchase.supplier_name,
        'net', coalesce(v_purchase.subtotal, 0),
        -- Lo que el documento descuenta de la suma de sus líneas.
        'discount', greatest(v_gross - coalesce(v_purchase.subtotal, 0), 0),
        'tax', coalesce(v_purchase.iva_amount, v_purchase.tax, 0),
        'total', coalesce(v_purchase.total, 0),
        'paid', coalesce(v_purchase.paid_amount, 0),
        'balance', coalesce(v_purchase.balance, 0),
        'lines', v_lines, 'payments', v_payments,
        'receipt', case when v_receipt.id is not null then jsonb_build_object(
          'number', v_receipt.receipt_number, 'received_at', v_receipt.received_at,
          'actor', public.erp_actor_display_name(v_receipt.created_by, v_tenant_id)
        ) end
      );
    end if;

  elsif v_type in ('count_gain', 'count_loss') then
    select * into v_adjustment
      from public.stock_adjustments adjustment
     where adjustment.tenant_id = v_tenant_id
       and adjustment.product_id = v_movement.product_id
       and (adjustment.id = v_reference_id or adjustment.reference = v_movement.reference)
     order by (adjustment.id = v_reference_id) desc nulls last, adjustment.created_at desc
     limit 1;
    v_document := jsonb_build_object(
      'kind', 'count',
      'number', coalesce(v_adjustment.reference, nullif(v_movement.reference, '')),
      'date', v_movement.date,
      'notes', coalesce(
        nullif(btrim(coalesce(v_adjustment.notes, '')), ''),
        nullif(btrim(coalesce(v_adjustment.reason, '')), '')
      ),
      'actor', public.erp_actor_display_name(
        coalesce(v_adjustment.created_by, v_movement.created_by), v_tenant_id)
    );

  elsif v_type = 'ledger_reconciliation' then
    v_document := jsonb_build_object(
      'kind', 'reconciliation', 'date', v_movement.date,
      'number', (
        select entry.entry_number
          from public.journal_entries entry
         where entry.tenant_id = v_tenant_id
           and entry.source_document_type = 'inventory_regularization'
           and entry.source_document_id = v_reference_id
           and entry.entry_type = 'adjustment'
         order by entry.created_at
         limit 1
      )
    );

  elsif v_type = 'product_set_conversion' then
    select jsonb_build_object(
             'kind', 'set', 'date', v_movement.date,
             'number', coalesce(set_product.sku, source_product.sku),
             'notes', coalesce(set_product.name, source_product.name),
             'actor', public.erp_actor_display_name(conversion.actor_id, v_tenant_id)
           )
      into v_document
      from public.product_set_conversions conversion
      left join public.products set_product
        on set_product.id = conversion.set_product_id
       and set_product.tenant_id = v_tenant_id
      left join public.products source_product
        on source_product.id = conversion.source_product_id
       and source_product.tenant_id = v_tenant_id
     where conversion.tenant_id = v_tenant_id
       and conversion.id = v_reference_id;
  end if;

  return jsonb_build_object(
    'movement', jsonb_build_object(
      'id', v_movement.id,
      'movement_type', v_type,
      'direction', coalesce(v_card.direction, case
        when v_movement.type in ('IN', 'TRANSFER_IN') then 'in'
        when v_movement.type in ('OUT', 'TRANSFER_OUT') then 'out'
        when v_movement.quantity > 0 then 'in' else 'out' end),
      'quantity', abs(v_movement.quantity),
      'occurred_at', coalesce(v_movement.date, v_movement.created_at),
      'reference', v_movement.reference,
      'notes', v_movement.notes,
      'actor', public.erp_actor_display_name(v_movement.created_by, v_tenant_id),
      'product_id', v_movement.product_id,
      'product_name', v_product.name,
      'product_sku', v_product.sku
    ),
    'card', case when v_card.movement_id is not null then jsonb_build_object(
      'unit_cost', v_card.unit_cost,
      'cost_source', v_card.cost_source,
      'average_before', v_average_before,
      'average_after', v_card.average_cost_after,
      'stock_before', coalesce(v_stock_before, 0),
      'stock_after', v_card.stock_after
    ) end,
    'document', v_document
  );
end;
$$;

comment on function public.stock_movement_detail_v1(uuid) is
  'Un movimiento de la bodega con su documento (compra, venta, conteo…), su costo y lo que había antes y después. Lectura del bloque que abre cada fila de «Costo» y «Movimientos» en la ficha de un producto.';

revoke all on function public.stock_movement_detail_v1(uuid) from public, anon;
grant execute on function public.stock_movement_detail_v1(uuid) to authenticated, service_role;

-- La tarjeta también nombra la factura de una pieza vendida o recibida como
-- parte de un juego. Lo demás es igual a 20261212002000.
create or replace function public.product_cost_card_v1(p_product_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_product public.products%rowtype;
  v_root public.products%rowtype;
  v_group_stock numeric;
  v_last record;
  v_rows jsonb;
  v_merged jsonb;
  v_opening jsonb;
begin
  if v_tenant_id is null then
    raise exception 'Authenticated tenant context is required' using errcode = '42501';
  end if;

  select * into v_product
    from public.products p
   where p.id = p_product_id
     and p.tenant_id = v_tenant_id;
  if not found then
    raise exception 'Product not found or not accessible' using errcode = 'P0002';
  end if;

  select * into v_root
    from public.products p
   where p.tenant_id = v_tenant_id
     and p.id = coalesce(v_product.merged_into_product_id, v_product.id);

  select coalesce(sum(coalesce(p.stock_quantity, p.inventory_qty, 0)), 0) into v_group_stock
    from public.products p
   where p.tenant_id = v_tenant_id
     and (p.id = v_root.id or p.merged_into_product_id = v_root.id);

  select l.average_cost_after, l.stock_after, l.value_after, l.occurred_at
    into v_last
    from public.product_cost_ledger l
   where l.tenant_id = v_tenant_id
     and l.root_product_id = v_root.id
   order by l.seq desc
   limit 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'sku', p.sku, 'name', p.name, 'merged_at', p.merged_at
         ) order by p.merged_at, p.sku), '[]'::jsonb)
    into v_merged
    from public.products p
   where p.tenant_id = v_tenant_id
     and p.merged_into_product_id = v_root.id;

  select jsonb_build_object('unit_cost', o.unit_cost, 'source', o.source, 'captured_at', o.captured_at)
    into v_opening
    from public.product_cost_openings o
   where o.tenant_id = v_tenant_id
     and o.product_id = v_root.id;

  select coalesce(jsonb_agg(jsonb_build_object(
           'movement_id', l.movement_id,
           'seq', l.seq,
           'occurred_at', l.occurred_at,
           'movement_type', l.movement_type,
           'direction', l.direction,
           'quantity', l.quantity,
           'unit_cost', l.unit_cost,
           'cost_source', l.cost_source,
           'average_cost_after', l.average_cost_after,
           'stock_after', l.stock_after,
           'value_after', l.value_after,
           'document_type', l.document_type,
           'document_id', l.document_id,
           'document_number', coalesce(sale.invoice_number, purchase.invoice_number, receipt_invoice.invoice_number),
           'reference', movement.reference,
           'counterparty', coalesce(purchase.supplier_name, receipt_invoice.supplier_name),
           'product_id', l.product_id,
           'from_merged_sku', case when l.product_id <> v_root.id then source_product.sku end
         ) order by l.seq), '[]'::jsonb)
    into v_rows
    from public.product_cost_ledger l
    join public.stock_movements movement
      on movement.id = l.movement_id
    join public.products source_product
      on source_product.id = l.product_id
    left join public.sales_invoices sale
      on l.movement_type in (
           'sale', 'sales_invoice', 'sales_invoice_component',
           'sales_invoice_reversal', 'sales_invoice_legacy_repair'
         )
     and sale.tenant_id = v_tenant_id
     and sale.id = l.document_id
    left join public.purchase_invoices purchase
      on l.movement_type in ('purchase_invoice', 'purchase_invoice_reversal', 'purchase_invoice_set_component_repair')
     and purchase.tenant_id = v_tenant_id
     and purchase.id = l.document_id
    left join public.purchase_receipts receipt
      on l.movement_type in (
           'purchase_receipt', 'purchase_receipt_component', 'purchase_receipt_reversal'
         )
     and receipt.tenant_id = v_tenant_id
     and receipt.id = l.document_id
    left join public.purchase_invoices receipt_invoice
      on receipt_invoice.tenant_id = v_tenant_id
     and receipt_invoice.id = receipt.purchase_invoice_id
   where l.tenant_id = v_tenant_id
     and l.root_product_id = v_root.id;

  return jsonb_build_object(
    'product_id', v_root.id,
    'requested_product_id', v_product.id,
    'merged_into_product_id', v_product.merged_into_product_id,
    'sku', v_root.sku,
    'name', v_root.name,
    'method', 'weighted_average',
    'tracked', private.product_cost_tracked_v1(v_root),
    'average_cost', v_last.average_cost_after,
    'product_cost', v_root.cost,
    'ledger_stock', v_last.stock_after,
    'stock', v_group_stock,
    'value', case when v_last.average_cost_after is null then null
                  else round(v_group_stock * v_last.average_cost_after, 2) end,
    'price', v_root.price,
    'website_price', v_root.website_price,
    'tax_rate', v_root.tax_rate,
    'brand', v_root.brand,
    'category_name', v_root.category_name,
    'image_url', coalesce(v_root.image_url_optimized, v_root.image_url),
    'alternate_codes', to_jsonb(coalesce(v_root.alternate_codes, '{}'::text[])),
    'supplier_codes', (
      select count(*)
        from public.supplier_product_aliases a
       where a.tenant_id = v_tenant_id
         and a.product_id = v_root.id
    ),
    'opening', v_opening,
    'merged', v_merged,
    'rows', v_rows
  );
end;
$function$;

commit;
