select 1 / (case when exists (select from public.claude_model_routes where route = 'purchase_plan' and line = 'opus' and switching = 'notice') then 1 else 0 end) as tiene_su_modelo;
select 1 / (case when public.claude_models_v1() #>> '{models,purchase_plan}' like 'claude-opus-%' then 1 else 0 end) as la_funcion_lo_recibe;
select 1 / (case when exists (select from public.claude_model_changes where route = 'purchase_plan') then 1 else 0 end) as tiene_historia;
