-- Lectura de 20261231510000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when (select attnotnull and atttypid = 'text[]'::regtype from pg_attribute where attrelid = 'public.user_fcm_tokens'::regclass and attname = 'turned_off')
  and has_column_privilege('authenticated', 'public.user_fcm_tokens', 'turned_off', 'insert, update') then 1 else 0 end) as la_app_lo_puede_decir;
select 1 / (case when pg_get_functiondef('public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)'::regprocedure) like '%turned_off%'
  and pg_get_functiondef('public.staff_phones_internal(uuid)'::regprocedure) like '%turned_off%'
  and pg_get_functiondef('public.team_message_plan_internal(timestamptz)'::regprocedure) like '%turned_off%'
  and pg_get_functiondef('public.team_people_v1()'::regprocedure) like '%turned_off%' then 1 else 0 end) as los_cuatro_lo_miran;
-- Con nada apagado, a cada teléfono le suena lo mismo que antes.
select 1 / (case when not exists (
  select from public.user_fcm_tokens token
    join public.user_profiles person on person.user_id = token.user_id and person.is_active is not false
   where token.turned_off = '{}' and public.account_has_permission_internal(person.role, person.permissions, 'accounting')
     and not exists (select from public.notice_devices_internal(person.tenant_id, array[token.user_id], '/chat', now(), false) told where told.address = token.fcm_token))
  then 1 else 0 end) as suena_como_antes;
select 1 / (case when not has_function_privilege('authenticated', 'public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public.staff_phones_internal(uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.team_people_v1()', 'execute') then 1 else 0 end) as los_mismos_permisos;
