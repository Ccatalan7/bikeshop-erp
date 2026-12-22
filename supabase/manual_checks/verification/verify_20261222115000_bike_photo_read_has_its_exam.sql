-- Cada consulta falla si su parte no quedó.
select 1 / (count(*) = 1)::integer as cambia_sola
  from public.claude_model_routes where route = 'bike_photo_read' and switching = 'auto' and exam = 'fixtures' and line = 'sonnet';
select 1 / (count(*) = 4 and bool_and(delicate) and bool_and(input ->> 'image' = case_key))::integer as cuatro_fotos
  from public.claude_exam_fixtures where route = 'bike_photo_read';
select 1 / (count(*) = 3)::integer as comprobantes_y_facturas_siguen_delicados
  from public.claude_exam_fixtures where delicate and route in ('transfer_receipt', 'task_read');
-- Lo que se espera se puede contestar, y un invento se nota.
select 1 / (public.claude_exam_fixture_right_internal(
              '{"clear":true,"facts":{"brand":"Specialized","model":"Carve","type":"mountain_hardtail","color":"Rojo, negro y blanco","brakes":"hydraulic_disc","fork":"Rock Shox","crankset":"SRAM"}}', sample.expected)
            and public.claude_exam_invented_internal('{"clear":true,"facts":{"brand":"Specialized","model":"Carve Comp","years":"2014"}}', sample.expected) = '{model,years}')::integer
  as nota_de_la_foto
  from public.claude_exam_fixtures sample where sample.route = 'bike_photo_read' and sample.case_key = 'catalogo';
select 1 / (position('fixture.delicate' in pg_get_functiondef('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure)) > 0
            and position('claude_exam_invented_internal' in pg_get_functiondef('public.finish_claude_exam_answer(uuid,text,jsonb,jsonb,jsonb,numeric,integer,text)'::regprocedure)) > 0
            and position('extra_month_usd' in pg_get_functiondef('public.claude_trial_verdict_internal(text,jsonb,jsonb)'::regprocedure)) > 0
            and position('claude_trial_extra_month_internal' in pg_get_functiondef('public.claude_trial_close_internal(uuid,text,timestamptz)'::regprocedure)) > 0)::integer
  as reglas_puestas;
select 1 / (not exists (select 1 from public.claude_model_routes route where route.rejected @> '[{"why":"cuesta_mas"}]'))::integer as sin_descartes_por_centavos;
select 1 / (not has_function_privilege('authenticated', 'public.claude_exam_invented_internal(jsonb,jsonb)', 'execute')
            and not has_function_privilege('anon', 'public.claude_exam_plain_internal(text)', 'execute')
            and not has_function_privilege('service_role', 'public.claude_trial_extra_month_internal(text,text,jsonb,jsonb,timestamptz)', 'execute')
            and not has_table_privilege('authenticated', 'public.claude_exam_fixtures', 'select'))::integer
  as sigue_cerrada;
