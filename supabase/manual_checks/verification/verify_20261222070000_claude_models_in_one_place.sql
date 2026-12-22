-- El modelo de cada función, en un solo lugar: relectura después de aplicar
-- 20261222070000. Sólo lecturas. Cada fila que no cumple divide por cero.

-- Las trece funciones, cada una con un modelo de su familia y su primer cambio anotado.
select 1/(case when (select count(*) from public.claude_model_routes) = 13
                and not exists (select 1 from public.claude_model_routes route
                                 where route.model !~ ('^claude-' || route.line || '-')
                                    or not exists (select 1 from public.claude_model_changes change where change.route = route.route))
               then 1 else 0 end) as routes_have_their_model;

-- El mapa que leen las funciones dice lo mismo que la tabla.
select 1/(case when (select count(*) from public.claude_model_routes route
                      where public.claude_models_v1() -> 'models' ->> route.route = route.model) = 13
                and public.claude_models_v1() ->> 'version' = '1'
               then 1 else 0 end) as the_map_matches;

-- Con el taller que rinde la prueba, su dirección y sus ejemplos inventados.
select 1/(case when exists (select 1 from public.claude_model_watch watch
                             where watch.singleton and watch.exam_tenant_id is not null
                               and public.claude_exam_owner_internal(watch.exam_tenant_id) is not null
                               and watch.endpoint like 'https://%/functions/v1/claude-model-watch')
                and not exists (select 1 from public.claude_model_routes route
                                 where route.exam = 'fixtures'
                                   and not exists (select 1 from public.claude_exam_fixtures fixture where fixture.route = route.route))
               then 1 else 0 end) as the_watch_is_ready;

-- Nadie lee ni escribe las tablas por la API.
select 1/(case when not exists (
                 select 1 from pg_class relation
                   cross join (values ('anon'), ('authenticated'), ('service_role')) role (name)
                  where relation.relnamespace = 'public'::regnamespace and relation.relkind = 'r'
                    and relation.relname in ('claude_model_routes', 'claude_model_prices', 'claude_model_watch', 'claude_model_trials',
                                             'claude_model_changes', 'claude_exam_answers', 'claude_exam_fixtures', 'claude_model_calls')
                    and (not relation.relrowsecurity
                         or has_table_privilege(role.name, relation.oid, 'select, insert, update, delete')))
               then 1 else 0 end) as tables_are_closed;

-- La app sólo puede pedir el mapa y las novedades; lo demás es de las funciones o de la base.
select 1/(case when not exists (
                 select 1 from pg_proc routine
                  where routine.pronamespace = 'public'::regnamespace
                    and routine.proname ~ '^(claude_|redeem_claude_|finish_claude_)'
                    and (has_function_privilege('anon', routine.oid, 'execute')
                         or (has_function_privilege('authenticated', routine.oid, 'execute')
                             and routine.proname not in ('claude_models_v1', 'claude_model_notices_v1'))
                         or (has_function_privilege('service_role', routine.oid, 'execute')
                             and routine.proname not in ('claude_models_v1', 'claude_call_noted_v1', 'redeem_claude_catalog', 'finish_claude_catalog',
                                                         'redeem_claude_exam_answer', 'finish_claude_exam_answer',
                                                         'claude_exam_reader_internal', 'claude_exam_call_v1'))))
               then 1 else 0 end) as functions_are_closed;

-- La lectura de la prueba corre con los permisos de quien pregunta.
select 1/(case when (select not routine.prosecdef from pg_proc routine
                      where routine.oid = 'public.claude_exam_call_v1(uuid,text,text,jsonb)'::regprocedure)
               then 1 else 0 end) as the_exam_call_is_not_a_definer;

-- El reloj compartido lo conoce y no hay un cron nuevo.
select 1/(case when position('claude_models' in pg_get_functiondef('public.work_workers_internal()'::regprocedure)) > 0
                and position('claude_models_next_due_internal' in pg_get_functiondef('public.work_next_due_internal(text,timestamptz)'::regprocedure)) > 0
                and position('claude_models_run_internal' in pg_get_functiondef('public.work_run_internal(text)'::regprocedure)) > 0
                and not exists (select 1 from cron.job job where job.command ~ 'claude_model')
               then 1 else 0 end) as the_clock_knows_it;

-- Un ensayo fuera de horario tiene una sola forma, y los dos boletos dicen el modelo de la prueba.
select 1/(case when (select count(*) from pg_proc routine
                      where routine.pronamespace = 'public'::regnamespace and routine.proname = 'chat_after_hours_replay_v1') = 1
                and position('asked_model' in pg_get_functiondef('public.redeem_chat_after_hours(uuid,text)'::regprocedure)) > 0
                and position('asked_model' in pg_get_functiondef('public.redeem_chat_review_case_internal(uuid,text)'::regprocedure)) > 0
               then 1 else 0 end) as tickets_carry_the_model;

-- El medidor cuenta las pruebas y la copia del taller las deja fuera.
select 1/(case when position('claude_exam_answers' in pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure)) > 0
                and position('claude_exam_answers' in pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure)) > 0
               then 1 else 0 end) as money_and_backup_know_it;
