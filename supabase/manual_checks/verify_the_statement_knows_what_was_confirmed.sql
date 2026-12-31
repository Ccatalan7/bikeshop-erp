-- Cada línea falla con «division by zero» si no quedó puesto.
with said as (
  select i.tenant_id, (notice->>'payment_id')::uuid as payment_id
    from (select distinct tenant_id, erp_account_id from public.bank_statement_imports) i,
         jsonb_array_elements(public.bank_facts_internal(i.tenant_id, i.erp_account_id)->'notices') notice
)
select 1/(case when position('paid.id=said.payment_id' in (select prosrc from pg_proc where oid = 'public.bank_facts_internal(uuid,uuid)'::regprocedure)) > 0 then 1 else 0 end) as va_el_pago,
       1/(case when not exists (select 1 from said where payment_id is not null and not exists (
         select 1 from public.bank_notice_payments noted join public.sales_payments payment on payment.tenant_id = noted.tenant_id and payment.id = noted.payment_id
          where noted.tenant_id = said.tenant_id and noted.payment_id = said.payment_id and noted.state = 'noted' and payment.deleted_at is null)) then 1 else 0 end) as y_es_uno_que_se_anoto,
       1/(case when not has_function_privilege('authenticated', 'public.bank_facts_internal(uuid,uuid)', 'execute')
         and not has_function_privilege('service_role', 'public.bank_facts_internal(uuid,uuid)', 'execute') then 1 else 0 end) as nadie_la_llama_de_afuera;
