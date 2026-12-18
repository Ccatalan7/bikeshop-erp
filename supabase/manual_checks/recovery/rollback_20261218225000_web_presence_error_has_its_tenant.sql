-- Vuelta atrás de 20261218225000_web_presence_error_has_its_tenant.sql: el error vuelve a
-- anotarse sin taller y las corridas salen de la sombra.
begin;
set local lock_timeout = '3s';

drop trigger if exists zz_row_without_tenant_shadow on public.web_presence_runs;

create or replace function public.invoke_web_presence_collect(p_action text)
 returns bigint
 language plpgsql
 security definer
 set search_path to 'public', 'vault', 'net', 'pg_catalog'
as $function$
declare
  v_secret text;
  v_request_id bigint;
begin
  if p_action not in ('collect', 'inspect') then
    raise exception 'web_presence_action_invalid' using errcode = '22023';
  end if;

  select secret.decrypted_secret into v_secret
    from vault.decrypted_secrets secret
   where secret.name = 'web_presence_collect_secret'
   order by secret.created_at desc
   limit 1;

  if nullif(v_secret, '') is null then
    insert into public.web_presence_runs (task, status, finished_at, detail)
    values (p_action, 'error', now(), jsonb_build_object('error', 'Falta el secreto web_presence_collect_secret en Vault'));
    return null;
  end if;

  select net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/web-presence-collect',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-web-presence-secret', v_secret
    ),
    body := jsonb_build_object('action', p_action),
    timeout_milliseconds := 5000
  ) into v_request_id;

  return v_request_id;
end;
$function$;

commit;
