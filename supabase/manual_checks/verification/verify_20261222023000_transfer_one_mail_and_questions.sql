-- Sólo lectura: las piezas quedaron y los permisos no cambiaron.
select 1 / ((
  strpos(pg_get_functiondef('public.enqueue_transactional_email_from_order_event_id(uuid)'::regprocedure),
         'online_transfer_ready_now_internal(v_order)') > 0
  and strpos(pg_get_functiondef('public.online_transfer_pickup_internal()'::regprocedure),
             'online_transfer_ready_now_internal(o)') > 0
  and not has_function_privilege('authenticated','public.online_transfer_ready_now_internal(public.online_orders)','EXECUTE')
  and   strpos(pg_get_functiondef('public.finish_online_transfer_receipt_v1(uuid,jsonb)'::regprocedure),'No habla de un pago') > 0
  and strpos(pg_get_functiondef('public.claim_online_transfer_receipt_v1()'::regprocedure),
             'El aviso del banco no necesita lectura') > 0
  and strpos(pg_get_functiondef('public.claim_online_transfer_receipt_v1()'::regprocedure),
             'online_transfer_destination_internal') = 0
  and strpos(pg_get_functiondef('public.finish_online_transfer_receipt_v1(uuid,jsonb)'::regprocedure),
             'online_transfer_destination_internal') > 0
  and strpos(pg_get_functiondef('public.online_transfer_receipt_queue_internal()'::regprocedure),
             'elsif numbers is null then') > 0
  and not has_function_privilege('authenticated','public.finish_online_transfer_receipt_v1(uuid,jsonb)','EXECUTE')
  and has_function_privilege('service_role','public.finish_online_transfer_receipt_v1(uuid,jsonb)','EXECUTE')
) is true)::integer as transfer_one_mail_and_questions;
