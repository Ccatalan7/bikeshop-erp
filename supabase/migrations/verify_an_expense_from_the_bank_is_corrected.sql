-- Falla antes de 20261231192000 y pasa después, con los gastos de verdad. No cambia nada.
select 1/(case when has_function_privilege('authenticated', 'public.remove_expense_v1(uuid,text)', 'execute')
                and has_function_privilege('authenticated', 'public.expense_bank_v1(uuid)', 'execute')
                and has_function_privilege('authenticated', 'public.undo_bank_reconciliation_v1(uuid,text,text)', 'execute')
                and not has_function_privilege('anon', 'public.remove_expense_v1(uuid,text)', 'execute')
                and not has_function_privilege('anon', 'public.expense_bank_v1(uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.bank_undo_row_internal(uuid,uuid,uuid,text,text,boolean)', 'execute')
               then 1 else 0 end) as con_sus_permisos;
-- Todo gasto con su pago aparte que no es sueldo salió del banco, y su plata está fija: la de su movimiento.
with paid_apart as (
  select e.tenant_id, e.id, e.total_amount from public.expenses e
   where e.posting_status = 'posted' and public.expense_from_bank_on_internal(e.tenant_id)
     and exists (select 1 from public.expense_payments p where p.tenant_id = e.tenant_id and p.expense_id = e.id)
     and not public.expense_is_payroll_internal(e.tenant_id, e.id)
)
select 1/(case when count(*) filter (where not public.expense_money_is_fixed_internal(x.tenant_id, x.id)) = 0
                and count(*) filter (where b.row_id is not null and b.bank_amount is distinct from x.total_amount) = 0
               then 1 else 0 end) as su_plata_es_la_del_movimiento, count(*) as gastos, count(b.row_id) as con_movimiento
  from paid_apart x
  left join lateral (select r.row_id, a.bank_amount from public.expense_bank_row_internal(x.tenant_id, x.id) r
                       join public.bank_reconciliation_allocations a on a.id = r.allocation_id limit 1) b on true;
-- Ningún movimiento está calzado con un gasto que ya no vale.
select 1/(case when count(*) = 0 then 1 else 0 end) as nada_suelto
  from public.bank_reconciliation_allocations a
 where a.target_kind in ('expense', 'expense_payment')
   and not public.bank_target_live_internal(a.tenant_id, a.target_kind, a.target_id);
-- Lo que nadie corrigió enseña lo mismo que antes.
with taught as (
  select d.id, d.action_snapshot->'parts' as was, public.bank_parts_now_internal(d.tenant_id, d.action_snapshot->'parts') as now
    from public.bank_reconciliation_row_decisions d where d.action_kind = 'split'
)
select 1/(case when count(*) filter (where jsonb_array_length(t.now) is distinct from jsonb_array_length(t.was)) = 0
                and count(*) filter (where (select sum((p->>'amount')::numeric) from jsonb_array_elements(t.now) p)
                                 is distinct from (select sum((p->>'amount')::numeric) from jsonb_array_elements(t.was) p)) = 0
               then 1 else 0 end) as las_partes_completas, count(*) as divididos from taught t;
select 1/(case when count(*) = 3 then 1 else 0 end) as los_disparadores
  from pg_trigger t
 where not t.tgisinternal and t.tgenabled <> 'D'
   and ((t.tgname = 'trg_z_bank_row_outlives_it' and t.tgrelid in ('public.expenses'::regclass, 'public.expense_payments'::regclass))
     or (t.tgname = 'zz_sign_change' and t.tgrelid = 'public.bank_reconciliation_undos'::regclass));
