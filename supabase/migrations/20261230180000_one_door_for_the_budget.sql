-- Una sola cuenta para «¿puedo comprar esto?».
--
-- La puerta de Claude ya usa `assistant_available_funds_v2` (20261230170000). Se van la v1 y su regla, que
-- juzgaba una compra con el saldo proyectado: dejarlas sería tener dos respuestas a la misma pregunta.
-- Se aplica después de desplegar `ai-agent-gateway` y `claude-model-watch`.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261230180000_one_door_for_the_budget.sql

begin;

set local lock_timeout = '3s';

drop function public.assistant_available_funds_v1(numeric);
drop function public.cash_ahead_spend_internal(jsonb, numeric);

commit;
