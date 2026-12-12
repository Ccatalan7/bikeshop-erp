-- Read-back for 20261212000000_weighted_average_cost_ledger.sql.

-- La ficha tiene las columnas de la unión, que la app lee y no escribe.
select 1 / (case when
    (select count(*) from information_schema.columns
      where table_schema = 'public' and table_name = 'products'
        and column_name in ('merged_into_product_id', 'merged_at', 'alternate_codes')) = 3
    and has_column_privilege('authenticated', 'public.products', 'alternate_codes', 'SELECT')
    and has_column_privilege('authenticated', 'public.products', 'merged_into_product_id', 'SELECT')
    and not has_column_privilege('authenticated', 'public.products', 'merged_into_product_id', 'UPDATE')
    and not has_column_privilege('authenticated', 'public.products', 'alternate_codes', 'UPDATE')
  then 1 else 0 end) as product_merge_columns_read_only;

-- La tarjeta y su partida sólo se leen por la función.
select 1 / (case when
    (select bool_and(c.relrowsecurity) from pg_class c
      where c.oid in ('public.product_cost_ledger'::regclass,
                      'public.product_cost_openings'::regclass,
                      'public.product_cost_ledger_failures'::regclass))
    and not has_table_privilege('authenticated', 'public.product_cost_ledger', 'SELECT')
    and not has_table_privilege('anon', 'public.product_cost_ledger', 'SELECT')
    and has_function_privilege('authenticated', 'public.product_cost_card_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.product_cost_card_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.product_cost_ledger_rebuild_v1(uuid, uuid[], boolean)', 'EXECUTE')
  then 1 else 0 end) as ledger_reads_only_through_the_card;

-- Los movimientos rehacen la tarjeta y el costo sigue a la tarjeta.
select 1 / (case when (
    select count(*) from pg_trigger t
     where not t.tgisinternal
       and ((t.tgrelid = 'public.stock_movements'::regclass
             and t.tgname in ('zz_product_cost_ledger_insert',
                              'zz_product_cost_ledger_update',
                              'zz_product_cost_ledger_delete'))
         or (t.tgrelid = 'public.products'::regclass
             and t.tgname = 'zz_product_cost_follows_ledger'))
  ) = 4 then 1 else 0 end) as ledger_triggers_present;

-- Todo producto con stock propio y movimientos tiene tarjeta.
select 1 / (case when not exists (
    select 1
      from public.products p
     where private.product_cost_tracked_v1(p)
       and p.merged_into_product_id is null
       and exists (select 1 from public.stock_movements m where m.product_id = p.id)
       and not exists (select 1 from public.product_cost_ledger l where l.root_product_id = p.id)
  ) then 1 else 0 end) as every_tracked_product_has_its_card;

-- El costo de cada ficha es el último promedio de su tarjeta.
select 1 / (case when not exists (
    select 1
      from (
        select distinct on (l.root_product_id) l.root_product_id, l.average_cost_after
          from public.product_cost_ledger l
         order by l.root_product_id, l.seq desc
      ) last_row
      join public.products p on p.id = last_row.root_product_id
     where p.cost is distinct from round(last_row.average_cost_after, 2)
  ) then 1 else 0 end) as product_cost_is_the_running_average;

-- La tarjeta de cada grupo es una secuencia sin huecos.
select 1 / (case when not exists (
    select 1 from public.product_cost_ledger l
     group by l.tenant_id, l.root_product_id
    having max(l.seq) <> count(*)
  ) then 1 else 0 end) as ledger_sequences_have_no_gaps;

-- Nada falló al armarla.
select 1 / (case when (select count(*) from public.product_cost_ledger_failures) = 0
  then 1 else 0 end) as no_ledger_failures;

-- Una ficha unida no se repone.
select 1 / (case when
    position('merged_into_product_id is not null' in
      pg_get_functiondef('public.auto_add_low_stock_to_purchase_list()'::regprocedure)) > 0
  then 1 else 0 end) as merged_products_are_not_replenished;
