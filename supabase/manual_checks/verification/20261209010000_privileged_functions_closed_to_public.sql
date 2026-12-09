-- Read-back of 20261209010000_privileged_functions_closed_to_public.sql (R-33).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. Each 1/(case …) divides by zero,
-- and so fails, when its promise does not hold.

-- No privileged function is executable by PUBLIC any more.
select 1/(case when not exists (
  select 1
  from pg_proc routine
  join pg_namespace namespace on namespace.oid = routine.pronamespace
  where namespace.nspname = 'public'
    and routine.prosecdef
    and exists (
      select 1 from aclexplode(coalesce(routine.proacl, acldefault('f', routine.proowner))) grant_row
      where grant_row.grantee = 0 and grant_row.privilege_type = 'EXECUTE')
) then 1 else 0 end) as ninguna_con_privilegios_para_public;

-- No privileged trigger body is callable by a client role.
select 1/(case when not exists (
  select 1
  from pg_proc routine
  join pg_namespace namespace on namespace.oid = routine.pronamespace
  where namespace.nspname = 'public'
    and routine.prosecdef
    and routine.prorettype = 'trigger'::regtype
    and (has_function_privilege('anon', routine.oid, 'EXECUTE')
         or has_function_privilege('authenticated', routine.oid, 'EXECUTE'))
) then 1 else 0 end) as ningun_disparador_para_usuarios;

-- No privileged function a user can call reads the JWT payload by hand.
select 1/(case when not exists (
  select 1
  from pg_proc routine
  join pg_namespace namespace on namespace.oid = routine.pronamespace
  where namespace.nspname = 'public'
    and routine.prosecdef
    and has_function_privilege('authenticated', routine.oid, 'EXECUTE')
    and (lower(pg_get_functiondef(routine.oid)) like '%request.jwt%'
         or lower(pg_get_functiondef(routine.oid)) like '%auth.jwt()%')
) then 1 else 0 end) as ninguna_lee_el_jwt_a_mano;

-- The ERP keeps its two searches; the store keeps the reads its product page
-- needs from the visitor.
select 1/(case when
  has_function_privilege('authenticated',
    'public.assistant_search_purchase_invoices_v1(text,integer,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_search_purchase_invoices_v1(text,integer,text)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.assistant_search_purchase_invoices_v1(text,integer,text)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.record_supplier_need_portal_search_v1(uuid,uuid,text,text,text,jsonb,jsonb,jsonb,bigint,bigint,uuid,text,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.record_supplier_need_portal_search_v1(uuid,uuid,text,text,text,jsonb,jsonb,jsonb,bigint,bigint,uuid,text,text)', 'EXECUTE')
  and has_function_privilege('anon', 'public.get_public_related_v2(uuid,uuid,integer)', 'EXECUTE')
  and has_function_privilege('anon', 'public.get_public_product_models_v1(uuid,uuid[])', 'EXECUTE')
  and has_function_privilege('anon', 'public.get_public_customer_quote_v1(text)', 'EXECUTE')
  and has_function_privilege('anon', 'public.workshop_notice_document_v1(text)', 'EXECUTE')
then 1 else 0 end) as erp_y_tienda_conservan_lo_suyo;

select 1/(case when
  not has_table_privilege('anon', 'public.products_with_sets', 'SELECT')
  and (select relforcerowsecurity from pg_class
        where oid = 'public.assistant_preferences'::regclass)
  and not has_function_privilege('service_role',
    'public.enforce_conversation_context_projection_at_commit()', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.enforce_messaging_context_projection_audit_immutable()', 'EXECUTE')
then 1 else 0 end) as vista_preferencias_y_disparadores_cerrados;

-- The dispatcher hands the caller's session back; the quote sender no longer
-- has to.
select 1/(case when
  position('v_session_claims' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure)) > 0
  and position('request.jwt' in pg_get_functiondef('public.send_job_quote_v1(uuid,uuid)'::regprocedure)) = 0
then 1 else 0 end) as el_despacho_devuelve_la_sesion;

select 'R-33 verified: privileged functions closed to PUBLIC' as result;
