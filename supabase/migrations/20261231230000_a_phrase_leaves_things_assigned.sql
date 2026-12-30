-- Una frase dicha en «Hoy» queda como cosas con persona y día.
--
-- El dueño, 2026-12-29: «¿qué pasó con poder asignarlos como tareas a otros usuarios…?». Pasar una cosa es un toque
-- (20261231080000), pero repartir la mañana son diez. La función `today-say` ordena lo que se dijo de corrido y la app lo
-- muestra antes de guardarlo con los comandos de siempre: `agent_today_assign_v1` para lo que ya está en la lista y
-- `smart_task_create_v1` para lo nuevo. Aquí va sólo su ruta de Claude, con sus ejemplos inventados: no guarda nada propio.
--
-- Contrato: docs/architecture/repartir-y-traspaso.md, «Decirlo». Prueba: supabase/functions/_shared/today_say_test.ts.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231230000_a_phrase_leaves_things_assigned.sql

begin;

set local lock_timeout = '3s';

insert into public.claude_model_routes (route, label, line, model, switching, exam) values
  ('today_say', 'Repartir hablando', 'haiku', 'claude-haiku-5-5', 'auto', 'fixtures')
on conflict (route) do nothing;

insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'today_say'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

insert into public.claude_exam_fixtures (route, case_key, input, expected) values
  ('today_say', 'dos_cosas', '{"hoy":"2026-12-16","frase":"que beto llame mañana a elena por el presupuesto y que ana pida lo del proveedor uno"}',
   '{"contains":{"count":2,"rows":"job:1:job_quote,stock:3:stock_buy","people":"Beto Rojas,Ana Soto"}}'),
  ('today_say', 'nueva', '{"hoy":"2026-12-16","frase":"beto tiene que comprar bolsas el viernes"}',
   '{"contains":{"count":1,"rows":"nueva","people":"Beto Rojas","days":"2026-12-18"}}'),
  ('today_say', 'yo', '{"hoy":"2026-12-16","frase":"yo termino la giant hoy"}',
   '{"contains":{"count":1,"rows":"job:2:job_workshop","people":"Ana Soto","days":"2026-12-16"}}'),
  ('today_say', 'nadie', '{"hoy":"2026-12-16","frase":"hay que barrer la vereda"}',
   '{"contains":{"count":1,"rows":"nueva","people":"nadie"}}'),
  ('today_say', 'pregunta', '{"hoy":"2026-12-16","frase":"cuánto vendimos ayer"}',
   '{"contains":{"question":true,"count":0}}')
on conflict (route, case_key) do nothing;

commit;
