-- Vuelta atrás de 20261218200000_the_quote_in_shadow.sql.
-- Saca los tres disparadores y todo lo del presupuesto en sombra. Lo guardado se pierde:
-- es medición, no un documento ni una línea de nadie.

begin;

set local lock_timeout = '5s';

drop trigger if exists trg_mechanic_job_bikes_quote_shadow on public.mechanic_job_bikes;
drop trigger if exists trg_mechanic_job_items_quote_shadow on public.mechanic_job_items;
drop trigger if exists trg_mechanic_job_quote_versions_quote_shadow on public.mechanic_job_quote_versions;

drop function if exists public.quote_shadow_week_internal(uuid, timestamptz, timestamptz);
drop function if exists public.job_quote_shadow_score_internal(uuid, uuid, text, jsonb, jsonb, jsonb);
drop function if exists public.job_quote_shadow_send();
drop function if exists public.job_quote_shadow_line();
drop function if exists public.job_quote_shadow_bike();
drop function if exists public.job_quote_shadow_take_internal(uuid, uuid, uuid, uuid, text, text, text, jsonb);
drop function if exists public.job_quote_proposal_internal(uuid, uuid, text, jsonb);
drop function if exists public.job_quote_sheet_seen_internal(jsonb);
drop function if exists public.job_quote_shadow_fail_internal(uuid, text, uuid, uuid, text, text);
drop function if exists public.quote_shadow_on_internal(uuid);

drop table if exists public.job_quote_capture_failures;
drop table if exists public.job_quote_first_sends;
drop table if exists public.job_quote_proposals;
drop table if exists public.job_diagnosis_snapshots;

commit;
