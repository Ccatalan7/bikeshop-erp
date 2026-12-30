select 1/(case when has_function_privilege('authenticated', 'public.charge_job_invoice_v1(uuid,uuid,text,numeric,timestamptz,text,text,text,text,numeric,numeric)', 'execute')
                and not has_function_privilege('anon', 'public.charge_job_invoice_v1(uuid,uuid,text,numeric,timestamptz,text,text,text,text,numeric,numeric)', 'execute')
                and not has_function_privilege('service_role', 'public.charge_job_invoice_v1(uuid,uuid,text,numeric,timestamptz,text,text,text,text,numeric,numeric)', 'execute')
               then 1 else 0 end) as lo_cobra_una_persona;
select 1/(case when not has_function_privilege('authenticated', 'public.job_invoice_difference_internal(uuid,uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.job_charge_exact_internal(uuid)', 'execute')
               then 1 else 0 end) as lo_de_adentro_no_se_llama;
select 1/(case when pg_get_functiondef('public.assert_workshop_payment_snapshot_current(uuid)'::regprocedure) like '%job_invoice_differs%'
                and pg_get_functiondef('public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)'::regprocedure) like '%status is distinct from v_status%'
                and pg_get_functiondef('public.create_sales_invoice_journal_entry(public.sales_invoices)'::regprocedure) like '%app.sale_cost_stays%'
                and pg_get_functiondef('public.handle_sales_invoice_change()'::regprocedure) like '%app.invoice_lines_stay%'
                and pg_get_functiondef('public.sync_invoice_items_to_job_workshop_internal(uuid)'::regprocedure) like '%app.invoice_lines_stay%'
               then 1 else 0 end) as las_cinco_quedaron_cambiadas;
select 1/(case when (select count(*) from public.sales_invoices invoice
                      where public.mechanic_job_invoice_lock_internal(invoice.tenant_id, invoice.id) is not null
                        and public.job_invoice_difference_internal(invoice.tenant_id, invoice.id) is not null) <= 5
               then 1 else 0 end) as casi_ninguno_tiene_que_elegir;
