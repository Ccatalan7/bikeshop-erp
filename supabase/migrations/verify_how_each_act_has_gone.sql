-- Comprobación de 20261231123000: cada línea se divide por cero si no se cumple.
select 1 / (select case when bool_and(jsonb_array_length(public.claude_acts_json_internal(t.id)) = 6) then 1 else 0 end from public.tenants t) as seis_tipos;
select 1 / (case when pg_get_functiondef('public.claude_acts_json_internal(uuid)'::regprocedure) ~ '''recent''' then 1 else 0 end) as como_le_ha_ido;
select 1 / (case when pg_get_functiondef('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure) ~ 'terminar\|empezar\|entregado' then 1 else 0 end) as un_paso_es_delicado;
select 1 / (case when not has_function_privilege('authenticated', 'public.claude_acts_json_internal(uuid)', 'execute')
                  and not has_function_privilege('anon', 'public.claude_acts_json_internal(uuid)', 'execute') then 1 else 0 end) as por_dentro;
