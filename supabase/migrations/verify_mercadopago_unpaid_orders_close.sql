-- Read-back for 20261201120000_mercadopago_unpaid_orders_close.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as settlements_table_is_closed
from pg_class c
where c.oid = 'public.online_order_payment_settlements'::regclass
  and c.relrowsecurity
  and not has_table_privilege('anon', c.oid, 'select')
  and not has_table_privilege('anon', c.oid, 'insert')
  and not has_table_privilege('anon', c.oid, 'update')
  and not has_table_privilege('anon', c.oid, 'delete')
  and not has_table_privilege('authenticated', c.oid, 'select')
  and not has_table_privilege('authenticated', c.oid, 'insert')
  and not has_table_privilege('authenticated', c.oid, 'update')
  and not has_table_privilege('authenticated', c.oid, 'delete');

select 1 / count(*)::integer as claim_is_service_only
from pg_proc
where oid = 'public.claim_mercadopago_order_settlements_v1(text,integer,integer)'::regprocedure
  and prosecdef
  and has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute');

select 1 / count(*)::integer as complete_is_service_only
from pg_proc
where oid = 'public.complete_mercadopago_order_settlement_v1(uuid,uuid,text,jsonb,text)'::regprocedure
  and prosecdef
  and has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute');

select 1 / count(*)::integer as close_is_internal
from pg_proc
where oid = 'private.close_unpaid_mercadopago_order_v1(uuid,uuid,jsonb)'::regprocedure
  and prosecdef
  and not has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute')
  and prosrc like '%Sin pago:%';

select 1 / count(*)::integer as mercadopago_emails_wait_for_payment
from pg_proc
where oid = 'public.enqueue_transactional_email_from_order_event_id(uuid)'::regprocedure
  and prosrc like '%v_never_paid_mercadopago%'
  and prosrc like '%v_quote_order%';

select 1 / count(*)::integer as payment_email_confirms_the_purchase
where public.transactional_email_subject('payment_confirmed', 'WEB-1') = 'Confirmamos tu compra WEB-1'
  and public.transactional_email_subject('order_received', 'WEB-1') = 'Recibimos tu pedido WEB-1';

select 1 / count(*)::integer as unpaid_mercadopago_is_not_a_sale_notice
from pg_proc
where oid = 'public.create_online_order_erp_notification()'::regprocedure
  and prosrc like '%NEW.payment_method = ''mercadopago''%';
