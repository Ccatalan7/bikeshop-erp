-- Vuelve al promedio de 14 días de todo el ERP menos los exámenes de modelos.
CREATE OR REPLACE FUNCTION private.ai_claude_daily_use(p_tenant_id uuid, p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select round(greatest(
           (select spend.assistant + spend.chats + spend.erp_tasks
              from private.ai_claude_spend(p_tenant_id, p_now - interval '14 days') spend)
           - public.claude_exam_spent_internal(p_tenant_id, p_now - interval '14 days') * 1000000, 0)
         / coalesce((select least(14, greatest(1, extract(epoch from p_now - settings.configured_at) / 86400))
                       from public.ai_credit_settings settings where settings.tenant_id = p_tenant_id), 14))::bigint;
$function$;
