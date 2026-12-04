-- 20261204234000: the header's search counts the brands of what it finds.
--
-- 2026-12-04, the owner, with «weinmann» in the search box of vinabike.cl:
-- beside the products it offered «Llantas 9», «eso está bien, pero quiero
-- que también… encuentre la marca en sí… que uno pueda seleccionar la marca
-- y te lleve a todos los productos de esa marca». The box
-- (services/storefront_html/lib/src/search_suggestions.dart) showed where the
-- products are, from get_public_search_category_counts_v1 (20261029230000),
-- not whose they are.
--
-- get_public_search_facet_counts_v1 lists, for the products the search lists
-- (what is in stock, everything with «Incluir agotados», and what sells on
-- order, as the listing does since 20261120140000), how many there are in
-- each active category and of each active brand of this store or global,
-- one per model with p_group_models (20261120230000). A brand row carries
-- its name and logo («Inventario › Marcas»), so the box draws it with no
-- second read. Measured read-only on production on 2026-12-04 with eight
-- searches: «weinmann» Weinmann 9, «casco» Radical Mountain 5, Xcool 3 and
-- Smith 2, «shimano» Shimano 25 first; 3,1 s for the eight together.
--
-- get_public_search_category_counts_v1 keeps its shape for the server that
-- still asks for it, read from the new function: one owner of what the
-- search lists.

create function public.get_public_search_facet_counts_v1(
  p_tenant_id uuid,
  p_search_term text,
  p_include_out_of_stock boolean default false,
  p_group_models boolean default false
)
returns table (
  facet_key text,
  value_id uuid,
  value_label text,
  value_image text,
  item_count bigint
)
language sql
stable
security definer
set search_path to 'public'
as $function$
  with listed as materialized (
    select found.id, found.category_id, found.brand_id
    from public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := null,
      p_search_term := p_search_term,
      p_product_type := 'product',
      p_only_in_stock := not coalesce(p_include_out_of_stock, false),
      p_sort_by := 'name',
      p_limit := 2147483647,
      p_offset := 0
    ) found
  ), on_order as materialized (
    -- What sells on order enters the listing at zero, after what there is
    -- (20261120140000). Without products on order there is no row here and
    -- the read below does not run.
    select found.ids
    from (
      select public.catalog_on_order_product_ids_internal_v1(p_tenant_id) as ids
    ) found
    where cardinality(found.ids) > 0
  ), universe as (
    select listed.id, listed.category_id, listed.brand_id from listed
    union all
    select found.id, found.category_id, found.brand_id
    from on_order
    cross join lateral public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := null,
      p_product_ids := on_order.ids,
      p_search_term := p_search_term,
      p_product_type := 'product',
      p_only_in_stock := false,
      p_sort_by := 'name',
      p_limit := 2147483647,
      p_offset := 0
    ) found
    where not exists (select 1 from listed where listed.id = found.id)
  ), counted as materialized (
    -- With p_group_models a model counts once (20261120230000).
    select found.category_id, found.brand_id,
      case
        when coalesce(p_group_models, false) then coalesce(member.model_id, found.id)
        else found.id
      end as group_key
    from universe found
    left join public.product_model_members member
      on member.product_id = found.id
     and member.tenant_id = p_tenant_id
  )
  select 'category'::text, found.category_id, null::text, null::text,
    count(distinct found.group_key)::bigint
  from counted found
  join public.product_categories category
    on category.id = found.category_id
   and category.tenant_id = p_tenant_id
   and category.is_active = true
  group by found.category_id
  union all
  select 'brand'::text, brand.id, btrim(brand.name), nullif(btrim(brand.logo_url), ''),
    count(distinct found.group_key)::bigint
  from counted found
  join public.product_brands brand
    on brand.id = found.brand_id
   and (brand.tenant_id is null or brand.tenant_id = p_tenant_id)
   and brand.is_active = true
  where nullif(btrim(brand.name), '') is not null
  group by brand.id, brand.name, brand.logo_url
$function$;

revoke all on function public.get_public_search_facet_counts_v1(uuid, text, boolean, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.get_public_search_facet_counts_v1(uuid, text, boolean, boolean)
  to anon, authenticated, service_role;

-- The categories of a search, as before, from the one owner.
create or replace function public.get_public_search_category_counts_v1(
  p_tenant_id uuid,
  p_search_term text,
  p_include_out_of_stock boolean default false,
  p_group_models boolean default false
)
returns table (category_id uuid, item_count bigint)
language sql
stable
security definer
set search_path to 'public'
as $function$
  select counts.value_id, counts.item_count
  from public.get_public_search_facet_counts_v1(
    p_tenant_id, p_search_term, p_include_out_of_stock, p_group_models
  ) counts
  where counts.facet_key = 'category'
$function$;
