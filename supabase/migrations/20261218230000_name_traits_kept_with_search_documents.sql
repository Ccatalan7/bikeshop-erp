-- R-132 · Los rasgos del nombre se guardan con el documento del buscador (2026-12-18).
--
-- La ficha de producto de la tienda (`get_public_product_page_v2`) es lo que más pesa en
-- la base: 52.636 llamadas en 14 días y medio, a 87,5 ms y 9.118 bloques cada una. La
-- mitad son sus relacionados (`get_public_related_v2`), que en cada visita leen del nombre
-- de cada uno de los ~500 productos ofrecidos su talla, su ancho de cadena y si es de niños:
-- 12,7 ms y 1.863 bloques, contra 377 sin esas tres funciones.
--
-- Los tres rasgos cambian sólo cuando cambia el nombre, y el nombre ya deja viejo el
-- documento del buscador de cada producto (R-46, `20261209203700`, hizo lo mismo con las
-- facetas). Esta migración sólo los guarda: el constructor del documento los escribe en el
-- mismo `insert … on conflict` y se rellenan los documentos de hoy. Nada los lee todavía.
-- La lectura va en `20261218231000`, después de comparar con los datos reales las listas de
-- relacionados de todos los productos ofrecidos, con y sin lo guardado.
--
-- Las entradas son exactamente las de la lectura de hoy: talla y ancho salen de
-- `products.name`; niño, de `coalesce(nullif(name_n, ''), lower(products.name))`, con el
-- `name_n` del mismo documento. `related_is_kids` nunca es nulo cuando se calculó: es la
-- marca de que los tres están (talla y ancho pueden ser nulos de verdad).
--
-- Dos transacciones, como R-46: la primera sólo agrega las columnas, para no tener tomado
-- el documento (lo lee la tienda) mientras se rellenan.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218230000_name_traits_kept_with_search_documents.sql

begin;

set local lock_timeout = '5s';

alter table public.catalog_search_documents
  add column if not exists related_size_label text,
  add column if not exists related_chain_width text,
  add column if not exists related_is_kids boolean;

commit;

begin;

set local lock_timeout = '5s';

do $guard$
begin
  if (select md5(prosrc) from pg_proc
       where oid = 'public.catalog_search_documents_build_internal_v1(uuid,uuid[])'::regprocedure)
     is distinct from 'a6760c61f37a959d403a70f63f9ece31' then
    raise exception 'catalog_search_documents_build_internal_v1 changed since 2026-12-18: review before patching';
  end if;
end;
$guard$;

create or replace function public.catalog_search_documents_build_internal_v1(p_tenant_id uuid, p_product_ids uuid[])
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_count integer;
begin
  insert into public.catalog_search_documents (
    tenant_id, product_id, version, source_md5, name_n, sku_n, barcode_n,
    gtin_n, category_n, brand_n, model_n, manufacturer_n,
    manufacturer_sku_n, description_n, spec_n, alias_head_n, alias_type_n,
    head_names, type_names, own_parts, alias_n, measures,
    related_size_label, related_chain_width, related_is_kids, built_at
  )
  select p_tenant_id, c.product_id, 1, c.source_md5, c.name_n, c.sku_n,
    c.barcode_n, c.gtin_n, c.category_n, c.brand_n, c.model_n,
    c.manufacturer_n, c.manufacturer_sku_n, c.description_n, c.spec_n,
    c.alias_head_n, c.alias_type_n, c.head_names, c.type_names,
    c.own_parts, c.alias_n, c.measures,
    -- R-132 (2026-12-18): lo que los relacionados leían del nombre en cada visita.
    public.catalog_related_size_label_internal_v1(p.name),
    public.catalog_related_chain_width_internal_v1(p.name),
    public.catalog_related_is_kids_internal_v1(coalesce(nullif(c.name_n, ''), lower(p.name))),
    now()
  from public.catalog_search_documents_compute_internal_v1(p_tenant_id, p_product_ids) c
  left join public.products p
    on p.tenant_id = p_tenant_id
   and p.id = c.product_id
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
    related_size_label = excluded.related_size_label,
    related_chain_width = excluded.related_chain_width,
    related_is_kids = excluded.related_is_kids,
    built_at = excluded.built_at;
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

-- Los documentos de hoy, con las mismas entradas.
update public.catalog_search_documents document
   set related_size_label = public.catalog_related_size_label_internal_v1(product.name),
       related_chain_width = public.catalog_related_chain_width_internal_v1(product.name),
       related_is_kids = public.catalog_related_is_kids_internal_v1(
         coalesce(nullif(document.name_n, ''), lower(product.name)))
  from public.products product
 where product.tenant_id = document.tenant_id
   and product.id = document.product_id;

do $check$
begin
  if exists (
    select 1
      from public.catalog_search_documents document
      join public.products product
        on product.tenant_id = document.tenant_id
       and product.id = document.product_id
     where document.related_is_kids is null
  ) then
    raise exception 'R-132: a search document was left without its name traits';
  end if;
end;
$check$;

commit;
