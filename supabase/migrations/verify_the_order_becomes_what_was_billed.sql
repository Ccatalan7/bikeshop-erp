-- Lectura después de aplicar 20261229010000_the_order_becomes_what_was_billed.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.supplier_order_bill_internal(uuid)', 'public.tax_document_lines_internal(public.received_tax_documents)', 'public.supplier_orders_settle_internal(uuid)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and not exists (
    select 1 from unnest(array['public.supplier_order_box_v1(uuid)', 'public.supplier_order_receive_v1(uuid,jsonb,jsonb)']) signature
     where not has_function_privilege('authenticated', signature, 'execute') or has_function_privilege('anon', signature, 'execute'))
  then 1 else 0 end) as cada_uno_lo_suyo;
select 1/(case when pg_get_functiondef('public.supplier_orders_settle_internal(uuid)'::regprocedure) like '%supplier_order_bill_internal%'
  and pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%coalesce(v_bill, v_mail)%'
  and pg_get_functiondef('public.supplier_order_box_v1(uuid)'::regprocedure) like '%''unbilled''%'
  and pg_get_functiondef('public.supplier_order_receive_v1(uuid,jsonb,jsonb)'::regprocedure) like '%''due_on''%'
  then 1 else 0 end) as todos_la_leen;
select 1/(case when (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'supplier_orders' and column_name in ('tax_document_id', 'unbilled')) = 2
  then 1 else 0 end) as hay_donde_guardarla;
-- Las facturas que llegaron suman su neto, y lo que espera entrar sigue leyéndose.
select 1/(case when not exists (
    select 1 from public.received_tax_documents doc where doc.source = 'integration' and doc.document_type_code = '33' and public.tax_document_lines_internal(doc) is null)
  and jsonb_typeof(public.supplier_orders_in_transit_internal('5443b130-cc28-45af-a420-cd500b288890') -> 'orders') = 'array'
  then 1 else 0 end) as suman_y_se_leen;
