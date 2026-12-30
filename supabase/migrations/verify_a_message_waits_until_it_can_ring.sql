-- Sólo lectura, después de 20261231044000.
select
  1 / (case when has_function_privilege('service_role', 'public.team_message_devices_v1(uuid, uuid[])', 'execute')
    and has_function_privilege('service_role', 'public.team_message_rang_v1(uuid[], uuid[], uuid[])', 'execute')
    and has_function_privilege('service_role', 'public.notice_devices_v1(uuid, uuid[], text)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_message_devices_v1(uuid, uuid[])', 'execute')
    and not has_function_privilege('authenticated', 'public.team_message_rang_v1(uuid[], uuid[], uuid[])', 'execute')
    and not has_function_privilege('authenticated', 'public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)', 'execute')
    and not has_function_privilege('service_role', 'public.team_message_run_internal(timestamptz)', 'execute')
    then 1 else 0 end) as para_quien,
  1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.team_message_notices'::regclass)
    and not has_table_privilege('authenticated', 'public.team_message_notices', 'select') then 1 else 0 end) as la_tabla_cerrada,
  1 / (case when 'team_messages' = any (public.work_workers_internal())
    and position('team_message_run_internal' in pg_get_functiondef('public.work_run_internal(text)'::regprocedure)) > 0
    and position('team_message_next_due_internal' in pg_get_functiondef('public.work_next_due_internal(text, timestamptz)'::regprocedure)) > 0
    then 1 else 0 end) as en_la_pasada,
  1 / (case when (select count(*) from pg_trigger t where t.tgname in ('trg_messages_team_notices', 'work_wake_team_messages') and t.tgenabled = 'O') = 4
    then 1 else 0 end) as los_cuatro_disparadores,
  1 / (case when position('team_message_notices notice set seen_at' in pg_get_functiondef('public.mark_conversation_read(uuid, uuid)'::regprocedure)) > 0
    then 1 else 0 end) as se_anota_cuando_lo_vio,
  -- Los avisos de siempre suenan en los mismos aparatos.
  1 / (case when not exists (
      select from public.notice_devices_v1(t.id, people.ids, null) now_rings
        full join public.notice_devices_internal(t.id, people.ids, null, statement_timestamp(), false) same using (user_id, address)
       where now_rings.kind is null or same.kind is null or now_rings.rings_until is distinct from same.rings_until)
    then 1 else 0 end) as los_de_siempre_igual
from (select '5443b130-cc28-45af-a420-cd500b288890'::uuid as id) t
cross join lateral (select array_agg(p.user_id) as ids from public.user_profiles p where p.tenant_id = t.id) people;
