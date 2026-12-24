-- Relectura de 20261224120000.
select 1 / (count(*) = 1)::integer as the_signature_has_its_secret from vault.secrets where name = 'whatsapp_catalog_sync_signing';
select 1 / (count(*) = 0)::integer as nobody_asks_with_a_server_key
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f' and pg_get_functiondef(p.oid) like '%whatsapp_catalog_sync_service_role_key%';
select 1 / (count(*) = 2)::integer as both_ask_signed
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('enqueue_whatsapp_catalog_product_sync', 'request_parent_set_whatsapp_catalog_sync')
   and pg_get_functiondef(p.oid) like '%ask_whatsapp_catalog_sync_internal(%';
select 1 / (public.whatsapp_catalog_sync_asked_here_v1(r.body, public.whatsapp_catalog_sync_signature_internal(r.body)))::integer as a_signed_request_is_ours
  from (select jsonb_build_object('productId', 'x', 'askedAt', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')) as body) r;
select 1 / (not has_function_privilege('authenticated', 'public.whatsapp_catalog_sync_asked_here_v1(jsonb,text)', 'execute'))::integer as only_the_server_asks;
