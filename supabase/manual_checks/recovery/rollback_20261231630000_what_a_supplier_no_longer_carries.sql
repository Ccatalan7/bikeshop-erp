-- Vuelta atrás de 20261231630000: la lista vuelve a proponerle a un proveedor lo que dejó de traer. No toca datos: las
-- marcas quitadas siguen quitadas en su ficha.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

select pg_temp.patch_function('public.stock_costs_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($a$prices.theirs_on > current_date - 3, false) or left_off.brand is not null as gone,
           left_off.brand as gone_brand
$a$, $b$prices.theirs_on > current_date - 3, false) as gone
$b$),
  jsonb_build_array($a$      left join sellers on sellers.id = coalesce(prices.supplier_id, product.supplier_id)
      -- La marca que ese proveedor dejó de traer (20261231630000).
      left join public.supplier_left_brands_internal(p_tenant_id) left_off on left_off.supplier_id = sellers.id and left_off.brand_id = product.brand_id
  ), offers as$a$, $b$      left join sellers on sellers.id = coalesce(prices.supplier_id, product.supplier_id)
  ), offers as$b$),
  jsonb_build_array($a$case when p.gone then jsonb_strip_nulls(jsonb_build_object('gone', true, 'gone_brand', p.gone_brand)) else '{}'::jsonb end$a$, $b$case when p.gone then '{"gone": true}'::jsonb else '{}'::jsonb end$b$)));

select pg_temp.patch_function('public.stock_order_offers_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($a$     where coalesce(costs.theirs, 1) > 0 and not costs.gone
$a$, $b$     where coalesce(costs.theirs, 1) > 0
$b$)));

select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($a$case when r.buy ? 'gone_brand' then (r.buy ->> 'supplier') || ' ya no trae ' || (r.buy ->> 'gone_brand') || ': no va en su pedido'
               when r.buy ? 'gone' then (r.buy ->> 'supplier') || ' hoy no lo tiene: no va en su pedido hasta que vuelva a tener'
$a$, $b$case when r.buy ? 'gone' then (r.buy ->> 'supplier') || ' hoy no lo tiene: no va en su pedido hasta que vuelva a tener'
$b$)));

select pg_temp.patch_function('public.supplier_store_daily_plan_internal(uuid, text)', jsonb_build_array(
  jsonb_build_array($a$     where need.suggest > 0 and not need.buy ? 'gone_brand' and char_length$a$, $b$     where need.suggest > 0 and char_length$b$)));

select pg_temp.patch_function('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array($a$    with left_brands as materialized (
      -- Lo que cada proveedor dejó de traer (20261231630000).
      select left_off.supplier_id, left_off.brand_id, left_off.brand from public.supplier_left_brands_internal(p_tenant_id) left_off
    ), zone as (
$a$, $b$    with zone as (
$b$),
  jsonb_build_array($a$               'buy', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then bought.item end,
               'left', case when parts.link_id is null and parts.supply_state in ('open', 'committed') and bought.item is null then stopped.item end)) as item
$a$, $b$               'buy', case when parts.link_id is null and parts.supply_state in ('open', 'committed') then bought.item end)) as item
$b$),
  jsonb_build_array($a$          -- La última vez que se compró a quien todavía la trae: a quién, a cuánto y cuánto demora.
$a$, $b$          -- La última vez que se compró: a quién, a cuánto y cuánto demora.
$b$),
  jsonb_build_array($a$                 and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
                 and not exists (select 1 from left_brands where left_brands.supplier_id = invoice.supplier_id and left_brands.brand_id = product.brand_id)
               order by invoice.date desc, invoice.created_at desc
               limit 1) last
$a$, $b$                 and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
               order by invoice.date desc, invoice.created_at desc
               limit 1) last
$b$),
  jsonb_build_array($a$ waited on true) bought on parts.product_id is not null and parts.link_id is null
        left join lateral (
          -- Se le compraba a quien ya no la trae.
          select jsonb_build_object('supplier', seller.name, 'brand', left_brands.brand) as item
            from public.purchase_invoice_lines line
            join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
            join left_brands on left_brands.supplier_id = invoice.supplier_id and left_brands.brand_id = product.brand_id
            join public.suppliers seller on seller.id = invoice.supplier_id and seller.tenant_id = p_tenant_id
           where line.tenant_id = p_tenant_id and line.product_id = parts.product_id
             and lower(coalesce(invoice.status, '')) not in ('draft', 'cancelled')
           order by invoice.date desc, invoice.created_at desc
           limit 1) stopped on parts.product_id is not null and parts.link_id is null
$a$, $b$ waited on true) bought on parts.product_id is not null and parts.link_id is null
$b$)));

drop function public.supplier_left_brands_internal(uuid);

commit;
