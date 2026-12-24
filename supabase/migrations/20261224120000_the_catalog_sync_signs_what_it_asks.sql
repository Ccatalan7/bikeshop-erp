-- El aviso del catálogo de WhatsApp firma lo que pide.
--
-- Un producto que cambia le pide a `whatsapp-catalog-sync` que lo suba a Meta. La base
-- se presentaba con una llave de servidor guardada en la bóveda: una copia más de una
-- llave que puede todo, para un pedido que sólo nombra un producto. Ahora firma el pedido
-- con un secreto que nace aquí y que nadie lee fuera, y la función le pregunta a esta misma
-- base si la firma es suya y reciente. Nada que rotar ni que copiar.
begin;

do $secret$
begin
  if not exists (select from vault.secrets where name = 'whatsapp_catalog_sync_signing') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'whatsapp_catalog_sync_signing',
      'Firma de lo que la base le pide a whatsapp-catalog-sync (20261224120000). Nace aquí; nadie la lee fuera.');
  end if;
end
$secret$;

create or replace function public.whatsapp_catalog_sync_signature_internal(p_request jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.hmac(p_request::text, secret.decrypted_secret, 'sha256'), 'hex')
    from vault.decrypted_secrets secret
   where secret.name = 'whatsapp_catalog_sync_signing'
   order by secret.created_at desc
   limit 1
$$;

create or replace function public.whatsapp_catalog_sync_asked_here_v1(p_request jsonb, p_signature text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    p_signature = public.whatsapp_catalog_sync_signature_internal(p_request)
    and (p_request ->> 'askedAt')::timestamptz
        between clock_timestamp() - interval '15 minutes' and clock_timestamp() + interval '1 minute',
    false)
$$;

create or replace function public.ask_whatsapp_catalog_sync_internal(p_request jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request jsonb := p_request || jsonb_build_object(
    'askedAt', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  v_signature text := public.whatsapp_catalog_sync_signature_internal(v_request);
begin
  if v_signature is null then
    raise exception 'Falta la firma del catálogo de WhatsApp';
  end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/whatsapp-catalog-sync',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-catalog-signature', v_signature),
    body := v_request,
    timeout_milliseconds := 15000);
end
$$;

revoke all on function public.whatsapp_catalog_sync_signature_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.ask_whatsapp_catalog_sync_internal(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.whatsapp_catalog_sync_asked_here_v1(jsonb, text) from public, anon, authenticated;
grant execute on function public.whatsapp_catalog_sync_asked_here_v1(jsonb, text) to service_role;
comment on function public.whatsapp_catalog_sync_asked_here_v1(jsonb, text) is
  'Si esta base firmó ese pedido al catálogo de WhatsApp en los últimos 15 minutos. La pregunta la función whatsapp-catalog-sync antes de tocar nada (20261224120000).';

-- Los dos que pedían con la llave piden firmado. Lo demás queda igual.
do $patch$
declare
  v_source text;
  v_from integer;
  v_to integer;
begin
  v_source := pg_get_functiondef('public.enqueue_whatsapp_catalog_product_sync()'::regprocedure);
  if position('whatsapp_catalog_sync_service_role_key' in v_source) > 0 then
    v_from := position('  select decrypted_secret' in v_source);
    v_to := position('  if tg_op = ''DELETE'' then
    v_request_body := jsonb_build_object(' in v_source);
    if v_from = 0 or v_to < v_from then raise exception 'Revisar enqueue_whatsapp_catalog_product_sync'; end if;
    v_source := substr(v_source, 1, v_from - 1) || substr(v_source, v_to);
    v_source := replace(v_source, '  v_service_role_key text;
', '');
    v_from := position('  perform net.http_post(' in v_source);
    v_to := strpos(substr(v_source, v_from), '  );');
    if v_from = 0 or v_to = 0 then raise exception 'Revisar enqueue_whatsapp_catalog_product_sync'; end if;
    v_source := substr(v_source, 1, v_from - 1)
      || '  perform public.ask_whatsapp_catalog_sync_internal(v_request_body);'
      || substr(v_source, v_from + v_to + 3);
    execute v_source;
  end if;

  v_source := pg_get_functiondef('public.request_parent_set_whatsapp_catalog_sync(uuid,uuid)'::regprocedure);
  if position('whatsapp_catalog_sync_service_role_key' in v_source) > 0 then
    v_from := position('  begin
    execute $vault$' in v_source);
    v_to := position('  perform net.http_post(' in v_source);
    if v_from = 0 or v_to < v_from then raise exception 'Revisar request_parent_set_whatsapp_catalog_sync'; end if;
    v_source := substr(v_source, 1, v_from - 1) || substr(v_source, v_to);
    v_source := replace(v_source, '  v_service_role_key text;
', '');
    v_from := position('  perform net.http_post(' in v_source);
    v_to := strpos(substr(v_source, v_from), '  );');
    v_source := substr(v_source, 1, v_from - 1)
      || '  perform public.ask_whatsapp_catalog_sync_internal(jsonb_build_object(''productId'', v_product.id::text));'
      || substr(v_source, v_from + v_to + 3);
    execute v_source;
  end if;
end
$patch$;

commit;
