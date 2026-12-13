-- Read-back de 20261213104700_supplier_reading_facts.sql.
-- Cada fila debe decir ok = true.

select 'cada sonda puede guardar lo medido de su sitio, con su forma' as check_name,
       exists (
         select 1 from pg_constraint
         where conrelid = 'public.supplier_portal_probes'::regclass
           and conname = 'supplier_portal_probes_store_reading_check'
           and pg_get_constraintdef(oid) like '%account_price_basis%'
           and pg_get_constraintdef(oid) like '%local_storage_key%'
           and pg_get_constraintdef(oid) like '%site%'
       ) as ok
union all
select 'una nota de proveedor es «se cotiza» o «es un mercado», siempre con su fecha',
       exists (
         select 1 from pg_constraint
         where conrelid = 'public.supplier_store_sources'::regclass
           and conname = 'supplier_store_sources_catalog_note_check'
           and pg_get_constraintdef(oid) like '%quote_only%'
           and pg_get_constraintdef(oid) like '%marketplace%'
       )
union all
select 'queda una sola función para anotar lecturas y una para revisar stock',
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1') = 1
       and (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_supplier_stock_v1') = 1
union all
select 'sólo precios publicados borran «se cotiza»; lo demás renueva la nota',
       pg_get_functiondef(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)'::regprocedure
       ) like '%when source.catalog_note = ''quote_only'' and v_priced then null%'
union all
select 'la revisión de stock dice la nota y el sitio de la cuenta',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%''catalogNote'', source.catalog_note%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%''accountSite'', account.site%'
union all
select 'Andes Industrial: su buscador, su ingreso, su sesión y su precio neto',
       exists (
         select 1
         from public.supplier_portal_probes probe
         join public.suppliers supplier
           on supplier.tenant_id = probe.tenant_id and supplier.id = probe.supplier_id
         where lower(coalesce(supplier.website, '')) like '%andesindustrial.cl%'
           and probe.search_url_template = 'https://www.andesindustrial.cl/products/buscar/{code}'
           and probe.session_login_url = 'https://www.andesindustrial.cl/loginpage/login_page'
           and probe.store_reading ->> 'site' = 'https://www.andesindustrial.cl'
           and probe.store_reading #>> '{session,local_storage_key}' = 'token'
           and probe.store_reading ->> 'account_price_basis' = 'net'
           and not probe.is_enabled
       )
union all
select 'Derman: lo medido con la cuenta es de dermanalmayor.cl, neto',
       exists (
         select 1
         from public.supplier_portal_probes probe
         where probe.store_reading ->> 'site' = 'https://dermanalmayor.cl'
           and probe.store_reading ->> 'account_price_basis' = 'net'
           and exists (
             select 1 from public.supplier_credentials credential
             where credential.tenant_id = probe.tenant_id
               and credential.supplier_id = probe.supplier_id
               and credential.credential_kind = 'portal_password'
               and credential.origin_url like 'https://dermanalmayor.cl%'
           )
       )
union all
select 'TeknoBike y RaceLub quedan como «se cotiza»; AliExpress, como mercado',
       not exists (
         select 1
         from public.suppliers supplier
         cross join lateral (values
           ('teknobike.cl', 'quote_only'),
           ('racelub.cl', 'quote_only'),
           ('aliexpress.com', 'marketplace')
         ) noted(domain, note)
         where lower(coalesce(supplier.website, '')) like '%' || noted.domain || '%'
           and not exists (
             select 1 from public.supplier_store_sources source
             where source.tenant_id = supplier.tenant_id
               and source.supplier_id = supplier.id
               and source.catalog_note = noted.note
               and source.catalog_note_at is not null
           )
       )
       and exists (
         select 1 from public.supplier_store_sources
         where catalog_note = 'quote_only'
       )
union all
select 'las dos puertas siguen sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)', 'execute')
       and has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute');
