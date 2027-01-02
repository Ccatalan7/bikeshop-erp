-- El comprador de AliExpress tenía el modelo escrito en la función y anotaba sus fallas en la ruta de las fichas: un
-- modelo nuevo no le llegaba, y una falla suya hacía volver atrás la lectura de fichas. Ahora tiene su ruta.
-- Contrato: docs/architecture/claude-en-la-operacion.md, «El modelo de cada función».
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270102135000_the_buyer_has_its_model.sql

begin;

set local lock_timeout = '3s';

insert into public.claude_model_routes (route, label, line, model, switching) values
  ('purchase_plan', 'Comprador de AliExpress', 'opus', 'claude-opus-5-6', 'notice')
on conflict (route) do nothing;

insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'función nueva', route.changed_at
  from public.claude_model_routes route
 where route.route = 'purchase_plan'
   and not exists (select from public.claude_model_changes change where change.route = route.route);

commit;
