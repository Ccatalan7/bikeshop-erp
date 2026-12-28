-- Una caja sin IVA se ingresa sin IVA.
--
-- «Llegó la caja» dividía todo total por 1,19 y registraba la compra con IVA
-- incluido. Las de AliExpress se registran sin IVA desde la primera: por ahí,
-- $11.900 pagados habrían quedado como $10.000 de costo y $1.900 de un crédito
-- que no existe. Todavía no entró ninguna (R-213); esto va antes de conectar sus
-- pedidos.
--
-- Cómo cobra un proveedor lo dice su última compra recibida, y desde aquí lo
-- responde una sola función: la leen el carro y la caja. Si el pedido trae su
-- IVA, manda el pedido.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function public.supplier_no_tax_internal(p_tenant_id uuid, p_supplier_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select i.tax_treatment = 'no_tax' from public.purchase_invoices i
                    where i.tenant_id = p_tenant_id and i.supplier_id = p_supplier_id and i.status in ('received', 'paid')
                    order by i.date desc, i.created_at desc, i.id limit 1), false)
$$;

create function public.supplier_order_no_tax_internal(p_order public.supplier_orders)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((p_order).tax_amount, 0) = 0
         and public.supplier_no_tax_internal((p_order).tenant_id, (p_order).supplier_id)
$$;

create or replace function public.stock_cart_suppliers_internal(p_tenant uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog,public,pg_temp as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id',s.id,'name',s.name,
      'ali',public.stock_cart_ali_internal(s.website,s.name),
      -- Sólo si es así: el costo ya trae todo lo que se pagó.
      'no_tax',nullif(public.supplier_no_tax_internal(p_tenant,s.id),false))) order by s.name,s.id),'[]'::jsonb)
    from public.suppliers s
   where s.tenant_id=p_tenant and s.is_active
$$;

create function public.patch_function_internal(p_function regprocedure, p_edits jsonb)
returns void language plpgsql
set search_path = pg_catalog, pg_temp as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if cardinality(string_to_array(v_source, v_edit ->> 'old')) <> 2 then
      raise exception 'Revisar %: %', p_function, left(v_edit ->> 'old', 80);
    end if;
    v_source := replace(v_source, v_edit ->> 'old', v_edit ->> 'new');
  end loop;
  execute v_source;
end
$$;

select public.patch_function_internal('public.supplier_order_box_v1(uuid)', jsonb_build_array(
  jsonb_build_object('old', '''total'', v_order.total_amount,',
    'new', '''total'', v_order.total_amount, ''no_tax'', nullif(public.supplier_order_no_tax_internal(v_order), false),')));

select public.patch_function_internal('public.supplier_order_receive_v1(uuid,jsonb,jsonb)', jsonb_build_array(
  jsonb_build_object('old', E'  v_receipt jsonb;\nbegin\n', 'new', E'  v_receipt jsonb;\n  v_no_tax boolean;\nbegin\n'),
  jsonb_build_object('old', E'  -- El total del papel manda.', 'new',
    E'  v_no_tax := public.supplier_order_no_tax_internal(v_order);\n  -- El total del papel manda.'),
  jsonb_build_object('old', 'else 1 end) * 1.19) end;', 'new', 'else 1 end) * case when v_no_tax then 1 else 1.19 end) end;'),
  jsonb_build_object('old', 'v_net := public.clp_round(v_total / 1.19);',
    'new', 'v_net := case when v_no_tax then v_total else public.clp_round(v_total / 1.19) end;'),
  jsonb_build_object('old', 'v_total, v_total, ''tax_included'',',
    'new', 'v_total, v_total, case when v_no_tax then ''no_tax'' else ''tax_included'' end,')));

drop function public.patch_function_internal(regprocedure, jsonb);

revoke all on function public.supplier_no_tax_internal(uuid, uuid), public.supplier_order_no_tax_internal(public.supplier_orders)
  from public, anon, authenticated, service_role;

commit;
