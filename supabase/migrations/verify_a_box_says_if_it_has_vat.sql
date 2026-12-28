-- Sólo lectura: la caja distingue al que no cobra IVA aparte, y lo dice igual que
-- el carro.
select 1/(case when pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure)
                     like '%case when v_no_tax then ''no_tax'' else ''tax_included'' end%' then 1 else 0 end) as la_compra_entra_como_se_cobro,
       1/(case when pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%supplier_order_no_tax_internal%' then 1 else 0 end) as la_caja_lo_dice,
       1/(case when to_regprocedure('public.patch_function_internal(regprocedure,jsonb)') is null then 1 else 0 end) as sin_la_funcion_de_apoyo,
       1/(case when not has_function_privilege('authenticated', 'public.supplier_no_tax_internal(uuid,uuid)', 'execute')
                and not has_function_privilege('anon', 'public.supplier_order_no_tax_internal(public.supplier_orders)', 'execute') then 1 else 0 end) as nadie_la_llama_de_afuera;

select 1/(case when count(*) = 0 then 1 else 0 end) as el_carro_dice_lo_mismo
  from public.tenants t
 where (select count(*) from jsonb_array_elements(public.stock_cart_suppliers_internal(t.id)) offer where (offer ->> 'no_tax')::boolean)
       <> (select count(*) from public.suppliers s where s.tenant_id = t.id and s.is_active and public.supplier_no_tax_internal(t.id, s.id));
