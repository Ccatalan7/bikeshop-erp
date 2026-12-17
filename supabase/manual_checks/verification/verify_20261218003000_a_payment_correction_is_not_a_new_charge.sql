-- Corregir un pago ya hecho no pide el trabajo al día; cobrar, sí
-- (20261218003000).
select 1 / case when pg_get_functiondef('public.guard_workshop_payment_snapshot()'::regprocedure)
    like '%app.sales_payment_correction_command%new.amount <= old.amount%' then 1 else 0 end as corregir_no_es_cobrar;

select 1 / case when (
    select count(*) from pg_trigger
     where tgfoid = 'public.guard_workshop_payment_snapshot()'::regprocedure and tgenabled <> 'D') = 2
  then 1 else 0 end as la_guardia_sigue_puesta;
