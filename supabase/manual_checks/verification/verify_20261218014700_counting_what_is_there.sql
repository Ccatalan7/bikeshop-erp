-- Después de 20261218014700: la bodega se cuenta de a un grupo. Sólo lee.
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.stock_counts'::regclass)
                  and not has_table_privilege('anon', 'public.stock_counts', 'select')
                  and not has_table_privilege('authenticated', 'public.stock_counts', 'insert, update, delete') then 1 else 0 end) as conteos_cuidados;

select 1 / (case when has_function_privilege('authenticated', 'public.stock_count_v1(text)', 'execute')
                  and has_function_privilege('authenticated', 'public.stock_count_save_v1(text, jsonb, text)', 'execute')
                  and not has_function_privilege('anon', 'public.stock_count_v1(text)', 'execute')
                  and not has_function_privilege('anon', 'public.stock_count_save_v1(text, jsonb, text)', 'execute')
                  and not has_function_privilege('authenticated', 'public.stock_count_items_internal(uuid)', 'execute')
                  and not has_function_privilege('authenticated', 'public.stock_count_groups_internal(uuid, timestamptz)', 'execute')
                  and not has_function_privilege('authenticated', 'public.stock_count_jobs_internal(uuid)', 'execute')
                  and not has_function_privilege('authenticated', 'public.agent_today_counts_internal(uuid, uuid, timestamptz)', 'execute')
             then 1 else 0 end) as cada_uno_lo_suyo;

-- «Hoy» sigue con todas sus fuentes y suma esta.
select 1 / (case when pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure)
    ~ '''work'', ''orders'', ''tasks'', ''stock'', ''prices'', ''week'', ''apps'', ''cash'', ''bills'', ''month'', ''counts''' then 1 else 0 end) as en_hoy;

select 1 / (case when public.agent_today_title_internal('stock_count', '{"shelf": {"label": "Cámara 26"}}'::jsonb) = 'Contar cámara 26' then 1 else 0 end) as con_su_nombre;

-- Todos los talleres se pueden leer sin error, y ninguno trae una fila caída.
select 1 / (case when not exists (
    select 1 from public.tenants t
      cross join lateral public.agent_today_counts_internal(t.id, null, now()) c
     where c.data#>>'{shelf,label}' is null or (c.data->>'count')::integer < 1) then 1 else 0 end) as sin_grupos_vacios;

-- Servicios, insumos y lo fusionado no se cuentan.
select 1 / (case when not exists (
    select 1 from public.tenants t
      cross join lateral public.stock_count_items_internal(t.id) i
      join public.products p on p.id = i.product_id
     where p.tenant_id <> t.id or coalesce(p.product_type, 'product') = 'service' or p.merged_into_product_id is not null
        or coalesce(p.purchase_treatment, 'inventory') <> 'inventory') then 1 else 0 end) as solo_lo_que_se_cuenta;

-- Lo de los trabajos abiertos se lee en todos los talleres, sin cantidades en cero.
select 1 / (case when not exists (
    select 1 from public.tenants t
      cross join lateral public.stock_count_jobs_internal(t.id) j
      cross join lateral jsonb_array_elements(j.jobs) line
     where (line->>'quantity')::integer < 1 or line->>'number' is null or line->>'booked' is null) then 1 else 0 end) as de_que_trabajo;
