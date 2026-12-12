-- Read-back for 20261212002000_product_cost_card_identity.sql.

select 1 / (case when
    position('supplier_codes' in pg_get_functiondef('public.product_cost_card_v1(uuid)'::regprocedure)) > 0
    and position('alternate_codes' in pg_get_functiondef('public.product_cost_card_v1(uuid)'::regprocedure)) > 0
    and has_function_privilege('authenticated', 'public.product_cost_card_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.product_cost_card_v1(uuid)', 'EXECUTE')
  then 1 else 0 end) as cost_card_carries_its_header;
