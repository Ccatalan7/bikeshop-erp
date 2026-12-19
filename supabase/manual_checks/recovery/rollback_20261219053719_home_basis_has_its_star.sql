-- Vuelta atrás de 20261219053719_home_basis_has_its_star.sql: la lectura de antes, sin la
-- base. Se pierden las estrellas de la base; las del tramo quedan. La app publicada sin esa
-- llave parte en efectivo, y su estrella avisa que no se guardó.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.home_preferences_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant_id is null or not public.is_active_tenant_member(v_tenant_id) then
    raise exception 'home_preferences_forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_strip_nulls(jsonb_build_object(
             'chartRange', preference.chart_range,
             'from', preference.custom_from,
             'to', preference.custom_to))
      from public.home_preferences preference
     where preference.tenant_id = v_tenant_id
       and preference.user_id = auth.uid()
  ), '{}'::jsonb);
end;
$$;

drop function if exists public.home_money_basis_set_v1(text);
alter table public.home_preferences drop column if exists money_basis;

commit;
