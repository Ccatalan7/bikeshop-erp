-- Vuelta atrás de 20261218230000_name_traits_kept_with_search_documents.sql: el constructor
-- vuelve a no escribir los rasgos del nombre y las tres columnas se sacan. Va después de la
-- vuelta atrás de 20261218231000 si ésa se aplicó (la lectura no puede quedar sin columnas).
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.catalog_search_documents_build_internal_v1(p_tenant_id uuid, p_product_ids uuid[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_count integer;
begin
  insert into public.catalog_search_documents (
    tenant_id, product_id, version, source_md5, name_n, sku_n, barcode_n,
    gtin_n, category_n, brand_n, model_n, manufacturer_n,
    manufacturer_sku_n, description_n, spec_n, alias_head_n, alias_type_n,
    head_names, type_names, own_parts, alias_n, measures, built_at
  )
  select p_tenant_id, c.product_id, 1, c.source_md5, c.name_n, c.sku_n,
    c.barcode_n, c.gtin_n, c.category_n, c.brand_n, c.model_n,
    c.manufacturer_n, c.manufacturer_sku_n, c.description_n, c.spec_n,
    c.alias_head_n, c.alias_type_n, c.head_names, c.type_names,
    c.own_parts, c.alias_n, c.measures, now()
  from public.catalog_search_documents_compute_internal_v1(p_tenant_id, p_product_ids) c
  on conflict (tenant_id, product_id) do update set
    version = excluded.version,
    source_md5 = excluded.source_md5,
    name_n = excluded.name_n,
    sku_n = excluded.sku_n,
    barcode_n = excluded.barcode_n,
    gtin_n = excluded.gtin_n,
    category_n = excluded.category_n,
    brand_n = excluded.brand_n,
    model_n = excluded.model_n,
    manufacturer_n = excluded.manufacturer_n,
    manufacturer_sku_n = excluded.manufacturer_sku_n,
    description_n = excluded.description_n,
    spec_n = excluded.spec_n,
    alias_head_n = excluded.alias_head_n,
    alias_type_n = excluded.alias_type_n,
    head_names = excluded.head_names,
    type_names = excluded.type_names,
    own_parts = excluded.own_parts,
    alias_n = excluded.alias_n,
    measures = excluded.measures,
    built_at = excluded.built_at;
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$
;

alter table public.catalog_search_documents
  drop column if exists related_size_label,
  drop column if exists related_chain_width,
  drop column if exists related_is_kids;

commit;
