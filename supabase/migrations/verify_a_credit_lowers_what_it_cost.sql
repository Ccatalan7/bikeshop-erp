-- La nota de crédito baja el costo de lo comprado, y la bodega calza con su cuenta (20261229230000).
select 1/(case when pg_get_functiondef('private.purchase_movement_unit_cost_v1(uuid,uuid,text,uuid,uuid)'::regprocedure) like '%purchase_credit_note_lines%'
  and pg_get_functiondef('private.inventory_account_gaps_v1(uuid)'::regprocedure) like '%purchase_credit_notes credit%' then 1 else 0 end) as el_costo_mira_sus_notas;
select 1/(case when (select count(*) from pg_trigger t where not t.tgisinternal and t.tgenabled = 'O'
  and t.tgname in ('zz_product_cost_ledger_purchase_credit', 'zz_product_cost_ledger_purchase_credit_void')) = 2 then 1 else 0 end) as entra_y_se_anula;
select 1/(case when not exists (select from public.inventory_cost_settlements s where s.document_type = 'purchase_credit_note') then 1 else 0 end) as resuelto_en_su_compra;
-- Ninguna compra con notas queda separada de la bodega.
select 1/(case when not exists (
  select from (select distinct n.tenant_id from public.purchase_credit_notes n) shop
   cross join lateral private.inventory_account_gaps_v1(shop.tenant_id) g
   join public.purchase_credit_notes n on n.tenant_id = shop.tenant_id and n.purchase_invoice_id = g.document_id
   where g.document_type = 'purchase_invoice' and abs(g.gap) >= 1) then 1 else 0 end) as cada_compra_calza;
select 1/(case when not exists (select from public.product_cost_ledger_failures f where f.created_at > now() - interval '1 hour') then 1 else 0 end) as ninguna_tarjeta_fallo;
