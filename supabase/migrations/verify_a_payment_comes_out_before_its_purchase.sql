select 1/(case when (select count(*) from pg_trigger t join pg_proc p on p.oid = t.tgfoid
                      where t.tgenabled = 'O'
                        and ((t.tgrelid = 'public.purchase_payments'::regclass and t.tgname = 'trg_purchase_payments_z_undone' and p.proname = 'purchase_payment_undone')
                          or (t.tgrelid = 'public.purchase_invoices'::regclass and t.tgname = 'aab_purchase_keeps_its_history' and p.proname = 'purchase_keeps_its_history'))
                        and pg_get_triggerdef(t.oid) like '%BEFORE DELETE%') = 2
                and pg_get_functiondef('public.guard_purchase_payment_correction_command()'::regprocedure) like '%app.purchase_payment_undone%'
               then 1 else 0 end) as deshacer_deja_todo_en_su_lugar;
select 1/(case when pg_get_functiondef('public.purchase_step_back_guard()'::regprocedure) like '%purchase_payment_still_posted%'
                and (select count(*) from pg_trigger t where t.tgrelid = 'public.purchase_invoices'::regclass and t.tgname = 'trg_purchase_step_back_guard' and t.tgenabled = 'O') = 1
                and public.purchase_step_back_guard_on_internal('5443b130-cc28-45af-a420-cd500b288890')
               then 1 else 0 end) as la_guardia_mira_los_pagos;
select 1/(case when to_regprocedure('public.purchase_step_back_v1(uuid,text,uuid[])') is null
                and has_function_privilege('authenticated', 'public.purchase_step_back_v1(uuid,text,uuid[],uuid[])', 'execute')
                and not has_function_privilege('anon', 'public.purchase_step_back_v1(uuid,text,uuid[],uuid[])', 'execute')
                and has_function_privilege('authenticated', 'public.purchase_goods_inside_v1(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.purchase_goods_inside_v1(uuid)', 'execute')
                and not exists (
                  select 1 from unnest(array['public.purchase_payment_undone()', 'public.purchase_keeps_its_history()', 'public.purchase_step_back_guard()']) as f(name)
                   where has_function_privilege('anon', f.name, 'execute') or has_function_privilege('authenticated', f.name, 'execute'))
               then 1 else 0 end) as permisos;
select 1/(case when not exists (
                  select 1 from public.purchase_payments payment
                    join public.purchase_invoices invoice on invoice.id = payment.invoice_id and invoice.tenant_id = payment.tenant_id
                   where payment.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and payment.deleted_at is null and invoice.status in ('draft', 'sent', 'cancelled'))
                and not exists (
                  select 1 from public.bank_reconciliation_allocations seen
                   where seen.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and seen.target_kind = 'purchase_payment'
                     and not public.bank_target_live_internal(seen.tenant_id, seen.target_kind, seen.target_id))
               then 1 else 0 end) as nada_quedo_a_medias;
