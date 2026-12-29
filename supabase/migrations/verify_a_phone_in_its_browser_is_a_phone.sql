-- Sólo lectura, después de 20261230200000.
select
  1 / (case when (select count(*) from information_schema.columns c where c.table_schema = 'public'
      and (c.table_name, c.column_name) in (('phone_links', 'in_browser'), ('web_push_devices', 'phone_name'))) = 2 then 1 else 0 end) as columnas,
  1 / (case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('phone_link_accept_v1', 'save_web_push_device_v1')) = 2
    and has_function_privilege('authenticated', 'public.phone_link_accept_v1(uuid, uuid, text, boolean, boolean)', 'execute')
    and has_function_privilege('authenticated', 'public.save_web_push_device_v1(text, text, text, text, uuid, text)', 'execute')
    and not has_function_privilege('anon', 'public.phone_link_accept_v1(uuid, uuid, text, boolean, boolean)', 'execute')
    and not has_function_privilege('anon', 'public.save_web_push_device_v1(text, text, text, text, uuid, text)', 'execute')
    then 1 else 0 end) as una_de_cada_una,
  1 / (case when not has_function_privilege('authenticated', 'public.staff_phones_internal(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.phone_link_today_internal(public.phone_links)', 'execute')
    and not has_function_privilege('service_role', 'public.staff_phones_internal(uuid)', 'execute')
    then 1 else 0 end) as las_de_adentro_no_salen,
  -- Los que ya se vinculaban con la app siguen igual.
  1 / (case when not exists (select from public.phone_links l cross join lateral public.phone_link_today_internal(l) today
      where l.linked_at is not null and l.ended_at is null and not l.in_browser
        and (today.person is distinct from public.phone_link_person_internal(l.tenant_id, l.phone_key)
             or today.rings is distinct from (today.person is not null)))
    then 1 else 0 end) as los_de_la_app_igual,
  1 / (case when (select count(*) from public.staff_phones_internal(t.id)) =
      (select count(*) from public.user_fcm_tokens k join public.user_profiles p on p.user_id = k.user_id and p.tenant_id = t.id and p.is_active
        where k.device_type in ('android', 'ios') and nullif(btrim(k.device_name), '') is not null
          and k.updated_at > clock_timestamp() - interval '45 days')
      + (select count(*) from public.web_push_devices d where d.tenant_id = t.id and d.phone_name is not null)
    then 1 else 0 end) as los_telefonos_de_siempre
from (select '5443b130-cc28-45af-a420-cd500b288890'::uuid as id) t;
