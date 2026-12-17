-- El pago de una venta de mostrador se puede corregir (20261218007000).
select 1 / case when pg_get_functiondef('public.correct_sales_payment(uuid,timestamptz,text,uuid,numeric,timestamptz,text,text,text)'::regprocedure)
    like '%v_source_managed := v_source = ''ecommerce''%' then 1 else 0 end as solo_la_tienda_queda_cerrada;

select 1 / case when has_function_privilege('authenticated',
    'public.correct_sales_payment(uuid,timestamptz,text,uuid,numeric,timestamptz,text,text,text)', 'execute')
  and not has_function_privilege('anon',
    'public.correct_sales_payment(uuid,timestamptz,text,uuid,numeric,timestamptz,text,text,text)', 'execute')
  then 1 else 0 end as permisos;
