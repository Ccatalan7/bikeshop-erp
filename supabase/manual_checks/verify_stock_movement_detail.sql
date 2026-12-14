-- Read-back de 20261214140000_stock_movement_detail: una fila con 1.
select 1 / (case when
    to_regprocedure('public.stock_movement_detail_v1(uuid)') is not null
    and has_function_privilege('authenticated', 'public.stock_movement_detail_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.stock_movement_detail_v1(uuid)', 'execute')
    and pg_get_functiondef('public.product_cost_card_v1(uuid)'::regprocedure)
          like '%purchase_receipt_component%'
    and has_function_privilege('authenticated', 'public.product_cost_card_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.product_cost_card_v1(uuid)', 'execute')
  then 1 else 0 end) as stock_movement_detail;
