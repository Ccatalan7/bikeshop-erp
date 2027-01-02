-- Sólo lectura: 20270101030517 quedó puesta y la vista sigue leyendo con los permisos de quien pregunta.
select 1/(case when exists (select 1 from information_schema.columns where table_schema = 'public'
                and table_name = 'mechanic_job_service_warranty_view' and column_name = 'parts_warranty_open_until') then 1 else 0 end) as la_vista_lo_dice;
select 1/(case when (select reloptions @> array['security_invoker=true'] from pg_class where oid = 'public.mechanic_job_service_warranty_view'::regclass)
               and has_table_privilege('authenticated', 'public.mechanic_job_service_warranty_view', 'select') then 1 else 0 end) as sigue_invoker;
select 1/(case when pg_get_viewdef('public.mechanic_job_service_warranty_view'::regclass) ~ 'parts_warranty_expires_at >= clock_timestamp' then 1 else 0 end) as solo_vigente;
select 1/(case when position('repuestos_hasta' in pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
               and not exists (select 1 from unnest(array['anon', 'authenticated']) r
                where has_function_privilege(r, 'public.chat_review_job_card_internal(public.mechanic_jobs)', 'execute')) then 1 else 0 end) as la_ficha_lo_dice;
