-- Lo que gasta el taller en Claude, aparte de nuestras pruebas.
--
-- Si el tope del mes alcanza lo dice el gasto del taller. El gasto por tarea (20261231340000) venía mezclado con lo nuestro:
-- los exámenes de un modelo, las respuestas fuera de horario repetidas sobre chats viejos y lo que se le pregunta al
-- asistente desde la app de prueba. Un día de pruebas parecía un día caro del taller (2026-12-29).
--
--   - `private.ai_claude_calls` dice de cada gasto si fue nuestro (`ours`). El medidor del mes no cambia: suma todo, porque todo
--     se cobra.
--   - Una persona pide desde su cuenta, que tiene su ficha de trabajador. La cuenta general del taller no la tiene, y es la que
--     usa la app de prueba: lo que se pide desde ella es nuestro. Lo que parte solo no lo pide nadie y es del taller.
--   - `public.ai_claude_spend_by_day_internal` lo entrega separado, por tarea y por día.
--   - Las funciones anotan ahora quién pidió cada llamada (`ai_usage_events.actor_user_id`). Lo de antes se completa donde se sabe.
--
-- La consulta lista: scripts/db/claude_spend.sql (`just db-claude`).
-- Contrato: docs/architecture/claude-en-la-operacion.md «Cuánto gasta y en qué». Prueba: supabase/tests/every_claude_call_says_its_task.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231341000_what_is_ours_is_told_apart.sql

begin;

set local lock_timeout = '3s';

-- 1. Cada gasto, una vez, y de quién es. Lo que una tabla repite de otra se deja afuera, como antes: `today_claude_work` ya está en
--    `ai_usage_events`, y `assistant_runs`, `assistant_quota_buckets` y `claude_model_trials` son sumas de lo que está aquí.
drop function if exists private.ai_claude_calls(uuid, timestamptz);
create function private.ai_claude_calls(p_tenant_id uuid, p_since timestamptz)
returns table(at timestamptz, source text, task text, model text, microusd bigint, ours boolean)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with general as (
    select profile.user_id from public.user_profiles profile
     where profile.tenant_id = p_tenant_id and profile.employee_id is null
  )
  select attempt.created_at, 'assistant', 'assistant', attempt.model, coalesce(attempt.estimated_cost_microusd, 0),
         exists (select from general where general.user_id = attempt.actor_user_id)
    from public.assistant_provider_attempts attempt
   where attempt.tenant_id = p_tenant_id and attempt.provider = 'anthropic' and attempt.created_at >= p_since
  union all
  select receipt.created_at, 'assistant', 'assistant_web_search', receipt.external_model, coalesce(receipt.external_cost_microusd, 0),
         exists (select from general where general.user_id = receipt.actor_user_id)
    from public.assistant_tool_receipts receipt
   where receipt.tenant_id = p_tenant_id and receipt.external_provider = 'anthropic' and receipt.created_at >= p_since
  union all
  -- Las pruebas de un modelo nuevo que no tienen su propia tabla.
  select answer.asked_at, 'assistant', 'model_exam', answer.model, round(answer.cost_usd * 1000000)::bigint, true
    from public.claude_exam_answers answer
   where answer.tenant_id = p_tenant_id and answer.asked_at >= p_since and answer.ref_id is null and answer.cost_usd is not null
  union all
  -- Claude en los chats: la revisión, las respuestas fuera de horario, lo que sigue abierto, sus pruebas y los chats de los proveedores.
  select review.dispatched_at, 'chats', 'chat_review', review.model, round(review.cost_usd * 1000000)::bigint, false
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id and review.dispatched_at >= p_since and review.cost_usd is not null
  union all
  -- `replay` es un chat viejo contestado otra vez para probar, salvo el borrador que alguien pidió (`for_team`): ése es de quien lo pidió.
  select reply.created_at, 'chats', 'chat_after_hours', reply.model, round(reply.cost_usd * 1000000)::bigint,
         case when reply.for_team then exists (select from general where general.user_id = reply.asked_by) else reply.replay end
    from public.chat_after_hours_replies reply
   where reply.tenant_id = p_tenant_id and reply.created_at >= p_since and reply.cost_usd is not null
  union all
  select seen.dispatched_at, 'chats', 'open_checks', seen.model, round(seen.cost_usd * 1000000)::bigint, false
    from public.agent_open_checks seen
   where seen.tenant_id = p_tenant_id and seen.dispatched_at >= p_since and seen.cost_usd is not null
  union all
  select run.dispatched_at, 'chats', 'chat_review_cases', run.model, round(run.cost_usd * 1000000)::bigint, true
    from public.chat_review_case_runs run
   where run.tenant_id = p_tenant_id and run.dispatched_at >= p_since and run.cost_usd is not null
  union all
  select read.created_at, 'chats', 'supplier_chat_read', read.model, round(read.cost_usd * 1000000)::bigint, false
    from public.supplier_chat_reads read
   where read.tenant_id = p_tenant_id and read.created_at >= p_since and read.cost_usd is not null
  union all
  select event.created_at, 'erp_tasks', event.task, event.model, event.cost_microusd,
         exists (select from general where general.user_id = event.actor_user_id)
    from public.ai_usage_events event
   where event.tenant_id = p_tenant_id and event.created_at >= p_since
