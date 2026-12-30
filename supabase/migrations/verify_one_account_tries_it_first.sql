-- 20261231231000: nadie la llama de afuera, y sin cuenta ni encabezado sigue apagado.
select 1/(case when not has_function_privilege('authenticated', 'public.trying_new_things_internal(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.trying_new_things_internal(uuid)', 'execute')
               then 1 else 0 end) as nadie_la_llama_de_afuera;
select 1/(case when pg_get_functiondef('public.trying_new_things_internal(uuid)'::regprocedure) like '%new_things_for%'
                and not public.trying_new_things_internal('5443b130-cc28-45af-a420-cd500b288890')
               then 1 else 0 end) as sin_cuenta_sigue_apagado;
