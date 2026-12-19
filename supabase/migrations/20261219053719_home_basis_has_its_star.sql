-- 20261219053719: la base contable del Inicio (efectivo o devengado) que cada persona
-- marca con la estrella.
--
-- El Inicio parte en efectivo, como el tablero de siempre; el del 18-12 partía en devengado
-- sin que nadie lo pidiera (dueño, 2026-12-19: «siempre el default fue el efectivo… haz que
-- también se pueda elegir el default a través de marcarlo como favorito, como con una
-- estrella»). La estrella va en la misma fila que la del tramo (`home_preferences`,
-- 20261218090000), por taller y persona, y se guarda aparte: marcar una no toca la otra.
--
-- Sin estrella la columna queda vacía y decide la app: el valor por defecto tiene un solo
-- dueño.
--
-- Locks: una columna sin valor por defecto en una tabla con una fila por persona, y dos
-- funciones. La app publicada ignora la llave nueva de la lectura. Recuperación:
-- supabase/manual_checks/recovery/rollback_20261219053719_home_basis_has_its_star.sql.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.home_preferences
  add column if not exists money_basis text
    constraint home_preferences_money_basis check (money_basis in ('cash', 'accrual'));

comment on column public.home_preferences.money_basis is
  'La base contable con que parte Finanzas en el Inicio: cash (efectivo) o accrual (devengado). Vacía, la persona no marcó ninguna y decide la app.';

comment on table public.home_preferences is
  'Lo que cada persona deja por defecto en su Inicio, por taller: el tramo del gráfico y la base contable. Se lee con home_preferences_v1 y se guarda con home_chart_range_set_v1 y home_money_basis_set_v1.';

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
             'to', preference.custom_to,
             'moneyBasis', preference.money_basis))
      from public.home_preferences preference
     where preference.tenant_id = v_tenant_id
       and preference.user_id = auth.uid()
  ), '{}'::jsonb);
end;
$$;

revoke all on function public.home_preferences_v1() from public, anon, authenticated, service_role;
grant execute on function public.home_preferences_v1() to authenticated;

create or replace function public.home_money_basis_set_v1(p_basis text)
returns jsonb
language plpgsql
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
  if p_basis is null or p_basis not in ('cash', 'accrual') then
    raise exception 'Invalid home money basis' using errcode = '22023';
  end if;

  -- Quien sólo marca la base queda con el tramo de siempre, seis meses.
  insert into public.home_preferences (tenant_id, user_id, money_basis)
  values (v_tenant_id, auth.uid(), p_basis)
  on conflict (tenant_id, user_id) do update set
    money_basis = excluded.money_basis,
    updated_at = clock_timestamp();

  return jsonb_build_object('moneyBasis', p_basis);
end;
$$;

revoke all on function public.home_money_basis_set_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.home_money_basis_set_v1(text) to authenticated;

commit;
