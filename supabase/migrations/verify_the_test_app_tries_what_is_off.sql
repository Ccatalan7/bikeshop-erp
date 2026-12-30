select 1/(case when public.today_handoff_mode_internal('5443b130-cc28-45af-a420-cd500b288890')
                  = (select case when count(*) > 0 then 'on' else 'off' end from public.company_settings s
                      where s.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and s.key = 'today_handoff_mode' and lower(btrim(s.value)) = 'on')
                and not public.trying_new_things_internal('5443b130-cc28-45af-a420-cd500b288890')
               then 1 else 0 end) as sin_encabezado_sigue_igual;
select 1/(case when not has_function_privilege('authenticated', 'public.trying_new_things_internal(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.trying_new_things_internal(uuid)', 'execute')
               then 1 else 0 end) as nadie_la_llama_de_afuera;
