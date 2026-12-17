-- Llegó la caja (20261218020000): se lee lista para revisar y entra entera o
-- nada. Aquí sólo se lee: ingresar una caja de verdad crea una compra.
select 1/(case when (
    select count(*) = 2 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('supplier_order_box_v1', 'supplier_order_receive_v1')
       and p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute')
       and not has_function_privilege('anon', p.oid, 'execute')) then 1 else 0 end) as las_usa_el_taller;
select 1/(case when (
    select count(*) = 6 and not bool_or(has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('bank_counterparty_internal', 'supplier_order_payment_internal',
       'supplier_line_candidates_internal', 'supplier_order_purchase_internal', 'supplier_order_boxes_waiting_internal',
       'supplier_order_bank_link_internal')) then 1 else 0 end) as lo_de_adentro_no;
-- PostgREST reintenta sin fin un 40001.
select 1/(case when (
    select bool_and(position('40001' in pg_get_functiondef(p.oid)) = 0) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('supplier_order_box_v1', 'supplier_order_receive_v1')) then 1 else 0 end) as no_se_reintenta_solo;
-- Cada pedido con detalle que espera tiene sus líneas con precio y cantidad
-- entera: así se puede ingresar.
select 1/(case when not exists (
    select 1 from public.supplier_orders so
      join public.supplier_order_events e on e.order_id = so.id and e.kind = 'delivered'
      join public.supplier_order_lines l on l.order_id = so.id
     where so.closed_at is null and so.origin <> 'erp' and so.lines_state = 'ok'
       and public.supplier_order_purchase_internal(so) is null
       and (l.unit_net is null or l.quantity <> trunc(l.quantity) or l.quantity < 1)) then 1 else 0 end) as las_que_esperan_se_pueden_ingresar;
