-- Read-back de 20261214190000_archived_product_owes_no_stock.sql.
-- Cada fila debe decir ok = true.

select 'ninguna ficha archivada queda bajo cero' as check_name,
       not exists (
         select 1 from public.products product
         where not product.is_active
           and product.inventory_qty < 0
           and coalesce(product.product_type, 'product') <> 'service'
           and coalesce(product.track_stock, true)
           and not coalesce(product.is_set, false)
       ) as ok
union all
select 'archivar mira el stock al cerrar, venga de donde venga',
       exists (
         select 1 from pg_trigger
         where tgrelid = 'public.products'::regclass
           and tgname = 'trg_archived_product_owes_no_stock'
           and tgenabled = 'O' and tgdeferrable and tginitdeferred
       )
union all
select 'el conteo de la app conserva su firma y su puerta',
       (select has_function_privilege('authenticated', oid, 'EXECUTE')
          and has_function_privilege('service_role', oid, 'EXECUTE')
          and not has_function_privilege('anon', oid, 'EXECUTE')
          and prosecdef
        from pg_proc
        where oid = to_regprocedure(
          'public.apply_inventory_stock_adjustment(uuid,integer,text,text,text,timestamptz,text)'))
       and (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'apply_inventory_stock_adjustment') = 1
union all
select 'el conteo que recibe el taller no se llama desde fuera',
       not exists (
         select 1 from unnest(array['anon', 'authenticated']) role_name
         where has_function_privilege(role_name,
           coalesce(to_regprocedure(
             'private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamptz,text)')::oid, 0::oid),
           'EXECUTE'))
       and to_regprocedure(
         'private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamptz,text)') is not null
union all
select 'las fichas regularizadas tienen su asiento cuadrado',
       not exists (
         select 1
         from public.stock_adjustments adjustment
         left join public.journal_entries entry
           on entry.tenant_id = adjustment.tenant_id
          and entry.source_module = 'stock_adjustment'
          and entry.source_reference = adjustment.id::text
         left join public.products product
           on product.tenant_id = adjustment.tenant_id and product.id = adjustment.product_id
         where adjustment.reason like '%ficha archivada; se vendió sin que su compra%'
           and coalesce(product.cost, 0) > 0
           and (entry.id is null or entry.total_debit <> entry.total_credit)
       );
