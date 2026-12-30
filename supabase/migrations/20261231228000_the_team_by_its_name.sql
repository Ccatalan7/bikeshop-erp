-- Los nombres del equipo, para cualquiera que trabaje aquí (R-330).
--
-- El chat sacaba quién es del taller de `get_tenant_users`, que es de administración:
-- a un mecánico le contestaba 403 cada vez que se leía la bandeja (13 veces en seis
-- minutos el 2026-12-29). Sin esa lista, un chat interno decía «Usuario Desconocido»
-- y en un chat de la página lo que contestaba un compañero parecía del cliente.
--
-- Trae también a quien ya no trabaja: lo que escribió sigue siendo del taller. Sólo
-- el nombre; ni correo, ni cargo, ni permisos.
begin;

create or replace function public.staff_names_v1()
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_object_agg(profile.user_id, coalesce(
           nullif(btrim(concat_ws(' ', nullif(btrim(worker.first_name), ''), nullif(btrim(worker.last_name), ''))), ''),
           nullif(btrim(account.raw_user_meta_data ->> 'display_name'), ''),
           nullif(btrim(account.raw_user_meta_data ->> 'full_name'), ''),
           nullif(btrim(account.raw_user_meta_data ->> 'name'), ''),
           nullif(btrim(shop.shop_name), ''),
           'Equipo')), '{}'::jsonb)
    from public.user_profiles profile
    join public.tenants shop on shop.id = profile.tenant_id
    join auth.users account on account.id = profile.user_id
    left join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = profile.tenant_id
   where profile.tenant_id = public.erp_member_tenant_id();
$$;
comment on function public.staff_names_v1() is
  'Quiénes son o fueron del taller, por su cuenta: {user_id: nombre}. La lee cualquiera del equipo; a una cuenta de cliente le contesta vacío (20261231228000).';
revoke all on function public.staff_names_v1() from public, anon, authenticated, service_role;
grant execute on function public.staff_names_v1() to authenticated;

commit;
