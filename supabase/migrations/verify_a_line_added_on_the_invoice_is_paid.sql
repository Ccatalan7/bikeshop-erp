-- Sólo lectura: 20261231550000 quedó puesta y ninguna factura pagada de un trabajo activo pide aprobar $0.
select 1/(case when not public.job_move_changed_internal_v1('[{"id":"a","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]',
  '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]', true) then 1 else 0 end) as la_misma_linea;
select 1/(case when public.job_move_changed_internal_v1('[{"id":"a","product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":9000}]',
  '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]', true)
  and public.job_move_changed_internal_v1('[{"id":"a","product_id":"q","product_name":"Otra","quantity":1,"unit_price":8000}]',
  '[{"product_id":"p","product_name":"Pastilla","quantity":1,"unit_price":8000}]', true) then 1 else 0 end) as lo_que_no_se_pago;
