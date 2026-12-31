-- Una llave retirada no lee ni escribe por la API.
--
-- Los programas entran hoy con las llaves vigentes, que duran minutos. Ésta revisa cada pedido antes de atenderlo y rechaza el que viene
-- firmado con la llave del servidor que se dejó de usar. Las personas y lo que corre con las llaves vigentes no notan nada: para
-- ellos sale en la primera línea.
--
-- Vuelta atrás, sin tocar la función:
--   alter role authenticator in database postgres reset pgrst.db_pre_request; notify pgrst, 'reload config';

begin;

set local lock_timeout = '3s';

create function public.api_request_gate()
returns void
language plpgsql
stable
security invoker
set search_path to 'pg_catalog', 'pg_temp'
as $$
declare
  v_claims jsonb;
begin
  if current_user <> 'service_role' then return; end if;
  v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  if v_claims->>'iss' = 'supabase' and v_claims->>'iat' = '1760064235' then
    raise exception 'Esta llave ya no se usa.' using errcode = 'insufficient_privilege', hint = 'retired_key';
  end if;
end;
$$;

comment on function public.api_request_gate() is
  'Se llama antes de cada pedido de la API: rechaza los firmados con una llave retirada (20261231360000).';

revoke all on function public.api_request_gate() from public, anon, authenticated, service_role;
grant execute on function public.api_request_gate() to anon, authenticated, service_role;

-- Sólo en esta base: el rol es de todo el servidor, y una copia de pruebas no le cambia nada a las demás.
do $$
begin
  execute format('alter role authenticator in database %I set pgrst.db_pre_request = %L', current_database(), 'public.api_request_gate');
end;
$$;
notify pgrst, 'reload config';

commit;
