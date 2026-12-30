-- Los avisos del banco también descartan (R-349): sólo lectura.
with f as (
  select public.bank_facts_internal(i.tenant_id, i.erp_account_id) as j
    from (select tenant_id, erp_account_id from public.bank_statement_imports group by 1, 2 order by count(id) desc limit 1) i
)
select 1/(case when (select count(p.oid) from pg_proc p where p.oid in ('public.bank_facts_internal(uuid,uuid)'::regprocedure,
         'public.bank_reconciliation_candidate_identity(uuid,text,uuid)'::regprocedure) and p.proacl::text = '{postgres=X/postgres}') = 2
       then 1 else 0 end) as nadie_mas_las_llama,
       1/(case when not exists (select 1 from f, jsonb_array_elements(f.j->'catalog'->'candidates') c
              where c->>'target_kind' = 'sales_payment' and c->>'noted_at' is null) then 1 else 0 end) as cada_pago_dice_cuando_se_anoto,
       1/(case when jsonb_typeof((select f.j->'notices' from f)) = 'array' and not exists (select 1 from f, jsonb_array_elements(f.j->'notices') n
              where n->>'bank_day' is null or n->>'payer' is null or (n->>'amount')::numeric <= 0) then 1 else 0 end) as cada_aviso_trae_su_dia;
