-- Comprobación de 20261231830000: cada línea se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.change_row_internal(uuid,text,jsonb,jsonb,boolean)'::regprocedure)
                      ~ 'in \(''finish'', ''deliver''\) then p_event->>''event_id''' then 1 else 0 end) as ofrece_deshacer;
select 1 / (case when not has_function_privilege('authenticated', 'public.change_row_internal(uuid,text,jsonb,jsonb,boolean)', 'execute')
                  and not has_function_privilege('anon', 'public.change_row_internal(uuid,text,jsonb,jsonb,boolean)', 'execute') then 1 else 0 end) as por_dentro;
