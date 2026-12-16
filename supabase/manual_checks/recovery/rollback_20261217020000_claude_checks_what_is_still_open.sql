-- Vuelta atrás de 20261217020000: los pendientes dejan de volver a mirarse. Lo que
-- ya se cerró queda cerrado; para volver a abrirlo, antes de esto:
--   select seen.title, seen.proof, seen.item_kind, seen.item_id from public.agent_open_verdicts seen
--    where seen.applied_at is not null and seen.reopened_at is null;
-- Más suave y sin borrar nada: company_settings.agent_open_checks_mode = 'off'.
begin;
do $agenda$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'vinabike_agent_open_checks';
  end if;
end;
$agenda$;

do $patch$
declare
  v_def text := pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure);
  v_extra text := $b$
    + (select coalesce(sum(round(seen.cost_usd * 1000000)), 0)::bigint
       from public.agent_open_checks seen
      where seen.tenant_id = p_tenant_id
        and seen.dispatched_at >= p_since
        and seen.cost_usd is not null)$b$;
begin
  if position(v_extra in v_def) > 0 then
    execute replace(v_def, v_extra, '');
  end if;
end;
$patch$;

drop function if exists public.agent_open_reopen_v1(uuid);
drop function if exists public.finish_agent_open_check(uuid, jsonb, jsonb, text, numeric, text);
drop function if exists public.redeem_agent_open_check(uuid, text);
drop function if exists public.dispatch_agent_open_checks(uuid, text[], boolean, text);
drop function if exists public.agent_open_due_internal(uuid, text[], boolean);
drop function if exists public.agent_open_apply_internal(uuid);
drop function if exists public.agent_open_facts_internal(uuid, text);
drop function if exists public.agent_open_moved_internal(uuid, text);
drop function if exists public.agent_open_named_jobs_internal(uuid, text, timestamptz);
drop function if exists public.agent_open_purchases_internal(uuid, text, timestamptz);
drop function if exists public.agent_open_words_internal(text);
drop function if exists public.agent_open_items_internal(uuid);
drop function if exists public.agent_open_checks_mode_internal(uuid);
drop table if exists public.agent_open_verdicts;
drop table if exists public.agent_open_checks;
commit;
