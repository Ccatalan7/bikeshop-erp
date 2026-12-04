-- Read-back of 20261204060000. The first two fail before the migration and
-- pass after; the third holds before and after, and is what says the split
-- kept the listing:
-- * the catalog read is split in its owners: what may be shown, how a product
--   is shown (both plain SQL the planner merges into the caller), the search
--   that only ranks, the listing that calls it only with words, and the public
--   read that no longer reads the products a second time;
-- * on the live catalog, reading one product by its id and by its SKU walks
--   the products table zero times (it walked all of it twice on every call);
-- * on the live catalog, the listing without words is exactly what the sale
--   rule lets through, counted once and ordered by name.

select 1 / (case when
  (select count(*) = 2
      and bool_and(l.lanname = 'sql')
      and bool_and(not p.prosecdef)
      and bool_and(p.proconfig is null)
      and bool_and(not p.proisstrict)
      and bool_and(p.provolatile = 's')
      and bool_and(p.proretset)
     from pg_proc p
     join pg_language l on l.oid = p.prolang
    where p.oid in (
      to_regprocedure('public.catalog_public_eligible_products_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)'),
      to_regprocedure('public.catalog_public_product_rows_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)')))
  and (select count(*) = 2
      and bool_and(l.lanname = 'plpgsql')
      and bool_and(p.prosecdef)
      and bool_and(p.proconfig = array['search_path=public']::text[])
      and bool_and(p.provolatile = 's')
      and bool_and(owner_role.rolname = 'postgres')
     from pg_proc p
     join pg_language l on l.oid = p.prolang
     join pg_roles owner_role on owner_role.oid = p.proowner
    where p.oid in (
      to_regprocedure('public.get_public_products_without_inventory_reservations(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)'),
      to_regprocedure('public.get_public_products(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)')))
  and (select l.lanname = 'sql' and p.prosecdef and p.proconfig = array['search_path=public']::text[]
         and position('public.catalog_public_eligible_products_internal_v1(' in p.prosrc) > 0
         and position('from public.products p' in p.prosrc) = 0
         and position('website_name' in p.prosrc) = 0
     from pg_proc p
     join pg_language l on l.oid = p.prolang
    where p.oid = to_regprocedure('public.catalog_public_search_hits_internal_v1(uuid, text, jsonb, uuid[], uuid[], text, text)'))
  and (select position('catalog_search_documents' in p.prosrc) = 0
         and position('from public.products' in p.prosrc) = 0
         and position('public.catalog_public_product_rows_internal_v1(' in p.prosrc) > 0
         and position('public.catalog_public_search_hits_internal_v1(' in p.prosrc) > 0
     from pg_proc p
    where p.oid = to_regprocedure('public.get_public_products_without_inventory_reservations(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)'))
  and (select position('public.products product' in p.prosrc) = 0
         and position('r.is_set' in p.prosrc) > 0
         and position('online_order_inventory_reservations' in p.prosrc) > 0
     from pg_proc p
    where p.oid = to_regprocedure('public.get_public_products(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)'))
  and (select bool_and(not has_function_privilege(r.role, f.fn, 'EXECUTE'))
     from (values ('anon'), ('authenticated'), ('service_role')) r(role)
    cross join (values
      ('public.catalog_public_eligible_products_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)'),
      ('public.catalog_public_product_rows_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)'),
      ('public.catalog_public_search_hits_internal_v1(uuid, text, jsonb, uuid[], uuid[], text, text)'),
      ('public.get_public_products_without_inventory_reservations(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)')
    ) f(fn)
    where to_regprocedure(f.fn) is not null)
  and (select count(*) = 4
     from (values
      ('public.catalog_public_eligible_products_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)'),
      ('public.catalog_public_product_rows_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)'),
      ('public.catalog_public_search_hits_internal_v1(uuid, text, jsonb, uuid[], uuid[], text, text)'),
      ('public.get_public_products_without_inventory_reservations(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)')
    ) f(fn)
    where to_regprocedure(f.fn) is not null)
  and has_function_privilege('anon', 'public.get_public_products(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.get_public_products(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)', 'EXECUTE')
  and to_regclass('public.idx_products_tenant_lower_sku') is not null
then 1 else 0 end) as cada_cosa_tiene_una_duena;

