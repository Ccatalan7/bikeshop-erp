-- Sólo lectura, después de 20261222234000.
select 1 / (case when
    has_function_privilege('authenticated', 'public.phone_handoff_say_v1(uuid, jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.phone_handoff_say_v1(uuid, jsonb)', 'execute')
    and not has_table_privilege('authenticated', 'public.phone_handoffs', 'update')
    and not exists (select from public.phone_handoffs h where h.said <> '{}'::jsonb and jsonb_typeof(h.said) <> 'object')
    and not exists (select from public.phone_handoffs h where public.phone_handoff_json_internal(h) -> 'said' is null)
  then 1 else 0 end) as el_telefono_puede_decir;
