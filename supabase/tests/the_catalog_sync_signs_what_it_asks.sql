-- El aviso del catálogo de WhatsApp firma lo que pide (20261224120000).
begin;
select plan(13);

-- La copia parte sin secretos (test_production_shape.sh): el suyo lo crea la prueba.
select vault.create_secret(repeat('a', 64), 'whatsapp_catalog_sync_signing')
 where not exists (select from vault.secrets where name = 'whatsapp_catalog_sync_signing');
select is((select count(*)::integer from vault.secrets where name = 'whatsapp_catalog_sync_signing'), 1, 'la firma tiene un solo secreto, y nace en la base');
select ok(not pg_get_functiondef('public.enqueue_whatsapp_catalog_product_sync()'::regprocedure) ~ 'service_role_key|Authorization'
  and not pg_get_functiondef('public.request_parent_set_whatsapp_catalog_sync(uuid,uuid)'::regprocedure) ~ 'service_role_key|Authorization',
  'ninguno de los dos pide con una llave de servidor');
select ok(pg_get_functiondef('public.enqueue_whatsapp_catalog_product_sync()'::regprocedure) ~ 'ask_whatsapp_catalog_sync_internal\(v_request_body\)'
  and pg_get_functiondef('public.request_parent_set_whatsapp_catalog_sync(uuid,uuid)'::regprocedure) ~ 'ask_whatsapp_catalog_sync_internal\(jsonb_build_object',
  'los dos piden firmado');

create temporary table pedido as
select jsonb_build_object('productId', 'p-1', 'askedAt', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')) as body;
select ok(public.whatsapp_catalog_sync_asked_here_v1(body, public.whatsapp_catalog_sync_signature_internal(body)), 'lo que firmó la base es suyo') from pedido;
select ok(public.whatsapp_catalog_sync_asked_here_v1(('{"askedAt": "' || (body ->> 'askedAt') || '",   "productId":"p-1"}')::jsonb,
  public.whatsapp_catalog_sync_signature_internal(body)), 'el orden de los campos no cambia la firma') from pedido;
select ok(not public.whatsapp_catalog_sync_asked_here_v1(body || '{"productId":"p-2"}', public.whatsapp_catalog_sync_signature_internal(body)), 'con otro producto no vale') from pedido;
select ok(not public.whatsapp_catalog_sync_asked_here_v1(body, repeat('0', 64)), 'una firma cualquiera no vale') from pedido;
select ok(not public.whatsapp_catalog_sync_asked_here_v1(body, null), 'sin firma no vale') from pedido;
select ok(not public.whatsapp_catalog_sync_asked_here_v1(viejo, public.whatsapp_catalog_sync_signature_internal(viejo)), 'una de hace una hora no vale')
from (select body || jsonb_build_object('askedAt', to_char((clock_timestamp() - interval '1 hour') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')) as viejo from pedido) v;
select ok(not public.whatsapp_catalog_sync_asked_here_v1('{"productId":"p-1"}', public.whatsapp_catalog_sync_signature_internal('{"productId":"p-1"}')), 'sin hora no vale');

select ok(has_function_privilege('service_role', 'public.whatsapp_catalog_sync_asked_here_v1(jsonb,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.whatsapp_catalog_sync_asked_here_v1(jsonb,text)', 'execute')
  and not has_function_privilege('anon', 'public.whatsapp_catalog_sync_asked_here_v1(jsonb,text)', 'execute'), 'sólo el servidor pregunta si la firma es suya');
select ok(not has_function_privilege('service_role', 'public.whatsapp_catalog_sync_signature_internal(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.whatsapp_catalog_sync_signature_internal(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.whatsapp_catalog_sync_signature_internal(jsonb)', 'execute'), 'nadie de fuera firma');
select ok(not has_function_privilege('service_role', 'public.ask_whatsapp_catalog_sync_internal(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.ask_whatsapp_catalog_sync_internal(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.ask_whatsapp_catalog_sync_internal(jsonb)', 'execute'), 'ni pide a nombre de la base');

select * from finish();
rollback;
