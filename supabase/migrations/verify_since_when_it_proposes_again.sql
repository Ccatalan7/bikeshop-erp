-- Comprobación de 20261231125000: se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.claude_acts_json_internal(uuid)'::regprocedure) ~ '''rested_at'', rested\.at'
             then 1 else 0 end) as dice_desde_cuando;
select 1 / (case when not has_function_privilege('authenticated', 'public.claude_acts_json_internal(uuid)', 'execute')
                  and not has_function_privilege('anon', 'public.claude_acts_json_internal(uuid)', 'execute') then 1 else 0 end) as por_dentro;
