-- Cada consulta falla si su parte no quedó.
select 1 / (position('used.leaving or not past.failed' in pg_get_functiondef('public.claude_model_candidates_internal()'::regprocedure)) > 0)::integer
  as el_descartado_vale_si_el_suyo_se_va;
-- Una fila por función con examen propio, con el modelo que usa hoy.
select 1 / ((select count(*) from public.claude_model_candidates_internal())
            = (select count(*) from public.claude_model_routes route where route.follows is null))::integer as una_fila_por_funcion;
-- Nadie propone el que ya se usa.
select 1 / (not exists (select 1 from public.claude_model_candidates_internal() found where found.candidate = found.model))::integer as nunca_el_mismo;
select 1 / (not has_function_privilege('authenticated', 'public.claude_model_candidates_internal()', 'execute')
            and not has_function_privilege('anon', 'public.claude_model_candidates_internal()', 'execute'))::integer as sigue_cerrada;
