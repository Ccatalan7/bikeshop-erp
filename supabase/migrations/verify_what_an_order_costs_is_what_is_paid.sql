-- Lectura después de aplicar 20261228090000_what_an_order_costs_is_what_is_paid.sql.
-- Cada taller marca sin IVA justo a los proveedores activos cuya última compra recibida se registró así.
select 1/(case when not exists (
    select 1
      from public.tenants tenant
      join public.suppliers s on s.tenant_id = tenant.id and s.is_active
      left join lateral (
        select i.tax_treatment from public.purchase_invoices i
         where i.tenant_id = tenant.id and i.supplier_id = s.id and i.status in ('received', 'paid')
         order by i.date desc, i.created_at desc, i.id limit 1) last on true
      left join lateral (
        select (offer ->> 'no_tax')::boolean as no_tax
          from jsonb_array_elements(public.stock_cart_suppliers_internal(tenant.id)) offer
         where offer ->> 'id' = s.id::text) told on true
     where coalesce(told.no_tax, false) is distinct from coalesce(last.tax_treatment = 'no_tax', false))
  then 1 else 0 end) as cada_proveedor_dice_si_lleva_iva;
select 1/(case when pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure) like '%no lleva IVA aparte%'
  and pg_get_functiondef('public.tell_aliexpress_connection_end_internal(uuid)'::regprocedure) like '%/purchases/cart/%'
  then 1 else 0 end) as asistente_y_aviso;
select 1/(case when not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) role_name,
                  unnest(array['public.stock_cart_suppliers_internal(uuid)', 'public.tell_aliexpress_connection_end_internal(uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute')) then 1 else 0 end) as nadie_las_llama_directo;
