-- Volver antes al gateway que usa las cinco versiones anteriores de las RPC.
-- Ninguna de ellas ni la tabla de trabajos fueron modificadas.
begin;
set local lock_timeout = '5s';

drop function if exists public.assistant_get_business_snapshot_v3(text);
drop function if exists public.assistant_business_result_v2(integer);
drop function if exists public.assistant_query_workshop_jobs_v5(text, text, text, text, integer);
drop function if exists public.assistant_get_workshop_job_context_v2(uuid);
drop function if exists public.assistant_list_today_v2(integer);
drop function if exists assistant_runtime.with_workshop_board_internal_v1(jsonb, boolean);

commit;
