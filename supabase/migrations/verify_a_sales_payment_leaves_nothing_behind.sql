select 1/(case when (select count(*) from pg_trigger t join pg_proc p on p.oid = t.tgfoid
                      where t.tgenabled = 'O'
                        and ((t.tgrelid = 'public.sales_payments'::regclass and t.tgname = 'trg_sales_payments_z_undone' and p.proname = 'sales_payment_undone'
                              and pg_get_triggerdef(t.oid) like '%BEFORE DELETE OR UPDATE OF deleted_at%')
                          or (t.tgrelid = 'public.sales_invoices'::regclass and t.tgname = 'aab_sale_keeps_its_history' and p.proname = 'sale_keeps_its_history'
                              and pg_get_triggerdef(t.oid) like '%BEFORE DELETE%'))) = 2
                and pg_get_functiondef('public.guard_sales_payment_correction_command()'::regprocedure) like '%app.sales_payment_undone%'
                and pg_get_functiondef('public.agent_today_paid_internal(uuid,jsonb)'::regprocedure) like '%payment.deleted_at is null%'
               then 1 else 0 end) as deshacer_deja_todo_en_su_lugar;
select 1/(case when public.sales_payment_undo_guard_on_internal('5443b130-cc28-45af-a420-cd500b288890')
                and pg_get_functiondef('public.sales_payment_undone()'::regprocedure) like '%sales_payment_of_online_order%sales_payment_already_refunded%'
                and pg_get_functiondef('public.purchase_payment_undone()'::regprocedure) like '%purchase_payment_already_refunded%bank_release_payment_internal%'
               then 1 else 0 end) as las_guardias_estan_prendidas;
select 1/(case when has_function_privilege('authenticated', 'public.sales_payment_to_undo_v1(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.sales_payment_to_undo_v1(uuid)', 'execute')
                and not exists (
                  select 1 from unnest(array['public.bank_release_payment_internal(uuid,text,uuid)', 'public.sales_payment_undo_guard_on_internal(uuid)',
                                             'public.sales_payment_undone()', 'public.sale_keeps_its_history()', 'public.purchase_payment_undone()']) as f(name)
                   where has_function_privilege('anon', f.name, 'execute') or has_function_privilege('authenticated', f.name, 'execute'))
               then 1 else 0 end) as permisos;
select 1/(case when pg_get_functiondef('public.normalize_sales_invoice_clp_amounts()'::regprocedure) like '%NEW.credited_amount%NEW.refunded_amount%'
                and pg_get_functiondef('public.complete_invoice_payment_trace()'::regprocedure) like '%sales_credit_notes%sales_customer_refunds%'
                and not exists (
                  select 1 from public.sales_invoices invoice
                   where invoice.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                     and invoice.balance is distinct from greatest(greatest(public.clp_round(invoice.total) - public.clp_round(invoice.credited_amount), 0)
                       - greatest(public.clp_round(invoice.paid_amount) - public.clp_round(invoice.refunded_amount), 0), 0))
               then 1 else 0 end) as cada_venta_debe_lo_suyo;
select 1/(case when not exists (
                  select 1 from public.bank_reconciliation_allocations seen
                   where seen.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and seen.target_kind in ('sales_payment', 'purchase_payment')
                     and not public.bank_target_live_internal(seen.tenant_id, seen.target_kind, seen.target_id))
               then 1 else 0 end) as nada_quedo_a_medias;
