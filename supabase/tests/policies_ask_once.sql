begin;
select no_plan();

-- Las políticas preguntan una vez por consulta (R-121, 20261218210000 a 213000).
-- La política nueva es la vieja con cada `ayudante(x)` reemplazada por una expresión
-- sobre una lista calculada una vez; el texto se comprobó carácter por carácter al
-- generarlo. Aquí se prueba que cada reemplazo responde lo mismo que la ayudante para
-- cada tipo de usuario y cada taller posible, y después algunas lecturas y escrituras de
-- punta a punta. Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a6e10000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Uno', 'uno-rls@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Dos', 'dos-rls@example.invalid', 'America/Santiago', true),
  (pg_temp.id(3), 'Taller Cerrado', 'tres-rls@example.invalid', 'America/Santiago', false);

-- Quién es quién: (número, tipo de cuenta, bloqueado hasta).
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at, banned_until)
select pg_temp.id(u.n), 'authenticated', 'authenticated', 'persona' || u.n || '-rls@example.invalid', '', now(),
       jsonb_build_object('account_type', u.kind), '{}', now(), now(), u.banned
  from (values (11, 'erp_owner', null::timestamptz),   -- admin del uno
               (12, 'erp_staff', null),                -- manager del uno
               (13, 'erp_staff', null),                -- contadora del uno
               (14, 'erp_staff', null),                -- cajero con contabilidad por permiso
               (15, 'erp_staff', null),                -- cajero con ajustes y usuarios por permiso
               (16, 'erp_staff', null),                -- mecánico sin nada
               (17, 'erp_staff', null),                -- admin del uno, con un perfil apagado en el dos
               (18, 'erp_staff', null),                -- admin con el perfil apagado
               (19, 'erp_staff', null),                -- admin del taller cerrado
               (20, 'erp_staff', now() + interval '1 day'),  -- admin bloqueado
               (21, 'erp_staff', now() - interval '1 day'),  -- admin con el bloqueo vencido
               (22, 'customer', null),                 -- cliente del portal
               (23, 'erp_staff', null),                -- admin con cuenta del portal del trabajador
               (24, 'erp_staff', null)) u(n, kind, banned);
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 24) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'manager', '{}', true),
  (pg_temp.id(13), pg_temp.id(1), 'accountant', '{}', true),
  (pg_temp.id(14), pg_temp.id(1), 'cashier', '{"access_accounting": true}', true),
  (pg_temp.id(15), pg_temp.id(1), 'cashier', '{"edit_settings": true, "manage_users": true}', true),
  (pg_temp.id(16), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(17), pg_temp.id(1), 'admin', '{}', true),
  -- Un usuario tiene un solo perfil activo (user_profiles_one_active_tenant_per_user_uidx).
  (pg_temp.id(17), pg_temp.id(2), 'cashier', '{}', false),
  (pg_temp.id(18), pg_temp.id(1), 'admin', '{}', false),
  (pg_temp.id(19), pg_temp.id(3), 'admin', '{}', true),
  (pg_temp.id(20), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(21), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(23), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(24), pg_temp.id(2), 'accountant', '{}', true);
-- La cuenta del portal del trabajador no necesita su ficha para esta prueba.
set local session_replication_role = replica;
insert into public.employee_portal_accounts (tenant_id, employee_id, auth_user_id, username, login_email, is_active)
values (pg_temp.id(1), pg_temp.id(90), pg_temp.id(23), 'portal-rls', 'portal-rls@example.invalid', true);
set local session_replication_role = origin;

