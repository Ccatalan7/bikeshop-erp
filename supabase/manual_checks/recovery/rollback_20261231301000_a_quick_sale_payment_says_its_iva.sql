-- Vuelta atrás: el pago vuelve a guardarse «sin IVA».
begin;
do $back$
declare v_old text := pg_get_functiondef('public.create_atomic_sales_checkout(text, text, uuid, text, text, text, text, jsonb, jsonb, timestamp with time zone)'::regprocedure);
begin
  execute replace(v_old, 'v_payment.reference,p_tax_treatment,v_payment.amount,0)', 'v_payment.reference,''no_tax'',v_payment.amount,0)');
end
$back$;
commit;
