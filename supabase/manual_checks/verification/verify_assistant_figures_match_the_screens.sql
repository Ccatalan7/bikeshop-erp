-- Read-back de 20261215080000. Falla antes (no existen la demanda única ni la
-- caja v3) y pasa después.
select 1 / (case when
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('assistant_find_inventory_risks_v1', 'assistant_search_inventory_v7')
     and p.prosrc like '%product_units_sold_internal_v1%'
     and p.prosrc not like '%mechanic_job_items%') = 2
  and (select p.prosrc like '%< v_today%' and p.prosrc not like '%< v_target_date%' from pg_proc p
     where p.oid = 'public.assistant_list_attention_items_v1(text)'::regprocedure)
  and (select p.prosrc like '%p_invoice_status <> ''any''%' from pg_proc p
     where p.oid = 'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)'::regprocedure)
  and (select p.prosrc like '%not in (''draft'',''cancelled'')%' from pg_proc p
     where p.oid = 'public.assistant_search_purchase_invoices_v1(text,integer,text)'::regprocedure)
  and has_function_privilege('authenticated',
    'public.assistant_analyze_cash_and_receivables_v3(text,integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_analyze_cash_and_receivables_v3(text,integer)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.product_units_sold_internal_v1(uuid,integer)', 'EXECUTE')
then 1 else 0 end) as las_cifras_del_asistente_calzan;
