-- Quién está en el taller, y quién está frente a esta pantalla.
--
-- El computador del taller queda con la sesión de una persona todo el día, esté quien esté. La cuenta dice
-- con qué permiso se hizo algo; quién lo hizo, no siempre. La asistencia sí se marca todos los días, así que
-- la base puede decir quién estaba.
--
-- - `shop_people_here_internal`: quién tenía la entrada marcada a esa hora.
-- - `shop_person_at_internal`: la cuenta y quién estaba. Su dueño estaba, nunca marca (el dueño del taller) o
--   no había nadie: es él. No estaba y había una sola persona que usa el ERP: probablemente ella
--   (`sure: false`). Varias: no se sabe.
-- - `shop_person_here_v1`: lo mismo para quien la llama, ahora. Desde un teléfono es siempre su dueño.
--
-- Sirve para ordenar y para dejar propuesto («¿quién soy?»), nunca para afirmar quién firmó un cambio: eso
-- lo dice la cuenta, con quién estaba al lado.
--
-- Contrato: docs/architecture/quien-hizo-cada-cambio.md. Prueba: supabase/tests/who_is_at_the_shop.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231160000_who_is_at_the_shop.sql

begin;

set local lock_timeout = '3s';

create or replace function public.shop_people_here_internal(p_tenant_id uuid, p_at timestamptz default now())
returns table (employee_id uuid, user_id uuid, name text, since timestamptz, uses_erp boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select here.employee_id, here.user_id, here.name, here.since, here.uses_erp
    from (
      select distinct on (a.employee_id) a.employee_id,
             coalesce(
               (select p.user_id from public.user_profiles p
                 where p.tenant_id = a.tenant_id and p.employee_id = a.employee_id and p.user_id is not null
                 order by p.is_active desc nulls last, p.created_at limit 1),
               (select w.auth_user_id from public.employee_portal_accounts w
                 where w.tenant_id = a.tenant_id and w.employee_id = a.employee_id and w.auth_user_id is not null
                 order by w.is_active desc nulls last, w.created_at limit 1)) as user_id,
             nullif(btrim(concat_ws(' ', nullif(btrim(e.first_name), ''), nullif(btrim(e.last_name), ''))), '') as name,
             a.check_in as since,
             exists (select 1 from public.user_profiles p
                      where p.tenant_id = a.tenant_id and p.employee_id = a.employee_id and p.is_active) as uses_erp
        from public.attendances a
        join public.employees e on e.id = a.employee_id and e.tenant_id = a.tenant_id
       where a.tenant_id = p_tenant_id
         -- Una entrada sin salida de hace más de 16 horas es una salida que se olvidó.
         and a.check_in <= p_at and a.check_in > p_at - interval '16 hours'
         and (a.check_out is null or a.check_out > p_at)
       order by a.employee_id, a.check_in desc
    ) here
   order by here.since
$$;

create or replace function public.shop_person_at_internal(
  p_tenant_id uuid, p_user_id uuid, p_at timestamptz default now(), p_phone boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_employee uuid;
  v_account jsonb;
  v_here jsonb;
  v_count integer;
  v_likely jsonb;
  v_clocks boolean;
  v_in boolean;
  v_person jsonb;
  v_sure boolean;
begin
  if p_tenant_id is null or p_user_id is null then
    return null;
  end if;
  select coalesce(
    (select p.employee_id from public.user_profiles p
      where p.tenant_id = p_tenant_id and p.user_id = p_user_id and p.employee_id is not null limit 1),
    (select w.employee_id from public.employee_portal_accounts w
      where w.tenant_id = p_tenant_id and w.auth_user_id = p_user_id limit 1))
    into v_employee;
  v_account := jsonb_build_object('user_id', p_user_id, 'employee_id', v_employee,
    'name', public.erp_actor_display_name(p_user_id, p_tenant_id));

  select coalesce(jsonb_agg(jsonb_build_object('user_id', h.user_id, 'employee_id', h.employee_id,
           'name', h.name, 'since', h.since, 'uses_erp', h.uses_erp) order by h.since), '[]'::jsonb),
         count(*)::integer, coalesce(bool_or(h.employee_id = v_employee), false),
         -- El mecánico que nunca abre el ERP no compite con quien sí lo usa.
         case when count(*) filter (where h.uses_erp) = 1
                then (array_agg(jsonb_build_object('user_id', h.user_id, 'employee_id', h.employee_id, 'name', h.name)) filter (where h.uses_erp))[1]
              when count(*) = 1
                then (array_agg(jsonb_build_object('user_id', h.user_id, 'employee_id', h.employee_id, 'name', h.name)))[1] end
    into v_here, v_count, v_in, v_likely
    from public.shop_people_here_internal(p_tenant_id, p_at) h;

  -- Quien no marca hace un mes no es de los que marcan: el dueño, un socio.
  v_clocks := v_employee is not null and exists (
    select 1 from public.attendances a
     where a.tenant_id = p_tenant_id and a.employee_id = v_employee
       and a.check_in > p_at - interval '30 days' and a.check_in <= p_at);

  if p_phone or v_in or not v_clocks or v_count = 0 then
    v_person := v_account;
    v_sure := p_phone or not v_clocks or v_count <= 1;
  else
    v_person := v_likely;
    v_sure := false;
  end if;
  return jsonb_build_object(
    'account', v_account,
    -- La cuenta es de alguien que marca, no estaba, y había otra gente.
    'away', v_clocks and not v_in and v_count > 0,
    'here', v_here,
    'person', v_person,
    'sure', v_sure);
end;
$$;

create or replace function public.shop_person_here_v1(p_phone boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_tenant uuid := public.erp_member_tenant_id();
  v_read jsonb;
begin
  if auth.uid() is null or v_tenant is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  v_read := public.shop_person_at_internal(v_tenant, auth.uid(), now(), coalesce(p_phone, false));
  -- La hora en que entró cada uno es de quien lleva la asistencia.
  return v_read || jsonb_build_object('here',
    (select coalesce(jsonb_agg(h.value - 'since' order by h.ordinality), '[]'::jsonb)
       from jsonb_array_elements(v_read->'here') with ordinality h));
end;
$$;

revoke all on function public.shop_people_here_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.shop_person_at_internal(uuid, uuid, timestamptz, boolean) from public, anon, authenticated, service_role;
revoke all on function public.shop_person_here_v1(boolean) from public, anon, authenticated, service_role;
grant execute on function public.shop_person_here_v1(boolean) to authenticated;

commit;
