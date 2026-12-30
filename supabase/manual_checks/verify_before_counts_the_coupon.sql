-- Después de 20261231237000: «Antes», en AliExpress, cuenta el cupón que se usó al pie de esa compra.
select 1 / (case when pg_get_functiondef('public.aliexpress_variants_internal(uuid)'::regprocedure) like '%purchase_invoice_cost_factor_v1%' then 1 else 0 end) as con_el_cupon;
-- Nunca dice más que la línea, y ninguna variante se queda sin su «Antes».
select 1 / (case when not exists (
  select 1 from public.tenants tenant cross join lateral public.aliexpress_variants_internal(tenant.id) v
    join public.stock_need_products member on member.tenant_id = tenant.id and member.product_id = v.product_id
   where tenant.is_active and v.paid_unit is null and member.bought_cost is not null) then 1 else 0 end) as ninguna_sin_antes;
