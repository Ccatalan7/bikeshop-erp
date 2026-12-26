-- Vuelta atrás de 20261226200000. Antes, desplegar push-notification de la versión anterior: la nueva
-- pregunta en `notice_devices_v1`. Los navegadores registrados se pierden y se registran solos si vuelve.
begin;
drop function if exists public.notice_devices_v1(uuid, uuid[], text);
drop function if exists public.account_has_permission_internal(text, jsonb, text);
drop trigger if exists a_device_rings_for_one_account on public.user_fcm_tokens;
drop function if exists public.a_device_rings_for_one_account();
drop function if exists public.web_push_told_v1(text, integer);
drop function if exists public.forget_web_push_device_v1(text);
drop function if exists public.save_web_push_device_v1(text, text, text, text, uuid);
drop function if exists public.web_push_public_key_v1();
drop function if exists public.web_push_identity_create_v1(text, text);
drop function if exists public.web_push_identity_v1();
drop function if exists public.web_push_identity_ask_internal();
delete from vault.secrets where id in (select secret_id from public.web_push_identity);
drop table if exists public.web_push_identity;
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(source, $more$
    ('Un navegador se registra solo para los avisos al abrir el ERP.',
       array['web_push_devices']),$more$, '');
end
$policy$;
drop table if exists public.web_push_devices;
commit;
