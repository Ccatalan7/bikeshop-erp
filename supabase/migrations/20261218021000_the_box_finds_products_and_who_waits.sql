-- La caja encuentra el producto, y dice quién lo esperaba (2026-12-17).
--
--   1. Buscar. La búsqueda general compara letra por letra y no mira el nombre de
--      la tienda: «cámara» con tilde no encuentra CAMARA, y el resultado sale con
--      otro nombre que el de las sugerencias. Aquí se busca por palabras en la
--      ficha, la tienda, los códigos y la marca, sin tildes y con «cable» igual a
--      «piola», y sale como lo muestra el resto de la caja.
--   2. Quién esperaba. Casi toda caja trae algo que un trabajo aprobado no podía
--      seguir sin eso, y sólo lo sabía quien lo había pedido.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.supplier_box_products_v1(p_text text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_text text;
  v_words text[];
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  v_text := btrim(regexp_replace(public.mail_fold_internal(left(coalesce(p_text, ''), 120)), '\m(cables?|piolas)\M', 'piola', 'g'));
  select array_agg(distinct word) into v_words from regexp_split_to_table(v_text, '\s+') word where word <> '';
  if v_words is null or length(v_text) < 2 then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', found.id, 'name', found.name, 'sku', found.sku, 'image', found.image, 'stock', found.stock,
             'cost', found.cost, 'supply', nullif(found.supply, false))) order by found.likeness desc, found.name, found.id)
      from (
        select p.id, coalesce(nullif(btrim(p.website_name), ''), p.name) as name, p.sku, p.cost,
               coalesce(nullif(btrim(p.image_url_optimized), ''), nullif(btrim(p.image_url), '')) as image,
               coalesce(p.stock_quantity, p.inventory_qty, 0) as stock,
               coalesce(p.purchase_treatment, 'inventory') = 'workshop_consumable' as supply,
               word_similarity(v_text, hay.names) as likeness
          from public.products p
          cross join lateral (
            select regexp_replace(public.mail_fold_internal(concat_ws(' ', p.name, p.website_name, p.brand, p.model)), '\m(cables?|piolas)\M', 'piola', 'g') as names,
                   lower(concat_ws(' ', p.sku, p.supplier_code, p.barcode, array_to_string(p.alternate_codes, ' '))) as codes) hay
         where p.tenant_id = v_tenant and p.is_active and p.merged_into_product_id is null
           and coalesce(p.product_type, 'product') <> 'service' and not coalesce(p.is_service, false)
           and coalesce(p.purchase_treatment, 'inventory') in ('inventory', 'workshop_consumable')
           -- Un «26» dentro de un código de barras no es un aro 26.
           and not exists (
             select 1 from unnest(v_words) word
              where position(word in hay.names) = 0 and (length(word) < 4 or position(word in hay.codes) = 0))
         order by likeness desc, name, p.id
         limit 24) found), '[]'::jsonb);
end;
$function$;

comment on function public.supplier_box_products_v1(text) is
  'Busca un producto del catálogo para una línea de la caja de un proveedor: por palabras, sin tildes, en la ficha, la tienda y los códigos (20261218021000).';

-- Los trabajos en curso que llevan algo que no había y llegó en esa compra.
create or replace function public.supplier_box_jobs_v1(p_purchase_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'supplier_orders_forbidden' using errcode = '42501';
  end if;
  return coalesce((
    with came as (
      select line.product_id, sum(line.accepted_quantity) as units, max(receipt.received_at) as received_at
        from public.purchase_receipt_lines line
        join public.purchase_receipts receipt on receipt.id = line.receipt_id and receipt.tenant_id = line.tenant_id and receipt.status = 'posted'
       where line.tenant_id = v_tenant and line.purchase_invoice_id = p_purchase_id and line.accepted_quantity > 0 and line.product_id is not null
       group by line.product_id
    ), missing as (
      select p.id, came.received_at, coalesce(nullif(btrim(p.website_name), ''), p.name) as name
        from came join public.products p on p.id = came.product_id and p.tenant_id = v_tenant
       where coalesce(p.purchase_treatment, 'inventory') = 'inventory' and coalesce(p.stock_quantity, 0) - came.units <= 0
    ), waiting as (
      select job.id, job.job_number, job.created_at, nullif(split_part(btrim(customer.name), ' ', 1), '') as who,
             jsonb_agg(distinct missing.name) as products
        from missing
        join public.mechanic_job_items item on item.tenant_id = v_tenant and item.product_id = missing.id and item.item_type = 'product' and item.quantity > 0
        join public.mechanic_jobs job on job.id = item.job_id and job.tenant_id = v_tenant and job.deleted_at is null
        left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
        left join public.sales_invoices invoice on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
        left join public.customers customer on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
       -- Lista para retirar ya la lleva puesta, y la que entró después no la esperaba.
       where coalesce(status.stage, 'taller') not in ('cerrado', 'para_retirar') and job.created_at <= missing.received_at
         and case when invoice.id is not null then invoice.status <> 'cancelled'
                  else public.mechanic_job_holds_parts(job.deleted_at, job.invoice_id, status.stage, job.workflow_kind, job.quotation_status,
                         exists (select 1 from public.mechanic_job_approvals approval
                                  where approval.tenant_id = job.tenant_id and approval.job_id = job.id and approval.undone_at is null)) end
       group by job.id, job.job_number, job.created_at, customer.name
    )
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', waiting.id, 'number', waiting.job_number, 'who', waiting.who, 'products', waiting.products))
                     order by waiting.created_at, waiting.id)
      from waiting), '[]'::jsonb);
end;
$function$;

comment on function public.supplier_box_jobs_v1(uuid) is
  'Los trabajos en curso que esperaban algo de la caja que se ingresó (20261218021000).';

revoke all on function public.supplier_box_products_v1(text) from public, anon;
revoke all on function public.supplier_box_jobs_v1(uuid) from public, anon;
grant execute on function public.supplier_box_products_v1(text) to authenticated, service_role;
grant execute on function public.supplier_box_jobs_v1(uuid) to authenticated, service_role;

notify pgrst, 'reload schema';

commit;
