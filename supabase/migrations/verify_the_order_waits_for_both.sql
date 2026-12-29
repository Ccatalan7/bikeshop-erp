-- El aviso del pedido espera dos horas desde que abre el taller (20261229175000).
select 1/(case when pg_get_functiondef('public.present_stock_orders_internal(timestamptz)'::regprocedure) like '%p.opens_at + interval ''2 hours''%' then 1 else 0 end) as dos_horas;
