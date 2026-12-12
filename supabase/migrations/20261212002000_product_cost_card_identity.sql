-- La tarjeta de costo trae lo que muestra su encabezado (2026-12-11).
--
-- El panel «Costo» del lienzo aprobado abre con la foto, la marca y la
-- categoría, el SKU y cuántos códigos de proveedor quedaron en la ficha
-- (los de las fichas unidas incluidos). product_cost_card_v1 los agrega a su
-- respuesta; lo demás no cambia.

begin;
set local lock_timeout = '5s';

create or replace function public.product_cost_card_v1(p_product_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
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
      on l.movement_type in ('sale', 'sales_invoice', 'sales_invoice_reversal', 'sales_invoice_legacy_repair')
     and sale.tenant_id = v_tenant_id
     and sale.id = l.document_id
    left join public.purchase_invoices purchase
      on l.movement_type in ('purchase_invoice', 'purchase_invoice_reversal', 'purchase_invoice_set_component_repair')
     and purchase.tenant_id = v_tenant_id
     and purchase.id = l.document_id
    left join public.purchase_receipts receipt
      on l.movement_type in ('purchase_receipt', 'purchase_receipt_reversal')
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
$$;

commit;
