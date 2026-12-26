-- Verifica 20261226200000_notices_reach_the_browser_in_shop_hours.sql. Lo que falte falla con «division by zero».
select 1 / (count(*) = 2 and bool_and(c.relrowsecurity)
            and bool_and(not has_table_privilege('authenticated', c.oid, 'select, insert, update, delete'))
            and bool_and(not has_table_privilege('anon', c.oid, 'select, insert, update, delete')))::integer as nobody_reads_the_tables
  from pg_class c where c.oid in ('public.web_push_devices'::regclass, 'public.web_push_identity'::regclass);

-- La firma y la lista de aparatos son del servidor; anotarse, de quien tiene sesión.
select 1 / (count(*) = 4 and bool_and(has_function_privilege('service_role', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as only_the_server
  from pg_proc routine where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('notice_devices_v1', 'web_push_identity_v1', 'web_push_identity_create_v1', 'web_push_told_v1');
select 1 / (count(*) = 3 and bool_and(has_function_privilege('authenticated', routine.oid, 'execute'))
            and bool_and(not has_function_privilege('anon', routine.oid, 'execute')))::integer as only_with_a_session
  from pg_proc routine where routine.pronamespace = 'public'::regnamespace
   and routine.proname in ('save_web_push_device_v1', 'forget_web_push_device_v1', 'web_push_public_key_v1');

-- Quien lleva la contabilidad recibe siempre; los demás, sólo con el taller abierto.
select 1 / (count(*) filter (where (device.rings_until is null)
                                   <> public.account_has_permission_internal(person.role, person.permissions, 'accounting')
                                or device.rings_until <= now()) = 0)::integer as each_account_in_its_hours
  from public.user_profiles person
  cross join lateral public.notice_devices_v1(person.tenant_id, array[person.user_id]) device
 where person.is_active;
