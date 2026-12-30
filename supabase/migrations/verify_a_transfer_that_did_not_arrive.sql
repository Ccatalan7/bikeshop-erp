select 1/(case when has_function_privilege('authenticated', 'public.online_transfer_not_arrived_v1(uuid,bigint,text)', 'execute')
                and not has_function_privilege('anon', 'public.online_transfer_not_arrived_v1(uuid,bigint,text)', 'execute')
                and not has_function_privilege('service_role', 'public.online_transfer_not_arrived_v1(uuid,bigint,text)', 'execute')
               then 1 else 0 end) as lo_dice_una_persona;
select 1/(case when pg_get_functiondef('public.online_transfer_payment_internal(uuid,uuid,text,timestamptz,uuid)'::regprocedure) like '%seen.action = ''confirm_payment''%'
               then 1 else 0 end) as cada_confirmacion_con_su_llave;
select 1/(case when pg_get_functiondef('public.finalize_online_inventory_reservations_for_invoice(uuid,uuid,uuid,boolean)'::regprocedure) like '%filter (where movement.quantity < 0)%'
               then 1 else 0 end) as cuenta_lo_que_esta_afuera;
select 1/(case when pg_get_functiondef('public.online_order_step_internal(public.online_orders)'::regprocedure) like '%Entregado, sin pagar%'
               then 1 else 0 end) as lo_entregado_sin_pagar_se_dice;
