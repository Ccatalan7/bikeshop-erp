-- Read-back for 20261224070000. Before the migration the first check fails.
select 1 / (position('online_transfer_waits_internal' in
  pg_get_functiondef('public.agent_today_transfers_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
  and position('online_transfer_waits_internal' in
  pg_get_functiondef('public.online_orders_waiting_v1()'::regprocedure)) > 0)::integer as today_and_the_list_ask_the_same;

select 1 / (bool_and(position('online_order_step_internal' in pg_get_functiondef(p.oid)) > 0) and count(*) = 2)::integer as the_assistant_says_the_step
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname in ('assistant_reference_rows_internal_v1', 'assistant_reference_facts_internal_v1');

select 1 / (not has_function_privilege('anon', 'public.online_orders_waiting_v1()', 'execute')
  and has_function_privilege('authenticated', 'public.online_orders_waiting_v1()', 'execute')
  and not has_function_privilege('authenticated', 'public.online_transfer_waits_internal(uuid)', 'execute'))::integer as only_the_shop_asks;

-- Ningún pedido sin confirmar dice otra cosa.
select 1 / (count(*) = 0)::integer as nobody_says_confirmed
from public.tenants t
cross join lateral public.online_transfer_waits_internal(t.id) w
join public.online_orders o on o.tenant_id = t.id and o.id = w.order_id
where public.online_order_step_internal(o) is distinct from case w.kind
  when 'web_stock' then 'Por confirmar' when 'web_receipt' then 'Comprobante por revisar'
  else 'Esperando transferencia' end;
