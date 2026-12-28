-- Lo prometido por 20261229080000: sólo lecturas, cada una falla si no se cumple.
select 1 / (case when public.stock_need_contents_internal('Terminal de funda 100pcs', 1603) = 100
                  and public.stock_need_contents_internal('Set Parches 24U 32x50mm', 1416) = 24
                  and public.stock_need_contents_internal('FUNDA CAMBIO 4MM SIS 50 MTS C/U', 13970) = 50 then 1 else 0 end) as la_caja_dice_cuantas_trae;
select 1 / (case when public.stock_need_contents_internal('Tope Terminal De Cable 500 Pcs', 20) = 1
                  and public.stock_need_contents_internal('CABLE CAMBIO LARGO 2.10 MTS', 158) = 1
                  and public.stock_need_contents_internal(null, 100) = 1
                  and public.stock_need_contents_internal('Parche 24U', null) = 1 then 1 else 0 end) as lo_que_va_de_a_uno_sigue_de_a_uno;
select 1 / (case when not exists (
  select 1 from public.stock_cart_lines line
    join public.stock_needs need on need.tenant_id = line.tenant_id and need.need_key = line.need_key and need.by_eye
    join public.products product on product.id = line.product_id and product.tenant_id = line.tenant_id
    join public.stock_need_products member on member.tenant_id = line.tenant_id and member.product_id = product.id
   where line.kind = 'need' and not line.superseded and line.ordered_on is null and line.ask_id is null
     and public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)) > 1
     and line.quantity * public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost))
         > 24 * greatest(need.weekly_mean * 4.345, 1) + public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost))) then 1 else 0 end) as ningun_carro_lleva_cajas_para_anios;
