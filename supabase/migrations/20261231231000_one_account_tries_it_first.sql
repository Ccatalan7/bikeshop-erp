-- Una cuenta lo prueba primero, en su teléfono de verdad.
--
-- La app de prueba ya ve lo apagado (20261231209000), pero vive en un computador. El dueño usa el ERP desde su teléfono, y
-- una pantalla nueva se entiende usándola un día, no mirando una captura. `company_settings.new_things_for` nombra las
-- cuentas que ven lo nuevo antes que el resto, separadas por comas: la base les contesta como si estuviera prendido, y la
-- app instalada les muestra las pantallas nuevas (`lib/shared/services/new_screens.dart`). El taller sigue igual.
--
-- Vale para todo lo que ya pregunta `trying_new_things_internal`. Un reloj no tiene cuenta: nada suena ni avisa por esto.
-- La fila la escribe quien administra, como las demás de `company_settings`.
--
-- Contrato: docs/development/AGENT_VISUAL_WORKFLOW.md. Prueba: supabase/tests/the_test_app_tries_what_is_off.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231231000_one_account_tries_it_first.sql

begin;

set local lock_timeout = '3s';

create or replace function public.trying_new_things_internal(p_tenant_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_headers text := nullif(current_setting('request.headers', true), '');
  v_account uuid := auth.uid();
begin
  if v_account is null then return false; end if;
  -- La cuenta que lo prueba primero, desde cualquier equipo.
  if exists (select from public.company_settings setting
              join public.user_profiles profile
                on profile.user_id = v_account and profile.tenant_id = p_tenant_id and profile.is_active is true
             where setting.tenant_id = p_tenant_id and setting.key = 'new_things_for'
               and v_account::text = any (string_to_array(regexp_replace(lower(setting.value), '\s', '', 'g'), ','))) then
    return true;
  end if;
  -- La app de prueba, de quien administra.
  if v_headers is null or v_headers::jsonb ->> 'x-vinabike-trying' is distinct from 'on' then
    return false;
  end if;
  return exists (select from public.user_profiles profile
                  where profile.user_id = v_account and profile.tenant_id = p_tenant_id
                    and profile.is_active is true and profile.role = 'admin');
exception when invalid_text_representation then
  return false;
end;
$$;

comment on function public.trying_new_things_internal(uuid) is
  'Si lo apagado se le muestra igual a quien pregunta: la cuenta que lo prueba primero (new_things_for) o la app de prueba de quien administra.';

commit;
