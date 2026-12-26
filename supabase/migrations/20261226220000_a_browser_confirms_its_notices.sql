-- Al activar los avisos en un navegador le llega uno, «Avisos activados», que dice cuándo le van a
-- sonar. Un iPhone no se puede probar desde aquí: si ése llega, llegan los demás, y si no llega, la
-- respuesta del servicio queda en `web_push_devices.told_status` (20261226200000).
--
-- Sólo al navegador de quien pregunta, y no más de uno cada diez segundos.
-- Vuelta atrás: drop function public.confirm_web_push_device_v1(text); la app los activa igual, sin ese aviso.
begin;
set local lock_timeout = '5s';

create function public.confirm_web_push_device_v1(p_endpoint text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  device public.web_push_devices%rowtype;
  at_all_hours boolean;
  host text := public.bike_portrait_host_internal();
  secret text;
begin
  update public.web_push_devices mine set told_at = clock_timestamp()
   where mine.endpoint = p_endpoint and mine.user_id = (select auth.uid())
     and (mine.told_at is null or mine.told_at < clock_timestamp() - interval '10 seconds')
  returning * into device;
  if not found then
    return;
  end if;
  select public.account_has_permission_internal(person.role, person.permissions, 'accounting') into at_all_hours
    from public.user_profiles person where person.user_id = device.user_id and person.tenant_id = device.tenant_id;
  select kept.decrypted_secret into secret from vault.decrypted_secrets kept
   where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
   order by kept.created_at desc limit 1;
  if secret is null or host is null then
    return;
  end if;
  perform net.http_post(
    url := host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', secret),
    body := jsonb_build_object('type', 'WEB_PUSH_CONFIRM', 'table', 'web_push_devices', 'schema', 'public',
      'record', jsonb_build_object('user_id', device.user_id, 'address', device.endpoint, 'p256dh', device.p256dh,
        'auth', device.auth, 'origin', device.origin, 'at_all_hours', coalesce(at_all_hours, false))),
    timeout_milliseconds := 8000);
end
$$;
comment on function public.confirm_web_push_device_v1(text) is
  'Le manda a este navegador el aviso «Avisos activados» (20261226220000).';
revoke all on function public.confirm_web_push_device_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.confirm_web_push_device_v1(text) to authenticated;

commit;