$$;
comment on function private.ai_claude_calls(uuid, timestamptz) is
  'Cada gasto de un taller en Claude desde un momento, con su fuente, su tarea y si fue una prueba nuestra. De aquí salen el medidor del mes y el gasto por tarea y por día.';

-- 2. Por tarea y por día del taller, lo suyo y lo nuestro. Sin fecha, desde que partió el mes de la Consola.
drop function if exists public.ai_claude_spend_by_day_internal(uuid, timestamptz);
create function public.ai_claude_spend_by_day_internal(p_tenant_id uuid, p_since timestamptz default null)
returns table(day date, task text, ours boolean, calls integer, microusd bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select (call.at at time zone zone.name)::date, coalesce(call.task, 'sin_decir'), call.ours, count(*)::integer, sum(call.microusd)::bigint
    from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
   cross join lateral private.ai_claude_calls(p_tenant_id,
           coalesce(p_since, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC')) call
   group by 1, 2, 3
$$;
comment on function public.ai_claude_spend_by_day_internal(uuid, timestamptz) is
  'Lo que gastó cada tarea en Claude, por día del taller. `ours`: una prueba nuestra. `sin_decir`: lo anotado antes de que las funciones dijeran su tarea.';

-- 3. Quién pidió lo de antes, donde no hay duda. Un presupuesto que dejó preparado «Hoy»: mismo momento y mismo costo en las dos
--    tablas (la suya lo guarda con cuatro decimales). Una lectura de fotos: si las fotos de esa hora y media las sacó una sola persona.
update public.ai_usage_events event
   set actor_user_id = work.asked_by
  from public.today_claude_work work
 where event.task = 'today_prepare' and event.actor_user_id is null and work.tenant_id = event.tenant_id
   and round(work.cost_usd, 4) = round(event.cost_microusd / 1000000.0, 4)
   and work.finished_at between event.created_at - interval '5 seconds' and event.created_at + interval '1 minute';

update public.ai_usage_events event
   set actor_user_id = known.person
  from (
    select spent.id, min(photos.created_by::text)::uuid as person
      from public.ai_usage_events spent
      join public.bike_photo_sets photos on photos.tenant_id = spent.tenant_id
       and photos.created_at between spent.created_at - interval '90 minutes' and spent.created_at
     where spent.task = 'bike_photo_read' and spent.actor_user_id is null
     group by spent.id
    having count(distinct photos.created_by) = 1) known
 where event.id = known.id;

revoke all on function private.ai_claude_calls(uuid, timestamptz), public.ai_claude_spend_by_day_internal(uuid, timestamptz)
  from public, anon, authenticated, service_role;

commit;
