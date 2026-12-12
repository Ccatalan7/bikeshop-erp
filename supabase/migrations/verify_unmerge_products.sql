-- Read-back for 20261212003000_unmerge_products.sql.

-- La unión anota lo que mueve para poder separarla.
select 1 / (case when (
    select count(*) from information_schema.columns
     where table_schema = 'public' and table_name = 'product_merges'
       and column_name in ('repointed', 'url_alias_moves', 'url_alias_added',
                           'supplier_alias_moves', 'variant_edge_moves',
                           'featured_before', 'on_order_from', 'model_before',
                           'model_moved_from', 'separated_member_ids', 'separated_at')
  ) = 11 then 1 else 0 end) as merge_records_what_it_moves;

-- Las separaciones sólo se leen y escriben por su función.
select 1 / (case when
    (select c.relrowsecurity from pg_class c where c.oid = 'public.product_unmerges'::regclass)
    and not has_table_privilege('authenticated', 'public.product_unmerges', 'SELECT')
    and not has_table_privilege('anon', 'public.product_unmerges', 'SELECT')
  then 1 else 0 end) as unmerge_table_closed;

-- La app separa; el cuerpo interno y el traspaso no se exponen.
select 1 / (case when
    has_function_privilege('authenticated', 'public.unmerge_products_v1(uuid, uuid[], text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.unmerge_products_v1(uuid, uuid[], text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.unmerge_products_internal_v1(uuid, uuid, uuid, uuid[], text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.product_unmerge_transfer_v1(uuid, uuid, uuid, integer, uuid, text, uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text)', 'EXECUTE')
  then 1 else 0 end) as unmerge_functions_granted;

-- La unión que se reemplazó sigue anotando las direcciones que mueve.
select 1 / (case when
    pg_get_functiondef('private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text)'::regprocedure)
      like '%url_alias_moves%'
  then 1 else 0 end) as merge_function_records_moves;

-- Ninguna ficha unida guarda stock y toda separación cerró su operación.
select 1 / (case when not exists (
    select 1 from public.products p
     where p.merged_into_product_id is not null
       and coalesce(p.stock_quantity, 0) <> 0
  ) and not exists (
    select 1 from public.product_unmerges u
      left join public.inventory_accounting_operations o on o.id = u.operation_id
     where o.outcome is distinct from 'completed'
  ) then 1 else 0 end) as unmerged_operations_completed;
