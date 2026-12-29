select 1/(case when pg_get_functiondef('public.create_atomic_sales_checkout(text, text, uuid, text, text, text, text, jsonb, jsonb, timestamp with time zone)'::regprocedure) like '%v_payment.reference,p_tax_treatment,v_payment.amount,0)%'
           then 1 else 0 end) as el_pago_dice_su_iva;
