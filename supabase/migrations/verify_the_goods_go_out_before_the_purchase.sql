select 1/(case when pg_get_functiondef('public.void_purchase_goods_receipt(uuid,text,text)'::regprocedure) not like '%Insufficient current stock%'
                and pg_get_functiondef('public.void_purchase_goods_receipt(uuid,text,text)'::regprocedure) like '%purchase_receipt_goods_internal(v_tenant_id, p_receipt_id)%below_zero%'
                and has_function_privilege('authenticated', 'public.void_purchase_goods_receipt(uuid,text,text)', 'execute')
                and not has_function_privilege('anon', 'public.void_purchase_goods_receipt(uuid,text,text)', 'execute')
               then 1 else 0 end) as anular_saca_todo;
select 1/(case when pg_get_functiondef('private.product_cost_replay_v1(uuid,uuid[])'::regprocedure) like '%v_mov.annulled%v_own * v_avg%'
                and not exists (
                  select 1 from (
                    select ledger.movement_type, ledger.average_cost_after,
                           lag(ledger.average_cost_after) over (partition by ledger.root_product_id order by ledger.seq) as before
                      from public.product_cost_ledger ledger
                     where ledger.tenant_id = '5443b130-cc28-45af-a420-cd500b288890') card
                   where card.movement_type = 'purchase_receipt_reversal' and card.average_cost_after is distinct from card.before)
               then 1 else 0 end) as anulada_no_mueve_el_costo;
select 1/(case when (select count(*) from pg_trigger t
                      where t.tgrelid = 'public.purchase_invoices'::regclass and t.tgname = 'trg_purchase_step_back_guard'
                        and t.tgenabled = 'O' and pg_get_triggerdef(t.oid) like '%BEFORE UPDATE OF status%') = 1
                and public.purchase_step_back_guard_on_internal('5443b130-cc28-45af-a420-cd500b288890')
               then 1 else 0 end) as guardia_puesta_y_prendida;
select 1/(case when not exists (
    select 1 from unnest(array['public.purchase_step_back_guard()', 'public.purchase_receipt_goods_internal(uuid,uuid)',
                               'public.purchase_step_back_guard_on_internal(uuid)']) as f(name)
     where has_function_privilege('anon', f.name, 'execute') or has_function_privilege('authenticated', f.name, 'execute'))
                and not exists (
    select 1 from unnest(array['public.purchase_goods_inside_v1(uuid)', 'public.purchase_step_back_v1(uuid,text,uuid[])']) as f(name)
     where has_function_privilege('anon', f.name, 'execute') or not has_function_privilege('authenticated', f.name, 'execute'))
               then 1 else 0 end) as permisos;
select 1/(case when not exists (
                  select 1 from public.purchase_receipts receipt
                    join public.purchase_invoices invoice
                      on invoice.id = receipt.purchase_invoice_id and invoice.tenant_id = receipt.tenant_id
                   where receipt.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                     and receipt.status = 'posted' and invoice.status in ('draft', 'sent', 'cancelled'))
                and not exists (
                  select 1 from public.purchase_credit_notes note
                    join public.purchase_invoices invoice
                      on invoice.id = note.purchase_invoice_id and invoice.tenant_id = note.tenant_id
                   where note.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                     and note.status = 'posted' and invoice.status in ('draft', 'sent', 'cancelled'))
                and (select coalesce(sum(gaps.gap), 0) from private.inventory_account_gaps_v1('5443b130-cc28-45af-a420-cd500b288890') gaps
                      where not gaps.settles_alone) between -1 and 1
               then 1 else 0 end) as nada_quedo_a_medias;
