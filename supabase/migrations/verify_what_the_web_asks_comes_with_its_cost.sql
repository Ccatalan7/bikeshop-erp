-- 20261230040000: lo que se pide cotizar en la web llega con su costo y su plazo.
select 1 / (count(*) = 6 and bool_and(p.prosecdef))::integer as funciones
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('supplier_promise_days_internal', 'aliexpress_reads_alone_internal', 'aliexpress_asked_on_web_internal',
                     'aliexpress_same_thing_internal', 'customer_quote_price_ali_lines_internal', 'read_web_quotes_on_ali_v1');
select 1 / (not exists (
    select 1 from unnest(array['public.supplier_promise_days_internal(uuid,uuid,integer)', 'public.aliexpress_reads_alone_internal(uuid)',
      'public.aliexpress_asked_on_web_internal(uuid)', 'public.aliexpress_same_thing_internal(uuid,uuid)',
      'public.customer_quote_price_ali_lines_internal(uuid)', 'public.read_web_quotes_on_ali_v1()']) as f(name)
     where has_function_privilege('anon', f.name, 'execute') or has_function_privilege('authenticated', f.name, 'execute')
        or has_function_privilege('service_role', f.name, 'execute')))::integer as permisos;
select 1 / (pg_get_functiondef('public.customer_quote_prepare_offer_internal'::regproc) like '%supplier_promise_days_internal(v_quote.tenant_id, v_supplier)%'
        and pg_get_functiondef('public.aliexpress_search_list_internal'::regproc) like '%aliexpress_asked_on_web_internal%'
        and pg_get_functiondef('public.aliexpress_reading_list_internal'::regproc) like '%aliexpress_same_thing_internal%'
        and pg_get_functiondef('public.save_aliexpress_search'::regproc) like '%customer_quote_price_ali_lines_internal%'
        and pg_get_functiondef('public.store_aliexpress_reading'::regproc) like '%customer_quote_price_ali_lines_internal%')::integer as enganchadas;
select 1 / (exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = 'customer_quote_offer_lines' and column_name = 'supplier_offer'))::integer as columna;
-- El cliente no lee de dónde sale ni cuánto cuesta.
select 1 / (pg_get_functiondef('public.customer_quote_public_projection_internal'::regproc) not like '%supplier_offer%'
        and pg_get_functiondef('public.customer_quote_public_projection_internal'::regproc) not like '%unit_cost_net%'
        and pg_get_functiondef('public.customer_quote_public_projection_internal'::regproc) not like '%staff_note%')::integer as reservado;
select 1 / (exists (select 1 from cron.job where jobname = 'vinabike_expire_customer_quote_offers' and active
                     and command like '%expire_customer_quote_offers_v1()%read_web_quotes_on_ali_v1()%'))::integer as reloj;
-- Nada quedó confirmado ni enviado por esta migración.
select 1 / (not exists (
    select 1 from public.customer_quote_supplier_tasks task join public.suppliers supplier on supplier.id = task.supplier_id
     where task.status = 'open' and public.stock_cart_ali_internal(supplier.website, supplier.name)
       and public.aliexpress_reads_alone_internal(task.tenant_id)))::integer as sin_mensaje_a_nadie;
