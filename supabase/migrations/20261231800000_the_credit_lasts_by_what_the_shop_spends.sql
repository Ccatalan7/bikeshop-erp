-- «Claude alcanza hasta el…» se calcula con lo que gasta el taller en una semana.
--
-- Antes era el promedio de 14 días de todo el ERP menos los exámenes de modelos nuevos: una tanda de casos contestados otra vez,
-- las preguntas de la app de prueba o una lectura de todas las fichas dejaban por dos semanas una fecha que no era. El
-- 31-12-2026 decía US$5,49 al día (se acaba el 11 de enero) y el taller gasta US$2,2 (alcanza hasta que se renueva, el 24).
-- `private.ai_claude_calls` ya separa lo del taller de lo nuestro (`ours`); siete días son una semana entera del taller.
create or replace function private.ai_claude_daily_use(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns bigint
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select round(coalesce((select sum(call.microusd) from private.ai_claude_calls(p_tenant_id, p_now - interval '7 days') call
                          where not call.ours and call.at <= p_now), 0)
         / coalesce((select least(7, greatest(1, extract(epoch from p_now - settings.configured_at) / 86400))
                       from public.ai_credit_settings settings where settings.tenant_id = p_tenant_id), 7))::bigint;
$function$;
