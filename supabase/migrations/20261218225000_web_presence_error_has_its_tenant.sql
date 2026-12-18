-- R-130 · El error de la recolección de Google se anota en su taller (2026-12-18).
--
-- Cuando falta el secreto en Vault, `invoke_web_presence_collect` dejaba una fila de error
-- en `web_presence_runs` sin taller. «Sitio Web › Reportes» lee esa tabla por taller (RLS),
-- así que nadie habría visto el error: la recolección dejaba de correr en silencio. No ha
-- pasado (0 errores de 870 corridas), pero era la única escritura sin taller de la tabla.
-- Ahora el error se anota en cada taller que ya tiene recolecciones, que es quien mira esos
-- reportes; y la tabla entra a la sombra de R-130 (20261218224000).
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218225000_web_presence_error_has_its_tenant.sql

begin;

set local lock_timeout = '3s';

do $guard$
begin
  if (select md5(prosrc) from pg_proc
       where oid = 'public.invoke_web_presence_collect(text)'::regprocedure)
     is distinct from '374c0c3d182f7efcf7dd7d0f06e82b96' then
    raise exception 'invoke_web_presence_collect changed since 2026-12-18: review before patching';
  end if;
end;
$guard$;

lock table public.web_presence_runs in share row exclusive mode nowait;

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
    -- R-130 (2026-12-18): sin taller, esta fila no la veía nadie. Se anota en cada taller
    -- que ya tiene recolecciones, que es quien mira «Sitio Web › Reportes».
    insert into public.web_presence_runs (tenant_id, task, status, finished_at, detail)
    select distinct run.tenant_id, p_action, 'error', now(),
           jsonb_build_object('error', 'Falta el secreto web_presence_collect_secret en Vault')
      from public.web_presence_runs run
     where run.tenant_id is not null;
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

drop trigger if exists zz_row_without_tenant_shadow on public.web_presence_runs;
create trigger zz_row_without_tenant_shadow
  after insert or update on public.web_presence_runs
  for each row
  when (new.tenant_id is null
        and not public.workshop_restore_effect_suppressed(
          'web_presence_runs'::regclass, 'zz_row_without_tenant_shadow'::name))
  execute function private.note_row_without_tenant();

commit;
