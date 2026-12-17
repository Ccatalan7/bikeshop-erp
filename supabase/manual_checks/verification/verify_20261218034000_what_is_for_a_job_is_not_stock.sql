-- Lo que es de un trabajo no es stock para vender (20261218034000).
select 1/(case when position('job_parts_lines_internal' in pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure)) > 0
    and not has_function_privilege('authenticated', 'public.stock_needs_now_internal(uuid)', 'execute') then 1 else 0 end) as descuenta_lo_de_los_trabajos;

-- Nunca dice que queda más de lo que hay en el estante, ni menos que nada.
select 1/(case when not exists (
    select 1 from public.tenants tenant cross join lateral public.stock_needs_now_internal(tenant.id) need
     where need.have < 0 or need.on_site < 0 or need.coming < 0
        or need.have > (select coalesce(sum(greatest(coalesce(product.stock_quantity, 0), 0)), 0)
                          from public.stock_need_products member join public.products product on product.id = member.product_id
                         where member.tenant_id = tenant.id and member.need_key = need.need_key)) then 1 else 0 end) as las_cifras_cierran;
