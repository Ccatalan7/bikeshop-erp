-- Cada llamada a Claude dice qué tarea la hizo, y el medidor del mes las cuenta todas.
--
-- El 2026-12-30 quedaba poco del tope del mes y no se podía saber quién estaba gastando: diez funciones anotaban su costo en
-- `ai_usage_events` sin decir la tarea. Al revisarlo apareció algo peor: lo que Claude gasta leyendo los chats de los proveedores
-- (`supplier_chat_reads`) no lo sumaba nadie, y el ERP decía que quedaba más de lo que quedaba.
--
--   - `private.ai_claude_calls`: cada gasto, con su momento, su fuente, su tarea, su modelo y su costo, de todas las tablas donde se anota.
--     De ahí salen el medidor (`private.ai_claude_spend`, los mismos tres números de siempre) y el gasto por tarea y por día.
--   - Una tabla nueva con costo de Claude se agrega ahí: `supabase/tests/every_claude_call_says_its_task.sql` falla si queda una afuera.
--   - `ai_usage_record_v1`, con que anota el traductor de la app, recibe la tarea. Sin ella anota igual.
--   - Lo ya gastado se atribuye sólo donde se sabe: cada llamada dejó su ruta en `claude_model_calls` en el mismo segundo.
--
-- La consulta lista: scripts/db/claude_spend.sql (`just db-claude`).
-- Contrato: docs/architecture/claude-en-la-operacion.md «Cuánto gasta y en qué».
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231340000_every_claude_call_says_its_task.sql

begin;

set local lock_timeout = '3s';