-- One product of the shop with the largest public catalog, read by its id and
-- then by its SKU. The transaction's own counter of walks over the products
-- table is taken right before and right after: each step reads the previous
-- one, so they run in this order. Without such a shop the check fails instead
-- of passing on nothing.
with shop as materialized (
  select p.tenant_id
    from public.products p
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   group by p.tenant_id
   order by count(*) desc, p.tenant_id
   limit 1
), picked as materialized (
  select s.tenant_id, listed.id, listed.sku
    from shop s
   cross join lateral public.get_public_products(
     s.tenant_id, null, null, null, null, null, false, 'name', 1, 0) listed
), before_read as materialized (
  select k.tenant_id, k.id, k.sku, walked.n as walks_before
    from picked k
   cross join lateral (
     select coalesce(sum(t.seq_scan), 0) as n
       from pg_stat_xact_all_tables t
      where t.schemaname = 'public' and t.relname = 'products' and k.id is not null
   ) walked
), by_id as materialized (
  select b.tenant_id, b.id, b.sku, b.walks_before, found.n as found_by_id
    from before_read b
   cross join lateral (
     select count(*) as n
       from public.get_public_products(
         b.tenant_id, null, array[b.id], null, null, null, false, 'name', 20, 0) item
      where item.id = b.id and b.walks_before is not null
   ) found
), by_sku as materialized (
  select i.tenant_id, i.id, i.walks_before, i.found_by_id, found.n as found_by_sku
    from by_id i
   cross join lateral (
     select count(*) as n
       from public.get_public_products(
         i.tenant_id, null, null, i.sku, null, null, false, 'name', 20, 0) item
      where item.id = i.id and i.found_by_id is not null
   ) found
), after_read as materialized (
  select s.found_by_id, s.found_by_sku, s.walks_before, walked.n as walks_after
    from by_sku s
   cross join lateral (
     select coalesce(sum(t.seq_scan), 0) as n
       from pg_stat_xact_all_tables t
      where t.schemaname = 'public' and t.relname = 'products' and s.found_by_sku is not null
   ) walked
)
select 1 / coalesce((
  select case when
    a.found_by_id = 1
    and a.found_by_sku = 1
    and a.walks_after - a.walks_before = 0
  then 1 else 0 end
    from after_read a
), 0) as un_producto_se_lee_por_su_llave_sin_recorrer_la_tabla;

-- The listing without words against the sale rule applied the long way, for
-- the same shop: as many rows, the total it reports, and in order of name.
with shop as materialized (
  select p.tenant_id
    from public.products p
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   group by p.tenant_id
   order by count(*) desc, p.tenant_id
   limit 1
), policy as materialized (
  select s.tenant_id, public.catalog_web_policy_v1(s.tenant_id) as doc
    from shop s
), long_way as (
  select count(*) as n
    from policy y
    join public.products p on p.tenant_id = y.tenant_id
   where public.catalog_product_web_block_v1(p, y.doc) is null
), listed as (
  select count(*) as n,
         min(l.total_count) as total_min,
         max(l.total_count) as total_max,
         count(*) filter (where l.out_of_order) as out_of_order
    from (
      select item.total_count,
             item.name < lag(item.name) over (order by item.ordinality) as out_of_order
        from shop s
       cross join lateral public.get_public_products_without_inventory_reservations(
         s.tenant_id, null, null, null, null, null, false, 'name', 2147483647, 0)
         with ordinality as item
    ) l
)
select 1 / coalesce((
  select case when
    w.n > 0
    and l.n = w.n
    and l.total_min = w.n
    and l.total_max = w.n
    and l.out_of_order = 0
  then 1 else 0 end
    from long_way w cross join listed l
), 0) as el_listado_es_lo_que_deja_pasar_la_regla;
