-- 20261205050000: el modelo que elige cada persona en el asistente, guardado
-- en la base.
--
-- La primera versión del selector (app sin publicar, 2026-12-05) guardaba la
-- elección en los metadatos de la cuenta con `auth.updateUser`. Eso dispara
-- el aviso «usuario actualizado» de auth, que la app trata como un cambio de
-- sesión: `TenantService` vacía su caché, el asistente deja de reconocer su
-- taller y borra la conversación (visto en la app real), y el router se
-- reconstruye, que pierde un formulario a medio llenar. Una preferencia de
-- pantalla no es un cambio de sesión: va en su tabla, por taller y persona,
-- y la sigue en el Mac y en el teléfono.
--
-- Locks: una tabla y dos funciones nuevas. Recuperación: drop de las dos
-- funciones y de la tabla; nada existente cambia.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table if not exists public.assistant_preferences (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  user_id uuid not null,
  model_role text not null check (model_role in ('deep', 'fast')),
  updated_at timestamptz not null default clock_timestamp(),
  primary key (tenant_id, user_id)
);

alter table public.assistant_preferences enable row level security;
revoke all on public.assistant_preferences from public, anon, authenticated;
grant all on public.assistant_preferences to service_role;

comment on table public.assistant_preferences is
  'Lo que cada persona elige para su asistente en un taller (hoy, el modelo: deep el más capaz, fast el rápido). Se lee y se guarda sólo con assistant_preferences_v1 y assistant_model_choice_set_v1.';

create or replace function public.assistant_preferences_v1()
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
  select coalesce((
    select jsonb_build_object('modelRole', preference.model_role)
      from public.assistant_preferences preference
     where preference.tenant_id = public.user_tenant_id()
       and preference.user_id = auth.uid()
  ), '{}'::jsonb)
$$;

revoke all on function public.assistant_preferences_v1() from public, anon, authenticated, service_role;
grant execute on function public.assistant_preferences_v1() to authenticated;

create or replace function public.assistant_model_choice_set_v1(p_model_role text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or auth.uid() is null then
    raise exception 'Assistant preferences are unavailable' using errcode = '42501';
  end if;
  if p_model_role is null or p_model_role not in ('deep', 'fast') then
    raise exception 'Invalid assistant model' using errcode = '22023';
  end if;
  insert into public.assistant_preferences (tenant_id, user_id, model_role)
  values (v_tenant_id, auth.uid(), p_model_role)
  on conflict (tenant_id, user_id) do update set
    model_role = excluded.model_role,
    updated_at = clock_timestamp();
  return jsonb_build_object('modelRole', p_model_role);
end;
$$;

revoke all on function public.assistant_model_choice_set_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.assistant_model_choice_set_v1(text) to authenticated;

commit;