create function pg_temp.as_user(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{}' else json_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.id(p_n)::text, ''), true);
$$;

-- 1. Cada reemplazo responde lo mismo que su ayudante, para cada usuario (y sin usuario)
--    y cada taller (el propio, otro, el cerrado, ninguno y uno que no existe).
create temp table answers (who integer, tenant uuid, helper text, old boolean, new boolean);
do $$
declare
  v_who integer;
  v_tenant uuid;
begin
  foreach v_who in array array[11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, null] loop
    perform pg_temp.as_user(v_who);
    foreach v_tenant in array array[pg_temp.id(1), pg_temp.id(2), pg_temp.id(3), null, gen_random_uuid()] loop
      insert into answers values
        (v_who, v_tenant, 'is_active_tenant_member', public.is_active_tenant_member(v_tenant),
         coalesce((v_tenant = any ((select public.rls_member_tenant_ids())::uuid[])), false)),
        (v_who, v_tenant, 'messaging_is_staff_in_tenant', public.messaging_is_staff_in_tenant(v_tenant),
         coalesce((v_tenant = any ((select public.rls_member_tenant_ids())::uuid[])), false)),
        (v_who, v_tenant, 'can_manage_tenant_accounting', public.can_manage_tenant_accounting(v_tenant),
         coalesce((v_tenant = any ((select public.rls_accounting_tenant_ids())::uuid[])), false)),
        (v_who, v_tenant, 'can_edit_tenant_settings', public.can_edit_tenant_settings(v_tenant),
         coalesce((v_tenant = any ((select public.rls_settings_tenant_ids())::uuid[])), false)),
        (v_who, v_tenant, 'can_manage_tenant_hr', public.can_manage_tenant_hr(v_tenant),
         coalesce((v_tenant = (select public.rls_hr_tenant_id())), false)),
        (v_who, v_tenant, 'can_manage_tenant_payroll', public.can_manage_tenant_payroll(v_tenant),
         coalesce((v_tenant = (select public.rls_payroll_tenant_id())), false));
    end loop;
  end loop;
  perform pg_temp.as_user(null);
end
$$;
select is((select count(*)::integer from answers), 450, '15 usuarios × 5 talleres × 6 ayudantes');
select is((select string_agg(format('%s %s %s', who, helper, tenant), ', ') from answers where old is distinct from new), null,
  'ninguna respuesta cambia');
select ok((select count(*) from answers where old) >= 40, 'y la prueba no es trivial: muchas respuestas son sí');
select is((select count(distinct helper)::integer from answers where old), 6, 'cada ayudante dice sí a alguien');
select is((select string_agg(who::text, ',' order by who) from (select distinct who from answers where helper = 'can_manage_tenant_hr' and old) x),
  '11,12,15,17,21', 'RR. HH.: admin, manager, permiso de usuarios y el bloqueo vencido; no el bloqueado ni el del portal');
select is((select string_agg(who::text, ',' order by who) from (select distinct who from answers where helper = 'is_active_tenant_member' and old) x),
  '11,12,13,14,15,16,17,20,21,23,24', 'miembro: todos los perfiles activos de talleres abiertos');

-- 2. Las listas sólo las ejecuta authenticated, el rol de estas políticas. Son ocho
--    desde 20261230110000, que agregó las dos de quien compra sin ver los libros.
select ok((select bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
               and not bool_or(has_function_privilege('anon', p.oid, 'execute'))
               and not bool_or(has_function_privilege('service_role', p.oid, 'execute'))
               and count(*) = 8
          from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'rls\_%'), 'las ocho listas: sólo authenticated');

-- 3. De punta a punta, con las políticas instaladas.
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.id(101), pg_temp.id(1), 'Cliente Uno', true), (pg_temp.id(102), pg_temp.id(2), 'Cliente Dos', true);
create function pg_temp.seen(p_who integer) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.as_user(p_who);
  set local role authenticated;
  select string_agg(name, ', ' order by name) into v from public.customers where id in (pg_temp.id(101), pg_temp.id(102));
  reset role;
  perform pg_temp.as_user(null);
  return v;
end $$;
select is(pg_temp.seen(11), 'Cliente Uno', 'el admin del uno ve los clientes del uno');
select is(pg_temp.seen(17), 'Cliente Uno', 'con un perfil apagado en el otro taller, ve sólo el suyo');
select is(pg_temp.seen(18), null, 'el perfil apagado no ve nada');
select is(pg_temp.seen(19), null, 'el taller cerrado no ve nada');

select pg_temp.as_user(11);
set local role authenticated;
select lives_ok($$insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(103), pg_temp.id(1), 'Nuevo Uno', true)$$,
  'el admin crea un cliente en su taller');
select throws_ok($$insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(104), pg_temp.id(2), 'Ajeno', true)$$,
  '42501', null, 'y no en otro');
select throws_ok($$update public.customers set tenant_id = pg_temp.id(2) where id = pg_temp.id(103)$$,
  '42501', null, 'no puede pasar un cliente a otro taller');
reset role;
select pg_temp.as_user(null);

select * from finish();
rollback;
