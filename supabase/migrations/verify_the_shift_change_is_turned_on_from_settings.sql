select 1/(case when public.shift_session_on_internal('5443b130-cc28-45af-a420-cd500b288890')
                  = exists (select from public.company_settings s where s.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                               and s.key = 'shift_session_mode' and lower(btrim(s.value)) = 'on')
               then 1 else 0 end) as sin_encabezado_sigue_igual;
select 1/(case when not has_function_privilege('authenticated', 'public.shift_session_started_internal(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.shift_session_started_internal(uuid)', 'execute')
                and not has_function_privilege('service_role', 'public.shift_session_started_internal(uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.shift_session_on_internal(uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.shift_session_for_internal(uuid, uuid)', 'execute')
                and not has_function_privilege('service_role', 'public.shift_session_for_internal(uuid, uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.shop_sign_in_claim_v1(uuid, text, uuid, text)', 'execute')
                and not has_function_privilege('anon', 'public.shop_sign_in_claim_v1(uuid, text, uuid, text)', 'execute')
                and not has_function_privilege('authenticated', 'public.shop_sign_in_answer_v1(uuid, uuid, integer, uuid, bigint, jsonb, boolean)', 'execute')
                and has_function_privilege('service_role', 'public.shop_sign_in_claim_v1(uuid, text, uuid, text)', 'execute')
                and not has_function_privilege('authenticated', 'public.shop_sign_in_ring_internal(uuid, uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.shop_account_notice_internal(uuid, uuid, text, text, text)', 'execute')
               then 1 else 0 end) as nadie_las_llama_de_afuera;
select 1/(case when (select bool_and(pg_get_functiondef(f::regprocedure) like '%shift_session_for_internal%')
                       from unnest(array['public.shop_sign_in_ring_internal(uuid, uuid)', 'public.shop_account_notice_internal(uuid, uuid, text, text, text)',
                                         'public.shop_sign_in_claim_v1(uuid, text, uuid, text)',
                                         'public.shop_sign_in_answer_v1(uuid, uuid, integer, uuid, bigint, jsonb, boolean)']) f)
               then 1 else 0 end) as probando_no_suena;
select 1/(case when has_function_privilege('authenticated', 'public.shift_session_set_mode_v1(text)', 'execute')
                and not has_function_privilege('anon', 'public.shift_session_set_mode_v1(text)', 'execute')
                and not has_function_privilege('service_role', 'public.shift_session_set_mode_v1(text)', 'execute')
                and has_function_privilege('authenticated', 'public.shop_computers_v1()', 'execute')
                and not has_function_privilege('anon', 'public.shop_computers_v1()', 'execute')
               then 1 else 0 end) as se_enciende_con_sesion;