-- 1. Cada gasto, una vez. El costo que una tabla repite de otra se deja afuera: `today_claude_work` ya está en `ai_usage_events`, y
--    `assistant_runs`, `assistant_quota_buckets` y `claude_model_trials` son sumas de lo que está aquí.
create or replace function private.ai_claude_calls(p_tenant_id uuid, p_since timestamptz)
returns table(at timestamptz, source text, task text, model text, microusd bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select attempt.created_at, 'assistant', 'assistant', attempt.model, coalesce(attempt.estimated_cost_microusd, 0)
    from public.assistant_provider_attempts attempt
   where attempt.tenant_id = p_tenant_id and attempt.provider = 'anthropic' and attempt.created_at >= p_since
  union all
  select receipt.created_at, 'assistant', 'assistant_web_search', receipt.external_model, coalesce(receipt.external_cost_microusd, 0)
    from public.assistant_tool_receipts receipt
   where receipt.tenant_id = p_tenant_id and receipt.external_provider = 'anthropic' and receipt.created_at >= p_since
  union all
  -- Las pruebas de un modelo nuevo que no tienen su propia tabla.
  select answer.asked_at, 'assistant', 'model_exam', answer.model, round(answer.cost_usd * 1000000)::bigint
    from public.claude_exam_answers answer
   where answer.tenant_id = p_tenant_id and answer.asked_at >= p_since and answer.ref_id is null and answer.cost_usd is not null
  union all
  -- Claude en los chats: la revisión, las respuestas fuera de horario, lo que sigue abierto, sus pruebas y los chats de los proveedores.
  select review.dispatched_at, 'chats', 'chat_review', review.model, round(review.cost_usd * 1000000)::bigint
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id and review.dispatched_at >= p_since and review.cost_usd is not null
  union all
  select reply.created_at, 'chats', 'chat_after_hours', reply.model, round(reply.cost_usd * 1000000)::bigint
    from public.chat_after_hours_replies reply
   where reply.tenant_id = p_tenant_id and reply.created_at >= p_since and reply.cost_usd is not null
  union all
  select seen.dispatched_at, 'chats', 'open_checks', seen.model, round(seen.cost_usd * 1000000)::bigint
    from public.agent_open_checks seen
   where seen.tenant_id = p_tenant_id and seen.dispatched_at >= p_since and seen.cost_usd is not null
  union all
  select run.dispatched_at, 'chats', 'chat_review_cases', run.model, round(run.cost_usd * 1000000)::bigint
    from public.chat_review_case_runs run
   where run.tenant_id = p_tenant_id and run.dispatched_at >= p_since and run.cost_usd is not null
  union all
  select read.created_at, 'chats', 'supplier_chat_read', read.model, round(read.cost_usd * 1000000)::bigint
    from public.supplier_chat_reads read
   where read.tenant_id = p_tenant_id and read.created_at >= p_since and read.cost_usd is not null
  union all
  select event.created_at, 'erp_tasks', event.task, event.model, event.cost_microusd
    from public.ai_usage_events event
   where event.tenant_id = p_tenant_id and event.created_at >= p_since
$$;
comment on function private.ai_claude_calls(uuid, timestamptz) is
  'Cada gasto de un taller en Claude desde un momento, con su fuente y su tarea. De aquí salen el medidor del mes y el gasto por tarea y por día.';

create or replace function private.ai_claude_spend(p_tenant_id uuid, p_since timestamptz)
returns table(assistant bigint, chats bigint, erp_tasks bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select coalesce(sum(call.microusd) filter (where call.source = 'assistant'), 0)::bigint,
         coalesce(sum(call.microusd) filter (where call.source = 'chats'), 0)::bigint,
         coalesce(sum(call.microusd) filter (where call.source = 'erp_tasks'), 0)::bigint
    from private.ai_claude_calls(p_tenant_id, p_since) call
$$;

-- 2. Por tarea y por día del taller. Sin fecha, desde que partió el mes de la Consola.
create or replace function public.ai_claude_spend_by_day_internal(p_tenant_id uuid, p_since timestamptz default null)
returns table(day date, task text, calls integer, microusd bigint)
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  select (call.at at time zone zone.name)::date, coalesce(call.task, 'sin_decir'), count(*)::integer, sum(call.microusd)::bigint
    from (select public.workshop_time_zone_internal(p_tenant_id) as name) zone
   cross join lateral private.ai_claude_calls(p_tenant_id,
           coalesce(p_since, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC')) call
   group by 1, 2
$$;
comment on function public.ai_claude_spend_by_day_internal(uuid, timestamptz) is
  'Lo que gastó cada tarea en Claude, por día del taller. `sin_decir`: lo anotado antes de que las funciones dijeran su tarea.';

-- 3. El traductor dice qué parte de la app preguntó.
drop function if exists public.ai_usage_record_v1(uuid, text, text, integer, integer, integer, integer, integer, bigint);
create or replace function public.ai_usage_record_v1(
  p_user_id uuid,
  p_source text,
  p_model text,
  p_input_tokens integer,
  p_cache_read_tokens integer,
  p_cache_write_5m_tokens integer,
  p_cache_write_1h_tokens integer,
  p_output_tokens integer,
  p_cost_microusd bigint,
  p_task text default null
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
as $$
declare
  v_tenant_id uuid;
begin
  -- El mismo taller que daría user_tenant_id() a esa persona.
  select case when count(*) = 1 then (array_agg(profile.tenant_id))[1] end
    into v_tenant_id
    from public.user_profiles profile
    join public.tenants tenant
      on tenant.id = profile.tenant_id
     and tenant.is_active is true
   where profile.user_id = p_user_id
     and profile.is_active is true;
  if v_tenant_id is null then
    return false;
  end if;
  insert into public.ai_usage_events (
    tenant_id, actor_user_id, source, task, model, input_tokens, cache_read_tokens,
    cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd
  ) values (
    -- Una tarea mal escrita no bota el gasto: se anota sin ella.
    v_tenant_id, p_user_id, p_source, case when p_task ~ '^[a-z][a-z0-9_]{2,40}$' then p_task end, p_model, p_input_tokens, p_cache_read_tokens,
    p_cache_write_5m_tokens, p_cache_write_1h_tokens, p_output_tokens, p_cost_microusd
  );
  return true;
end;
$$;

-- 4. Lo de antes, donde se sabe. Dos funciones comparten la ruta `bike_photo_read` y dos `transfer_receipt`: ahí queda el nombre de la ruta.
update public.ai_usage_events event
   set task = known.task
  from (
    select spent.id,
           case noted.route
             when 'product_sheet_read' then
               case when spent.created_at < '2026-12-28 00:00:00-03'
                      or exists (select 1 from public.product_sheet_reads sheet
                                  where sheet.read_at between spent.created_at - interval '5 seconds' and spent.created_at + interval '1 minute') then 'product_sheet_read'
                    when exists (select 1 from public.aliexpress_item_names item
                                  where item.read_at between spent.created_at - interval '5 seconds' and spent.created_at + interval '1 minute') then 'aliexpress_names'
                    else 'aliexpress_search' end
             when 'task_text' then case when spent.actor_user_id is null then 'aliexpress_coupons' else 'app_other' end
             when 'transfer_receipt' then 'transfer_receipt_read'
             else noted.route end as task
      from public.ai_usage_events spent
     cross join lateral (
       select min(call.route) as route
         from public.claude_model_calls call
        where call.model = spent.model and call.at between spent.created_at - interval '2 seconds' and spent.created_at + interval '4 seconds'
       having count(distinct call.route) = 1) noted
     where spent.task is null) known
 where event.id = known.id;

revoke all on function private.ai_claude_calls(uuid, timestamptz), private.ai_claude_spend(uuid, timestamptz),
  public.ai_claude_spend_by_day_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.ai_usage_record_v1(uuid, text, text, integer, integer, integer, integer, integer, bigint, text)
  from public, anon, authenticated, service_role;
grant execute on function public.ai_usage_record_v1(uuid, text, text, integer, integer, integer, integer, integer, bigint, text) to service_role;

commit;
