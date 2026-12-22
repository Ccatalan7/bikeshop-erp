-- Cada consulta falla si su parte no quedó.
select 1 / (position('la ultima vez y cuantos fueron?' in pg_get_functiondef('public.claude_exam_assistant_cases_internal(uuid,text,timestamptz)'::regprocedure)) > 0)::integer
  as pregunta_cuantos;
select 1 / (position('sum(line.quantity) as units' in pg_get_functiondef('public.claude_exam_truth_internal(uuid,text,jsonb,timestamptz)'::regprocedure)) > 0)::integer
  as sabe_cuantos;
-- La última compra de un producto cualquiera, con su cantidad.
select 1 / (count(*) = count(*) filter (where jsonb_array_length(truth.expected -> 'any_text') > 0 and (truth.expected #>> '{any_number,0}')::numeric > 0))::integer
  as responde_con_datos_reales
  from public.claude_model_watch watch
  cross join lateral public.claude_exam_assistant_cases_internal(watch.exam_tenant_id, 'relectura') asked
  cross join lateral (select public.claude_exam_truth_internal(watch.exam_tenant_id, asked.case_key, asked.args) as expected) truth
 where asked.case_key = 'proveedor';
select 1 / (not has_function_privilege('authenticated', 'public.claude_exam_truth_internal(uuid,text,jsonb,timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.claude_exam_assistant_cases_internal(uuid,text,timestamptz)', 'execute'))::integer
  as sigue_cerrada;
