-- Vuelta atrás de 20261216104123_supplier_orders_in_transit. Se pierde sólo lo
-- que se volvería a leer del correo y, si alguien sacó un pedido de la lista,
-- esa marca. Ninguna compra, stock ni asiento depende de estas tablas.
begin;
set local lock_timeout = '5s';

select cron.unschedule(jobid) from cron.job where jobname = 'vinabike_supplier_orders';

drop function if exists public.supplier_orders_in_transit_v1();
drop function if exists public.supplier_orders_in_transit_internal(uuid);
drop function if exists public.supplier_order_close_v1(uuid, text, text);
drop function if exists public.record_supplier_portal_orders_v1(uuid, jsonb);
drop function if exists public.supplier_orders_settle_all_v1();
drop function if exists public.supplier_orders_settle_internal(uuid);
drop function if exists public.supplier_order_json_internal(public.supplier_orders);
drop function if exists public.supplier_order_pick_internal(uuid, uuid, timestamptz, text[], text);
drop function if exists public.supplier_order_save_internal(uuid, uuid, text, timestamptz, jsonb);
drop function if exists public.supplier_order_supplier_by_name_internal(uuid, text);
drop function if exists public.supplier_order_freight_read_internal(text, text);
drop function if exists public.supplier_order_mail_read_internal(text, text);
drop function if exists public.supplier_order_lines_read_internal(text);
drop function if exists public.supplier_order_clean_text_internal(text);

drop table if exists public.supplier_order_events;
drop table if exists public.supplier_order_lines;
drop table if exists public.supplier_orders;
drop table if exists public.supplier_order_reads;

commit;
