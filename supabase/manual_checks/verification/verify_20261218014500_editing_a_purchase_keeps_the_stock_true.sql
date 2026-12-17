-- Después de 20261218014500: deshacer o borrar una compra no topa el stock en
-- cero. Sólo lee.
select 1 / (case when not exists (
    select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
     where n.nspname = 'public' and f.proname in ('restore_purchase_invoice_inventory', 'handle_purchase_invoice_deletion')
       and pg_get_functiondef(f.oid) ~* 'greatest\s*\(\s*(inventory_qty|stock_quantity)') then 1 else 0 end) as sin_tope;

select 1 / (case when (select count(*) from pg_proc f join pg_namespace n on n.oid = f.pronamespace
    where n.nspname = 'public' and f.proname in ('restore_purchase_invoice_inventory', 'handle_purchase_invoice_deletion')
      and f.prosecdef) = 2 then 1 else 0 end) as siguen_siendo_las_mismas;

-- Nadie de afuera las puede llamar directamente.
select 1 / (case when not has_function_privilege('anon', 'public.restore_purchase_invoice_inventory(public.purchase_invoices)', 'execute')
                  and not has_function_privilege('authenticated', 'public.restore_purchase_invoice_inventory(public.purchase_invoices)', 'execute') then 1 else 0 end) as no_se_llama_de_afuera;
