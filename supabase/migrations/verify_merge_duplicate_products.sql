-- Read-back for 20261212001000_merge_duplicate_products.sql.

-- Las tablas de la unión sólo se leen y escriben por sus funciones.
select 1 / (case when
    (select bool_and(c.relrowsecurity) from pg_class c
      where c.oid in ('public.product_merges'::regclass,
                      'public.product_duplicate_groups'::regclass,
                      'public.product_merge_sweep_failures'::regclass))
    and not has_table_privilege('authenticated', 'public.product_merges', 'SELECT')
    and not has_table_privilege('authenticated', 'public.product_duplicate_groups', 'SELECT')
    and not has_table_privilege('anon', 'public.product_duplicate_groups', 'SELECT')
  then 1 else 0 end) as merge_tables_closed;

-- La app une, previsualiza, lista y descarta; el cuerpo interno no se expone.
select 1 / (case when
    has_function_privilege('authenticated', 'public.merge_products_v1(uuid, uuid[], numeric, numeric, text)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.product_merge_preview_v1(uuid, uuid[])', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.product_duplicate_groups_v1()', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.product_duplicate_group_dismiss_v1(uuid, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.merge_products_v1(uuid, uuid[], numeric, numeric, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.merge_products_internal_v1(uuid, uuid, uuid, uuid[], numeric, numeric, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.product_merge_transfer_v1(uuid, uuid, uuid, uuid, text, uuid)', 'EXECUTE')
  then 1 else 0 end) as merge_functions_granted;

-- Lo que llega a una ficha unida pasa a la que quedó al confirmar.
select 1 / (case when exists (
    select 1 from pg_trigger t
     where t.tgrelid = 'public.stock_movements'::regclass
       and t.tgname = 'zzz_product_merge_sweep'
       and t.tgdeferrable and t.tginitdeferred
  ) then 1 else 0 end) as merge_sweep_is_deferred;

-- Ninguna ficha unida guarda stock, y toda unión cerró su operación.
select 1 / (case when not exists (
    select 1 from public.products p
     where p.merged_into_product_id is not null
       and coalesce(p.stock_quantity, 0) <> 0
  ) and not exists (
    select 1 from public.product_merges m
      left join public.inventory_accounting_operations o on o.id = m.operation_id
     where o.outcome is distinct from 'completed'
  ) then 1 else 0 end) as merged_products_hold_no_stock;
