-- La app de prueba ve lo que en el taller sigue apagado.
--
-- Una pantalla nueva entra con su interruptor apagado, y la de prueba corre contra los mismos datos: con el interruptor en
-- la base no había cómo mirarla con datos de verdad sin prenderla para todos. La app de desarrollo manda un encabezado en
-- cada pedido y, si quien pregunta administra el taller, la base le contesta como si estuviera prendido. A nadie más: una
-- versión instalada no lo manda, y los relojes no tienen encabezados, así que no suena ni avisa nada.
--
-- Parte por «Pasar a alguien» (20261231080000). Otro interruptor de la base se suma llamando a la misma función.
-- Contrato: docs/development/AGENT_VISUAL_WORKFLOW.md. Prueba: supabase/tests/the_test_app_tries_what_is_off.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231209000_the_test_app_tries_what_is_off.sql

begin;

set local lock_timeout = '3s';

create function public.trying_new_things_internal(p_tenant_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_headers text := nullif(current_setting('request.headers', true), '');
begin
  if v_headers is null or v_headers::jsonb ->> 'x-vinabike-trying' is distinct from 'on' then
    return false;
  end if;
  return exists (select from public.user_profiles profile
                  where profile.user_id = auth.uid() and profile.tenant_id = p_tenant_id
                    and profile.is_active is true and profile.role = 'admin');
exception when invalid_text_representation then
  return false;
end;
$$;

comment on function public.trying_new_things_internal(uuid) is
  'Si el pedido viene de la app de prueba y de quien administra el taller: entonces lo apagado se le muestra, sólo a ella.';
revoke all on function public.trying_new_things_internal(uuid) from public, anon, authenticated, service_role;

create or replace function public.today_handoff_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
set search_path to 'pg_catalog', 'public'
as $$
  select case when exists (select 1 from public.company_settings s
    where s.tenant_id = p_tenant_id and s.key = 'today_handoff_mode' and lower(btrim(s.value)) = 'on')
    or public.trying_new_things_internal(p_tenant_id) then 'on' else 'off' end
$$;

commit;
