-- La función publicada con esta ruta la necesita: antes de volver atrás se despliega la anterior.
begin;
delete from public.claude_model_changes where route = 'purchase_plan';
delete from public.claude_model_routes where route = 'purchase_plan';
commit;
