-- Una compra en línea se cobra justo, y recuerda cuánto se cobró (20261229060000).
select 1/(case when pg_get_functiondef('public.supplier_order_payment_internal(public.supplier_orders,numeric)'::regprocedure) like '%((p_order).paid_at is null and o.amount between%' then 1 else 0 end) as un_cargo_parecido_es_de_otra;
select 1/(case when pg_get_functiondef('public.aliexpress_purchase_total_internal(uuid)'::regprocedure) like '%ordered_total = nullif(greatest(%' then 1 else 0 end) as recuerda_lo_cobrado;
select 1/(case when pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure) like '%greatest(v_total, coalesce(v_order.ordered_total, 0))%' then 1 else 0 end) as la_caja_anota_lo_cobrado;
select 1/(case when pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%coalesce(v_order.ordered_total, v_order.total_amount)%' then 1 else 0 end) as la_caja_lo_muestra;
select 1/(case when not exists (select 1 from public.supplier_orders so where so.origin = 'portal' and so.paid_at is not null and so.ordered_total is null and so.total_amount > 0) then 1 else 0 end) as ninguna_sin_lo_cobrado;
select 1/(case when not has_function_privilege('authenticated', 'public.supplier_order_payment_internal(public.supplier_orders,numeric)', 'execute')
              and not has_function_privilege('authenticated', 'public.aliexpress_purchase_total_internal(uuid)', 'execute')
              and has_function_privilege('authenticated', 'public.supplier_order_receive_v1(uuid,jsonb,jsonb)', 'execute')
              and has_function_privilege('authenticated', 'public.supplier_order_box_v1(uuid)', 'execute') then 1 else 0 end) as permisos_iguales;
