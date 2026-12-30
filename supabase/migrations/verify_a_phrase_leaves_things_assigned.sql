-- 20261231230000: la ruta está, con su modelo, su inicio anotado y sus ejemplos.
select 1/(case when exists (select from public.claude_model_routes
  where route = 'today_say' and model like 'claude-haiku-%' and switching = 'auto') then 1 else 0 end) as la_ruta;
select 1/(case when exists (select from public.claude_model_changes
  where route = 'today_say' and kind = 'start') then 1 else 0 end) as desde_cuando_rige;
select 1/(case when (select count(*) from public.claude_exam_fixtures where route = 'today_say') = 5 then 1 else 0 end) as sus_ejemplos;
select 1/(case when public.claude_models_v1() -> 'models' ->> 'today_say' is not null then 1 else 0 end) as la_entrega;
